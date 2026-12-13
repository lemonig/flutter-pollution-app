package com.pcxx.water_ops_app

import android.content.Context
import android.util.Log
import com.alibaba.sdk.android.push.MessageReceiver
import com.alibaba.sdk.android.push.notification.CPushMessage

/**
 * 推送消息接收器。
 *
 * 注意（4.x 行为差异）：除 FCM 外的厂商通道只回调 onNotificationOpened，
 * 不要依赖这些通道上的 onMessage / onNotification / onNotificationRemoved。
 */
class AppMessageReceiver : MessageReceiver() {

    override fun onMessage(context: Context?, message: CPushMessage?) {
        // 透传消息：SDK 不会自动展示通知，由业务自行决定
        Log.d(TAG, "透传消息 id=${message?.messageId} content=${message?.content}")
    }

    override fun onNotification(
        context: Context?,
        title: String?,
        summary: String?,
        extraMap: MutableMap<String, String>?,
    ) {
        Log.d(TAG, "通知到达 title=$title")
    }

    override fun onNotificationOpened(
        context: Context?,
        title: String?,
        summary: String?,
        extraMap: MutableMap<String, String>?,
    ) {
        Log.d(TAG, "通知被点击 title=$title extra=$extraMap")
        PushBridge.onNotificationOpened(context, title, summary, extraMap)
    }

    override fun onNotificationRemoved(context: Context?, messageId: String?) {
        Log.d(TAG, "通知被移除 id=$messageId")
    }

    private companion object {
        const val TAG = "WaterOpsPush"
    }
}
