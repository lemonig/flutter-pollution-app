import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/location_service.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import 'repair_repository.dart' show RepairStation, RepairDevice;

/// 我的试剂更换记录（列表行）
class MyConsumableRecord {
  const MyConsumableRecord({
    required this.id,
    required this.stationName,
    required this.instrumentName,
    required this.itemName,
    required this.specModel,
    required this.qty,
    required this.unit,
    required this.changeTime,
    required this.source,
  });

  final int id;
  final String stationName;
  final String instrumentName;
  final String itemName;
  final String specModel;
  final String qty;
  final String unit;
  final String changeTime;

  /// APP = 主动填报，ORDER = 工单办结
  final String source;

  bool get fromOrder => source == 'ORDER';

  static MyConsumableRecord fromJson(Map<String, dynamic> j) => MyConsumableRecord(
        id: (j['id'] as num).toInt(),
        stationName: (j['station_name'] ?? '').toString(),
        instrumentName: (j['instrument_name'] ?? '').toString(),
        itemName: (j['item_name'] ?? '').toString(),
        specModel: (j['spec_model'] ?? '').toString(),
        qty: (j['qty'] ?? '').toString(),
        unit: (j['unit'] ?? '').toString(),
        changeTime: (j['change_time'] ?? '').toString(),
        source: (j['source'] ?? 'APP').toString(),
      );
}

/// 附录F 试剂更换数据源：app-service `/forms/**`
class ConsumableRepository {
  ConsumableRepository(this._dio);

  final Dio _dio;

  Future<List<RepairStation>> stations() async {
    final Object? data = await _get('/forms/stations');
    if (data is! List) return const <RepairStation>[];
    return data
        .whereType<Map<String, dynamic>>()
        .map(RepairStation.fromJson)
        .toList(growable: false);
  }

  /// 仪器下拉：name + model（与检修表单同一份台账查询）
  Future<List<RepairDevice>> instruments(int stationId) async {
    final Object? data =
        await _get('/forms/consumable/options', <String, dynamic>{'stationId': stationId});
    if (data is! List) return const <RepairDevice>[];
    return data
        .whereType<Map<String, dynamic>>()
        .map(RepairDevice.fromJson)
        .toList(growable: false);
  }

  /// 提交试剂更换。更换时间不由客户端传，服务端取提交时间。
  /// [location] 是进表单前的到站打卡位置，服务端按接单同一套规则校验后随记录落库。
  Future<Map<String, dynamic>> submit({
    required int stationId,
    String? instrumentName,
    String? specModel,
    required String itemName,
    num? qty,
    String? unit,
    String? reason,
    AmapFix? location,
  }) async {
    try {
      final Response<Map<String, dynamic>> res = await _dio.post<Map<String, dynamic>>(
        '/forms/consumable',
        data: <String, dynamic>{
          'stationId': stationId,
          'instrumentName': ?instrumentName,
          'specModel': ?specModel,
          'itemName': itemName,
          'qty': ?qty,
          'unit': ?unit,
          'reason': ?reason,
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

  Future<List<MyConsumableRecord>> mineList({int page = 1, int size = 20}) async {
    final Object? data =
        await _get('/forms/consumable/mine', <String, dynamic>{'page': page, 'size': size});
    if (data is! Map<String, dynamic>) return const <MyConsumableRecord>[];
    final Object? list = data['list'];
    if (list is! List) return const <MyConsumableRecord>[];
    return list
        .whereType<Map<String, dynamic>>()
        .map(MyConsumableRecord.fromJson)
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

final Provider<ConsumableRepository> consumableRepositoryProvider =
    Provider<ConsumableRepository>((Ref ref) => ConsumableRepository(ref.watch(dioProvider)));
