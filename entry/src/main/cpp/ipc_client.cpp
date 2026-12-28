#include "ipc_client.h"

#include <hilog/log.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

#include <array>
#include <atomic>
#include <cerrno>
#include <cstdint>
#include <cstring>
#include <memory>
#include <mutex>
#include <random>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0xFF00
#define LOG_TAG "ConcordIpc"

namespace concord_ipc_napi {
namespace {

// Minimal standalone SHA-256 + HMAC-SHA256 for concord-ipc/1 handshake.
class Sha256 {
public:
    Sha256() { Reset(); }

    void Reset() {
        state_[0] = 0x6a09e667;
        state_[1] = 0xbb67ae85;
        state_[2] = 0x3c6ef372;
        state_[3] = 0xa54ff53a;
        state_[4] = 0x510e527f;
        state_[5] = 0x9b05688c;
        state_[6] = 0x1f83d9ab;
        state_[7] = 0x5be0cd19;
        bit_len_ = 0;
        buf_len_ = 0;
    }

    void Update(const uint8_t* data, size_t len) {
        for (size_t i = 0; i < len; ++i) {
            buf_[buf_len_++] = data[i];
            if (buf_len_ == 64) {
                Transform(buf_);
                bit_len_ += 512;
                buf_len_ = 0;
            }
        }
    }

    std::array<uint8_t, 32> Final() {
        uint64_t total_bits = bit_len_ + static_cast<uint64_t>(buf_len_) * 8;
        buf_[buf_len_++] = 0x80;
        if (buf_len_ > 56) {
            while (buf_len_ < 64) buf_[buf_len_++] = 0;
            Transform(buf_);
            buf_len_ = 0;
        }
        while (buf_len_ < 56) buf_[buf_len_++] = 0;
        for (int i = 7; i >= 0; --i) {
            buf_[buf_len_++] = static_cast<uint8_t>((total_bits >> (i * 8)) & 0xFF);
        }
        Transform(buf_);

        std::array<uint8_t, 32> out{};
        for (int i = 0; i < 8; ++i) {
            out[i * 4 + 0] = static_cast<uint8_t>((state_[i] >> 24) & 0xFF);
            out[i * 4 + 1] = static_cast<uint8_t>((state_[i] >> 16) & 0xFF);
            out[i * 4 + 2] = static_cast<uint8_t>((state_[i] >> 8) & 0xFF);
            out[i * 4 + 3] = static_cast<uint8_t>(state_[i] & 0xFF);
        }
        return out;
    }

private:
    static inline uint32_t RotR(uint32_t x, uint32_t n) { return (x >> n) | (x << (32 - n)); }

    void Transform(const uint8_t block[64]) {
        static constexpr uint32_t k[64] = {
            0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
            0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
            0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
            0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
            0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
            0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
            0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
            0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
        };
        uint32_t w[64];
        for (int i = 0; i < 16; ++i) {
            w[i] = (static_cast<uint32_t>(block[i * 4]) << 24) |
                   (static_cast<uint32_t>(block[i * 4 + 1]) << 16) |
                   (static_cast<uint32_t>(block[i * 4 + 2]) << 8) |
                   static_cast<uint32_t>(block[i * 4 + 3]);
        }
        for (int i = 16; i < 64; ++i) {
            uint32_t s0 = RotR(w[i - 15], 7) ^ RotR(w[i - 15], 18) ^ (w[i - 15] >> 3);
            uint32_t s1 = RotR(w[i - 2], 17) ^ RotR(w[i - 2], 19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16] + s0 + w[i - 7] + s1;
        }
        uint32_t a = state_[0], b = state_[1], c = state_[2], d = state_[3];
        uint32_t e = state_[4], f = state_[5], g = state_[6], h = state_[7];
        for (int i = 0; i < 64; ++i) {
            uint32_t S1 = RotR(e, 6) ^ RotR(e, 11) ^ RotR(e, 25);
            uint32_t ch = (e & f) ^ ((~e) & g);
            uint32_t t1 = h + S1 + ch + k[i] + w[i];
            uint32_t S0 = RotR(a, 2) ^ RotR(a, 13) ^ RotR(a, 22);
            uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
            uint32_t t2 = S0 + maj;
            h = g; g = f; f = e; e = d + t1;
            d = c; c = b; b = a; a = t1 + t2;
        }
        state_[0] += a; state_[1] += b; state_[2] += c; state_[3] += d;
        state_[4] += e; state_[5] += f; state_[6] += g; state_[7] += h;
    }

    uint32_t state_[8]{};
    uint64_t bit_len_ = 0;
    uint8_t buf_[64]{};
    size_t buf_len_ = 0;
};

std::array<uint8_t, 32> HmacSha256(const std::string& key, const std::vector<uint8_t>& msg) {
    uint8_t k_pad[64]{};
    if (key.size() > 64) {
        Sha256 h;
        h.Update(reinterpret_cast<const uint8_t*>(key.data()), key.size());
        auto d = h.Final();
        std::memcpy(k_pad, d.data(), 32);
    } else {
        std::memcpy(k_pad, key.data(), key.size());
    }
    uint8_t i_pad[64], o_pad[64];
    for (int i = 0; i < 64; ++i) {
        i_pad[i] = k_pad[i] ^ 0x36;
        o_pad[i] = k_pad[i] ^ 0x5c;
    }
    Sha256 inner;
    inner.Update(i_pad, 64);
    inner.Update(msg.data(), msg.size());
    auto inner_hash = inner.Final();

    Sha256 outer;
    outer.Update(o_pad, 64);
    outer.Update(inner_hash.data(), 32);
    return outer.Final();
}

std::array<uint8_t, 32> MakeProof(const std::string& token, uint8_t role,
                                   const uint8_t initiator[16], const uint8_t responder[16]) {
    static constexpr char kLabel[] = "concord-ipc/1";
    std::vector<uint8_t> data;
    data.reserve(13 + 1 + 16 + 16);
    data.insert(data.end(), kLabel, kLabel + 13);
    data.push_back(role);
    data.insert(data.end(), initiator, initiator + 16);
    data.insert(data.end(), responder, responder + 16);
    return HmacSha256(token, data);
}

bool WriteAll(int fd, const uint8_t* buf, size_t len) {
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = ::send(fd, buf + sent, len - sent, MSG_NOSIGNAL);
        if (n < 0) {
            if (errno == EINTR) continue;
            return false;
        }
        if (n == 0) return false;
        sent += static_cast<size_t>(n);
    }
    return true;
}

bool ReadExact(int fd, uint8_t* buf, size_t len) {
    size_t got = 0;
    while (got < len) {
        ssize_t n = ::recv(fd, buf + got, len - got, 0);
        if (n < 0) {
            if (errno == EINTR) continue;
            return false;
        }
        if (n == 0) return false;
        got += static_cast<size_t>(n);
    }
    return true;
}

bool SendFramed(int fd, const uint8_t* data, uint32_t len) {
    uint8_t hdr[4] = {
        static_cast<uint8_t>(len & 0xFF),
        static_cast<uint8_t>((len >> 8) & 0xFF),
        static_cast<uint8_t>((len >> 16) & 0xFF),
        static_cast<uint8_t>((len >> 24) & 0xFF),
    };
    return WriteAll(fd, hdr, 4) && (len == 0 || WriteAll(fd, data, len));
}

bool RecvFramed(int fd, std::vector<uint8_t>& out, uint32_t max_len) {
    uint8_t hdr[4];
    if (!ReadExact(fd, hdr, 4)) return false;
    uint32_t len = static_cast<uint32_t>(hdr[0]) |
                   (static_cast<uint32_t>(hdr[1]) << 8) |
                   (static_cast<uint32_t>(hdr[2]) << 16) |
                   (static_cast<uint32_t>(hdr[3]) << 24);
    if (len > max_len) return false;
    out.resize(len);
    if (len > 0 && !ReadExact(fd, out.data(), len)) return false;
    return true;
}

bool PerformHandshake(int fd, const std::string& token) {
    timeval tv{};
    tv.tv_sec = 5;
    tv.tv_usec = 0;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    uint8_t ours[16];
    std::random_device rd;
    for (int i = 0; i < 16; ++i) ours[i] = static_cast<uint8_t>(rd() & 0xFF);

    if (!SendFramed(fd, ours, 16)) return false;

    std::vector<uint8_t> reply;
    if (!RecvFramed(fd, reply, 48) || reply.size() != 48) return false;

    const uint8_t* theirs = reply.data();
    const uint8_t* claimed = reply.data() + 16;
    auto expected = MakeProof(token, 2, ours, theirs);
    uint8_t diff = 0;
    for (int i = 0; i < 32; ++i) diff |= (expected[i] ^ claimed[i]);
    if (diff != 0) return false;

    auto my_proof = MakeProof(token, 1, ours, theirs);
    if (!SendFramed(fd, my_proof.data(), 32)) return false;

    // Clear receive timeout for long-lived RPC stream.
    tv.tv_sec = 0;
    tv.tv_usec = 0;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    return true;
}

struct JsEvent {
    bool is_close = false;
    std::string payload;
};

struct IpcConn {
    int id = 0;
    int fd = -1;
    std::atomic<bool> closed{false};
    std::atomic<bool> reader_started{false};
    std::mutex write_mu;
    napi_threadsafe_function on_frame_tsfn = nullptr;
    napi_threadsafe_function on_close_tsfn = nullptr;
    std::thread reader;

    ~IpcConn() {
        if (!reader_started.load()) {
            std::lock_guard<std::mutex> wlk(write_mu);
            if (fd >= 0) {
                ::close(fd);
                fd = -1;
            }
        }
        if (reader.joinable()) {
            reader.detach();
        }
    }

    // Signals shutdown without closing the fd while ReaderLoop/SendIpcFrame may still reference it.
    // ReaderLoop exclusively performs ::close(fd) under write_mu after leaving recv().
    void RequestClose() {
        bool expected = false;
        if (closed.compare_exchange_strong(expected, true)) {
            int cur_fd = fd;
            if (cur_fd >= 0) {
                ::shutdown(cur_fd, SHUT_RDWR);
            }
            if (!reader_started.load()) {
                std::lock_guard<std::mutex> wlk(write_mu);
                if (fd >= 0) {
                    ::close(fd);
                    fd = -1;
                }
            }
        }
    }

    void CloseFdFromReader() {
        closed.store(true);
        std::lock_guard<std::mutex> wlk(write_mu);
        if (fd >= 0) {
            ::close(fd);
            fd = -1;
        }
    }
};

std::mutex g_conns_mu;
std::unordered_map<int, std::shared_ptr<IpcConn>> g_conns;
std::atomic<int> g_next_id{1};

std::string GetStr(napi_env env, napi_value val) {
    size_t len = 0;
    if (napi_get_value_string_utf8(env, val, nullptr, 0, &len) != napi_ok) return {};
    std::string out(len, '\0');
    size_t copied = 0;
    if (len > 0) {
        napi_get_value_string_utf8(env, val, out.data(), len + 1, &copied);
        out.resize(copied);
    }
    return out;
}

void CallJsFrame(napi_env env, napi_value cb, void* /*ctx*/, void* data) {
    auto* ev = static_cast<JsEvent*>(data);
    if (env != nullptr && cb != nullptr && ev != nullptr) {
        napi_value undef = nullptr;
        napi_get_undefined(env, &undef);
        napi_value arg = nullptr;
        if (napi_create_string_utf8(env, ev->payload.data(), ev->payload.size(), &arg) == napi_ok) {
            napi_value res = nullptr;
            napi_call_function(env, undef, cb, 1, &arg, &res);
        }
    }
    delete ev;
}

void CallJsClose(napi_env env, napi_value cb, void* /*ctx*/, void* /*data*/) {
    if (env != nullptr && cb != nullptr) {
        napi_value undef = nullptr;
        napi_get_undefined(env, &undef);
        napi_value res = nullptr;
        napi_call_function(env, undef, cb, 0, nullptr, &res);
    }
}

void ReaderLoop(std::shared_ptr<IpcConn> conn) {
    constexpr uint32_t kMaxFrame = 64 * 1024 * 1024;
    std::vector<uint8_t> buf;
    while (!conn->closed.load()) {
        if (!RecvFramed(conn->fd, buf, kMaxFrame)) {
            break;
        }
        auto* ev = new JsEvent();
        ev->payload.assign(reinterpret_cast<const char*>(buf.data()), buf.size());
        if (napi_call_threadsafe_function(conn->on_frame_tsfn, ev, napi_tsfn_nonblocking) != napi_ok) {
            delete ev;
            break;
        }
    }
    conn->CloseFdFromReader();
    {
        std::lock_guard<std::mutex> lk(g_conns_mu);
        g_conns.erase(conn->id);
    }
    if (conn->on_close_tsfn != nullptr) {
        napi_call_threadsafe_function(conn->on_close_tsfn, nullptr, napi_tsfn_nonblocking);
        napi_release_threadsafe_function(conn->on_close_tsfn, napi_tsfn_release);
        conn->on_close_tsfn = nullptr;
    }
    if (conn->on_frame_tsfn != nullptr) {
        napi_release_threadsafe_function(conn->on_frame_tsfn, napi_tsfn_release);
        conn->on_frame_tsfn = nullptr;
    }
}

struct ConnectAsyncData {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    napi_ref on_frame_ref = nullptr;
    napi_ref on_close_ref = nullptr;
    std::string path;
    std::string token;
    int fd = -1;
    bool ok = false;
};

void ConnectExecute(napi_env /*env*/, void* raw) {
    auto* data = static_cast<ConnectAsyncData*>(raw);
    int fd = ::socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) {
        OH_LOG_ERROR(LOG_APP, "socket(AF_UNIX) failed errno=%{public}d", errno);
        return;
    }

    sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    if (data->path.size() >= sizeof(addr.sun_path)) {
        ::close(fd);
        return;
    }
    std::strncpy(addr.sun_path, data->path.c_str(), sizeof(addr.sun_path) - 1);

    if (::connect(fd, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) {
        OH_LOG_WARN(LOG_APP, "connect(%{public}s) failed errno=%{public}d", data->path.c_str(), errno);
        ::close(fd);
        return;
    }

    if (!PerformHandshake(fd, data->token)) {
        OH_LOG_ERROR(LOG_APP, "concord-ipc/1 handshake failed for %{public}s", data->path.c_str());
        ::close(fd);
        return;
    }

    data->fd = fd;
    data->ok = true;
}

void ConnectComplete(napi_env env, napi_status status, void* raw) {
    auto* data = static_cast<ConnectAsyncData*>(raw);
    napi_value on_frame_cb = nullptr;
    napi_value on_close_cb = nullptr;
    if (data->on_frame_ref != nullptr) {
        napi_get_reference_value(env, data->on_frame_ref, &on_frame_cb);
        napi_delete_reference(env, data->on_frame_ref);
        data->on_frame_ref = nullptr;
    }
    if (data->on_close_ref != nullptr) {
        napi_get_reference_value(env, data->on_close_ref, &on_close_cb);
        napi_delete_reference(env, data->on_close_ref);
        data->on_close_ref = nullptr;
    }

    int32_t result_id = 0;
    if (status == napi_ok && data->ok && data->fd >= 0 && on_frame_cb != nullptr && on_close_cb != nullptr) {
        auto conn = std::make_shared<IpcConn>();
        conn->id = g_next_id.fetch_add(1);
        conn->fd = data->fd;
        data->fd = -1;

        napi_value frame_name = nullptr;
        napi_value close_name = nullptr;
        napi_create_string_utf8(env, "concord_ipc_frame", NAPI_AUTO_LENGTH, &frame_name);
        napi_create_string_utf8(env, "concord_ipc_close", NAPI_AUTO_LENGTH, &close_name);

        if (napi_create_threadsafe_function(env, on_frame_cb, nullptr, frame_name, 0, 1, nullptr, nullptr, nullptr,
                                            CallJsFrame, &conn->on_frame_tsfn) == napi_ok &&
            napi_create_threadsafe_function(env, on_close_cb, nullptr, close_name, 0, 1, nullptr, nullptr, nullptr,
                                            CallJsClose, &conn->on_close_tsfn) == napi_ok) {
            {
                std::lock_guard<std::mutex> lk(g_conns_mu);
                g_conns[conn->id] = conn;
            }
            conn->reader_started.store(true);
            conn->reader = std::thread(ReaderLoop, conn);
            result_id = conn->id;
            OH_LOG_INFO(LOG_APP, "ConnectIpc OK id=%{public}d path=%{public}s", conn->id, data->path.c_str());
        } else {
            if (conn->on_frame_tsfn) {
                napi_release_threadsafe_function(conn->on_frame_tsfn, napi_tsfn_release);
                conn->on_frame_tsfn = nullptr;
            }
            if (conn->on_close_tsfn) {
                napi_release_threadsafe_function(conn->on_close_tsfn, napi_tsfn_release);
                conn->on_close_tsfn = nullptr;
            }
            conn->RequestClose();
        }
    }

    if (data->fd >= 0) {
        ::close(data->fd);
        data->fd = -1;
    }

    napi_value out = nullptr;
    napi_create_int32(env, result_id, &out);
    napi_resolve_deferred(env, data->deferred, out);
    if (data->work != nullptr) {
        napi_delete_async_work(env, data->work);
        data->work = nullptr;
    }
    delete data;
}

} // namespace

napi_value ConnectIpc(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value args[4] = {nullptr, nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    napi_deferred deferred = nullptr;
    napi_value promise = nullptr;
    if (napi_create_promise(env, &deferred, &promise) != napi_ok) {
        return nullptr;
    }

    auto resolve_zero = [&]() -> napi_value {
        napi_value zero = nullptr;
        napi_create_int32(env, 0, &zero);
        napi_resolve_deferred(env, deferred, zero);
        return promise;
    };

    if (argc < 4) return resolve_zero();

    std::string path = GetStr(env, args[0]);
    std::string token = GetStr(env, args[1]);
    if (path.empty() || token.size() != 32) {
        OH_LOG_ERROR(LOG_APP, "ConnectIpc invalid args (path_len=%{public}zu, token_len=%{public}zu)",
                     path.size(), token.size());
        return resolve_zero();
    }

    auto* data = new ConnectAsyncData();
    data->deferred = deferred;
    data->path = std::move(path);
    data->token = std::move(token);

    if (napi_create_reference(env, args[2], 1, &data->on_frame_ref) != napi_ok ||
        napi_create_reference(env, args[3], 1, &data->on_close_ref) != napi_ok) {
        if (data->on_frame_ref) napi_delete_reference(env, data->on_frame_ref);
        if (data->on_close_ref) napi_delete_reference(env, data->on_close_ref);
        delete data;
        return resolve_zero();
    }

    napi_value work_name = nullptr;
    napi_create_string_utf8(env, "concord_ipc_connect", NAPI_AUTO_LENGTH, &work_name);
    if (napi_create_async_work(env, nullptr, work_name, ConnectExecute, ConnectComplete, data, &data->work) != napi_ok ||
        napi_queue_async_work(env, data->work) != napi_ok) {
        if (data->work) napi_delete_async_work(env, data->work);
        napi_delete_reference(env, data->on_frame_ref);
        napi_delete_reference(env, data->on_close_ref);
        delete data;
        return resolve_zero();
    }

    return promise;
}

napi_value SendIpcFrame(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    bool ok = false;
    if (argc >= 2) {
        int32_t id = 0;
        napi_get_value_int32(env, args[0], &id);
        std::string msg = GetStr(env, args[1]);
        std::shared_ptr<IpcConn> conn;
        {
            std::lock_guard<std::mutex> lk(g_conns_mu);
            auto it = g_conns.find(id);
            if (it != g_conns.end()) conn = it->second;
        }
        if (conn && !conn->closed.load()) {
            std::lock_guard<std::mutex> wlk(conn->write_mu);
            if (!conn->closed.load() && conn->fd >= 0) {
                ok = SendFramed(conn->fd, reinterpret_cast<const uint8_t*>(msg.data()),
                                static_cast<uint32_t>(msg.size()));
            }
        }
    }
    napi_value out = nullptr;
    napi_get_boolean(env, ok, &out);
    return out;
}

napi_value CloseIpc(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    if (argc >= 1) {
        int32_t id = 0;
        napi_get_value_int32(env, args[0], &id);
        std::shared_ptr<IpcConn> conn;
        {
            std::lock_guard<std::mutex> lk(g_conns_mu);
            auto it = g_conns.find(id);
            if (it != g_conns.end()) {
                conn = it->second;
                g_conns.erase(it);
            }
        }
        if (conn) conn->RequestClose();
    }
    napi_value out = nullptr;
    napi_get_undefined(env, &out);
    return out;
}

} // namespace concord_ipc_napi
