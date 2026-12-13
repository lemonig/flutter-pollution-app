import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../inspect/data/inspect_repository.dart';
import '../../inspect/domain/inspect_sheet.dart';
import '../data/consumable_repository.dart';
import '../data/repair_repository.dart';
import '../data/standard_sample_repository.dart';
import '../data/waste_liquid_repository.dart';
import '../data/water_compare_repository.dart';
import 'water_compare_form_page.dart';

/// 我的填报：附录E 检修 / 附录F 试剂更换 / 附录G 标准样品更换 /
/// 废液清单 / 附录H 水样比对 / 巡检，按各自业务时间倒序（服务端按 submitter_id 过滤）。
class MyReportsPage extends StatelessWidget {
  const MyReportsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('我的填报'),
          bottom: const TabBar(
            // TabBar 位于深蓝 AppBar 底部，标签用白色系保证可读
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            labelStyle: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            unselectedLabelStyle: TextStyle(fontSize: 13.5),
            dividerColor: Colors.transparent,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: <Widget>[
              Tab(text: '检修记录'),
              Tab(text: '试剂更换'),
              Tab(text: '标样更换'),
              Tab(text: '废液清单'),
              Tab(text: '水样比对'),
              Tab(text: '巡检'),
            ],
          ),
        ),
        body: const TabBarView(
          children: <Widget>[
            _RepairList(),
            _ConsumableList(),
            _StandardSampleList(),
            _WasteLiquidList(),
            _WaterCompareList(),
            _InspectList(),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ 通用列表骨架

/// 单类记录列表：进入即加载，下拉刷新；[_keepAlive] 保证切 Tab 不重载。
abstract class _MineListState<T extends ConsumerStatefulWidget> extends ConsumerState<T>
    with AutomaticKeepAliveClientMixin<T> {
  bool _loading = true;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load();

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ThemeData theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: () async => _load(),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ListView(
                  padding: const EdgeInsets.all(24),
                  children: <Widget>[
                    Text('加载失败：$_error', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    Center(
                        child: OutlinedButton(onPressed: () => _load(), child: const Text('重试'))),
                  ],
                )
              : _buildList(theme),
    );
  }

  Widget _buildList(ThemeData theme);
}

/// 列表外壳：空态 / 分隔卡片。
Widget _listShell(
  ThemeData theme,
  int count,
  String emptyText,
  Widget Function(BuildContext, int) itemBuilder,
) {
  if (count == 0) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: <Widget>[
        const SizedBox(height: 80),
        Icon(Icons.inbox_outlined, size: 40, color: theme.hintColor),
        const SizedBox(height: 10),
        Center(
          child: Text(emptyText, style: TextStyle(color: theme.hintColor, fontSize: 13.5)),
        ),
      ],
    );
  }
  return ListView.separated(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
    itemCount: count,
    separatorBuilder: (_, _) => const SizedBox(height: 10),
    itemBuilder: itemBuilder,
  );
}

/// 来源标识：APP 主动填报 / 工单办结。
class _SourceBadge extends StatelessWidget {
  const _SourceBadge({required this.fromOrder});

  final bool fromOrder;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: fromOrder ? AppColors.warningSoft : AppColors.primarySoft,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        fromOrder ? '工单' : '填报',
        style: TextStyle(
          fontSize: 10.5,
          height: 1.4,
          color: fromOrder ? AppColors.warning : theme.colorScheme.primary,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ 附录E 检修

class _RepairList extends ConsumerStatefulWidget {
  const _RepairList();

  @override
  ConsumerState<_RepairList> createState() => _RepairListState();
}

class _RepairListState extends _MineListState<_RepairList> {
  List<MyRepairRecord> _records = const <MyRepairRecord>[];

  @override
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<MyRepairRecord> list =
          await ref.read(repairRepositoryProvider).mineList(size: 50);
      if (!mounted) return;
      setState(() {
        _records = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget _buildList(ThemeData theme) {
    return _listShell(theme, _records.length, '还没有提交过检修记录', (BuildContext ctx, int i) {
      final MyRepairRecord r = _records[i];
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${r.instrumentName}${r.instrumentModel.isEmpty ? '' : ' · ${r.instrumentModel}'}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (r.durationMinutes != null)
                  Text('${r.durationMinutes} 分钟',
                      style: TextStyle(fontSize: 12, color: theme.hintColor)),
                const SizedBox(width: 6),
                _SourceBadge(fromOrder: r.fromOrder),
              ],
            ),
            const SizedBox(height: 4),
            Text('${r.stationName} · ${r.faultTime} 开始',
                style: TextStyle(fontSize: 12, color: theme.hintColor)),
            if (r.faultBrief.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(r.faultBrief,
                  style: const TextStyle(fontSize: 13),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ],
            const SizedBox(height: 6),
            Text('提交于 ${r.submitTime}',
                style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
          ],
        ),
      );
    });
  }
}

// ------------------------------------------------------------------ 附录F 试剂

class _ConsumableList extends ConsumerStatefulWidget {
  const _ConsumableList();

  @override
  ConsumerState<_ConsumableList> createState() => _ConsumableListState();
}

class _ConsumableListState extends _MineListState<_ConsumableList> {
  List<MyConsumableRecord> _records = const <MyConsumableRecord>[];

  @override
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<MyConsumableRecord> list =
          await ref.read(consumableRepositoryProvider).mineList(size: 50);
      if (!mounted) return;
      setState(() {
        _records = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget _buildList(ThemeData theme) {
    return _listShell(theme, _records.length, '还没有提交过试剂更换', (BuildContext ctx, int i) {
      final MyConsumableRecord r = _records[i];
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${r.itemName}${r.specModel.isEmpty ? '' : ' · ${r.specModel}'}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 6),
                _SourceBadge(fromOrder: r.fromOrder),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${r.stationName} · ${r.instrumentName.isEmpty ? '-' : r.instrumentName} · ${r.changeTime} 更换',
              style: TextStyle(fontSize: 12, color: theme.hintColor),
            ),
            if (r.qty.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text('更换数量 ${r.qty}${r.unit.isEmpty ? '' : ' ${r.unit}'}',
                  style: const TextStyle(fontSize: 13)),
            ],
          ],
        ),
      );
    });
  }
}

// ------------------------------------------------------------------ 附录G 标样

class _StandardSampleList extends ConsumerStatefulWidget {
  const _StandardSampleList();

  @override
  ConsumerState<_StandardSampleList> createState() => _StandardSampleListState();
}

class _StandardSampleListState extends _MineListState<_StandardSampleList> {
  List<MyStandardSampleRecord> _records = const <MyStandardSampleRecord>[];

  @override
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<MyStandardSampleRecord> list =
          await ref.read(standardSampleRepositoryProvider).mineList(size: 50);
      if (!mounted) return;
      setState(() {
        _records = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget _buildList(ThemeData theme) {
    return _listShell(theme, _records.length, '还没有提交过标准样品更换', (BuildContext ctx, int i) {
      final MyStandardSampleRecord r = _records[i];
      final List<String> metrics = <String>[
        if (r.conc.isNotEmpty) '浓度 ${r.conc}${r.unit.isEmpty ? '' : ' ${r.unit}'}',
        if (r.qty.isNotEmpty) '体积 ${r.qty} ml',
      ];
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${r.itemName}${r.specModel.isEmpty ? '' : ' · ${r.specModel}'}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 6),
                _SourceBadge(fromOrder: r.fromOrder),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${r.stationName} · ${r.instrumentName.isEmpty ? '-' : r.instrumentName} · ${r.changeTime} 更换',
              style: TextStyle(fontSize: 12, color: theme.hintColor),
            ),
            if (metrics.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(metrics.join(' · '), style: const TextStyle(fontSize: 13)),
            ],
          ],
        ),
      );
    });
  }
}

// ------------------------------------------------------------------ 附录H 水样比对

/// 状态筛选：''=全部。
const List<(String, String)> _kCompareStatusFilters = <(String, String)>[
  ('', '全部'),
  ('DRAFT', '草稿'),
  ('SUBMITTED', '待补填'),
  ('COMPLETED', '已完成'),
];

/// 状态徽章：草稿 / 待补填 / 已完成。
class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final (String text, Color bg, Color fg) = switch (status) {
      'DRAFT' => ('草稿', theme.disabledColor.withValues(alpha: 0.12), theme.hintColor),
      'SUBMITTED' => ('待补填', AppColors.warningSoft, AppColors.warning),
      'COMPLETED' => ('已完成', AppColors.successSoft, AppColors.success),
      _ => (status, theme.disabledColor.withValues(alpha: 0.12), theme.hintColor),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(3)),
      child: Text(text, style: TextStyle(fontSize: 10.5, height: 1.4, color: fg)),
    );
  }
}

class _WaterCompareList extends ConsumerStatefulWidget {
  const _WaterCompareList();

  @override
  ConsumerState<_WaterCompareList> createState() => _WaterCompareListState();
}

class _WaterCompareListState extends _MineListState<_WaterCompareList> {
  String _status = '';
  List<MyCompareRecord> _records = const <MyCompareRecord>[];

  @override
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<MyCompareRecord> list = await ref
          .read(waterCompareRepositoryProvider)
          .mineList(status: _status.isEmpty ? null : _status, size: 50);
      if (!mounted) return;
      setState(() {
        _records = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget _buildList(ThemeData theme) {
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
          child: Row(
            children: <Widget>[
              ..._kCompareStatusFilters.map(((String, String) f) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(f.$2),
                      selected: _status == f.$1,
                      visualDensity: VisualDensity.compact,
                      labelStyle: theme.textTheme.labelMedium?.copyWith(
                        color: _status == f.$1
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                        fontWeight:
                            _status == f.$1 ? FontWeight.w600 : FontWeight.w400,
                      ),
                      onSelected: (bool selected) {
                        setState(() => _status = f.$1);
                        _load();
                      },
                    ),
                  )),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? ListView(
                      padding: const EdgeInsets.all(24),
                      children: <Widget>[
                        Text('加载失败：$_error', textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        Center(
                            child:
                                OutlinedButton(onPressed: _load, child: const Text('重试'))),
                      ],
                    )
                  : _listShell(theme, _records.length, '还没有水样比对记录',
                      (BuildContext ctx, int i) {
                      final MyCompareRecord r = _records[i];
                      return InkWell(
                        onTap: () async {
                          await Navigator.of(ctx).push(MaterialPageRoute<bool>(
                            builder: (_) => WaterCompareFormPage(recordId: r.id),
                          ));
                          _load();
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: theme.dividerColor),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      '${r.stationName} · ${r.compareDate}',
                                      style: const TextStyle(
                                          fontSize: 14, fontWeight: FontWeight.w500),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  _StatusBadge(status: r.status),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${r.deviceCount} 台设备 · 已选 ${r.chosenCount} 组 · 已补填 ${r.filledCount}/${r.chosenCount}',
                                style: TextStyle(
                                    fontSize: 12, color: theme.hintColor),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      '合格 ${r.passCount} · 不合格 ${r.failCount}',
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                  if (r.hasAttach)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: theme.colorScheme.primary
                                            .withValues(alpha: 0.08),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          Icon(Icons.picture_as_pdf,
                                              size: 12,
                                              color: theme.colorScheme.primary),
                                          const SizedBox(width: 3),
                                          Text('检测报告',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: theme.colorScheme.primary)),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
        ),
      ],
    );
  }
}

/// 我提交过的巡检单（附录B 巡检维护，工单办结后归档）
class _InspectList extends ConsumerStatefulWidget {
  const _InspectList();

  @override
  ConsumerState<_InspectList> createState() => _InspectListState();
}

class _InspectListState extends _MineListState<_InspectList> {
  List<MyInspectOrder> _records = const <MyInspectOrder>[];

  @override
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _records = await ref.read(inspectRepositoryProvider).mineList();
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  @override
  Widget _buildList(ThemeData theme) {
    return _listShell(theme, _records.length, '暂无已提交的巡检单', (BuildContext ctx, int index) {
      final MyInspectOrder r = _records[index];
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text('${r.stationName} · 计划 ${r.planDate}',
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                  const _StatusBadge(status: '已提交'),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${r.inspectDate.isEmpty ? r.planDate : r.inspectDate} 提交 · ${r.deviceCount} 台仪器 · '
                '正常 ${r.normalCount} / 异常 ${r.abnormalCount} / 未检查 ${r.uncheckedCount}（共 ${r.totalCount} 项）',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
              ),
            ],
          ),
        ),
      );
    });
  }
}

class _WasteLiquidList extends ConsumerStatefulWidget {
  const _WasteLiquidList();

  @override
  ConsumerState<_WasteLiquidList> createState() => _WasteLiquidListState();
}

class _WasteLiquidListState extends _MineListState<_WasteLiquidList> {
  List<MyWasteLiquidRecord> _records = const <MyWasteLiquidRecord>[];

  @override
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<MyWasteLiquidRecord> list =
          await ref.read(wasteLiquidRepositoryProvider).mineList(size: 50);
      if (!mounted) return;
      setState(() {
        _records = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget _buildList(ThemeData theme) {
    return _listShell(theme, _records.length, '还没有提交过废液清单', (BuildContext ctx, int i) {
      final MyWasteLiquidRecord r = _records[i];
      final List<String> metrics = <String>[
        if (r.currentQtyL.isNotEmpty || r.currentQtyBarrel.isNotEmpty)
          '现存 ${r.currentQtyL.isNotEmpty ? '${r.currentQtyL} L' : ''}'
              '${r.currentQtyL.isNotEmpty && r.currentQtyBarrel.isNotEmpty ? ' / ' : ''}'
              '${r.currentQtyBarrel.isNotEmpty ? '${r.currentQtyBarrel} 桶' : ''}',
        if (r.outQtyL.isNotEmpty || r.outQtyBarrel.isNotEmpty)
          '出站房 ${r.outQtyL.isNotEmpty ? '${r.outQtyL} L' : ''}'
              '${r.outQtyL.isNotEmpty && r.outQtyBarrel.isNotEmpty ? ' / ' : ''}'
              '${r.outQtyBarrel.isNotEmpty ? '${r.outQtyBarrel} 桶' : ''}',
      ];
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    r.wasteType,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 6),
                _SourceBadge(fromOrder: r.source == 'ORDER'),
              ],
            ),
            const SizedBox(height: 4),
            Text('${r.stationName} · ${r.recordDate}',
                style: TextStyle(fontSize: 12, color: theme.hintColor)),
            if (metrics.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(metrics.join(' · '), style: const TextStyle(fontSize: 13)),
            ],
          ],
        ),
      );
    });
  }
}
