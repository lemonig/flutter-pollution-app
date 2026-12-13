/// 全局运行配置。
///
/// 切到真实后端：
///   flutter run --dart-define=USE_MOCK_API=false --dart-define=API_BASE_URL=https://xxx/api
class AppConfig {
  const AppConfig._();

  static const String appName = '水质运维';
  static const String appSlogan = '水环境监测站点运维平台';
  static const String version = '0.1.0';

  /// 后端根地址（不含尾斜杠）
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8080/api',
  );

  /// 是否使用本地 Mock 账号（无后端时可直接演示登录）
  static const bool useMockApi = bool.fromEnvironment(
    'USE_MOCK_API',
    defaultValue: true,
  );

  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 20);

  // ---------------- 第三方 SDK 凭据 ----------------

  /// 高德地图 / 定位 Key。
  ///
  /// 注意：该 Key 必须与「包名 + 签名 SHA1」绑定，否则 SDK 初始化会返回
  /// INVALID_USER_SCODE / 用户 MD5 校验失败。换机器（新调试签名）后需在
  /// 高德控制台补录 SHA1，或调试期使用固定 debug.keystore。
  static const String amapKey = String.fromEnvironment(
    'AMAP_KEY',
    defaultValue: 'c83f7144105be5287b6222d30e32c03b',
  );

  static bool get amapConfigured => amapKey.isNotEmpty;

  /// 推送：阿里云移动推送（EMAS Push 4.x）。
  ///
  /// AppKey/AppSecret 不放在 Dart 层，由 Gradle 从 `android/local.properties` 或
  /// `-P` 属性注入 BuildConfig（`aliyun.push.appKey` / `aliyun.push.appSecret`），
  /// 未配置时客户端自动降级：App 正常使用，只是收不到离线通知。
  static const String pushProviderName = '阿里云移动推送（EMAS）';

  /// 通知渠道 ID，必须与服务端推送时的 AndroidNotificationChannel 一致
  static const String pushChannelId = 'push_default';
}
