// Single-process benchmark host. Only use with the trusted benchmark bundle.
#ifdef __APPLE__
#include <unistd.h>
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if defined(_WIN32)
#include <windows.h>
#include <psapi.h>
#else
#include <sys/resource.h>
#include <time.h>
#endif
#include "quickjs.h"
#include "wasm_export.h"
#include "zlib.h"

static JSContext *ctx;
static JSValue global, memory;
static wasm_module_inst_t instance;
static wasm_exec_env_t env;
static uint8_t *pack;
static uint32_t pack_size;

static double monotonic_ms(void) {
#if defined(_WIN32)
    LARGE_INTEGER count, frequency;
    QueryPerformanceFrequency(&frequency);
    QueryPerformanceCounter(&count);
    return 1000.0 * (double)count.QuadPart / (double)frequency.QuadPart;
#else
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return 1000.0 * now.tv_sec + now.tv_nsec / 1000000.0;
#endif
}

static void fail(const char *message) {
    const char *detail = message ? message : "Probe failed";
    fprintf(stderr, "%s\n", detail);
    // GitHub exposes annotations through check-runs even when log archives
    // are unavailable to the caller. Keep allocator diagnostics actionable.
    fputs("::error title=TeX renderer failed::", stdout);
    for (const unsigned char *p = (const unsigned char *)detail; *p; p++) {
        if (*p == '%') fputs("%25", stdout);
        else if (*p == '\r') fputs("%0D", stdout);
        else if (*p == '\n') fputs("%0A", stdout);
        else if (*p == ':') fputs("%3A", stdout);
        else if (*p == ',') fputs("%2C", stdout);
        else fputc(*p, stdout);
    }
    fputc('\n', stdout);
    fflush(stdout);
    exit(1);
}

static void js_error(JSValue error) {
    fprintf(stderr, "%s\n", JS_ToCString(ctx, error));
    fail(JS_ToCString(ctx, JS_GetPropertyStr(ctx, error, "stack")));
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
        || JS_ToUint32(c, &size, argv[2]) || offset > pack_size || length > pack_size - offset)
        fail("Invalid asset");
    uLongf actual = size;
    uint8_t *data = malloc(size + 1);
    if (!data || uncompress(data, &actual, pack + offset, length) != Z_OK || actual != size)
        fail("Invalid compressed asset");
    return JS_NewArrayBuffer(c, data, size, release, NULL, false);
}

static JSValue instance_memory(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    wasm_memory_inst_t mem = wasm_runtime_get_memory(instance, 0);
    if (!mem || wasm_memory_get_cur_page_count(mem) * wasm_memory_get_bytes_per_page(mem) != 2500 * 65536) fail("Unexpected TeX memory");
    memory = JS_NewArrayBuffer(c, wasm_memory_get_base_address(mem), 2500 * 65536, NULL, NULL, false);
    return JS_DupValue(c, memory);
}

static JSValue invoke(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    const char *name = JS_ToCString(c, argv[0]);
    wasm_function_inst_t fn = wasm_runtime_lookup_function(instance, name);
    JS_FreeCString(c, name);
    uint32_t arg;
    if (!fn || JS_ToUint32(c, &arg, argv[1])) fail("Missing export or invalid argument");
    uint32_t count = wasm_func_get_param_count(fn, instance);
    if (count > 1) fail("Unexpected TeX export");
    if (!wasm_runtime_call_wasm(env, fn, count, &arg))
        fail(wasm_runtime_get_exception(instance));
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
    if (JS_IsException(value)) js_error(JS_GetException(ctx));
    if (item->signature[count + 2] == 'i') {
        int32_t result;
        if (JS_ToInt32(ctx, &result, value)) js_error(JS_GetException(ctx));
        args[0] = (uint32_t)result;
    }
    JS_FreeValue(ctx, value);
    JS_FreeValue(ctx, callback);
    JS_FreeValue(ctx, library);
}

int main(int argc, char **argv) {
#ifdef __APPLE__
    // simctl spawn does not inherit its caller's working directory.
    if (argc == 3) {
        if (chdir(argv[2]) || !freopen("jobs.txt", "r", stdin)) fail("Simulator fixtures");
        argc--;
    }
#endif
    if (argc != 2) fail("Expected a tex.wasm or tex.aot path");
    char error[512];
    if (!wasm_runtime_init()) fail("Cannot initialize WAMR");
    // WAMR logs loader warnings to stdout, which carries only SVG lines.
    wasm_runtime_set_log_level(WASM_LOG_LEVEL_ERROR);
    const int count = sizeof(imports) / sizeof(Import);
    static NativeSymbol symbols[sizeof(imports) / sizeof(Import)];
    for (int i = 0; i < count; i++) {
        symbols[i].symbol = imports[i].name;
        symbols[i].signature = imports[i].signature;
        symbols[i].func_ptr = dispatch;
        symbols[i].attachment = &imports[i];
    }
    if (!wasm_runtime_register_natives_raw("library", symbols, count)) fail("Cannot bind imports");
    uint32_t size;
    uint8_t *bytes = load(argv[1], &size);
    wasm_module_t module = wasm_runtime_load(bytes, size, error, sizeof(error));
    if (!module) fail(error);
    pack = load("files.bin", &pack_size);
    JSRuntime *runtime = JS_NewRuntime();
    ctx = JS_NewContext(runtime);
    global = JS_GetGlobalObject(ctx);
    JS_SetPropertyStr(ctx, global, "inflateFile", JS_NewCFunction(ctx, inflate_file, "inflateFile", 3));
    JS_SetPropertyStr(ctx, global, "invoke", JS_NewCFunction(ctx, invoke, "invoke", 2));
    JS_SetPropertyStr(ctx, global, "instanceMemory", JS_NewCFunction(ctx, instance_memory, "instanceMemory", 0));
    uint8_t *script = load("worker.js", &size);
    JSValue loaded = JS_Eval(ctx, (char *)script, size, "worker.js", JS_EVAL_TYPE_GLOBAL);
    if (JS_IsException(loaded)) js_error(JS_GetException(ctx));
    JS_FreeValue(ctx, loaded);
    free(script);
    JSValue render = JS_GetPropertyStr(ctx, global, "render");
    char line[65536];
    while (fgets(line, sizeof(line), stdin)) {
        double started = monotonic_ms();
        instance = wasm_runtime_instantiate(module, 512 * 1024, 0, error, sizeof(error));
        if (!instance) fail(error);
        env = wasm_runtime_create_exec_env(instance, 512 * 1024);
        if (!env) fail("Cannot create execution environment");
        JSValue input = JS_NewString(ctx, line);
        JSValue promise = JS_Call(ctx, render, JS_UNDEFINED, 1, &input);
        if (JS_IsException(promise)) js_error(JS_GetException(ctx));
        JSContext *active;
        int rc;
        while ((rc = JS_ExecutePendingJob(runtime, &active)) > 0) {}
        if (rc < 0) js_error(JS_GetException(active));
        JSValue value = JS_PromiseResult(ctx, promise);
        if (JS_PromiseState(ctx, promise) != JS_PROMISE_FULFILLED) js_error(value);
        const char *output = JS_ToCString(ctx, value);
        fprintf(stderr, "SCIENCE_NATIVE_RENDER_MS=%.3f\n", monotonic_ms() - started);
        puts(output);
        fflush(stdout);
        JS_FreeCString(ctx, output);
        JS_FreeValue(ctx, value);
        JS_FreeValue(ctx, promise);
        JS_FreeValue(ctx, input);
        JS_DetachArrayBuffer(ctx, memory);
        JS_FreeValue(ctx, memory);
        wasm_runtime_destroy_exec_env(env);
        wasm_runtime_deinstantiate(instance);
    }
    JS_FreeValue(ctx, render);
    JS_FreeValue(ctx, global);
    JS_FreeContext(ctx);
    JS_FreeRuntime(runtime);
    wasm_runtime_unload(module);
    wasm_runtime_destroy();
    free(pack);
    free(bytes);
#if defined(_WIN32)
    PROCESS_MEMORY_COUNTERS counters;
    if (GetProcessMemoryInfo(GetCurrentProcess(), &counters, sizeof(counters)))
        fprintf(stderr, "SCIENCE_NATIVE_MAX_RSS_BYTES=%llu\n",
                (unsigned long long)counters.PeakWorkingSetSize);
#else
    struct rusage usage;
    if (getrusage(RUSAGE_SELF, &usage) == 0) {
        unsigned long long peak = (unsigned long long)usage.ru_maxrss;
#if defined(__APPLE__)
        /* Darwin reports ru_maxrss in bytes; Linux and Android report KiB. */
#else
        peak *= 1024;
#endif
        fprintf(stderr, "SCIENCE_NATIVE_MAX_RSS_BYTES=%llu\n", peak);
    }
#endif
    return 0;
}
