import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../theme/app_theme.dart';

/// Hive 盒子名与初始化。
class AppStorage {
  const AppStorage._();

  static const String authBox = 'auth';
  static const String settingsBox = 'settings';

  /// 必须在 runApp 之前调用。
  static Future<void> init() async {
    await Hive.initFlutter();
    await Hive.openBox<String>(authBox);
    await Hive.openBox<String>(settingsBox);
  }
}

/// 会话存储（token + 用户信息快照），可替换实现便于测试。
abstract interface class SessionStore {
  String? get token;

  String? get userJson;

  Future<void> save({required String token, required String userJson});

  Future<void> clear();
}

class HiveSessionStore implements SessionStore {
  HiveSessionStore(this._box);

  final Box<String> _box;

  static const String _tokenKey = 'access_token';
  static const String _userKey = 'auth_user';

  @override
  String? get token => _box.get(_tokenKey);

  @override
  String? get userJson => _box.get(_userKey);

  @override
  Future<void> save({required String token, required String userJson}) async {
    await _box.putAll(<String, String>{_tokenKey: token, _userKey: userJson});
  }

  @override
  Future<void> clear() async {
    await _box.deleteAll(<String>[_tokenKey, _userKey]);
  }
}

/// 轻量设置存储（记住账号、主题模式、通知开关）。
abstract interface class SettingsStore {
  String? get rememberedAccount;

  set rememberedAccount(String? value);

  String? get themeModeName;

  set themeModeName(String? value);

  bool get remindersEnabled;

  set remindersEnabled(bool value);

  /// 是否已同意「定位仅用于接单打卡」的说明（首次进接单页弹一次，之后不再弹）
  bool get locationConsentAccepted;

  set locationConsentAccepted(bool value);

  /// 是否已同意「填报前到站打卡」的定位说明（首次从「填报」进打卡页弹一次，之后不再弹）。
  /// 与 [locationConsentAccepted] 分开记：用途多了一个，得让用户重新知情一次。
  bool get reportLocationConsentAccepted;

  set reportLocationConsentAccepted(bool value);
}

class HiveSettingsStore implements SettingsStore {
  HiveSettingsStore(this._box);

  final Box<String> _box;

  static const String _accountKey = 'remembered_account';
  static const String _themeKey = 'theme_mode';
  static const String _reminderKey = 'reminders_enabled';
  static const String _locationConsentKey = 'location_consent_accepted';
  static const String _reportLocationConsentKey = 'report_location_consent_accepted';

  @override
  String? get rememberedAccount => _box.get(_accountKey);

  @override
  set rememberedAccount(String? value) {
    if (value == null || value.isEmpty) {
      _box.delete(_accountKey);
    } else {
      _box.put(_accountKey, value);
    }
  }

  @override
  String? get themeModeName => _box.get(_themeKey);

  @override
  set themeModeName(String? value) {
    if (value == null) {
      _box.delete(_themeKey);
    } else {
      _box.put(_themeKey, value);
    }
  }

  @override
  bool get remindersEnabled => _box.get(_reminderKey) != 'false';

  @override
  set remindersEnabled(bool value) => _box.put(_reminderKey, value.toString());

  @override
  bool get locationConsentAccepted => _box.get(_locationConsentKey) == 'true';

  @override
  set locationConsentAccepted(bool value) => _box.put(_locationConsentKey, value.toString());

  @override
  bool get reportLocationConsentAccepted => _box.get(_reportLocationConsentKey) == 'true';

  @override
  set reportLocationConsentAccepted(bool value) =>
      _box.put(_reportLocationConsentKey, value.toString());
}

final Provider<SessionStore> sessionStoreProvider = Provider<SessionStore>((
  Ref ref,
) {
  return HiveSessionStore(Hive.box<String>(AppStorage.authBox));
});

final Provider<SettingsStore> settingsStoreProvider = Provider<SettingsStore>((
  Ref ref,
) {
  return HiveSettingsStore(Hive.box<String>(AppStorage.settingsBox));
});

/// 主题模式：默认浅色（户外强光可读），可切暗色用于夜间巡检。
final NotifierProvider<ThemeModeNotifier, ThemeMode> themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final String? saved = ref.read(settingsStoreProvider).themeModeName;
    return switch (saved) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.light,
    };
  }

  void set(ThemeMode mode) {
    state = mode;
    ref.read(settingsStoreProvider).themeModeName = mode.name;
  }
}

/// 供 UI 读取的语义色扩展（跟随主题）。
extension AppThemeContext on BuildContext {
  ThemeData get theme => Theme.of(this);

  ColorScheme get colors => Theme.of(this).colorScheme;

  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  EdgeInsets get safePadding => MediaQuery.paddingOf(this);

  double get screenWidth => MediaQuery.sizeOf(this).width;

  bool get isCompact => screenWidth < 650;

  bool get isTablet => screenWidth >= 650 && screenWidth < 1100;

  bool get isDesktop => screenWidth >= 1100;

  BorderRadius get cardRadius => AppTheme.borderRadius;
}
