#ifndef TUNGO_ABI_H
#define TUNGO_ABI_H

#include <stdint.h>
#include <stdlib.h>

#define TUNGO_API_VERSION 1

#if defined(_WIN32)
#if defined(TUNGO_CORE_BUILD)
#define TUNGO_API __declspec(dllexport)
#else
#define TUNGO_API __declspec(dllimport)
#endif
#else
#define TUNGO_API __attribute__((visibility("default")))
#endif

typedef struct { char *data; int64_t size; } TungoInput;

/* C-owned copies. Neither side retains pointers into Go or host memory. */
typedef struct { char *code, *message; } TungoError;
typedef struct { char *id, *name, *endpoint, *transport; } TungoProfile;
typedef struct { char *time, *level, *message; } TungoLog;
typedef struct {
    uint64_t rx_bytes, tx_bytes, rx_rate, tx_rate;
    double elapsed;
} TungoStats;
typedef struct {
    char *state, *session_id, *profile_id;
    char **addresses;
    int64_t address_count;
    TungoStats stats;
    TungoError *failure;
} TungoSnapshot;
typedef struct {
    char *version;
    TungoProfile *profiles;
    int64_t profile_count;
    TungoLog *logs;
    int64_t log_count;
    TungoSnapshot snapshot;
} TungoView;
typedef struct {
    int64_t request_id;
    int completed, closed;
    TungoView *view;
    TungoError *failure;
} TungoEvent;

TUNGO_API void tungo_event_free(TungoEvent *event);

TUNGO_API uint64_t TungoOpen(TungoInput worker, TungoInput fixture, int test_profile);
TUNGO_API void TungoRelease(uint64_t handle);
TUNGO_API void TungoFinalize(void);
TUNGO_API int TungoImport(uint64_t handle, int64_t id, TungoInput name, TungoInput data);
TUNGO_API int TungoImportFile(uint64_t handle, int64_t id, TungoInput name, TungoInput path);
TUNGO_API int TungoDelete(uint64_t handle, int64_t id, TungoInput profile);
TUNGO_API int TungoConnect(uint64_t handle, int64_t id, TungoInput profile);
TUNGO_API int TungoDisconnect(uint64_t handle, int64_t id);
TUNGO_API int TungoClearLogs(uint64_t handle, int64_t id);
TUNGO_API void TungoShutdown(uint64_t handle);
TUNGO_API TungoEvent *TungoPoll(uint64_t handle);

#endif
