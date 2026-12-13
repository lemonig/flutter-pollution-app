import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../network/api_client.dart';
import '../../features/auth/providers/auth_providers.dart';
import '../../features/auth/providers/auth_state.dart';
import 'push_service.dart';

/// 上报推送设备：把「当前登录人 ↔ EMAS deviceId」告诉服务端。
///
/// 服务端按 user_id 查 app_push_device 拿到 deviceId，再调 EMAS Push 精确推送。
/// 没有这一步，服务端不知道该推给哪台手机。
///
/// 触发时机：登录成功后、以及冷启动时已登录（token 还在）—— 两者都要上报，
/// 因为 deviceId 可能在 App 进程被杀期间被 EMAS 重新分配，且换账号登录必须覆盖 user_id。
class PushDeviceRepository {
  PushDeviceRepository(this._dio);

  final Dio _dio;

  /// 上报当前设备。失败一律静默 —— 推送是锦上添花，不能因为上报失败挡住登录。
  ///
  /// 返回是否真的上报成功。
  Future<bool> report() async {
    try {
      final PushService push = AliyunPushService();
      final PushStatus status = await push.status();
      final String? deviceId = status.deviceId;
      if (deviceId == null || deviceId.isEmpty) {
        if (kDebugMode) {
          debugPrint('[push] 无 deviceId（未配置 EMAS 或注册未完成），跳过上报');
        }
        return false;
      }

      await _dio.post<Map<String, dynamic>>(
        '/push/device',
        data: <String, dynamic>{
          'deviceId': deviceId,
          'platform': 'ANDROID',
          'appVersion': AppConfig.version,
        },
      );
      if (kDebugMode) {
        debugPrint('[push] 设备已上报 deviceId=$deviceId');
      }
      return true;
    } on Object catch (e) {
      if (kDebugMode) {
        debugPrint('[push] 设备上报失败（不影响使用）: $e');
      }
      return false;
    }
  }
}

final Provider<PushDeviceRepository> pushDeviceRepositoryProvider =
    Provider<PushDeviceRepository>(
  (Ref ref) => PushDeviceRepository(ref.watch(dioProvider)),
);

/// 登录状态变化时自动上报设备。
///
/// 只在「已登录」时上报：未登录没有 user_id，服务端收到也无法关联。
/// 退出登录时不上报也不清理 —— 服务端 app_push_device 里那条记录会在下次
/// 别人登录同一台设备时被 upsert 覆盖，不会造成串号。
///
/// `ref.watch` 即可触发，App 根节点 watch 一次就够。
final Provider<void> pushDeviceSyncProvider = Provider<void>((Ref ref) {
  final AuthState auth = ref.watch(authProvider);
  if (auth.status != AuthStatus.authenticated) return;

  final PushDeviceRepository repo = ref.watch(pushDeviceRepositoryProvider);
  // 延后到微任务：避免在 build 期间发起网络请求
  Future<void>.microtask(repo.report);
});
