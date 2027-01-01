#include "alive.h"
#include "exclusion.h"
#include "tunnel.h"

#include <fcntl.h>
#include <map>
#include <memory>
#include <napi/native_api.h>
#include <string>
#include <vector>

namespace {

std::string TextOf(napi_env env, napi_value value)
{
    size_t length = 0;
    if (napi_get_value_string_utf8(env, value, nullptr, 0, &length) != napi_ok) {
        return "";
    }
    std::string text(length, '\0');
    napi_get_value_string_utf8(env, value, text.data(), length + 1, &length);
    return text;
}

std::vector<std::string> TextsOf(napi_env env, napi_value value)
{
    uint32_t length = 0;
    napi_get_array_length(env, value, &length);
    std::vector<std::string> texts;
    for (uint32_t index = 0; index < length; index++) {
        napi_value element;
        if (napi_get_element(env, value, index, &element) == napi_ok) {
            texts.push_back(TextOf(env, element));
        }
    }
    return texts;
}

int64_t NumberOf(napi_env env, napi_value value)
{
    int64_t number = 0;
    napi_get_value_int64(env, value, &number);
    return number;
}

napi_value Number(napi_env env, int64_t number)
{
    napi_value value = nullptr;
    napi_create_int64(env, number, &value);
    return value;
}

napi_value Boolean(napi_env env, bool held)
{
    napi_value value = nullptr;
    napi_get_boolean(env, held, &value);
    return value;
}

template <size_t Count>
struct Arguments {
    napi_value values[Count] = {};

    Arguments(napi_env env, napi_callback_info info)
    {
        size_t count = Count;
        napi_get_cb_info(env, info, &count, values, nullptr, nullptr);
    }
};

// Carries texts, then at most one end, from any thread to two JS functions in the order given.
class Relay {
public:
    static Relay *Create(napi_env env, napi_value onText, napi_value onEnd)
    {
        auto relay = std::unique_ptr<Relay>(new Relay());
        napi_value name = nullptr;
        napi_create_string_utf8(env, "flclash", NAPI_AUTO_LENGTH, &name);
        napi_create_reference(env, onText, 1, &relay->onText_);
        if (onEnd != nullptr) {
            napi_create_reference(env, onEnd, 1, &relay->onEnd_);
        }
        Relay *owned = relay.get();
        if (napi_create_threadsafe_function(env, nullptr, nullptr, name, 0, 1, owned, Finalize, owned, Deliver,
                                            &relay->function_) != napi_ok) {
            relay->Forget(env);
            return nullptr;
        }
        return relay.release();
    }

    bool Text(std::string text) { return Post(new Event{false, std::move(text)}); }

    void End() { Post(new Event{true, ""}); }

    // The last use: what was posted still arrives, then the relay goes.
    void Release() { napi_release_threadsafe_function(function_, napi_tsfn_release); }

private:
    struct Event {
        bool end;
        std::string text;
    };

    bool Post(Event *event)
    {
        if (napi_call_threadsafe_function(function_, event, napi_tsfn_nonblocking) == napi_ok) {
            return true;
        }
        delete event;
        return false;
    }

    static void Deliver(napi_env env, napi_value, void *context, void *data)
    {
        const std::unique_ptr<Event> event(static_cast<Event *>(data));
        const auto *relay = static_cast<Relay *>(context);
        napi_ref target = event->end ? relay->onEnd_ : relay->onText_;
        if (env == nullptr || target == nullptr) {
            return;
        }
        napi_handle_scope scope = nullptr;
        napi_open_handle_scope(env, &scope);
        napi_value function = nullptr;
        napi_value self = nullptr;
        napi_value text = nullptr;
        napi_get_reference_value(env, target, &function);
        napi_get_undefined(env, &self);
        napi_create_string_utf8(env, event->text.data(), event->text.size(), &text);
        napi_call_function(env, self, function, event->end ? 0 : 1, &text, nullptr);
        napi_close_handle_scope(env, scope);
    }

    static void Finalize(napi_env env, void *data, void *)
    {
        const std::unique_ptr<Relay> relay(static_cast<Relay *>(data));
        relay->Forget(env);
    }

    void Forget(napi_env env)
    {
        napi_delete_reference(env, onText_);
        if (onEnd_ != nullptr) {
            napi_delete_reference(env, onEnd_);
        }
    }

    napi_ref onText_ = nullptr;
    napi_ref onEnd_ = nullptr;
    napi_threadsafe_function function_ = nullptr;
};

napi_value TunnelStart(napi_env env, napi_callback_info info)
{
    const Arguments<2> given(env, info);
    const tunnel::Library *library = tunnel::Load();
    Relay *relay = library == nullptr ? nullptr : Relay::Create(env, given.values[1], nullptr);
    if (relay == nullptr) {
        return Boolean(env, false);
    }
    const bool started = library->start(
        TextOf(env, given.values[0]).c_str(),
        [](void *context, const char *ask) { return static_cast<Relay *>(context)->Text(ask); }, relay);
    if (!started) {
        relay->Release();
    }
    return Boolean(env, started);
}

napi_value TunnelTell(napi_env env, napi_callback_info info)
{
    const Arguments<1> given(env, info);
    const tunnel::Library *library = tunnel::Load();
    if (library != nullptr) {
        library->tell(TextOf(env, given.values[0]).c_str());
    }
    return nullptr;
}

// The system closes its own number when the VPN is destroyed, and the core closes what it is given.
napi_value CopyDescriptor(napi_env env, napi_callback_info info)
{
    const Arguments<1> given(env, info);
    return Number(env, fcntl(static_cast<int>(NumberOf(env, given.values[0])), F_DUPFD_CLOEXEC, 0));
}

napi_value TunnelsItself(napi_env env, napi_callback_info info)
{
    const Arguments<2> given(env, info);
    return Boolean(env, exclusion::TunnelsItself(TextsOf(env, given.values[0]), TextsOf(env, given.values[1])));
}

std::unique_ptr<alive::Server> server;

napi_value ServeAlive(napi_env env, napi_callback_info info)
{
    const Arguments<3> given(env, info);
    Relay *relay = server == nullptr ? Relay::Create(env, given.values[2], nullptr) : nullptr;
    if (relay == nullptr) {
        return Boolean(env, false);
    }
    // Kept for the life of the process, as the run is.
    server = alive::Server::Listen(TextOf(env, given.values[0]), TextOf(env, given.values[1]),
                                   [relay](const std::string &line) { relay->Text(line); });
    if (server == nullptr) {
        relay->Release();
    }
    return Boolean(env, server != nullptr);
}

napi_value SayAlive(napi_env env, napi_callback_info info)
{
    const Arguments<1> given(env, info);
    if (server != nullptr) {
        server->Say(TextOf(env, given.values[0]));
    }
    return nullptr;
}

struct Watch {
    Relay *relay;
    std::unique_ptr<alive::Client> client;
};

std::map<int64_t, Watch> watches;
int64_t lastWatch = 0;

napi_value WatchAlive(napi_env env, napi_callback_info info)
{
    const Arguments<3> given(env, info);
    Relay *relay = Relay::Create(env, given.values[1], given.values[2]);
    if (relay == nullptr) {
        return Number(env, 0);
    }
    auto client = alive::Client::Connect(
        TextOf(env, given.values[0]), [relay](const std::string &line) { relay->Text(line); },
        [relay] { relay->End(); });
    if (client == nullptr) {
        relay->Release();
        return Number(env, 0);
    }
    watches.emplace(++lastWatch, Watch{relay, std::move(client)});
    return Number(env, lastWatch);
}

napi_value TellAlive(napi_env env, napi_callback_info info)
{
    const Arguments<2> given(env, info);
    const auto watch = watches.find(NumberOf(env, given.values[0]));
    return Boolean(env, watch != watches.end() && watch->second.client->Say(TextOf(env, given.values[1])));
}

napi_value DropAlive(napi_env env, napi_callback_info info)
{
    const Arguments<1> given(env, info);
    const auto watch = watches.find(NumberOf(env, given.values[0]));
    if (watch != watches.end()) {
        // Its thread is joined first, so nothing posts to the relay after its release.
        watch->second.client.reset();
        watch->second.relay->Release();
        watches.erase(watch);
    }
    return nullptr;
}

napi_value Init(napi_env env, napi_value exports)
{
#define FUNCTION(name, function) {name, nullptr, function, nullptr, nullptr, nullptr, napi_default, nullptr}
    const napi_property_descriptor functions[] = {
        FUNCTION("tunnelStart", TunnelStart),     FUNCTION("tunnelTell", TunnelTell),
        FUNCTION("copyDescriptor", CopyDescriptor), FUNCTION("tunnelsItself", TunnelsItself),
        FUNCTION("serveAlive", ServeAlive),       FUNCTION("sayAlive", SayAlive),
        FUNCTION("watchAlive", WatchAlive),       FUNCTION("tellAlive", TellAlive),
        FUNCTION("dropAlive", DropAlive),
    };
#undef FUNCTION
    napi_define_properties(env, exports, sizeof(functions) / sizeof(functions[0]), functions);
    return exports;
}

napi_module bridge{1, 0, nullptr, Init, "flclash", nullptr, {}};

}  // namespace

extern "C" __attribute__((constructor)) void RegisterFlclash()
{
    napi_module_register(&bridge);
}
