#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ConcordOhosHost {
    void* context;
    bool (*protect)(void* context, int32_t fd);
    void (*release)(void* context);
} ConcordOhosHost;

typedef bool (*ConcordDeliver)(void* context, const uint8_t* data, size_t len);
typedef void (*ConcordRelease)(void* context);

int32_t concord_start(void);
int32_t concord_set_platform_host(const ConcordOhosHost* host);
uint64_t concord_adopt_fd(int32_t fd);
int32_t concord_listen(const char* path, const char* token);
void concord_listen_stop(void);
uint64_t concord_open_callback(ConcordDeliver deliver, void* context, ConcordRelease release);
int32_t concord_send(uint64_t session, const uint8_t* data, size_t len);
void concord_close(uint64_t session);

#ifdef __cplusplus
}
#endif
