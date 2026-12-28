#include "concord_abi.h"
#include "ipc_client.h"

#include <napi/native_api.h>
#include <hilog/log.h>

#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0xFF00
#define LOG_TAG "ConcordNapi"

namespace {

struct SessionContext {
    napi_threadsafe_function tsfn = nullptr;
};

struct FramePayload {
    std::string data;
};

std::string GetStringArg(napi_env env, napi_value val) {
    size_t len = 0;
    if (napi_get_value_string_utf8(env, val, nullptr, 0, &len) != napi_ok) {
        return {};
    }
    std::string out(len, '\0');
    size_t copied = 0;
    if (len > 0) {
        napi_get_value_string_utf8(env, val, out.data(), len + 1, &copied);
        out.resize(copied);
    }
    return out;
}

uint64_t ParseUint64Arg(napi_env env, napi_value val) {
    std::string s = GetStringArg(env, val);
    if (s.empty()) {
        return 0;
    }
    char* end = nullptr;
    unsigned long long parsed = std::strtoull(s.c_str(), &end, 10);
    if (end == s.c_str() || *end != '\0') {
        return 0;
    }
    return static_cast<uint64_t>(parsed);
}

void CallJsOnFrame(napi_env env, napi_value js_cb, void* /*context*/, void* data) {
    auto* payload = static_cast<FramePayload*>(data);
    if (env != nullptr && js_cb != nullptr && payload != nullptr) {
        napi_value undefined_val = nullptr;
        napi_get_undefined(env, &undefined_val);
        napi_value msg_val = nullptr;
        if (napi_create_string_utf8(env, payload->data.data(), payload->data.size(), &msg_val) == napi_ok) {
            napi_value result = nullptr;
            napi_call_function(env, undefined_val, js_cb, 1, &msg_val, &result);
        }
    }
    delete payload;
}

bool OnConcordDeliver(void* context, const uint8_t* data, size_t len) {
    auto* ctx = static_cast<SessionContext*>(context);
    if (ctx == nullptr || ctx->tsfn == nullptr) {
        return false;
    }
    auto* payload = new FramePayload();
    payload->data.assign(reinterpret_cast<const char*>(data), len);
    napi_status st = napi_call_threadsafe_function(ctx->tsfn, payload, napi_tsfn_nonblocking);
    if (st != napi_ok) {
        delete payload;
        return false;
    }
    return true;
}

void OnConcordRelease(void* context) {
    auto* ctx = static_cast<SessionContext*>(context);
    if (ctx != nullptr) {
        if (ctx->tsfn != nullptr) {
            napi_release_threadsafe_function(ctx->tsfn, napi_tsfn_release);
            ctx->tsfn = nullptr;
        }
        delete ctx;
    }
}

napi_value StartCore(napi_env env, napi_callback_info /*info*/) {
    int32_t rc = concord_start();
    OH_LOG_INFO(LOG_APP, "concord_start() => %{public}d", rc);
    napi_value out = nullptr;
    napi_create_int32(env, rc, &out);
    return out;
}

napi_value SetPlatformHostProcessProtected(napi_env env, napi_callback_info /*info*/) {
    ConcordOhosHost host{};
    host.context = nullptr;
    host.protect = nullptr; // VPN excludes extension process via protectProcessNet() (API 22+)
    host.release = nullptr;
    int32_t rc = concord_set_platform_host(&host);
    OH_LOG_INFO(LOG_APP, "concord_set_platform_host(process_protected) => %{public}d", rc);
    napi_value out = nullptr;
    napi_create_int32(env, rc, &out);
    return out;
}

napi_value ClearPlatformHost(napi_env env, napi_callback_info /*info*/) {
    int32_t rc = concord_set_platform_host(nullptr);
    napi_value out = nullptr;
    napi_create_int32(env, rc, &out);
    return out;
}

napi_value AdoptFd(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t fd = -1;
    if (argc >= 1) {
        napi_get_value_int32(env, args[0], &fd);
    }
    uint64_t handle = concord_adopt_fd(fd);
    std::string handle_str = std::to_string(handle);
    napi_value out = nullptr;
    napi_create_string_utf8(env, handle_str.c_str(), handle_str.size(), &out);
    return out;
}

napi_value Listen(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 2) {
        napi_value out = nullptr;
        napi_create_int32(env, -2, &out);
        return out;
    }
    std::string path = GetStringArg(env, args[0]);
    std::string token = GetStringArg(env, args[1]);
    int32_t rc = concord_listen(path.c_str(), token.c_str());
    OH_LOG_INFO(LOG_APP, "concord_listen(%{public}s) => %{public}d", path.c_str(), rc);
    napi_value out = nullptr;
    napi_create_int32(env, rc, &out);
    return out;
}

napi_value ListenStop(napi_env env, napi_callback_info /*info*/) {
    concord_listen_stop();
    napi_value out = nullptr;
    napi_get_undefined(env, &out);
    return out;
}

napi_value OpenSession(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) {
        napi_value out = nullptr;
        napi_create_string_utf8(env, "0", 1, &out);
        return out;
    }

    napi_value work_name = nullptr;
    napi_create_string_utf8(env, "concord_session_frame", NAPI_AUTO_LENGTH, &work_name);

    auto* ctx = new SessionContext();
    napi_status st = napi_create_threadsafe_function(
        env,
        args[0],
        nullptr,
        work_name,
        0,
        1,
        nullptr,
        nullptr,
        nullptr,
        CallJsOnFrame,
        &ctx->tsfn);
    if (st != napi_ok) {
        delete ctx;
        napi_value out = nullptr;
        napi_create_string_utf8(env, "0", 1, &out);
        return out;
    }

    uint64_t session = concord_open_callback(OnConcordDeliver, ctx, OnConcordRelease);
    if (session == 0) {
        OnConcordRelease(ctx);
    }
    std::string sid = std::to_string(session);
    napi_value out = nullptr;
    napi_create_string_utf8(env, sid.c_str(), sid.size(), &out);
    return out;
}

napi_value SendFrame(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool ok = false;
    if (argc >= 2) {
        uint64_t session = ParseUint64Arg(env, args[0]);
        std::string msg = GetStringArg(env, args[1]);
        if (session != 0) {
            ok = concord_send(session, reinterpret_cast<const uint8_t*>(msg.data()), msg.size()) != 0;
        }
    }
    napi_value out = nullptr;
    napi_get_boolean(env, ok, &out);
    return out;
}

napi_value CloseSession(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 1) {
        uint64_t session = ParseUint64Arg(env, args[0]);
        if (session != 0) {
            concord_close(session);
        }
    }
    napi_value out = nullptr;
    napi_get_undefined(env, &out);
    return out;
}

napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        {"startCore", nullptr, StartCore, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setPlatformHostProcessProtected", nullptr, SetPlatformHostProcessProtected, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"clearPlatformHost", nullptr, ClearPlatformHost, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"adoptFd", nullptr, AdoptFd, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"listen", nullptr, Listen, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"listenStop", nullptr, ListenStop, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"openSession", nullptr, OpenSession, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"sendFrame", nullptr, SendFrame, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"closeSession", nullptr, CloseSession, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"connectIpc", nullptr, concord_ipc_napi::ConnectIpc, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"sendIpcFrame", nullptr, concord_ipc_napi::SendIpcFrame, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"closeIpc", nullptr, concord_ipc_napi::CloseIpc, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}

} // namespace

static napi_module concordNapiModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "concord_napi",
    .nm_priv = nullptr,
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterConcordNapiModule(void) {
    napi_module_register(&concordNapiModule);
}
