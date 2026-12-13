import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/empty_placeholder.dart';
import '../data/station_data_repository.dart';

/// 历史数据：2013 水样按时间分组（一组 = 同一时刻全部因子），可分页。
class HistoryTab extends ConsumerStatefulWidget {
  const HistoryTab({super.key, required this.station});

  final StationBrief station;

  @override
  ConsumerState<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends ConsumerState<HistoryTab>
    with AutomaticKeepAliveClientMixin<HistoryTab> {
  /// 时间范围选项（小时表数据，天然到小时粒度）。
  static const List<(String, Duration)> _ranges = <(String, Duration)>[
    ('近24小时', Duration(hours: 24)),
    ('近3天', Duration(days: 3)),
    ('近7天', Duration(days: 7)),
    ('近30天', Duration(days: 30)),
  ];

  int _rangeIndex = 2; // 默认近7天
  int? _loadedStationId;
  int _loadedRangeIndex = -1;
  DateTime? _loadedAt;

  final List<HistoryGroup> _groups = <HistoryGroup>[];
  int _page = 0;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  int _total = 0;

  static const int _pageSize = 24;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _maybeLoad();
  }

  void _maybeLoad({bool force = false}) {
    final DateTime now = DateTime.now();
    final bool stationChanged = _loadedStationId != widget.station.id;
    final bool rangeChanged = _loadedRangeIndex != _rangeIndex;
    // 只有「还没有成功加载过」且无错误时才做首次加载，避免错误态下每次 build 重复请求
    final bool stale = (_loadedAt == null && _error == null) ||
        (_loadedAt != null && now.difference(_loadedAt!) > const Duration(minutes: 5));

    if (!_loading &&
        (force || stationChanged || rangeChanged || (_groups.isEmpty && stale))) {
      _reload();
    }
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
      _groups.clear();
      _page = 0;
      _hasMore = true;
    });
    try {
      final (List<HistoryGroup> list, int total) =
          await _fetch(1);
      if (!mounted) return;
      setState(() {
        _groups.addAll(list);
        _total = total;
        _hasMore = list.length >= _pageSize;
        _page = 1;
        _loadedStationId = widget.station.id;
        _loadedRangeIndex = _rangeIndex;
        _loadedAt = DateTime.now();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
        _loadedStationId = widget.station.id;
        _loadedRangeIndex = _rangeIndex;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final (List<HistoryGroup> list, _) = await _fetch(_page + 1);
      if (!mounted) return;
      setState(() {
        _groups.addAll(list);
        _hasMore = list.length >= _pageSize;
        _page += 1;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<(List<HistoryGroup>, int)> _fetch(int page) {
    final (String label, Duration span) = _ranges[_rangeIndex];
    final DateTime end = DateTime.now();
    final DateTime start = end.subtract(span);
    return ref.read(stationDataRepositoryProvider).history(
          widget.station.id,
          start: fmtStationTime(start),
          end: fmtStationTime(end),
          page: page,
          size: _pageSize,
        );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    _maybeLoad();

    return RefreshIndicator(
      onRefresh: () async => _reload(),
      child: _loading && _groups.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _groups.isEmpty
              ? ListView(
                  children: <Widget>[
                    const SizedBox(height: 100),
                    EmptyPlaceholder(
                      icon: Icons.cloud_off_outlined,
                      title: '历史数据加载失败',
                      message: '$_error\n\n下拉或点右上角刷新重试',
                    ),
                  ],
                )
              : _buildList(context),
    );
  }

  Widget _buildList(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final (String label, _) = _ranges[_rangeIndex];

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    children: <Widget>[
                      for (int i = 0; i < _ranges.length; i++) _buildRangeChip(i),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_groups.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyPlaceholder(
              icon: Icons.history_outlined,
              title: '该时间范围内暂无数据',
              message: '$label 内没有 2013 水样记录，换个时间范围试试',
            ),
          )
        else ...<Widget>[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
            sliver: SliverList.separated(
              itemCount: _groups.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (BuildContext context, int index) =>
                  _HistoryGroupCard(group: _groups[index]),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
              child: Column(
                children: <Widget>[
                  if (_hasMore)
                    AppGhostButton(
                      label: _loadingMore ? '加载中…' : '加载更多（共 $_total 组）',
                      height: 40,
                      onPressed: _loadingMore ? null : _loadMore,
                    )
                  else
                    Text(
                      '共 $_total 组数据',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall,
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRangeChip(int index) {
    final ThemeData theme = Theme.of(context);
    final bool selected = index == _rangeIndex;
    return ChoiceChip(
      label: Text(_ranges[index].$1),
      selected: selected,
      labelStyle: theme.textTheme.labelSmall!.copyWith(
        color: selected ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
      ),
      visualDensity: VisualDensity.compact,
      onSelected: (bool _) {
        if (_rangeIndex == index) return;
        setState(() => _rangeIndex = index);
        _reload();
      },
    );
  }
}

/// 一组（同一时刻）水样数据卡。
class _HistoryGroupCard extends StatelessWidget {
  const _HistoryGroupCard({required this.group});

  final HistoryGroup group;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.schedule, size: 13, color: theme.hintColor),
                const SizedBox(width: 4),
                Text(
                  group.datatime,
                  style: theme.textTheme.titleSmall,
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final FactorValue item in group.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 96,
                      child: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        item.displayValue,
                        textAlign: TextAlign.right,
                        style: theme.textTheme.bodyMedium!.copyWith(
                          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                          color: item.abnormal ? AppColors.danger : null,
                          fontWeight: item.abnormal ? FontWeight.w600 : null,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: Text(
                        item.unit ?? '',
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                    _FlagBadge(item: item),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 设备标记：N 绿点，异常红底码。
class _FlagBadge extends StatelessWidget {
  const _FlagBadge({required this.item});

  final FactorValue item;

  @override
  Widget build(BuildContext context) {
    if (item.value == null) {
      return const SizedBox.shrink();
    }
    final bool abnormal = item.abnormal;
    return Container(
      width: 34,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: abnormal ? AppColors.dangerSoft : AppColors.successSoft,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        (item.flag == null || item.flag!.isEmpty) ? 'N' : item.flag!,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          height: 1.1,
          fontWeight: FontWeight.w600,
          color: abnormal ? AppColors.danger : AppColors.success,
        ),
      ),
    );
  }
}
