import 'dart:convert';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/app_storage.dart';
import '../domain/entities/app_user.dart';
import '../domain/repositories/auth_repository.dart';

/// 演示账号（无后端时使用）。
class DemoAccount {
  const DemoAccount({
    required this.account,
    required this.password,
    required this.user,
  });

  final String account;
  final String password;
  final AppUser user;
}

/// 本地 Mock 认证：用于骨架阶段联调 UI 与路由守卫。
///
/// 真实接口就绪后，把 [AppConfig.useMockApi] 设为 false 即切换到后端。
class MockAuthRepository implements AuthRepository {
  MockAuthRepository(this._store);

  final SessionStore _store;

  static const List<DemoAccount> demoAccounts = <DemoAccount>[
    DemoAccount(
      account: 'admin',
      password: 'admin123',
      user: AppUser(
        id: 'U1001',
        name: '张建国',
        role: UserRole.admin,
        phone: '13800000001',
        orgName: '嘉兴市生态环境监测中心',
        stationIds: <String>['ST001', 'ST002', 'ST003', 'ST004'],
      ),
    ),
    DemoAccount(
      account: 'yunwei',
      password: '123456',
      user: AppUser(
        id: 'U2001',
        name: '李海涛',
        role: UserRole.operator,
        phone: '13800000002',
        orgName: '嘉兴运维一组',
        stationIds: <String>['ST001', 'ST002'],
      ),
    ),
  ];

  @override
  Future<AuthSession> login({
    required String account,
    required String password,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 700));

    final String input = account.trim();
    DemoAccount? matched;
    for (final DemoAccount item in demoAccounts) {
      if (item.account == input) {
        matched = item;
        break;
      }
    }

    if (matched == null || matched.password != password) {
      throw const ApiException(
        '账号或密码不正确',
        code: 'AUTH_INVALID_CREDENTIALS',
        type: ApiErrorType.business,
      );
    }

    final String token = 'mock.${matched.user.id}.${DateTime.now().millisecondsSinceEpoch}';
    await _store.save(
      token: token,
      userJson: jsonEncode(matched.user.toJson()),
    );

    return AuthSession(token: token, user: matched.user);
  }

  @override
  Future<void> logout() => _store.clear();

  @override
  AuthSession? restore() {
    final String? token = _store.token;
    final String? userJson = _store.userJson;
    if (token == null || token.isEmpty || userJson == null) return null;

    try {
      final Map<String, dynamic> json =
          jsonDecode(userJson) as Map<String, dynamic>;
      return AuthSession(token: token, user: AppUser.fromJson(json));
    } on Object {
      // 缓存结构变更或损坏时，按未登录处理
      return null;
    }
  }

  /// Mock 模式没有后端可校准，直接返回当前缓存的用户。
  @override
  Future<AppUser?> me() async => restore()?.user;
}
