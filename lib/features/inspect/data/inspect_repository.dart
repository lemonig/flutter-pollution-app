import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/location_service.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../todo/domain/todo_order.dart';
import '../domain/inspect_sheet.dart';

/// 「发起巡检」站点：我的站点 + 绑定模板 + 今日巡检单（站一日一单）
class InspectStation {
  const InspectStation({
    required this.id,
    required this.name,
    required this.templateEnabled,
    required this.manualCnt,
    this.planId,
    this.templateId,
    this.templateName,
    this.todayDispatchId,
    this.todayTaskNumber,
    this.todayTaskStatus,
  });

  final int id;
  final String name;
  final int? planId;
  final int? templateId;
  final String? templateName;
  final bool templateEnabled;
  final int manualCnt;

  /// 今日巡检单（站一日一单；不分来源：计划下发/主动发起都在内）
  final int? todayDispatchId;
  final String? todayTaskNumber;
  final int? todayTaskStatus;

  /// 可发起：绑定了启用中的模板且模板里有启用中的人工项
  bool get canInitiate => planId != null && templateEnabled && manualCnt > 0;

  bool get hasToday => todayDispatchId != null;

  static int? _toInt(Object? v) => (v as num?)?.toInt();

  factory InspectStation.fromJson(Map<String, dynamic> json) {
    return InspectStation(
      id: (json['id'] as num).toInt(),
      name: json['name']?.toString() ?? '',
      planId: _toInt(json['plan_id']),
      templateId: _toInt(json['template_id']),
      templateName: json['template_name']?.toString(),
      templateEnabled: json['template_enabled'] == null
          ? false
          : (json['template_enabled'] == 1 || json['template_enabled'] == true),
      manualCnt: _toInt(json['manual_cnt']) ?? 0,
      todayDispatchId: _toInt(json['today_dispatch_id']),
      todayTaskNumber: json['today_task_number']?.toString(),
      todayTaskStatus: _toInt(json['today_task_status']),
    );
  }
}

/// 巡检单数据源：app-service `/inspect/**`
class InspectRepository {
  InspectRepository(this._dio);

  final Dio _dio;

  /// 「发起巡检」站点列表（运维只看自己负责的站点）
  Future<List<InspectStation>> stations() async {
    final Object? data = await _get('/inspect/stations');
    if (data is! List) return const <InspectStation>[];
    return data
        .whereType<Map<String, dynamic>>()
        .map(InspectStation.fromJson)
        .toList(growable: false);
  }

  /// 主动发起巡检：按站点建巡检工单（同站点进行中只允许一张，重复调用回显已有单）。
  /// 返回 /orders/todo 同形状的工单行，可直接 TodoOrder.fromJson 打开巡检单。
  ///
  /// [location] 是到站打卡位置（「填报」入口先打卡再建单）：带上后服务端按接单同一套规则校验，
  /// 通过则写进工单的接单位置列；围栏不过时抛 code = LOCATION_* 的 ApiException。
  Future<TodoOrder> initiate(int stationId, {AmapFix? location}) async {
    final Map<String, dynamic> data = await _postPath(
      '/inspect/stations/$stationId/order',
      // 键名与接单接口（/orders/{id}/accept）的请求体一致
      body: location == null
          ? null
          : <String, Object?>{
              'longitude': location.longitude,
              'latitude': location.latitude,
              'accuracy': location.accuracy,
              'address': location.displayAddress,
              'coordType': 'GCJ02',
            },
    );
    return TodoOrder.fromJson(data);
  }

  /// 巡检单明细：工单头 + 每台仪器一张表 + 统计
  Future<InspectSheetData> order(int dispatchId) async {
    final Object? data = await _get('/inspect/orders/$dispatchId');
    if (data is! Map<String, dynamic>) {
      throw const ApiException('巡检单不存在', type: ApiErrorType.notFound);
    }
    return InspectSheetData.fromJson(data);
  }

  /// 暂存勾选内容（工单保持处理中）。
  /// reports：每台仪器的「本月巡检情况小结」（deviceId + summary）；
  /// 「异常情况处理记录」由服务端按该仪器 × 项的处理记录自动汇总，不单独上报。
  Future<Map<String, dynamic>> save(
    int dispatchId, {
    required List<Map<String, dynamic>> results,
    required List<Map<String, dynamic>> reports,
  }) async {
    return _post('/inspect/orders/$dispatchId/save', results: results, reports: reports);
  }

  /// 提交巡检单（校验通过后办结工单）。
  /// 还有未检查项时服务端返回 code=UNCHECKED_REMAIN 的业务异常，由页面弹确认后带 confirm 重发。
  Future<Map<String, dynamic>> submit(
    int dispatchId, {
    required List<Map<String, dynamic>> results,
    required List<Map<String, dynamic>> reports,
    bool confirm = false,
  }) async {
    return _post('/inspect/orders/$dispatchId/submit',
        results: results, reports: reports, confirm: confirm);
  }

  /// 我提交过的巡检单
  Future<List<MyInspectOrder>> mineList({int page = 1, int size = 20}) async {
    final Object? data =
        await _get('/inspect/mine', <String, dynamic>{'page': page, 'size': size});
    if (data is! Map<String, dynamic>) return const <MyInspectOrder>[];
    final Object? list = data['list'];
    if (list is! List) return const <MyInspectOrder>[];
    return list
        .whereType<Map<String, dynamic>>()
        .map(MyInspectOrder.fromJson)
        .toList(growable: false);
  }

  // ------------------------------------------------------------------ 内部

  Future<Map<String, dynamic>> _post(
    String path, {
    required List<Map<String, dynamic>> results,
    required List<Map<String, dynamic>> reports,
    bool confirm = false,
  }) async {
    try {
      final Response<Map<String, dynamic>> res = await _dio.post<Map<String, dynamic>>(
        path,
        data: <String, dynamic>{
          'results': results,
          'reports': reports,
          'confirm': confirm,
        },
      );
      _assertOk(res.data);
      final Object? data = res.data?['data'];
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<Object?> _get(String path, [Map<String, dynamic>? query]) async {
    try {
      final Response<Map<String, dynamic>> res =
          await _dio.get<Map<String, dynamic>>(path, queryParameters: query);
      _assertOk(res.data);
      return res.data?['data'];
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// POST（主动发起巡检），返回 data 节点；[body] 非空时作为 JSON 请求体
  Future<Map<String, dynamic>> _postPath(String path, {Map<String, Object?>? body}) async {
    try {
      final Response<Map<String, dynamic>> res = await _dio.post<Map<String, dynamic>>(
        path,
        data: body,
      );
      _assertOk(res.data);
      final Object? data = res.data?['data'];
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// 后端业务失败返回 HTTP 200 + {code:400,message,data?}，必须显式检查。
  /// data.error（如 UNCHECKED_REMAIN）带出来供页面分支。
  void _assertOk(Map<String, dynamic>? body) {
    if (body == null) {
      throw const ApiException('响应为空', type: ApiErrorType.unknown);
    }
    final dynamic code = body['code'];
    if (code is num && code == 0) return;
    final String message = (body['message'] ?? '操作失败，请稍后重试').toString();
    String? errCode;
    final dynamic data = body['data'];
    if (data is Map && data['error'] != null) {
      errCode = data['error'].toString();
    }
    throw ApiException(message, code: errCode ?? code?.toString());
  }
}

final Provider<InspectRepository> inspectRepositoryProvider =
    Provider<InspectRepository>((Ref ref) => InspectRepository(ref.watch(dioProvider)));

final FutureProvider<List<InspectStation>> inspectStationsProvider =
    FutureProvider<List<InspectStation>>((Ref ref) {
  return ref.watch(inspectRepositoryProvider).stations();
});
