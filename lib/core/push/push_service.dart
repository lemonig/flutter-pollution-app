import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 推送服务抽象。
///
/// 当前实现：阿里云移动推送（EMAS Push 4.x，Android）。
/// iOS 未接入 → Noop；Android 未配置 AppKey → 返回 configured=false，UI 走降级文案。
abstract class PushService {
  Future<PushStatus> status();

  /// 冷启动时取走上次点击通知的 payload（取走即清除）
  Future<Map<String, dynamic>?> consumeLastClick();

  /// 热启动时通知点击事件流
  Stream<Map<String, dynamic>> get onNotificationClick;

  /// 向用户申请通知权限（Android 13+ 必需）。已授予或系统无需申请时返回 true。
  Future<bool> requestNotificationPermission();
}

@immutable
class PushStatus {
  const PushStatus({
    required this.configured,
    required this.sdkPresent,
    this.deviceId,
    this.appKeyPrefix = '',
    this.notificationGranted = true,
  });

  final bool configured;
  final bool sdkPresent;
  final String? deviceId;
  final String appKeyPrefix;

  /// 通知权限是否已授予（Android 13+ 未授予时系统会静默丢弃通知）
  final bool notificationGranted;

  /// 可以真正接收推送
  bool get ready => configured && sdkPresent && (deviceId?.isNotEmpty ?? false);

  static const PushStatus unconfigured = PushStatus(
    configured: false,
    sdkPresent: false,
  );
}

class AliyunPushService implements PushService {
  AliyunPushService();

  static const MethodChannel _method = MethodChannel(
    'com.pcxx.water_ops_app/push',
  );
  static const EventChannel _events = EventChannel(
    'com.pcxx.water_ops_app/push_events',
  );

  @override
  Future<PushStatus> status() async {
    try {
      final Map<Object?, Object?>? raw = await _method.invokeMapMethod(
        'status',
      );
      if (raw == null) return PushStatus.unconfigured;
      return PushStatus(
        configured: raw['configured'] == true,
        sdkPresent: raw['sdkPresent'] == true,
        deviceId: raw['deviceId'] as String?,
        appKeyPrefix: (raw['appKeyPrefix'] as String?) ?? '',
        notificationGranted: raw['notificationGranted'] != false,
      );
    } on PlatformException catch (e) {
      debugPrint('[push] status 失败: ${e.message}');
      return PushStatus.unconfigured;
    }
  }

  @override
  Future<bool> requestNotificationPermission() async {
    try {
      final bool? granted = await _method.invokeMethod<bool>(
        'requestNotificationPermission',
      );
      return granted ?? false;
    } on PlatformException catch (e) {
      debugPrint('[push] 申请通知权限失败: ${e.message}');
      return false;
    }
  }

  @override
  Future<Map<String, dynamic>?> consumeLastClick() async {
    try {
      final String? payload = await _method.invokeMethod<String>(
        'consumeLastClick',
      );
      return _decode(payload);
    } on PlatformException catch (e) {
      debugPrint('[push] consumeLastClick 失败: ${e.message}');
      return null;
    }
  }

  @override
  Stream<Map<String, dynamic>> get onNotificationClick =>
      _events.receiveBroadcastStream().map((Object? event) {
        if (event is String) {
          return _decode(event) ?? <String, dynamic>{};
        }
        return <String, dynamic>{};
      }).where((Map<String, dynamic> e) => e.isNotEmpty);

  static Map<String, dynamic>? _decode(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(payload);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}

class NoopPushService implements PushService {
  const NoopPushService();

  @override
  Future<PushStatus> status() async => PushStatus.unconfigured;

  @override
  Future<Map<String, dynamic>?> consumeLastClick() async => null;

  @override
  Stream<Map<String, dynamic>> get onNotificationClick =>
      const Stream<Map<String, dynamic>>.empty();

  @override
  Future<bool> requestNotificationPermission() async => true;
}

final Provider<PushService> pushServiceProvider = Provider<PushService>((
  Ref ref,
) {
  if (kIsWeb) return const NoopPushService();
  if (defaultTargetPlatform == TargetPlatform.android) {
    return AliyunPushService();
  }
  // iOS 暂未接入阿里云推送
  return const NoopPushService();
});

/// 当前推送状态（未配置时 configured=false，UI 据此显示降级提示）
final FutureProvider<PushStatus> pushStatusProvider = FutureProvider<PushStatus>(
  (Ref ref) => ref.watch(pushServiceProvider).status(),
);

/// 最近一次通知点击 payload（供页面按需消费，如跳转对应工单/提醒）
final NotifierProvider<PushClickNotifier, Map<String, dynamic>?>
pushClickProvider =
    NotifierProvider<PushClickNotifier, Map<String, dynamic>?>(
      PushClickNotifier.new,
    );

class PushClickNotifier extends Notifier<Map<String, dynamic>?> {
  @override
  Map<String, dynamic>? build() => null;

  void set(Map<String, dynamic>? payload) => state = payload;

  void clear() => state = null;
}

/// 启动时初始化推送：拉状态 + 订阅点击 + 处理冷启动点击。
/// 返回的 Provider 无需读取返回值，`ref.watch` 即可触发一次。
final Provider<void> pushBootstrapProvider = Provider<void>((Ref ref) {
  final PushService service = ref.watch(pushServiceProvider);

  Future<void>(() async {
    final PushStatus status = await service.status();
    if (kDebugMode) {
      debugPrint(
        '[push] configured=${status.configured} sdk=${status.sdkPresent} '
        'deviceId=${status.deviceId} keyPrefix=${status.appKeyPrefix} '
        'notificationGranted=${status.notificationGranted}',
      );
    }

    // Android 13+ 必须运行时申请 POST_NOTIFICATIONS，否则系统静默丢弃所有通知，
    // 表现为「服务端推送成功、手机上却什么都没有」。
    if (status.configured && status.sdkPresent && !status.notificationGranted) {
      final bool granted = await service.requestNotificationPermission();
      debugPrint('[push] 通知权限申请结果 granted=$granted');
    }

    final Map<String, dynamic>? coldClick = await service.consumeLastClick();
    if (coldClick != null) {
      ref.read(pushClickProvider.notifier).set(coldClick);
    }
  });

  final StreamSubscription<Map<String, dynamic>> sub = service
      .onNotificationClick
      .listen((Map<String, dynamic> payload) {
        ref.read(pushClickProvider.notifier).set(payload);
      });
  ref.onDispose(sub.cancel);
});
