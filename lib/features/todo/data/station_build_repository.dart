import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';

/// 建站工单的配置快照（后端 `GET /orders/{id}` 的 `station_build` 块）。
///
/// 五个字段都是**下发时的快照**：之后管理员改站点密码，这里显示的仍是下发时的值。
/// 业务语义是「平台下发一条信息」，运维照着录入仪器，不是实时查站点配置。
class StationBuildInfo {
  const StationBuildInfo({
    required this.stationName,
    required this.stationCode,
    required this.uploadIp,
    required this.uploadPort,
    required this.password,
  });

  final String stationName;
  final String stationCode;
  final String uploadIp;
  final int uploadPort;

  /// 数据上传密码。敏感信息：只展示与复制，不落本地存储、不写日志。
  final String password;

  static const StationBuildInfo empty = StationBuildInfo(
    stationName: '',
    stationCode: '',
    uploadIp: '',
    uploadPort: 0,
    password: '',
  );

  bool get isEmpty => stationCode.isEmpty && uploadIp.isEmpty;

  factory StationBuildInfo.fromJson(Map<String, dynamic> json) {
    return StationBuildInfo(
      stationName: json['station_name']?.toString() ?? '',
      stationCode: json['station_code']?.toString() ?? '',
      uploadIp: json['upload_ip']?.toString() ?? '',
      uploadPort: (json['upload_port'] as num?)?.toInt() ?? 0,
      password: json['password']?.toString() ?? '',
    );
  }
}

/// 「完成建站」被拒的原因（后端 data.error）。
///
/// 与接单打卡的错误码同一套，客户端据此切换界面状态而不是只能弹一句文案。
enum StationBuildReject {
  /// 未获取到定位
  locationRequired,

  /// 站点没配经纬度，谁都提交不了
  stationCoordMissing,

  /// 定位精度不足
  accuracyLow,

  /// 不在站点范围内 —— 业务上不给任何绕过入口，走到范围内再提交或联系管理员
  outOfRange,

  /// 其它（含状态不对、非本人工单）
  other;

  static StationBuildReject fromError(String? error) {
    switch (error) {
      case 'LOCATION_REQUIRED':
        return StationBuildReject.locationRequired;
      case 'STATION_COORD_MISSING':
        return StationBuildReject.stationCoordMissing;
      case 'LOCATION_ACCURACY_LOW':
        return StationBuildReject.accuracyLow;
      case 'LOCATION_OUT_OF_RANGE':
        return StationBuildReject.outOfRange;
      default:
        return StationBuildReject.other;
    }
  }
}

/// 完成建站被拒（业务校验失败）。
class StationBuildRejected implements Exception {
  StationBuildRejected(this.message, this.reject, this.data);

  final String message;
  final StationBuildReject reject;
  final Map<String, dynamic> data;

  int? get distance => (data['distance'] as num?)?.toInt();
  int? get radius => (data['radius'] as num?)?.toInt();
  int? get accuracy => (data['accuracy'] as num?)?.toInt();

  @override
  String toString() => message;
}

/// 建站工单接口
class StationBuildRepository {
  StationBuildRepository(this._dio);

  final Dio _dio;

  /// 取工单详情里的建站配置快照
  Future<StationBuildInfo> info(int orderId) async {
    final Response<Map<String, dynamic>> res =
        await _dio.get<Map<String, dynamic>>('/orders/$orderId');
    final Object? data = res.data?['data'];
    if (data is! Map) return StationBuildInfo.empty;
    final Object? build = data['station_build'];
    if (build is! Map) return StationBuildInfo.empty;
    return StationBuildInfo.fromJson(Map<String, dynamic>.from(build));
  }

  /// 完成建站：位置由服务端判定，客户端不传"是否在范围内"。
  Future<Map<String, dynamic>> complete({
    required int orderId,
    required double longitude,
    required double latitude,
    double? accuracy,
    String? address,
  }) async {
    try {
      final Response<Map<String, dynamic>> res = await _dio.post<Map<String, dynamic>>(
        '/orders/$orderId/station-build/complete',
        data: <String, dynamic>{
          'longitude': longitude,
          'latitude': latitude,
          'accuracy': ?accuracy,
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
        final Map<String, dynamic> d = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
        throw StationBuildRejected(
          m['message']?.toString() ?? '提交失败',
          StationBuildReject.fromError(d['error']?.toString()),
          d,
        );
      }
      rethrow;
    }
  }
}

final Provider<StationBuildRepository> stationBuildRepositoryProvider =
    Provider<StationBuildRepository>(
  (Ref ref) => StationBuildRepository(ref.watch(dioProvider)),
);
