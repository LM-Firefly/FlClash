#include "alive.h"

#include <cerrno>
#include <cstring>
#include <fcntl.h>
#include <map>
#include <mutex>
#include <poll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <thread>
#include <unistd.h>
#include <vector>

namespace alive {
namespace {

constexpr size_t MAX_LINE = 4096;

bool AddressOf(const std::string &path, sockaddr_un &address)
{
    address = {};
    address.sun_family = AF_UNIX;
    if (path.empty() || path.size() >= sizeof(address.sun_path)) {
        return false;
    }
    std::memcpy(address.sun_path, path.c_str(), path.size() + 1);
    return true;
}

int NewSocket()
{
    const int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd >= 0) {
        fcntl(fd, F_SETFD, FD_CLOEXEC);
        fcntl(fd, F_SETFL, O_NONBLOCK);
    }
    return fd;
}

// A peer that does not read a few short lines is as good as gone.
bool Send(int fd, const std::string &line)
{
    const std::string text = line + "\n";
#ifdef MSG_NOSIGNAL
    constexpr int flags = MSG_NOSIGNAL;
#else
    constexpr int flags = 0;
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof(on));
#endif
    return send(fd, text.data(), text.size(), flags) == static_cast<ssize_t>(text.size());
}

// False once the peer is gone.
bool Receive(int fd, std::string &held, std::vector<std::string> &lines)
{
    char buffer[1024];
    for (;;) {
        const ssize_t got = recv(fd, buffer, sizeof(buffer), 0);
        if (got < 0 && errno == EINTR) {
            continue;
        }
        if (got < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
            return true;
        }
        if (got <= 0) {
            return false;
        }
        held.append(buffer, static_cast<size_t>(got));
        for (size_t end = held.find('\n'); end != std::string::npos; end = held.find('\n')) {
            lines.push_back(held.substr(0, end));
            held.erase(0, end + 1);
        }
        if (held.size() > MAX_LINE) {
            return false;
        }
    }
}

struct Waker {
    int read = -1;
    int write = -1;

    bool Open()
    {
        int ends[2];
        if (pipe(ends) != 0) {
            return false;
        }
        read = ends[0];
        write = ends[1];
        fcntl(read, F_SETFD, FD_CLOEXEC);
        fcntl(write, F_SETFD, FD_CLOEXEC);
        return true;
    }

    void Wake() const
    {
        const char byte = 0;
        while (::write(write, &byte, 1) < 0 && errno == EINTR) {
        }
    }

    ~Waker()
    {
        if (read >= 0) {
            close(read);
            close(write);
        }
    }
};

}  // namespace

struct Server::State {
    int listener = -1;
    std::string greeting;
    OnLine onLine;
    Waker waker;
    std::mutex lock;
    std::map<int, std::string> clients;
    std::thread thread;

    ~State()
    {
        if (thread.joinable()) {
            waker.Wake();
            thread.join();
        }
        for (const auto &[fd, held] : clients) {
            close(fd);
        }
        if (listener >= 0) {
            close(listener);
        }
    }

    void Accept()
    {
        for (int fd = accept(listener, nullptr, nullptr); fd >= 0; fd = accept(listener, nullptr, nullptr)) {
            fcntl(fd, F_SETFD, FD_CLOEXEC);
            fcntl(fd, F_SETFL, O_NONBLOCK);
            std::lock_guard<std::mutex> guard(lock);
            if (Send(fd, greeting)) {
                clients.emplace(fd, std::string());
            } else {
                close(fd);
            }
        }
    }

    void Serve(int fd)
    {
        std::vector<std::string> lines;
        {
            std::lock_guard<std::mutex> guard(lock);
            const auto client = clients.find(fd);
            if (client == clients.end()) {
                return;
            }
            if (!Receive(fd, client->second, lines)) {
                close(fd);
                clients.erase(client);
            }
        }
        for (const auto &line : lines) {
            onLine(line);
        }
    }

    void Run()
    {
        for (;;) {
            std::vector<pollfd> polled{{waker.read, POLLIN, 0}, {listener, POLLIN, 0}};
            {
                std::lock_guard<std::mutex> guard(lock);
                for (const auto &[fd, held] : clients) {
                    polled.push_back({fd, POLLIN, 0});
                }
            }
            if (poll(polled.data(), static_cast<nfds_t>(polled.size()), -1) < 0) {
                if (errno == EINTR) {
                    continue;
                }
                return;
            }
            if (polled[0].revents != 0) {
                return;
            }
            for (size_t index = 2; index < polled.size(); index++) {
                if (polled[index].revents != 0) {
                    Serve(polled[index].fd);
                }
            }
            if (polled[1].revents != 0) {
                Accept();
            }
        }
    }
};

Server::Server(std::unique_ptr<State> state) : state_(std::move(state)) {}

Server::~Server() = default;

std::unique_ptr<Server> Server::Listen(const std::string &path, std::string greeting, OnLine onLine)
{
    sockaddr_un address;
    auto state = std::make_unique<State>();
    if (!AddressOf(path, address) || !state->waker.Open()) {
        return nullptr;
    }
    struct stat found;
    if (lstat(path.c_str(), &found) == 0 && (!S_ISSOCK(found.st_mode) || unlink(path.c_str()) != 0)) {
        return nullptr;
    }
    state->listener = NewSocket();
    if (state->listener < 0 || bind(state->listener, reinterpret_cast<sockaddr *>(&address), sizeof(address)) != 0 ||
        chmod(path.c_str(), S_IRUSR | S_IWUSR) != 0 || listen(state->listener, 4) != 0) {
        return nullptr;
    }
    state->greeting = std::move(greeting);
    state->onLine = std::move(onLine);
    State *running = state.get();
    state->thread = std::thread([running] { running->Run(); });
    return std::unique_ptr<Server>(new Server(std::move(state)));
}

void Server::Say(const std::string &line)
{
    std::lock_guard<std::mutex> guard(state_->lock);
    for (const auto &[fd, held] : state_->clients) {
        if (!Send(fd, line)) {
            // Its thread sees the end and drops it.
            shutdown(fd, SHUT_RDWR);
        }
    }
}

struct Client::State {
    int fd = -1;
    OnLine onLine;
    std::function<void()> onClosed;
    Waker waker;
    std::thread thread;

    ~State()
    {
        if (thread.joinable()) {
            waker.Wake();
            thread.join();
        }
        if (fd >= 0) {
            close(fd);
        }
    }

    void Run()
    {
        std::string held;
        for (bool open = true; open;) {
            pollfd polled[]{{waker.read, POLLIN, 0}, {fd, POLLIN, 0}};
            if (poll(polled, 2, -1) < 0 && errno == EINTR) {
                continue;
            }
            if (polled[0].revents != 0) {
                return;
            }
            std::vector<std::string> lines;
            open = Receive(fd, held, lines);
            for (const auto &line : lines) {
                onLine(line);
            }
        }
        onClosed();
    }
};

Client::Client(std::unique_ptr<State> state) : state_(std::move(state)) {}

Client::~Client() = default;

// Both callbacks run on the client's thread, `onClosed` last and not after the destructor.
std::unique_ptr<Client> Client::Connect(const std::string &path, OnLine onLine, std::function<void()> onClosed)
{
    sockaddr_un address;
    auto state = std::make_unique<State>();
    if (!AddressOf(path, address) || !state->waker.Open()) {
        return nullptr;
    }
    state->fd = NewSocket();
    if (state->fd < 0 || connect(state->fd, reinterpret_cast<sockaddr *>(&address), sizeof(address)) != 0) {
        return nullptr;
    }
    state->onLine = std::move(onLine);
    state->onClosed = std::move(onClosed);
    State *running = state.get();
    state->thread = std::thread([running] { running->Run(); });
    return std::unique_ptr<Client>(new Client(std::move(state)));
}

bool Client::Say(const std::string &line)
{
    return Send(state_->fd, line);
}

}  // namespace alive
