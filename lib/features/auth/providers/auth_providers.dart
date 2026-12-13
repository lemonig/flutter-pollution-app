import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/storage/app_storage.dart';
import '../data/mock_auth_repository.dart';
import '../data/remote_auth_repository.dart';
import '../domain/entities/app_user.dart';
import '../domain/repositories/auth_repository.dart';
import 'auth_state.dart';

/// 认证仓储：通过 [AppConfig.useMockApi] 切换 Mock / 真实后端。
final Provider<AuthRepository> authRepositoryProvider = Provider<AuthRepository>(
  (Ref ref) {
    final SessionStore store = ref.watch(sessionStoreProvider);

    if (AppConfig.useMockApi) {
      return MockAuthRepository(store);
    }
    return RemoteAuthRepository(ref.watch(dioProvider), store);
  },
);

/// 会话状态：路由守卫与页面都监听它。
final NotifierProvider<AuthNotifier, AuthState> authProvider =
    NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

class AuthNotifier extends Notifier<AuthState> {
  @override
  AuthState build() {
    final AuthSession? session = ref.read(authRepositoryProvider).restore();
    if (session == null) return const AuthState.unauthenticated();

    return AuthState(
      status: AuthStatus.authenticated,
      user: session.user,
      token: session.token,
    );
  }

  /// 返回是否登录成功；失败时错误信息写入 [AuthState.errorMessage]。
  Future<bool> login({
    required String account,
    required String password,
  }) async {
    if (state.isSubmitting) return false;

    state = state.copyWith(isSubmitting: true, errorMessage: null);

    try {
      final AuthSession session = await ref
          .read(authRepositoryProvider)
          .login(account: account, password: password);

      state = AuthState(
        status: AuthStatus.authenticated,
        user: session.user,
        token: session.token,
      );
      return true;
    } on ApiException catch (error) {
      state = state.copyWith(isSubmitting: false, errorMessage: error.message);
      return false;
    } on Object {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: '登录失败，请稍后重试',
      );
      return false;
    }
  }

  Future<void> logout() async {
    await ref.read(authRepositoryProvider).logout();
    state = const AuthState.unauthenticated();
  }

  /// 向后端校准本地缓存的用户资料（授权站点、姓名、组织等）。
  ///
  /// 修复：`restore()` 只读登录时的本地快照，后台调整站点授权后不会更新，
  /// 导致「我的」页「负责站点 N 个」与「我的站点」实际列表条数不一致。
  Future<void> refreshProfile() async {
    if (!state.isAuthenticated) return;

    final AppUser? latest = await ref.read(authRepositoryProvider).me();
    if (latest == null) return;

    // 期间若已退出登录则丢弃结果，避免把用户"恢复"回来
    if (!state.isAuthenticated) return;
    state = state.copyWith(user: latest);
  }

  void clearError() {
    if (state.errorMessage == null) return;
    state = state.copyWith(errorMessage: null);
  }
}

/// 便捷派生：当前用户。
final Provider<AppUser?> currentUserProvider = Provider<AppUser?>((Ref ref) {
  return ref.watch(authProvider).user;
});
