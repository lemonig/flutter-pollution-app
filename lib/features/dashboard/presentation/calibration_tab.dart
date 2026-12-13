import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/empty_placeholder.dart';
import '../data/station_data_repository.dart';

/// 校准记录：CN=3020 calibrationRecords
/// （标液1~3 浓度/测量过程值 + 标准曲线截距/斜率/二次多项式系数，列含义与 Web 端一致）。
class CalibrationTab extends ConsumerStatefulWidget {
  const CalibrationTab({super.key, required this.station});

  final StationBrief station;

  @override
  ConsumerState<CalibrationTab> createState() => _CalibrationTabState();
}

class _CalibrationTabState extends ConsumerState<CalibrationTab>
    with AutomaticKeepAliveClientMixin<CalibrationTab> {
  static const List<(String, int)> _ranges = <(String, int)>[
    ('近7天', 7),
    ('近30天', 30),
    ('近90天', 90),
  ];

  int _rangeIndex = 1; // 默认近30天（与 Web 端一致）

  final List<CalibrationRecord> _items = <CalibrationRecord>[];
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
      final List<CalibrationRecord> list = await _fetch(1);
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
      final List<CalibrationRecord> list = await _fetch(_page + 1);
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

  Future<List<CalibrationRecord>> _fetch(int page) {
    final (String _, int days) = _ranges[_rangeIndex];
    final DateTime end = DateTime.now();
    final DateTime start = end.subtract(Duration(days: days));
    return ref
        .read(stationDataRepositoryProvider)
        .calibrations(
          widget.station.id,
          start: fmtStationTime(start),
          end: fmtStationTime(end),
          page: page,
          size: _pageSize,
        )
        .then(((List<CalibrationRecord>, int) r) => r.$1);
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
                      title: '校准记录加载失败',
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
              icon: Icons.tune_outlined,
              title: '暂无校准记录',
              message: '所选时间范围内没有 CN=3020 校准数据；换个范围试试',
            ),
          )
        else ...<Widget>[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
            sliver: SliverList.separated(
              itemCount: _items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (BuildContext context, int index) =>
                  _CalibrationCard(record: _items[index]),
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

/// 校准记录卡：标液浓度/测量过程值 + 曲线参数。
class _CalibrationCard extends StatelessWidget {
  const _CalibrationCard({required this.record});

  final CalibrationRecord record;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    Widget curveCell(String label, String? value) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(label, style: theme.textTheme.labelSmall),
          const SizedBox(width: 4),
          Text(
            value ?? '--',
            style: theme.textTheme.bodySmall!.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      );
    }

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
                Text(record.datatime, style: theme.textTheme.labelSmall),
              ],
            ),
            const SizedBox(height: 8),
            _SolutionRow(
              no: 1,
              standard: record.standard1,
              measure: record.measure1,
            ),
            if (record.standard2 != null || record.measure2 != null)
              _SolutionRow(
                no: 2,
                standard: record.standard2,
                measure: record.measure2,
              ),
            if (record.standard3 != null || record.measure3 != null)
              _SolutionRow(
                no: 3,
                standard: record.standard3,
                measure: record.measure3,
              ),
            if (_hasCurveInfo) ...<Widget>[
              const SizedBox(height: 6),
              Divider(height: 0.8, thickness: 0.8, color: theme.dividerColor),
              const SizedBox(height: 6),
              Wrap(
                spacing: 10,
                runSpacing: 2,
                children: <Widget>[
                  curveCell('曲线截距', record.curveIntercept),
                  curveCell('曲线斜率', record.curveSlope),
                  curveCell('二次多项式系数', record.curveQuadratic),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  bool get _hasCurveInfo =>
      record.curveIntercept != null ||
      record.curveSlope != null ||
      record.curveQuadratic != null;
}

/// 一行标液数据：标液N浓度 / 测量过程值。
class _SolutionRow extends StatelessWidget {
  const _SolutionRow({
    required this.no,
    required this.standard,
    required this.measure,
  });

  final int no;
  final String? standard;
  final String? measure;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              '标液$no',
              style: theme.textTheme.labelSmall!.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          const SizedBox(
            width: 76,
            child: Text('浓度', style: TextStyle(fontSize: 12, height: 1.45, color: AppColors.textMuted)),
          ),
          Expanded(
            child: Text(
              standard ?? '--',
              style: theme.textTheme.bodySmall!.copyWith(
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(
            width: 62,
            child: Text('测量过程值',
                style: TextStyle(fontSize: 12, height: 1.45, color: AppColors.textMuted)),
          ),
          Expanded(
            child: Text(
              measure ?? '--',
              style: theme.textTheme.bodySmall!.copyWith(
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
