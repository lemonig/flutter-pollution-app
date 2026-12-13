# 第三方 SDK 与凭据

> 更新：2026-12-10　维护：开发侧
> 本文件记录第三方服务凭据、绑定参数与集成前置条件。**Key 不要外发到公开仓库。**

## 1. 高德地图 / 定位

| 项 | 值 |
|---|---|
| Key | `c83f7144105be5287b6222d30e32c03b` |
| Key 类型 | 必须为 **Android 平台** Key（不是 Web 端 JS Key、不是 Web 服务 Key） |
| 绑定包名 | `com.pcxx.water_ops_app` |
| 绑定 SHA1 | `8A:30:16:40:75:1C:24:E9:5F:20:CC:E4:EE:86:91:9A:E9:DF:19:A3`（本机 debug.keystore） |
| 已落地位置 | ① `android/app/src/main/AndroidManifest.xml` 的 `com.amap.api.v2.apikey`<br>② `lib/core/config/app_config.dart` 的 `AppConfig.amapKey` |

**iOS 平台 Key（2026-12-10 申请）**

| 项 | 值 |
|---|---|
| Key | `cc915dfb5e5ac37941661229820897c8` |
| Key 类型 | **iOS 平台** Key |
| 安全码（Bundle ID） | `com.pcxx.waterOpsApp`（与 `ios/Runner.xcodeproj` 中的 `PRODUCT_BUNDLE_IDENTIFIER` 一致） |
| 落地方式 | ① `ios/Runner/Info.plist` 的 `AMapApiKey` 键<br>② `ios/Runner/AppDelegate.swift` 启动时读它并设 `AMapServices.shared().apiKey`（进程启动即生效，对齐 Android 的 manifest 时机）<br>**不要只走 Dart 的 `AMapApiKey(iosKey:)`**：那只在创建地图控件时才传，而「填报」的到站打卡页没有地图控件；且 amap_map iOS 创建地图时有 `NSAssert(key != nil)`，启动设好可避免 Debug 崩溃 |
| 状态 | ✅ 已落地（2026-12-10，iOS 适配），待真机验证不报 `INVALID_USER_SCODE` |

### 1.1 首次集成前必须做的核对

高德 Key 与「包名 + 签名指纹」强绑定，不匹配时报 `INVALID_USER_SCODE`（10）或「用户 MD5 校验失败」：

1. 登录高德开放平台 → 应用管理 → 该 Key → 确认 **Android 平台**、包名 = `com.pcxx.water_ops_app`。
2. 确认 Key 中登记的 SHA1 与当前构建签名一致：
   - 本机调试签名 SHA1（已查）：`8A:30:16:40:75:1C:24:E9:5F:20:CC:E4:EE:86:91:9A:E9:DF:19:A3`
   - 换机器 / 重装 Android Studio 会重新生成 `debug.keystore` → SHA1 变化 → 需在高德控制台补录新 SHA1（一个 Key 可登记多个 SHA1）。
3. 正式打包（release）使用自有 keystore，需另建一个 release Key 或把 release SHA1 追加到同一 Key。
4. iOS 端使用**单独申请的 iOS Key**（安全码只填 Bundle ID `com.pcxx.waterOpsApp`，无 SHA1），已于 2026-12-10 申请，见上表。两端 Key 不通用，不要混填。

自取 SHA1 的命令：

```bash
"$JAVA_HOME/bin/keytool" -list -v \
  -keystore ~/.android/debug.keystore \
  -alias androiddebugkey -storepass android -keypass android | grep SHA1
```

### 1.2 集成时要补的配置（M5 定位阶段）

- Android 权限：`INTERNET`、`ACCESS_FINE_LOCATION`、`ACCESS_COARSE_LOCATION`、`ACCESS_NETWORK_STATE`、`ACCESS_WIFI_STATE`
- 隐私合规（**不调用会直接定位失败**）：
  ```dart
  AMapInitializer.updatePrivacyShow(true, true);
  AMapInitializer.updatePrivacyAgree(true);
  ```
- iOS `Info.plist`：`NSLocationWhenInUseUsageDescription`（文案需说明「用于巡检打卡定位与就近判定站点」）
- Key 建议同时支持 `--dart-define=AMAP_KEY=xxx` 覆盖，便于打包不同环境

### 1.3 定位方案（已决策：只用定位，不显示地图）

2026-11-18 决策：**不接入 `amap_flutter_map`**，App 内不出现地图控件，也不做地图选点与轨迹回放。只取一次定位结果（经纬度 + 精度 + 定位时间）用于打卡留痕和「就近判定站点」。

| 方案 | 说明 | 取舍 |
|---|---|---|
| **主选：`amap_flutter_location`** | 高德官方定位插件，复用上面这个 Android Key，返回 GCJ02 坐标（与站点坐标同源，免转换）；网络+基站辅助，站房内也能定位 | 插件维护较旧，需先做 AGP 8/9 + Flutter 3.47 兼容性 PoC |
| 备选：`geolocator` | 社区活跃、纯 Flutter 接口；无 GMS 时回落 Android LocationManager（GPS） | 返回 WGS84，需自行 WGS84→GCJ02 转换后再算距离；室内/首次定位较慢 |

无论选哪个，**站点经纬度统一按 GCJ02 入库**（高德取点），否则「就近判定」会出现几十到几百米偏移，相邻站点可能判错。

就近判定建议（待确认）：

```
取定位 → 计算到本人负责站点的球面距离 → 取最近站点
  距离 ≤ 500m  → 直接选中该站点，提示「已按定位判定：XX站（约 120m）」
  距离 > 500m  → 提示「当前距最近站点约 1.2km，请确认是否在站点内」并提供手动选择
```

## 2. 阿里云移动推送（EMAS Push 4.x）

> 2026-11-20 调整：**推送方案由极光改为阿里云移动推送**（EMAS）。SDK 已下载，采用本地 aar 集成。

| 项 | 值 |
|---|---|
| 推送服务 | 阿里云移动推送（EMAS Push）Android SDK **4.0.1** |
| SDK 位置 | `android/app/libs/`（push + els + error + logger + utdid 共 5 个 aar） |
| 应用名 | `wuranyuan` |
| AppKey | `335765393`（已写入 `local.properties`，构建后确认已打入 APK） |
| AppSecret | 已配置，存 `android/local.properties`（**不入库、不写文档**） |
| AppRsaSecret | **仅服务端使用**（调 EMAS OpenAPI 做签名），**不要打进 App**，配到 app-service 的环境变量 |
| 落地位置 | `android/local.properties` 的 `aliyun.push.appKey` / `aliyun.push.appSecret` → Gradle 注入 `BuildConfig` |
| 包名要求 | 必须与 EMAS 控制台登记的 `applicationId` 一致：`com.pcxx.water_ops_app` |

### 2.1 已完成的代码接入

| 层 | 位置 | 作用 |
|---|---|---|
| Application | `PushApplication.kt` | `PushServiceFactory.init` + 主进程 `register` |
| 桥接 | `PushBridge.kt` | 通知渠道、deviceId、通知点击 payload（落盘 + EventChannel） |
| 接收器 | `AppMessageReceiver.kt` | onMessage / onNotification / onNotificationOpened / onNotificationRemoved |
| 通道 | `MainActivity.kt` | MethodChannel `com.pcxx.water_ops_app/push`、EventChannel `.../push_events` |
| Dart | `lib/core/push/push_service.dart` | `PushService` 抽象 + `AliyunPushService` + `NoopPushService` |

### 2.2 未配置 AppKey 时的降级行为（当前默认状态）

| 能力 | 无 AppKey（现在） | 配置后 |
|---|---|---|
| 提醒列表 / 未读角标 | 进 App 拉接口，正常 | 同上 |
| 前台实时提醒 | `flutter_local_notifications` 本地通知 | 同上 + 推送通道 |
| App 未运行时的到达 | ❌ 收不到 | ✅ 阿里云自有通道 + 厂商通道 |

代码里 `BuildConfig.ALIYUN_PUSH_APP_KEY` 为空则**完全不初始化 SDK**（只做类探测），App 正常可用；填上 Key 即自动启用，无需改代码。

### 2.3 配置方式

在 `android/local.properties`（该文件已在 `.gitignore` 中，不会入库）追加：

```properties
aliyun.push.appKey=你的AppKey
aliyun.push.appSecret=你的AppSecret
```

也支持命令行覆盖（便于 CI）：`flutter build apk --release -Paliyun.push.appKey=xxx -Paliyun.push.appSecret=yyy`

### 2.4 上线前待补

- **厂商通道**：小米/华为/荣耀/OPPO/vivo 的适配 aar（当前仅自有通道，离线到达率低）
- 阿里云控制台配置各厂商通道参数，并在 `register` 前初始化厂商通道
- Android 13+ 运行时申请 `POST_NOTIFICATIONS`（当前只在清单声明，未做运行时引导）
- 上线前把日志级别切到 `LOG_ERROR`、关闭 `setDebug`（代码已按 `BuildConfig.DEBUG` 自动切换）
- iOS 未接入（如需 iOS 要单独接 EMAS iOS SDK）

### 2.5 服务端对接要点

- 服务端调用 EMAS **OpenAPI**（`PushMessageToAndroid` / `PushMessageToDevice`），用 AppKey + **AppRsaSecret** 做签名
- 三件套分工：**AppKey + AppSecret** → 客户端 SDK 初始化；**AppKey + AppRsaSecret** → 服务端 OpenAPI 签名
- 推送目标建议用**账号（account）或别名**绑定，不要只按 deviceId 直推，方便换机
- `AndroidNotificationChannel` 必须与客户端 `channelId` 一致：**`push_default`**
- payload 带 `reminderId` / `stationId` / `type`，供 App 深链接直达
- 设备标识登记：App 注册成功拿到 `deviceId` 后上报后端，存 `app_push_device`（见 `docs/05` §5）

## 3. 其他待补凭据清单

| 项 | 用途 | 状态 |
|---|---|---|
| 后端 API 地址 | 登录、待办、提醒、看板、填报 | ⏳ 待定 |
| 高德 iOS Key | iOS 定位/地图 | ✅ 已申请并落地（2026-12-10，见 §1）；待真机验证 |
| 阿里云推送 AppKey/AppSecret | 离线推送 | ⏳ 待申请（EMAS 控制台） |
| 阿里云厂商通道 | 提升离线到达率 | ⏳ 下一阶段 |
| 企业签名 keystore | 正式包分发 | ⏳ 未准备 |
| 微信 / 短信登录（如需） | 登录扩展 | — 需求未提 |
