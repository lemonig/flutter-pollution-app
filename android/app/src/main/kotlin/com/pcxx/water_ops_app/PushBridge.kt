package com.pcxx.water_ops_app

import android.Manifest
import android.app.Activity
import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.alibaba.sdk.android.push.CloudPushService
import com.alibaba.sdk.android.push.CommonCallback
import com.alibaba.sdk.android.push.noonesdk.PushInitConfig
import com.alibaba.sdk.android.push.noonesdk.PushServiceFactory
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.lang.ref.WeakReference

/**
 * 阿里云移动推送（EMAS Push 4.x）桥接层。
 *
 * 设计要点：
 * 1. AppKey/AppSecret 由 Gradle 注入（local.properties），缺失时**不初始化、不注册**，App 正常可用；
 * 2. 只在主进程注册，避免推送子进程重复注册；
 * 3. 通知点击的 payload 落 SharedPreferences，冷启动可由 Dart 主动取走（consumeLastClick），
 *    热启动通过 EventChannel 实时下发。
 */
object PushBridge {

    private const val TAG = "WaterOpsPush"
    private const val METHOD_CHANNEL = "com.pcxx.water_ops_app/push"
    private const val EVENT_CHANNEL = "com.pcxx.water_ops_app/push_events"
    private const val PREFS = "water_ops_push"
    private const val KEY_LAST_CLICK = "last_click"
    private const val KEY_DEVICE_ID = "device_id"
    private const val REQ_POST_NOTIFICATIONS = 4701

    @Volatile
    var configured: Boolean = false
        private set

    @Volatile
    private var sdkPresent: Boolean = false

    @Volatile
    private var deviceId: String? = null

    private var methodChannel: MethodChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    private var appContext: Context? = null
    private var activityRef: WeakReference<Activity>? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    fun install(app: Application) {
        appContext = app.applicationContext
        sdkPresent = runCatching {
            Class.forName("com.alibaba.sdk.android.push.noonesdk.PushServiceFactory")
        }.isSuccess

        val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        deviceId = prefs.getString(KEY_DEVICE_ID, null)

        createNotificationChannel(app)

        val key = BuildConfig.ALIYUN_PUSH_APP_KEY
        val secret = BuildConfig.ALIYUN_PUSH_APP_SECRET
        configured = key.isNotBlank() && secret.isNotBlank()

        if (!sdkPresent) {
            Log.e(TAG, "推送 SDK 未打包进 APK，推送能力不可用")
            return
        }
        if (!configured) {
            Log.w(TAG, "未配置阿里云 AppKey/AppSecret，推送降级（功能不受影响，仅收不到离线通知）")
            return
        }

        runCatching {
            val config = PushInitConfig.Builder()
                .application(app)
                .appKey(key)
                .appSecret(secret)
                .build()
            PushServiceFactory.init(config)

            val service = PushServiceFactory.getCloudPushService()
            service.setLogLevel(if (BuildConfig.DEBUG) CloudPushService.LOG_DEBUG else CloudPushService.LOG_ERROR)
            service.setDebug(BuildConfig.DEBUG)

            if (isMainProcess()) {
                register(app, service)
            } else {
                Log.d(TAG, "非主进程，跳过设备注册")
            }
        }.onFailure { Log.e(TAG, "推送初始化失败", it) }
    }

    private fun register(app: Application, service: CloudPushService) {
        service.register(app, object : CommonCallback {
            override fun onSuccess(response: String?) {
                deviceId = service.deviceId
                app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .edit().putString(KEY_DEVICE_ID, deviceId).apply()
                Log.i(TAG, "设备注册成功 deviceId=$deviceId")
            }

            override fun onFailed(errorCode: String?, errorMessage: String?) {
                Log.e(TAG, "设备注册失败 code=$errorCode msg=$errorMessage")
            }
        })
    }

    /** 原生侧收到通知点击后调用 */
    fun onNotificationOpened(
        context: Context?,
        title: String?,
        summary: String?,
        extra: Map<String, String>?,
    ) {
        val payload = JSONObject().apply {
            put("title", title ?: "")
            put("summary", summary ?: "")
            put("extra", JSONObject(extra ?: emptyMap<String, String>()))
            put("ts", System.currentTimeMillis())
        }.toString()

        context?.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            ?.edit()?.putString(KEY_LAST_CLICK, payload)?.apply()

        mainHandler.post { eventSink?.success(payload) }
        Log.d(TAG, "通知点击 payload=$payload")
    }

    fun attach(engine: FlutterEngine, activity: Activity? = null) {
        activityRef = WeakReference(activity)
        methodChannel = MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(statusMap())
                    "consumeLastClick" -> result.success(consumeLastClick())
                    "requestNotificationPermission" -> requestNotificationPermission(result)
                    else -> result.notImplemented()
                }
            }
        }

        EventChannel(engine.dartExecutor.binaryMessenger, EVENT_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            },
        )
    }

    private fun statusMap(): Map<String, Any?> = mapOf(
        "configured" to configured,
        "sdkPresent" to sdkPresent,
        "deviceId" to deviceId,
        // 只回传前 4 位，便于排查「用的是哪个环境」，不泄露完整凭据
        "appKeyPrefix" to BuildConfig.ALIYUN_PUSH_APP_KEY.take(4),
        "notificationGranted" to isNotificationGranted(),
    )

    /**
     * 通知权限是否已授予。
     * Android 13(API 33) 起 POST_NOTIFICATIONS 是运行时权限，缺了系统会静默丢弃所有通知。
     */
    private fun isNotificationGranted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        val ctx = activityRef?.get() ?: appContext ?: return false
        return ContextCompat.checkSelfPermission(
            ctx,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
    }

    /**
     * 向用户申请通知权限。
     * 已授予 / 系统低于 Android 13 时直接返回 true，不弹窗。
     */
    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        if (isNotificationGranted()) {
            result.success(true)
            return
        }
        val activity = activityRef?.get()
        if (activity == null) {
            Log.w(TAG, "Activity 不可用，无法申请通知权限")
            result.success(false)
            return
        }
        pendingPermissionResult = result
        runCatching {
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQ_POST_NOTIFICATIONS,
            )
        }.onFailure {
            pendingPermissionResult = null
            Log.e(TAG, "申请通知权限失败", it)
            result.success(false)
        }
    }

    /** MainActivity.onRequestPermissionsResult 转发过来 */
    fun onPermissionResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != REQ_POST_NOTIFICATIONS) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        Log.i(TAG, "通知权限申请结果 granted=$granted")
        pendingPermissionResult?.success(granted)
        pendingPermissionResult = null
    }

    /** 冷启动时取走上次的通知点击 payload（取走即清除，避免重复跳转） */
    private fun consumeLastClick(): String? {
        val prefs = appContext?.getSharedPreferences(PREFS, Context.MODE_PRIVATE) ?: return null
        val payload = prefs.getString(KEY_LAST_CLICK, null) ?: return null
        prefs.edit().remove(KEY_LAST_CLICK).apply()
        return payload
    }

    private fun createNotificationChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            BuildConfig.ALIYUN_PUSH_CHANNEL_ID,
            "消息通知",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply { description = "工单派发与异常提醒" }
        manager.createNotificationChannel(channel)
    }

    private fun isMainProcess(): Boolean = runCatching {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            Application.getProcessName() == BuildConfig.APPLICATION_ID
        } else {
            true
        }
    }.getOrDefault(true)
}
