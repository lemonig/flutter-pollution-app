import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/location_service.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import 'repair_repository.dart' show RepairStation;

/// 我的废液清单记录（列表行）
class MyWasteLiquidRecord {
  const MyWasteLiquidRecord({
    required this.id,
    required this.stationName,
    required this.recordDate,
    required this.wasteType,
    required this.currentQtyL,
    required this.currentQtyBarrel,
    required this.outQtyL,
    required this.outQtyBarrel,
    required this.source,
  });

  final int id;
  final String stationName;
  final String recordDate;
  final String wasteType;
  final String currentQtyL;
  final String currentQtyBarrel;
  final String outQtyL;
  final String outQtyBarrel;

  /// APP = 主动填报（当前仅此来源，预留工单扩展）
  final String source;

  static MyWasteLiquidRecord fromJson(Map<String, dynamic> j) =>
      MyWasteLiquidRecord(
        id: (j['id'] as num).toInt(),
        stationName: (j['station_name'] ?? '').toString(),
        recordDate: (j['record_date'] ?? '').toString(),
        wasteType: (j['waste_type'] ?? '').toString(),
        currentQtyL: (j['current_qty_l'] ?? '').toString(),
        currentQtyBarrel: (j['current_qty_barrel'] ?? '').toString(),
        outQtyL: (j['out_qty_l'] ?? '').toString(),
        outQtyBarrel: (j['out_qty_barrel'] ?? '').toString(),
        source: (j['source'] ?? 'APP').toString(),
      );
}

/// 废液收集、存储、转移清单数据源：app-service `/forms/waste-liquid/**`
class WasteLiquidRepository {
  WasteLiquidRepository(this._dio);

  final Dio _dio;

  Future<List<RepairStation>> stations() async {
    final Object? data = await _get('/forms/stations');
    if (data is! List) return const <RepairStation>[];
    return data
        .whereType<Map<String, dynamic>>()
        .map(RepairStation.fromJson)
        .toList(growable: false);
  }

  /// 提交废液清单。提交人由服务端取 token 对应用户。
  /// [location] 是进表单前的到站打卡位置，服务端按接单同一套规则校验后随记录落库。
  Future<Map<String, dynamic>> submit({
    required int stationId,
    required String recordDate,
    required List<String> wasteTypes,
    num? currentQtyL,
    num? currentQtyBarrel,
    num? outQtyL,
    num? outQtyBarrel,
    AmapFix? location,
  }) async {
    try {
      final Response<Map<String, dynamic>> res = await _dio.post<Map<String, dynamic>>(
        '/forms/waste-liquid',
        data: <String, dynamic>{
          'stationId': stationId,
          'recordDate': recordDate,
          'wasteTypes': wasteTypes,
          'currentQtyL': ?currentQtyL,
          'currentQtyBarrel': ?currentQtyBarrel,
          'outQtyL': ?outQtyL,
          'outQtyBarrel': ?outQtyBarrel,
          'location': ?location?.toLocationPayload(),
        },
      );
      _assertOk(res.data);
      final Object? data = res.data?['data'];
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  Future<List<MyWasteLiquidRecord>> mineList({int page = 1, int size = 20}) async {
    final Object? data =
        await _get('/forms/waste-liquid/mine', <String, dynamic>{'page': page, 'size': size});
    if (data is! Map<String, dynamic>) return const <MyWasteLiquidRecord>[];
    final Object? list = data['list'];
    if (list is! List) return const <MyWasteLiquidRecord>[];
    return list
        .whereType<Map<String, dynamic>>()
        .map(MyWasteLiquidRecord.fromJson)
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
}

final Provider<WasteLiquidRepository> wasteLiquidRepositoryProvider =
    Provider<WasteLiquidRepository>(
        (Ref ref) => WasteLiquidRepository(ref.watch(dioProvider)));
