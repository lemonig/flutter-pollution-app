import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

/// 站点围栏信息（后端 `/geo/check` 返回）
class StationGeo {
  const StationGeo({
    required this.id,
    required this.name,
    required this.radius,
    required this.coordConfigured,
    this.longitude,
    this.latitude,
  });

  final int id;
  final String name;
  final int radius;

  /// 站点是否配了有效经纬度。false 时该站的单谁都不能接（历史数据里有 0,0）
  final bool coordConfigured;
  final double? longitude;
  final double? latitude;

  factory StationGeo.fromJson(Map<String, dynamic> json) {
    return StationGeo(
      id: (json['id'] as num).toInt(),
      name: json['name']?.toString() ?? '',
      radius: (json['radius'] as num?)?.toInt() ?? 100,
      coordConfigured: json['coordConfigured'] == true,
      longitude: (json['longitude'] as num?)?.toDouble(),
      latitude: (json['latitude'] as num?)?.toDouble(),
    );
  }
}

/// 位置判定结果
class GeoCheck {
  const GeoCheck({
    required this.station,
    required this.radius,
    this.distance,
    this.distanceText,
    this.inRange,
    this.accuracyLimit = 100,
  });

  final StationGeo station;
  final int radius;
  final int? distance;
  final String? distanceText;

  /// null 表示"算不出来"（站点没坐标），与"超范围"是两回事
  final bool? inRange;
  final int accuracyLimit;

  factory GeoCheck.fromJson(Map<String, dynamic> json) {
    return GeoCheck(
      station: StationGeo.fromJson(json['station'] as Map<String, dynamic>),
      radius: (json['radius'] as num?)?.toInt() ?? 100,
      distance: (json['distance'] as num?)?.toInt(),
      distanceText: json['distanceText']?.toString(),
      inRange: json['inRange'] as bool?,
      accuracyLimit: (json['accuracyLimit'] as num?)?.toInt() ?? 100,
    );
  }
}

/// 接单被拒的业务原因（后端 data.error）
class AcceptRejected implements Exception {
  AcceptRejected(this.code, this.message, this.error, this.data);

  final int code;
  final String message;
  final String? error;
  final Map<String, dynamic> data;

  int? get distance => (data['distance'] as num?)?.toInt();
  int? get radius => (data['radius'] as num?)?.toInt();

  @override
  String toString() => message;
}

/// 位置与接单接口
class GeoRepository {
  GeoRepository(this._dio);

  final Dio _dio;

  /// 取站点围栏 + 当前距离。distance/inRange 由服务端算，前端只展示
  Future<GeoCheck> check({
    required int stationId,
    required double longitude,
    required double latitude,
    double? accuracy,
  }) async {
    try {
      final Response<Map<String, dynamic>> res = await _dio.get<Map<String, dynamic>>(
        '/geo/check',
        queryParameters: <String, dynamic>{
          'stationId': stationId,
          'longitude': longitude,
          'latitude': latitude,
          if (accuracy != null) 'accuracy': accuracy.round(),
        },
      );
      final Object? data = res.data?['data'];
      if (data is! Map<String, dynamic>) {
        throw ApiException('站点位置信息获取失败');
      }
      return GeoCheck.fromJson(data);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// 接单（打卡）：位置一次性写入工单，之后不再变化
  Future<Map<String, dynamic>> accept({
    required int orderId,
    required double longitude,
    required double latitude,
    double? accuracy,
    String? address,
  }) async {
    try {
      final Response<Map<String, dynamic>> res = await _dio.post<Map<String, dynamic>>(
        '/orders/$orderId/accept',
        data: <String, dynamic>{
          'longitude': longitude,
          'latitude': latitude,
          if (accuracy != null) 'accuracy': accuracy,
          if (address != null && address.isNotEmpty) 'address': address,
          'coordType': 'GCJ02',
        },
      );
      return res.data?['data'] as Map<String, dynamic>? ?? <String, dynamic>{};
    } on DioException catch (e) {
      final Object? body = e.response?.data;
      if (body is Map) {
        final Map<String, dynamic> m = Map<String, dynamic>.from(body);
        final Object? data = m['data'];
        throw AcceptRejected(
          (m['code'] as num?)?.toInt() ?? 400,
          m['message']?.toString() ?? '接单失败',
          data is Map ? data['error']?.toString() : null,
          data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{},
        );
      }
      throw ApiException.fromDio(e);
    }
  }
}

final Provider<GeoRepository> geoRepositoryProvider = Provider<GeoRepository>(
  (Ref ref) => GeoRepository(ref.watch(dioProvider)),
);
