package com.pcxx.water_ops_app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 推送桥接：deviceId / 通知点击事件 / 通知权限申请
        PushBridge.attach(flutterEngine, this)
        // 高德单次定位 + 定位权限申请（接单打卡用）
        AmapLocationBridge.attach(flutterEngine, this)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        PushBridge.onPermissionResult(requestCode, grantResults)
        AmapLocationBridge.onPermissionResult(requestCode, grantResults)
    }
}
