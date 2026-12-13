import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/empty_placeholder.dart';
import '../data/station_data_repository.dart';
import 'calibration_tab.dart';
import 'history_tab.dart';
import 'overview_tab.dart';
import 'standard_check_tab.dart';
import 'trend_tab.dart';

/// 数据看板：站点水样数据（对标 Web 端 /station_data 页面）。
///
/// 结构：站点条（切换 + 在线状态）+ 5 个子页
/// [总览（最新一组 2013）] [历史数据] [趋势分析] [标液核查（2062）] [校准记录（3020）]。
class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<StationBrief>> stations = ref.watch(stationsProvider);
    final StationBrief? station = ref.watch(activeStationProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('看板'),
        actions: <Widget>[
          if (stations.asData?.value.isNotEmpty ?? false)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton(
                onPressed: () => _pickStation(context, ref, station),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        station?.name ?? '选择站点',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ),
                    const Icon(Icons.swap_horiz, size: 16, color: Colors.white),
                  ],
                ),
              ),
            ),
        ],
      ),
      body: stations.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace _) => ListView(
          children: <Widget>[
            const SizedBox(height: 120),
            EmptyPlaceholder(
              icon: Icons.cloud_off_outlined,
              title: '站点列表加载失败',
              message: '$error\n\n下拉或点右上角刷新重试',
              action: AppGhostButton(
                label: '重试',
                height: 40,
                onPressed: () => ref.invalidate(stationsProvider),
              ),
            ),
          ],
        ),
        data: (List<StationBrief> list) {
          if (list.isEmpty) {
            return const EmptyPlaceholder(
              icon: Icons.location_off_outlined,
              title: '暂无可查看的站点',
              message: '当前账号未配置站点权限，请联系管理员',
            );
          }
          return _DashboardBody(station: station!);
        },
      ),
    );
  }

  Future<void> _pickStation(BuildContext context, WidgetRef ref, StationBrief? current) async {
    final List<StationBrief> stations =
        ref.read(stationsProvider).asData?.value ?? const <StationBrief>[];
    final StationBrief? picked = await showModalBottomSheet<StationBrief>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext ctx) => _StationPickerSheet(stations: stations, currentId: current?.id),
    );
    if (picked != null) {
      ref.read(selectedStationIdProvider.notifier).select(picked.id);
    }
  }
}

class _DashboardBody extends ConsumerWidget {
  const _DashboardBody({required this.station});

  final StationBrief station;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);

    return DefaultTabController(
      length: 5,
      child: Column(
        children: <Widget>[
          _StationBar(station: station),
          Container(
            color: theme.colorScheme.surface,
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: theme.colorScheme.primary,
              unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
              indicatorColor: theme.colorScheme.primary,
              labelStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              unselectedLabelStyle: const TextStyle(fontSize: 13.5),
              dividerColor: Colors.transparent,
              tabs: const <Widget>[
                Tab(text: '总览'),
                Tab(text: '历史数据'),
                Tab(text: '趋势分析'),
                Tab(text: '标液核查'),
                Tab(text: '校准记录'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: <Widget>[
                OverviewTab(station: station),
                HistoryTab(station: station),
                TrendTab(station: station),
                StandardCheckTab(station: station),
                CalibrationTab(station: station),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 站点条：站名 + 在线状态。
class _StationBar extends StatelessWidget {
  const _StationBar({required this.station});

  final StationBrief station;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Container(
      width: double.infinity,
      color: theme.colorScheme.surface,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Row(
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.water_drop_outlined,
              size: 18,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  station.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                if (station.stationCode != null)
                  Text(
                    '编号 ${station.stationCode}',
                    style: theme.textTheme.labelSmall,
                  ),
              ],
            ),
          ),
          StatusPill(
            label: station.online ? '在线' : '离线',
            color: station.online ? AppColors.success : AppColors.offline,
          ),
        ],
      ),
    );
  }
}

class _StationPickerSheet extends StatelessWidget {
  const _StationPickerSheet({required this.stations, this.currentId});

  final List<StationBrief> stations;
  final int? currentId;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('选择站点（${stations.length}）', style: theme.textTheme.titleSmall),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: stations.length,
                itemBuilder: (BuildContext ctx, int i) {
                  final StationBrief s = stations[i];
                  final bool selected = s.id == currentId;
                  return ListTile(
                    leading: Icon(
                      selected ? Icons.check_circle : Icons.radio_button_unchecked,
                      color: selected ? theme.colorScheme.primary : theme.hintColor,
                      size: 20,
                    ),
                    title: Text(s.name, style: theme.textTheme.bodyMedium),
                    trailing: StatusPill(
                      label: s.online ? '在线' : '离线',
                      color: s.online ? AppColors.success : AppColors.offline,
                    ),
                    onTap: () => Navigator.of(ctx).pop(s),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
