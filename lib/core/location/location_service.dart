import 'dart:async';

import 'package:flutter/services.dart';

/// 一次定位的结果（高德定位 SDK，GCJ-02）
class AmapFix {
  const AmapFix({
    required this.longitude,
    required this.latitude,
    required this.accuracy,
    this.address,
    this.locationDescribe,
    this.poiName,
    this.time,
  });

  final double longitude;
  final double latitude;

  /// 定位精度半径（米）。>100 米说明是基站/WiFi 粗定位，接单页会提示重试
  final double accuracy;

  /// 逆地理地址（省市区+道路门牌），可能为空
  final String? address;

  /// 位置描述，例如「XX路XX号附近」，比 address 更适合展示
  final String? locationDescribe;

  final String? poiName;
  final DateTime? time;

  bool get hasAddress =>
      (address != null && address!.isNotEmpty) ||
      (locationDescribe != null && locationDescribe!.isNotEmpty);

  /// 展示用地址：优先"路名+门牌附近"这种日常说法
  String get displayAddress {
    if (locationDescribe != null && locationDescribe!.isNotEmpty) {
      return locationDescribe!;
    }
    if (address != null && address!.isNotEmpty) {
      return address!;
    }
    return '${longitude.toStringAsFixed(6)}, ${latitude.toStringAsFixed(6)}';
  }

  /// 主动填报上送给服务端的位置（键名与后端 LocationPayload 一致：lng / lat / accuracy / address / time）。
  /// 「填报」入口到站打卡后由表单页随提交带上，服务端再按接单同一套规则校验一次。
  /// time 是定位那一刻的时间戳（毫秒），服务端原样留档为「打卡取点时间」；没有就不带这个键。
  Map<String, Object?> toLocationPayload() => <String, Object?>{
        'lng': longitude,
        'lat': latitude,
        'accuracy': accuracy,
        'address': displayAddress,
        'time': ?time?.millisecondsSinceEpoch,
      };
}

/// 定位失败原因（区分"用户拒绝"和"定位不出来"，两者引导方式不同）
enum LocationFailure {
  /// 用户拒绝授权
  permissionDenied,

  /// 权限被永久拒绝，只能去系统设置里开
  permissionDeniedForever,

  /// 手机定位服务（GPS）关着
  serviceDisabled,

  /// 超时 / 定位不出来（室内、地下车库常见）
  timeout,

  /// 其它失败
  unknown,
}

class LocationException implements Exception {
  LocationException(this.reason, this.message);

  final LocationFailure reason;
  final String message;

  @override
  String toString() => message;
}

/// 定位服务：对原生高德定位通道的封装。
///
/// 只做单次定位——接单打卡 / 填报到站打卡不需要连续定位，连续定位既费电又会让
/// "按下按钮那一刻的位置"变得不可界定。
class LocationService {
  LocationService._();

  static const MethodChannel _channel = MethodChannel('com.pcxx.water_ops_app/amap_location');

  /// 位置缓存有效期：30 秒内可复用，超过必须重新取点。
  /// 太短会让用户反复等定位，太长则可能拿"刚走出站点前"的位置蒙混过关。
  static const Duration cacheTtl = Duration(seconds: 30);

  /// 单次定位整体超时
  static const Duration locateTimeout = Duration(seconds: 15);

  static AmapFix? _cached;
  static DateTime? _cachedAt;

  static AmapFix? get cachedFix {
    final DateTime? at = _cachedAt;
    if (_cached == null || at == null) return null;
    if (DateTime.now().difference(at) > cacheTtl) return null;
    return _cached;
  }

  /// 是否已授权
  static Future<bool> isGranted() async {
    final Map<dynamic, dynamic>? r =
        await _channel.invokeMapMethod<dynamic, dynamic>('permissionStatus');
    return r?['granted'] == true;
  }

  /// 申请权限，返回是否授予
  static Future<bool> requestPermission() async {
    final String? r = await _channel.invokeMethod<String>('requestPermission');
    return r == 'granted';
  }

  /// 系统定位开关是否打开
  static Future<bool> isServiceEnabled() async {
    final bool? r = await _channel.invokeMethod<bool>('isLocationServiceEnabled');
    return r ?? false;
  }

  /// 跳到本应用的系统设置页（权限被永久拒绝时唯一出路）
  static Future<void> openAppSettings() async {
    await _channel.invokeMethod<void>('openAppSettings');
  }

  /// 用系统浏览器/地图 App 打开链接（导航用）
  static Future<bool> openUrl(String url) async {
    final bool? r = await _channel.invokeMethod<bool>('openUrl', <String, dynamic>{'url': url});
    return r ?? false;
  }

  /// 取一次定位。
  ///
  /// [useCache] 为 true 且缓存未过期时直接返回，避免用户在这个页面反复点"重新定位"时一直转圈。
  /// [purpose] 是这次定位要办的事（接单 / 填报），只用在「权限被拒」的提示文案里。
  static Future<AmapFix> locate({bool useCache = true, String purpose = '接单'}) async {
    if (useCache) {
      final AmapFix? c = cachedFix;
      if (c != null) return c;
    }

    if (!await isServiceEnabled()) {
      throw LocationException(LocationFailure.serviceDisabled, '请先开启手机定位服务');
    }
    if (!await isGranted()) {
      final bool ok = await requestPermission();
      if (!ok) {
        throw LocationException(
          LocationFailure.permissionDeniedForever,
          '需要定位权限才能$purpose，请在系统设置中允许「水质运维」使用位置信息',
        );
      }
    }

    final Map<dynamic, dynamic>? raw = await _channel
        .invokeMapMethod<dynamic, dynamic>('locate', <String, dynamic>{'needAddress': true})
        .timeout(locateTimeout, onTimeout: () => null);

    if (raw == null) {
      throw LocationException(LocationFailure.timeout, '定位超时，请到开阔处重试');
    }
    if (raw['success'] != true) {
      final int code = (raw['errorCode'] as num?)?.toInt() ?? -1;
      final String info = raw['errorInfo']?.toString() ?? '定位失败';
      // 12 = 缺少定位权限（高德侧），其它多为室内无信号
      if (code == 12 || code == 4 || code == 2) {
        throw LocationException(LocationFailure.permissionDenied, info);
      }
      throw LocationException(LocationFailure.timeout, info);
    }

    final AmapFix fix = AmapFix(
      longitude: (raw['longitude'] as num).toDouble(),
      latitude: (raw['latitude'] as num).toDouble(),
      accuracy: (raw['accuracy'] as num?)?.toDouble() ?? 0,
      address: raw['address']?.toString(),
      locationDescribe: raw['locationDescribe']?.toString(),
      poiName: raw['poiName']?.toString(),
      time: DateTime.now(),
    );
    _cached = fix;
    _cachedAt = DateTime.now();
    return fix;
  }

  /// 清缓存：接单成功或离开页面时调用，避免下一张单复用上一张的位置
  static void clearCache() {
    _cached = null;
    _cachedAt = null;
  }
}
