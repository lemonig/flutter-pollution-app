import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/empty_placeholder.dart';
import '../data/station_repository.dart';
import '../domain/my_station.dart';

/// 我的站点：当前登录人负责运维的站点列表（运维=授权站点，管理员=全部）。
class MyStationsPage extends ConsumerWidget {
  const MyStationsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<MyStation>> stations = ref.watch(myStationsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('我的站点')),
      body: stations.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace _) => RefreshIndicator(
          onRefresh: () => _refresh(ref),
          child: ListView(
            children: <Widget>[
              const SizedBox(height: 120),
              EmptyPlaceholder(
                icon: Icons.cloud_off_outlined,
                title: '站点列表加载失败',
                message: '$error\n\n下拉刷新重试',
              ),
            ],
          ),
        ),
        data: (List<MyStation> list) {
          if (list.isEmpty) {
            return RefreshIndicator(
              onRefresh: () => _refresh(ref),
              child: ListView(
                children: const <Widget>[
                  SizedBox(height: 120),
                  EmptyPlaceholder(
                    icon: Icons.location_city_outlined,
                    title: '暂无负责的站点',
                    message: '还没有配置给你的运维站点，请联系管理员在后台授权',
                  ),
                ],
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () => _refresh(ref),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, int index) => _StationCard(station: list[index]),
            ),
          );
        },
      ),
    );
  }

  Future<void> _refresh(WidgetRef ref) {
    ref.invalidate(myStationsProvider);
    return ref.read(myStationsProvider.future);
  }
}

class _StationCard extends StatelessWidget {
  const _StationCard({required this.station});

  final MyStation station;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  station.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _StatusPill(station: station),
            ],
          ),
          if (station.stationCode != null) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              '站点编号 ${station.stationCode}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
          ],
          const SizedBox(height: 10),
          ..._infoRows(context),
        ],
      ),
    );
  }

  /// 有值才显示的行：运维单位 / 所属企业 / 站址 / 应急联系 / 建站验收
  List<Widget> _infoRows(BuildContext context) {
    return <Widget?>[
      _infoRow(context, Icons.engineering_outlined, '运维单位',
          station.operateCompany),
      _infoRow(context, Icons.business_outlined, '所属企业', station.enterprise),
      _infoRow(context, Icons.place_outlined, '站址', station.address),
      _infoRow(
        context,
        Icons.contact_phone_outlined,
        '应急联系',
        _joinNonEmpty(station.emergencyContact, station.emergencyCall),
      ),
      _infoRow(
        context,
        Icons.event_available_outlined,
        '建站 / 验收',
        _joinNonEmpty(station.buildDate, station.acceptanceTime),
      ),
    ].whereType<Widget>().toList();
  }

  Widget? _infoRow(BuildContext context, IconData icon, String label, String? value) {
    if (value == null || value.isEmpty) return null;
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 15, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String? _joinNonEmpty(String? a, String? b) {
    final String joined = <String>[
      if (a != null && a.isNotEmpty) a,
      if (b != null && b.isNotEmpty) b,
    ].join('  ·  ');
    return joined.isEmpty ? null : joined;
  }
}

/// 在线状态：在线=绿、停运=黄、离线=灰蓝
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.station});

  final MyStation station;

  @override
  Widget build(BuildContext context) {
    final (Color color, Color bg) = switch (station.statusLabel) {
      '在线' => (AppColors.success, AppColors.successSoft),
      '停运' => (AppColors.warning, AppColors.warningSoft),
      _ => (AppColors.offline, AppColors.disabled),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(100)),
      child: Text(
        station.statusLabel,
        style: TextStyle(
          fontSize: 11,
          height: 1.3,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
