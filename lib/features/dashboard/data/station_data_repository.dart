import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

/// 站点数据看板：对标 Web 端 /station_data（历史数据 / 趋势分析 / 标液核查 / 校准记录）。
///
/// 数据源：app-service `/station-data/**`
///   - 2013 水样数据：wq_awqmd_d（宽表）+ history_factor（标记）
///   - 2062 标样数据：history_factor_qa_2062_standard
///   - 3020 校准记录：running_log_calibrationrecords

// ---------------- 模型 ----------------

/// 站点简况（含在线状态）。
class StationBrief {
  const StationBrief({
    required this.id,
    required this.name,
    this.stationCode,
    this.connected = false,
    this.isRunning = true,
  });

  final int id;
  final String name;
  final String? stationCode;
  final bool connected;
  final bool isRunning;

  bool get online => connected && isRunning;

  factory StationBrief.fromJson(Map<String, dynamic> json) {
    return StationBrief(
      id: (json['id'] as num).toInt(),
      name: json['name']?.toString() ?? '',
      stationCode: json['station_code']?.toString(),
      connected: json['connected'] == true,
      isRunning: json['is_running'] != false,
    );
  }
}

/// 站点因子（来自因子模板 → factor_pool）。
class StationFactor {
  const StationFactor({
    required this.id,
    required this.name,
    this.dbField,
    this.unit,
    this.decimals,
    this.validUpper,
    this.validLower,
  });

  final int id;
  final String name;
  final String? dbField;
  final String? unit;
  final int? decimals;
  final num? validUpper;
  final num? validLower;

  factory StationFactor.fromJson(Map<String, dynamic> json) {
    return StationFactor(
      id: (json['factor_id'] as num).toInt(),
      name: json['factor_name']?.toString() ?? '',
      dbField: json['db_field']?.toString(),
      unit: json['unit']?.toString(),
      decimals: (json['decimals'] as num?)?.toInt(),
      validUpper: json['valid_upside'] as num?,
      validLower: json['valid_downside'] as num?,
    );
  }
}

/// 一条因子值（最新一组 / 历史分组里的单格）。
class FactorValue {
  const FactorValue({
    required this.factorId,
    required this.name,
    this.unit,
    this.decimals,
    this.value,
    this.flag,
    this.isAlarm = false,
  });

  final int factorId;
  final String name;
  final String? unit;
  final int? decimals;
  final num? value;
  final String? flag;
  final bool isAlarm;

  /// 是否异常：超标（is_alarm）或设备标记非 N（故障码）。
  bool get abnormal => isAlarm || (flag != null && flag != 'N' && flag!.isNotEmpty);

  String get displayValue {
    if (value == null) return '--';
    final int d = decimals ?? 2;
    return value!.toStringAsFixed(d);
  }

  factory FactorValue.fromJson(Map<String, dynamic> json) {
    return FactorValue(
      factorId: (json['factor_id'] as num).toInt(),
      name: json['factor_name']?.toString() ?? '',
      unit: json['unit']?.toString(),
      decimals: (json['decimals'] as num?)?.toInt(),
      value: json['value'] as num?,
      flag: json['flag']?.toString(),
      isAlarm: json['is_alarm'] == true,
    );
  }
}

/// 最新一组水样数据（站点信息 + 数据时间 + 各因子值）。
class LatestGroup {
  const LatestGroup({required this.datatime, required this.items});

  final String? datatime;
  final List<FactorValue> items;

  factory LatestGroup.fromJson(Map<String, dynamic> json) {
    final Object? items = json['items'];
    return LatestGroup(
      datatime: json['datatime']?.toString(),
      items: items is List
          ? items.whereType<Map<String, dynamic>>().map(FactorValue.fromJson).toList(growable: false)
          : const <FactorValue>[],
    );
  }
}

/// 历史数据一组（同一时刻的全部因子）。
class HistoryGroup {
  const HistoryGroup({required this.datatime, required this.items});

  final String datatime;
  final List<FactorValue> items;

  factory HistoryGroup.fromJson(Map<String, dynamic> json) {
    final Object? items = json['items'];
    return HistoryGroup(
      datatime: json['datatime']?.toString() ?? '',
      items: items is List
          ? items.whereType<Map<String, dynamic>>().map(FactorValue.fromJson).toList(growable: false)
          : const <FactorValue>[],
    );
  }
}

/// 趋势曲线一个点。
class TrendPoint {
  const TrendPoint({required this.time, this.value});

  final String time;
  final num? value;

  factory TrendPoint.fromJson(Map<String, dynamic> json) {
    return TrendPoint(time: json['time']?.toString() ?? '', value: json['value'] as num?);
  }
}

/// 趋势分析结果（单因子序列 + 有效上下限参考线）。
class TrendData {
  const TrendData({
    required this.factor,
    required this.granularity,
    this.validUpper,
    this.validLower,
    required this.points,
  });

  final StationFactor factor;
  final String granularity; // raw / day
  final num? validUpper;
  final num? validLower;
  final List<TrendPoint> points;

  factory TrendData.fromJson(Map<String, dynamic> json) {
    final Object? points = json['points'];
    return TrendData(
      factor: StationFactor.fromJson(
        (json['factor'] as Map<String, dynamic>?) ?? <String, dynamic>{},
      ),
      granularity: json['granularity']?.toString() ?? 'raw',
      validUpper: json['valid_upper'] as num?,
      validLower: json['valid_lower'] as num?,
      points: points is List
          ? points.whereType<Map<String, dynamic>>().map(TrendPoint.fromJson).toList(growable: false)
          : const <TrendPoint>[],
    );
  }
}

/// 标液核查一条记录（CN=2062 标样数据）。
class StandardCheck {
  const StandardCheck({
    required this.id,
    required this.datatime,
    required this.factorName,
    this.checkv,
    this.standard,
    this.difference,
    this.isAlarm = false,
  });

  final int id;
  final String datatime;
  final String factorName;
  final num? checkv;
  final num? standard;
  final num? difference;
  final bool isAlarm;

  factory StandardCheck.fromJson(Map<String, dynamic> json) {
    return StandardCheck(
      id: (json['id'] as num).toInt(),
      datatime: json['datatime']?.toString() ?? '',
      factorName: json['factor_name']?.toString() ?? '',
      checkv: json['checkv'] as num?,
      standard: json['standard'] as num?,
      difference: json['difference'] as num?,
      isAlarm: json['is_alarm'] == true,
    );
  }
}

/// 校准记录一条（CN=3020，i13xxx 固定列）。
class CalibrationRecord {
  const CalibrationRecord({
    required this.id,
    required this.datatime,
    required this.factorName,
    this.standard1,
    this.measure1,
    this.standard2,
    this.measure2,
    this.standard3,
    this.measure3,
    this.curveIntercept,
    this.curveSlope,
    this.curveQuadratic,
  });

  final int id;
  final String datatime;
  final String factorName;
  final String? standard1;
  final String? measure1;
  final String? standard2;
  final String? measure2;
  final String? standard3;
  final String? measure3;
  final String? curveIntercept;
  final String? curveSlope;
  final String? curveQuadratic;

  factory CalibrationRecord.fromJson(Map<String, dynamic> json) {
    String? s(Object? v) {
      final String? str = v?.toString();
      return (str == null || str.isEmpty) ? null : str;
    }

    return CalibrationRecord(
      id: (json['id'] as num).toInt(),
      datatime: json['datatime']?.toString() ?? '',
      factorName: json['factor_name']?.toString() ?? '',
      standard1: s(json['standard_1']),
      measure1: s(json['measure_1']),
      standard2: s(json['standard_2']),
      measure2: s(json['measure_2']),
      standard3: s(json['standard_3']),
      measure3: s(json['measure_3']),
      curveIntercept: s(json['curve_intercept']),
      curveSlope: s(json['curve_slope']),
      curveQuadratic: s(json['curve_quadratic']),
    );
  }
}

// ---------------- 仓库 ----------------

/// 站点数据仓库：app-service `/station-data/**`。
class StationDataRepository {
  StationDataRepository(this._dio);

  final Dio _dio;

  Future<Object?> _data(String path, [Map<String, dynamic>? query]) async {
    return (await _body(path, query))['data'];
  }

  /// 返回完整响应体 {code, data, total}。
  Future<Map<String, dynamic>> _body(String path, [Map<String, dynamic>? query]) async {
    try {
      final Response<Map<String, dynamic>> res =
          await _dio.get<Map<String, dynamic>>(path, queryParameters: query);
      _assertOk(res.data);
      return res.data ?? const <String, dynamic>{};
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  // 后端约定：业务失败 HTTP 200 + {code:400, message}
  static void _assertOk(Map<String, dynamic>? body) {
    final Object? code = body?['code'];
    if (code is num && code != 0) {
      throw ApiException(body?['message']?.toString() ?? '请求失败');
    }
  }

  Future<List<StationBrief>> stations() async {
    final Object? data = await _data('/station-data/stations');
    if (data is! List) return const <StationBrief>[];
    return data.whereType<Map<String, dynamic>>().map(StationBrief.fromJson).toList(growable: false);
  }

  Future<List<StationFactor>> factors(int stationId) async {
    final Object? data = await _data('/station-data/factors', <String, dynamic>{'stationId': stationId});
    if (data is! List) return const <StationFactor>[];
    return data.whereType<Map<String, dynamic>>().map(StationFactor.fromJson).toList(growable: false);
  }

  Future<LatestGroup> latest(int stationId) async {
    final Object? data = await _data('/station-data/latest', <String, dynamic>{'stationId': stationId});
    return LatestGroup.fromJson((data as Map<String, dynamic>?) ?? const <String, dynamic>{});
  }

  /// 历史数据（2013）：返回 (分组列表, 总组数)。
  Future<(List<HistoryGroup>, int)> history(
    int stationId, {
    required String start,
    required String end,
    int page = 1,
    int size = 24,
  }) async {
    final Map<String, dynamic> body = await _body('/station-data/history', <String, dynamic>{
      'stationId': stationId,
      'start': start,
      'end': end,
      'page': page,
      'size': size,
    });
    return _decodePaged<HistoryGroup>(body['data'], HistoryGroup.fromJson,
        serverTotal: body['total']);
  }

  /// 趋势分析：单因子序列。
  Future<TrendData> trend(int stationId, int factorId,
      {required String start, required String end, required String granularity}) async {
    final Object? data = await _data('/station-data/trend', <String, dynamic>{
      'stationId': stationId,
      'factorId': factorId,
      'start': start,
      'end': end,
      'granularity': granularity,
    });
    return TrendData.fromJson((data as Map<String, dynamic>?) ?? <String, dynamic>{});
  }

  /// 标液核查（2062）：返回 (记录列表, 总数)。
  Future<(List<StandardCheck>, int)> standardChecks(
    int stationId, {
    required String start,
    required String end,
    int page = 1,
    int size = 20,
  }) async {
    final Map<String, dynamic> body =
        await _body('/station-data/standard-checks', <String, dynamic>{
      'stationId': stationId,
      'start': start,
      'end': end,
      'page': page,
      'size': size,
    });
    return _decodePaged<StandardCheck>(body['data'], StandardCheck.fromJson,
        serverTotal: body['total']);
  }

  /// 校准记录（3020）：返回 (记录列表, 总数)。
  Future<(List<CalibrationRecord>, int)> calibrations(
    int stationId, {
    String? factorField,
    required String start,
    required String end,
    int page = 1,
    int size = 20,
  }) async {
    final Map<String, dynamic> body =
        await _body('/station-data/calibrations', <String, dynamic>{
      'stationId': stationId,
      'factorField': ?factorField,
      'start': start,
      'end': end,
      'page': page,
      'size': size,
    });
    return _decodePaged<CalibrationRecord>(body['data'], CalibrationRecord.fromJson,
        serverTotal: body['total']);
  }

  static (List<T>, int) _decodePaged<T>(
    Object? data,
    T Function(Map<String, dynamic>) fromJson, {
    Object? serverTotal,
  }) {
    if (data is! List) return (<T>[], 0);
    final List<T> list =
        data.whereType<Map<String, dynamic>>().map(fromJson).toList(growable: false);
    return (list, (serverTotal as num?)?.toInt() ?? list.length);
  }
}

// ---------------- Provider ----------------

final Provider<StationDataRepository> stationDataRepositoryProvider =
    Provider<StationDataRepository>((Ref ref) {
  return StationDataRepository(ref.watch(dioProvider));
});

/// 可见站点（运维=授权站点，管理员=全部）。
final FutureProvider<List<StationBrief>> stationsProvider =
    FutureProvider<List<StationBrief>>((Ref ref) {
  return ref.watch(stationDataRepositoryProvider).stations();
});

/// 当前选中站点 id（null=自动取第一个）。
class SelectedStationId extends Notifier<int?> {
  @override
  int? build() => null;

  void select(int? id) => state = id;
}

final NotifierProvider<SelectedStationId, int?> selectedStationIdProvider =
    NotifierProvider<SelectedStationId, int?>(SelectedStationId.new);

/// 生效站点：选中优先，否则取列表第一个。
final Provider<StationBrief?> activeStationProvider = Provider<StationBrief?>((Ref ref) {
  final int? selected = ref.watch(selectedStationIdProvider);
  final List<StationBrief> stations =
      ref.watch(stationsProvider).asData?.value ?? const <StationBrief>[];
  for (final StationBrief s in stations) {
    if (s.id == selected) return s;
  }
  return stations.isEmpty ? null : stations.first;
});

/// 最新一组 2013 水样数据（按站点）。
final FutureProvider<LatestGroup> latestGroupProvider =
    FutureProvider<LatestGroup>((Ref ref) {
  final int? stationId = ref.watch(activeStationProvider)?.id;
  if (stationId == null) {
    throw const ApiException('未选择站点');
  }
  return ref.watch(stationDataRepositoryProvider).latest(stationId);
});

/// 站点因子列表（按站点，趋势因子切换用）。
final factorsProvider =
    FutureProvider.family<List<StationFactor>, int>((Ref ref, int stationId) {
  return ref.watch(stationDataRepositoryProvider).factors(stationId);
});

/// 时间格式化：yyyy-MM-dd HH:mm:ss（后端约定）。
String fmtStationTime(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} '
      '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
}
