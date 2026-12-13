import 'package:dio/dio.dart';
import 'package:water_ops_app/features/todo/data/geo_repository.dart';

/// 围栏判定打桩：站点坐标、距离、是否在范围内都由测试说了算；接单接口只计数。
/// 打卡页（AcceptOrderPage）的用例必须覆盖 geoRepositoryProvider——
/// 真实实现会去读没初始化的本地存储，页面会落到「定位失败」。
/// [inRange] / [distance] 可以在用例中途改，模拟「打卡页判过之后站点坐标又被改了」。
class FakeGeoRepository extends GeoRepository {
  FakeGeoRepository({
    this.inRange = true,
    this.coordConfigured = true,
    this.distance = 12,
    this.accuracyLimit = 100,
  }) : super(Dio());

  bool inRange;
  final bool coordConfigured;
  int distance;
  final int accuracyLimit;

  /// 非空时接单接口抛这个异常（模拟服务端拒绝）
  Object? acceptError;

  int acceptCalls = 0;

  /// 默认站点：南京某点，与 amap_stubs 的默认定位结果相距约 12 米
  static const StationGeo _station = StationGeo(
    id: 82,
    name: '南京污染源试用站',
    radius: 100,
    coordConfigured: true,
    longitude: 118.75,
    latitude: 32.05,
  );

  @override
  Future<GeoCheck> check({
    required int stationId,
    required double longitude,
    required double latitude,
    double? accuracy,
  }) async {
    return GeoCheck(
      station: StationGeo(
        id: stationId,
        name: _station.name,
        radius: _station.radius,
        coordConfigured: coordConfigured,
        longitude: coordConfigured ? _station.longitude : null,
        latitude: coordConfigured ? _station.latitude : null,
      ),
      radius: _station.radius,
      distance: coordConfigured ? distance : null,
      inRange: coordConfigured ? inRange : null,
      accuracyLimit: accuracyLimit,
    );
  }

  @override
  Future<Map<String, dynamic>> accept({
    required int orderId,
    required double longitude,
    required double latitude,
    double? accuracy,
    String? address,
  }) async {
    acceptCalls++;
    if (acceptError != null) throw acceptError!;
    return <String, dynamic>{'updated': 1, 'status': 1};
  }
}
