import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../reminder/data/reminder_repository.dart';

/// 底部 5 Tab 外壳：待办 / 提醒 / 看板 / 填报 / 我的。
///
/// 使用 [StatefulNavigationShell] 保证各 Tab 独立保留栈与滚动位置。
class HomeShellPage extends ConsumerWidget {
  const HomeShellPage({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const List<_TabSpec> _tabs = <_TabSpec>[
    _TabSpec(
      label: '待办',
      icon: Icons.assignment_outlined,
      activeIcon: Icons.assignment,
    ),
    _TabSpec(
      label: '提醒',
      icon: Icons.notifications_none,
      activeIcon: Icons.notifications,
    ),
    _TabSpec(
      label: '看板',
      icon: Icons.insights_outlined,
      activeIcon: Icons.insights,
    ),
    _TabSpec(
      label: '填报',
      icon: Icons.edit_note_outlined,
      activeIcon: Icons.edit_note,
    ),
    _TabSpec(
      label: '我的',
      icon: Icons.person_outline,
      activeIcon: Icons.person,
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    // 角标 = 提醒里待开单的非严重告警数（未派单且可人工生成工单），
    // 提醒页进页/下拉时会 invalidate 刷新
    final int unread = ref.watch(alarmRemindersProvider).asData?.value
            .where((AlarmReminder a) => a.canCreateDispatch)
            .length ??
        0;

    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(top: BorderSide(color: theme.colorScheme.outline)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 56,
            child: Row(
              children: <Widget>[
                for (int i = 0; i < _tabs.length; i++)
                  Expanded(
                    child: _NavItem(
                      spec: _tabs[i],
                      selected: navigationShell.currentIndex == i,
                      badgeCount: i == 1 ? unread : 0,
                      onTap: () => navigationShell.goBranch(
                        i,
                        initialLocation: i == navigationShell.currentIndex,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.spec,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final _TabSpec spec;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = selected
        ? theme.colorScheme.primary
        : AppColors.offline;

    return InkWell(
      onTap: onTap,
      splashColor: Colors.transparent,
      highlightColor: theme.colorScheme.primary.withValues(alpha: 0.04),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          SizedBox(
            height: 24,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Icon(
                  selected ? spec.activeIcon : spec.icon,
                  size: 23,
                  color: color,
                ),
                if (badgeCount > 0)
                  Positioned(
                    top: -4,
                    left: 14,
                    child: _UnreadBadge(count: badgeCount),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            spec.label,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.2,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final String text = count > 99 ? '99+' : '$count';

    return Container(
      constraints: const BoxConstraints(minWidth: 15),
      height: 15,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: AppColors.danger,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: Theme.of(context).colorScheme.surface),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 9,
          height: 1,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _TabSpec {
  const _TabSpec({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
}
