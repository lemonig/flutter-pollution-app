import '../entities/app_user.dart';

/// 登录会话：token + 用户信息。
class AuthSession {
  const AuthSession({required this.token, required this.user});

  final String token;
  final AppUser user;
}

/// 认证仓储抽象：Mock 与真实后端实现同一接口。
abstract interface class AuthRepository {
  Future<AuthSession> login({
    required String account,
    required String password,
  });

  Future<void> logout();

  /// 冷启动恢复会话（同步读本地缓存）。
  AuthSession? restore();

  /// 拉取后端最新用户资料，用于校准本地缓存。
  ///
  /// 本地缓存的 user 是「登录那一刻」的快照，后台改了授权站点后不会自动更新，
  /// 会出现「我的」页站点数与站点列表不一致。失败返回 null，调用方保留现有会话。
  Future<AppUser?> me();
}
