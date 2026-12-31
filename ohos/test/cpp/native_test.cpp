#include "alive.h"
#include "exclusion.h"

#include <chrono>
#include <condition_variable>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <fcntl.h>
#include <mutex>
#include <string>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

#define CHECK(condition)                                                       \
    do {                                                                       \
        if (!(condition)) {                                                    \
            std::fprintf(stderr, "%s:%d: %s\n", __FILE__, __LINE__, #condition); \
            std::exit(1);                                                      \
        }                                                                      \
    } while (false)

namespace {

class Seen {
public:
    void Add(const std::string &line)
    {
        std::lock_guard<std::mutex> guard(lock_);
        lines_.push_back(line);
        changed_.notify_all();
    }

    bool Reaches(const std::vector<std::string> &expected)
    {
        std::unique_lock<std::mutex> guard(lock_);
        return changed_.wait_for(guard, std::chrono::seconds(5), [&] { return lines_ == expected; });
    }

private:
    std::mutex lock_;
    std::condition_variable changed_;
    std::vector<std::string> lines_;
};

std::unique_ptr<alive::Client> Watch(const std::string &path, Seen &seen)
{
    return alive::Client::Connect(
        path, [&seen](const std::string &line) { seen.Add(line); }, [&seen] { seen.Add("closed"); });
}

void NobodyListening(const std::string &path)
{
    Seen seen;
    CHECK(Watch(path, seen) == nullptr);
}

void LinesBothWays(const std::string &path)
{
    Seen heard;
    Seen first;
    Seen second;
    auto server = alive::Server::Listen(path, "hello", [&heard](const std::string &line) { heard.Add(line); });
    CHECK(server != nullptr);
    struct stat found;
    CHECK(stat(path.c_str(), &found) == 0 && (found.st_mode & 0777) == 0600);
    auto one = Watch(path, first);
    auto two = Watch(path, second);
    CHECK(first.Reaches({"hello"}) && second.Reaches({"hello"}));
    server->Say("changed");
    CHECK(first.Reaches({"hello", "changed"}) && second.Reaches({"hello", "changed"}));
    CHECK(one->Say("usage") && one->Say("standing"));
    CHECK(heard.Reaches({"usage", "standing"}));
    one.reset();
    server->Say("again");
    CHECK(second.Reaches({"hello", "changed", "again"}));
    server.reset();
    CHECK(second.Reaches({"hello", "changed", "again", "closed"}));
    CHECK(first.Reaches({"hello", "changed"}));
}

// The socket file of a killed process stays; it is no process, and the next one replaces it.
void KilledProcess(const std::string &path)
{
    int ready[2];
    CHECK(pipe(ready) == 0);
    const pid_t child = fork();
    if (child == 0) {
        auto server = alive::Server::Listen(path, "hello", [](const std::string &) {});
        const char byte = server == nullptr ? 'n' : 'y';
        write(ready[1], &byte, 1);
        pause();
        _exit(0);
    }
    char byte = 0;
    CHECK(read(ready[0], &byte, 1) == 1 && byte == 'y');
    Seen seen;
    auto client = Watch(path, seen);
    CHECK(client != nullptr && seen.Reaches({"hello"}));
    kill(child, SIGKILL);
    waitpid(child, nullptr, 0);
    CHECK(seen.Reaches({"hello", "closed"}));
    CHECK(access(path.c_str(), F_OK) == 0);
    Seen after;
    CHECK(Watch(path, after) == nullptr);
    CHECK(alive::Server::Listen(path, "hello", [](const std::string &) {}) != nullptr);
    close(ready[0]);
    close(ready[1]);
}

void NoSocketOverAFile(const std::string &path)
{
    const int file = open(path.c_str(), O_CREAT | O_WRONLY, 0600);
    CHECK(file >= 0);
    close(file);
    CHECK(alive::Server::Listen(path, "hello", [](const std::string &) {}) == nullptr);
    CHECK(access(path.c_str(), F_OK) == 0);
    unlink(path.c_str());
}

void Exclusion()
{
    using exclusion::DestinationIn;
    using exclusion::TunnelsItself;
    const std::vector<std::string> addresses{"198.18.0.1/30", "fdfe:dcba:9876::1/126"};
    const std::vector<std::string> all{"0.0.0.0/0", "::/0"};
    CHECK(DestinationIn(all, addresses[0]) == "1.1.1.1");
    CHECK(DestinationIn(all, addresses[1]) == "2606:4700:4700::1111");
    CHECK(DestinationIn({"0.0.0.0/1", "128.0.0.0/1"}, addresses[0]) == "1.1.1.1");
    CHECK(DestinationIn({"203.0.113.0/24", "198.18.0.2/32"}, addresses[0]) == "203.0.113.1");
    CHECK(DestinationIn({"198.18.0.2/32"}, addresses[0]) == "198.18.0.2");
    CHECK(DestinationIn({"0.0.0.0/0"}, addresses[1]).empty());

    CHECK(TunnelsItself(addresses, all, [](const std::string &) { return "198.18.0.1"; }));
    CHECK(TunnelsItself(addresses, all, [](const std::string &to) {
        return to == "1.1.1.1" ? "192.168.1.2" : "fdfe:dcba:9876::1";
    }));
    CHECK(!TunnelsItself(addresses, all, [](const std::string &) { return "192.168.1.2"; }));
    CHECK(!TunnelsItself(addresses, all, [](const std::string &) { return ""; }));
    CHECK(!TunnelsItself(addresses, {}, [](const std::string &) { return "198.18.0.1"; }));
    CHECK(exclusion::SystemSourceOf("127.0.0.1") == "127.0.0.1");
}

}  // namespace

int main()
{
    char directory[] = "/tmp/flclash-ohos-XXXXXX";
    CHECK(mkdtemp(directory) != nullptr);
    const std::string path = std::string(directory) + "/alive.sock";
    NobodyListening(path);
    LinesBothWays(path);
    KilledProcess(path);
    unlink(path.c_str());
    NoSocketOverAFile(path);
    Exclusion();
    rmdir(directory);
    std::puts("ok");
}
