import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    (NSApp.delegate as? AppDelegate)?.registerFlutterViewController(flutterViewController)
    RegisterGeneratedPlugins(registry: flutterViewController)
    let registrar = flutterViewController.registrar(forPlugin: "ClaudeLogin")
    registrar.register(ClaudeLoginFactory(registrar.messenger), withId: "stroom/claude-login")
    ZedKeychainBridge.register(with: flutterViewController)

    super.awakeFromNib()
  }
}

import WebKit

private final class ClaudeLoginFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  init(_ messenger: FlutterBinaryMessenger) { self.messenger = messenger }

  func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    let login = ClaudeLoginView(frame: .zero, configuration: config)
    login.start(viewId, messenger)
    return login
  }
}

private final class ClaudeLoginView: WKWebView {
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

  private var canImport: Bool {
    guard !isLoading, !configuration.websiteDataStore.isPersistent,
          let page = url, page.scheme == "https", page.host == "claude.ai",
          page.port == nil || page.port == 443 else { return false }
    return true
  }

  func start(_ id: Int64, _ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "stroom/claude-login/\(id)", binaryMessenger: messenger)
    bridge = channel
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "observe" { result(self?.location); return }
      guard call.method == "import", let login = self, login.canImport else { result(nil); return }
      let page = login.url
      login.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
        guard let current = self, current.canImport, current.url == page else { result(nil); return }
        var fields: [String: String] = [:]
        for cookie in cookies where ["sessionKey", "lastActiveOrg"].contains(cookie.name) {
          guard ["claude.ai", ".claude.ai"].contains(cookie.domain.lowercased()),
                cookie.path == "/", cookie.isSecure,
                cookie.expiresDate.map({ $0 > Date() }) ?? true,
                fields[cookie.name] == nil else { result(nil); return }
          fields[cookie.name] = cookie.value
        }
        if fields.count == 2 { result(fields) } else { result(nil) }
      }
    }
    locationObserver = observe(\.url) { [weak self] _, _ in self?.notifyLocation() }
    loadingObserver = observe(\.isLoading) { [weak self] _, _ in self?.notifyLocation() }
    load(URLRequest(url: URL(string: "https://claude.ai/login")!))
  }

  deinit { bridge?.setMethodCallHandler(nil) }
}
