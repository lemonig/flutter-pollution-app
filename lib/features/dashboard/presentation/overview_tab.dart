import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/empty_placeholder.dart';
import '../data/station_data_repository.dart';

/// 总览：最新一组 2013 水样数据（当前值卡片）。
///
/// 数据源：`GET /station-data/latest`；超标染红、达标染绿，设备标记异常显示标记码。
class OverviewTab extends ConsumerWidget {
  const OverviewTab({super.key, required this.station});

  final StationBrief station;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<LatestGroup> latest = ref.watch(latestGroupProvider);

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(latestGroupProvider);
        await ref.read(latestGroupProvider.future);
      },
      child: latest.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace _) => ListView(
          children: <Widget>[
            const SizedBox(height: 100),
            EmptyPlaceholder(
              icon: Icons.cloud_off_outlined,
              title: '监测数据加载失败',
              message: '$error\n\n下拉或点右上角刷新重试',
            ),
          ],
        ),
        data: (LatestGroup group) {
          if (group.datatime == null || group.items.isEmpty) {
            return ListView(
              children: <Widget>[
                const SizedBox(height: 100),
                const EmptyPlaceholder(
                  icon: Icons.insights_outlined,
                  title: '暂无监测数据',
                  message: '该站点还没有 2013 水样数据；下拉可刷新',
                ),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            children: <Widget>[
              _LatestHeader(datatime: group.datatime!),
              const SizedBox(height: 10),
              for (final List<FactorValue> row in _chunk(group.items, 2)) ...<Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    for (final (int i, FactorValue item) in row.indexed)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(left: i == 0 ? 0 : 5, bottom: 8),
                          child: _FactorValueCard(item: item),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Text(
                '* 数据为 CN=2013 小时水样，标记 N 表示正常；与 Web 端「站点数据-历史数据」同源',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          );
        },
      ),
    );
  }

  static List<List<T>> _chunk<T>(List<T> list, int size) {
    final List<List<T>> out = <List<T>>[];
    for (int i = 0; i < list.length; i += size) {
      out.add(list.sublist(i, (i + size > list.length) ? list.length : i + size));
    }
    return out;
  }
}

/// 头部：数据时间（渐变卡）。
class _LatestHeader extends StatelessWidget {
  const _LatestHeader({required this.datatime});

  final String datatime;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        gradient: AppColors.brandGradient,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('最新一组水样数据', style: theme.textTheme.labelMedium!.copyWith(color: Colors.white70)),
          const SizedBox(height: 4),
          Row(
            children: <Widget>[
              Icon(Icons.schedule, size: 14, color: Colors.white.withValues(alpha: 0.9)),
              const SizedBox(width: 4),
              Text(
                datatime,
                style: theme.textTheme.titleMedium!.copyWith(color: Colors.white),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 单因子当前值卡：名称 + 大字号等宽数字 + 单位 + 状态。
class _FactorValueCard extends StatelessWidget {
  const _FactorValueCard({required this.item});

  final FactorValue item;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool abnormal = item.abnormal;
    final Color valueColor = abnormal ? AppColors.danger : AppColors.success;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: abnormal ? AppColors.danger.withValues(alpha: 0.35) : theme.dividerColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              if (abnormal)
                Text(
                  item.isAlarm ? '超标' : '标记 ${item.flag}',
                  style: theme.textTheme.labelSmall!.copyWith(color: AppColors.danger),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            item.displayValue,
            style: theme.textTheme.headlineSmall!.copyWith(
              color: item.value == null ? theme.hintColor : valueColor,
            ),
          ),
          if (item.unit != null && item.unit!.isNotEmpty)
            Text(item.unit!, style: theme.textTheme.labelSmall),
        ],
      ),
    );
  }
}
