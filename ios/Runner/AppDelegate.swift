import AMapFoundationKit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // 高德 iOS Key：进程启动就设置，对齐 Android「manifest meta-data 启动即加载」的时机。
    // 不能只靠 Dart 侧 AMapApiKey(iosKey:)——那只在创建地图控件时才传给原生，
    // 而「填报」的到站打卡页没有地图控件，定位 SDK 会因为没 Key 而失败；
    // 且 amap_map 创建地图时有 NSAssert(key != nil)，启动设好也能避免 Debug 下崩。
    // Key 的值在 Info.plist 的 AMapApiKey 键（与 Android 不是同一个 Key，安全码绑定本 Bundle ID）。
    if let key = Bundle.main.object(forInfoDictionaryKey: "AMapApiKey") as? String,
      !key.isEmpty {
      AMapServices.shared().apiKey = key
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // 自定义原生桥：应用级 MethodChannel 走 applicationRegistrar（引擎头文件注明
    // 它就是给应用级通道用的，自带 messenger），不需要再向 pluginRegistry 要 registrar。
    AmapLocationBridge.register(messenger: engineBridge.applicationRegistrar.messenger())
  }
}
