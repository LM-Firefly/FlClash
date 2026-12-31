#ifndef CONCORD_H
#define CONCORD_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// The contract is in `concord/bins/ios/src/abi.rs` and `concord/crates/ffi/src`.

typedef struct ConcordIosOptions {
  uint32_t worker_threads;
  uint64_t memory_limit;
  uint64_t memory_safety_margin;
} ConcordIosOptions;

int32_t concord_start(const ConcordIosOptions *_Nullable options);
void concord_memory_pressure(int32_t level);

uint64_t concord_open_callback(
    bool (*_Nonnull deliver)(void *_Nullable context, const uint8_t *_Nullable data, size_t len),
    void *_Nullable context, void (*_Nullable release)(void *_Nullable context));
int32_t concord_send(uint64_t session, const uint8_t *_Nullable data, size_t len);
void concord_close(uint64_t session);
uint64_t concord_adopt_fd(int32_t fd);

int32_t concord_listen(const char *_Nonnull path, const char *_Nonnull token);

int32_t concord_init_dart_api(const void *_Nullable data);
uint64_t concord_open(int64_t port);

#endif
