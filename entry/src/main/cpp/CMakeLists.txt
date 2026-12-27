cmake_minimum_required(VERSION 3.5.0)
project(concord_napi)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})
set(CONCORD_LIB_DIR ${CMAKE_CURRENT_SOURCE_DIR}/../../../libs/${OHOS_ARCH})

include_directories(${NATIVERENDER_ROOT_PATH})

add_library(concord SHARED IMPORTED)
set_target_properties(concord PROPERTIES
    IMPORTED_LOCATION "${CONCORD_LIB_DIR}/libconcord.so"
)

add_library(concord_napi SHARED napi_init.cpp ipc_client.cpp)
target_link_libraries(concord_napi PUBLIC
    concord
    libace_napi.z.so
    libhilog_ndk.z.so
)
