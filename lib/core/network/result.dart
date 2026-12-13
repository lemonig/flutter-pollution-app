import 'api_exception.dart';

/// 统一结果容器：网络层只返回 [Result]，UI 只处理两个分支。
sealed class Result<T> {
  const Result();

  R when<R>({
    required R Function(T data) ok,
    required R Function(ApiException error) err,
  }) {
    return switch (this) {
      Ok<T>(data: final T data) => ok(data),
      Err<T>(error: final ApiException error) => err(error),
    };
  }

  T? get dataOrNull => this is Ok<T> ? (this as Ok<T>).data : null;

  ApiException? get errorOrNull => this is Err<T> ? (this as Err<T>).error : null;

  bool get isOk => this is Ok<T>;
}

final class Ok<T> extends Result<T> {
  const Ok(this.data);

  final T data;
}

final class Err<T> extends Result<T> {
  const Err(this.error);

  final ApiException error;
}
