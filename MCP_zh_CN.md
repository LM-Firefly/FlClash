# 让 AI 助手使用 FlClash

[English](MCP.md) · **简体中文**

FlClash 可以回答本机或其他设备上的 AI 助手：现在在跑什么、某个地址命中哪条规则、连接为什么失败；也能启停、切换节点、配置和模式、
更新订阅和规则集。用的是 [Model Context Protocol](https://modelcontextprotocol.io)（MCP）。

iPhone 和鸿蒙版只在 VPN 开着时应答。除了启动都能做，其中一部分要打开 FlClash，见[在 iPhone 和鸿蒙上](#在-iphone-和鸿蒙上)。

## 打开

1. 进入 **工具 > MCP**（电脑上是 **工具 > CLI & AI**），打开 **MCP**。默认是关着的。
2. 助手在其他设备上时，再打开 **允许局域网**，安卓询问“附近的设备”权限时选允许；要让 Tailscale 网络里的设备连接，打开
   **允许 Tailscale**。两个都关着时，只有本机上的应用能连接。

另一台设备要能连到这台，例如在同一个 Wi-Fi 下，或者经过 Tailscale。开关或端口旁边出现警告图标时，其他设备连不上，点它看原因。

拿到令牌的人都能查看访问记录、启停、切换节点、配置和模式、关闭连接；打开 **信任来源** 后，还能看到密钥和 HTTP 抓包内容，
改配置、规则、模块、脚本、节点和策略组。
连接不加密。只在信任的网络中打开 **允许局域网**；令牌泄露时重新生成，旧的会立刻失效。

## 接入

点 **接入**，选客户端、要用的地址和那台电脑的系统。Claude Code 和 Codex 各有两条命令，在那台电脑上运行：

1. 第一条会提示输入令牌，把它存成变量，按你用的 shell 放在 `~/.zshrc` 或 `~/.bashrc`，Windows 上放在用户变量里。那里存的是
   明文，命令会把这个文件改成只有你能读；命令本身不含令牌，所以命令历史里没有。
2. 第二条添加这个服务。客户端只记变量名，所以要从第一步之后新开的终端启动它。

重新生成令牌后，再做一次第一步就行，不用重新添加。

其他客户端选 **其他**：可以直接填地址、类型 Streamable HTTP 和令牌，也可以把给出的一段写进配置文件。

服务的名称按平台来，例如 `flc-ios`、`flc-mac`，变量名跟着它，例如 `FLC_IOS_TOKEN`。接入第二台同平台的设备时，要在运行第一步之前就把两条
命令里的名称和变量名改掉，否则它的令牌会盖掉第一台的，第一台就连不上了。

## 能做什么

iPhone 和鸿蒙版除 `start` 外都有。

| 用途 | 工具 |
| --- | --- |
| 状态 | `status`、`list_profiles`、`list_proxies`、`search_rules`、`match_rule`、`traffic` |
| 看内容 | `read_profile`、`list_items`、`list_added_rules`、`list_modules`、`read_module` |
| 记录 | `list_connections`、`list_requests`、`list_dns_queries`、`list_logs` |
| HTTP 抓包 | `list_captures`、`read_capture`、`switch_capture` |
| 操作 | `start`、`stop`、`set_mode`、`use_profile`、`update_profiles`、`update_rule_sets`、`use_proxy`、`test_proxies`、`close_connections`、`clear_dns_cache` |
| 排查 | `diagnose` |
| 改设置 | `switch_core_logs`；电脑上还有 `switch_tun` 和 `switch_system_proxy` |
| 改规则 | `add_rule`、`change_rule`、`move_rule`、`delete_rule`、`switch_rule`、`add_rule_set` |
| 改模块 | `add_module`、`edit_module`、`switch_module`、`delete_module` |
| 改配置 | `edit_profile`、`manage_profiles` |
| 改脚本、节点、策略组 | `edit_item` |

打开 **信任来源** 之前，改设置和修改类的工具、`read_capture` 和 `switch_capture` 会被拒绝。各处的链接都会缩短，隐藏的内容也搜不到。另外：

- `read_profile` 会隐藏密码、密钥、订阅链接和注释。
- `list_items` 在节点和策略组里隐藏同样的内容，不给脚本原文。
- `list_captures` 只给请求的域名、`?` 之前的路径、方法、状态码、大小和耗时。
- `diagnose` 查 Tailscale 时只给状态和设备数量。
- 模块参数只给名字。正文里没写名称的模块只给编号，因为应用里显示的名称取自它的链接。模块原文始终照原样给出。

- 修改要先经核心检查，并且助手读过之后内容没有变过，才会保存。没有撤销。
- 保存了不等于已经生效：回答里两样都有，没生效时会写原因。
- 给所有配置加的规则会在每份配置里各试一遍，配置越多越慢。
- 直接改订阅的正文，下次更新会被覆盖；用 `add_rule` 加的规则会保留。
- 助手不能打开 HTTPS 解密，不能动它的证书，也不能改 MCP 自己的设置。HTTPS 解密关着时也不能打开抓包。关闭抓包会删掉已抓的内容。
- 助手不能替 FlClash 取得 TUN 需要的权限：先在应用里打开一次 TUN。在那之前 `switch_tun` 会被拒绝，设置保持关闭。
  助手也不能退出 FlClash，那样 MCP 也会断。

## 在 iPhone 和鸿蒙上

VPN 开着时，助手随时能查看正在运行的内容、记录和 HTTP 抓包，也能切换节点、关闭连接和排查。存着的内容只有应用自己能读写：
你添加的规则、模块、脚本、节点、策略组，以及当前配置以外的配置。切换配置或模式、开关抓包、更新订阅和规则集也要经过应用。做这些时：

- 手机保持解锁，FlClash 停在屏幕上。否则什么都不会改，助手会收到提示，请你打开 FlClash。
- 改到一半离开 FlClash 或锁屏，可能已经保存，也可能没有。助手会收到提示，先读一次现在的内容再决定；不会自动重复执行。
- 更新花的时间长时，会先回答，再接着更新。结果用 `list_items` 看，前提是 FlClash 之后没有关掉过。
- 一次请求最多 256 KB。更大的配置，助手可以用 `old_text` 每次只换一段。

## 用命令行

在电脑上，`flc` 能做的和这些工具一样，不过它是给你自己用的：内容都完整显示，不用打开 MCP，也不需要授权。`flc --help` 列出全部命令，
`--json` 的输出给脚本用。

| 工具 | `flc` |
| --- | --- |
| `status`、`start`、`stop`、`set_mode` | `status`、`start`、`stop`、`mode` |
| `switch_tun`、`switch_system_proxy`、`switch_core_logs` | `tun`、`system-proxy`、`logs on`、`logs off` |
| `list_profiles`、`use_profile`、`update_profiles`、`read_profile` | `profile`、`profile use`、`profile update`、`profile show` |
| `edit_profile`、`manage_profiles` | `profile edit`、`profile add`、`profile create`、`profile rename`、`profile delete` |
| `list_proxies`、`use_proxy`、`test_proxies` | `proxy`、`proxy use`、`proxy test` |
| `search_rules`、`match_rule` | `rule`、`rule search`、`rule match` |
| `list_added_rules`、`add_rule`、`change_rule`、`move_rule`、`delete_rule`、`switch_rule` | `rule added`、`rule add`、`rule change`、`rule move`、`rule delete`、`rule off`、`rule on` |
| `update_rule_sets`、`add_rule_set` | `rule update`、`rule sets add` |
| `list_modules`、`read_module`、`add_module`、`edit_module`、`switch_module`、`delete_module` | `module`、`module show`、`module add`、`module edit`、`module on`、`module off`、`module delete` |
| `list_items` | `script`、`node`、`group`，各带 `show`；`profile info`、`rule sets` |
| `edit_item` | `script`、`node`、`group`，各带 `add`、`edit`、`delete`；`script use` |
| `list_captures`、`read_capture`、`switch_capture` | `capture`、`capture show`、`capture body`、`capture on`、`capture off` |
| `list_connections`、`list_requests`、`close_connections` | `connections`、`requests`、`connections close` |
| `list_dns_queries`、`clear_dns_cache` | `dns`、`dns clear` |
| `diagnose` | `ip`、`dns lookup`、`tailscale` |
| `traffic`、`list_logs` | `traffic`、`logs` |

退出 FlClash 只有 `flc quit` 能做。和工具不同，`flc stop` 会同时断开已有的连接。HTTPS 解密、它的证书和 MCP 自己的设置只能在应用里改。

## 其他说明

- 助手如果是经 FlClash 上网的，停止代理、切换节点、配置或模式、关闭连接都可能让它自己断线。
- 安卓上，只有系统让 FlClash 保持运行时 MCP 才能应答，代理运行期间都可以。
- 电脑上，关掉窗口后仍能应答，退出 FlClash 后停止；代理开没开都能应答。第一次让其他设备连接时，系统的防火墙可能会问是否允许
  FlClash 接受连接。
- 这些设置只留在本机：备份里没有，恢复备份也不会打开 MCP。
- **访问统计** 按客户端、工具和小时计数，只存在本机，不记录问了什么、答了什么。
