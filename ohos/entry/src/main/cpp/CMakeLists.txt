cmake_minimum_required(VERSION 3.16)
project(flclash CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_library(flclash SHARED alive.cpp bridge.cpp exclusion.cpp tunnel.cpp)
# The SDK's toolchain file passes --gcc-toolchain, which its clang does not use.
target_compile_options(flclash PRIVATE -Wall -Wextra -Werror -Wno-unused-command-line-argument)
target_link_libraries(flclash PRIVATE libace_napi.z.so libhilog_ndk.z.so dl)
