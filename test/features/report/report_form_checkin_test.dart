import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/core/location/location_service.dart';
import 'package:water_ops_app/features/report/data/consumable_repository.dart';
import 'package:water_ops_app/features/report/data/repair_repository.dart';
import 'package:water_ops_app/features/report/data/waste_liquid_repository.dart';
import 'package:water_ops_app/features/report/data/water_compare_repository.dart';
import 'package:water_ops_app/features/report/presentation/consumable_form_page.dart';
import 'package:water_ops_app/features/report/presentation/repair_form_page.dart';
import 'package:water_ops_app/features/report/presentation/waste_liquid_form_page.dart';
import 'package:water_ops_app/features/report/presentation/water_compare_form_page.dart';

import '../../support/fake_api.dart';
import '../../support/harness.dart';

/// 表单页从「填报」进来时带着到站打卡的站点和位置：站点锁定、位置显示出来、提交时随请求上送。
/// 附录H 从「我的填报」续编草稿是另一条路：不定位、不带位置。
void main() {
  const RepairStation station = RepairStation(id: 82, name: '南京污染源试用站');
  const AmapFix checkin = AmapFix(
    longitude: 118.75,
    latitude: 32.05,
    accuracy: 12,
    locationDescribe: '南京路 1 号附近',
  );

  /// 与后端 LocationPayload 的键名一一对应
  const Map<String, Object?> payload = <String, Object?>{
    'lng': 118.75,
    'lat': 32.05,
    'accuracy': 12.0,
    'address': '南京路 1 号附近',
  };

  const String locationLine = '填报位置：南京路 1 号附近（到站打卡，随记录留档）';

  const List<Map<String, Object?>> devices = <Map<String, Object?>>[
    <String, Object?>{
      'factorId': 7,
      'instrumentId': 1,
      'name': '氨氮水质自动分析仪',
      'model': 'GR-3411',
      'shortName': '氨氮',
    },
  ];

  /// 手机画面但拉高：表单底部的「填报位置」要渲染得出来
  void formTest(String description, Future<void> Function(WidgetTester) body) {
    checkinTest(description, body, logical: const Size(360, 1600));
  }

  Map<Object?, Object?> bodyOf(FakeApiAdapter api, String path) =>
      api.bodiesOf(path).single as Map<Object?, Object?>;

  /// 日期选择器默认确认（今天）
  Future<void> pickToday(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  formTest('附录E 检修记录：站点锁定、显示填报位置，不再是「本期未接入定位」', (WidgetTester tester) async {
    final FakeApiAdapter api = FakeApiAdapter(data: <String, Object?>{
      '/forms/repair/options': devices,
    });
    await tester.pumpWidget(
      pushHost(
        overrides: <Override>[
          ...baseOverrides(),
          repairRepositoryProvider.overrideWithValue(RepairRepository(api.dio)),
        ],
        page: const RepairFormPage(station: station, checkin: checkin),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('南京污染源试用站'), findsOneWidget);
    expect(find.text('站点已按到站打卡锁定'), findsOneWidget);
    expect(find.text(locationLine), findsOneWidget);
    expect(find.textContaining('本期未接入定位'), findsNothing);
    expect(find.byType(DropdownButtonFormField<RepairStation>), findsNothing);
    // 设备下拉照常按锁定的站点去取
    expect(api.requests.single.path, '/forms/repair/options');
    expect(api.requests.single.query, 'stationId=82');
  });

  formTest('附录F 试剂更换：提交体用打卡站点，并带打卡位置', (WidgetTester tester) async {
    final FakeApiAdapter api = FakeApiAdapter(data: <String, Object?>{
      '/forms/consumable/options': devices,
      '/forms/consumable': <String, Object?>{'id': 9, 'changeTime': '2026-12-10 10:00:00'},
    });
    await tester.pumpWidget(
      pushHost(
        overrides: <Override>[
          ...baseOverrides(),
          consumableRepositoryProvider.overrideWithValue(ConsumableRepository(api.dio)),
        ],
        page: const ConsumableFormPage(station: station, checkin: checkin),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('站点已按到站打卡锁定'), findsOneWidget);
    expect(find.text(locationLine), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<RepairStation>), findsNothing);

    await tester.enterText(find.widgetWithText(TextField, '试剂名称 *'), '氨氮试剂');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '提交'));
    await tester.pumpAndSettle();

    final Map<Object?, Object?> body = bodyOf(api, '/forms/consumable');
    expect(body['stationId'], 82);
    expect(body['itemName'], '氨氮试剂');
    expect(body['location'], payload);
    expect(find.text('打开'), findsOneWidget); // 提交后已返回
    await letToastGo(tester);
  });

  formTest('附录I 废液清单：提交体带打卡位置', (WidgetTester tester) async {
    final FakeApiAdapter api = FakeApiAdapter(data: <String, Object?>{
      '/forms/waste-liquid': <String, Object?>{'id': 4, 'recordDate': '2026-12-10'},
    });
    await tester.pumpWidget(
      pushHost(
        overrides: <Override>[
          ...baseOverrides(),
          wasteLiquidRepositoryProvider.overrideWithValue(WasteLiquidRepository(api.dio)),
        ],
        page: const WasteLiquidFormPage(station: station, checkin: checkin),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('站点已按到站打卡锁定'), findsOneWidget);
    expect(find.text(locationLine), findsOneWidget);

    await tester.tap(find.text('氨氮')); // 类型（多选）
    await tester.tap(find.text('时间 *：请选择（年月日）'));
    await pickToday(tester);
    await tester.enterText(find.widgetWithText(TextField, '数量（L）').first, '120');
    await tester.enterText(find.widgetWithText(TextField, '数量（L）').last, '80');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '提交'));
    await tester.pumpAndSettle();

    final Map<Object?, Object?> body = bodyOf(api, '/forms/waste-liquid');
    expect(body['stationId'], 82);
    expect(body['wasteTypes'], <String>['氨氮']);
    expect(body['location'], payload);
    await letToastGo(tester);
  });

  formTest('附录H 从「填报」新建：站点锁定，首次保存（存草稿）带打卡位置', (WidgetTester tester) async {
    final FakeApiAdapter api = FakeApiAdapter(data: <String, Object?>{
      '/forms/water-compare/options': devices,
      '/forms/water-compare/save': <String, Object?>{'id': 5, 'status': 'DRAFT'},
    });
    await tester.pumpWidget(
      pushHost(
        overrides: <Override>[
          ...baseOverrides(),
          waterCompareRepositoryProvider.overrideWithValue(WaterCompareRepository(api.dio)),
        ],
        page: const WaterCompareFormPage(station: station, checkin: checkin),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('站点已按到站打卡锁定'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<RepairStation>), findsNothing);

    await tester.tap(find.text('比对日期 *：请选择'));
    await pickToday(tester);
    await tester.scrollUntilVisible(
      find.text(locationLine),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(locationLine), findsOneWidget);

    await tester.tap(find.text('保存草稿'));
    await tester.pumpAndSettle();

    final Map<Object?, Object?> body = bodyOf(api, '/forms/water-compare/save');
    expect(body['stationId'], 82);
    expect(body['submit'], false);
    expect(body.containsKey('id'), isFalse); // 新建
    expect(body['location'], payload);
    await letToastGo(tester);
  });

  formTest('附录H 从「我的填报」续编草稿：不定位、不带位置', (WidgetTester tester) async {
    final FakeApiAdapter api = FakeApiAdapter(data: <String, Object?>{
      '/forms/stations': <Object?>[
        <String, Object?>{'id': 82, 'name': '南京污染源试用站'},
      ],
      '/forms/water-compare/options': devices,
      '/forms/water-compare/5': <String, Object?>{
        'record': <String, Object?>{
          'id': 5,
          'station_id': 82,
          'station_name': '南京污染源试用站',
          'compare_date': '2026-12-10',
          'status': 'DRAFT',
        },
        'items': <Object?>[],
        'attach': null,
      },
      '/forms/water-compare/save': <String, Object?>{'id': 5, 'status': 'DRAFT'},
    });
    await tester.pumpWidget(
      pushHost(
        overrides: <Override>[
          ...baseOverrides(),
          waterCompareRepositoryProvider.overrideWithValue(WaterCompareRepository(api.dio)),
        ],
        page: const WaterCompareFormPage(recordId: 5),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('南京污染源试用站'), findsOneWidget);
    expect(find.text('站点已按到站打卡锁定'), findsNothing);

    await tester.tap(find.text('保存草稿'));
    await tester.pumpAndSettle();

    final Map<Object?, Object?> body = bodyOf(api, '/forms/water-compare/save');
    expect(body['id'], 5);
    expect(body.containsKey('location'), isFalse);
    await letToastGo(tester);
  });
}
