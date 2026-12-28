"""Add actionable allocation diagnostics to the pinned benchmark WAMR tree."""
from pathlib import Path
import sys

loader = Path(sys.argv[1]) / 'core/iwasm/aot/aot_loader.c'
source = loader.read_text()


def replace_once(old, new):
    global source
    if new in source:
        return
    if source.count(old) != 1:
        raise SystemExit(f'Pinned WAMR source no longer matches expected context: {loader}')
    source = source.replace(old, new)


replace_once('''#include "aot_runtime.h"''', '''#include <errno.h>
#include <string.h>

#include "aot_runtime.h"''')
replace_once('''    if (size >= UINT32_MAX || !(mem = wasm_runtime_malloc((uint32)size))) {
        set_error_buf(error_buf, error_buf_size, "allocate memory failed");
        return NULL;
    }''', '''    if (size >= UINT32_MAX) {
        set_error_buf_v(error_buf, error_buf_size,
                        "loader_malloc: size=%llu exceeds 32-bit limit",
                        (unsigned long long)size);
        return NULL;
    }
    if (!(mem = wasm_runtime_malloc((uint32)size))) {
        set_error_buf_v(error_buf, error_buf_size,
                        "loader_malloc: wasm_runtime_malloc size=%u failed",
                        (uint32)size);
        return NULL;
    }''')
replace_once('''    if (!(mem = os_mmap(NULL, size, map_prot, map_flags,
                        os_get_invalid_handle()))) {
        set_error_buf(error_buf, error_buf_size, "allocate memory failed");
        return NULL;
    }''', '''    if (!(mem = os_mmap(NULL, size, map_prot, map_flags,
                        os_get_invalid_handle()))) {
        int mmap_errno = errno;
        set_error_buf_v(error_buf, error_buf_size,
                        "loader_mmap: mmap size=%u prot=0x%x flags=0x%x "
                        "failed errno=%d (%s)", size, map_prot, map_flags,
                        mmap_errno, strerror(mmap_errno));
        return NULL;
    }''')
loader.write_text(source)
