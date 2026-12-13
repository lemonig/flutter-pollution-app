import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

/// 可选站点（表单页顶部）
class RepairStation {
  const RepairStation({required this.id, required this.name});

  final int id;
  final String name;

  static RepairStation fromJson(Map<String, dynamic> j) => RepairStation(
        id: (j['id'] as num).toInt(),
        name: (j['name'] ?? '').toString(),
      );
}

/// 可选设备（附录E「设备名称」下拉，型号随设备带出）
class RepairDevice {
  const RepairDevice({
    required this.instrumentId,
    required this.name,
    required this.model,
    required this.shortName,
  });

  final int instrumentId;
  final String name;
  final String model;
  final String shortName;

  static RepairDevice fromJson(Map<String, dynamic> j) => RepairDevice(
        instrumentId: (j['instrumentId'] as num).toInt(),
        name: (j['name'] ?? '').toString(),
        model: (j['model'] ?? '').toString(),
        shortName: (j['shortName'] ?? j['name'] ?? '').toString(),
      );
}

/// 我的填报（列表行）
class MyRepairRecord {
  const MyRepairRecord({
    required this.id,
    required this.stationName,
    required this.instrumentName,
    required this.instrumentModel,
    required this.faultTime,
    required this.durationMinutes,
    required this.faultBrief,
    required this.submitTime,
    this.source = '',
  });

  final int id;
  final String stationName;
  final String instrumentName;
  final String instrumentModel;
  final String faultTime;
  final int? durationMinutes;
  final String faultBrief;
  final String submitTime;

  /// APP_MANUAL = 主动填报，ORDER = 工单办结（历史行可能为空）
  final String source;

  bool get fromOrder => source == 'ORDER';

  static MyRepairRecord fromJson(Map<String, dynamic> j) => MyRepairRecord(
        id: (j['id'] as num).toInt(),
        stationName: (j['station_name'] ?? '').toString(),
        instrumentName: (j['instrument_name'] ?? '').toString(),
        instrumentModel: (j['instrument_model'] ?? '').toString(),
        faultTime: (j['fault_time'] ?? '').toString(),
        durationMinutes: (j['duration_minutes'] as num?)?.toInt(),
        faultBrief: (j['fault_brief'] ?? '').toString(),
        submitTime: (j['submit_time'] ?? '').toString(),
        source: (j['source'] ?? '').toString(),
      );
}

/// 附录E 检修记录数据源：app-service `/forms/**`
class RepairRepository {
  RepairRepository(this._dio);

  final Dio _dio;

  Future<List<RepairStation>> stations() async {
    final Object? data = await _get('/forms/stations');
    if (data is! List) return const <RepairStation>[];
    return data
        .whereType<Map<String, dynamic>>()
        .map(RepairStation.fromJson)
        .toList(growable: false);
  }

  Future<List<RepairDevice>> options(int stationId) async {
    final Object? data = await _get('/forms/repair/options', <String, dynamic>{'stationId': stationId});
    if (data is! List) return const <RepairDevice>[];
    return data
        .whereType<Map<String, dynamic>>()
        .map(RepairDevice.fromJson)
        .toList(growable: false);
  }

  /// 提交检修记录，返回 { id, durationMinutes }
  Future<Map<String, dynamic>> submit({
    required int stationId,
    required int instrumentId,
    required DateTime faultTime,
    required String faultCause,
    required String processResult,
    required DateTime resumeTime,
    Map<String, Object?>? location,
  }) async {
    try {
      final Response<Map<String, dynamic>> res = await _dio.post<Map<String, dynamic>>(
        '/forms/repair',
        data: <String, dynamic>{
          'stationId': stationId,
          'instrumentId': instrumentId,
          'faultTime': _fmt(faultTime),
          'faultCause': faultCause,
          'processResult': processResult,
          'resumeTime': _fmt(resumeTime),
          'location': ?location,
        },
      );
      _assertOk(res.data);
      final Object? data = res.data?['data'];
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  Future<Map<String, dynamic>> mine({int page = 1, int size = 20}) async {
    final Object? data = await _get('/forms/repair/mine', <String, dynamic>{'page': page, 'size': size});
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  Future<List<MyRepairRecord>> mineList({int page = 1, int size = 20}) async {
    final Map<String, dynamic> data = await mine(page: page, size: size);
    final Object? list = data['list'];
    if (list is! List) return const <MyRepairRecord>[];
    return list
        .whereType<Map<String, dynamic>>()
        .map(MyRepairRecord.fromJson)
        .toList(growable: false);
  }

  // ------------------------------------------------------------------ 内部

  Future<Object?> _get(String path, [Map<String, dynamic>? query]) async {
    try {
      final Response<Map<String, dynamic>> res =
          await _dio.get<Map<String, dynamic>>(path, queryParameters: query);
      _assertOk(res.data);
      return res.data?['data'];
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  /// 后端业务失败返回 HTTP 200 + {code:400,message}，必须显式检查
  void _assertOk(Map<String, dynamic>? body) {
    final Object? code = body?['code'];
    if (code is num && code != 0) {
      throw ApiException((body?['message'] ?? '提交失败').toString());
    }
  }

  ApiException _toApiException(DioException e) {
    final Object? body = e.response?.data;
    if (body is Map && body['message'] != null) {
      return ApiException(body['message'].toString());
    }
    return ApiException.fromDio(e);
  }

  static String _fmt(DateTime t) {
    String p(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${p(t.month)}-${p(t.day)} ${p(t.hour)}:${p(t.minute)}:${p(t.second)}';
  }
}

final Provider<RepairRepository> repairRepositoryProvider = Provider<RepairRepository>(
  (Ref ref) => RepairRepository(ref.watch(dioProvider)),
);
