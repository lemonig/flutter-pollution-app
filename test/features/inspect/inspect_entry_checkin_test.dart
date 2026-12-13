import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/features/inspect/data/inspect_repository.dart';
import 'package:water_ops_app/features/inspect/presentation/inspect_entry_page.dart';
import 'package:water_ops_app/features/todo/data/geo_repository.dart';

import '../../support/fake_api.dart';
import '../../support/fake_geo.dart';
import '../../support/fakes.dart';
import '../../support/harness.dart';

/// 附录B 的「填报」入口：点站点先到站打卡（与「待办 → 确认接单」同一个打卡页），
/// 通过才建单 / 进巡检单。已同意过定位说明，所以不经过弹窗。
void main() {
  Map<String, Object?> station({int? todayDispatchId, int? todayTaskStatus}) =>
      <String, Object?>{
        'id': 82,
        'name': '南京污染源试用站',
        'plan_id': 1,
        'template_id': 1,
        'template_name': '标准巡检模板（附录B）',
        'template_enabled': 1,
        'manual_cnt': 17,
        'today_dispatch_id': todayDispatchId,
        'today_task_status': todayTaskStatus,
      };

  const Map<String, Object?> createdOrder = <String, Object?>{
    'id': 7,
    'task_number': 'njwrysyz-xj-20261210-000001',
    'task_type': '巡检工单',
    'task_status': 1,
    'station_id': 82,
    'station_name': '南京污染源试用站',
  };

  const Map<String, Object?> sheet = <String, Object?>{
    'order': <String, Object?>{
      'dispatch_id': 7,
      'task_status': 1,
      'task_number': 'njwrysyz-xj-20261210-000001',
      'station_name': '南京污染源试用站',
      'plan_date': '2026-12-10',
      'template_name': '标准巡检模板（附录B）',
    },
    'sheets': <Object?>[],
    'stats': <String, Object?>{'total': 0, 'checked': 0, 'normal': 0, 'abnormal': 0, 'unchecked': 0},
  };

  /// 与接单接口（/orders/{id}/accept）同一个键名的到站打卡位置
  const Map<String, Object?> acceptLocation = <String, Object?>{
    'longitude': 118.75,
    'latitude': 32.05,
    'accuracy': 12.0,
    'address': '南京路 1 号附近',
    'coordType': 'GCJ02',
  };

  Future<FakeApiAdapter> pumpEntry(
    WidgetTester tester, {
    required Map<String, Object?> station,
    Map<String, Object> errors = const <String, Object>{},
  }) async {
    final FakeApiAdapter api = FakeApiAdapter(
      data: <String, Object?>{
        '/inspect/stations': <Object?>[station],
        '/inspect/stations/82/order': createdOrder,
        '/inspect/orders/7': sheet,
      },
      errors: errors,
    );
    final InMemorySettingsStore settings = InMemorySettingsStore()
      ..reportLocationConsentAccepted = true;
    await tester.pumpWidget(
      pushHost(
        overrides: <Override>[
          ...baseOverrides(settings: settings),
          inspectRepositoryProvider.overrideWithValue(InspectRepository(api.dio)),
          geoRepositoryProvider.overrideWithValue(FakeGeoRepository()),
        ],
        page: const InspectEntryPage(),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    return api;
  }

  List<RecordedRequest> createCalls(FakeApiAdapter api) =>
      api.requests.where((RecordedRequest r) => r.path == '/inspect/stations/82/order').toList();

  checkinTest('今天还没有巡检单：点站点先到站打卡，确认那一刻带位置建单，再进巡检单', (WidgetTester tester) async {
    final FakeApiAdapter api = await pumpEntry(tester, station: station());
    expect(find.text('到站打卡后发起巡检'), findsOneWidget);

    await tester.tap(find.text('南京污染源试用站'));
    await tester.pumpAndSettle();

    // 打卡页：与接单同一个页面
    expect(find.text('确认填报'), findsOneWidget);
    expect(find.text('附录B 巡检维护'), findsOneWidget);
    expect(createCalls(api), isEmpty); // 打卡通过之前不建单

    await tester.tap(find.text('开始填报'));
    await tester.pumpAndSettle();

    expect(createCalls(api).single.method, 'POST');
    expect(createCalls(api).single.body, acceptLocation);
    expect(find.text('巡检单'), findsOneWidget); // 进了巡检单
    expect(find.text('确认填报'), findsNothing);
  });

  checkinTest('今日单进行中：照常打卡，但不重复建单，直接续填', (WidgetTester tester) async {
    final FakeApiAdapter api =
        await pumpEntry(tester, station: station(todayDispatchId: 7, todayTaskStatus: 1));
    expect(find.text('到站打卡后继续填写'), findsOneWidget);

    await tester.tap(find.text('南京污染源试用站'));
    await tester.pumpAndSettle();
    expect(find.text('确认填报'), findsOneWidget);

    await tester.tap(find.text('开始填报'));
    await tester.pumpAndSettle();

    expect(createCalls(api), isEmpty);
    expect(find.text('巡检单'), findsOneWidget);
  });

  checkinTest('今日单已提交：只读回看不算填报，不打卡', (WidgetTester tester) async {
    final FakeApiAdapter api =
        await pumpEntry(tester, station: station(todayDispatchId: 7, todayTaskStatus: 2));
    expect(find.text('点击查看今日巡检单（只读）'), findsOneWidget);

    await tester.tap(find.text('南京污染源试用站'));
    await tester.pumpAndSettle();

    expect(find.text('确认填报'), findsNothing);
    expect(find.text('巡检单（只读）'), findsOneWidget);
    expect(createCalls(api), isEmpty);
  });

  checkinTest('今日单待接单（计划下发）：提示去「待办」接单，不打卡', (WidgetTester tester) async {
    final FakeApiAdapter api =
        await pumpEntry(tester, station: station(todayDispatchId: 7, todayTaskStatus: 0));

    await tester.tap(find.text('南京污染源试用站'));
    await tester.pumpAndSettle();

    expect(find.text('今日巡检工单待接单，请先到「待办」接单后填写'), findsOneWidget);
    expect(find.text('确认填报'), findsNothing);
    expect(createCalls(api), isEmpty);
    await letToastGo(tester);
  });

  checkinTest('服务端判超范围：留在打卡页并提示，不建单成功、不进巡检单', (WidgetTester tester) async {
    final FakeApiAdapter api = await pumpEntry(
      tester,
      station: station(),
      errors: <String, Object>{
        '/inspect/stations/82/order': <String, Object?>{
          'code': 400,
          'message': '不在站点范围之内，请前往站点填报',
          'data': <String, Object?>{
            'error': 'LOCATION_OUT_OF_RANGE',
            'distance': 320,
            'radius': 100,
          },
        },
      },
    );

    await tester.tap(find.text('南京污染源试用站'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始填报'));
    await tester.pumpAndSettle();

    expect(find.text('确认填报'), findsOneWidget);
    expect(find.text('巡检单'), findsNothing);
    expect(find.text('不在站点范围之内，请前往站点填报'), findsWidgets);
    expect(createCalls(api).single.body, acceptLocation);
    await letToastGo(tester);
  });
}
