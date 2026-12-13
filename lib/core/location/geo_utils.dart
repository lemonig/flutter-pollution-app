import 'dart:math' as math;

/// 地理计算工具：距离与围栏圆。
///
/// 全链路统一 GCJ-02（高德）：站点坐标来自 `station.coordinate1/2`，
/// 手机定位来自高德定位 SDK，两者同基准，**不做坐标转换**。
/// 一旦哪天换成系统 GPS（WGS84），这里必须先补偏移校正，
/// 否则 100 米围栏会系统性误判（GCJ-02 相对 WGS84 有 300~600 米偏移）。
class GeoUtils {
  const GeoUtils._();

  /// 地球平均半径（米），与后端 GeoService 使用同一个值，避免两端算出不同结果
  static const double earthRadiusMeters = 6371008.8;

  /// Haversine 球面距离（米）
  static double distanceMeters(double lng1, double lat1, double lng2, double lat2) {
    final double radLat1 = _rad(lat1);
    final double radLat2 = _rad(lat2);
    final double deltaLat = radLat2 - radLat1;
    final double deltaLng = _rad(lng2 - lng1);

    final double a = math.sin(deltaLat / 2) * math.sin(deltaLat / 2) +
        math.cos(radLat1) * math.cos(radLat2) * math.sin(deltaLng / 2) * math.sin(deltaLng / 2);
    return 2 * earthRadiusMeters * math.asin(math.min(1.0, math.sqrt(a)));
  }

  /// 距离文案：1 公里内说米，超过说公里（「1234 米」不好读）
  static String distanceText(int? meters) {
    if (meters == null) return '';
    if (meters < 1000) return '距站房 $meters 米';
    return '距站房 ${(meters / 1000).toStringAsFixed(1)} 公里';
  }

  /// 围栏圆采样点：高德插件没有 Circle 覆盖物，用多边形近似。
  /// 48 段在 100 米半径下每段弦长约 13 米，肉眼与真实圆无差别。
  static List<(double, double)> circlePoints(
    double centerLng,
    double centerLat,
    double radiusMeters, {
    int segments = 48,
  }) {
    final List<(double, double)> points = <(double, double)>[];
    final double angular = 2 * math.pi / segments;
    final double latRad = _rad(centerLat);
    final double deltaLatRad = radiusMeters / earthRadiusMeters;

    for (int i = 0; i <= segments; i++) {
      final double theta = angular * i;
      final double lat = centerLat + _deg(deltaLatRad * math.cos(theta));
      // 经度方向随纬度收缩：同样距离在高纬度对应的经度差更大
      final double lng = centerLng +
          _deg(deltaLatRad * math.sin(theta) / math.max(0.000001, math.cos(latRad)));
      points.add((lng, lat));
    }
    return points;
  }

  static double _rad(double deg) => deg * math.pi / 180.0;

  static double _deg(double rad) => rad * 180.0 / math.pi;
}
