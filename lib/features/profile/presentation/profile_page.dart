import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/storage/app_storage.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/providers/auth_providers.dart';
import '../../station/data/station_repository.dart';
import '../../station/domain/my_station.dart';
import '../../station/presentation/my_stations_page.dart';

/// 我的：账号信息、我的站点、站点管理入口（管理员）、通知与主题设置、退出登录。
class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  @override
  void initState() {
    super.initState();
    // 冷启动恢复的是本地缓存快照，进「我的」时向后端校准一次资料（授权站点等）
    Future<void>.microtask(() {
      if (mounted) {
        ref.read(authProvider.notifier).refreshProfile();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppUser? user = ref.watch(authProvider).user;
    final ThemeMode mode = ref.watch(themeModeProvider);
    final bool remindersEnabled = ref.watch(remindersEnabledProvider);

    /// 站点数必须与「我的站点」详情同源（`GET /stations/mine` 实时数据）。
    /// 不能用 `user.stationIds.length`：那是登录瞬间写入本地缓存的快照，
    /// 后台调整授权后不会刷新，会出现「列表说 2 个、点进去只有 1 个」。
    final int stationCount = ref.watch(myStationsProvider).maybeWhen<int>(
          data: (List<MyStation> list) => list.length,
          orElse: () => user?.stationIds.length ?? 0,
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('我的'),
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: <Widget>[
          _ProfileHeader(user: user, stationCount: stationCount),
          const SizedBox(height: 16),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                _SettingTile(
                  icon: Icons.location_on_outlined,
                  title: '我的站点',
                  subtitle: (user?.isAdmin ?? false)
                      ? '查看全部站点'
                      : '负责站点 $stationCount 个',
                  onTap: () => _openMyStations(context),
                ),
                const Divider(indent: 16, endIndent: 16),
                if (user?.isAdmin ?? false) ...<Widget>[
                  _SettingTile(
                    icon: Icons.location_city_outlined,
                    title: '站点管理',
                    subtitle: '新增 / 编辑站点、关联运维、数据上传配置',
                    onTap: () => _showTodoSnack(context, '站点管理将在 M7 阶段接入'),
                  ),
                  const Divider(indent: 16, endIndent: 16),
                ],
                _SettingTile(
                  icon: Icons.notifications_active_outlined,
                  title: '异常提醒推送',
                  subtitle: remindersEnabled
                      ? '已开启，异常实时推送'
                      : '已关闭，不接收异常推送',
                  trailing: Switch(
                    value: remindersEnabled,
                    onChanged: (bool value) => ref
                        .read(remindersEnabledProvider.notifier)
                        .set(value),
                  ),
                  onTap: () => ref
                      .read(remindersEnabledProvider.notifier)
                      .set(!remindersEnabled),
                ),
                const Divider(indent: 16, endIndent: 16),
                _SettingTile(
                  icon: Icons.palette_outlined,
                  title: '主题模式',
                  subtitle: switch (mode) {
                    ThemeMode.light => '浅色（户外强光推荐）',
                    ThemeMode.dark => '深色（夜间巡检）',
                    ThemeMode.system => '跟随系统',
                  },
                  onTap: () => _pickThemeMode(context, ref, mode),
                ),
                const Divider(indent: 16, endIndent: 16),
                _SettingTile(
                  icon: Icons.info_outline,
                  title: '关于',
                  subtitle: '版本 v${AppConfig.version}',
                  onTap: () => _showAbout(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          AppGhostButton(
            label: '退出登录',
            icon: Icons.logout,
            danger: true,
            onPressed: () => _confirmLogout(context, ref),
          ),
        ],
      ),
    );
  }

  void _openMyStations(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const MyStationsPage(),
      ),
    );
  }

  void _showTodoSnack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickThemeMode(
    BuildContext context,
    WidgetRef ref,
    ThemeMode current,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('主题模式'),
        children: <Widget>[
          for (final (ThemeMode value, String label)
              in const <(ThemeMode, String)>[
                (ThemeMode.light, '浅色（户外强光推荐）'),
                (ThemeMode.dark, '深色（夜间巡检）'),
                (ThemeMode.system, '跟随系统'),
              ])
            SimpleDialogOption(
              onPressed: () {
                ref.read(themeModeProvider.notifier).set(value);
                Navigator.of(context).pop();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: <Widget>[
                    Icon(
                      value == current
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 18,
                      color: value == current
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Text(label, style: Theme.of(context).textTheme.bodyMedium),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showAbout(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text(AppConfig.appName),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(AppConfig.appSlogan),
            const SizedBox(height: 8),
            const Text('版本 v${AppConfig.version}'),
            const SizedBox(height: 8),
            Text(
              '面向水环境监测站点运维：异常提醒、日常巡检填报、水质数据查看。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('退出后需重新输入账号密码，确定退出？'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              '退出',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );

    if (confirmed ?? false) {
      await ref.read(authProvider.notifier).logout();
    }
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.user, required this.stationCount});

  final AppUser? user;

  /// 实时站点数（与「我的站点」列表同源）
  final int stationCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: const BoxDecoration(
        gradient: AppColors.brandGradient,
        borderRadius: AppTheme.borderRadius,
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
            ),
            child: Text(
              user?.initial ?? '?',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        user?.name ?? '未登录',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Text(
                        user?.roleLabel ?? '-',
                        style: const TextStyle(
                          fontSize: 10.5,
                          height: 1.2,
                          fontWeight: FontWeight.w500,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  user?.orgName ?? '暂无所属组织',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
                if (user?.phone != null) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    user!.phone!,
                    style: TextStyle(
                      fontSize: 12,
                      fontFeatures: AppTextStyles.tabular,
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  ),
                ],
                if (user != null && !user!.isAdmin) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    '负责站点 $stationCount 个',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingTile extends StatelessWidget {
  const _SettingTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 19, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: theme.textTheme.bodyLarge),
                  if (subtitle != null) ...<Widget>[
                    const SizedBox(height: 3),
                    Text(subtitle!, style: theme.textTheme.bodySmall),
                  ],
                ],
              ),
            ),
            trailing ??
                Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
          ],
        ),
      ),
    );
  }
}

/// 异常提醒开关（本地记忆，M6 接入推送后与系统权限联动）。
final NotifierProvider<RemindersEnabledNotifier, bool> remindersEnabledProvider =
    NotifierProvider<RemindersEnabledNotifier, bool>(
      RemindersEnabledNotifier.new,
    );

class RemindersEnabledNotifier extends Notifier<bool> {
  @override
  bool build() => ref.read(settingsStoreProvider).remindersEnabled;

  void set(bool value) {
    state = value;
    ref.read(settingsStoreProvider).remindersEnabled = value;
  }
}
