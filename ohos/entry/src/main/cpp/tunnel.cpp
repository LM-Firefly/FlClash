#include "tunnel.h"

#include <dlfcn.h>
#include <hilog/log.h>

namespace tunnel {
namespace {

template <typename Function>
bool Find(void *handle, const char *name, Function &function)
{
    function = reinterpret_cast<Function>(dlsym(handle, name));
    if (function == nullptr) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, 0, "FlClash", "libtunnel.so has no %{public}s", name);
    }
    return function != nullptr;
}

const Library *Open()
{
    void *handle = dlopen("libtunnel.so", RTLD_NOW);
    if (handle == nullptr) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, 0, "FlClash", "libtunnel.so: %{public}s", dlerror());
        return nullptr;
    }
    static Library library;
    const bool complete = Find(handle, "tunnel_start", library.start) && Find(handle, "tunnel_tell", library.tell);
    return complete ? &library : nullptr;
}

}  // namespace

const Library *Load()
{
    static const Library *library = Open();
    return library;
}

}  // namespace tunnel
