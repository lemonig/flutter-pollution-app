import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/core/storage/app_storage.dart';
import 'package:water_ops_app/core/theme/app_theme.dart';
import 'package:water_ops_app/features/auth/presentation/login_page.dart';
import 'package:water_ops_app/features/auth/providers/auth_providers.dart';

import '../../support/fakes.dart';

Widget _wrap() {
  return ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: const LoginPage()),
  );
}

void _sizeTo(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('小屏 (320x640) 登录页不溢出', (WidgetTester tester) async {
    _sizeTo(tester, const Size(320, 640));
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('登 录'), findsOneWidget);
  });

  testWidgets('主流机型 (390x844) 登录页不溢出', (WidgetTester tester) async {
    _sizeTo(tester, const Size(390, 844));
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('键盘弹出 (viewInsets) 时可滚动到登录按钮', (WidgetTester tester) async {
    _sizeTo(tester, const Size(390, 844));
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('登 录'), findsOneWidget);
  });
}
