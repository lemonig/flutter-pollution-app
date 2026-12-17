import AMapLocationKit
import CoreLocation
import Flutter
import Foundation
import UIKit

/// 高德单次定位桥 + 定位权限申请（iOS 版）。
///
/// 与 Android 的 AmapLocationBridge.kt 走同一个 Dart 通道
/// `com.pcxx.water_ops_app/amap_location`，6 个方法、返回字段一一对应，
/// Dart 层（lib/core/location/location_service.dart）零改动。
///
/// 隐私合规：高德 iOS SDK 要求先调用 updatePrivacyShow / updatePrivacyAgree，
/// 否则定位报错（错误码 12/14 一类），与 Kotlin 侧每次定位前声明一致。
///
/// 注册时机：Flutter 3.47 新模板没有可直接取用的 FlutterViewController，
/// 自定义通道统一走 `FlutterImplicitEngineBridge.applicationRegistrar`
/// （引擎头文件注明该 registrar 就是给「应用级 MethodChannel」用的），
/// 由 AppDelegate.didInitializeImplicitFlutterEngine 调 register(messenger:)。
final class AmapLocationBridge: NSObject {
  static let channelName = "com.pcxx.water_ops_app/amap_location"

  /// 单次定位超时，与 Dart 侧 15s 上限对齐（留 2~3s 给结果回传）。
  /// 注意：AMapLocationManager.locationTimeout / reGeocodeTimeout 是 NSInteger（秒），不是 TimeInterval。
  private static let locateTimeoutSeconds: Int = 12

  /// 通道与桥都随 App 生命周期常驻（对齐 Kotlin 的 object 单例语义），
  /// channel → handler 闭包 → bridge → channel 的循环引用是有意的。
  private static var instance: AmapLocationBridge?

  private var channel: FlutterMethodChannel?

  /// 单次定位的 manager：持有到回调结束，防止 SDK 被提前释放
  private var locationManager: AMapLocationManager?

  /// 权限申请期间的回调；CLLocationManager 对 delegate 是弱引用，manager 必须强持有
  private let clManager = CLLocationManager()
  private var pendingPermission: FlutterResult?

  static func register(messenger: FlutterBinaryMessenger) {
    guard instance == nil else { return } // 已注册（引擎理论上只回调一次）
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    let bridge = AmapLocationBridge()
    bridge.channel = channel
    channel.setMethodCallHandler { call, result in
      bridge.handle(call, result: result)
    }
    instance = bridge
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "locate":
      let args = call.arguments as? [String: Any]
      locate(needAddress: args?["needAddress"] as? Bool ?? true, result: result)
    case "permissionStatus":
      result(permissionStatus())
    case "requestPermission":
      requestPermission(result: result)
    case "isLocationServiceEnabled":
      result(isLocationServiceEnabled())
    case "openAppSettings":
      openAppSettings()
      result(true)
    case "openUrl":
      let url = (call.arguments as? [String: Any])?["url"] as? String
      result(openUrl(url))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - 定位

  private func locate(needAddress: Bool, result: @escaping FlutterResult) {
    var replied = false
    let safeReply: (Any?) -> Void = { payload in
      if !replied {
        replied = true
        result(payload)
      }
    }

    // 合规声明：必须在任何定位动作之前（高德要求，缺了定位直接失败）
    // 方法签名以 AMapLocationKit 的 AMapLocationManager.h 为准（2.6.3+ 提供）。
    AMapLocationManager.updatePrivacyShow(.didShow, privacyInfo: .didContain)
    AMapLocationManager.updatePrivacyAgree(.didAgree)

    // 上一次还没回来的定位直接作废（对齐 Kotlin 的 stopClient）
    locationManager?.stopUpdatingLocation()
    locationManager = nil

    let manager = AMapLocationManager()
    manager.desiredAccuracy = kCLLocationAccuracyBest
    manager.locationTimeout = Self.locateTimeoutSeconds
    manager.reGeocodeTimeout = 5
    locationManager = manager

    // 单次定位：不复用任何缓存位置，打卡不接受"上一次的坐标"
    manager.requestLocation(withReGeocode: needAddress) { [weak self] location, reGeocode, error in
      self?.locationManager = nil

      if let error = error {
        let ns = error as NSError
        safeReply([
          "success": false,
          "errorCode": ns.code,
          "errorInfo": ns.localizedDescription,
        ])
        return
      }
      guard let location = location else {
        safeReply(["success": false, "errorCode": -2, "errorInfo": "定位结果为 null"])
        return
      }

      var payload: [String: Any] = [
        "success": true,
        "longitude": location.coordinate.longitude,
        "latitude": location.coordinate.latitude,
        "accuracy": location.horizontalAccuracy,
        // 高德 iOS SDK 输出即 GCJ-02，站点坐标同基准，不做转换
        "coordType": "GCJ02",
        // iOS 15+ 可识别模拟位置：软件注入 或 外设注入
        // （CLLocationSourceInformation 只有 isSimulatedBySoftware / isProducedByAccessory 两个属性）
        "isMock": (location.sourceInformation?.isSimulatedBySoftware ?? false)
          || (location.sourceInformation?.isProducedByAccessory ?? false),
        "locationType": 0, // Dart 侧暂未消费，占位对齐契约
      ]
      if let re = reGeocode {
        // address =「省市区+道路门牌」全称；POI 名当「位置描述」（XX大厦附近），
        // 前端优先展示后者，与 Android 的 address/description 分工一致。
        // 注意：ObjC 属性名是 POIName / AOIName，Swift 导入后会变成 poiName / aoiName
        payload["address"] = re.formattedAddress
        payload["locationDescribe"] = re.poiName
        payload["province"] = re.province
        payload["city"] = re.city
        payload["district"] = re.district
        payload["street"] = re.street
        payload["streetNumber"] = re.number
        payload["poiName"] = re.poiName
        payload["aoiName"] = re.aoiName
        payload["adCode"] = re.adcode
      }
      safeReply(payload)
    }
  }

  // MARK: - 权限

  private func permissionStatus() -> [String: Any] {
    let status = clManager.authorizationStatus
    let granted = status == .authorizedWhenInUse || status == .authorizedAlways
    // iOS 一旦拒绝就不再弹系统框，只能去设置页手动开
    let canAskAgain = granted || status == .notDetermined
    return ["granted": granted, "canAskAgain": canAskAgain]
  }

  private func requestPermission(result: @escaping FlutterResult) {
    let status = clManager.authorizationStatus
    switch status {
    case .authorizedWhenInUse, .authorizedAlways:
      result("granted")
    case .denied, .restricted:
      // 不再弹框（系统也不会再弹），Dart 侧会引导去设置
      result("denied")
    case .notDetermined:
      pendingPermission = result
      clManager.delegate = self
      clManager.requestWhenInUseAuthorization()
    @unknown default:
      result("denied")
    }
  }

  /// 系统定位服务总开关（关着时定位必失败，Dart 侧单独提示）
  private func isLocationServiceEnabled() -> Bool {
    // 类方法已标记 deprecated 但仍可用（主线程短暂阻塞可接受）；
    // iOS 没有异步等价的同步判断 API。
    CLLocationManager.locationServicesEnabled()
  }

  // MARK: - 系统跳转

  private func openAppSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    UIApplication.shared.open(url, options: [:], completionHandler: nil)
  }

  /// 打开外部链接（导航等）。Dart 侧传的是 https://uri.amap.com 网页地址，
  /// 系统会自动走 Safari → 页面再尝试拉起高德 App；与 Android 的 ACTION_VIEW 行为对齐：
  /// 打不开（URL 非法）返回 false，打得开就返回 true。
  private func openUrl(_ raw: String?) -> Bool {
    guard let raw = raw, !raw.isEmpty, let url = URL(string: raw) else { return false }
    UIApplication.shared.open(url, options: [:], completionHandler: nil)
    return true
  }
}

extension AmapLocationBridge: CLLocationManagerDelegate {
  /// 授权弹窗的回调。delegate 一挂上系统就会先回调一次当前状态，
  /// 此时若仍是 notDetermined 说明弹窗还没出结果，继续等下一次。
  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard let pending = pendingPermission else { return }
    let status = manager.authorizationStatus
    if status == .notDetermined { return }
    pendingPermission = nil
    let granted = status == .authorizedWhenInUse || status == .authorizedAlways
    pending(granted ? "granted" : "denied")
  }
}
