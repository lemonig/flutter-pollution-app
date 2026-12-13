import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/core/location/location_service.dart';
import 'package:water_ops_app/core/network/api_exception.dart';
import 'package:water_ops_app/core/storage/app_storage.dart';
import 'package:water_ops_app/core/theme/app_theme.dart';
import 'package:water_ops_app/features/todo/data/geo_repository.dart';
import 'package:water_ops_app/features/todo/domain/todo_order.dart';
import 'package:water_ops_app/features/todo/presentation/accept_order_page.dart';

import '../../support/amap_stubs.dart';
import '../../support/fake_geo.dart';
import '../../support/fakes.dart';
import '../../support/harness.dart';

/// 首页：一个按钮压入给定页面，页面出栈后把结果显示出来（打卡页出栈带的是打卡位置）。
class _Host extends StatefulWidget {
  const _Host({required this.page, required this.opener});

  final Widget page;
  final String opener;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  String _result = '还没返回';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextButton(
              onPressed: () async {
                final Object? r = await Navigator.of(context).push<Object>(
                  MaterialPageRoute<Object>(builder: (_) => widget.page),
                );
                if (!mounted) return;
                setState(() => _result = '结果：${r is AmapFix ? '经度 ${r.longitude}' : r ?? '无'}');
              },
              child: Text(widget.opener),
            ),
            Text(_result),
          ],
        ),
      ),
    );
  }
}

/// 打开打卡页后要用到的打桩对象。
class _Opened {
  _Opened(this.geo, this.settings);

  final FakeGeoRepository geo;
  final InMemorySettingsStore settings;
}

/// 打卡页的「填报」模式：与接单同一个页面、同一套围栏规则，
/// 只是措辞不同、确认后把打卡位置交回调用方。同时盯住接单模式没被动到。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<_Opened> openCheckinPage(
    WidgetTester tester, {
    FakeGeoRepository? geo,
    bool consented = true,
    Future<void> Function(AmapFix fix)? onConfirm,
  }) async {
    final _Opened opened = _Opened(
      geo ?? FakeGeoRepository(),
      InMemorySettingsStore()..reportLocationConsentAccepted = consented,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          settingsStoreProvider.overrideWithValue(opened.settings),
          geoRepositoryProvider.overrideWithValue(opened.geo),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: _Host(
            opener: '打开打卡页',
            page: AcceptOrderPage.report(
              stationId: 82,
              stationName: '南京污染源试用站',
              formTitle: '附录E 检修记录',
              onConfirm: onConfirm,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开打卡页'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    if (consented) {
      await tester.pumpAndSettle();
    }
    // 没同意过定位说明时弹窗开着：定位还没开始，地图区的转圈不会停，pumpAndSettle 安定不下来。
    // 等用例点完弹窗上的按钮，再 pumpAndSettle。
    return opened;
  }

  FilledButton confirmButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, '开始填报'));

  checkinTest('首次进入弹「填报需要获取位置」；同意只记填报这一项，不动接单的同意记录', (WidgetTester tester) async {
    final _Opened opened = await openCheckinPage(tester, consented: false);

    expect(find.text('填报需要获取位置'), findsOneWidget);
    expect(find.textContaining('填报前会获取一次你的位置'), findsOneWidget);
    expect(opened.settings.reportLocationConsentAccepted, isFalse);

    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();

    expect(find.text('填报需要获取位置'), findsNothing);
    expect(opened.settings.reportLocationConsentAccepted, isTrue);
    expect(opened.settings.locationConsentAccepted, isFalse); // 接单的说明另算，没被顺手勾掉
  });

  checkinTest('不同意说明：留在本页，文案说的是填报而不是接单', (WidgetTester tester) async {
    await openCheckinPage(tester, consented: false);

    await tester.tap(find.text('不同意'));
    await tester.pumpAndSettle();

    expect(find.text('未同意定位说明，暂时无法填报。如需填报请重新进入并同意。'), findsOneWidget);
    expect(confirmButton(tester).onPressed, isNull);
    expect(find.text('确认填报'), findsOneWidget); // 还留在打卡页
  });

  checkinTest('页面是填报的样子：标题、站点卡片、按钮文案', (WidgetTester tester) async {
    await openCheckinPage(tester);

    expect(find.text('确认填报'), findsOneWidget);
    expect(find.text('南京污染源试用站'), findsOneWidget);
    expect(find.text('附录E 检修记录'), findsOneWidget);
    expect(find.text('主动填报'), findsOneWidget);
    expect(find.text('确认接单'), findsNothing);
  });

  checkinTest('在范围内且精度达标：点「开始填报」把打卡位置交回调用方', (WidgetTester tester) async {
    await openCheckinPage(tester, geo: FakeGeoRepository(inRange: true, distance: 12));

    expect(confirmButton(tester).onPressed, isNotNull);
    await tester.tap(find.text('开始填报'));
    await tester.pumpAndSettle();

    expect(find.text('结果：经度 118.75'), findsOneWidget);
    expect(find.text('确认填报'), findsNothing);
  });

  checkinTest('不在站点范围内：提示前往站点填报，不能开始', (WidgetTester tester) async {
    await openCheckinPage(tester, geo: FakeGeoRepository(inRange: false, distance: 320));

    expect(find.text('不在站点范围之内，请前往站点填报'), findsOneWidget);
    expect(find.textContaining('当前距站房 320 米，需进入 100 米范围内。'), findsOneWidget);
    expect(confirmButton(tester).onPressed, isNull);
  });

  checkinTest('精度不够：拦在打卡页（填报的位置要到提交时才由服务端再判，晚了没法补救）', (WidgetTester tester) async {
    AmapFix? confirmed;
    await openCheckinPage(
      tester,
      geo: FakeGeoRepository(inRange: true),
      onConfirm: (AmapFix fix) async => confirmed = fix,
    );
    stubAmap(accuracy: 150); // 默认 12 米；换成基站级的 150 米再重新定位
    await tester.tap(find.text('重新定位'));
    await tester.pumpAndSettle();

    expect(find.text('定位精度较低（±150 米）'), findsOneWidget);
    expect(find.textContaining('精度在 ±100 米以内才能开始填报'), findsOneWidget);
    expect(confirmButton(tester).onPressed, isNull);
    expect(confirmed, isNull);
  });

  checkinTest('站点未配置经纬度：提示补全坐标后再填报', (WidgetTester tester) async {
    await openCheckinPage(tester, geo: FakeGeoRepository(coordConfigured: false));

    expect(find.text('该站点未配置经纬度'), findsOneWidget);
    expect(find.textContaining('补全坐标后再填报。'), findsOneWidget);
    expect(confirmButton(tester).onPressed, isNull);
  });

  checkinTest('带 onConfirm（附录B 主动发起巡检）：拿到的是打卡位置，通过后页面出栈', (WidgetTester tester) async {
    AmapFix? confirmed;
    await openCheckinPage(tester, onConfirm: (AmapFix fix) async => confirmed = fix);
    await tester.tap(find.text('开始填报'));
    await tester.pumpAndSettle();

    expect(confirmed?.longitude, 118.75);
    expect(confirmed?.latitude, 32.05);
    expect(confirmed?.accuracy, 12);
    expect(confirmed?.displayAddress, '南京路 1 号附近');
    expect(find.text('结果：经度 118.75'), findsOneWidget);
    expect(find.text('确认填报'), findsNothing);
  });

  checkinTest('带 onConfirm：服务端判超范围 → 留在本页，按服务端口径重新定位后是超范围状态', (WidgetTester tester) async {
    // 打卡页判过了，但建单那一刻站点坐标被改了：服务端判超范围，此后的围栏判定也按新坐标来
    final FakeGeoRepository geo = FakeGeoRepository();
    await openCheckinPage(
      tester,
      geo: geo,
      onConfirm: (AmapFix fix) async {
        geo
          ..inRange = false
          ..distance = 320;
        throw const ApiException('不在站点范围之内，请前往站点填报', code: 'LOCATION_OUT_OF_RANGE');
      },
    );
    await tester.tap(find.text('开始填报'));
    await tester.pumpAndSettle();

    expect(find.text('确认填报'), findsOneWidget);
    expect(find.text('不在站点范围之内，请前往站点填报'), findsWidgets);
    // 距离是重新拉过的，不是打卡页之前算的那句「12 米」
    expect(find.textContaining('当前距站房 320 米，需进入 100 米范围内。'), findsOneWidget);
    expect(find.textContaining('距站房 12 米'), findsNothing);
    expect(find.textContaining('结果：'), findsNothing);
    // 没有卡在「进入中…」；超范围状态下按钮不可点，回到范围内后可以再试
    expect(find.text('进入中…'), findsNothing);
    expect(confirmButton(tester).onPressed, isNull);
    await letToastGo(tester);

    geo
      ..inRange = true
      ..distance = 12;
    await tester.tap(find.text('重新定位'));
    await tester.pumpAndSettle();
    expect(confirmButton(tester).onPressed, isNotNull);
  });

  checkinTest('带 onConfirm：非围栏原因的失败只提示，留在本页', (WidgetTester tester) async {
    await openCheckinPage(
      tester,
      onConfirm: (AmapFix fix) async {
        throw const ApiException('该站点未绑定巡检计划（巡检模板），无法发起巡检', code: '400');
      },
    );
    await tester.tap(find.text('开始填报'));
    await tester.pumpAndSettle();

    expect(find.text('该站点未绑定巡检计划（巡检模板），无法发起巡检'), findsOneWidget);
    expect(find.text('确认填报'), findsOneWidget);
    expect(confirmButton(tester).onPressed, isNotNull);
    await letToastGo(tester);
  });

  checkinTest('接单模式没被影响：说明文案、按钮、确认后调接单接口', (WidgetTester tester) async {
    const TodoOrder order = TodoOrder(
      id: 7,
      taskNumber: 'njwrysyz-xj-20261210-000001',
      taskType: '巡检工单',
      taskStatus: 0,
      taskTime: null,
      stationId: 82,
      stationName: '南京污染源试用站',
    );
    // 已同意过「填报」的定位说明，不代表同意过接单的：接单的说明照样要弹，且是原文案
    final InMemorySettingsStore settings = InMemorySettingsStore()
      ..reportLocationConsentAccepted = true
      ..locationConsentAccepted = false;
    final FakeGeoRepository geo = FakeGeoRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          settingsStoreProvider.overrideWithValue(settings),
          geoRepositoryProvider.overrideWithValue(geo),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const _Host(opener: '打开接单页', page: AcceptOrderPage(order: order)),
        ),
      ),
    );
    await tester.tap(find.text('打开接单页'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('接单需要获取位置'), findsOneWidget);
    expect(find.textContaining('接单时会获取一次你的位置'), findsOneWidget);
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();
    expect(settings.locationConsentAccepted, isTrue);

    // 接单页标题和按钮都叫「确认接单」
    expect(find.text('确认接单'), findsNWidgets(2));
    expect(find.text('开始填报'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, '确认接单'));
    await tester.pumpAndSettle();

    expect(geo.acceptCalls, 1);
    expect(find.text('打开接单页'), findsOneWidget);
  });

  checkinTest('接单模式没被影响：服务端判超范围 → 同样以服务端为准重新定位', (WidgetTester tester) async {
    const TodoOrder order = TodoOrder(
      id: 7,
      taskNumber: 'njwrysyz-xj-20261210-000001',
      taskType: '巡检工单',
      taskStatus: 0,
      taskTime: null,
      stationId: 82,
      stationName: '南京污染源试用站',
    );
    // 接单接口被拒，从那一刻起围栏判定也按服务端的口径来
    final FakeGeoRepository geo = FakeGeoRepository()
      ..acceptError = AcceptRejected(
        400,
        '不在站点范围之内，请前往站点接单',
        'LOCATION_OUT_OF_RANGE',
        <String, dynamic>{'distance': 320, 'radius': 100},
      );
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          settingsStoreProvider.overrideWithValue(
            InMemorySettingsStore()..locationConsentAccepted = true,
          ),
          geoRepositoryProvider.overrideWithValue(geo),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const _Host(opener: '打开接单页', page: AcceptOrderPage(order: order)),
        ),
      ),
    );
    await tester.tap(find.text('打开接单页'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '确认接单'));
    geo
      ..inRange = false
      ..distance = 320;
    await tester.pumpAndSettle();

    expect(geo.acceptCalls, 1);
    // 还留在接单页：它在栈顶，底下的宿主文字不在台上
    expect(find.text('打开接单页'), findsNothing);
    expect(find.text('确认接单'), findsNWidgets(2));
    expect(find.text('不在站点范围之内，请前往站点接单'), findsWidgets);
    expect(find.textContaining('当前距站房 320 米，需进入 100 米范围内。'), findsOneWidget);
    expect(find.textContaining('距站房 12 米'), findsNothing);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '确认接单')).onPressed, isNull);
    await letToastGo(tester);
  });
}
