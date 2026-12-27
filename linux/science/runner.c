// Private Linux worker. Only the installed bundle supplies code and TeX files.
// Chat input crosses the QuickJS boundary as a single JSON string per request.
#include <errno.h>
#include <librsvg/rsvg.h>
#include <seccomp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <unistd.h>
#include <zlib.h>

#include "quickjs.h"
#include "wasm_export.h"

static JSContext *ctx;
static JSValue global, memory;
static wasm_module_t module;
static wasm_module_inst_t instance;
static wasm_exec_env_t env;
static uint8_t *pack;
static uint32_t pack_size;

// Fatal failures (including JS errors, which may contain private text) close
// the pipe. The Dart queue discards this process and starts fresh on demand.
static _Noreturn void fail(const char *reason) {
    fprintf(stderr, "Science renderer: %s\n", reason);
    _exit(1);
}

static void restrict_process(void) {
    struct rlimit limit;
    if (getrlimit(RLIMIT_AS, &limit)) fail("cannot read memory limit");
    limit.rlim_cur = MIN(limit.rlim_cur, 1024UL * 1024 * 1024);
    if (setrlimit(RLIMIT_AS, &limit)) fail("cannot limit memory");

    // The JS context has no OS modules or WASI. Also deny networking and
    // launching programs in native dependencies, including font handling.
    scmp_filter_ctx filter = seccomp_init(SCMP_ACT_ALLOW);
    if (!filter ||
        seccomp_rule_add(filter, SCMP_ACT_ERRNO(EPERM), SCMP_SYS(socket), 0) ||
        seccomp_rule_add(filter, SCMP_ACT_ERRNO(EPERM), SCMP_SYS(connect), 0) ||
        seccomp_rule_add(filter, SCMP_ACT_ERRNO(EPERM), SCMP_SYS(execve), 0) ||
        seccomp_rule_add(filter, SCMP_ACT_ERRNO(EPERM), SCMP_SYS(execveat), 0) ||
        seccomp_load(filter))
        fail("cannot restrict worker");
    seccomp_release(filter);
}

static uint8_t *load(const char *name, uint32_t *size) {
    FILE *file = fopen(name, "rb");
    if (!file || fseek(file, 0, SEEK_END)) fail(name);
    long length = ftell(file);
    if (length <= 0 || length > 64000000) fail(name);
    rewind(file);
    uint8_t *data = malloc(length + 1);
    if (!data || fread(data, 1, length, file) != (size_t)length) fail(name);
    fclose(file);
    data[length] = 0;
    *size = length;
    return data;
}

static void release(JSRuntime *rt, void *opaque, void *data) {
    free(data);
}

static JSValue inflate_file(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    uint32_t offset, length, size;
    if (argc != 3 || JS_ToUint32(c, &offset, argv[0]) || JS_ToUint32(c, &length, argv[1])
        || JS_ToUint32(c, &size, argv[2]) || offset > pack_size || length > pack_size - offset
        || size > 2500 * 65536)
        fail("invalid asset");
    uLongf actual = size;
    uint8_t *data = malloc(size + 1);
    if (!data || uncompress(data, &actual, pack + offset, length) != Z_OK || actual != size)
        fail("invalid compressed asset");
    return JS_NewArrayBuffer(c, data, size, release, NULL, false);
}

// The pinned engine restores its sparse snapshot into one fresh fixed-size
// memory per compilation. Warm-up and SMILES jobs never allocate this memory.
static JSValue instance_memory(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    char error[512];
    if (instance) fail("unexpected second instance");
    instance = wasm_runtime_instantiate(module, 512 * 1024, 0, error, sizeof(error));
    if (!instance) fail("cannot instantiate TeX");
    env = wasm_runtime_create_exec_env(instance, 512 * 1024);
    if (!env) fail("cannot create TeX environment");
    wasm_memory_inst_t mem = wasm_runtime_get_memory(instance, 0);
    const uint32_t size = 2500 * 65536;
    if (!mem || wasm_memory_get_cur_page_count(mem) * wasm_memory_get_bytes_per_page(mem) != size)
        fail("unexpected TeX memory");
    memory = JS_NewArrayBuffer(c, wasm_memory_get_base_address(mem), size, NULL, NULL, false);
    if (JS_IsException(memory)) fail("cannot expose TeX memory");
    return JS_DupValue(c, memory);
}

static JSValue invoke(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    if (!instance || argc != 2) fail("invalid TeX call");
    const char *name = JS_ToCString(c, argv[0]);
    if (!name) fail("invalid export");
    wasm_function_inst_t fn = wasm_runtime_lookup_function(instance, name);
    JS_FreeCString(c, name);
    uint32_t arg;
    if (!fn || JS_ToUint32(c, &arg, argv[1])) fail("invalid TeX argument");
    uint32_t count = wasm_func_get_param_count(fn, instance);
    if (count > 1 || wasm_func_get_result_count(fn, instance) > 1 ||
        !wasm_runtime_call_wasm(env, fn, count, &arg))
        fail("TeX call failed");
    return JS_UNDEFINED;
}

// The 19 imports in tex.wasm have only i32 parameters and i32 or void results.
typedef struct { const char *name, *signature; } Import;
static Import imports[] = {
    {"printInteger", "(ii)"}, {"printChar", "(ii)"}, {"printString", "(ii)"},
    {"printNewline", "(i)"}, {"reset", "(ii)i"}, {"getfilesize", "(ii)i"},
    {"inputln", "(iiiiiii)i"}, {"rewrite", "(ii)i"}, {"get", "(iii)"}, {"put", "(iii)"},
    {"eof", "(i)i"}, {"eoln", "(i)i"}, {"erstat", "(i)i"}, {"close", "(i)"},
    {"getCurrentMinutes", "()i"}, {"getCurrentDay", "()i"}, {"getCurrentMonth", "()i"},
    {"getCurrentYear", "()i"}, {"tex_final_end", "()"}
};

static void dispatch(wasm_exec_env_t exec, uint64_t *args) {
    Import *item = wasm_runtime_get_function_attachment(exec);
    JSValue library = JS_GetPropertyStr(ctx, global, "library");
    JSValue callback = JS_GetPropertyStr(ctx, library, item->name);
    JSValue values[7];
    int count = 0;
    while (item->signature[count + 1] == 'i') {
        values[count] = JS_NewInt32(ctx, (int32_t)args[count]);
        count++;
    }
    JSValue value = JS_Call(ctx, callback, library, count, values);
    if (JS_IsException(value)) fail("TeX import failed");
    if (item->signature[count + 2] == 'i') {
        int32_t result;
        if (JS_ToInt32(ctx, &result, value)) fail("TeX import failed");
        args[0] = (uint32_t)result;
    }
    JS_FreeValue(ctx, value);
    JS_FreeValue(ctx, callback);
    JS_FreeValue(ctx, library);
}

// Both callers receive allowlisted SVG without a base URI, so librsvg cannot
// resolve filesystem references. Measure in user units before adding a viewBox.
static RsvgHandle *parse_svg(JSValueConst value) {
    size_t length;
    const char *svg = JS_ToCStringLen(ctx, &length, value);
    if (!svg || length > 8000000) fail("invalid SVG");
    RsvgHandle *handle = rsvg_handle_new_from_data((const guint8 *)svg, length, NULL);
    JS_FreeCString(ctx, svg);
    if (!handle) fail("cannot parse SVG");
    return handle;
}

static JSValue svg_bounds(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    if (argc != 1) fail("missing SVG");
    RsvgHandle *handle = parse_svg(argv[0]);
    RsvgRectangle viewport = {0, 0, 1600, 1600}, ink;
    if (!rsvg_handle_get_geometry_for_layer(handle, NULL, &viewport, &ink, NULL, NULL))
        fail("cannot measure SVG");
    g_object_unref(handle);
    JSValue bounds[] = {JS_NewFloat64(c, ink.x), JS_NewFloat64(c, ink.y),
                        JS_NewFloat64(c, ink.width), JS_NewFloat64(c, ink.height)};
    return JS_NewArrayFrom(c, 4, bounds);
}

static cairo_status_t append_png(void *buffer, const unsigned char *data, unsigned int length) {
    GByteArray *png = buffer;
    if (length > 4500000 - png->len) return CAIRO_STATUS_WRITE_ERROR;
    g_byte_array_append(png, data, length);
    return CAIRO_STATUS_SUCCESS;
}

static JSValue rasterize(JSValueConst svg) {
    RsvgHandle *handle = parse_svg(svg);
    RsvgLength width, height;
    gboolean has_width, has_height;
    rsvg_handle_get_intrinsic_dimensions(handle, &has_width, &width, &has_height, &height,
                                         NULL, NULL);
    if (!has_width || !has_height || width.unit != RSVG_UNIT_PX || height.unit != RSVG_UNIT_PX ||
        !(width.length >= 1 && width.length <= 1600 && height.length >= 1 && height.length <= 1600))
        fail("invalid SVG dimensions");
    RsvgRectangle viewport = {0, 0, width.length, height.length};
    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32,
                                                         width.length, height.length);
    cairo_t *cr = cairo_create(surface);
    if (!rsvg_handle_render_document(handle, cr, &viewport, NULL) || cairo_status(cr))
        fail("cannot rasterize SVG");
    cairo_destroy(cr);
    g_object_unref(handle);
    GByteArray *png = g_byte_array_new();
    if (cairo_surface_write_to_png_stream(surface, append_png, png)) fail("cannot encode PNG");
    cairo_surface_destroy(surface);
    gchar *encoded = g_base64_encode(png->data, png->len);
    g_byte_array_unref(png);
    JSValue result = JS_NewString(ctx, encoded);
    g_free(encoded);
    return result;
}

static void respond(JSRuntime *runtime, JSValueConst render, const char *line) {
    JSValue input = JS_NewString(ctx, line);
    JSValue promise = JS_Call(ctx, render, JS_UNDEFINED, 1, &input);
    if (JS_IsException(promise)) fail("render failed");
    JSContext *active;
    int rc;
    while ((rc = JS_ExecutePendingJob(runtime, &active)) > 0) {}
    if (rc < 0 || JS_PromiseState(ctx, promise) != JS_PROMISE_FULFILLED)
        fail("render failed");
    JSValue value = JS_PromiseResult(ctx, promise);
    JS_FreeValue(ctx, promise);
    JS_FreeValue(ctx, input);
    if (instance) {
        JS_DetachArrayBuffer(ctx, memory);
        JS_FreeValue(ctx, memory);
        wasm_runtime_destroy_exec_env(env);
        wasm_runtime_deinstantiate(instance);
        instance = NULL;
    }
    if (JS_IsObject(value)) {
        JSValue svg = JS_GetPropertyStr(ctx, value, "svg");
        if (JS_IsString(svg) && JS_SetPropertyStr(ctx, value, "png", rasterize(svg)) < 0)
            fail("cannot attach PNG");
        JS_FreeValue(ctx, svg);
    }
    JSValue json = JS_JSONStringify(ctx, value, JS_UNDEFINED, JS_UNDEFINED);
    if (!JS_IsString(json)) fail("invalid result");
    const char *output = JS_ToCString(ctx, json);
    if (!output || puts(output) < 0 || fflush(stdout)) fail("cannot write response");
    JS_FreeCString(ctx, output);
    JS_FreeValue(ctx, json);
    JS_FreeValue(ctx, value);
}

int main(void) {
    alarm(18);
    restrict_process();
    gchar *executable = g_file_read_link("/proc/self/exe", NULL);
    if (!executable) fail("missing executable");
    gchar *directory = g_path_get_dirname(executable);
    if (chdir(directory) || chdir("science")) fail("missing assets");
    g_free(directory);
    g_free(executable);
    char error[512];
    if (!wasm_runtime_init()) fail("cannot initialize WAMR");
    wasm_runtime_set_log_level(WASM_LOG_LEVEL_FATAL);
    const int count = sizeof(imports) / sizeof(Import);
    static NativeSymbol symbols[sizeof(imports) / sizeof(Import)];
    for (int i = 0; i < count; i++) {
        symbols[i].symbol = imports[i].name;
        symbols[i].signature = imports[i].signature;
        symbols[i].func_ptr = dispatch;
        symbols[i].attachment = &imports[i];
    }
    if (!wasm_runtime_register_natives_raw("library", symbols, count)) fail("cannot bind imports");
    uint32_t size;
    uint8_t *bytes = load("tex.aot", &size);
    module = wasm_runtime_load(bytes, size, error, sizeof(error));
    if (!module) fail("cannot load TeX");
    pack = load("files.bin", &pack_size);
    JSRuntime *runtime = JS_NewRuntime();
    if (!runtime) fail("cannot start QuickJS");
    JS_SetMemoryLimit(runtime, 128 * 1024 * 1024);
    ctx = JS_NewContext(runtime);
    if (!ctx) fail("cannot initialize QuickJS");
    global = JS_GetGlobalObject(ctx);
    JS_SetPropertyStr(ctx, global, "inflateFile", JS_NewCFunction(ctx, inflate_file, "inflateFile", 3));
    JS_SetPropertyStr(ctx, global, "invoke", JS_NewCFunction(ctx, invoke, "invoke", 2));
    JS_SetPropertyStr(ctx, global, "instanceMemory", JS_NewCFunction(ctx, instance_memory, "instanceMemory", 0));
    JS_SetPropertyStr(ctx, global, "svgBounds", JS_NewCFunction(ctx, svg_bounds, "svgBounds", 1));
    uint8_t *script = load("worker.js", &size);
    JSValue loaded = JS_Eval(ctx, (char *)script, size, "worker.js", JS_EVAL_TYPE_GLOBAL);
    if (JS_IsException(loaded)) fail("cannot load worker");
    JS_FreeValue(ctx, loaded);
    free(script);
    JSValue render = JS_GetPropertyStr(ctx, global, "render");
    alarm(0);
    char line[65536];
    while (fgets(line, sizeof(line), stdin)) {
        if (!strchr(line, '\n')) fail("invalid request length");
        alarm(18);
        respond(runtime, render, line);
        alarm(0);
    }
    JS_FreeValue(ctx, render);
    JS_FreeValue(ctx, global);
    JS_FreeContext(ctx);
    JS_FreeRuntime(runtime);
    wasm_runtime_unload(module);
    wasm_runtime_destroy();
    free(pack);
    free(bytes);
    return 0;
}
