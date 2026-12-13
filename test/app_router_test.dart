import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/app.dart';
import 'package:water_ops_app/core/storage/app_storage.dart';
import 'package:water_ops_app/features/auth/presentation/login_page.dart';
import 'package:water_ops_app/features/auth/domain/repositories/auth_repository.dart';
import 'package:water_ops_app/features/auth/providers/auth_providers.dart';
import 'package:water_ops_app/features/shell/presentation/home_shell_page.dart';
import 'package:water_ops_app/features/todo/presentation/todo_page.dart';

import 'support/fakes.dart';

Widget _app(FakeAuthRepository repo) {
  return ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      // 推送功能上线后 HomeShell 会经 dioProvider 依赖会话存储，测试内没有 Hive box，
      // 必须打内存桩（此前缺这条 override，第二个用例会抛 HiveError: Box not found）
      sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
      settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
    ],
    child: const WaterOpsApp(),
  );
}

void main() {
  testWidgets('未登录时跳转到登录页', (WidgetTester tester) async {
    await tester.pumpWidget(_app(FakeAuthRepository()));
    await tester.pumpAndSettle();

    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.byType(HomeShellPage), findsNothing);
  });

  testWidgets('已有本地会话时直接进入待办首页', (WidgetTester tester) async {
    final FakeAuthRepository repo = FakeAuthRepository(
      initialSession: const AuthSession(
        token: 'token',
        user: FakeAuthRepository.defaultUser,
      ),
    );
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    expect(find.byType(HomeShellPage), findsOneWidget);
    expect(find.byType(TodoPage), findsOneWidget);
    // 5 个 Tab 均渲染
    expect(find.text('待办'), findsWidgets);
    expect(find.text('提醒'), findsOneWidget);
    expect(find.text('看板'), findsOneWidget);
    expect(find.text('填报'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
  });
}
