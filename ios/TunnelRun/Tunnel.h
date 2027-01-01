#ifndef TUNNEL_H
#define TUNNEL_H

#include <stdbool.h>

// As `services/tunnel/src/ffi.rs` declares them.

typedef bool (*TunnelAsk)(void *_Nullable context, const char *_Nonnull ask);

bool tunnel_start(const char *_Nonnull input, TunnelAsk _Nonnull ask, void *_Nullable context);
void tunnel_tell(const char *_Nonnull text);

#endif
