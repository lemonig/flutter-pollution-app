import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../domain/my_station.dart';

/// 我的站点数据源：app-service `/stations/mine`（运维=授权站点，管理员=全部）。
class MyStationRepository {
  MyStationRepository(this._dio);

  final Dio _dio;

  Future<List<MyStation>> mine() async {
    try {
      final Response<Map<String, dynamic>> res =
          await _dio.get<Map<String, dynamic>>('/stations/mine');
      final Object? data = res.data?['data'];
      if (data is! List) return const <MyStation>[];
      return data
          .whereType<Map<String, dynamic>>()
          .map(MyStation.fromJson)
          .toList(growable: false);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}

final Provider<MyStationRepository> myStationRepositoryProvider =
    Provider<MyStationRepository>(
      (Ref ref) => MyStationRepository(ref.watch(dioProvider)),
    );

/// 我运维的站点列表（下拉刷新 invalidate 即可重新拉取）
final FutureProvider<List<MyStation>> myStationsProvider =
    FutureProvider<List<MyStation>>((Ref ref) {
      return ref.watch(myStationRepositoryProvider).mine();
    });
