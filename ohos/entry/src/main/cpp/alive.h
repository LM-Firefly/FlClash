#pragma once

#include <functional>
#include <memory>
#include <string>

// The kernel closes this socket with the extension's process: its end tells the app of that.
namespace alive {

using OnLine = std::function<void(const std::string &line)>;

class Server {
public:
    static std::unique_ptr<Server> Listen(const std::string &path, std::string greeting, OnLine onLine);
    ~Server();
    void Say(const std::string &line);

private:
    struct State;
    explicit Server(std::unique_ptr<State> state);
    std::unique_ptr<State> state_;
};

class Client {
public:
    static std::unique_ptr<Client> Connect(const std::string &path, OnLine onLine, std::function<void()> onClosed);
    ~Client();
    bool Say(const std::string &line);

private:
    struct State;
    explicit Client(std::unique_ptr<State> state);
    std::unique_ptr<State> state_;
};

}  // namespace alive
