#ifndef RUNNER_BRIDGE_H_
#define RUNNER_BRIDGE_H_

#include <dlfcn.h>

// What `bridge` has for the runner, or null. Never closed: Dart's later load
// must get this library.
template <typename Function>
Function* bridge_function(const char* name) {
  static void* bridge = dlopen("libbridge.so", RTLD_LAZY);
  return bridge == nullptr ? nullptr
                           : reinterpret_cast<Function*>(dlsym(bridge, name));
}

#endif  // RUNNER_BRIDGE_H_
