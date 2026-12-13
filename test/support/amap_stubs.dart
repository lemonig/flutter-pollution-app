import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/core/location/location_service.dart';
import 'package:water_ops_app/features/todo/presentation/accept_order_page.dart';

/// 原生高德定位通道（与 LocationService 里同名）。
const MethodChannel _locationChannel = MethodChannel('com.pcxx.water_ops_app/amap_location');

/// 打卡页相关测试的打桩：
/// · 定位通道按给定结果回（默认：定位服务开、已授权、定位成功）；
/// · 跳过地图标记位图生成（要转 PNG，是真实异步，假异步里跑不完）；
/// · 把默认平台切到高德地图控件不支持的那一个，让地图区域走插件的「不支持」占位分支——
///   测试环境没有原生平台视图，真去建 AndroidView 会抛 MissingPluginException。
///
/// 用完必须调 [unstubAmap]，而且要在用例体之内调：框架在 tearDown 之前就校验默认平台没被改。
void stubAmap({
  double longitude = 118.75,
  double latitude = 32.05,
  double accuracy = 12,
  String locationDescribe = '南京路 1 号附近',
}) {
  AcceptOrderPage.debugSkipMarkerIcons = true;
  debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_locationChannel, (MethodCall call) async {
    switch (call.method) {
      case 'permissionStatus':
        return <String, Object?>{'granted': true};
      case 'requestPermission':
        return 'granted';
      case 'isLocationServiceEnabled':
        return true;
      case 'locate':
        return <String, Object?>{
          'success': true,
          'longitude': longitude,
          'latitude': latitude,
          'accuracy': accuracy,
          'locationDescribe': locationDescribe,
        };
    }
    return null;
  });
}

void unstubAmap() {
  AcceptOrderPage.debugSkipMarkerIcons = false;
  debugDefaultTargetPlatformOverride = null;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_locationChannel, null);
  LocationService.clearCache(); // 位置缓存是静态的，别让下一个用例拿到上一个的位置
}
