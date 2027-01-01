#ifndef RUNNER_BRIDGE_H_
#define RUNNER_BRIDGE_H_

#include <windows.h>

// Never freed: Dart's later load must get this module (architecture.md, Desktop Window).
inline HMODULE BridgeLibrary() {
  static const HMODULE library = ::LoadLibraryExW(
      L"bridge.dll", nullptr,
      LOAD_LIBRARY_SEARCH_APPLICATION_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
  return library;
}

template <typename Function>
Function BridgeFunction(const char* name) {
  const HMODULE library = BridgeLibrary();
  return library == nullptr
             ? nullptr
             : reinterpret_cast<Function>(::GetProcAddress(library, name));
}

#endif  // RUNNER_BRIDGE_H_
