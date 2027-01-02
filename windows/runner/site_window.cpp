#include "site_window.h"

#include <WebView2.h>
#include <wrl.h>
#include <algorithm>
#include <cmath>
#include <string>
#include "../../desktop/site_session.h"

namespace {
using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using Reply = std::unique_ptr<flutter::MethodResult<Value>>;

std::string Argument(const Map& args, const char* key) {
  auto it = args.find(Value(key));
  if (it == args.end()) return {};
  auto* value = std::get_if<std::string>(&it->second);
  return value ? *value : std::string();
}

std::wstring Wide(const std::string& text) {
  int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.c_str(), -1, nullptr, 0);
  if (size <= 1) return {};
  std::wstring result(size, 0);
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.c_str(), -1, result.data(), size);
  result.pop_back();
  return result;
}

struct Text {
  LPWSTR value = nullptr;
  ~Text() { CoTaskMemFree(value); }
  std::string ascii() const {
    std::string out;
    if (value) for (auto p = value; *p; ++p) {
      if (*p > 127 || out.size() >= 8192) return {};
      out.push_back(static_cast<char>(*p));
    }
    return out;
  }
};

Value Draft(const std::string& host, ICoreWebView2CookieList* cookies) {
  Map fields, deadlines;
  UINT count = 0;
  if (!cookies || FAILED(cookies->get_Count(&count))) return {};
  for (UINT index = 0; index < count; ++index) {
    ComPtr<ICoreWebView2Cookie> cookie;
    Text name, domain, path, value;
    if (FAILED(cookies->GetValueAtIndex(index, &cookie)) || !cookie ||
        FAILED(cookie->get_Name(&name.value))) return {};
    const auto key = name.ascii();
    if (!stroom::SiteField(host, key)) continue;
    BOOL secure = FALSE, session = FALSE;
    if (FAILED(cookie->get_IsSecure(&secure)) || !secure ||
        FAILED(cookie->get_Domain(&domain.value)) || !stroom::SiteDomain(host, domain.ascii()) ||
        FAILED(cookie->get_Path(&path.value)) || path.ascii() != "/" ||
        FAILED(cookie->get_IsSession(&session)) || fields.count(Value(key)) ||
        FAILED(cookie->get_Value(&value.value)) || value.ascii().empty()) return {};
    fields.emplace(Value(key), Value(value.ascii()));
    if (!session) {
      double expiry = 0;
      if (FAILED(cookie->get_Expires(&expiry)) || !std::isfinite(expiry) ||
          expiry <= 0 || expiry > 253402300800.0) return {};
      deadlines.emplace(Value(key), Value(static_cast<int64_t>(expiry * 1000)));
    }
  }
  if (fields.empty()) return {};
  return Value(Map{{Value("fields"), Value(fields)}, {Value("deadlines"), Value(deadlines)}});
}

struct Login : std::enable_shared_from_this<Login> {
  HWND window = nullptr, button = nullptr, owner = nullptr;
  std::string host;
  std::wstring root, target;
  Map seeds;
  bool refresh = false;
  Reply reply;
  ComPtr<ICoreWebView2Controller> controller;
  ComPtr<ICoreWebView2> view;
  bool ready = false, busy = false, failed = false;
  unsigned generation = 0;
  UINT64 navigation = 0;
  Value draft;

  void Layout() {
    RECT bounds{};
    GetClientRect(window, &bounds);
    const int footer = MulDiv(48, static_cast<int>(GetDpiForWindow(window)), 96);
    bounds.bottom = (std::max)(0L, bounds.bottom - footer);
    MoveWindow(button, 0, bounds.bottom, bounds.right, footer, TRUE);
    if (controller) controller->put_Bounds(bounds);
  }

  void Fail() {
    failed = true;
    if (window) PostMessage(window, WM_CLOSE, 0, 0);
  }

  bool AtSite() {
    Text source;
    return window && view && SUCCEEDED(view->get_Source(&source.value)) && source.value &&
           (refresh ? target == source.value : std::wstring(source.value).find(root) == 0);
  }

  void Confirm() {
    if (!ready || busy || !AtSite()) return;
    ComPtr<ICoreWebView2_2> api;
    ComPtr<ICoreWebView2CookieManager> manager;
    if (FAILED(view.As(&api)) || FAILED(api->get_CookieManager(&manager))) return Fail();
    busy = true;
    EnableWindow(button, FALSE);
    auto callback = Callback<ICoreWebView2GetCookiesCompletedHandler>(
        [self = shared_from_this(), revision = generation](HRESULT status, ICoreWebView2CookieList* list) {
          if (!self->window) return S_OK;
          self->busy = false;
          if (SUCCEEDED(status) && self->ready && self->generation == revision && self->AtSite()) {
            self->draft = Draft(self->host, list);
            if (!self->draft.IsNull()) {
              PostMessage(self->window, WM_APP + 1, revision, 0);
              return S_OK;
            }
          }
          EnableWindow(self->button, self->ready);
          return S_OK;
        });
    if (FAILED(manager->GetCookies(root.c_str(), callback.Get()))) Fail();
  }

  void Start(const std::wstring& folder) {
    auto callback = Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
        [self = shared_from_this()](HRESULT status, ICoreWebView2Environment* env) {
          if (!self->window) return S_OK;
          ComPtr<ICoreWebView2Environment10> api;
          ComPtr<ICoreWebView2ControllerOptions> options;
          if (FAILED(status) || !env || FAILED(env->QueryInterface(IID_PPV_ARGS(&api))) ||
              FAILED(api->CreateCoreWebView2ControllerOptions(&options)) ||
              FAILED(options->put_IsInPrivateModeEnabled(TRUE))) {
            self->Fail();
            return S_OK;
          }
          auto created = Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
              [self](HRESULT hr, ICoreWebView2Controller* instance) {
                if (!self->window) {
                  if (instance) instance->Close();
                } else if (FAILED(hr) || !instance) {
                  self->Fail();
                } else {
                  self->Attach(instance);
                }
                return S_OK;
              });
          if (FAILED(api->CreateCoreWebView2ControllerWithOptions(
                  self->window, options.Get(), created.Get()))) self->Fail();
          return S_OK;
        });
    if (FAILED(CreateCoreWebView2EnvironmentWithOptions(nullptr, folder.c_str(), nullptr,
                                                      callback.Get()))) Fail();
  }

  void Attach(ICoreWebView2Controller* instance) {
    controller = instance;
    if (FAILED(controller->get_CoreWebView2(&view))) return Fail();
    ComPtr<ICoreWebView2_13> api;
    ComPtr<ICoreWebView2Profile> profile;
    BOOL isolated = FALSE;
    if (FAILED(view.As(&api)) || FAILED(api->get_Profile(&profile)) ||
        FAILED(profile->get_IsInPrivateModeEnabled(&isolated)) || !isolated) return Fail();
    Layout();
    auto weak = weak_from_this();
    EventRegistrationToken token{};
    auto starting = Callback<ICoreWebView2NavigationStartingEventHandler>(
        [weak](ICoreWebView2*, ICoreWebView2NavigationStartingEventArgs* args) {
          auto self = weak.lock();
          if (!self || !self->window) return args->put_Cancel(TRUE);
          self->generation++;
          self->navigation = 0;
          self->ready = false;
          EnableWindow(self->button, FALSE);
          Text uri;
          if (FAILED(args->get_NavigationId(&self->navigation)) ||
              FAILED(args->get_Uri(&uri.value)) || !uri.value ||
              std::wstring(uri.value).find(L"https://") != 0) return args->put_Cancel(TRUE);
          std::wstring address(uri.value);
          if (self->refresh && address != self->target) {
            self->Fail();
            return args->put_Cancel(TRUE);
          }
          auto authority = address.substr(8, address.find_first_of(L"/?#", 8) - 8);
          if (authority.find(L'@') != std::wstring::npos) return args->put_Cancel(TRUE);
          SetWindowTextW(self->window, authority.c_str());
          return S_OK;
        });
    auto finished = Callback<ICoreWebView2NavigationCompletedEventHandler>(
        [weak](ICoreWebView2*, ICoreWebView2NavigationCompletedEventArgs* args) {
          auto self = weak.lock();
          if (!self || !self->window) return S_OK;
          UINT64 id = 0;
          if (FAILED(args->get_NavigationId(&id)) || id != self->navigation) return S_OK;
          BOOL success = FALSE;
          self->ready = SUCCEEDED(args->get_IsSuccess(&success)) && success && self->AtSite();
          if (self->refresh) {
            ComPtr<ICoreWebView2NavigationCompletedEventArgs2> info;
            int status = 0;
            if (!self->ready || FAILED(args->QueryInterface(IID_PPV_ARGS(&info))) ||
                FAILED(info->get_HttpStatusCode(&status)) || status < 200 || status >= 300) {
              self->Fail();
            } else {
              SetTimer(self->window, 2, 3000, nullptr);
            }
          } else EnableWindow(self->button, self->ready && !self->busy);
          return S_OK;
        });
    auto popup = Callback<ICoreWebView2NewWindowRequestedEventHandler>(
        [](ICoreWebView2*, ICoreWebView2NewWindowRequestedEventArgs* args) {
          return args->put_Handled(TRUE);
        });
    if (FAILED(view->add_NavigationStarting(starting.Get(), &token)) ||
        FAILED(view->add_NavigationCompleted(finished.Get(), &token)) ||
        FAILED(view->add_NewWindowRequested(popup.Get(), &token))) return Fail();
    if (refresh) {
      ComPtr<ICoreWebView2_2> cookies;
      ComPtr<ICoreWebView2CookieManager> manager;
      ComPtr<ICoreWebView2Settings> settings;
      if (FAILED(view.As(&cookies)) || FAILED(cookies->get_CookieManager(&manager)) ||
          FAILED(view->get_Settings(&settings)) || FAILED(settings->put_AreDefaultScriptDialogsEnabled(FALSE))) return Fail();
      for (const auto& item : seeds) {
        auto* key = std::get_if<std::string>(&item.first);
        auto* value = std::get_if<std::string>(&item.second);
        ComPtr<ICoreWebView2Cookie> seed;
        if (!key || !value || !stroom::SiteField(host, *key) ||
            FAILED(manager->CreateCookie(Wide(*key).c_str(), Wide(*value).c_str(), Wide(host).c_str(), L"/", &seed)) ||
            FAILED(seed->put_IsSecure(TRUE)) || FAILED(seed->put_IsHttpOnly(TRUE)) ||
            FAILED(manager->AddOrUpdateCookie(seed.Get()))) return Fail();
      }
      seeds.clear();
    }
    if (FAILED(view->Navigate(target.c_str()))) Fail();
  }
};

using Session = std::shared_ptr<Login>;
LRESULT CALLBACK WindowProc(HWND hwnd, UINT message, WPARAM w, LPARAM l) {
  auto* ptr = reinterpret_cast<Session*>(GetWindowLongPtr(hwnd, GWLP_USERDATA));
  if (!ptr) return DefWindowProcW(hwnd, message, w, l);
  auto login = *ptr;
  switch (message) {
    case WM_TIMER:
      KillTimer(hwnd, w);
      if (w == 1) login->Fail();
      if (w == 2) login->Confirm();
      return 0;
    case WM_SIZE:
      login->Layout();
      return 0;
    case WM_COMMAND:
      if (reinterpret_cast<HWND>(l) == login->button && HIWORD(w) == BN_CLICKED) login->Confirm();
      return 0;
    case WM_CLOSE:
      login->draft = Value();
      DestroyWindow(hwnd);
      return 0;
    case WM_APP + 1:
      if (login->ready && login->generation == w && login->AtSite()) DestroyWindow(hwnd);
      else login->draft = Value();
      return 0;
    case WM_DESTROY:
      SetWindowLongPtr(hwnd, GWLP_USERDATA, 0);
      delete ptr;
      login->window = nullptr;
      if (login->controller) login->controller->Close();
      login->view.Reset();
      login->controller.Reset();
      if (!login->refresh) EnableWindow(login->owner, TRUE);
      if (login->failed) login->reply->Error("unavailable");
      else login->reply->Success(login->draft);
      login->reply.reset();
      return 0;
  }
  return DefWindowProcW(hwnd, message, w, l);
}
}  // namespace

std::unique_ptr<flutter::MethodChannel<Value>> RegisterSiteWindow(
    flutter::BinaryMessenger* messenger, HWND owner) {
  auto channel = std::make_unique<flutter::MethodChannel<Value>>(
      messenger, "stroom/site-window", &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([owner](const flutter::MethodCall<Value>& call, Reply result) {
    const bool refresh = call.method_name() == "refresh";
    if ((!refresh && call.method_name() != "associate") || !call.arguments()) return result->NotImplemented();
    const auto* args = std::get_if<Map>(call.arguments());
    if (!args || !IsWindowEnabled(owner)) return result->Error("unavailable");
    const auto host = Argument(*args, "host");
    const auto folder = Wide(Argument(*args, "folder"));
    const auto label = Wide(Argument(*args, "label"));
    if (!stroom::SiteFields().count(host) || folder.empty() || (!refresh && label.empty())) {
      return result->Error("invalid");
    }
    WNDCLASSW wc{};
    wc.lpfnWndProc = WindowProc;
    wc.hInstance = GetModuleHandle(nullptr);
    wc.lpszClassName = L"StroomSiteWindow";
    wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
    if (!RegisterClassW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
      return result->Error("unavailable");
    }
    auto login = std::make_shared<Login>();
    login->owner = owner;
    login->host = host;
    login->root = L"https://" + Wide(host) + L"/";
    login->refresh = refresh;
    login->target = login->root;
    if (refresh) {
      auto it = args->find(Value("fields"));
      if (it == args->end()) return result->Error("invalid");
      auto* fields = std::get_if<Map>(&it->second);
      if (!fields || fields->empty()) return result->Error("invalid");
      login->seeds = *fields;
      if (host == "gemini.google.com") login->target += L"app";
    } else if (host == "claude.ai") login->target += L"login";
    HWND hwnd = CreateWindowW(wc.lpszClassName, Wide(host).c_str(), WS_OVERLAPPEDWINDOW,
        CW_USEDEFAULT, CW_USEDEFAULT, 900, 720, owner, nullptr, wc.hInstance, nullptr);
    if (!hwnd) return result->Error("unavailable");
    login->window = hwnd;
    login->reply = std::move(result);
    SetWindowLongPtr(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(new Session(login)));
    login->button = CreateWindowW(L"BUTTON", label.c_str(), WS_VISIBLE | WS_CHILD | WS_DISABLED,
        0, 0, 0, 0, hwnd, nullptr, wc.hInstance, nullptr);
    if (!login->button) return login->Fail();
    if (refresh) {
      if (!SetTimer(hwnd, 1, 14000, nullptr)) return login->Fail();
    } else {
      EnableWindow(owner, FALSE);
      ShowWindow(hwnd, SW_SHOW);
    }
    login->Start(folder);
  });
  return channel;
}
