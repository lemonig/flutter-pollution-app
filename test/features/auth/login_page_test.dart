import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/core/network/api_exception.dart';
import 'package:water_ops_app/core/storage/app_storage.dart';
import 'package:water_ops_app/core/theme/app_theme.dart';
import 'package:water_ops_app/features/auth/presentation/login_page.dart';
import 'package:water_ops_app/features/auth/providers/auth_providers.dart';
import 'package:water_ops_app/features/auth/providers/auth_state.dart';

import '../../support/fakes.dart';

Widget _wrap(FakeAuthRepository repo, {SettingsStore? settings}) {
  return ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      settingsStoreProvider.overrideWithValue(
        settings ?? InMemorySettingsStore(),
      ),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: const LoginPage()),
  );
}

void main() {
  testWidgets('空表单提交时提示必填', (WidgetTester tester) async {
    final FakeAuthRepository repo = FakeAuthRepository();
    await tester.pumpWidget(_wrap(repo));

    await tester.tap(find.text('登 录'));
    await tester.pump();

    expect(find.text('请输入账号'), findsOneWidget);
    expect(find.text('请输入密码'), findsOneWidget);
    expect(repo.loginCalls, 0);
  });

  testWidgets('密码过短时拦截提交', (WidgetTester tester) async {
    final FakeAuthRepository repo = FakeAuthRepository();
    await tester.pumpWidget(_wrap(repo));

    await tester.enterText(find.byType(TextFormField).first, 'admin');
    await tester.enterText(find.byType(TextFormField).last, '123');
    await tester.tap(find.text('登 录'));
    await tester.pump();

    expect(find.text('密码至少 6 位'), findsOneWidget);
    expect(repo.loginCalls, 0);
  });

  testWidgets('账号密码错误时展示后端错误信息', (WidgetTester tester) async {
    final FakeAuthRepository repo = FakeAuthRepository(
      error: const ApiException(
        '账号或密码不正确',
        type: ApiErrorType.business,
      ),
    );
    await tester.pumpWidget(_wrap(repo));

    await tester.enterText(find.byType(TextFormField).first, 'admin');
    await tester.enterText(find.byType(TextFormField).last, 'admin123');
    await tester.tap(find.text('登 录'));
    await tester.pumpAndSettle();

    expect(repo.loginCalls, 1);
    expect(find.text('账号或密码不正确'), findsWidgets);
  });

  testWidgets('登录成功后状态变为已认证', (WidgetTester tester) async {
    final FakeAuthRepository repo = FakeAuthRepository();
    await tester.pumpWidget(_wrap(repo));

    await tester.enterText(find.byType(TextFormField).first, 'yunwei');
    await tester.enterText(find.byType(TextFormField).last, '123456');
    await tester.tap(find.text('登 录'));
    await tester.pumpAndSettle();

    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(LoginPage)),
    );
    expect(container.read(authProvider).status, AuthStatus.authenticated);
    expect(container.read(authProvider).user?.name, '测试员');
  });

  testWidgets('勾选记住账号后写入本地设置', (WidgetTester tester) async {
    final FakeAuthRepository repo = FakeAuthRepository();
    final InMemorySettingsStore settings = InMemorySettingsStore();
    await tester.pumpWidget(_wrap(repo, settings: settings));

    await tester.enterText(find.byType(TextFormField).first, 'yunwei');
    await tester.enterText(find.byType(TextFormField).last, '123456');
    await tester.tap(find.text('记住账号'));
    await tester.pump();
    await tester.tap(find.text('登 录'));
    await tester.pumpAndSettle();

    expect(settings.rememberedAccount, 'yunwei');
  });

  testWidgets('密码默认隐藏并可切换显示', (WidgetTester tester) async {
    final FakeAuthRepository repo = FakeAuthRepository();
    await tester.pumpWidget(_wrap(repo));

    TextField passwordField = tester.widget<TextField>(
      find.byType(TextField).last,
    );
    expect(passwordField.obscureText, isTrue);

    await tester.tap(find.byTooltip('显示密码'));
    await tester.pump();

    passwordField = tester.widget<TextField>(find.byType(TextField).last);
    expect(passwordField.obscureText, isFalse);
  });
}
