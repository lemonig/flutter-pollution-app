import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/core/storage/app_storage.dart';
import 'package:water_ops_app/core/theme/app_theme.dart';
import 'package:water_ops_app/features/auth/providers/auth_providers.dart';

import 'amap_stubs.dart';
import 'fakes.dart';

/// 常用覆盖：没登录的会话 + 内存设置（表单页读登录人、打卡页读定位说明的同意记录）。
List<Override> baseOverrides({InMemorySettingsStore? settings}) => <Override>[
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      settingsStoreProvider.overrideWithValue(settings ?? InMemorySettingsStore()),
    ];

/// 把页面压在一个带按钮的首页上：页面自己 pop 时回到首页
/// （直接当 home 用时它弹不掉根路由，测不到「提交后返回」）。
Widget pushHost({required List<Override> overrides, required Widget page}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.light(),
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(builder: (_) => page),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 会经过打卡页 / 定位的用例统一用它包一层：
/// 手机画面（[logical] 逻辑尺寸）+ 高德打桩，用例体结束后把调试变量改回去。
///
/// 改回默认平台必须发生在用例体内——框架在 tearDown 之前就校验它，放到 tearDown 必判失败。
void checkinTest(
  String description,
  Future<void> Function(WidgetTester) body, {
  Size logical = const Size(360, 800),
}) {
  testWidgets(description, (WidgetTester tester) async {
    // 提示框在打卡页下半部分，默认的 800×600 渲染不到
    tester.view.physicalSize = logical * 3;
    tester.view.devicePixelRatio = 3;
    stubAmap();
    try {
      await body(tester);
    } finally {
      unstubAmap();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    }
  });
}

/// 等提示条自己消失：它带 4 秒定时器，留着用例结束时会被报「还有定时器没跑完」
Future<void> letToastGo(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}
