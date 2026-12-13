import 'package:dio/dio.dart';

/// 业务异常分类，UI 层只依赖 [message]。
enum ApiErrorType {
  network,
  timeout,
  unauthorized,
  forbidden,
  notFound,
  server,
  business,
  cancelled,
  unknown,
}

class ApiException implements Exception {
  const ApiException(
    this.message, {
    this.code,
    this.type = ApiErrorType.unknown,
    this.statusCode,
  });

  final String message;
  final String? code;
  final ApiErrorType type;
  final int? statusCode;

  bool get isUnauthorized => type == ApiErrorType.unauthorized;

  factory ApiException.fromDio(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const ApiException(
          '网络连接超时，请检查网络后重试',
          type: ApiErrorType.timeout,
        );
      case DioExceptionType.connectionError:
        return const ApiException(
          '无法连接服务器，请检查网络或服务器地址',
          type: ApiErrorType.network,
        );
      case DioExceptionType.cancel:
        return const ApiException('请求已取消', type: ApiErrorType.cancelled);
      case DioExceptionType.badCertificate:
        return const ApiException('服务器证书校验失败', type: ApiErrorType.network);
      case DioExceptionType.badResponse:
        return _fromResponse(error.response);
      case DioExceptionType.unknown:
        return ApiException(
          error.message ?? '网络异常，请稍后重试',
          type: ApiErrorType.unknown,
        );
    }
  }

  static ApiException _fromResponse(Response<dynamic>? response) {
    final int? status = response?.statusCode;
    final dynamic data = response?.data;
    String? message;
    String? code;

    if (data is Map) {
      final dynamic rawMessage =
          data['message'] ?? data['msg'] ?? data['error'];
      if (rawMessage is String && rawMessage.isNotEmpty) {
        message = rawMessage;
      }
      final dynamic rawCode = data['code'];
      if (rawCode != null) code = rawCode.toString();
    }

    final ApiErrorType type = switch (status) {
      401 => ApiErrorType.unauthorized,
      403 => ApiErrorType.forbidden,
      404 => ApiErrorType.notFound,
      final int s when s >= 500 => ApiErrorType.server,
      final int s when s >= 400 => ApiErrorType.business,
      _ => ApiErrorType.unknown,
    };

    return ApiException(
      message ?? _defaultMessage(type),
      code: code,
      type: type,
      statusCode: status,
    );
  }

  static String _defaultMessage(ApiErrorType type) {
    return switch (type) {
      ApiErrorType.unauthorized => '登录已过期，请重新登录',
      ApiErrorType.forbidden => '无权访问该资源',
      ApiErrorType.notFound => '请求的资源不存在',
      ApiErrorType.server => '服务器开小差了，请稍后重试',
      ApiErrorType.business => '操作失败，请稍后重试',
      _ => '请求失败，请稍后重试',
    };
  }

  @override
  String toString() =>
      'ApiException(type: $type, code: $code, status: $statusCode, message: $message)';
}
