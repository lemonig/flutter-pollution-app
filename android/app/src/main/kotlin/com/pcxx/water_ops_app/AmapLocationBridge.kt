package com.pcxx.water_ops_app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.Uri
import android.provider.Settings
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.amap.api.location.AMapLocation
import com.amap.api.location.AMapLocationClient
import com.amap.api.location.AMapLocationClientOption
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * 高德单次定位桥 + 定位权限申请。
 *
 * 为什么不用第三方 Flutter 定位插件：
 *  · amap_flutter_location 停更在 2021 年，没有 namespace，AGP 9 下编译不过；
 *  · permission_handler 要求 compileSdk 37，本机 SDK 未就绪。
 * 直接用 amap_map 插件内置的定位 SDK + 原生权限 API，依赖最少、行为最可控。
 *
 * 隐私合规：高德 SDK 要求先调用 updatePrivacyShow / updatePrivacyAgree，
 * 否则定位返回错误码 12（缺少隐私合规声明）。
 */
object AmapLocationBridge {

    private const val CHANNEL = "com.pcxx.water_ops_app/amap_location"
    private const val TAG = "AmapLocation"
    private const val REQ_LOCATION = 0x4A01

    /** 单次定位超时，与 Dart 侧 15s 上限对齐（留 2s 给结果回传） */
    private const val HTTP_TIMEOUT_MS = 12000

    private var client: AMapLocationClient? = null
    private var activityRef: WeakReference<Activity>? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    fun attach(engine: FlutterEngine, activity: Activity) {
        activityRef = WeakReference(activity)
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "locate" -> {
                    val needAddress = call.argument<Boolean>("needAddress") ?: true
                    locate(activity, needAddress, result)
                }
                "permissionStatus" -> result.success(permissionStatus(activity))
                "requestPermission" -> requestPermission(activity, result)
                "isLocationServiceEnabled" -> result.success(isLocationServiceEnabled(activity))
                "openAppSettings" -> {
                    openAppSettings(activity)
                    result.success(true)
                }
                "openUrl" -> {
                    val url = call.argument<String>("url")
                    result.success(openUrl(activity, url))
                }
                else -> result.notImplemented()
            }
        }
    }

    /** MainActivity.onRequestPermissionsResult 转发到这里 */
    fun onPermissionResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != REQ_LOCATION) {
            return
        }
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingPermissionResult?.success(if (granted) "granted" else "denied")
        pendingPermissionResult = null
    }

    private fun permissionStatus(activity: Activity): Map<String, Any> {
        val fine = ContextCompat.checkSelfPermission(activity, Manifest.permission.ACCESS_FINE_LOCATION)
        val granted = fine == PackageManager.PERMISSION_GRANTED
        val canAskAgain = granted || ActivityCompat.shouldShowRequestPermissionRationale(
            activity, Manifest.permission.ACCESS_FINE_LOCATION
        )
        return mapOf("granted" to granted, "canAskAgain" to canAskAgain)
    }

    private fun requestPermission(activity: Activity, result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(activity, Manifest.permission.ACCESS_FINE_LOCATION)
            == PackageManager.PERMISSION_GRANTED
        ) {
            result.success("granted")
            return
        }
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.ACCESS_COARSE_LOCATION
            ),
            REQ_LOCATION
        )
    }

    /** 系统定位开关是否打开：关着的时候定位一定失败，要单独提示用户去打开 */
    private fun isLocationServiceEnabled(context: Context): Boolean {
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return false
        return try {
            lm.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        } catch (e: Exception) {
            false
        }
    }

    private fun openAppSettings(activity: Activity) {
        try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", activity.packageName, null)
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            activity.startActivity(intent)
        } catch (e: Throwable) {
            Log.w(TAG, "打开应用设置失败", e)
        }
    }

    /**
     * 打开外部链接（导航、应用设置等）。
     * 用 ACTION_VIEW 而不是绑定高德 SDK 的导航接口：装了高德/百度地图会由系统选择，
     * 没装则回落到浏览器打开 uri.amap.com，两种情况都能用。
     */
    private fun openUrl(activity: Activity, url: String?): Boolean {
        if (url.isNullOrBlank()) return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            activity.startActivity(intent)
            true
        } catch (e: Throwable) {
            Log.w(TAG, "打开链接失败: $url", e)
            false
        }
    }

    private fun locate(activity: Activity, needAddress: Boolean, result: MethodChannel.Result) {
        var replied = false
        val safeReply: (Map<String, Any?>?) -> Unit = { payload ->
            if (!replied) {
                replied = true
                result.success(payload)
            }
        }

        try {
            // 合规声明：必须在任何定位动作之前
            AMapLocationClient.updatePrivacyShow(activity, true, true)
            AMapLocationClient.updatePrivacyAgree(activity, true)

            stopClient()

            val option = AMapLocationClientOption().apply {
                locationMode = AMapLocationClientOption.AMapLocationMode.Hight_Accuracy
                isOnceLocation = true
                isOnceLocationLatest = true          // 等 GPS 首次定位，不拿上一次缓存点
                isNeedAddress = needAddress          // 逆地理：address / description 由它带出
                httpTimeOut = HTTP_TIMEOUT_MS.toLong()
                isLocationCacheEnable = false        // 打卡不接受缓存位置
            }

            val oneShot = AMapLocationClient(activity.applicationContext).apply {
                setLocationOption(option)
                setLocationListener { location ->
                    stopClient()
                    safeReply(toMap(location))
                }
            }
            client = oneShot
            oneShot.startLocation()
        } catch (e: Throwable) {
            Log.w(TAG, "定位启动失败", e)
            stopClient()
            safeReply(
                mapOf(
                    "success" to false,
                    "errorCode" to -1,
                    "errorInfo" to (e.message ?: e.javaClass.simpleName)
                )
            )
        }
    }

    private fun toMap(location: AMapLocation?): Map<String, Any?> {
        if (location == null) {
            return mapOf("success" to false, "errorCode" to -2, "errorInfo" to "定位结果为 null")
        }
        val ok = location.errorCode == 0 && location.latitude != 0.0 && location.longitude != 0.0
        if (!ok) {
            return mapOf(
                "success" to false,
                "errorCode" to location.errorCode,
                "errorInfo" to (location.errorInfo ?: location.locationDetail ?: "定位失败"),
                "locationType" to location.locationType
            )
        }
        return mapOf<String, Any?>(
            "success" to true,
            "longitude" to location.longitude,
            "latitude" to location.latitude,
            "accuracy" to location.accuracy.toDouble(),
            // 逆地理：address 是「省市区+道路门牌」，description 是「XX路XX号附近」，
            // 后者更适合给人看，前端优先用它
            "address" to location.address,
            "locationDescribe" to location.description,
            "province" to location.province,
            "city" to location.city,
            "district" to location.district,
            "street" to location.street,
            "streetNumber" to location.streetNum,
            "poiName" to location.poiName,
            "aoiName" to location.aoiName,
            "adCode" to location.adCode,
            "locationType" to location.locationType,
            "isMock" to location.isMock,
            // 注意括号：to 的优先级高于 ?:，不括起来会解析成 ("coordType" to coordType) ?: "GCJ02"
            "coordType" to (location.coordType ?: "GCJ02")
        )
    }

    private fun stopClient() {
        try {
            client?.stopLocation()
            client?.onDestroy()
        } catch (e: Throwable) {
            Log.w(TAG, "释放定位客户端失败", e)
        }
        client = null
    }
}
