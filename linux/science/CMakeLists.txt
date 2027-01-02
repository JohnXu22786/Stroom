cmake_minimum_required(VERSION 3.18)
project(stroom_science LANGUAGES C ASM)

if(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND
   CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|amd64|AMD64)$")
  set(science_wamr_target X86_64)
  set(science_aot_target x86_64)
  set(science_aot_cpu x86-64)
elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND
       CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64|AARCH64)$")
  set(science_wamr_target AARCH64)
  set(science_aot_target aarch64)
  set(science_aot_cpu generic)
else()
  message(FATAL_ERROR "The offline science worker supports Linux x64 and AArch64 builds")
endif()

find_package(Python3 REQUIRED COMPONENTS Interpreter)
find_package(PkgConfig REQUIRED)
pkg_check_modules(SCIENCE REQUIRED IMPORTED_TARGET librsvg-2.0>=2.46 libseccomp zlib)

# Fetch sources without configuring their standalone apps, tests or install rules.
include(FetchContent)
if(POLICY CMP0135)
  cmake_policy(SET CMP0135 NEW)
endif()
FetchContent_Declare(science_qjs
  URL https://codeload.github.com/quickjs-ng/quickjs/tar.gz/6a9fe9af5ca0bf7c49ae697edef44864272317d1
  URL_HASH SHA256=f82ba729c0e6c6ce51eba7c4559f7f5c38f92d15f9e089bf7b423f4f8947ebe5
  SOURCE_SUBDIR skip)
FetchContent_Declare(science_wamr
  URL https://codeload.github.com/bytecodealliance/wasm-micro-runtime/tar.gz/8c18e3f68b16c4bcaf05996b2636f6ed2b4cf629
  URL_HASH SHA256=f147191ad3d47c575d25e3c92d841a70911b005c5e73868f7f91872b35366006
  SOURCE_SUBDIR skip)
set(SCIENCE_WAMRC "" CACHE FILEPATH
  "Host-native wamrc executable (required when the build host is not x86_64)")
if(NOT SCIENCE_WAMRC)
  if(NOT CMAKE_HOST_SYSTEM_PROCESSOR MATCHES "^(x86_64|amd64|AMD64)$")
    message(FATAL_ERROR
      "Set SCIENCE_WAMRC to a host-native WAMR 2.4.4 compiler on non-x86_64 build hosts")
  endif()
  FetchContent_Declare(science_wamrc
    URL https://github.com/bytecodealliance/wasm-micro-runtime/releases/download/WAMR-2.4.4/wamrc-2.4.4-x86_64-ubuntu-22.04.tar.gz
    URL_HASH SHA256=71cb2a47ec5df45e9221511ddbf6f3cfb5bcee530b3889cae5d5c3a6526056e8)
  FetchContent_MakeAvailable(science_qjs science_wamr science_wamrc)
  set(wamrc "${science_wamrc_SOURCE_DIR}/wamrc")
else()
  FetchContent_MakeAvailable(science_qjs science_wamr)
  set(wamrc "${SCIENCE_WAMRC}")
endif()

set(CMAKE_POLICY_DEFAULT_CMP0077 NEW)
set(BUILD_SHARED_LIBS OFF)
add_subdirectory("${science_qjs_SOURCE_DIR}" quickjs EXCLUDE_FROM_ALL)
# quickjs-ng enables -Werror; newer Clang releases warn about a qualifier cast
# in its vendored source. Keep third-party warnings non-fatal for the host toolchain.
if(NOT MSVC AND TARGET qjs)
  target_compile_options(qjs PRIVATE -Wno-error)
endif()
set(WAMR_ROOT_DIR "${science_wamr_SOURCE_DIR}")
set(WAMR_BUILD_PLATFORM linux)
set(WAMR_BUILD_TARGET "${science_wamr_target}")
set(WAMR_BUILD_INTERP 0)
set(WAMR_BUILD_AOT 1)
set(WAMR_DISABLE_HW_BOUND_CHECK 1)
include("${WAMR_ROOT_DIR}/build-scripts/runtime_lib.cmake")
add_executable(stroom_science runner.c ${WAMR_RUNTIME_LIB_SOURCE})
target_include_directories(stroom_science PRIVATE "${WAMR_ROOT_DIR}/core/iwasm/include")
target_link_libraries(stroom_science PRIVATE qjs PkgConfig::SCIENCE pthread dl)
target_link_options(stroom_science PRIVATE -Wl,--gc-sections)
set_target_properties(stroom_science PROPERTIES INSTALL_RPATH "")

set(assets "${CMAKE_CURRENT_SOURCE_DIR}/../../assets/vendor/science")
add_custom_command(
  OUTPUT science/worker.js science/files.bin science/tex.wasm
  COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/prepare.py" science
  DEPENDS prepare.py bridge.js smiles.js "${assets}/engine.js" "${assets}/glyphs.js"
          "${assets}/smiles.min.js" "${assets}/render.js"
  VERBATIM)
add_custom_command(
  OUTPUT science/tex.aot
  COMMAND "${wamrc}" --target=${science_aot_target} --cpu=${science_aot_cpu}
          --disable-simd --bounds-checks=1
          -o science/tex.aot science/tex.wasm
  DEPENDS "${wamrc}" science/tex.wasm
  VERBATIM)
add_custom_target(science_assets DEPENDS science/worker.js science/files.bin science/tex.aot)
add_dependencies(stroom_science science_assets)

install(TARGETS stroom_science RUNTIME DESTINATION lib COMPONENT Runtime)
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/science/worker.js"
              "${CMAKE_CURRENT_BINARY_DIR}/science/tex.aot"
              "${CMAKE_CURRENT_BINARY_DIR}/science/files.bin"
              "${WAMR_ROOT_DIR}/ATTRIBUTIONS.md"
              "${CMAKE_CURRENT_SOURCE_DIR}/../../THIRD_PARTY_NOTICES.md"
        DESTINATION lib/science COMPONENT Runtime)
install(FILES "${WAMR_ROOT_DIR}/LICENSE" DESTINATION lib/science
        RENAME WAMR-LICENSE.txt COMPONENT Runtime)
install(FILES "${science_qjs_SOURCE_DIR}/LICENSE" DESTINATION lib/science
        RENAME QuickJS-LICENSE.txt COMPONENT Runtime)
