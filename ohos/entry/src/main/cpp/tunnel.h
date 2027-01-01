#pragma once

// `libtunnel.so`, of `services/tunnel`, which the build hook puts beside this library.
namespace tunnel {

using Ask = bool (*)(void *context, const char *ask);

struct Library {
    bool (*start)(const char *input, Ask ask, void *context);
    void (*tell)(const char *message);
};

const Library *Load();

}  // namespace tunnel
