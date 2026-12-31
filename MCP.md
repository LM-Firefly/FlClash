# Use FlClash From An AI Assistant

**English** · [简体中文](MCP_zh_CN.md)

FlClash can answer an AI assistant, on the same device or on another one: what runs, which rule an address meets, why a
connection failed. It can start and stop FlClash, switch proxies, profiles and the mode, and update subscriptions and
rule sets. It speaks the [Model Context Protocol](https://modelcontextprotocol.io) (MCP).

On an iPhone and on HarmonyOS it answers only while the VPN is on. It can do all of it there but start FlClash, some of
it only while FlClash is open; see [On An iPhone And HarmonyOS](#on-an-iphone-and-harmonyos).

## Turn It On

1. Open **Tools > MCP**, on a computer **Tools > CLI & AI**, and turn on **MCP**. It is off until you do.
2. For an assistant on another device, turn on **Allow LAN access** too, and allow access to nearby devices if Android
   asks, or **Allow Tailscale access** for the devices in your tailnet. While both are off, only apps on the same device
   can connect.

The other device has to reach this one, on the same Wi-Fi for example, or by Tailscale. A warning sign beside a switch
or the port means that others cannot connect; tap it to see why.

Whoever holds the token can view your access records, start and stop FlClash, switch proxies, profiles and the mode, and
close connections. Once you turn on **Trusted source**, they also see your keys and the HTTP you captured, and can change
your profiles, rules, modules, scripts, nodes and groups. The connection is not encrypted. Turn on **Allow LAN access**
only in networks you trust, and regenerate the token if it got out: the old one stops working at once.

## Connect

Tap **Connect a client**, and pick the client, the address it is to use and the system of its computer. For Claude Code
and Codex there are two commands to run on that computer:

1. The first asks for the token and saves it as a variable, in `~/.zshrc` or `~/.bashrc`, whichever your shell reads,
   or in the user variables of Windows. It is plain text there, and the command makes that file readable only by you.
   The command itself does not hold the token, so it is not in the history of the shell.
2. The second adds the server. The client stores only the name of the variable, so start it from a terminal opened after
   the first step.

After regenerating the token, do the first step again. The second is not needed anew.

For any other client, **Other** gives the URL, the type Streamable HTTP and the token to enter by hand, and an entry for
a configuration file.

The server is called after the platform, such as `flc-ios` or `flc-mac`, and the variable after it, `FLC_IOS_TOKEN`. For
a second device of one platform, change the name and the variable in both commands before you run the first: otherwise
its token replaces that of the first device, which can then no longer be reached.

## What It May Do

An iPhone and HarmonyOS have all of these but `start`.

| For | Tools |
| --- | --- |
| State | `status`, `list_profiles`, `list_proxies`, `search_rules`, `match_rule`, `traffic` |
| What is stored | `read_profile`, `list_items`, `list_added_rules`, `list_modules`, `read_module` |
| Records | `list_connections`, `list_requests`, `list_dns_queries`, `list_logs` |
| HTTP captures | `list_captures`, `read_capture`, `switch_capture` |
| Control | `start`, `stop`, `set_mode`, `use_profile`, `update_profiles`, `update_rule_sets`, `use_proxy`, `test_proxies`, `close_connections`, `clear_dns_cache` |
| Checks | `diagnose` |
| Settings | `switch_core_logs`; on a computer also `switch_tun` and `switch_system_proxy` |
| Editing rules | `add_rule`, `change_rule`, `move_rule`, `delete_rule`, `switch_rule`, `add_rule_set` |
| Editing modules | `add_module`, `edit_module`, `switch_module`, `delete_module` |
| Editing profiles | `edit_profile`, `manage_profiles` |
| Editing scripts, nodes and groups | `edit_item` |

Until you turn on **Trusted source**, the settings and editing tools, `read_capture` and `switch_capture` are refused. Links are cut
short wherever they appear, and what is hidden cannot be searched for. Besides:

- `read_profile` hides passwords, keys, subscription links and comments.
- `list_items` hides the same in nodes and groups, and gives no text of a script.
- `list_captures` shows no more of a request than its host, its path up to a `?`, its method, status, sizes and time.
- `diagnose` shows of Tailscale only its state and how many devices there are.
- Of a module's arguments only the names are shown. A module whose text gives no name is listed by its id alone, as its
  name in the app comes from its link. The text of a module is always shown as it is.

- A change is saved only if the Core takes it, and only if nothing else changed since the assistant read it. A rule for
  every profile is tried in each of them, which takes longer the more there are. There is no undo.
- Saved is not yet in effect: the answer tells both, and why where a change does not run.
- The next update of a subscription replaces what was edited in its text. Rules added with `add_rule` stay.
- An assistant cannot turn on HTTPS decryption, touch its certificate, or change the settings of MCP. Without HTTPS
  decryption it cannot turn on the capture either. Turning the capture off deletes what was captured.
- An assistant cannot give FlClash the permission TUN needs: turn TUN on in the app once. Until then `switch_tun` is
  refused and the setting stays off. Nor can an assistant quit FlClash, which would end MCP too.

## On An iPhone And HarmonyOS

With the VPN on, an assistant can always look at what runs, at the records and at the HTTP captures, switch proxies, close
connections and run the checks. What is stored is only within reach of the app itself: the rules you added, the modules,
scripts, nodes, groups and the profiles other than the current one. So is switching the profile or the mode, turning the
capture on or off, and updating subscriptions and rule sets. For these:

- Keep the phone unlocked with FlClash on the screen. Otherwise nothing changes, and the assistant is told to ask you to
  open FlClash.
- If you leave FlClash or lock the phone in the middle of an edit, it may have been saved or not. The assistant is told
  to read what is there before it tries again. Nothing is done twice by itself.
- An update that takes long goes on after the answer. `list_items` tells how it ended, as long as FlClash was not closed
  since.
- One request can hold 256 KB. In a larger profile, an assistant replaces a passage at a time with `old_text`.

## From The Command Line

On a computer, `flc` does the same as the tools, for you rather than for an assistant: it shows everything whole and
needs neither MCP nor a permission. `flc --help` lists its commands, and `--json` gives an answer to a script.

| Tools | `flc` |
| --- | --- |
| `status`, `start`, `stop`, `set_mode` | `status`, `start`, `stop`, `mode` |
| `switch_tun`, `switch_system_proxy`, `switch_core_logs` | `tun`, `system-proxy`, `logs on`, `logs off` |
| `list_profiles`, `use_profile`, `update_profiles`, `read_profile` | `profile`, `profile use`, `profile update`, `profile show` |
| `edit_profile`, `manage_profiles` | `profile edit`, `profile add`, `profile create`, `profile rename`, `profile delete` |
| `list_proxies`, `use_proxy`, `test_proxies` | `proxy`, `proxy use`, `proxy test` |
| `search_rules`, `match_rule` | `rule`, `rule search`, `rule match` |
| `list_added_rules`, `add_rule`, `change_rule`, `move_rule`, `delete_rule`, `switch_rule` | `rule added`, `rule add`, `rule change`, `rule move`, `rule delete`, `rule off`, `rule on` |
| `update_rule_sets`, `add_rule_set` | `rule update`, `rule sets add` |
| `list_modules`, `read_module`, `add_module`, `edit_module`, `switch_module`, `delete_module` | `module`, `module show`, `module add`, `module edit`, `module on`, `module off`, `module delete` |
| `list_items` | `script`, `node`, `group`, each with `show`; `profile info`, `rule sets` |
| `edit_item` | `script`, `node`, `group`, each with `add`, `edit`, `delete`; `script use` |
| `list_captures`, `read_capture`, `switch_capture` | `capture`, `capture show`, `capture body`, `capture on`, `capture off` |
| `list_connections`, `list_requests`, `close_connections` | `connections`, `requests`, `connections close` |
| `list_dns_queries`, `clear_dns_cache` | `dns`, `dns clear` |
| `diagnose` | `ip`, `dns lookup`, `tailscale` |
| `traffic`, `list_logs` | `traffic`, `logs` |

Only `flc` can quit FlClash: `flc quit`. Unlike the tool, `flc stop` also closes the open connections. HTTPS decryption, its certificate and the settings for MCP
are changed only in the app.

## Good To Know

- An assistant that reaches the internet through FlClash can cut itself off by stopping it, by switching the proxy, the
  profile or the mode, or by closing its connection.
- On Android MCP answers only while the system keeps FlClash alive, which it does while FlClash runs.
- On a computer it goes on after the window is closed, and stops when you exit FlClash. It answers whether the proxy
  runs or not. The first time others are let in, the firewall of the system may ask whether FlClash may take
  connections.
- These settings stay on the device: a backup does not hold them, and restoring one does not turn MCP on.
- **Access statistics** count the calls by client, tool and hour, on the device only. What was asked and answered is not
  kept.
