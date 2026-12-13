import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/storage/app_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 本地会话缓存（Hive），必须在 runApp 之前完成
  await AppStorage.init();

  runApp(const ProviderScope(child: WaterOpsApp()));
}
