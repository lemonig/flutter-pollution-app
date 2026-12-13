import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/features/reminder/data/reminder_repository.dart';
import 'package:water_ops_app/features/station/data/station_repository.dart';
import 'package:water_ops_app/features/todo/data/geo_repository.dart';
import 'package:water_ops_app/features/todo/data/order_repository.dart';

/// 本地 Mock 后端冒烟测试。
///
/// 目的：证明 App 侧**真实的 Repository、真实的模型反序列化**能解析 Mock 数据，
/// 而不是证明 Mock 服务本身对不对（那是服务的事）。
///
/// 前置：
///   cd tools/mock_server && python3 mock_server.py &
///
/// 运行：
///   flutter test test/mock_backend_smoke_test.dart
///
/// Mock 未启动时给出明确的失败原因（而不是让用例误判为"通过"）。
void main() {
  const String baseUrl = String.fromEnvironment(
    'MOCK_BASE_URL',
    defaultValue: 'http://127.0.0.1:18080/api/app/v1',
  );

  late Dio dio;

  setUpAll(() async {
    dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 3),
        receiveTimeout: const Duration(seconds: 5),
        responseType: ResponseType.json,
      ),
    );
    try {
      await dio.get<Map<String, dynamic>>('/orders/todo');
    } on Object catch (e) {
      fail(
        'Mock 服务不可达（$baseUrl）：$e\n'
        '请先启动：cd tools/mock_server && python3 mock_server.py',
      );
    }
  });

  group('Mock 后端契约', () {
    test('登录返回 access_token 与 user', () async {
      final Response<Map<String, dynamic>> res =
          await dio.post<Map<String, dynamic>>(
        '/auth/login',
        data: <String, dynamic>{'account': 'wry', 'password': 'lj123456'},
      );
      final Map<String, dynamic> data =
          res.data!['data'] as Map<String, dynamic>;
      expect(data['access_token'], isA<String>());
      expect((data['user'] as Map)['name'], '沈石');
      expect((data['user'] as Map)['role'], 'operator');

      // 带 token 再请求，确认鉴权头不报错
      dio.options.headers['Authorization'] = 'Bearer ${data['access_token']}';
    });

    test('待办列表能被 TodoOrder 解析', () async {
      final OrderRepository repo = OrderRepository(dio);
      final orders = await repo.todo();
      expect(orders, isNotEmpty);
      expect(orders.first.id, greaterThan(0));
      expect(orders.first.statusLabel, isNotEmpty);
      // 覆盖三类工单判别逻辑，确保枚举分支不会抛
      for (final order in orders) {
        expect(order.taskNumber, isNotEmpty);
        expect(order.stationName, isNotNull);
      }
    });

    test('提醒列表能被 AlarmReminder 解析', () async {
      final ReminderRepository repo = ReminderRepository(dio);
      final reminders = await repo.alarms();
      expect(reminders, isNotEmpty);
      expect(reminders.first.id, greaterThan(0));
      expect(reminders.first.dispatchStatusLabel, isNotEmpty);
    });

    test('我的站点能被 MyStation 解析', () async {
      final MyStationRepository repo = MyStationRepository(dio);
      final stations = await repo.mine();
      expect(stations, isNotEmpty);
      expect(stations.first.name, isNotEmpty);
      expect(stations.first.statusLabel, isNotEmpty);
    });

    test('定位判定返回距离与范围', () async {
      final GeoRepository repo = GeoRepository(dio);
      final check = await repo.check(
        stationId: 101,
        longitude: 118.7969,
        latitude: 32.0603,
        accuracy: 12,
      );
      expect(check.station.id, 101);
      expect(check.station.coordConfigured, isTrue);
      expect(check.inRange, isTrue);
      expect(check.distance, isNotNull);
    });

    test('超距接单被拒绝并带上 OUT_OF_RANGE', () async {
      final GeoRepository repo = GeoRepository(dio);
      await expectLater(
        repo.accept(
          orderId: 436690,
          longitude: 118.7969,
          latitude: 32.0603,
          accuracy: 12,
        ),
        throwsA(isA<AcceptRejected>()),
      );
    });
  });
}
