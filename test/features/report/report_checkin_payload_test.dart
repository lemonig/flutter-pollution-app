import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/core/location/location_service.dart';
import 'package:water_ops_app/features/inspect/data/inspect_repository.dart';
import 'package:water_ops_app/features/report/data/consumable_repository.dart';
import 'package:water_ops_app/features/report/data/repair_repository.dart';
import 'package:water_ops_app/features/report/data/standard_sample_repository.dart';
import 'package:water_ops_app/features/report/data/waste_liquid_repository.dart';
import 'package:water_ops_app/features/report/data/water_compare_repository.dart';
import 'package:water_ops_app/features/todo/domain/todo_order.dart';

import '../../support/fake_api.dart';

/// 主动填报的到站打卡位置怎么上送：6 张单的请求体口径都盯住。
/// （附录B 走工单的接单位置；附录E~I 走记录自己的位置列。）
void main() {
  /// 定位成功那一刻（LocationService.locate 记下的取点时间）
  final DateTime taken = DateTime(2026, 12, 10, 9, 30);

  final AmapFix fix = AmapFix(
    longitude: 118.75,
    latitude: 32.05,
    accuracy: 12.5,
    address: '江苏省南京市XX路',
    locationDescribe: 'XX路YY号附近',
    time: taken,
  );

  /// 与后端 LocationPayload 的键名一一对应；地址取展示地址（路名 + 附近）
  final Map<String, Object?> payload = <String, Object?>{
    'lng': 118.75,
    'lat': 32.05,
    'accuracy': 12.5,
    'address': 'XX路YY号附近',
    'time': taken.millisecondsSinceEpoch,
  };

  group('AmapFix.toLocationPayload', () {
    test('键名与后端一致，地址取展示地址，带打卡取点时间', () {
      expect(fix.toLocationPayload(), payload);
    });

    test('没有逆地理地址时用经纬度文本', () {
      const AmapFix bare = AmapFix(longitude: 1.5, latitude: 2.5, accuracy: 0);
      expect(bare.toLocationPayload()['address'], '1.500000, 2.500000');
    });

    test('没有取点时间就不带 time 键（服务端按提交时刻留档）', () {
      const AmapFix noTime = AmapFix(longitude: 118.75, latitude: 32.05, accuracy: 12.5);
      expect(noTime.toLocationPayload().containsKey('time'), isFalse);
    });
  });

  group('附录E~I：提交体带 location', () {
    late FakeApiAdapter api;

    setUp(() {
      api = FakeApiAdapter(data: <String, Object?>{
        '/forms/repair': <String, Object?>{'id': 1, 'durationMinutes': 120},
        '/forms/consumable': <String, Object?>{'id': 2, 'changeTime': '2026-12-10 10:00:00'},
        '/forms/standard-sample': <String, Object?>{'id': 3, 'changeTime': '2026-12-10 10:00:00'},
        '/forms/waste-liquid': <String, Object?>{'id': 4, 'recordDate': '2026-12-10'},
        '/forms/water-compare/save': <String, Object?>{'id': 5, 'status': 'DRAFT'},
      });
    });

    test('附录E：从「站点名占位」换成真实打卡坐标', () async {
      await RepairRepository(api.dio).submit(
        stationId: 82,
        instrumentId: 1,
        faultTime: DateTime(2026, 12, 10, 9),
        faultCause: '进样泵不吸液',
        processResult: '更换密封圈',
        resumeTime: DateTime(2026, 12, 10, 11),
        location: fix.toLocationPayload(),
      );
      final Map<Object?, Object?> body =
          api.bodiesOf('/forms/repair').single as Map<Object?, Object?>;
      expect(body['stationId'], 82);
      expect(body['location'], payload);
    });

    test('附录F 试剂更换', () async {
      await ConsumableRepository(api.dio).submit(stationId: 82, itemName: '氨氮试剂', location: fix);
      expect(api.bodiesOf('/forms/consumable').single, containsPair('location', payload));
    });

    test('附录G 标准样品更换', () async {
      await StandardSampleRepository(api.dio).submit(
        stationId: 82,
        instrumentName: '氨氮水质自动分析仪',
        itemName: '氨氮标准样品',
        changeTime: '2026-12-10 10:00:00',
        location: fix,
      );
      expect(api.bodiesOf('/forms/standard-sample').single, containsPair('location', payload));
    });

    test('附录I 废液清单', () async {
      await WasteLiquidRepository(api.dio).submit(
        stationId: 82,
        recordDate: '2026-12-10',
        wasteTypes: const <String>['氨氮'],
        currentQtyL: 1,
        outQtyL: 1,
        location: fix,
      );
      expect(api.bodiesOf('/forms/waste-liquid').single, containsPair('location', payload));
    });

    test('附录H：新建记录带位置；续编草稿 / 补填不带（不再定位）', () async {
      final WaterCompareRepository repo = WaterCompareRepository(api.dio);
      await repo.save(
        stationId: 82,
        compareDate: '2026-12-10',
        submit: true,
        items: const <Map<String, dynamic>>[],
        location: fix.toLocationPayload(),
      );
      await repo.save(
        id: 5,
        stationId: 82,
        compareDate: '2026-12-10',
        submit: false,
        items: const <Map<String, dynamic>>[],
      );
      final List<Object?> bodies = api.bodiesOf('/forms/water-compare/save');
      expect(bodies.first, containsPair('location', payload));
      expect(bodies.last, isNot(contains('location')));
    });
  });

  group('附录B：主动发起巡检', () {
    late FakeApiAdapter api;

    setUp(() {
      api = FakeApiAdapter(data: <String, Object?>{
        '/inspect/stations/82/order': <String, Object?>{
          'id': 7,
          'task_number': 'njwrysyz-xj-20261210-000001',
          'task_type': '巡检工单',
          'task_status': 1,
          'station_id': 82,
          'station_name': '南京污染源试用站',
        },
      });
    });

    test('带打卡位置：请求体与接单接口（/orders/{id}/accept）同一个键名', () async {
      final TodoOrder order = await InspectRepository(api.dio).initiate(82, location: fix);
      expect(order.id, 7);
      expect(api.requests.single.method, 'POST');
      expect(api.requests.single.body, <String, Object?>{
        'longitude': 118.75,
        'latitude': 32.05,
        'accuracy': 12.5,
        'address': 'XX路YY号附近',
        'coordType': 'GCJ02',
      });
    });

    test('不带位置：保持无请求体（只有服务端开关放开时才会放行）', () async {
      await InspectRepository(api.dio).initiate(82);
      expect(api.requests.single.body, isNull);
    });
  });
}
