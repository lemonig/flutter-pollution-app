import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../domain/alarm_check_data.dart';
import '../domain/candidate_check.dart';
import '../domain/episode_timeline.dart';
import '../domain/todo_order.dart';

/// 工单数据源：app-service `/orders/**`
class OrderRepository {
  OrderRepository(this._dio);

  final Dio _dio;

  Future<List<TodoOrder>> todo({String scope = 'mine'}) async {
    try {
      final Response<Map<String, dynamic>> res = await _dio.get<Map<String, dynamic>>(
        '/orders/todo',
        queryParameters: <String, dynamic>{'scope': scope},
      );
      final Object? data = res.data?['data'];
      if (data is! List) return const <TodoOrder>[];
      return data
          .whereType<Map<String, dynamic>>()
          .map(TodoOrder.fromJson)
          .toList(growable: false);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// 接单走 [GeoRepository.accept]（要带定位），这里不再保留无参版本，
  /// 避免有人绕开定位校验直接调旧接口。

  /// 候选核查记录：本站点 + 本因子 + 接单之后；不合格的也会返回，前端置灰
  Future<List<CandidateCheck>> candidateChecks(int orderId) async {
    try {
      final Response<Map<String, dynamic>> res =
          await _dio.get<Map<String, dynamic>>('/orders/$orderId/candidate-checks');
      final Object? data = res.data?['data'];
      if (data is! List) return const <CandidateCheck>[];
      return data
          .whereType<Map<String, dynamic>>()
          .map(CandidateCheck.fromJson)
          .toList(growable: false);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// 工单关联的核查 + 校准过程值（顶部折叠面板）
  Future<EpisodeTimeline> episodeTimeline(int orderId) async {
    try {
      final Response<Map<String, dynamic>> res =
          await _dio.get<Map<String, dynamic>>('/orders/$orderId/episode-timeline');
      final Map<String, dynamic>? data = res.data?['data'] as Map<String, dynamic>?;
      if (data == null) return const EpisodeTimeline();
      return EpisodeTimeline.fromJson(data);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// 附录D 标样核查工单的「报警数据」：触发派单的复测核查 + 首轮不合格后的 3020 校准。
  /// 仅 ruleCode=2062 的工单调用；其它工单后端返回 null → [AlarmCheckData.empty]。
  Future<AlarmCheckData> alarmData(int orderId) async {
    try {
      final Response<Map<String, dynamic>> res =
          await _dio.get<Map<String, dynamic>>('/orders/$orderId/alarm-data');
      final Map<String, dynamic>? data = res.data?['data'] as Map<String, dynamic>?;
      if (data == null) return AlarmCheckData.empty;
      return AlarmCheckData.fromJson(data);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// 办结：现场情况 + 原因分类 + 对应附表；标样核查工单还要认领核查记录（checkId）
  Future<Map<String, dynamic>> finish(
    int orderId, {
    int? checkId,
    String? faultCategory,
    required String handleProcess,
    Map<String, Object?>? form,
    String? photos,
  }) async {
    try {
      final Response<Map<String, dynamic>> res = await _dio.post<Map<String, dynamic>>(
        '/orders/$orderId/finish',
        data: <String, dynamic>{
          // 普通报警工单没有核查记录，不传 check_id
          'check_id': ?checkId,
          if (faultCategory != null && faultCategory.isNotEmpty)
            'fault_category': faultCategory,
          'handle_process': handleProcess,
          if (photos != null && photos.isNotEmpty) 'photos': photos,
          'form': ?form,
        },
      );
      final Map<String, dynamic>? data = res.data?['data'] as Map<String, dynamic>?;
      return data ?? <String, dynamic>{};
    } on DioException catch (e) {
      // 业务校验失败后端返回 {code:400,message}，要把 message 透出给用户
      final Object? body = e.response?.data;
      if (body is Map && body['message'] != null) {
        throw ApiException(body['message'].toString());
      }
      throw ApiException.fromDio(e);
    }
  }
}

final Provider<OrderRepository> orderRepositoryProvider = Provider<OrderRepository>(
  (Ref ref) => OrderRepository(ref.watch(dioProvider)),
);

/// 待办列表（下拉刷新 / 接单后 invalidate 即可重新拉取）
final FutureProvider<List<TodoOrder>> todoOrdersProvider =
    FutureProvider<List<TodoOrder>>((Ref ref) {
  return ref.watch(orderRepositoryProvider).todo();
});
