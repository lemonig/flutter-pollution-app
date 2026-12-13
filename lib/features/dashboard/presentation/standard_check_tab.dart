import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/empty_placeholder.dart';
import '../data/station_data_repository.dart';

/// 标液核查：CN=2062 标样数据（仪器测试值 vs 标准液浓度 + 相对误差 + 是否报警）。
class StandardCheckTab extends ConsumerStatefulWidget {
  const StandardCheckTab({super.key, required this.station});

  final StationBrief station;

  @override
  ConsumerState<StandardCheckTab> createState() => _StandardCheckTabState();
}

class _StandardCheckTabState extends ConsumerState<StandardCheckTab>
    with AutomaticKeepAliveClientMixin<StandardCheckTab> {
  static const List<(String, int)> _ranges = <(String, int)>[
    ('近7天', 7),
    ('近30天', 30),
    ('近90天', 90),
  ];

  int _rangeIndex = 1; // 默认近30天（与 Web 端一致）

  final List<StandardCheck> _items = <StandardCheck>[];
  int _page = 0;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  int? _loadedStationId;
  int _loadedRangeIndex = -1;

  static const int _pageSize = 20;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _maybeLoad();
  }

  void _maybeLoad({bool force = false}) {
    final bool changed = _loadedStationId != widget.station.id ||
        _loadedRangeIndex != _rangeIndex ||
        _items.isEmpty && _error == null && _loadedStationId == null;
    if (!_loading && (force || changed)) {
      _reload();
    }
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
      _items.clear();
      _page = 0;
      _hasMore = true;
    });
    try {
      final List<StandardCheck> list = await _fetch(1);
      if (!mounted) return;
      setState(() {
        _items.addAll(list);
        _hasMore = list.length >= _pageSize;
        _page = 1;
        _loadedStationId = widget.station.id;
        _loadedRangeIndex = _rangeIndex;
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
      final List<StandardCheck> list = await _fetch(_page + 1);
      if (!mounted) return;
      setState(() {
        _items.addAll(list);
        _hasMore = list.length >= _pageSize;
        _page += 1;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<List<StandardCheck>> _fetch(int page) {
    final (String _, int days) = _ranges[_rangeIndex];
    final DateTime end = DateTime.now();
    final DateTime start = end.subtract(Duration(days: days));
    return ref
        .read(stationDataRepositoryProvider)
        .standardChecks(
          widget.station.id,
          start: fmtStationTime(start),
          end: fmtStationTime(end),
          page: page,
          size: _pageSize,
        )
        .then(((List<StandardCheck>, int) r) => r.$1);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    _maybeLoad();

    return RefreshIndicator(
      onRefresh: () async => _reload(),
      child: _loading && _items.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _items.isEmpty
              ? ListView(
                  children: <Widget>[
                    const SizedBox(height: 100),
                    EmptyPlaceholder(
                      icon: Icons.cloud_off_outlined,
                      title: '标液核查加载失败',
                      message: '$_error\n\n下拉或点右上角刷新重试',
                    ),
                  ],
                )
              : _buildList(context),
    );
  }

  Widget _buildList(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Wrap(
              spacing: 6,
              children: <Widget>[
                for (int i = 0; i < _ranges.length; i++) _buildRangeChip(i),
              ],
            ),
          ),
        ),
        if (_items.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyPlaceholder(
              icon: Icons.science_outlined,
              title: '暂无标液核查记录',
              message: '所选时间范围内没有 CN=2062 标样数据；换个范围试试',
            ),
          )
        else ...<Widget>[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
            sliver: SliverList.separated(
              itemCount: _items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (BuildContext context, int index) =>
                  _CheckCard(record: _items[index]),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
              child: _hasMore
                  ? AppGhostButton(
                      label: _loadingMore ? '加载中…' : '加载更多',
                      height: 40,
                      onPressed: _loadingMore ? null : _loadMore,
                    )
                  : Center(
                      child: Text('已加载全部 ${_items.length} 条',
                          style: theme.textTheme.labelSmall),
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

/// 标液核查记录卡。
class _CheckCard extends StatelessWidget {
  const _CheckCard({required this.record});

  final StandardCheck record;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String diff = record.difference == null
        ? '--'
        : '${_fmt(record.difference!)}%';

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
                Expanded(
                  child: Text(
                    record.factorName,
                    style: theme.textTheme.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                StatusPill(
                  label: record.isAlarm ? '报警' : '正常',
                  color: record.isAlarm ? AppColors.danger : AppColors.success,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              record.datatime,
              style: theme.textTheme.labelSmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                _cell(theme, '仪器测试值', _fmtOpt(record.checkv)),
                _vDivider(theme),
                _cell(theme, '标准液浓度', _fmtOpt(record.standard)),
                _vDivider(theme),
                _cell(theme, '相对误差', diff, highlight: record.isAlarm),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _fmt(num v) => v.toDouble().toStringAsFixed(2);

  static String _fmtOpt(num? v) => v == null ? '--' : _fmt(v);

  static Widget _cell(ThemeData theme, String label, String value,
      {bool highlight = false}) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: theme.textTheme.labelSmall),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleSmall!.copyWith(
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              color: highlight ? AppColors.danger : null,
            ),
          ),
        ],
      ),
    );
  }

  static Widget _vDivider(ThemeData theme) {
    return Container(
      width: 0.8,
      height: 28,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: theme.dividerColor,
    );
  }
}
