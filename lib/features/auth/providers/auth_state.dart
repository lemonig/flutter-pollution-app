import 'package:flutter/foundation.dart';

import '../domain/entities/app_user.dart';

enum AuthStatus {
  /// 冷启动读取本地会话中（占位，当前 Hive 同步读取，一般不会停留在此态）
  unknown,
  authenticated,
  unauthenticated,
}

@immutable
class AuthState {
  const AuthState({
    required this.status,
    this.user,
    this.token,
    this.isSubmitting = false,
    this.errorMessage,
  });

  const AuthState.unknown() : this(status: AuthStatus.unknown);

  const AuthState.unauthenticated() : this(status: AuthStatus.unauthenticated);

  static const Object _unset = Object();

  final AuthStatus status;
  final AppUser? user;
  final String? token;
  final bool isSubmitting;
  final String? errorMessage;

  bool get isAuthenticated => status == AuthStatus.authenticated;

  bool get isAdmin => user?.isAdmin ?? false;

  AuthState copyWith({
    AuthStatus? status,
    AppUser? user,
    String? token,
    bool? isSubmitting,
    Object? errorMessage = _unset,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: user ?? this.user,
      token: token ?? this.token,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }

  @override
  String toString() =>
      'AuthState(status: $status, user: ${user?.name}, isSubmitting: $isSubmitting, error: $errorMessage)';
}
