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
    let registrar = flutterViewController.registrar(forPlugin: "SiteLogin")
    for host in ["claude.ai", "gemini.google.com", "grok.com", "arena.ai", "www.poe.com", "www.perplexity.ai", "zenmux.ai",
                 "conol.ai", "yuanbao.tencent.com", "notrack.ai", "app.blackbox.ai"] {
      registrar.register(SiteLoginFactory(registrar.messenger, host: host), withId: "stroom/site-login/\(host)")
    }
    ZedKeychainBridge.register(with: flutterViewController)

    super.awakeFromNib()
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

  func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    let login = SiteLoginView(frame: .zero, configuration: config)
    login.start(viewId, messenger, host)
    return login
  }
}

private final class SiteLoginView: WKWebView {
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
