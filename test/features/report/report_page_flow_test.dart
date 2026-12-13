import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/features/inspect/data/inspect_repository.dart';
import 'package:water_ops_app/features/report/data/repair_repository.dart';
import 'package:water_ops_app/features/report/presentation/consumable_form_page.dart';
import 'package:water_ops_app/features/report/presentation/report_page.dart';
import 'package:water_ops_app/features/todo/data/geo_repository.dart';

import '../../support/fake_api.dart';
import '../../support/fake_geo.dart';
import '../../support/harness.dart';

/// 「填报」入口的新流程（2026-12-10 起）：点卡片 → 先定站点 → 到站打卡 → 才进表单。
/// 这里只走到打卡页为止：说明弹窗一出现就停，打卡页自己的行为见 accept_order_page_report_test。
void main() {
  const Map<String, Object?> st82 = <String, Object?>{'id': 82, 'name': '南京污染源试用站'};
  const Map<String, Object?> st95 = <String, Object?>{'id': 95, 'name': '江宁站'};

  const String hint = '填报前需到站打卡：进入后先定位，确认在站点范围内再填写（与接单相同）。';

  Future<FakeApiAdapter> pumpReportPage(
    WidgetTester tester, {
    List<Object?> stations = const <Object?>[st82],
    Map<String, Object> errors = const <String, Object>{},
  }) async {
    final FakeApiAdapter api = FakeApiAdapter(
      data: <String, Object?>{
        '/forms/stations': stations,
        '/inspect/stations': <Object?>[], // 附录B 自己的站点列表（空）
      },
      errors: errors,
    );
    await tester.pumpWidget(
      pushHost(
        overrides: <Override>[
          ...baseOverrides(),
          repairRepositoryProvider.overrideWithValue(RepairRepository(api.dio)),
          inspectRepositoryProvider.overrideWithValue(InspectRepository(api.dio)),
          geoRepositoryProvider.overrideWithValue(FakeGeoRepository()),
        ],
        page: const ReportPage(),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    return api;
  }

  /// 定位说明弹窗一出现，打卡页地图区的转圈就不会停，pumpAndSettle 安定不下来；
  /// 这里只按固定时长把「取站点 → 压页 → 转场」走完。
  Future<void> settleCheckinPush(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));
  }

  checkinTest('入口页写明要先到站打卡', (WidgetTester tester) async {
    await pumpReportPage(tester);
    expect(find.text('填报'), findsOneWidget);
    expect(find.text(hint), findsOneWidget);
    expect(find.text('附录B 巡检维护'), findsOneWidget);
    expect(find.text('附录I 收集、存储、转移清单'), findsOneWidget);
  });

  checkinTest('只负责一个站点：不进选择页，直接到站打卡；不同意就留在打卡页、不进表单', (WidgetTester tester) async {
    await pumpReportPage(tester);
    await tester.tap(find.text('附录F 试剂更换'));
    await settleCheckinPush(tester);

    expect(find.text('选择站点'), findsNothing);
    expect(find.text('确认填报'), findsOneWidget);
    expect(find.text('填报需要获取位置'), findsOneWidget);

    await tester.tap(find.text('不同意'));
    await tester.pumpAndSettle();

    expect(find.text('确认填报'), findsOneWidget);
    expect(find.byType(ConsumableFormPage), findsNothing);

    // 从打卡页返回：直达入口页，中间不留空页面
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('确认填报'), findsNothing);
    expect(find.text('选择站点'), findsNothing);
    expect(find.text(hint), findsOneWidget);
  });

  checkinTest('负责多个站点：先进站点选择页，选中后才到站打卡', (WidgetTester tester) async {
    await pumpReportPage(tester, stations: <Object?>[st82, st95]);
    await tester.tap(find.text('附录F 试剂更换'));
    await tester.pumpAndSettle();

    expect(find.text('选择站点'), findsOneWidget);
    expect(find.text('南京污染源试用站'), findsOneWidget);
    expect(find.text('江宁站'), findsOneWidget);
    expect(find.text('选择要填报「附录F 试剂更换」的站点，下一步到站打卡。'), findsOneWidget);
    expect(find.text('确认填报'), findsNothing);

    // 在选择页返回：回到入口页
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(hint), findsOneWidget);

    // 选站点 → 打卡页，打卡页上显示的是选中的那个站
    await tester.tap(find.text('附录F 试剂更换'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('江宁站'));
    await settleCheckinPush(tester);
    expect(find.text('选择站点'), findsNothing);
    expect(find.text('确认填报'), findsOneWidget);
    expect(find.text('江宁站'), findsOneWidget);
    expect(find.text('南京污染源试用站'), findsNothing);
  });

  checkinTest('没有可填报的站点：提示并留在入口页', (WidgetTester tester) async {
    await pumpReportPage(tester, stations: <Object?>[]);
    await tester.tap(find.text('附录F 试剂更换'));
    await tester.pumpAndSettle();

    expect(find.text('暂无负责的站点'), findsOneWidget);
    expect(find.text('确认填报'), findsNothing);
    expect(find.text('选择站点'), findsNothing);
    await letToastGo(tester);
  });

  checkinTest('站点列表拉取失败：提示错误并留在入口页', (WidgetTester tester) async {
    await pumpReportPage(tester, errors: <String, Object>{'/forms/stations': '站点加载失败'});
    await tester.tap(find.text('附录F 试剂更换'));
    await tester.pumpAndSettle();

    expect(find.text('站点加载失败'), findsOneWidget);
    expect(find.text('确认填报'), findsNothing);
    await letToastGo(tester);
  });

  checkinTest('附录B 仍进它自带的站点列表（打卡接在「点站点」之后）', (WidgetTester tester) async {
    await pumpReportPage(tester);
    await tester.tap(find.text('附录B 巡检维护'));
    await tester.pumpAndSettle();

    expect(find.text('附录B 巡检维护'), findsOneWidget);
    expect(find.text('选择站点'), findsNothing);
    expect(find.text('确认填报'), findsNothing);
    expect(find.text('暂无负责的站点'), findsOneWidget);
  });
}
