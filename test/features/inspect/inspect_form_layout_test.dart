import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/core/theme/app_theme.dart';
import 'package:water_ops_app/features/inspect/data/inspect_repository.dart';
import 'package:water_ops_app/features/inspect/domain/inspect_sheet.dart';
import 'package:water_ops_app/features/inspect/presentation/inspect_form_page.dart';
import 'package:water_ops_app/features/todo/domain/todo_order.dart';

/// 巡检单页布局：「异常情况处理记录」「本月巡检情况小结」按仪器放在每张表（页签）底部。
/// 异常情况处理记录 = 该仪器 × 项的处理记录实时汇总（只读）；底栏只留 暂存 / 提交。
/// 这里盯住：列表占住中间整块、两字段在页签里、× 汇总联动、小结按仪器独立、键盘态、只读。
class _FakeInspectRepository extends InspectRepository {
  _FakeInspectRepository(this._data) : super(Dio());

  final InspectSheetData _data;

  List<Map<String, dynamic>>? savedReports;
  List<Map<String, dynamic>>? savedResults;

  @override
  Future<InspectSheetData> order(int dispatchId) async => _data;

  @override
  Future<Map<String, dynamic>> save(
    int dispatchId, {
    required List<Map<String, dynamic>> results,
    required List<Map<String, dynamic>> reports,
  }) async {
    savedResults = results;
    savedReports = reports;
    return <String, dynamic>{};
  }

  @override
  Future<Map<String, dynamic>> submit(
    int dispatchId, {
    required List<Map<String, dynamic>> results,
    required List<Map<String, dynamic>> reports,
    bool confirm = false,
  }) async {
    return <String, dynamic>{};
  }
}

/// 两台仪器 × 17 项，和实际下发的标准巡检模板同规模
InspectSheetData _sheet({
  int taskStatus = 1,
  String? sheet1Remark,
  String? sheet1Summary,
}) {
  List<InspectItemRow> items(int base) => <InspectItemRow>[
        for (int i = 0; i < 17; i++)
          InspectItemRow(id: base + i, groupName: '采样系统检查', itemName: '巡检项 $i'),
      ];
  return InspectSheetData(
    order: InspectOrderHead(
      dispatchId: 7,
      taskStatus: taskStatus,
      taskNumber: 'zd00-xjjh-20261207-000002',
      stationName: '站点00',
      planDate: '2026-12-07',
      templateName: '标准巡检模板（附录B）',
    ),
    sheets: <InspectDeviceSheet>[
      InspectDeviceSheet(
        deviceId: 1,
        factorName: '氨氮',
        instrumentName: '氨氮水质自动分析仪',
        specModel: 'GR-3411',
        items: items(1),
        checked: 0,
        total: 17,
        remark: sheet1Remark,
        summary: sheet1Summary,
      ),
      InspectDeviceSheet(
        deviceId: 2,
        factorName: '总磷',
        instrumentName: '总磷水质自动分析仪',
        specModel: '',
        items: items(101),
        checked: 0,
        total: 17,
      ),
    ],
    stats: const InspectStats(total: 34, checked: 0, normal: 0, abnormal: 0, unchecked: 34),
  );
}

const TodoOrder _order = TodoOrder(
  id: 7,
  taskNumber: 'zd00-xjjh-20261207-000002',
  taskType: '巡检工单',
  taskStatus: 1,
  taskTime: null,
);

late _FakeInspectRepository _repo;

Future<void> _pumpPage(
  WidgetTester tester, {
  int taskStatus = 1,
  String? sheet1Remark,
  String? sheet1Summary,
}) async {
  _repo = _FakeInspectRepository(
    _sheet(taskStatus: taskStatus, sheet1Remark: sheet1Remark, sheet1Summary: sheet1Summary),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        inspectRepositoryProvider.overrideWithValue(_repo),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: const InspectFormPage(order: _order)),
    ),
  );
  await tester.pumpAndSettle();
}

/// 当前仪器页签的列表（两字段在 17 项列表的最底部，ListView 懒加载）
Finder get _sheetList => find.byKey(const Key('inspect-sheet-list'));

bool _visibleInList(WidgetTester tester, Finder target) {
  if (target.evaluate().isEmpty) {
    return false;
  }
  final Rect box = tester.getRect(target);
  final Rect list = tester.getRect(_sheetList);
  return box.top >= list.top && box.bottom <= list.bottom;
}

/// 把当前仪器页签的列表滚到底
Future<void> _scrollToReport(WidgetTester tester) async {
  final Finder target = find.text('本月巡检情况小结');
  for (int i = 0; i < 40; i++) {
    if (_visibleInList(tester, target)) {
      return;
    }
    await tester.drag(_sheetList, const Offset(0, -320));
    await tester.pumpAndSettle();
  }
  fail('没有滚到表底的「本月巡检情况小结」');
}

/// 滚回列表顶部
Future<void> _scrollToTop(WidgetTester tester) async {
  await tester.drag(_sheetList, const Offset(0, 4000));
  await tester.pumpAndSettle();
}

void _sizeTo(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Finder get _headerStats => find.textContaining('已检查 0/34');

Finder get _noteField => find.byWidgetPredicate(
      (Widget w) => w is TextField && w.decoration?.hintText == '× 必填：处理过程、更换的备件等',
    );

Finder get _summaryField => find.byWidgetPredicate(
      (Widget w) => w is TextField && w.decoration?.hintText == '写该仪器本月的总体巡检情况',
    );

/// 底栏（包着「暂存」的 SafeArea）取第一个
Finder _bottomBar(WidgetTester tester) =>
    find.ancestor(of: find.text('暂存'), matching: find.byType(SafeArea)).first;

void main() {
  testWidgets('小屏 (360x640)：两字段在页签列表里，底栏只剩按钮，列表占住整页一半以上', (WidgetTester tester) async {
    _sizeTo(tester, const Size(360, 640));
    await _pumpPage(tester);
    expect(tester.takeException(), isNull);

    final double listHeight = tester.getSize(find.byType(TabBarView)).height;
    final double pageHeight = tester.getSize(find.byType(InspectFormPage)).height;
    // 改前：底栏约 210，列表只剩 ~290
    expect(tester.getSize(_bottomBar(tester)).height, lessThan(80));
    expect(listHeight, greaterThan(pageHeight * 0.55));

    await _scrollToReport(tester);
    expect(find.text('异常情况处理记录'), findsAtLeastNWidgets(1));
    expect(find.text('本月巡检情况小结'), findsAtLeastNWidgets(1));
    expect(_summaryField, findsAtLeastNWidgets(1));
  });

  testWidgets('主流机型 (390x844)：巡检项列表占住整页近七成', (WidgetTester tester) async {
    _sizeTo(tester, const Size(390, 844));
    await _pumpPage(tester);
    final double listHeight = tester.getSize(find.byType(TabBarView)).height;
    final double pageHeight = tester.getSize(find.byType(InspectFormPage)).height;
    expect(listHeight, greaterThan(pageHeight * 0.68));
  });

  testWidgets('打 × 填处理记录后，该仪器表底的「异常情况处理记录」实时汇总；取消 × 后汇总消失', (WidgetTester tester) async {
    await _pumpPage(tester);

    await tester.tap(find.text('×').first);
    await tester.pumpAndSettle();
    await tester.enterText(_noteField, '更换采样软管');
    await tester.pumpAndSettle();

    // 汇总框在列表底部，滚下去看实时结果
    await _scrollToReport(tester);
    expect(find.text('巡检项 0：更换采样软管'), findsOneWidget);

    // 滚回顶部取消 ×，再滚下来确认汇总消失
    await _scrollToTop(tester);
    await tester.tap(find.text('×').first);
    await tester.pumpAndSettle();
    await _scrollToReport(tester);
    expect(find.textContaining('巡检项 0：'), findsNothing);
  });

  testWidgets('「本月巡检情况小结」按仪器独立：切页签各填各的，互不串', (WidgetTester tester) async {
    await _pumpPage(tester);

    await _scrollToReport(tester);
    await tester.enterText(find.byType(TextField), '氨氮月度小结');
    await tester.pumpAndSettle();
    expect(find.text('氨氮月度小结'), findsOneWidget);

    await tester.tap(find.text('总磷'));
    await tester.pumpAndSettle();
    await _scrollToReport(tester);
    await tester.enterText(find.byType(TextField), '总磷月度小结');
    await tester.pumpAndSettle();
    expect(find.text('总磷月度小结'), findsOneWidget);
    expect(find.text('氨氮月度小结'), findsNothing);

    await tester.tap(find.text('氨氮'));
    await tester.pumpAndSettle();
    await _scrollToReport(tester);
    expect(find.text('氨氮月度小结'), findsOneWidget);
    expect(find.text('总磷月度小结'), findsNothing);
  });

  testWidgets('暂存：上送 results + 每台仪器的 reports（deviceId + summary）', (WidgetTester tester) async {
    await _pumpPage(tester);
    await tester.tap(find.text('×').first);
    await tester.pumpAndSettle();
    await tester.enterText(_noteField, '更换采样软管');

    await _scrollToReport(tester);
    await tester.enterText(find.byType(TextField), '氨氮月度小结');
    await tester.pumpAndSettle();

    await tester.tap(find.text('暂存'));
    await tester.pumpAndSettle();

    expect(_repo.savedReports, isNotNull);
    expect(_repo.savedReports!.length, 2);
    expect(_repo.savedReports![0]['deviceId'], 1);
    expect(_repo.savedReports![0]['summary'], '氨氮月度小结');
    expect(_repo.savedReports![1]['deviceId'], 2);
    expect(_repo.savedReports![1]['summary'], isNull);
    final Map<String, dynamic> hit = _repo.savedResults!
        .firstWhere((Map<String, dynamic> r) => r['result'] == 'ABNORMAL');
    expect(hit['note'], '更换采样软管');
  });

  testWidgets('键盘弹出 (viewInsets 320)：头部收起，正在编辑的小结输入框完整可见', (WidgetTester tester) async {
    _sizeTo(tester, const Size(360, 640));
    await _pumpPage(tester);
    expect(_headerStats, findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    // 键盘把视口压小，先验证头部让位，再滚回底部找到小结输入框
    expect(_headerStats, findsNothing);
    expect(tester.getRect(find.byType(TabBar)).top, 56);

    await _scrollToReport(tester);
    // 再滚一点让小结输入框完整露出（滚动止于「小结」标题可见即可）
    await tester.drag(_sheetList, const Offset(0, -140));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '写一半的小结');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('写一半的小结'), findsOneWidget);
    final Rect list = tester.getRect(find.byType(TabBarView));
    final Rect field = tester.getRect(find.byType(TextField));
    expect(list.top, lessThanOrEqualTo(field.top));
    expect(list.bottom, greaterThanOrEqualTo(field.bottom));
    expect(find.text('暂存'), findsOneWidget);
    expect(find.text('提交'), findsOneWidget);
  });

  testWidgets('键盘收起后头部恢复', (WidgetTester tester) async {
    _sizeTo(tester, const Size(360, 640));
    await _pumpPage(tester);
    final double tabTop = tester.getRect(find.byType(TabBar)).top;

    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(_headerStats, findsNothing);

    tester.view.viewInsets = const FakeViewPadding(bottom: 0);
    await tester.pumpAndSettle();
    expect(_headerStats, findsOneWidget);
    expect(tester.getRect(find.byType(TabBar)).top, tabTop);
  });

  testWidgets('仪器页签里填「处理记录」时键盘弹出：头部收起，正在编辑的输入框不被挤出可见区', (WidgetTester tester) async {
    _sizeTo(tester, const Size(360, 640));
    await _pumpPage(tester);
    await tester.tap(find.text('×').first);
    await tester.pumpAndSettle();
    // 键盘还没弹：先点中该项下方出现的「处理记录」
    await tester.tap(_noteField);
    await tester.pumpAndSettle();

    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(_headerStats, findsNothing);

    await tester.enterText(_noteField, '更换采样软管');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('更换采样软管'), findsOneWidget);
    final Rect list = tester.getRect(find.byType(TabBarView));
    final Rect field = tester.getRect(_noteField);
    // 头部没收起时这里只剩 53 高；现在键盘上方仍有 140+，正在编辑的那一行露在可见区里
    expect(list.height, greaterThan(140));
    expect(field.top, greaterThanOrEqualTo(list.top));
    expect(field.top, lessThan(list.bottom));
  });

  testWidgets('已提交的巡检单：只读回看两字段，没写的标「未填写」，不出暂存 / 提交', (WidgetTester tester) async {
    await _pumpPage(tester, taskStatus: 2);

    expect(find.byType(TextField), findsNothing);
    expect(find.text('暂存'), findsNothing);
    expect(find.text('提交'), findsNothing);

    await _scrollToReport(tester);
    expect(find.text('异常情况处理记录'), findsAtLeastNWidgets(1));
    expect(find.text('无 × 项'), findsAtLeastNWidgets(1));
    expect(find.text('未填写'), findsAtLeastNWidgets(1));
  });

  testWidgets('只读回看：服务端回带的每仪器 remark / summary 原样展示', (WidgetTester tester) async {
    await _pumpPage(
      tester,
      taskStatus: 2,
      sheet1Remark: '巡检项 3：更换采样软管',
      sheet1Summary: '氨氮运行正常',
    );

    await _scrollToReport(tester);
    expect(find.text('巡检项 3：更换采样软管'), findsOneWidget);
    expect(find.text('氨氮运行正常'), findsOneWidget);
  });
}
