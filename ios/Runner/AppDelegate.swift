import Flutter
import UIKit
import BackgroundTasks

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Method channel name — must match
  /// lib/services/ios_continued_task_service.dart.
  private static let channelName = "com.johntsui.stroom/ios_continued_task"

  /// Identifier of the BGContinuedProcessingTask. Must match the
  /// `BGTaskSchedulerPermittedIdentifiers` entry in Info.plist
  /// (`$(PRODUCT_BUNDLE_IDENTIFIER).continuedTask`).
  private var taskIdentifier: String {
    (Bundle.main.bundleIdentifier ?? "com.johntsui.stroom") + ".continuedTask"
  }

  // TODO(#540): BGContinuedProcessingTask does not ship in the current
  // Xcode SDK — the task-registration / submit / progress / complete
  // carrier is not built until the API ships (Dart-side is also gated).

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    setupContinuedTaskChannel(with: engineBridge.pluginRegistry)
    setupStorageChannel(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SiteLogin") {
      for host in ["claude.ai", "gemini.google.com", "grok.com", "arena.ai", "www.poe.com", "www.perplexity.ai", "zenmux.ai",
                 "conol.ai", "yuanbao.tencent.com", "notrack.ai", "app.blackbox.ai"] {
        registrar.register(SiteLoginFactory(registrar.messenger(), host: host), withId: "stroom/site-login/\(host)")
      }
    }
  }

  // ==========================================================================
  // 存储信息通道（磁盘剩余空间）
  // ==========================================================================
  //
  // 与 lib/services/backup_location_manager.dart 中的
  // com.johntsui.stroom/storage 通道对应，用于自动备份的空间预检
  // 与「剩余空间 < 5× 备份大小」的清理提醒。
  // 注意：通道名不可与原生插件包名冲突，这里使用与应用相同的
  // com.johntsui.stroom 前缀。

  private func setupStorageChannel(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "StorageBridge") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "com.johntsui.stroom/storage",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "getFreeSpace":
        // 查询应用 Documents 所在文件系统的剩余空间
        let attrs = try? FileManager.default.attributesOfFileSystem(
          forPath: NSHomeDirectory()
        )
        let free = (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? -1
        result(free)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Method channel skeleton — fully functional but every call is a no-op
  /// until the BGContinuedProcessingTask carrier ships (see TODO above).
  private func setupContinuedTaskChannel(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "IosContinuedTaskBridge") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) in
      guard self != nil else {
        result(FlutterError(code: "unavailable", message: "AppDelegate deallocated", details: nil))
        return
      }
      switch call.method {
      case "submit", "updateProgress", "complete":
        result(nil as Void?)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

import WebKit

private final class SiteLoginFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  private let host: String
  init(_ messenger: FlutterBinaryMessenger, host: String) {
    self.messenger = messenger
    self.host = host
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    let login = SiteLoginView(frame: frame, configuration: config)
    login.start(viewId, messenger, host)
    return login
  }
}

private final class SiteLoginView: WKWebView, FlutterPlatformView {
  private var loginHost = ""
  private var bridge: FlutterMethodChannel?
  private var locationObserver: NSKeyValueObservation?
  private var loadingObserver: NSKeyValueObservation?

  private var location: [String: Any] {
    let host = url?.scheme == "https" ? url?.host : nil
    return ["host": host ?? "", "ready": canImport]
  }

  private func notifyLocation() {
    bridge?.invokeMethod("location", arguments: location)
  }
  func view() -> UIView { self }
  private var canImport: Bool {
    guard !isLoading, !configuration.websiteDataStore.isPersistent,
          let page = url, page.scheme == "https", page.host == loginHost,
          page.port == nil || page.port == 443 else { return false }
    return true
  }

  private func accepts(_ cookie: HTTPCookie) -> Bool {
    switch loginHost {
    case "claude.ai": return ["sessionKey", "lastActiveOrg"].contains(cookie.name)
    case "gemini.google.com": return ["__Secure-1PSID", "__Secure-1PSIDTS"].contains(cookie.name)
    case "grok.com": return ["sso", "sso-rw"].contains(cookie.name)
    case "arena.ai": return cookie.name == "arena-auth-prod-v1"
    case "www.poe.com": return cookie.name == "p-b"
    case "www.perplexity.ai":
      let name = "__Secure-next-auth.session-token"
      return cookie.name == name || cookie.name.hasPrefix(name + ".")
    case "zenmux.ai": return cookie.name == "ctoken"
    case "conol.ai": return cookie.name == "__Secure-better-auth.session_token"
    case "yuanbao.tencent.com": return ["hy_user", "hy_token"].contains(cookie.name)
    case "app.blackbox.ai": return ["__Secure-next-auth.session-token", "next-auth.session-token"].contains(cookie.name)
    case "notrack.ai": return ["uid", "si_usr_id", "si_ses_id"].contains(cookie.name)
    default: return false
    }
  }

  func start(_ id: Int64, _ messenger: FlutterBinaryMessenger, _ host: String) {
    loginHost = host
    let channel = FlutterMethodChannel(name: "stroom/site-login/\(host)/\(id)", binaryMessenger: messenger)
    bridge = channel
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "observe" { result(self?.location); return }
      guard call.method == "import", let login = self, login.canImport else { result(nil); return }
      let page = login.url
      login.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
        guard let current = self, current.canImport, current.url == page else { result(nil); return }
        var fields: [String: String] = [:]
        var deadlines: [String: Int64] = [:]
        var domains = [host, "." + host]
        if host == "app.blackbox.ai" { domains.append(".blackbox.ai") }
        if host.hasPrefix("www.") { domains.append("." + String(host.dropFirst(4))) }
        for cookie in cookies where current.accepts(cookie) {
          guard domains.contains(cookie.domain.lowercased()),
                cookie.path == "/", cookie.isSecure,
                cookie.expiresDate.map({ $0 > Date() }) ?? true,
                fields[cookie.name] == nil else { result(nil); return }
          fields[cookie.name] = cookie.value
          if let expiry = cookie.expiresDate, !cookie.isSessionOnly {
            deadlines[cookie.name] = Int64(expiry.timeIntervalSince1970 * 1000)
          }
        }
        result(["fields": fields, "deadlines": deadlines] as [String: Any])
      }
    }
    locationObserver = observe(\.url) { [weak self] _, _ in self?.notifyLocation() }
    loadingObserver = observe(\.isLoading) { [weak self] _, _ in self?.notifyLocation() }
    let path = host == "claude.ai" ? "/login" : "/"
    load(URLRequest(url: URL(string: "https://" + host + path)!))
  }

  deinit { bridge?.setMethodCallHandler(nil) }
}
