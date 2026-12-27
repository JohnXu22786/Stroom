cmake_minimum_required(VERSION 3.22.1)
project(stroom_node_mobile)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_library(node SHARED IMPORTED)
set_target_properties(node PROPERTIES
    IMPORTED_LOCATION "${CMAKE_CURRENT_SOURCE_DIR}/../../../build/generated/node-mobile-libs/${ANDROID_ABI}/libnode.so")

add_library(node_mobile_bridge SHARED node_mobile_bridge.cpp)
find_library(android_log log)
target_link_libraries(node_mobile_bridge node ${android_log})
