package com.pcxx.water_ops_app

import android.app.Application

/**
 * 自定义 Application：仅用于初始化阿里云推送。
 * Flutter 引擎由 FlutterActivity 自行创建，此处无需处理。
 */
class PushApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        PushBridge.install(this)
    }
}
