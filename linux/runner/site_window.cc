#include <flutter_linux/flutter_linux.h>
#include <webkit2/webkit2.h>

#include <cstring>
#include <memory>
#include "../../desktop/site_session.h"

namespace {
// Mirrors _websiteLogin. No arbitrary endpoints or secrets in startup URLs.
constexpr const char* kSites[] = {
    "https://chat.deepseek.com",
    "https://m365.cloud.microsoft/chat",
    "https://www.kimi.ai",
    "https://copilot.microsoft.com",
    "https://venice.ai",
    "https://uncensored.com",
    "https://agent.adapta.one",
    "https://app.chatplayground.ai",
    "https://prompt.ql.app",
    "https://twinmind.com",
    "https://syntx.ai",
    "https://conol.ai",
    "https://grok.com",
    "https://claude.ai",
    "https://gemini.google.com",
    "https://www.meta.ai",
    "https://www.perplexity.ai",
    "https://app.blackbox.ai",
    "https://arena.ai",
    "https://t3.chat",
    "https://innerai.com",
    "https://yuanbao.tencent.com",
    "https://huggingface.co/chat",
    "https://poe.com",
    "https://v0.dev",
    "https://zenmux.ai",
    "https://www.notion.so/login",
    "https://hyperagent.com",
    "https://notrack.ai",
};

bool permitted(const char* uri) {
  for (const auto* site : kSites) {
    if (!std::strcmp(uri, site)) return true;
  }
  return false;
}

gboolean decide(WebKitWebView*, WebKitPolicyDecision* decision,
                WebKitPolicyDecisionType type, gpointer) {
  if (type == WEBKIT_POLICY_DECISION_TYPE_RESPONSE) return FALSE;
  if (type == WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION) {
    auto* action = webkit_navigation_policy_decision_get_navigation_action(
        WEBKIT_NAVIGATION_POLICY_DECISION(decision));
    auto* request = webkit_navigation_action_get_request(action);
    if (g_str_has_prefix(webkit_uri_request_get_uri(request), "https://")) return FALSE;
  }
  webkit_policy_decision_ignore(decision);
  return TRUE;
}

void update_title(WebKitWebView* view, GParamSpec*, gpointer window) {
  const char* uri = webkit_web_view_get_uri(view);
  g_autoptr(GUri) parsed = uri ? g_uri_parse(uri, G_URI_FLAGS_NONE, nullptr) : nullptr;
  const char* host = parsed ? g_uri_get_host(parsed) : nullptr;
  gtk_window_set_title(GTK_WINDOW(window), host ? host : "Stroom");
}

void reply(FlMethodCall* call, bool success) {
  g_autoptr(FlValue) result = fl_value_new_bool(success);
  fl_method_call_respond_success(call, result, nullptr);
}

struct Login {
  GtkWindow* window;
  WebKitWebView* view;
  GtkWidget* button;
  std::string host;
  int generation = 0;
  std::string target;
  size_t remaining = 0;
  bool busy = false;
  bool failed = false;
  FlValue* draft = nullptr;
  ~Login() { if (draft) fl_value_unref(draft); }

  bool ready() const {
    if (!window || failed || webkit_web_view_is_loading(view)) return false;
    const char* url = webkit_web_view_get_uri(view);
    if (!target.empty() && (!url || target != url)) return false;
    g_autoptr(GUri) parsed = url ? g_uri_parse(url, G_URI_FLAGS_NONE, nullptr) : nullptr;
    return parsed && !g_uri_get_userinfo(parsed) && g_uri_get_host(parsed) &&
           host == g_uri_get_host(parsed) && !g_strcmp0(g_uri_get_scheme(parsed), "https") &&
           (g_uri_get_port(parsed) == -1 || g_uri_get_port(parsed) == 443);
  }
};

FlValue* draft_for(const std::string& host, GList* cookies) {
  g_autoptr(FlValue) fields = fl_value_new_map();
  g_autoptr(FlValue) deadlines = fl_value_new_map();
  for (auto* node = cookies; node; node = node->next) {
    auto* cookie = static_cast<SoupCookie*>(node->data);
    const char* name = soup_cookie_get_name(cookie);
    if (!stroom::SiteField(host, name)) continue;
    auto* domain = soup_cookie_get_domain(cookie);
    auto* value = soup_cookie_get_value(cookie);
    if (!domain || !value || !stroom::SiteDomain(host, domain) ||
        !soup_cookie_get_secure(cookie) || g_strcmp0(soup_cookie_get_path(cookie), "/") ||
        fl_value_lookup_string(fields, name) || !g_utf8_validate(value, -1, nullptr)) return nullptr;
    fl_value_set_string_take(fields, name, fl_value_new_string(value));
    auto* end = soup_cookie_get_expires(cookie);
    if (end) fl_value_set_string_take(deadlines, name,
        fl_value_new_int(g_date_time_to_unix(end) * 1000));
  }
  if (!fl_value_get_length(fields)) return nullptr;
  auto* draft = fl_value_new_map();
  fl_value_set_string(draft, "fields", fields);
  fl_value_set_string(draft, "deadlines", deadlines);
  return draft;
}

using Request = std::pair<std::shared_ptr<Login>, int>;
void received(GObject* source, GAsyncResult* result, gpointer data) {
  std::unique_ptr<Request> request(static_cast<Request*>(data));
  auto login = request->first;
  auto* list = webkit_cookie_manager_get_cookies_finish(WEBKIT_COOKIE_MANAGER(source), result, nullptr);
  if (login->ready() && login->generation == request->second) {
    login->draft = draft_for(login->host, list);
  }
  g_list_free_full(list, +[](gpointer value) { soup_cookie_free(static_cast<SoupCookie*>(value)); });
  if (!login->window) return;
  login->busy = false;
  if (login->draft || !login->target.empty()) gtk_widget_destroy(GTK_WIDGET(login->window));
  else gtk_widget_set_sensitive(login->button, login->ready());
}

void confirm(GtkButton*, gpointer data) {
  auto login = *static_cast<std::shared_ptr<Login>*>(data);
  if (!login->ready() || login->busy) return;
  login->busy = true;
  gtk_widget_set_sensitive(login->button, FALSE);
  auto* context = webkit_web_view_get_context(login->view);
  webkit_cookie_manager_get_cookies(webkit_web_context_get_cookie_manager(context),
      ("https://" + login->host + "/").c_str(), nullptr, received,
      new Request(login, login->generation));
}

using Session = std::shared_ptr<Login>;
void seeded(GObject* source, GAsyncResult* result, gpointer data) {
  std::unique_ptr<Session> holder(static_cast<Session*>(data));
  auto login = *holder;
  bool ok = webkit_cookie_manager_add_cookie_finish(WEBKIT_COOKIE_MANAGER(source), result, nullptr);
  if (!login->window) return;
  if (!ok) gtk_widget_destroy(GTK_WIDGET(login->window));
  else if (--login->remaining == 0) webkit_web_view_load_uri(login->view, login->target.c_str());
}

void schedule(Session login, guint delay) {
  g_timeout_add_full(G_PRIORITY_DEFAULT, delay, +[](gpointer data) -> gboolean {
    auto* pending = static_cast<Request*>(data);
    auto session = pending->first;
    if (session->window) {
      if (pending->second < 0) gtk_widget_destroy(GTK_WIDGET(session->window));
      else if (pending->second == session->generation) confirm(nullptr, &session);
    }
    return G_SOURCE_REMOVE;
  }, new Request(login, delay == 3000 ? login->generation : -1),
  +[](gpointer p) { delete static_cast<Request*>(p); });
}

void handle(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  const char* method = fl_method_call_get_name(call);
  if (!std::strcmp(method, "supported")) return reply(call, true);
  FlValue* arg = fl_method_call_get_args(call);
  bool refresh = !std::strcmp(method, "refresh");
  bool importing = refresh || !std::strcmp(method, "associate");
  FlValue* seeds = nullptr;
  if (!arg) return reply(call, false);
  std::string host, url;
  const char* label = nullptr;
  if (importing && fl_value_get_type(arg) == FL_VALUE_TYPE_MAP) {
    auto* site = fl_value_lookup_string(arg, "host");
    auto* action = refresh ? site : fl_value_lookup_string(arg, "label");
    if (refresh) {
      seeds = fl_value_lookup_string(arg, "fields");
      if (!seeds || fl_value_get_type(seeds) != FL_VALUE_TYPE_MAP || !fl_value_get_length(seeds))
        return reply(call, false);
    }
    if (!site || !action || fl_value_get_type(site) != FL_VALUE_TYPE_STRING ||
        fl_value_get_type(action) != FL_VALUE_TYPE_STRING) return reply(call, false);
    host = fl_value_get_string(site);
    if (!stroom::SiteFields().count(host)) return reply(call, false);
    label = fl_value_get_string(action);
    url = "https://" + host + (host == "claude.ai" ? "/login" : "/");
  } else if (!std::strcmp(method, "open") && fl_value_get_type(arg) == FL_VALUE_TYPE_STRING &&
             permitted(fl_value_get_string(arg))) {
    url = fl_value_get_string(arg);
  } else return reply(call, false);

  auto* window = GTK_WINDOW(gtk_window_new(GTK_WINDOW_TOPLEVEL));
  gtk_window_set_transient_for(window, GTK_WINDOW(data));
  gtk_window_set_destroy_with_parent(window, TRUE);
  gtk_window_set_modal(window, !refresh);
  gtk_window_set_default_size(window, 900, 680);
  g_autoptr(WebKitWebContext) context = webkit_web_context_new_ephemeral();
  auto* view = WEBKIT_WEB_VIEW(webkit_web_view_new_with_context(context));
  auto* box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
  gtk_container_add(GTK_CONTAINER(window), box);
  gtk_box_pack_start(GTK_BOX(box), GTK_WIDGET(view), TRUE, TRUE, 0);
  auto login = std::make_shared<Login>();
  login->window = window;
  login->view = view;
  login->host = host;
  if (refresh) {
    login->target = "https://" + host + (host == "gemini.google.com" ? "/app" : "/");
    login->remaining = fl_value_get_length(seeds);
  }
  auto* state = new std::shared_ptr<Login>(login);
  g_object_set_data_full(G_OBJECT(window), "login", state, +[](gpointer p) {
    delete static_cast<std::shared_ptr<Login>*>(p);
  });
  if (importing) {
    login->button = gtk_button_new_with_label(label);
    gtk_widget_set_sensitive(login->button, FALSE);
    gtk_box_pack_end(GTK_BOX(box), login->button, FALSE, FALSE, 6);
    g_signal_connect(login->button, "clicked", G_CALLBACK(confirm), state);
    g_signal_connect_object(view, "load-failed", G_CALLBACK(+[](WebKitWebView*, WebKitLoadEvent,
        const gchar*, GError*, gpointer p) -> gboolean {
      auto login = *static_cast<std::shared_ptr<Login>*>(g_object_get_data(G_OBJECT(p), "login"));
      login->failed = true;
      return FALSE;
    }), window, G_CONNECT_DEFAULT);
    g_signal_connect_object(view, "load-changed", G_CALLBACK(+[](WebKitWebView*, WebKitLoadEvent event, gpointer p) {
      auto login = *static_cast<std::shared_ptr<Login>*>(g_object_get_data(G_OBJECT(p), "login"));
      if (event == WEBKIT_LOAD_STARTED) login->failed = false;
      login->generation++;
      if (event == WEBKIT_LOAD_FINISHED && !login->target.empty() && login->ready()) {
        auto* resource = webkit_web_view_get_main_resource(login->view);
        auto* response = resource ? webkit_web_resource_get_response(resource) : nullptr;
        auto status = response ? webkit_uri_response_get_status_code(response) : 0;
        if (status >= 200 && status < 300) schedule(login, 3000);
      }
      if (login->window) gtk_widget_set_sensitive(login->button, !login->busy && login->ready());
    }), window, G_CONNECT_DEFAULT);
  }
  g_signal_connect(view, "decide-policy", G_CALLBACK(decide), nullptr);
  g_signal_connect_object(view, "notify::uri", G_CALLBACK(update_title), window, G_CONNECT_DEFAULT);
  g_signal_connect_swapped(view, "close", G_CALLBACK(gtk_widget_destroy), window);
  g_signal_connect(window, "destroy", G_CALLBACK(+[](GtkWidget* widget, gpointer pending) {
    auto* state = static_cast<std::shared_ptr<Login>*>(g_object_get_data(G_OBJECT(widget), "login"));
    auto login = *state;
    if (!login->window) return;
    login->window = nullptr;
    if (login->host.empty()) reply(FL_METHOD_CALL(pending), true);
    else fl_method_call_respond_success(FL_METHOD_CALL(pending), login->draft, nullptr);
    g_object_unref(pending);
  }), g_object_ref(call));
  if (refresh) {
    g_signal_connect_data(view, "decide-policy", G_CALLBACK(+[](WebKitWebView*, WebKitPolicyDecision* decision,
        WebKitPolicyDecisionType type, gpointer p) -> gboolean {
      if (type != WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION) return FALSE;
      auto* action = webkit_navigation_policy_decision_get_navigation_action(
          WEBKIT_NAVIGATION_POLICY_DECISION(decision));
      auto* request = webkit_navigation_action_get_request(action);
      if (!g_strcmp0(webkit_uri_request_get_uri(request), static_cast<const char*>(p)) &&
          !g_strcmp0(webkit_uri_request_get_http_method(request), "GET")) return FALSE;
      webkit_policy_decision_ignore(decision);
      return TRUE;
    }), g_strdup(login->target.c_str()), +[](gpointer p, GClosure*) { g_free(p); }, G_CONNECT_DEFAULT);
    schedule(login, 14000);
    auto* manager = webkit_web_context_get_cookie_manager(context);
    for (size_t i = 0; i < fl_value_get_length(seeds); ++i) {
      auto* key = fl_value_get_map_key(seeds, i);
      auto* value = fl_value_get_map_value(seeds, i);
      if (fl_value_get_type(key) != FL_VALUE_TYPE_STRING || fl_value_get_type(value) != FL_VALUE_TYPE_STRING ||
          !stroom::SiteField(host, fl_value_get_string(key))) return gtk_widget_destroy(GTK_WIDGET(window));
      auto* seed = soup_cookie_new(fl_value_get_string(key), fl_value_get_string(value), host.c_str(), "/", -1);
      if (!seed) return gtk_widget_destroy(GTK_WIDGET(window));
      soup_cookie_set_secure(seed, TRUE);
      soup_cookie_set_http_only(seed, TRUE);
      webkit_cookie_manager_add_cookie(manager, seed, nullptr, seeded, new Session(login));
      soup_cookie_free(seed);
    }
    return;
  }
  webkit_web_view_load_uri(view, url.c_str());
  gtk_widget_show_all(GTK_WIDGET(window));
}
}  // namespace

void register_site_window(FlPluginRegistry* registry, GtkWindow* parent) {
  g_autoptr(FlPluginRegistrar) registrar =
      fl_plugin_registry_get_registrar_for_plugin(registry, "StroomSiteWindow");
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar), "stroom/site-window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, handle, parent, nullptr);
}
