import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import 'repair_repository.dart' show RepairStation;

/// 附录H 实际水样比对数据源：app-service `/forms/water-compare/**`。
///
/// 仪器值不采集：App 只传「管路 + 做样时间」，服务端按 datatime 精确匹配
/// 测量数据（标样 cn=2062 / 水样 cn=2013）读值、算误差并推导状态。
class WaterCompareRepository {
  WaterCompareRepository(this._dio);

  final Dio _dio;

  /// 站点列表（复用 `/forms/stations`）。
  Future<List<RepairStation>> stations() async {
    final Object? data = await _get('/forms/stations');
    final List<dynamic> rows = (data as List<dynamic>?) ?? <dynamic>[];
    return rows
        .map((dynamic j) =>
            RepairStation.fromJson((j as Map<dynamic, dynamic>).cast<String, dynamic>()))
        .toList();
  }

  /// 站点可参与比对的分析仪（只取四个水质因子）。
  Future<List<CompareDevice>> devices(int stationId) async {
    final Object? data = await _get(
        '/forms/water-compare/options', <String, dynamic>{'stationId': stationId});
    final List<dynamic> rows = (data as List<dynamic>?) ?? <dynamic>[];
    return rows
        .map((dynamic j) =>
            CompareDevice.fromJson((j as Map<dynamic, dynamic>).cast<String, dynamic>()))
        .toList();
  }

  /// 按「管路 + 做样时间」精确读一条测量记录。
  Future<MeasureResult> measure({
    required int stationId,
    required int factorId,
    required String line,
    required String datatime,
  }) async {
    final Object? data = await _get('/forms/water-compare/measure', <String, dynamic>{
      'stationId': stationId,
      'factorId': factorId,
      'line': line,
      'datatime': datatime,
    });
    return MeasureResult.fromJson((data as Map<dynamic, dynamic>).cast<String, dynamic>());
  }

  /// 保存（新建 / 草稿更新 / 补填标准值）。[items] 由表单页组装，
  /// 每项：{factorId, seqNo, line, sampleTime?, stdValue?}，只含已选做样时间的组。
  /// [location] 是新建时进表单前的到站打卡位置，服务端按接单同一套规则校验后随记录落库；
  /// 草稿更新 / 补填不传（不再定位）。
  Future<Map<String, dynamic>> save({
    int? id,
    required int stationId,
    required String compareDate,
    String? remark,
    required bool submit,
    required List<Map<String, dynamic>> items,
    Map<String, Object?>? location,
  }) async {
    try {
      final Response<Map<String, dynamic>> res = await _dio.post<Map<String, dynamic>>(
        '/forms/water-compare/save',
        data: <String, dynamic>{
          'id': ?id,
          'stationId': stationId,
          'compareDate': compareDate,
          'remark': ?remark,
          'submit': submit,
          'items': items,
          'location': ?location,
        },
      );
      _assertOk(res.data);
      final Object? data = res.data?['data'];
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  /// 详情：{ record, items }。
  Future<CompareRecordDetail> detail(int id) async {
    final Object? data = await _get('/forms/water-compare/$id');
    final Map<String, dynamic> map = (data as Map<dynamic, dynamic>).cast<String, dynamic>();
    return CompareRecordDetail.fromJson(map);
  }

  /// 我的比对记录（可按状态过滤：DRAFT / SUBMITTED / COMPLETED）。
  Future<List<MyCompareRecord>> mineList(
      {String? status, int page = 1, int size = 20}) async {
    final Object? data = await _get('/forms/water-compare/mine', <String, dynamic>{
      'status': ?((status == null || status.isEmpty) ? null : status),
      'page': page,
      'size': size,
    });
    final List<dynamic> rows =
        ((data as Map<dynamic, dynamic>?)?['list'] as List<dynamic>?) ?? <dynamic>[];
    return rows
        .map((dynamic j) =>
            MyCompareRecord.fromJson((j as Map<dynamic, dynamic>).cast<String, dynamic>()))
        .toList();
  }

  /// 删除草稿（已提交 / 已完成不可删，服务端校验）。
  Future<void> delete(int id) async {
    try {
      final Response<dynamic> res = await _dio.delete<dynamic>('/forms/water-compare/$id');
      _assertOk(res.data is Map<String, dynamic> ? res.data as Map<String, dynamic> : null);
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  // ------------------------------------------------------------- 检测报告附件

  /// 上传（或替换）第三方检测报告 PDF。一张记录一份，重复上传即整体替换。
  Future<CompareAttach> uploadAttach(int recordId, String filePath) async {
    final String name = filePath.split(Platform.pathSeparator).last;
    try {
      final FormData form = FormData.fromMap(<String, dynamic>{
        'file': await MultipartFile.fromFile(filePath, filename: name),
      });
      final Response<Map<String, dynamic>> res = await _dio.post<Map<String, dynamic>>(
        '/forms/water-compare/$recordId/attach',
        data: form,
      );
      _assertOk(res.data);
      final Object? data = res.data?['data'];
      return CompareAttach.fromJson(
          ((data as Map<dynamic, dynamic>?) ?? <dynamic, dynamic>{}).cast<String, dynamic>());
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  /// 删除检测报告（仅限记录提交人或管理员，服务端校验）。
  Future<void> deleteAttach(int recordId) async {
    try {
      final Response<dynamic> res =
          await _dio.delete<dynamic>('/forms/water-compare/$recordId/attach');
      _assertOk(res.data is Map<String, dynamic> ? res.data as Map<String, dynamic> : null);
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  /// 下载检测报告到临时目录，返回本地文件路径（供系统应用打开）。
  ///
  /// 失败时服务端返回 JSON（HTTP 200 + code!=0），按 Content-Type 区分并抛 ApiException。
  Future<String> downloadAttach(int recordId, String fileName) async {
    try {
      final Response<List<int>> res = await _dio.get<List<int>>(
        '/forms/water-compare/$recordId/attach',
        options: Options(responseType: ResponseType.bytes),
      );
      final String? contentType = res.headers.value(Headers.contentTypeHeader);
      if (contentType != null && contentType.contains('application/json')) {
        final String body = utf8.decode(res.data ?? const <int>[], allowMalformed: true);
        throw ApiException(_messageFromBody(body));
      }
      final String safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final File file = File('${Directory.systemTemp.path}${Platform.pathSeparator}'
          'water_compare_report_$recordId-$safeName');
      await file.writeAsBytes(res.data ?? const <int>[], flush: true);
      return file.path;
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  /// 从服务端 JSON 错误体里取 message。
  static String _messageFromBody(String body) {
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is Map && decoded['message'] != null) {
        return decoded['message'].toString();
      }
    } catch (_) {}
    return '检测报告下载失败';
  }

  Future<Object?> _get(String path, [Map<String, dynamic>? query]) async {
    try {
      final Response<Map<String, dynamic>> res =
          await _dio.get<Map<String, dynamic>>(path, queryParameters: query);
      _assertOk(res.data);
      return res.data?['data'];
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  /// 后端业务失败返回 HTTP 200 + {code:400,message}，必须显式检查
  void _assertOk(Map<String, dynamic>? body) {
    final Object? code = body?['code'];
    if (code is num && code != 0) {
      throw ApiException((body?['message'] ?? '提交失败').toString());
    }
  }

  ApiException _toApiException(DioException e) {
    final ApiException parsed = ApiException.fromDio(e);
    return parsed;
  }
}

/// 可参与比对的分析仪（来自 `/water-compare/options`，camelCase 字段）。
class CompareDevice {
  const CompareDevice({
    required this.factorId,
    required this.factorName,
    required this.instrumentId,
    required this.name,
    required this.model,
  });

  final int factorId;
  final String factorName;
  final int instrumentId;
  final String name;
  final String model;

  static CompareDevice fromJson(Map<String, dynamic> j) => CompareDevice(
        factorId: (j['factorId'] as num).toInt(),
        factorName: (j['factorName'] ?? '').toString(),
        instrumentId: (j['instrumentId'] as num?)?.toInt() ?? 0,
        name: (j['name'] ?? '').toString(),
        model: (j['model'] ?? '').toString(),
      );
}

/// 精确读数结果（found=false 表示该时间没有测量记录）。
class MeasureResult {
  const MeasureResult({
    required this.found,
    required this.datatime,
    required this.line,
    this.value,
    this.standard,
    this.sampleTime,
    this.completeTime,
    this.source,
  });

  final bool found;
  final String datatime;
  final String line;
  final num? value;
  final num? standard;

  /// 水样管路附带：采样 / 完成时间。
  final String? sampleTime;
  final String? completeTime;

  /// '2062' / '2013'。
  final String? source;

  static MeasureResult fromJson(Map<String, dynamic> j) => MeasureResult(
        found: j['found'] == true,
        datatime: (j['datatime'] ?? '').toString(),
        line: (j['line'] ?? '').toString(),
        value: j['value'] as num?,
        standard: j['standard'] as num?,
        sampleTime: j['sampleTime']?.toString(),
        completeTime: j['completeTime']?.toString(),
        source: j['source']?.toString(),
      );
}

/// 比对组明细（snake_case，来自详情 / 列表接口）。
class CompareItem {
  const CompareItem({
    required this.factorId,
    required this.factorName,
    required this.seqNo,
    required this.line,
    this.instrumentName,
    this.specModel,
    this.sampleTime,
    this.instrumentValue,
    this.stdValue,
    this.absError,
    this.relError,
    this.isPass,
    this.ruleApplied,
  });

  final int factorId;
  final String factorName;

  /// 1 质控样 / 2 水样1 / 3 水样2 / 4 水样3。
  final int seqNo;

  /// STD 标样(cn=2062) / WATER 水样(cn=2013)。
  final String line;
  final String? instrumentName;
  final String? specModel;
  final String? sampleTime;
  final num? instrumentValue;
  final num? stdValue;
  final num? absError;
  final num? relError;
  final bool? isPass;
  final String? ruleApplied;

  bool get chosen => sampleTime != null;
  bool get isStdLine => line == 'STD';

  static bool? _toBool(Object? v) {
    if (v is bool) {
      return v;
    }
    if (v is num) {
      return v.toInt() == 1;
    }
    return null;
  }

  static CompareItem fromJson(Map<String, dynamic> j) => CompareItem(
        factorId: (j['factor_id'] as num).toInt(),
        factorName: (j['factor_name'] ?? '').toString(),
        seqNo: (j['seq_no'] as num).toInt(),
        line: (j['line'] ?? 'WATER').toString(),
        instrumentName: j['instrument_name']?.toString(),
        specModel: j['spec_model']?.toString(),
        sampleTime: j['sample_time']?.toString(),
        instrumentValue: j['instrument_value'] as num?,
        stdValue: j['std_value'] as num?,
        absError: j['abs_error'] as num?,
        relError: j['rel_error'] as num?,
        isPass: _toBool(j['is_pass']),
        ruleApplied: j['rule_applied']?.toString(),
      );
}

/// 详情返回：记录 + 组列表 + 检测报告附件（可能为 null）。
class CompareRecordDetail {
  const CompareRecordDetail({required this.record, required this.items, this.attach});

  final CompareRecord record;
  final List<CompareItem> items;

  /// 第三方检测报告（记录级，一张记录一份，未上传为 null）。
  final CompareAttach? attach;

  static CompareRecordDetail fromJson(Map<String, dynamic> j) => CompareRecordDetail(
        record: CompareRecord.fromJson(
            (j['record'] as Map<dynamic, dynamic>).cast<String, dynamic>()),
        items: ((j['items'] as List<dynamic>?) ?? <dynamic>[])
            .map((dynamic x) =>
                CompareItem.fromJson((x as Map<dynamic, dynamic>).cast<String, dynamic>()))
            .toList(),
        attach: j['attach'] is Map
            ? CompareAttach.fromJson((j['attach'] as Map<dynamic, dynamic>).cast<String, dynamic>())
            : null,
      );
}

/// 第三方检测报告附件（记录级元数据，文件本体走下载接口）。
class CompareAttach {
  const CompareAttach({
    required this.fileName,
    required this.fileSize,
    this.uploaderName,
    this.uploadTime,
  });

  final String fileName;
  final int fileSize;
  final String? uploaderName;
  final String? uploadTime;

  /// 人类可读的大小（B/KB/MB）。
  String get sizeText {
    if (fileSize >= 1024 * 1024) {
      return '${(fileSize / 1024 / 1024).toStringAsFixed(1)}MB';
    }
    if (fileSize >= 1024) {
      return '${(fileSize / 1024).toStringAsFixed(0)}KB';
    }
    return '$fileSize B';
  }

  static CompareAttach fromJson(Map<String, dynamic> j) => CompareAttach(
        fileName: (j['fileName'] ?? '').toString(),
        fileSize: (j['fileSize'] as num?)?.toInt() ?? 0,
        uploaderName: j['uploaderName']?.toString(),
        uploadTime: j['uploadTime']?.toString(),
      );
}

/// 一张比对记录（详情用）。
class CompareRecord {
  const CompareRecord({
    required this.id,
    required this.stationId,
    required this.stationName,
    required this.compareDate,
    required this.status,
    this.remark,
    this.submitterName,
    this.submitTime,
  });

  final int id;
  final int stationId;
  final String stationName;
  final String compareDate;
  final String status;
  final String? remark;
  final String? submitterName;
  final String? submitTime;

  bool get isDraft => status == 'DRAFT';
  bool get isSubmitted => status == 'SUBMITTED';
  bool get isCompleted => status == 'COMPLETED';

  static CompareRecord fromJson(Map<String, dynamic> j) => CompareRecord(
        id: (j['id'] as num).toInt(),
        stationId: (j['station_id'] as num).toInt(),
        stationName: (j['station_name'] ?? '').toString(),
        compareDate: (j['compare_date'] ?? '').toString(),
        status: (j['status'] ?? 'DRAFT').toString(),
        remark: j['remark']?.toString(),
        submitterName: j['submitter_name']?.toString(),
        submitTime: j['submit_time']?.toString(),
      );
}

/// 我的比对记录（列表行，带组进度与合格数汇总）。
class MyCompareRecord {
  const MyCompareRecord({
    required this.id,
    required this.stationName,
    required this.compareDate,
    required this.status,
    required this.chosenCount,
    required this.filledCount,
    required this.passCount,
    required this.failCount,
    required this.deviceCount,
    this.hasAttach = false,
    this.remark,
    this.submitTime,
  });

  final int id;
  final String stationName;
  final String compareDate;
  final String status;
  final String? remark;
  final String? submitTime;
  final int chosenCount;
  final int filledCount;
  final int passCount;
  final int failCount;
  final int deviceCount;

  /// 是否已上传第三方检测报告。
  final bool hasAttach;

  bool get isDraft => status == 'DRAFT';
  bool get isSubmitted => status == 'SUBMITTED';
  bool get isCompleted => status == 'COMPLETED';

  static MyCompareRecord fromJson(Map<String, dynamic> j) => MyCompareRecord(
        id: (j['id'] as num).toInt(),
        stationName: (j['station_name'] ?? '').toString(),
        compareDate: (j['compare_date'] ?? '').toString(),
        status: (j['status'] ?? '').toString(),
        remark: j['remark']?.toString(),
        submitTime: j['submit_time']?.toString(),
        chosenCount: (j['chosen_count'] as num?)?.toInt() ?? 0,
        filledCount: (j['filled_count'] as num?)?.toInt() ?? 0,
        passCount: (j['pass_count'] as num?)?.toInt() ?? 0,
        failCount: (j['fail_count'] as num?)?.toInt() ?? 0,
        deviceCount: (j['device_count'] as num?)?.toInt() ?? 0,
        hasAttach: ((j['has_attach'] as num?)?.toInt() ?? 0) > 0,
      );
}

/// 站点列表复用检修表单的 `/forms/stations`（RepairStation 由上方 import 提供）。

final Provider<WaterCompareRepository> waterCompareRepositoryProvider =
    Provider<WaterCompareRepository>(
        (Ref ref) => WaterCompareRepository(ref.watch(dioProvider)));
