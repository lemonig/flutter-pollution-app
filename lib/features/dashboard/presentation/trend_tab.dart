import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/empty_placeholder.dart';
import '../data/station_data_repository.dart';

/// 趋势分析：单因子曲线（与 Web 端趋势分析同源），支持逐时/按日粒度与上下限参考线。
class TrendTab extends ConsumerStatefulWidget {
  const TrendTab({super.key, required this.station});

  final StationBrief station;

  @override
  ConsumerState<TrendTab> createState() => _TrendTabState();
}

class _TrendTabState extends ConsumerState<TrendTab>
    with AutomaticKeepAliveClientMixin<TrendTab> {
  /// (标签, 时间跨度, 粒度)
  static const List<(String, Duration, String)> _modes = <(String, Duration, String)>[
    ('近24小时', Duration(hours: 24), 'raw'),
    ('近7天', Duration(days: 7), 'raw'),
    ('近30天', Duration(days: 30), 'day'),
  ];

  int? _factorId;
  int _modeIndex = 1; // 默认近7天逐时

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<StationFactor>> factors =
        ref.watch(factorsProvider(widget.station.id));

    // 因子未选/不在列表 → 默认第一个
    final List<StationFactor> list = factors.asData?.value ?? const <StationFactor>[];
    if (_factorId == null || list.every((StationFactor f) => f.id != _factorId)) {
      _factorId = list.isEmpty ? null : list.first.id;
    }

    return Column(
      children: <Widget>[
        // 因子切换
        Container(
          width: double.infinity,
          color: theme.colorScheme.surface,
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: factors.when(
            loading: () => const SizedBox(height: 34),
            error: (Object e, _) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('因子加载失败：$e', style: theme.textTheme.labelSmall),
            ),
            data: (List<StationFactor> list) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: <Widget>[
                  for (final StationFactor f in list)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(f.name),
                        selected: f.id == _factorId,
                        labelStyle: theme.textTheme.labelSmall!.copyWith(
                          color: f.id == _factorId
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                          fontWeight: f.id == _factorId ? FontWeight.w600 : FontWeight.w400,
                        ),
                        visualDensity: VisualDensity.compact,
                        onSelected: (bool _) => setState(() => _factorId = f.id),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        // 粒度切换
        Container(
          width: double.infinity,
          color: theme.colorScheme.surface,
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
          child: Row(
            children: <Widget>[
              for (int i = 0; i < _modes.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(_modes[i].$1),
                    selected: i == _modeIndex,
                    labelStyle: theme.textTheme.labelSmall!.copyWith(
                      color: i == _modeIndex
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                      fontWeight: i == _modeIndex ? FontWeight.w600 : FontWeight.w400,
                    ),
                    visualDensity: VisualDensity.compact,
                    onSelected: (bool _) => setState(() => _modeIndex = i),
                  ),
                ),
            ],
          ),
        ),
        Expanded(child: _buildChart(context)),
      ],
    );
  }

  Widget _buildChart(BuildContext context) {
    final int? factorId = _factorId;
    if (factorId == null) {
      return const EmptyPlaceholder(
        icon: Icons.show_chart,
        title: '暂无因子',
        message: '该站点未配置监测因子',
      );
    }

    final (String _, Duration span, String granularity) = _modes[_modeIndex];
    // 量化到小时/天，保证 family key 在多次 build 间稳定，否则会不停重建请求
    final DateTime now = DateTime.now();
    final DateTime end = 'day' == granularity
        ? DateTime(now.year, now.month, now.day)
        : DateTime(now.year, now.month, now.day, now.hour);
    final DateTime start = end.subtract(span);
    final TrendParams params = TrendParams(
      stationId: widget.station.id,
      factorId: factorId,
      start: start,
      end: end,
      granularity: granularity,
    );
    final AsyncValue<TrendData> trend = ref.watch(trendParamsProvider(params));

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(trendParamsProvider(params));
        await ref.read(trendParamsProvider(params).future);
      },
      child: trend.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace _) => ListView(
          children: <Widget>[
            const SizedBox(height: 100),
            EmptyPlaceholder(
              icon: Icons.cloud_off_outlined,
              title: '趋势数据加载失败',
              message: '$error\n\n下拉或点右上角刷新重试',
            ),
          ],
        ),
        data: (TrendData data) {
          final List<TrendPoint> points =
              data.points.where((TrendPoint p) => p.value != null).toList(growable: false);
          if (points.isEmpty) {
            return ListView(
              children: <Widget>[
                const SizedBox(height: 100),
                const EmptyPlaceholder(
                  icon: Icons.show_chart,
                  title: '暂无趋势数据',
                  message: '该因子在所选时间范围内没有有效数值；下拉可刷新',
                ),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            children: <Widget>[
              _TrendChartCard(data: data, points: points),
              const SizedBox(height: 8),
              _TrendLegend(data: data),
            ],
          );
        },
      ),
    );
  }
}

// ---------------- 趋势查询参数与 Provider ----------------

class TrendParams {
  const TrendParams({
    required this.stationId,
    required this.factorId,
    required this.start,
    required this.end,
    required this.granularity,
  });

  final int stationId;
  final int factorId;
  final DateTime start;
  final DateTime end;
  final String granularity;

  @override
  bool operator ==(Object other) =>
      other is TrendParams &&
      other.stationId == stationId &&
      other.factorId == factorId &&
      other.start == start &&
      other.end == end &&
      other.granularity == granularity;

  @override
  int get hashCode => Object.hash(stationId, factorId, start, end, granularity);
}

/// 单因子趋势（family 以 [TrendParams] 为 key）。
final trendParamsProvider =
    FutureProvider.family<TrendData, TrendParams>((Ref ref, TrendParams params) {
  return ref.watch(stationDataRepositoryProvider).trend(
        params.stationId,
        params.factorId,
        start: fmtStationTime(params.start),
        end: fmtStationTime(params.end),
        granularity: params.granularity,
      );
});

class _TrendChartCard extends StatelessWidget {
  const _TrendChartCard({required this.data, required this.points});

  final TrendData data;
  final List<TrendPoint> points;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    double y(TrendPoint p) => p.value!.toDouble();

    double minY = 0;
    double maxY = 0;
    for (final TrendPoint p in points) {
      final double v = y(p);
      if (v < minY) minY = v;
      if (v > maxY) maxY = v;
    }
    // 参考线也纳入范围
    for (final num? bound in <num?>[data.validUpper, data.validLower]) {
      if (bound != null) {
        final double v = bound.toDouble();
        if (v < minY) minY = v;
        if (v > maxY) maxY = v;
      }
    }
    if (maxY == minY) maxY = minY + 1;
    final double padding = (maxY - minY) * 0.12;
    minY -= padding;
    maxY += padding;

    final double maxYValue = points.map(y).reduce((double a, double b) => a > b ? a : b);

    return Container(
      padding: const EdgeInsets.fromLTRB(4, 14, 10, 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Text(
              '${data.factor.name} 趋势（${data.granularity == 'day' ? '按日' : '逐时'}）'
              '  峰值 ${_fmt(maxYValue, data.factor.decimals)} ${data.factor.unit ?? ''}',
              style: theme.textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 220,
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: (points.length - 1).toDouble(),
                minY: minY,
                maxY: maxY,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: _niceInterval(minY, maxY),
                  getDrawingHorizontalLine: (double v) => const FlLine(
                    color: Color(0x14000000),
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      interval: _niceInterval(minY, maxY),
                      getTitlesWidget: (double v, TitleMeta meta) => SideTitleWidget(
                        meta: meta,
                        child: Text(
                          _fmt(v, 2),
                          style: theme.textTheme.labelSmall!.copyWith(fontSize: 9.5),
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 26,
                      interval: (points.length / 4).clamp(1, double.infinity).toDouble(),
                      getTitlesWidget: (double v, TitleMeta meta) {
                        final int i = v.round();
                        if (i < 0 || i >= points.length || v % meta.appliedInterval != 0) {
                          return const SizedBox.shrink();
                        }
                        return SideTitleWidget(
                          meta: meta,
                          child: Text(
                            _shortTime(points[i].time, data.granularity),
                            style: theme.textTheme.labelSmall!.copyWith(fontSize: 9.5),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                extraLinesData: ExtraLinesData(
                  horizontalLines: <HorizontalLine>[
                    if (data.validUpper != null)
                      HorizontalLine(
                        y: data.validUpper!.toDouble(),
                        color: AppColors.danger.withValues(alpha: 0.65),
                        strokeWidth: 1,
                        dashArray: const <int>[5, 4],
                        label: HorizontalLineLabel(
                          show: true,
                          alignment: Alignment.topRight,
                          style: const TextStyle(
                            fontSize: 9.5,
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600,
                          ),
                          labelResolver: (HorizontalLine l) =>
                              '有效上限 ${_fmt(l.y, data.factor.decimals)}',
                        ),
                      ),
                    if (data.validLower != null && data.validLower! > 0)
                      HorizontalLine(
                        y: data.validLower!.toDouble(),
                        color: AppColors.warning.withValues(alpha: 0.6),
                        strokeWidth: 1,
                        dashArray: const <int>[5, 4],
                        label: HorizontalLineLabel(
                          show: true,
                          alignment: Alignment.bottomRight,
                          style: const TextStyle(
                            fontSize: 9.5,
                            color: AppColors.warning,
                            fontWeight: FontWeight.w600,
                          ),
                          labelResolver: (HorizontalLine l) =>
                              '有效下限 ${_fmt(l.y, data.factor.decimals)}',
                        ),
                      ),
                  ],
                ),
                lineTouchData: LineTouchData(
                  handleBuiltInTouches: true,
                  touchTooltipData: LineTouchTooltipData(
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    getTooltipColor: (FlSpot _) => AppColors.primaryDark.withValues(alpha: 0.92),
                    getTooltipItems: (List<FlSpot> spots) => <LineTooltipItem>[
                      for (final FlSpot s in spots)
                        LineTooltipItem(
                          '${points[s.x.round()].time}\n'
                          '${_fmt(s.y, data.factor.decimals)} ${data.factor.unit ?? ''}',
                          theme.textTheme.labelSmall!.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
                lineBarsData: <LineChartBarData>[
                  LineChartBarData(
                    spots: <FlSpot>[
                      for (int i = 0; i < points.length; i++)
                        FlSpot(i.toDouble(), y(points[i])),
                    ],
                    isCurved: true,
                    curveSmoothness: 0.2,
                    preventCurveOverShooting: true,
                    barWidth: 2,
                    color: theme.colorScheme.primary,
                    belowBarData: BarAreaData(
                      show: true,
                      color: theme.colorScheme.primary.withValues(alpha: 0.07),
                    ),
                    dotData: const FlDotData(show: false),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _fmt(num v, int? decimals) {
    final int d = (decimals == null || decimals < 0 || decimals > 4) ? 2 : decimals;
    return v.toDouble().toStringAsFixed(d);
  }

  /// 取「好看」的纵轴间隔：总范围 / 4 再取 1/2/5×10^n。
  static double _niceInterval(double minY, double maxY) {
    final double raw = (maxY - minY) / 4;
    if (raw <= 0) return 1;
    final double mag = _pow10(raw.truncate().toString().length - 1);
    for (final double m in <double>[1, 2, 2.5, 5, 10]) {
      if (raw <= m * mag) return m * mag;
    }
    return 10 * mag;
  }

  static double _pow10(int n) {
    double v = 1;
    for (int i = 0; i < n; i++) {
      v *= 10;
    }
    return v;
  }

  static String _shortTime(String time, String granularity) {
    // '2026-11-10 21:00' / '2026-11-10'
    if (granularity == 'day') return time.length >= 10 ? time.substring(5, 10) : time;
    return time.length >= 16 ? time.substring(5, 16) : time;
  }
}

/// 图例：参考线说明。
class _TrendLegend extends StatelessWidget {
  const _TrendLegend({required this.data});

  final TrendData data;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    Widget legendDot(Color color, String label) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(label, style: theme.textTheme.labelSmall),
        ],
      );
    }

    return Wrap(
      spacing: 14,
      runSpacing: 4,
      children: <Widget>[
        if (data.validUpper != null)
          legendDot(AppColors.danger, '有效上限（超过视为无效）'),
        if (data.validLower != null && data.validLower! > 0)
          legendDot(AppColors.warning, '有效下限'),
        legendDot(theme.colorScheme.primary, '${data.factor.name} 监测值'),
      ],
    );
  }
}
