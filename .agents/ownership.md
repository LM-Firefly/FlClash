# Who Owns What

FlClash has several layers in several languages. This file says which of them a piece of work belongs to and how they
talk to each other; [architecture.md](architecture.md) says how each one works. Decide the owner before writing code,
and name it in the design or the commit of a change that adds a decision, a stored value or a call between layers.

Another file that names a different owner is wrong or this one is: read the code, and correct the wrong one in the same
change. Code that breaks a rule here is either listed under Exceptions or a defect.

## The Layers

| Layer | Where | Owns | Never |
| --- | --- | --- | --- |
| Core | `concord/` | Traffic: reading a config, the rules, nodes, DNS, TUN, MITM, and what is true of them now | Knows the user's wishes, the app's settings or database, or the name of its host |
| Host | `services/host` | Every decision that must hold with no window open: the settings, the database and the files its rows name, making the config, whether the Core runs, and the requests the app makes on its own | Handles a connection of the user's, or decides how a page looks |
| Helper | `services/helper` | Starting the Core with the rights of a TUN, on Windows and Linux | Decides when one is wanted |
| `tunnel` | `services/tunnel` | What on-demand rules say of a network, and the steps in which Android's VPN is set up and taken down, both for the host too; on iOS and HarmonyOS, how the VPN is set up and taken down, and the run of its extension, which may have no app | Touches a setting, a subscription or the database, or decides whether to run |
| `bridge` | `plugins/bridge` | The way from Dart and Kotlin to the host, and native code only the interface needs: window, fonts, editor | Decides anything about the app |
| The system's side | Kotlin, Swift, ArkTS, the desktop runners | Platform templates (App And System) | Keeps a setting, or judges whether something should be done |
| Interface | `lib/` | Pages, input, motion, wording, and what a page needs only while it is open | Keeps a second copy of a decision or of stored data |

Dart and Kotlin never open the database, and the host never opens a socket for the user's traffic. On desktops and
Android it listens for MCP (`services/host/src/mcp`), which takes requests about the app and no traffic of the user's.
On iOS and HarmonyOS `tunnel` does, as only the extension is there for as long as the VPN is.

## The Rules

1. **What must be right with no interface belongs to the host.** Ask whether the tray, a tile, a timer or a start at
   login needs the same answer. If any does, or two pages do, the host gives it.
2. **Stored data has one writer.** Everyone else reads it from a topic or a query and asks for a change with a command.
3. **The host knows what is wanted, the Core knows what is so.** Neither keeps a copy of the other's half.
4. **`bridge`, the Helper and the system's side carry out and report.** One that has to choose is given the choice as a
   parameter. A fact such as a permission is reported as it is; what follows from it is the host's or `tunnel`'s.
5. **The interface may show a result early, and the host's answer replaces it.** `HostCache` does this for edits. A
   check in Dart may warn while the user types; whether something is saved or applied is the host's answer.
6. **What a config, module, rule set or share link means is the Core's to say.** Its crates parse them, and the host
   links those or asks the Core. Dart reads YAML only to show or edit it, and never to judge whether it is valid.

## Host And Core

| Question | Core | Host |
| --- | --- | --- |
| Start, stop, restart | Carries out `engine.start` and `engine.stop`, and keeps no record of intent | Holds the user's wish (`Listening`, on Android too), takes the latest of several, and decides whether to try again |
| Config | Loads the file it is given, says what is wrong with it, and falls back to an empty one | Makes the whole file from the profile, the script and the settings, and gives its path and digest |
| A setting changed | Applies `config.patch` or `config.apply` | Decides which of the two, and when ([setting-changes.md](setting-changes.md)) |
| Picks and settings a dashboard changed | Numbers the changes with `seq` and tells them | Saves them, and builds the next apply from its own copy |
| Is it running, which nodes, delays, faults | The only source | Passes it on in the topic `run`, with what the user is told of it |
| Files in its home | Its saved apply, the MITM CA and captures, geo databases, and what providers and modules made it fetch | The profiles, scripts, modules and rule sets a row names; deletes the Core's files only when the user clears the data |
| Downloads | What a config or a module names: providers, geo databases, a module's scripts and other files | What the app keeps: subscriptions, app-level rule sets, a module's own text, icons, backups |
| Errors | A typed kind and the facts | Whether to go on, and what the user is told |

- The Core answers for any host. What only FlClash wants is built in the host, not added to the Core with a flag.
- The host checks only what it can know itself. What filters, providers and a running group come to is left to the Core,
  which reports it as an error or an event.
- The apply the Core saves is for a start without the app. It is a copy; the host's settings win at the next apply.
  On phones the host alone keeps a hash of the last one accepted (`run/replay.rs`), and by it sends no config twice.
- What the Core needs of the system in its own process, it asks for through the callbacks its embedding declares
  (`protect`, who owns a connection), never through the host.
- A change of the Core's protocol and what uses it here land together. Concord's own side of this boundary is Boundary
  With The Host in `concord/.agents/project.md`, and its layers inside are its own.

## Calling The Core From Dart

`Relay` passes on only the methods that `services/host/src/relay.rs` lists, and answers the others with an error that
names the method. What the call leaves behind decides whether it is listed:

- **Straight to the Core (`DIRECT`):** reads, subscriptions, and actions that are over once answered: closing
  connections, clearing the DNS cache, releasing memory. Writing to a store that belongs to the Core alone, and that it
  writes to anyway while it runs, leaves nothing behind: a script's own store is one.
- **Answered by whoever has the config (`EITHER`):** what the host can also say or do itself while no Core runs. A
  probe whose answer several pages or the host use is the host's to run.
- **Through a host command:** whatever leaves a file, a login or a setting behind, or changes what runs now or next. It
  is in neither list.

`test/core/api/contract_test.dart` fails when Dart calls a method that is in no list, or a list has one that Dart does
not call. A method the host takes over leaves its list with the change that does it.

## Host And App

- A command says what the user wants, not which steps to take, and names only the fields it changes.
- State comes as a whole topic with its revision. An event is only for what happens once, such as a notice.
- A command that starts something lasting answers when the outcome is known, or names the topic that shows it. No tap
  ends with neither a result nor an error.
- An error carries a kind the interface can word. Nothing reads the text of a message to decide something.
- Wording belongs to who shows it. The host words only what appears without a page: the tray, notifications and
  `notices`, from the same `arb/` files.
- A name or default both sides must know is held to one sample that both test suites read (`services/host/tests/`), or
  written for Dart from the type of the host (`lib/host/generated/`). A new one with neither is not finished.
- A module whose commands are in `commands!` and whose topic is a `Topic` is written for Dart. What a page needs beyond
  the generated types is an extension on them, never a second type.
- A client without the app's pages, such as the command line, asks with `query.*` and the actions beside them
  (`engine/query.rs`), and changes what is stored with `asked.*` (`engine/asked/`). `asked!` has a row for each of both.
  The host names each field it gives and finds what a name stands for; the client only prints. MCP uses the same
  commands: `services/query/src/offered.rs` has a row for each, with its tool, and tests hold the command line and MCP
  to it. Who asks decides whether links are cut short, in one place on the way out. What the extension answers alike
  comes from the same `services/query`, which depends on neither MCP nor the host.
- MCP is such a client inside the host, and the only one on a phone. It asks by the same commands and hides the
  secrets of a profile, until its setting that allows editing shows them too. Its token and switch belong to the device:
  no backup has them. On a desktop it stands beside the command line, which its switch does not touch.
- `asked` edits by the app's own commands on rows (`asked/writing.rs`), once the Core took the config with the edit in
  it. The turn of the state that stores it also decides whether the assistant still may, that nothing changed since it
  was read, and that what it refers to is still there. The user at the command line needs no permission. Nothing else
  applies such an edit, so `asked` asks for that as well.
- On iOS and HarmonyOS the extension answers MCP from its Core. What only the app has, the host leaves in the shared directory
  (`services/host/src/handed.rs`), its secrets hidden by the same rule, and takes away when MCP is turned off. What the
  extension was asked and how each call ended it leaves there as files, which the host alone stores. The shapes of both
  are in `services/mcp/src/handed.rs`.
- What an assistant wants of the database there, the extension passes on to the host (`mcp/errands.rs`) while Dart tells
  that the app is seen (`ui.shown`), and otherwise refuses. The host judges the token and the right to edit by itself and
  decides as on Android; the extension keeps nothing for later and sends nothing twice. Switching the profile or the
  mode, turning the capture on or off and updates go the same way. An update may answer that it started; how it ended
  only the app knows, and once the app is gone nobody does.
- Both ends come from one build, so these calls carry no compatibility code. Files the host stores do.

## App And System

The system's side is a platform template: entry classes, system calls, arguments passed on, as any app would write them,
with what must be released before a callback returns. What takes FlClash's rules to write is `tunnel`'s or the host's.

| Platform | Entry files | Template there | Decided by |
| --- | --- | --- | --- |
| Android | `VpnService.kt`, `ProxyService.kt`, `TileService.kt`, the receivers, `plugins/system` | Services, permissions, tiles, installer; `onRevoke` and `onDestroy` release at once | The host, with the steps of `tunnel`, and Kotlin still (Exceptions) |
| iOS | `PacketTunnelProvider.swift`, `TunnelPlugin.swift`, `ios/Widget`, `plugins/system` | The provider, the VPN configuration and its on-demand rules, the network read below it, the Control Center switch | `tunnel` in the extension; the host, and Swift still (Exceptions), in the app |
| HarmonyOS | `VpnAbility.ets`, `TunnelPlugin.ets`, `plugins/system` | The ability, the VPN connection, the background task | `tunnel` in the extension; the host and `TunnelWatch.ts` in the app |
| Desktop | The `macos`, `windows` and `linux` runners, `plugins/bridge` | The window, the single instance, opened links | The host |

- What only a page needs, such as picking a file or asking for a permission, Dart asks of the system's side.
- What is needed with no page open, the host asks for itself: in Rust on the desktop, through `HostLink` on Android,
  where a topic says what is wanted and Kotlin answers with commands, as `ground` does.
- The Android service and the extensions speak to the Core directly about what only they hold: the TUN's descriptor, the
  network under it and the memory left. The Android service also has the Core close its idle connections as the system
  dozes. Nothing else goes that way.
- A certificate is installed by the host on the desktop, and on phones by the system's side, where the system leads the
  user through it. Whether decryption is on, and with which certificate, is the host's everywhere.

## Exceptions

A row needs a reason and says when it ends. No row is a pattern for new code.

| What | Why | Ends |
| --- | --- | --- |
| On iOS and HarmonyOS, Dart starts and stops the extension (`TunnelRun`) and offers its restart | Only the app may ask the system. The host makes the config and is told what was asked and what runs | Stays |
| The extension there starts, follows the network and counts usage by itself, in `services/tunnel` | The system may run it with no app, and so no host | Stays |
| Native code still judges some things. Android: whether a service is kept, that a developer build reads no name of a Wi-Fi (`ServiceState.kt`), a start's wait of up to a second for the network to be told, which change of the default network counts, the DNS under the VPN, and the words of the tile and the pause notice. iOS: what the Control Center switch does with a run on demand, and whether a change of the rules starts or stops one (`TunnelSwitch.swift`, `OnDemand.swift`), and that the first rules of a process start and stop nothing (`TunnelManager.swift`). HarmonyOS: whether a tunnel takes this app in, and the VPN's state. Every phone: the Core's memory level | Older than this rule | Each as it moves into `services/tunnel` or the host |
| Kotlin decides which files the document provider hides (`FilesProvider.kt`) and which installed apps are Chinese (`PackageResolver.kt`) | The system asks while no host may be there, and every app's class names are too much to pass on | Stays |
| On phones, Dart keeps the lists of connections, DNS queries and log lines (`CoreRecords`) | They are only looked at in the app; `services/host/tests/records.json` holds both sides to one outcome. On Android the host keeps its own (`Engine::seen`) while MCP is on | Stays |
| On Android the service reads `traffic.watch` from the Core for the speed in its notification | It draws the number as it is, with no app too, and decides nothing by it | Stays |
| `BootGuard` keeps its own record on Android | It judges whether the interface came up, which only the interface knows | Stays |
| Dart puts the geo databases the app ships into the Core's home where there are none | They are Flutter assets, which only the app reads | Stays |
| Dialer loops are also found in Dart | Warns while the user edits, and keeps a group in such a loop from being saved; the host leaves such a dialer out by its own check | Stays |
| The host finds the rule sets that `rule-set:a,b` and a rule within a logic rule name by itself (`references.rs`) | It renames them within the text as the user wrote it, which the Core's crates do not | When the Core's crates offer it |
