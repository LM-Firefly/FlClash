#include "exclusion.h"

#include <arpa/inet.h>
#include <array>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <netinet/in.h>
#include <optional>
#include <sys/socket.h>
#include <unistd.h>

namespace exclusion {
namespace {

struct Network {
    int family;
    std::array<uint8_t, 16> bytes;
    int prefix;

    size_t Length() const { return family == AF_INET ? 4 : 16; }

    bool Covers(const Network &other) const
    {
        if (family != other.family) {
            return false;
        }
        const size_t whole = static_cast<size_t>(prefix) / 8;
        const int rest = prefix % 8;
        if (std::memcmp(bytes.data(), other.bytes.data(), whole) != 0) {
            return false;
        }
        const auto mask = static_cast<uint8_t>(0xff00 >> rest);
        return rest == 0 || (bytes[whole] & mask) == (other.bytes[whole] & mask);
    }

    std::string Text() const
    {
        char text[INET6_ADDRSTRLEN];
        return inet_ntop(family, bytes.data(), text, sizeof(text)) == nullptr ? "" : text;
    }
};

std::optional<Network> Parse(const std::string &cidr)
{
    const size_t slash = cidr.find('/');
    const std::string address = cidr.substr(0, slash);
    Network network{address.find(':') == std::string::npos ? AF_INET : AF_INET6, {}, 0};
    if (inet_pton(network.family, address.c_str(), network.bytes.data()) != 1) {
        return std::nullopt;
    }
    const int longest = static_cast<int>(network.Length()) * 8;
    network.prefix = slash == std::string::npos ? longest : std::atoi(cidr.c_str() + slash + 1);
    if (network.prefix < 0 || network.prefix > longest) {
        return std::nullopt;
    }
    return network;
}

}  // namespace

std::string DestinationIn(const std::vector<std::string> &routes, const std::string &address)
{
    const auto own = Parse(address);
    if (!own) {
        return "";
    }
    const auto known = Parse(own->family == AF_INET ? "1.1.1.1" : "2606:4700:4700::1111");
    std::string within;
    for (const auto &text : routes) {
        auto route = Parse(text);
        if (!route || route->family != own->family) {
            continue;
        }
        if (route->Covers(*known)) {
            return known->Text();
        }
        if (route->prefix < static_cast<int>(route->Length()) * 8) {
            route->bytes[route->Length() - 1] |= 1;
        }
        if (within.empty()) {
            within = route->Text();
        }
    }
    return within;
}

std::string SystemSourceOf(const std::string &destination)
{
    const auto target = Parse(destination);
    if (!target) {
        return "";
    }
    sockaddr_storage peer{};
    socklen_t length;
    if (target->family == AF_INET) {
        auto &v4 = reinterpret_cast<sockaddr_in &>(peer);
        v4.sin_family = AF_INET;
        v4.sin_port = htons(53);
        std::memcpy(&v4.sin_addr, target->bytes.data(), 4);
        length = sizeof(v4);
    } else {
        auto &v6 = reinterpret_cast<sockaddr_in6 &>(peer);
        v6.sin6_family = AF_INET6;
        v6.sin6_port = htons(53);
        std::memcpy(&v6.sin6_addr, target->bytes.data(), 16);
        length = sizeof(v6);
    }
    const int fd = socket(target->family, SOCK_DGRAM, 0);
    if (fd < 0) {
        return "";
    }
    fcntl(fd, F_SETFD, FD_CLOEXEC);
    std::string source;
    sockaddr_storage local{};
    socklen_t size = sizeof(local);
    if (connect(fd, reinterpret_cast<sockaddr *>(&peer), length) == 0 &&
        getsockname(fd, reinterpret_cast<sockaddr *>(&local), &size) == 0) {
        char text[INET6_ADDRSTRLEN];
        const void *bytes = local.ss_family == AF_INET
                                ? static_cast<const void *>(&reinterpret_cast<sockaddr_in &>(local).sin_addr)
                                : static_cast<const void *>(&reinterpret_cast<sockaddr_in6 &>(local).sin6_addr);
        if (inet_ntop(local.ss_family, bytes, text, sizeof(text)) != nullptr) {
            source = text;
        }
    }
    close(fd);
    return source;
}

bool TunnelsItself(const std::vector<std::string> &addresses, const std::vector<std::string> &routes,
                   const SourceOf &sourceOf)
{
    for (const auto &text : addresses) {
        const auto address = Parse(text);
        const std::string destination = DestinationIn(routes, text);
        // A destination without a route has no source either, which says nothing.
        if (address && !destination.empty() && sourceOf(destination) == address->Text()) {
            return true;
        }
    }
    return false;
}

}  // namespace exclusion
