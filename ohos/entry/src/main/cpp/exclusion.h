#pragma once

#include <functional>
#include <string>
#include <vector>

namespace exclusion {

using SourceOf = std::function<std::string(const std::string &destination)>;

std::string SystemSourceOf(const std::string &destination);

std::string DestinationIn(const std::vector<std::string> &routes, const std::string &address);

// Whether this process's own sockets would enter the tunnel; found without sending a packet.
bool TunnelsItself(const std::vector<std::string> &addresses, const std::vector<std::string> &routes,
                   const SourceOf &sourceOf = SystemSourceOf);

}  // namespace exclusion
