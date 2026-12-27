// Private child of the Linux runner. Keep the GTK loop and WebKit objects
// off the Flutter UI thread. JSON lines carry data only, never JavaScript.
#include <gio/gunixinputstream.h>
#include <webkit2/webkit2.h>

#include <cstdio>

namespace {
struct Worker {
  WebKitWebView* view;
  GDataInputStream* input;
  bool started = false;
};

void read_job(Worker* worker);

void rendered(GObject* object, GAsyncResult* result, gpointer data) {
  g_autoptr(JSCValue) value = webkit_web_view_call_async_javascript_function_finish(
      WEBKIT_WEB_VIEW(object), result, nullptr);
  g_autofree char* json =
      value && jsc_value_is_string(value) ? jsc_value_to_string(value) : nullptr;
  puts(json ? json : "null");
  fflush(stdout);
  read_job(static_cast<Worker*>(data));
}

void received(GObject* object, GAsyncResult* result, gpointer data) {
  gsize length;
  g_autofree char* line = g_data_input_stream_read_line_finish_utf8(
      G_DATA_INPUT_STREAM(object), result, &length, nullptr);
  if (!line || length > 65536) {
    gtk_main_quit();
    return;
  }
  GVariantDict arguments;
  g_variant_dict_init(&arguments, nullptr);
  g_variant_dict_insert(&arguments, "job", "s", line);
  g_autoptr(GVariant) args = g_variant_ref_sink(g_variant_dict_end(&arguments));
  auto* worker = static_cast<Worker*>(data);
  webkit_web_view_call_async_javascript_function(
      worker->view, "return JSON.stringify(await window.renderScience(JSON.parse(job)));",
      -1, args, nullptr, nullptr, nullptr, rendered, worker);
}

void read_job(Worker* worker) {
  g_data_input_stream_read_line_async(worker->input, G_PRIORITY_DEFAULT, nullptr,
                                      received, worker);
}

void loaded(WebKitWebView*, WebKitLoadEvent event, gpointer data) {
  auto* worker = static_cast<Worker*>(data);
  if (event == WEBKIT_LOAD_FINISHED && !worker->started) {
    worker->started = true;
    read_job(worker);
  }
}
}  // namespace

int main(int argc, char** argv) {
  gtk_init(&argc, &argv);
  g_autofree char* executable = g_file_read_link("/proc/self/exe", nullptr);
  if (!executable) return 1;
  g_autofree char* directory = g_path_get_dirname(executable);
  g_autofree char* page = g_build_filename(
      directory, "..", "data", "flutter_assets", "assets", "vendor", "science",
      "render.html", nullptr);
  if (!g_file_test(page, G_FILE_TEST_IS_REGULAR)) return 1;
  g_autofree char* uri = g_filename_to_uri(page, nullptr, nullptr);
  if (!uri) return 1;

  g_autoptr(WebKitWebContext) context = webkit_web_context_new_ephemeral();
  GtkWidget* window = gtk_offscreen_window_new();
  GtkWidget* child = webkit_web_view_new_with_context(context);
  gtk_container_add(GTK_CONTAINER(window), child);
  gtk_widget_show_all(window);
  g_autoptr(GInputStream) pipe = g_unix_input_stream_new(0, FALSE);
  g_autoptr(GDataInputStream) input = g_data_input_stream_new(pipe);
  Worker worker{WEBKIT_WEB_VIEW(child), input};
  g_signal_connect(child, "load-changed", G_CALLBACK(loaded), &worker);
  g_signal_connect(child, "web-process-terminated",
                   G_CALLBACK(+[](WebKitWebView*, WebKitWebProcessTerminationReason,
                                  gpointer) { gtk_main_quit(); }), nullptr);
  webkit_web_view_load_uri(worker.view, uri);
  gtk_main();
  gtk_widget_destroy(window);
  return 0;
}
