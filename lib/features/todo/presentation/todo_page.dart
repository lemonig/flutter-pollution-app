import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/empty_placeholder.dart';
import '../data/order_repository.dart';
import '../domain/todo_order.dart';
import 'accept_order_page.dart';
import 'order_finish_page.dart';
import 'station_build_page.dart';
import '../../inspect/presentation/inspect_form_page.dart';

/// 待办（首页）：本人负责站点的「待接单 / 处理中」工单。
///
/// 数据源：app-service `GET /orders/todo`（按 token 用户过滤）
class TodoPage extends ConsumerStatefulWidget {
  const TodoPage({super.key});

  @override
  ConsumerState<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends ConsumerState<TodoPage> {
  @override
  void initState() {
    super.initState();
    // 进入即刷新：退出换账号后不沿用上一个账号的缓存列表
    Future<void>.microtask(() => ref.invalidate(todoOrdersProvider));
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<TodoOrder>> orders = ref.watch(todoOrdersProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('待办'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新',
            onPressed: () => ref.invalidate(todoOrdersProvider),
            icon: const Icon(Icons.refresh, size: 20),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(todoOrdersProvider);
          await ref.read(todoOrdersProvider.future);
        },
        child: orders.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (Object error, StackTrace _) => ListView(
            children: <Widget>[
              const SizedBox(height: 100),
              EmptyPlaceholder(
                icon: Icons.cloud_off_outlined,
                title: '工单加载失败',
                message: '$error\n\n下拉或点右上角刷新重试',
              ),
            ],
          ),
          data: (List<TodoOrder> list) {
            if (list.isEmpty) {
              return ListView(
                children: const <Widget>[
                  SizedBox(height: 120),
                  EmptyPlaceholder(
                    icon: Icons.assignment_outlined,
                    title: '暂无待办工单',
                    message: '平台派单后会出现在这里；下拉可刷新',
                  ),
                ],
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (BuildContext context, int index) => _OrderCard(
                order: list[index],
                onTap: () => _openDetail(context, list[index]),
              ),
            );
          },
        ),
      ),
    );
  }

  void _openDetail(BuildContext context, TodoOrder order) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext ctx) => _OrderDetailSheet(order: order),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, required this.onTap});

  final TodoOrder order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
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
                      order.stationName ?? '未知站点',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _StatusChip(order: order),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  _Tag(text: order.taskType, color: theme.colorScheme.primary),
                  if (order.deviceName != null && order.deviceName!.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 6),
                    _Tag(text: order.deviceName!, color: Colors.blueGrey),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                order.taskContent?.isNotEmpty == true ? order.taskContent! : (order.dispatchReason ?? '—'),
                style: theme.textTheme.bodyMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Icon(Icons.schedule, size: 13, color: theme.hintColor),
                  const SizedBox(width: 4),
                  Text(order.taskTime ?? '', style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      order.taskNumber,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.order});

  final TodoOrder order;

  @override
  Widget build(BuildContext context) {
    final Color color = order.isPending ? Colors.orange : Colors.blue;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(order.statusLabel, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w600)),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 11)),
    );
  }
}

class _OrderDetailSheet extends ConsumerStatefulWidget {
  const _OrderDetailSheet({required this.order});

  final TodoOrder order;

  @override
  ConsumerState<_OrderDetailSheet> createState() => _OrderDetailSheetState();
}

class _OrderDetailSheetState extends ConsumerState<_OrderDetailSheet> {
  bool _submitting = false;

  /// 附录B 巡检工单：巡检计划下发（区别于历史演示的巡检类型单），办结走巡检单页
  bool get _isInspect => widget.order.taskSourceCode == 'inspect_plan';

  /// 建站工单：只有平台下发的上传参数，没有表单要填，走独立的建站页
  bool get _isStationBuild => widget.order.isStationBuildOrder;

  @override
  Widget build(BuildContext context) {
    final TodoOrder o = widget.order;
    final ThemeData theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text('工单详情', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ),
              _StatusChip(order: o),
            ],
          ),
          const SizedBox(height: 12),
          _row('工单号', o.taskNumber),
          _row('站点', o.stationName ?? '—'),
          _row('类型', o.taskType),
          _row('设备 / 单元', o.deviceName ?? '—'),
          _row('内容', o.taskContent ?? o.dispatchReason ?? '—'),
          _row('发生时间', o.taskTime ?? '—'),
          _row('接单人', o.orderTakerName ?? '未派单'),
          if (o.handleResult != null && o.handleResult!.isNotEmpty) _row('处理结果', o.handleResult!),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: o.isPending
                ? FilledButton(
                    onPressed: _submitting ? null : _accept,
                    child: Text(_submitting ? '提交中…' : '接单'),
                  )
                : (o.isProcessing
                    ? FilledButton.icon(
                        onPressed: _submitting ? null : _openFinish,
                        icon: Icon(_isStationBuild ? Icons.settings_ethernet : Icons.edit_note, size: 18),
                        label: Text(_isStationBuild
                            ? '查看建站信息'
                            : (_isInspect ? '填写巡检单' : (o.isRepairOrder ? '填写检修记录' : '处理工单'))),
                      )
                    : const FilledButton(
                        onPressed: null,
                        child: Text('已办结'),
                      )),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 88,
            child: Text(label, style: TextStyle(color: Theme.of(context).hintColor, fontSize: 13)),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 13.5))),
        ],
      ),
    );
  }

  /// 进入处理页：先关掉弹层，再在同一个 Navigator 上推全屏页
  Future<void> _openFinish() async {
    final NavigatorState nav = Navigator.of(context);
    nav.pop();
    if (_isStationBuild) {
      await nav.push<bool>(
        MaterialPageRoute<bool>(builder: (_) => StationBuildPage(order: widget.order)),
      );
      ref.invalidate(todoOrdersProvider);
      return;
    }
    if (_isInspect) {
      await nav.push<bool>(
        MaterialPageRoute<bool>(builder: (_) => InspectFormPage(order: widget.order)),
      );
      ref.invalidate(todoOrdersProvider);
      return;
    }
    await nav.push<bool>(
      MaterialPageRoute<bool>(builder: (_) => OrderFinishPage(order: widget.order)),
    );
  }

  /// 接单前先进「确认接单」页：那里要定位、画地图、判围栏，
  /// 位置也必须在那一刻绑定，所以不再从这个弹层直接调接口。
  Future<void> _accept() async {
    final NavigatorState nav = Navigator.of(context);
    setState(() => _submitting = true);

    final bool? ok = await nav.push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AcceptOrderPage(
          order: widget.order,
          // 建站工单接单不校验围栏，范围校验在「完成建站」时做
          exemptFence: _isStationBuild,
        ),
      ),
    );

    if (!mounted) return;
    setState(() => _submitting = false);
    if (ok == true) {
      ref.invalidate(todoOrdersProvider);
      nav.pop(); // 关掉工单详情弹层
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已接单')));
      // 接单成功直接进表单页（巡检单→巡检表单，其余→处理表单），
      // 不必再回主页找单；不想立即填写时，从表单页返回就直达待办主页
      // （弹层和接单页都已出栈，主页是栈里唯一的上一页）。
      await nav.push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => _isStationBuild
              ? StationBuildPage(order: widget.order)
              : (_isInspect ? InspectFormPage(order: widget.order) : OrderFinishPage(order: widget.order)),
        ),
      );
      ref.invalidate(todoOrdersProvider);
    }
  }
}
