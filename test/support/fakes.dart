import 'package:water_ops_app/core/storage/app_storage.dart';
import 'package:water_ops_app/features/auth/domain/entities/app_user.dart';
import 'package:water_ops_app/features/auth/domain/repositories/auth_repository.dart';

class InMemorySessionStore implements SessionStore {
  InMemorySessionStore({String? token, String? userJson})
    : _token = token, // ignore: prefer_initializing_formals
      _userJson = userJson; // ignore: prefer_initializing_formals

  String? _token;
  String? _userJson;

  @override
  String? get token => _token;

  @override
  String? get userJson => _userJson;

  @override
  Future<void> save({required String token, required String userJson}) async {
    _token = token;
    _userJson = userJson;
  }

  @override
  Future<void> clear() async {
    _token = null;
    _userJson = null;
  }
}

class InMemorySettingsStore implements SettingsStore {
  String? _account;
  String? _theme;
  bool _reminders = true;
  bool _locationConsent = false;
  bool _reportLocationConsent = false;

  @override
  String? get rememberedAccount => _account;

  @override
  set rememberedAccount(String? value) => _account = value;

  @override
  String? get themeModeName => _theme;

  @override
  set themeModeName(String? value) => _theme = value;

  @override
  bool get remindersEnabled => _reminders;

  @override
  set remindersEnabled(bool value) => _reminders = value;

  @override
  bool get locationConsentAccepted => _locationConsent;

  @override
  set locationConsentAccepted(bool value) => _locationConsent = value;

  @override
  bool get reportLocationConsentAccepted => _reportLocationConsent;

  @override
  set reportLocationConsentAccepted(bool value) => _reportLocationConsent = value;
}

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this.user, this.error, AuthSession? initialSession})
    : session = initialSession;

  final AppUser? user;
  final Object? error;
  AuthSession? session;
  int loginCalls = 0;

  static const AppUser defaultUser = AppUser(
    id: 'U1',
    name: '测试员',
    role: UserRole.operator,
    stationIds: <String>['ST001'],
  );

  @override
  Future<AuthSession> login({
    required String account,
    required String password,
  }) async {
    loginCalls++;
    if (error != null) throw error!;
    final AuthSession created = AuthSession(
      token: 'fake-token',
      user: user ?? defaultUser,
    );
    session = created;
    return created;
  }

  @override
  Future<void> logout() async => session = null;

  @override
  AuthSession? restore() => session;

  /// 校准用户资料用：假实现里后端的资料就是登录时的那份（与 MockAuthRepository 同口径）
  @override
  Future<AppUser?> me() async => session?.user;
}
