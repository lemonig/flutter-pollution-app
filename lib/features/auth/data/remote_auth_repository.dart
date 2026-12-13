import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/app_storage.dart';
import '../domain/entities/app_user.dart';
import '../domain/repositories/auth_repository.dart';
import 'dto/auth_dto.dart';

/// 真实后端认证实现（接口就绪后启用）。
///
/// 约定：`POST /auth/login` → `{ "code": 0, "data": { access_token, user } }`
class RemoteAuthRepository implements AuthRepository {
  RemoteAuthRepository(this._dio, this._store);

  final Dio _dio;
  final SessionStore _store;

  @override
  Future<AuthSession> login({
    required String account,
    required String password,
  }) async {
    try {
      final Response<Map<String, dynamic>> response =
          await _dio.post<Map<String, dynamic>>(
            '/auth/login',
            data: LoginRequest(account: account.trim(), password: password)
                .toJson(),
          );

      final Map<String, dynamic>? body = response.data;
      final Object? payload = body?['data'] ?? body;
      if (payload is! Map<String, dynamic>) {
        throw const ApiException(
          '登录响应格式异常',
          code: 'AUTH_BAD_RESPONSE',
          type: ApiErrorType.server,
        );
      }

      final LoginResponse login = LoginResponse.fromJson(payload);
      await _store.save(
        token: login.accessToken,
        userJson: jsonEncode(login.user.toJson()),
      );

      return AuthSession(token: login.accessToken, user: login.user);
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  @override
  Future<void> logout() async {
    try {
      await _dio.post<void>('/auth/logout');
    } on DioException {
      // 退出登录以本地清理为准，接口失败不阻塞
    } finally {
      await _store.clear();
    }
  }

  @override
  AuthSession? restore() {
    final String? token = _store.token;
    final String? userJson = _store.userJson;
    if (token == null || token.isEmpty || userJson == null) return null;

    try {
      return AuthSession(
        token: token,
        user: AppUser.fromJson(jsonDecode(userJson) as Map<String, dynamic>),
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<AppUser?> me() async {
    try {
      final Response<Map<String, dynamic>> response =
          await _dio.get<Map<String, dynamic>>('/auth/me');
      final Map<String, dynamic>? body = response.data;
      final Object? payload = body?['data'] ?? body;
      if (payload is! Map<String, dynamic>) return null;

      final AppUser user = AppUser.fromJson(payload);
      // 顺手把校准后的资料写回本地，下次冷启动即用新数据
      final String? token = _store.token;
      if (token != null && token.isNotEmpty) {
        await _store.save(token: token, userJson: jsonEncode(user.toJson()));
      }
      return user;
    } on DioException {
      // 拉取失败（离线 / token 失效）不打断用户，沿用现有会话
      return null;
    }
  }
}
