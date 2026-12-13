import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// 一次被记录的请求：方法、路径与查询串（不含 baseUrl）、JSON 请求体（没有则为 null）。
class RecordedRequest {
  const RecordedRequest(this.method, this.path, this.body, {this.query = ''});

  final String method;
  final String path;

  /// 查询串，如 `stationId=82`
  final String query;
  final Object? body;
}

/// 假 HTTP 适配器：按「路径 → data 节点」回数据，并记下每个请求。
///
/// 响应统一包成 `{code:0, data:...}`。`errors` 里登记的路径回失败：
/// 值是 String 时包成 `{code:400, message}`；是 Map 时原样作为响应体
/// （要带 `data.error` 的围栏拒绝用它）。
/// 不连网、不起服务，repository 照常用真实的 Dio 走一遍序列化。
class FakeApiAdapter implements HttpClientAdapter {
  FakeApiAdapter({
    Map<String, Object?> data = const <String, Object?>{},
    Map<String, Object> errors = const <String, Object>{},
  })  : _data = Map<String, Object?>.of(data),
        _errors = Map<String, Object>.of(errors);

  final Map<String, Object?> _data;
  final Map<String, Object> _errors;
  final List<RecordedRequest> requests = <RecordedRequest>[];

  /// 走这个适配器的 Dio（baseUrl 只给个主机名，请求路径原样可见）。
  Dio get dio => Dio(BaseOptions(baseUrl: 'http://fake.test'))..httpClientAdapter = this;

  /// 某路径的请求体们
  List<Object?> bodiesOf(String path) => <Object?>[
        for (final RecordedRequest r in requests)
          if (r.path == path) r.body,
      ];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final Object? body = await _readBody(options, requestStream);
    requests.add(
      RecordedRequest(options.method, options.uri.path, body, query: options.uri.query),
    );

    final Object? error = _errors[options.uri.path];
    final String json;
    if (error is Map) {
      json = jsonEncode(error);
    } else if (error is String) {
      json = jsonEncode(<String, Object?>{'code': 400, 'message': error});
    } else {
      json = jsonEncode(<String, Object?>{'code': 0, 'data': _data[options.uri.path]});
    }
    return ResponseBody.fromString(
      json,
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}

  /// Dio 把请求体交给适配器前可能已转成字节流，这里还原成 JSON。
  static Future<Object?> _readBody(RequestOptions options, Stream<Uint8List>? stream) async {
    final Object? data = options.data;
    if (data is Map || data is List) return data;
    if (data is String) return data.isEmpty ? null : jsonDecode(data);
    if (stream != null) {
      final BytesBuilder bytes = BytesBuilder();
      await stream.forEach(bytes.add);
      if (bytes.isEmpty) return null;
      return jsonDecode(utf8.decode(bytes.takeBytes()));
    }
    return null;
  }
}
