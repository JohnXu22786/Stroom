#include <flutter_linux/flutter_linux.h>
#include <webkit2/webkit2.h>

#include <cstring>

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

void handle(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  const char* method = fl_method_call_get_name(call);
  if (!std::strcmp(method, "supported")) return reply(call, true);
  FlValue* arg = fl_method_call_get_args(call);
  if (std::strcmp(method, "open") || !arg || fl_value_get_type(arg) != FL_VALUE_TYPE_STRING ||
      !permitted(fl_value_get_string(arg))) return reply(call, false);

  auto* window = GTK_WINDOW(gtk_window_new(GTK_WINDOW_TOPLEVEL));
  gtk_window_set_transient_for(window, GTK_WINDOW(data));
  gtk_window_set_destroy_with_parent(window, TRUE);
  gtk_window_set_modal(window, TRUE);
  gtk_window_set_default_size(window, 900, 680);
  g_autoptr(WebKitWebContext) context = webkit_web_context_new_ephemeral();
  auto* view = WEBKIT_WEB_VIEW(webkit_web_view_new_with_context(context));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));
  g_signal_connect(view, "decide-policy", G_CALLBACK(decide), nullptr);
  g_signal_connect_object(view, "notify::uri", G_CALLBACK(update_title), window, G_CONNECT_DEFAULT);
  g_signal_connect_swapped(view, "close", G_CALLBACK(gtk_widget_destroy), window);
  g_signal_connect(window, "destroy", G_CALLBACK(+[](GtkWidget*, gpointer pending) {
    reply(FL_METHOD_CALL(pending), true);
    g_object_unref(pending);
  }), g_object_ref(call));
  webkit_web_view_load_uri(view, fl_value_get_string(arg));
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
