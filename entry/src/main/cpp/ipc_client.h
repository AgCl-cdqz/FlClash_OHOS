#pragma once

#include <napi/native_api.h>

namespace concord_ipc_napi {

napi_value ConnectIpc(napi_env env, napi_callback_info info);
napi_value SendIpcFrame(napi_env env, napi_callback_info info);
napi_value CloseIpc(napi_env env, napi_callback_info info);

} // namespace concord_ipc_napi
