import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/location_service.dart';
import '../../../core/widgets/empty_placeholder.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/providers/auth_providers.dart';
import '../../todo/domain/todo_order.dart';
import '../../todo/presentation/accept_order_page.dart';
import '../data/inspect_repository.dart';
import 'inspect_form_page.dart';

/// 附录B 巡检维护（填报入口）：运维主动发起巡检 —— 页面即站点列表。
///
/// 列出本人负责的站点，点站点先到站打卡（与「待办 → 确认接单」同一个打卡页，
/// 要在站点范围内），通过才建/续该站的巡检工单并进入填写
/// （巡检子项 = 站点绑定的巡检模板人工项；同站点进行中的单直接续填，不重复开单）。
/// 从「填报」进来的都是运维主动发起的工单；巡检计划定时下发的工单走「待办」（接单 → 填写）。
/// 管理员只读：能看站点列表，点站点不发起。
class InspectEntryPage extends ConsumerStatefulWidget {
  const InspectEntryPage({super.key});

  @override
  ConsumerState<InspectEntryPage> createState() => _InspectEntryPageState();
}

class _InspectEntryPageState extends ConsumerState<InspectEntryPage> {
  @override
  void initState() {
    super.initState();
    // 每次进入都重新拉取，避免退出换账号后还挂着上一个账号的缓存列表
    Future<void>.microtask(() => ref.invalidate(inspectStationsProvider));
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<InspectStation>> stations = ref.watch(inspectStationsProvider);
    // 管理员只读：能看站点列表，点站点不发起
    final bool readOnly = ref.watch(authProvider).user?.isAdmin ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('附录B 巡检维护'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新',
            onPressed: () => ref.invalidate(inspectStationsProvider),
            icon: const Icon(Icons.refresh, size: 20),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(inspectStationsProvider);
          await ref.read(inspectStationsProvider.future);
        },
        child: stations.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (Object error, StackTrace _) => ListView(
            children: <Widget>[
              const SizedBox(height: 100),
              EmptyPlaceholder(
                icon: Icons.cloud_off_outlined,
                title: '站点加载失败',
                message: '$error\n\n下拉或点右上角刷新重试',
              ),
            ],
          ),
          data: (List<InspectStation> list) {
            if (list.isEmpty) {
              return ListView(
                children: <Widget>[
                  const SizedBox(height: 120),
                  EmptyPlaceholder(
                    icon: Icons.checklist_outlined,
                    title: readOnly ? '暂无站点' : '暂无负责的站点',
                    message: readOnly ? '' : '站点由平台配置并绑定运维人员后出现在这里',
                  ),
                ],
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (BuildContext context, int index) => _StationCard(
                station: list[index],
                readOnly: readOnly,
                onTap: () => _openStation(list[index]),
              ),
            );
          },
        ),
      ),
    );
  }

  /// 点站点：到站打卡 → 今天已有巡检单就续填 / 查看，没有就建单后进入。
  ///
  /// 与「待办 → 确认接单」一个样（同一个打卡页、同一套围栏规则）：填巡检单前必须定位、
  /// 确认在站点范围内。今日已提交的单只读回看，不算填报，不打卡。
  Future<void> _openStation(InspectStation station) async {
    if (ref.read(authProvider).user?.isAdmin ?? false) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('管理员只读，不发起巡检；巡检工单可在「待办」查看'),
      ));
      return;
    }
    if (!station.canInitiate) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('该站点未绑定启用的巡检模板，请先在 Web「系统设置 → 巡检维护」配置'),
      ));
      return;
    }
    // 今日单待接单（计划下发、还没人接）：先到「待办」接单
    if (station.hasToday && (station.todayTaskStatus ?? 1) == 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('今日巡检工单待接单，请先到「待办」接单后填写'),
      ));
      return;
    }

    final NavigatorState nav = Navigator.of(context);
    if (station.hasToday && station.todayTaskStatus == 2) {
      await _openForm(_existingOrder(station), readOnly: true);
      return;
    }

    // 到站打卡：今天还没有单的，按下「开始填报」那一刻顺带建单
    // （服务端按接单同一套规则再判一次位置，通过后写进工单的接单位置列）
    TodoOrder? created;
    final AmapFix? fix = await nav.push<AmapFix>(
      MaterialPageRoute<AmapFix>(
        builder: (_) => AcceptOrderPage.report(
          stationId: station.id,
          stationName: station.name,
          formTitle: '附录B 巡检维护',
          onConfirm: station.hasToday
              ? null
              : (AmapFix fix) async {
                  created = await ref
                      .read(inspectRepositoryProvider)
                      .initiate(station.id, location: fix);
                },
        ),
      ),
    );
    if (fix == null || !mounted) return;

    final TodoOrder order = created ?? _existingOrder(station);
    // 列表加载后、打卡之前刚好被巡检计划下发了单：那张单要先到「待办」接单
    if (order.taskStatus == 0) {
      ref.invalidate(inspectStationsProvider);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('今日巡检工单待接单，请先到「待办」接单后填写'),
      ));
      return;
    }
    await _openForm(order, readOnly: order.taskStatus == 2);
  }

  /// 列表里已有的今日单（进行中续填 / 已提交只读回看）
  TodoOrder _existingOrder(InspectStation station) => TodoOrder(
        id: station.todayDispatchId!,
        taskNumber: station.todayTaskNumber ?? '',
        taskType: '巡检工单',
        taskStatus: station.todayTaskStatus ?? 1,
        taskTime: null,
        stationId: station.id,
        stationName: station.name,
        taskContent: '巡检单（${station.todayTaskStatus == 2 ? '今日已提交，只读回看' : '主动发起'}）',
        taskSourceCode: 'inspect_proactive',
      );

  Future<void> _openForm(TodoOrder order, {required bool readOnly}) async {
    ref.invalidate(inspectStationsProvider);
    if (!mounted) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => InspectFormPage(order: order, readOnly: readOnly),
      ),
    );
    ref.invalidate(inspectStationsProvider);
  }
}

/// 站点卡片：站点 + 模板 + 状态（巡检中 / 可发起 / 不可发起原因）
class _StationCard extends StatelessWidget {
  const _StationCard({required this.station, required this.readOnly, required this.onTap});

  final InspectStation station;
  final bool readOnly;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String action;
    Color? actionColor;
    String? chipText;
    Color chipColor = Colors.green;
    if (readOnly) {
      action = '管理员只读';
    } else if (station.hasToday && (station.todayTaskStatus ?? 1) == 0) {
      action = '到「待办」接单后填写';
      chipText = '待接单';
      chipColor = Colors.orange;
    } else if (station.hasToday && station.todayTaskStatus == 1) {
      action = '到站打卡后继续填写';
      actionColor = Colors.blue;
      chipText = '巡检中';
      chipColor = Colors.blue;
    } else if (station.hasToday) {
      action = '点击查看今日巡检单（只读）';
      chipText = '今日已巡检';
    } else if (station.canInitiate) {
      action = '到站打卡后发起巡检';
      actionColor = theme.colorScheme.primary;
      chipText = '可发起';
    } else {
      action = '未绑定巡检模板，不可发起';
    }

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      station.name,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (chipText != null) _Chip(text: chipText, color: chipColor),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '模板：${station.templateName ?? '未绑定'} · 人工巡检 ${station.manualCnt} 项',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  action,
                  style: TextStyle(fontSize: 12, color: actionColor ?? theme.hintColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}
