# Architecture

## Core Integration

The Core is Concord, the Rust core in the `concord/` submodule (see Concord Core below). It runs inside the app
process on Android, as a separate process on the desktop, and in the VPN tunnel extension on a host that has one.

On every platform the host, `services/host`, holds the one session with the Core that the app has, and Dart has one
connection, to the host. `Relay` passes the Core's frames on unread, so `RpcCoreApi` speaks to the Core as if it were
connected itself. It passes on only what the lists in `relay.rs` name, as Calling The Core From Dart in
[ownership.md](ownership.md) sorts it; for the rest a client asks for a command of the host's. What the host makes of
those is under Lifecycle Ownership.

Android:

- The JNI surface is the eight entries of `Mobile`, called from `NativeCore.kt` alone. `NativeCore` has the five over
  Concord's C ABI (`openSession`, `sendFrame`, `closeSession`, `setPlatformHost`, `adoptFd`), and `HostTransport` the
  three that open, feed and close a session with the host of the process (`openHost`, `sendToHost`, `closeHost`).
  Lifecycle commands cross the `${packageName}/service` MethodChannel to `ServicePlugin`. The host opens a session of
  its own over the same C ABI, by the addresses of three functions that `CoreHere` (`lib/host/here.dart`) gives it.
- Flutter runs the UI isolate on Android's main thread (3.47 merges the two and ignores the opt-out in release), so
  main-thread work anywhere in the process, the Core's included, costs frames. Only sending to Dart needs that thread;
  a `MethodChannel.Result` may be answered from any thread. `Core.forceGC` (called from
  `onLowMemory`/`onTrimMemory`) sends `core.releaseMemory` on its own call, and `NetworkObserver` refreshes DNS on its
  own looper.
- `CoreHere.attach` completes once the Core serves the host. A session that ends after that is told to the user, and
  the next attach opens another.
- Because the Core is in the application process, application RSS already includes Core memory.

Desktop:

- The host listens and the Core dials: a Unix domain socket on macOS and Linux, a named pipe on Windows. Both ends
  prove they hold the launch's token before `core.hello` (`concord_ipc::{respond, initiate}`).
- Unix sockets live in `<base>/FlClash/<128-bit hex>.sock`, where `<base>` is `$XDG_RUNTIME_DIR` on Linux only if it
  is `/run/user/<uid>` (otherwise `/tmp`, which the Helper's strict namespace requires) and `$XDG_RUNTIME_DIR` or the
  system temp directory on macOS; `services/host/src/access.rs` creates that directory `0700` and refuses one that is
  not the app user's alone.

Tunnel extension:

- The direction is the desktop's reversed, because the system can start the extension with no app running: the Core
  listens (`concord_listen`) and the host dials. A platform implements `TunnelPlatform`
  (`lib/core/tunnel/snapshot_host.dart`) and registers it with `useTunnelPlatform` in `main()`, before `appPath` or the
  Core is first used. iOS and HarmonyOS share `ChannelTunnelPlatform`, their native halves being `TunnelPlugin.swift`
  and `TunnelPlugin.ets`. `SnapshotTunnelHost` makes the ordered `TunnelHost.events` out of the platform's snapshots,
  and writes what a run starts from into the shared directory.
- The Core's home (`appPath.homeDirPath`) is `home` in that shared directory. The databases, the preferences and the
  lock stay in the app's own (`appPath.dataDirPath`): iOS kills an app suspended while it holds a lock on a file in a
  shared container. On HarmonyOS the shared directory is the app's own, so the home lies inside it; on Android and the
  desktop the two are one directory.
- `TunnelRun` (`lib/providers/run_host/tunnel_run.dart`) starts, stops and restarts runs, and tells the host what the
  system runs (`run.observed`), during a start or a stop only once that is over; at its beginning it says which of the
  two was asked (`run.pending`), which the start button goes by meanwhile. A start carries the whole config, which
  `run.compose` makes and numbers. The host sends a Core the config it was started with again only when something
  changed meanwhile. No run, no Core: an apply asked for then waits for the next one.
- An app opened on a run that is up judges by the file `replayed` whether the extension's Core has its config already, as
  on Android (`is_replayed` in `run/replay.rs`), for a second apply is what costs the extension most memory. As that Core
  outlives the app, a config left for it (`Run::carry`) removes the file too, and the MD5 takes in the time and the size,
  not the content, of the files a custom profile only names: its rule sets, and the profiles it takes nodes from
  (`Setup::stamps`). What a panel may have changed there that the settings do not take in (`Final::general`) is compared
  with what the Core runs, and `patch_when_unchanged` gives a Core the system started its secret and credential. The
  whole config is sent if one of these differs or the patch fails.
- How a run of the extension ended is the platform's to say, per epoch, in `TunnelHost.events`; nothing is inferred
  from the connection. While an extension is up the host keeps dialling its endpoint (`engine/dial.rs`), and another
  endpoint is another extension. `CoreRecords` keeps the request and DNS history when a new session belongs to the run
  the last one did.
- A second Core, in the app process, answers the calls that need no run (`TOOLS` in `relay.rs`). It alone makes the
  MITM CA, which the extension's Core finds in the same home.

## Kept Records

- On a desktop the host reads `connection.watch`, `dns.watch` and, while the log is on, `log.watch` for as long as there
  is a Core, app or not (`services/host/src/engine/records.rs`). It keeps every open connection, the last 2000 closed,
  1024 DNS queries and 1024 log lines, as the Core wrote them.
- `records.watch` answers with all of it, then tells each change; both are taken under one lock, so nothing is missed or
  told twice. A client 256 changes behind is ended with a resync and asks again. `HostRecords`
  (`lib/manager/record_feed.dart`) unsubscribes while the app is out of sight and replaces the lists on its return.
- On Android the host does the same into records of its own, which no client watches, while MCP is on.
- On desktops and Android the host answers MCP (`services/host/src/mcp`, over the listener, the HTTP, the protocol and
  the form of a tool in `services/mcp`), with a window or without. `services/query`, which knows nothing of MCP, holds
  what the host and the extension answer alike: finding a name, shortening a link, which groups are told and where a
  node is tested, and the form of a group, the status, a connection, a query, a rule and a log line. The listener takes
  the loopback address first when other devices may connect too: on Apple's systems and Windows another app may hold it
  beside the wildcard, and would answer the assistants on this device.
- On iOS and HarmonyOS the extension keeps the last 500 connections, 256 DNS queries and 256 log lines while MCP is on
  (`services/tunnel/src/assistant`). On iOS it lets go of them, and refuses requests, 8 MiB before the Core's watchdog
  would act; on HarmonyOS, whose limit is not known, it only lets go of them once the system tells that memory is low.
  The host leaves `mcp.json` and the current profile in `tunnel/mcp` of the shared directory and tells the app by
  the topic `mcp_handed`, which is part of the standing input, so the extension reads them again.
- There the extension also listens on `m.sock` beside the Core's `c.sock`, and the host connects while the app is seen,
  MCP is on and the Core is connected. An errand (`services/mcp/src/errand.rs`) is begun only once the extension has
  read that the app takes it, so one it gave up on is never done. An edit is saved within 25 seconds by the clock or not
  at all, while an update that has begun goes on after that.
- What is picked beside the app, by the extension or a dashboard, the host takes from the Core. The Core numbers each
  pick and saves it in `home/accepted.json`, before it is in force unless the Core drops it itself, with the `label` of
  the config, where the host puts the profile. An event, `config.general` and the answer of `config.apply` bring the
  same (`Picks`).
- `collect` in `engine/saves.rs` is the one place that saves them: it takes the groups whose number is higher than the
  one in the table `collected_picks` under the profile the `label` names, and moves that number on in the same
  transaction. It reads the file as the app opens, before each config is made (`Sources::compose`, also for one an
  extension is started with), once the Core is gone, after each pick of the app's own and right before a backup is
  restored, so a lost event is made up for; a file without picks that can be read has none to take. Another build does
  not know the table and leaves it alone. A group the app is picking in is left out, with all that is later, until the
  Core has the app's own. Nothing waits where the picks cannot be had again: once the Core is gone, before the first
  config of a new one, and in what `config.apply` answers of a config of another profile.
- The number goes with each config as `selectionSeq`, read together with the picks, so the Core keeps what was picked in
  the same profile after it. `Sync` in `run/sync.rs` orders the settings only. A config the Core replayed counts as
  given only where its `label` is the current profile.
- On a phone `CoreRecords` reads the Core itself, which holds back what comes while the app is out of sight. When to
  close or forget the connections is thus decided in Rust for a desktop and in Dart for a phone;
  `services/host/tests/records.json` holds both, and the limits, to the same outcome. Another profile is told by the
  host on every platform.
- Everywhere the host alone keeps the lines that are not the Core's: its own, which the Android service writes with no
  app too, and the app's, given with `records.log`. They are in memory, and gone with the process.
- While a client has `records.watch` open, the host asks the Core for each of the three at most once a second. While
  none has, the Core holds them back for a minute, less when its queue of connections is half full, and gives them in
  the turn in which the usage is taken; a Core that crashes takes that minute with it. The asking is a `$/credit` with
  `n` 0 (`services/host/src/run/gathering.rs`). On a phone the Core may hold them back for a second.
- Per-connection counters come every 250 ms from the app's own `connection.watch`. `ConnectionBook` keeps a count that
  comes before its connection.

## Custom Profile Proxy Providers

A custom profile's proxy providers are the entries of `overrides/proxy-providers`, each taking the nodes of the profile
its `source` names, or else of the one its own name names. An entry is listed when it has a `source` or a group's `use`
names it. The config declares those a group takes, by name or through `include-all-providers`, which takes every listed
one, and leaves out one whose profile is gone. The host is the only writer (`services/host/src/proxy_providers.rs`), and
the app reads the list the same way (`lib/models/proxy_providers.dart`); `services/host/tests/proxy_providers.json`
holds both to it.

## DNS, NTP and Sniffer Overrides

A URL or file profile brings its own sections; a custom profile brings none. The app's DNS page
(`PatchClashConfig.dns` with `dnsOverrideKeys`) is written over the DNS of every URL and file profile, and offers only
`DnsOverrideKey.normalProfileKeys`: keys that name nothing of a profile's own, because a subscription's groups and rule
sets change with every update. A custom profile keeps all three sections in `Profile.overrides`, a `ProfileOverrides`
stored as JSON in the `profiles.overrides` column, with every key available, and NTP and sniffer exist nowhere else.
`Overrides::of` in `services/host/src/recipe/overrides.rs` resolves them by profile type, intersecting the app-wide keys
with the normal set, and `recipe/patch.rs` turns the result into patch entries; there is no on/off toggle, a picked key
is the override.

Each `*OverrideKey` names one Clash key, with `parent.field` paths for nested maps, and covers every yaml key of the
matching Concord section; `test/models/{dns,ntp,sniffer}_override_test.dart` read `concord/schema/config-schema.json`
and fail when a core bump adds or drops one. `overrideJson` builds the fragment in model order and writes every picked
key as it is, empty included, for every profile type: an emptied entry clears the profile's value, and a key the core
needs, such as `proxy-server-nameserver` under `respect-rules`, fails the config in the core. The lists in
`DnsOverrideKey.refusedEmpty` (`REFUSED_EMPTY` in the host) are the exception: the core takes neither empty, so while
one is empty its key counts as not set (`Dns.setKeys`, `Overrides::own`), whatever the row holds.
Only removing an entry, or dropping its line in quick edit, takes a key off.
Each picked key replaces its value whole, a policy map included; only the fields of `fallback-filter` and of the sniffer's
`sniff` are picked one by one, so a partial fallback filter keeps the profile's other filter keys. For a profile whose
`dns.enable` is not true, a conditional entry first replaces the whole section with `default_dns`, the DNS
ClashMetaForAndroid gives such a profile (fake-ip, its filter list, plain nameservers and the system's): with DNS off,
mihomo answers every TUN-hijacked query with an error. A custom profile whose own `enable` is not on runs on
`default_dns` alone, and the rest it picked stays in its row (`Overrides::in_use`); once it is on, only what it picked is
sent. The default stays apart from the model defaults, which carry no preset of the app.

An added key starts from the spec's `defaults` through its `OverrideField.reset`, and those defaults are mihomo's: a key
starts at the value mihomo parses without it, presets included, such as the nameservers, fake-IP range and filter, and
NTP server of `DefaultRawConfig`. The two lists of `refusedEmpty` start empty instead. A key mihomo leaves unset, such as `listen` or a sniff protocol's ports, starts empty,
which the core reads the same as the key being absent. The fallback filter's GeoIP code also starts empty, for the user
to choose, but there an empty value replaces mihomo's `CN`. mihomo sniffs a protocol listed without ports on that protocol's standard port, which the page shows as
the default. The tests above pin the defaults against `DefaultRawConfig`. A spec that mixes in `OverrideQuickEdit` gets
quick edit, which opens `overrideYaml` in an `EditorPage` and rebuilds the key set from the document through
`applyOverrideYaml`, rejecting keys outside the section and values the model cannot hold.

Sniffer and NTP overrides exist only for a custom profile, whose source the app writes without either section, so
the patch has no profile value to merge with. The patch writes a sniff protocol at its upper-case key and does not
fold a deprecated `sniffing` list, which is sound only while no source it patches has a sniffer section: offering
sniffer overrides to a URL or file profile first needs the Core to normalize the sniffer keys a recipe patches, or
a lower-case `tls` stays beside the override and a `sniffing` list loses its other protocols. A `rule-set:` key of a
custom profile's DNS policy counts as a use of that rule provider, so `used_rule_sets` in `recipe/source.rs` declares it
like one a rule names. A Developer build forces `write-to-system` off on whatever `ntp`
section reaches the core, because setting the system clock is a host change; the Concord engine also drops
it on Android, where the seccomp policy kills the process for `settimeofday`.

TUN is the exception to covering the raw struct. The network settings own only `Tun.coreJson` (`enable`, `device`
and `auto-route` always on), spread last over the profile's section and patched again on every
`config.patch`, so `TunOverrideKey` offers only keys outside it that work in FlClash's TUN. Its keys exist app-wide
(`PatchClashConfig.tunOverride` with `tunOverrideKeys`, listed in the network page's TUN section as `OverrideEntry`
rows and added from its last row, as a custom group's options are) for every profile, and per custom profile, whose own keys the host lays over the app-wide ones. MTU,
congestion control, strict route and the route lists are such keys on desktop, so a profile's own values apply unless
picked; Android's TUN rows keep them in `Tun`, which its VPN service starts from, and a config saved before the move
carries values changed from their defaults into picked keys. `bypassPrivateRoute` stays a network setting: the patch
appends the private ranges to whatever `route-exclude-address` results. `dns-hijack` is a key too: the patch writes
`any:53` beneath the overrides, so a profile's own value never applies, a picked key replaces it, and the key starts at
that value. A key sing-tun reads on some platforms only is listed only there
(`_isRead` in `lib/views/config/tun.dart`): strict route on Linux and Windows, the interface, user ID and port filters
on Linux. Concord runs one userspace stack, takes Linux offload whenever it can and loads no geodata files, so
FlClash offers no TUN stack, GSO or `geodata-loader` and drops them from a saved config. Route address sets are left out: sing-tun applies them only through `auto-redirect`.
`test/models/tun_override_test.dart` fails if a key comes to overlap `Tun.coreJson`. Android starts its VPN without
the section, so TUN is listed on desktop only. Being a part of the section, the page has no quick
edit; see Quick Edit.

A custom profile's overview keeps rows for rules, providers and DNS, which every custom profile runs on, and puts the
dialer proxies, NTP, sniffer and TUN behind a single "more" row, which opens a page listing them with their states.
Both lists are the same grouped rows, glyph, title and state, ending in a chevron. Another rarely changed section joins
the "more" list rather than taking a row of its own.

Every page is an `OverrideView` over an `OverrideSpec` from `lib/views/config/override.dart`. The spec supplies the
section's keys, labels and fields; its `OverrideTarget` is where the model and keys live, `PatchOverrideTarget` for the
app-wide DNS and `ProfileOverrideTarget` for a profile. Another overridable section is a spec, not a copy of a page.

A config from a release that still had the `overrideDns` toggle keeps, through the host's `former.rs`, the normal keys of
an on toggle and none of an off one. That release had no custom profiles, so its app-wide NTP override is dropped.

## Listener Exposure

The host makes every config from a recipe (`making/`, by Concord's `concord-compose`): the source file, what the source
may set, its script and the patch `recipe/patch.rs` writes over the result. The patch writes
`mixed-port`, `allow-lan` and the other ports into every profile. With `allow-lan` off, mihomo's `genAddr` binds each listener to
`127.0.0.1`. The external controller is the host's alone: a host-driven Core takes it from `HostSettings` and never opens
one a profile names, `external-controller-tls`, `-unix` and `-pipe` included.
A URL subscription's recipe holds the source to what it may set (`stored_source`): `system: false` drops `iptables`,
its NTP system time write and `tls.custom-certificates`, and `inbounds: false` closes the extra inbounds `listeners`,
`tunnels`, `ss-config`, `vmess-config` and `tuic-server`, `dns.listen` and the source's own ports. The user can trust
one subscription (`Profile.trustInbounds`, off for new and existing profiles), which sends `inbounds: true`. When a
config leaves inbounds out, `ignoredInboundsProvider` carries their count to a banner that opens the profile's settings.

A local file or custom profile is trusted: outside a Developer build it keeps those inbound keys, `iptables`,
`dns.listen` and `ntp.write-to-system`. Extra inbounds can bypass the app's LAN and authentication settings, and a TUN
listener can change routing independently of the app's TUN toggle. These network and clock effects are an accepted
boundary for a config the user wrote or trusted; they are not treated as arbitrary filesystem modification. A custom
profile, and the empty one an app without a profile runs, is a source the app writes to `profiles/sources`. A Developer
build makes every recipe with `host-effects: false`, which turns off the extra inbounds, iptables, DNS listening, NTP
system time writes, TUN and the controller of every profile, trusted or not.

The editor completes a key, proxy type, group type or rule type only where Concord applies it (T0 or
T1): `lib/models/generated/concord_tiers.dart` carries the tiers of `concord/schema/config-schema.json`, and
after a Concord bump `dart run tool/generate_concord_tiers.dart` rewrites it, which `test/features/clash_schema_test.dart`
checks. Fields the schema has no tiers for, inside proxies and listeners, are listed by hand.

An open external controller always has a secret, because mihomo serves a controller with an empty one to every local
user and, through CORS, to any page the user visits. `PatchClashConfig.secret` is that secret and it belongs to FlClash,
as the address does: every apply carries it as `HostSettings`, which a hosted Core takes over any a profile names, and
`config.patch` hands the same value
to a running Core, which restarts the controller when it changes. `guard_controller` (`settings/held.rs` in
`services/host`) keeps the pair consistent (an open controller gets a generated secret, a closed one drops it, so every
opening rotates it) at startup, on every edit and for a restored backup. `Params::host` (`engine/params.rs`) closes a
controller without a secret or in a Developer build. The settings page shows the secret in an editable row, which
refuses an empty value.

The loopback listener takes local connections without authentication by default: mandatory credentials would lock out
every external local consumer a proxy client exists for. The binding only guarantees traffic originates on the device;
it does not isolate programs already running there, so on Android any app holding `INTERNET` can use the proxy and learn
the outbound IP. The opt-in answer is the local authentication setting (`NetworkProps.authentication`), which spans
four paths that must stay in sync: the recipe's patch writes the credentials into `authentication` and force-clears
`skip-auth-prefixes` so a profile cannot silently exempt loopback; the host's live patch applies the same list
to a running core; the host's `Net` sends a credential of its own with the app's proxied requests; and `recipe/vpn.rs`
withholds the Android VPN system proxy declaration because `ProxyInfo` cannot carry credentials (TUN still captures that
traffic). Desktop system proxy is deliberately not gated — dropping it would leak traffic direct, so the setting's
description tells users to supply credentials manually instead.

### Local Trust Boundary

The Windows Helper answers only a connection whose client process runs under the owner SID it was installed for;
the Linux Helper only the owner uid. A setuid Core is executable by `root:admin` (macOS) or the installing user's primary
group, so its boundary also includes every member of that group, not just the installing account. Profiles cannot choose
a controller address, a secret or alternate controllers. Another account outside those permissions, a subscription,
or a remote party reaching the privileged Core's control or filesystem APIs is a vulnerability.

A process running as the same account is not stopped. It can ask the Helper to start the Core
against a socket or pipe it owns, or run a setuid Core against a port it listens on, and so become the host that drives
a privileged Core: `core.init` chooses the home directory every path check anchors on, and `config.apply` reads
any path. A `whole` apply carries the file's digest, so a Core runs only what its host wrote.
The Core connects to whatever address it is given and cannot tell that host from FlClash. An account check cannot
distinguish it from a same-account process that can already read FlClash's memory and files. This remains a user-to-root
or user-to-SYSTEM privilege escalation, not a complete security fix. An open external
controller is inside the same boundary: its secret is stored under the account.

Closing the same-account case requires limiting what a hijacked Core can do. Keeping the main Core unprivileged and
moving host changes into narrow platform helpers requires architectural work, but need not introduce repeated prompts
or remove ordinary proxy functionality. Features that require additional privileges, such as identifying other users'
processes, need platform-specific handling. Descriptor-based filesystem confinement can preserve ordinary managed
paths; intentional external symlink targets need explicit allowed roots. These changes have not been implemented.
Account authentication, a private socket directory or a symlink check at configuration time does not remove the
privileged filesystem operations available to the host. Changes must not widen access to those operations.

One platform surface is deliberately left as a documented exception rather than gated out:

- Android's `QuickActionActivity` (`${applicationId}.action.{START,STOP,TOGGLE,RESUME}`) stays exported without a
  caller permission or per-install secret so third-party automation tools (Tasker, MacroDroid, external shortcut
  launchers) can start, stop or toggle the tunnel, or resume one that on-demand rules paused. Its reach is bounded to
  the run of the user's own configured profile through `ServiceState`; it carries no configuration input and exposes no
  app data.

### Interface Name Modes

The same task also writes `interface-name` per `PatchClashConfig.interfaceNameMode`: `clear` (default) forces it empty so a
subscription's value cannot survive into the generated profile, `follow` leaves whatever the profile YAML already has, and
`custom` writes the user's `interfaceName`. The Core ignores `interface-name` on Android, so `NetworkListView` in `lib/views/config/network.dart`
shows the mode picker and text field only on desktop.

### Network Settings

`Tun` holds what Android's VPN service starts from: the switch, device, `mtu`, the `congestion-controller` of
Concord's userspace stack and the route lists. The desktop TUN takes only `Tun.coreJson` from it, written over the
profile's `tun` section; MTU, congestion control, strict route and the
route lists reach it as TUN override keys (see DNS, NTP and Sniffer Overrides). `test/models/tun_test.dart` keeps every
`Tun` key a key of the Core's `tun` section (`concordKeys('tun')`) and pins what `coreJson` sends.

`NetworkProps.bypassPrivateRoute` adds `PRIVATE_ROUTES` to the excluded routes, through the options of the VPN on
Android, iOS and HarmonyOS and the recipe's patch on desktop. `private_routes` in `recipe/patch.rs` gives both the list,
without the fake-ip ranges of the config it is for (`making::fake_ip`): only the TUN leads to those addresses.
Exclusions the user or a module writes are kept whole, fake-ip range or not. VpnService can only add routes before
Android 13, so `recipe/vpn.rs` in the host cuts the exclusions out of the routes and lists every family it routes;
an empty list adds no routes and two /0s route both families. `tunnel` there also works out the rest of the interface
for all three systems: the addresses, the DNS server beside each, the route to it, the MTU, and why there can be no
interface, as `refused`. `test/fixtures/tunnel_network.json` holds what it makes of each kind of setting. The service
and the extensions install it as it is; only on Android, where the system may still reject a prefix or IPv6 itself,
does `TunnelNetwork.install` route the whole family or go without IPv6. A config saved with the old `routeMode` keeps its
choice: `bypassPrivate`, which ignored the route list, loads with the flag on and the list cleared, and `config` with
the flag off. No stack in the vendored sing-tun reads `endpoint-independent-nat`, so it is not offered. Android builds
its TUN from the VpnService descriptor, so only MTU and the congestion controller reach it,
through `VpnOptions.tunnel` and the `mtu` and `congestionController` of `tun.start`; the VpnService builder takes the
same MTU.

The TUN fields start at mihomo's own defaults, and a saved zero MTU or empty congestion controller, which mihomo reads
as those defaults, decodes to them. The outbound rows are plain settings written over every profile, and changing one
re-applies the profile; keep-alive is forced off on Android, and only Linux honours `routing-mark`.

## HTTPS Decryption

MITM is implemented in `concord/crates/mitm`, a config section like `sniffer`, so every inbound is decrypted. It decrypts what its hostname list names: the domain of the connection, or the one fake-ip or redir-host
gave its address out for, or for an address alone on 443, the server name in the ClientHello. Its upstream
connections are matched by the rules and tracked like any other. It reaches the server before it answers the client's
handshake: a server the rules reject, or one that cannot be reached or verified, leaves the connection to the tunnel as
if its host were not listed. Servers are offered HTTP/2 on every connection but one an upgrade needs, which the
transport learns from the request context it dials with; clients are offered it only with `h2` on, as in Surge, and a
client that offers nothing the engine speaks is relayed as is. gRPC bodies are never rewritten, so their framing and
trailers pass through.

Turning a module on asks first when it declares scripts or when the Core's read of it sets `asksConsent`: it changes
network settings, skips certificate verification for some hosts, or sets client source addresses
(`answerMitmModule` in `lib/features/mitm/module_editor.dart`). A module that cannot be read asks too. The answer is
kept in `MitmModule.accepted`: an update that makes a module start asking turns it off unless the user accepted it, and
moving a module to another URL forgets the answer.

## Lifecycle Ownership And Convergence

### Shared Flutter Layer

Dart asks the host (`services/host/src/{run,engine,desktop}`, described under Database) with a `run.*` command and reads
how things are from two topics: `run`, which `runStateProvider` holds, and `notices`, each entry of which `CoreManager`
shows once. `coreStatusProvider`, `runTimeProvider` and the like are parts of the first under their old names. No
provider keeps a status of its own beside it.

- `run.begin` is sent once, by `SetupAction.begin` at the end of bootstrap. The host then starts the run when the user
  wants one at launch and otherwise only has the Core run the config. After a launch that `BootGuard` found
  interrupted it holds the config back until one is asked for.
- A setting, and content that profiles share, is applied by the host as it is saved. What a profile has of its own is
  not, as each edit would make the config again: its editor asks for the apply as it is left (`autoApplyProfile`).
- `RunHost` (`lib/providers/run_host/run_host.dart`) is what a platform's own part of a start and a stop is behind:
  `ListenerRun` only passes them to the host, on Android too, and `TunnelRun` has the extension start and stop. The
  latter reports to the host what runs, and never what was asked for.
- A TUN failure changes only this run, never the saved setting. The user's leave is `Tun`
  (`desktop/authorization.rs`). A refusal and a TUN fault of the Core both end it for the run and are told once. Turning
  TUN off and on asks again, as `run.retry_tun` and a new launch of the app do. Turning it on also does so where the
  Core was since started without the Helper, whatever was granted. An asking that breaks off fails too, but the next
  config asks again. The dashboard, the settings, the tray and the hotkey all show and write the saved
  `tun.enable`; only the color of the tray icon leaves out a TUN that failed, and any TUN of a developer build.
- A question that needs the user's password on Linux is put in the topic `password`, for the one client whose command
  led to it. `PasswordManager` asks and answers by the question's number, and closes its box when the question is
  withdrawn. The password goes nowhere else and is not logged.

Application exit is centralized in `SystemAction.handleExit`, and the host keeps its time (`services/host/src/exit.rs`):

1. `HostLink.exit` has the host clear the system proxy it set, for good. It answers when the app may end. A Core started
   after it is ended by `released`.
2. Meanwhile the app optionally saves the settings and closes the desktop window, and the host takes the tray away.
3. It calls terminal `CoreController.close()`, which is `HostLink.released`. The host saves the settings first, then
   takes the last usage from a Core of its own, ends it and closes the databases. A Core that the system runs goes on;
   what it kept is stored before the call.
4. Once `exit` answers, the application exits, exactly once.

`exit` answers when the proxy is cleared and the host closed, after three seconds if `released` is late or never comes,
and after ten if the proxy still is not cleared. It counts them off the host's own thread, which may be what hangs, and
off the bridge's, of which a computer with one processor has only one. `handleExit` is idempotent, continues later steps
after an earlier error and gives the caller the first one. Nothing else ends the Core, so no two owners of a shutdown
compete. `state.erase` clears the proxy, then ends the Core, then deletes; only the Core has to be gone for it.

That is the host in the app's own process, as on phones. On desktops it is a process of its own, and `exitHost`
(`lib/host/host_channel.dart`) sends it `host.quit`, which answers at once. The app ends when `releaseHost` was called,
or three seconds later, and does not wait for the proxy: the host clears it, ends its Core, closes and then ends by
itself (`services/host/src/resident/mod.rs`), usually after the app is gone. Only where the host was lost does the app
clear the proxy.

### Applying Setting Changes

The host patches a changed setting live or re-applies the profile with it, or, for the Android VPN, it is left to a
restart the user confirms. [setting-changes.md](setting-changes.md) says which path each setting takes and how to
choose one for a new setting.

### Desktop Lifecycle

`Lifecycle` in `services/host/src/desktop/lifecycle.rs` brings the one Core to what was last asked for; it is not a
queue that carries out every request:

- Each command takes an increasing revision as it is given and wants the Core running or closed. A restart wants a Core
  started after it. All commands up to the revision that was reached are answered together.
- It owns at most one Core: none, a live session, or a leftover, which is a process still to be stopped. A leftover is
  released before anything starts, and every command fails until its end is confirmed, so there are never two Cores.
- A start chooses the launcher, listens, launches the Core with a fresh token on its standard input and takes the first
  peer that proves it holds the token. On Windows its process ID must be the Core's as well. The session is live
  once the Core has answered `core.hello`, and only if nothing newer was asked for meanwhile.
- A close breaks off what is under way. `Timeouts::closing` and `kill` add to 2.5 s, and the second stop kills a
  Core that was started directly. `Exit::wait` in the host counts 3 s from the start of the whole exit, or 10 s
  while the system proxy is still being cleared, and lets the application end regardless, so the steps before the
  Core's decide how much of the second stop it leaves. A Helper-owned Core is not killed from here; it ends with its
  connection, its Job Object or cgroup, or the Helper's next `/start`.
- A Core that ends unasked is a loss. Its process is cleaned up, the user is told, and it is not started again by
  itself; the user's wish to run stays, so the next Core listens again.

`Launchers` starts the Core directly on macOS, inside an AppImage, in a Developer build and wherever the Helper is not
ready, and otherwise through the Helper, which then owns the child. When the user wants a TUN and the Helper is there to
grant it (installed, or authorized this run), a launch waits up to `READY_WITHIN` for it. A Core that still had to
be started directly runs on without the TUN. Whether the Helper is installed is its unit file
on Linux and its service key on Windows, unless that is disabled, marked for deletion, or names another command than the
one `install` writes: the Helper's own path with `--owner-sid`, which older builds lack.

#### The Host's Own Process

On the desktops the host runs in `FlClashHost`, a process that outlives the app (`services/host/src/resident/`); on
phones it runs in the app's. There is one for each data directory, and it holds `FlClash.lock` there. How others find,
start and enter it is `services/door`, a small crate the host re-exports. The command line `flc` (`services/cli`) comes
in by it too: it calls the host and prints the answers, starts the host by `launch.json` where there is none, and never
has one of another build quit. The errors are the host's, shared with MCP; only `flc` adds which command helps on
(`hints.rs`). Its `stop` closes the open connections too, which the app, the tray and MCP leave alone.

- It writes `host.json` beside the lock: its address, a token, its build and its directories. Other builds read it, so a
  field added later has a default, and one that is not known is passed over. `Given::connect` enters by it, and starts
  the program where there is none, or none answers. One of another build is asked to quit first, so an updated app never
  talks to an old host. The file goes last at a proper end: an app that loses its host and finds the file still there
  starts another, and one that does not ends too.
- Closing the window hides it, and after 30 seconds the app ends and leaves the host the page it was at (`LeaveManager`,
  `host/src/engine/app.rs`). What the user would lose holds that off. A click on the icon, the hotkey or a notification
  then has the host start the app again, and only the host decides which app such a request goes to. The host keeps an
  AppImage mounted. One that runs unpacked loses its programs as the app ends, so there it stays.
- The host ends when the user exits, from the app or the tray, and by `FlClashHost --quit`, which returns once it has
  ended. The Windows installer and uninstaller run that before they replace or remove files, and so does the install
  step of a Windows build. A deb or an rpm, which root removes for every user, instead sends SIGTERM to each process
  that runs its `FlClashHost`, by path, and waits up to 15 seconds; an upgrade ends none.
- On macOS the program is an app of its own, `Contents/Library/LoginItems/FlClashHost.app`, because the system shows a
  menu bar icon, a notification and a permission prompt only for one. `macos/embed_host.sh` makes it from the built
  `Info.plist` and icon of FlClash. Its id is that of FlClash with `.host` at the end, and it is started directly, not
  as a login item. Its main thread runs the `NSApplication` (`desktop/main_loop.rs`) and the host has a thread beside it.
  A logout asks it to end, which it does once the system's proxy is cleared.
- There it takes its data directory and its settings from the id of the FlClash around it (`resident/bundle.rs` in
  `services/door`), as it was at the start, and refuses any other before it touches a file. An app that was moved is
  opened by that id. An older version put back in its place cannot ask the host to quit, so the host looks once a
  minute whether its own program is gone from the app, and ends.
- Settings stay in the app's preferences on macOS, which only the host writes (`settings/store/domain.rs`).
- On Windows the program is `host\FlClash.exe`, a name the installers of released versions end too. In a directory of its
  own it finds no C runtime beside it, so that is linked in. `build.rs` gives it the app's name, icon and manifest.

Every desktop package holds `flc`: `Contents/Helpers/flc` on macOS, `bin/flc` elsewhere, a directory of its own so that
the Windows `PATH` never offers `FlClash.exe`. The deb and the rpm own the link `/usr/bin/flc`. The Windows installer
adds `bin` to the system's `PATH` and records it, and the uninstaller takes out only the recorded entry. It does so only
under Program Files: services search that `PATH`, and a user may write to a directory elsewhere. An AppImage called by
the name `flc` runs it.

Where no package does it, the user does, on the page `CLI & AI`. The host (`desktop/cli/`) makes the link
`/usr/local/bin/flc` on macOS, for which the system asks for an administrator, and `~/.local/bin/flc` on Linux, which
names an AppImage and not the program in its mount; on Windows it adds `bin` to the user's own `PATH`. It replaces only
a link that names another copy of FlClash, there or gone, and removes only what names this one. Any other link is
another program's, a broken one too. Nothing is stored: each look reads the system, so an app that was moved shows it as
not installed.

Asking for the rights of a TUN never holds up an apply: `may_have_tun` answers no at once, and a grant either patches
the TUN in or, when only a Core started after it has the rights, restarts the Core. A restart for a grant that fails
takes the grant back.

### Android Service Lifecycle

One host lives in the app's process. Dart reaches it through `bridge`, and Kotlin through `HostLink`, which uses the C
functions of `plugins/bridge/rust/src/service.rs`; whoever comes first opens it and hands it the Core of this process.
The quick tile, the shortcut, the notification, a boot and Always-on VPN therefore need no Flutter.

- `ServiceState` passes on what the user or the system asked for as `run.start`, `run.stop` or `run.toggle`, in that
  order, and shows the tips. A start takes along what only Kotlin knows without the app: whether the device trusts the
  MITM CA still, and the setup an app from before the Core saved its config had.
- What the system is to have up is the host's `Ground`: `raise` before `engine.start`, `lower` before `engine.stop`, so
  the tunnel is down before the Core stops. The steps of it are `services/tunnel/src/ground.rs`, which the host runs in
  `engine/ground.rs` and publishes as the topic `ground`: the one step it waits for (`ask`: `permission`, `consent`,
  `establish` or `leave`), which Kotlin does and answers with `ground.tell`. `id` numbers each ask, so an answer to an
  earlier one is dropped; that of an `establish` also names the service it set up, so late news that one is gone is not
  taken for the next. The user is asked for the permissions only where they started the run and no service of that
  kind is up. A service that loses its session with the host takes down what is up, so the host then takes it for down
  and ends the run (`follow_requests`). It loses the session too when no Core can be reached.
- A `leave` fails where the Core did not let go of the tunnel (`ManagedRuns.stop`). The service then stays bound, the
  run is shown as on with `stop_failed`, and the next stop asks for `leave` again, as does any other change of what is
  wanted. The user's wish stays off meanwhile, and the run is shown as off once one of them succeeds. News that the
  service is gone, as when the system takes the VPN then, does not end it.
- A start under way whose Core is lost ends as `start_failed` (`Listening::lost`, called by `open_each` in
  `engine/served.rs`), and what was set up for it is taken down. The wish stays, so the next Core runs.
- What else the system is to do for the host is the topic `system_work` (`engine/system_work.rs`): the whole list of it,
  each with an id, for as long as it is wanted. `SystemWork.kt` starts what is new, stops and clears away what is no
  longer listed, and answers with `system_work.progress` and `system_work.done`. An update of the app is a download by
  the system's `DownloadManager`, then a session of its `PackageInstaller`, whose confirmation is only shown from a
  resumed activity. The host checks the file in between, and asks for nothing where no `HostLink` follows it.
- Whether the system starts the app at boot is the topic `starts_at_boot`: the setting, and false in a developer or debug
  build. `ServiceState` turns the boot receiver on and off by it.
- From Android 10 on a VPN with the system proxy gets an unused `127.x.y.z` address for each run: `raise` puts it into
  the options and `engine.start` hands it to the Core as `systemProxy`. The app in another space of the device wants the
  same mixed port, and the VPN of the later one would send its traffic to the other. The Core serves only apps inside
  this VPN there. The app's own requests take it too (`system_proxy` of the run), never the mixed port in its place.
  Where the Core cannot listen there, the run ends as it does for a TUN that failed, for the VPN would send the apps
  nowhere.
- `ServiceGround` follows that topic and is all that sets up and takes down: the permissions, the binding, the service.
  Until the host has asked for something it leaves alone what the system may have started.
- Only `HostLink.connect` opens a host. An answer that comes as the session ends is dropped with it, or it would open a
  host that nobody follows.
- Whoever opens the host gives it what the app kept of the settings itself, so `HOSTED` in `HostLink.kt` names the same
  keys as `_hostedKeys` in `lib/common/preferences.dart`.
  A newer request breaks off one that waits, which closes the consent dialog of a start that was stopped. Taking down
  always runs to its end, and calls `stopService` too: a service the system started outlives every binding.
- A `quiet` start, at boot, asks the user for nothing and ends without a word where a permission lacks. It is so only
  until it is up: a later set-up, as for the restart banner, may ask.
- A Developer build raises nothing: its Core only listens in the app's process.
- The run ends when the system takes the VPN, the service is lost or the TUN breaks (`Ground::ended`), unless the user
  asked for another since. What is up is then taken down before anything else, though no Core is there. A Core that
  went leaves the VPN up for the next one while the run is wanted.
- `ready` in the topic `run` says that the Core listens behind what the system has up. The tile is lit only then, says
  so of a paused run, and is dark otherwise; it always takes a tap, which stops a start on its way. `stale` says that
  the options the VPN was set up with are not those a start would use now, without the fields the service does not read
  (`effective` in `recipe/vpn.rs`); `VpnManager` shows the restart banner by it, and `run.renew` sets the VPN up anew in
  the same run.
- A start without the app has the Core run what it saved of the last apply (`run/replay.rs`), with the settings of now
  for the controller. The Core also saves the empty config it fell back to, so a start that finds `fellBack` in
  `config.general` ends with "No configuration found.". Each run begun so replays anew, as the user may have removed the
  MITM CA since, and nothing is set up before the replay has ended (`awaits_config`). Updating subscriptions, rule sets and
  modules waits until the app opens; pausing by the network does not.
- When the app opens on such a run, `run.begin` has the config made. It is not sent where the Core runs the same one:
  an apply would build new groups, and a url-test group would lose its results. The host keeps an MD5 of what the last
  accepted apply was made of in the file `replayed`, removes it before each apply and patch, and also compares the picks.
  From then on what a panel changed is saved to the settings; until then it is not.
- The app leaving does not stop the run (`ui.gone`), not even a paused one. The host lives as long as the process.
  Before the app erases its data the service leaves the host (`leaveHost`).
- `ServiceState.tellNetworks` tells each host the network (`run.network`) and whether the system keeps this VPN up
  (`ground.always_on`), with or without the app. With on demand on, a start waits up to a second for the host to be told
  the network, or the run would go by the rules until it is paused. A paused run is asked for with `paused` in the topic
  `ground` (`Ground::pause`): the service and its notification stay without a tunnel, as a process with nothing in the
  foreground would not hear of the next network, and pausing and going on again reuse the bound service, but for a
  pause taken back before the service said it is up, after which everything is taken down and set up anew. Where the VPN
  is kept up, it stays, and the Core sends everything direct. `VpnService.isAlwaysOn` answers false while no VPN is up,
  so `VpnService` asks it only once its tunnel is up, takes a start by the system (`SERVICE_INTERFACE`) as a yes, and
  `ServiceConfig` saves the last answer for a start that is paused at once.
- While the app is open, `ServiceState` also tells the host the default network (`run.default_network`), which is the
  tunnel while the VPN is up, for the same topic `network` a desktop has. `DefaultNetworkWatcher` decides what is a new
  report: another network, address or passed validation, even where Wi-Fi and VPN read the same. `run.network` stays
  apart, as it is the network below the VPN and goes on without the app.
- Both services keep their run in `ManagedRuns`. `end()` (a stop, a revoke, `onDestroy`) ends the run at once, without
  waiting for a start in flight, and then releases only what that run took: its modules and the tunnel the Core holds.
  A tunnel opened for a run ended or no longer wanted meanwhile is discarded, never handed to the Core.
- `VpnService.onRevoke()` ends its run in `ManagedRuns`, then sends `VPN_REVOKED` with the `RunId` it ended, encoded by
  `RunId.extras()` and read back by `runIdOf`. Its generation is random per process, so a broadcast an earlier process
  queued ends nothing.
- Android may create an Always-on `VpnService` through `onStartCommand()` without FlClash's binding. The service sends
  the explicit, permission-protected `VPN_START_REQUESTED` broadcast to `ServiceBroadcastReceiver`, which makes it an
  ordinary start. A service whose start came to nothing is stopped again.
- `VpnConsent` asks `VpnService.prepare` once: granted, shown, or no activity to show it. It keeps one system dialog at a
  time and finishes it when its request ends or its activity detaches; each dialog has its own request code, since a
  finished dialog's result can arrive after the next one opened. A proxy run asks for no consent.
- What the notification, the tile and the tips show, and whether MITM is on, is the topic `service_look`
  (`engine/service_look.rs`), which Kotlin reads as `SharedState`. The host also keeps it in `service.json`, for the
  tile while no host is there. Where neither is, Kotlin takes the `sharedState` that v0.9.7 left in the preferences.
  The words are in the language of the setting, else in the one the app has loaded (`ui.language`), else in the
  system's first.
- `ServiceBroadcastReceiver` uses `goAsync()` and an atomic one-shot completion. Normal completion or a nine-second
  watchdog calls `PendingResult.finish()` exactly once; the watchdog releases Android's broadcast lease and does not
  cancel or redefine the underlying lifecycle intent.

### Concord Core

`concord/` is the Rust core: its own git repository (remote `concord-net/concord`), checked out in the FlClash root and not
tracked by it. It reads Clash YAML and speaks JSON-RPC 2.0 on every platform. Both platforms build the Core with Concord's `cargo run -p xtask -- dist`: on desktop
`plugins/setup/setup_hooks/lib/src/dist.dart` runs it and the hook publishes the `concord` it builds as `FlClashCore`; on Android the `:core` module's `cargoCore` task runs it per ABI for `libconcord.so` and builds the JNI
glue in `android/core/jni` over its C ABI. Both builds set `CONCORD_PRODUCT_NAME` from `product_name`, the name Concord gives the MITM CA and the
Android TUN device. `concord-api` (`concord/crates/api`) is the typed service crate over `concord-rpc`.

The Dart side speaks one protocol, JSON-RPC 2.0 with subscriptions, described by `concord/schema/api.json`
(`cargo run -p xtask -- schema` regenerates it, `schema --check` fails when it is stale). `test/core/api/contract_test.dart`
checks every `CoreApi` call's parameters and every DTO's reads against that file, so a method added on the Rust side must be
called there or listed as not called by Dart.

The behaviors Dart depends on without the method signatures showing them are listed with their tests in
`concord/.agents/behaviour-checklist.md`. Concord's internals (crate layers, data path, performance standard, benchmarks,
known gaps against Go) are documented in the Concord repository itself, from `concord/AGENTS.md`; this file keeps only
how FlClash builds, hosts and talks to it.

## Core Protocol And Event Delivery

A method's wire name is `area.verb`, declared once in the `concord-api` method table; arguments are a JSON object in
camelCase. `CoreApi` returns the decoded result or throws a `CoreMethodException` (`lib/core/api/errors.dart`): `code`
is the error's `kind`, or its `reason` when the Core gives one (`rule_set_*` arrive as `rejected` with a `reason`). A
Core out of reach is `core_unavailable` or `transport_*`. A response over 50 KB is decoded in an isolate, as is an event
over 1 MiB, with the frame subscription paused so what follows is taken in the order sent. A batch closes at 50 KB, so
only one large event gets that big. The answer that opens `proxy.watch` is not decoded there at all: the UI isolate
reads its subscription id off the head and hands the bytes to the proxy worker, ahead of the deltas on the same port. A
listing the worker cannot decode fails the worker, which reopens the watch. Streams (`traffic`, `connection`, `log`,
`dns`, `route`, `events`, `proxy`) replace polling; `CoreManager` opens them when the Core is connected, but for the
three under Kept Records below, `ConnectionBook` folds the connections into the open set and `ProxyBook` folds
`proxy.watch` into the proxy listing.
`ProxiesAction` owns that last watch, and the groups shown are built from its listing alone. The watch reports a change
only after the Core's 250 ms of batching, so `CoreManager` reopens it whenever `applies` in the topic `run` has changed.
`initProvider` turns true once `SetupAction.begin` ended, and until it does the screens treat the groups as not yet
known rather than absent: the dock goes by the saved profiles, the group cards draw skeletons and the proxies page
loads. A Core with no config lists nothing, which leaves the groups already shown. Keep arguments, results and event
data as structured JSON values rather than pre-encoded JSON strings; plain domain strings, such as country codes or
provider contents, remain strings.

A profile file's proxies, groups and rules cross the bridge only as the text `run.preview` answers. The host makes the
config itself (`services/host/src/making/`): it reads the source, runs its script, lays the patch over it, resolves the
outbound references, takes out the external controller's keys, loads the result as the Core would, and writes it to
`profiles/final.yaml`, which only the user may read and no backup carries. The Core is given the path and the SHA-256
(`whole` in Concord's `.agents/embedding.md`), and saves the file as it is.

- All of it runs on a thread with a 32 MiB stack (`on_parse_stack`), and no tree leaves that thread: dropping one
  recurses as deep as parsing it did. A script has the Core's limits on memory and time.
- A config that cannot be made is told to the Core as a `fallback`, which refuses every connection, and its file is
  removed.
- A Core whose `core.hello` answers another version is given nothing: one too old to compare the file's digest would run
  a file that another program changed. The user is told to restart it.
- A Core that finds another file, or none, is given a new one once.
- What a config was made of is told by the time and size its files had before any was read (`Stamps`). Taken later, a
  subscription updated meanwhile would pass for the one that was read, and the Core would keep the old nodes.
- An apply that is not forced sends no config when the Core already runs the same one, by the file's digest and by what
  an apply carries beside it (`Known` in `run/applying.rs`).
- Erasing the data ends the writes first (`Writes`), so a config still being made does not bring its file back.

What a user imports or edits is checked by the code that checks a downloaded subscription (`config_of` and `is_config` in
`making/mod.rs`), through `resources.make_config` and `resources.check_config`, so it needs no Core.

Event delivery is intentionally non-blocking. Each stream declares one policy (`latest`, `drop_oldest` or `resync`),
the consumer grants credit, and a batch closes at `maxBatchMs` or `maxBatchBytes`:

- `events` is a `resync` stream: an overflow ends it with a resync and never drops an event silently. The
  rules for it are under Core API Safety in `.agents/rules.md`.
- A slow consumer of `drop_oldest` streams (log, connection, DNS) loses its oldest events and is told how many; a
  `latest` stream keeps only the newest value. Core work never blocks on event delivery.
- A stream with no credit is not polled at all, so after the Flutter engine detaches on Android while the service keeps
  the Core running, nothing is produced for the closed streams.

DNS query events (`concord/crates/dns/src/record.rs`) are one record per resolution that reaches the resolver, cache hits
included (`cached`), carrying the upstream that answered and the `initiator` (`app`, `rule`, `direct`, `proxy` or
`other`). Fake-IP and hosts answers never reach a resolver and are not recorded.

A dial that asks for the same `dialer-proxy` it is already dialing through would loop, so the resolver's tunnel refuses
it with `DialerLoop` and the Core raises a `dialerLoop` event, which the app shows as an error notice whether or not logs
are captured. The custom profile pages flag only the loops FlClash can follow on its own, through a group's own list or
an `include-all-proxies` that no filter, exclude filter or exclude type narrows; what filters and providers pick,
including provider proxies that carry their own `dialer-proxy`, is left to this guard.

`ProxyGroup.fromJson` reads `include-all` as both `include-all-proxies` and `include-all-providers`, as the core does, so
import and quick edit keep it. They take in only what the config declares, which is what some group of the profile
names: its local proxies and the file or url profiles in a `use`. Setting one declares nothing more, so the app's other
proxies and subscriptions stay out, and the core picks from the declared ones by the group's filters. Groups saved by
v0.9.0 kept `include-all-proxies` in their stored `definition`, and it takes effect again.

An event frame carries a list of events, on every platform. In Dart, one that does not decode is logged and left out,
and the rest are delivered.

## User-Facing Core And Delay Feedback

On a desktop, `ActivityBar` in `lib/views/dashboard/widgets/activity_bar.dart` shows the Core in the dashboard's app bar,
next to the edit button, in every phase but `CorePhase.idle`: a Core not started has no part, and an open card of it
leaves as the Core stops. Before it stand the system proxy and the TUN, each while it is switched on or still in effect,
on one pill in the color of the worse of the two, and first the most important of what passes
(`liveStatusSources`), with the rest behind a `+N`. A part has no text: its tooltip and its card say what is wrong. Its
look tells what is in effect, not what is switched on: `run_phase.dart` puts the Core's phase and the empty config
before the host's `tun` and `proxy`, which stay `pending` meanwhile. A status in no color of its own stands on
`chromeSurface` (`statusGroundOf`), a step back from the edit button's fill, except on glass. A part opens its one card under it and never flips
the switch. Without the room for all of it, the bar turns into `LiveStatusButton`.

`LiveStatusButton` in `lib/views/dashboard/widgets/live_status.dart` is the one status surface of a phone, a tablet and
a narrow window, shown outside edit mode. It wears the most important live status (the Core's phase, services that did not start, an app
update, a MITM module waiting for consent, config warnings; `liveStatusSources` in `live_status.dart` lists them) and
opens the deck of them in `live_status_deck.dart`. Its front card sits where a phone's alert sits, or under the bar at
the right edge on a desktop, and a card with a list opens it in place while the rest of the deck steps away. A Core in
its own process (`separateCoreProvider`) adds its starting and running phases; an in-app Core only ever shows having
stopped:

- `coreStatusProvider` remains authoritative. `heldCoreStatusProvider` (`HeldCoreStatus` in
  `lib/providers/state/system.dart`) wraps it in a shared display-only hold so a fast `connecting -> connected` transition
  still shows at least `HeldCoreStatus.minimumStart` (1,500 milliseconds) of progress on both the button and an open deck
  instead of flashing.
- The hold arms only after an observed transition to `connecting`; watching while already connecting does not invent a
  new delay. A real `disconnected` transition cancels the hold immediately so failure is never hidden, while a
  long-running connecting state remains visible after the timer expires.
- A tap always opens the deck. The Core's card restarts a stopped Core at once and asks before force restarting a
  running one, delegating both to `CoreAction`; a starting Core's card has no action. The widgets never start Core
  directly.

Proxy delay testing follows the same failure-safe UI rule. The host queues and runs the tests
(`services/host/src/engine/delays.rs`), and `ProxiesAction` shows its `delays.watch` stream in
`pendingDelayTestsProvider`; a test the Core does not answer leaves the last measurement in place, and the delay-test
bullets under Core API Safety in `.agents/rules.md` give the reasons. A key stays `queued` until the host actually runs
it, so node cards animate a loader for at most `AT_ONCE` nodes (more only for single nodes tapped meanwhile) and show a
static glyph for the rest; a loader on every queued node made fast scrolling drop frames. Results and phases reach the providers as they arrive and the framework folds what lands
within a frame into one rebuild; the host's tray, which rebuilds a native menu, takes them once per 300 ms. A group's delay
test button, the tab page's action and the list page's group header alike, spins while `delayTestingGroupsProvider`
holds the group, and folded into the mobile view's menu it is a disabled item instead; `delayTestPageGroup` marks it,
ignores a second request for the same group, and clears it in `finally`, so an RPC failure cannot leave the button
spinning and remounting a header does not lose the state.

The deck ranks its statuses in the order of `liveStatusSources`: a stopped or starting Core, services that did not
start, an app update, a MITM module waiting for consent, config warnings, a tailnet, then a running Core. The bar
button wears the first one's glyph and, with more than one, the total count. An action that needs confirming, such as a
force restart, does not open an alert over the deck: its card swaps its foot in place, with a cross-fade, for the
question and a Cancel and confirm pair of equal width, at the same size.

A deck grows out of the button that opened it and goes back into it. The button is a `LiveStatusSource`, which hands
over how it looks (`LiveStatusLook`) and leaves its place empty meanwhile, and each status tells where that look lands
in its hero (`LiveStatusLanding`): the button's fill turns into the picture's main part, a download's ring into the
large one, and where the colors do not belong together only the hero's ground takes it over. While it is on its way
`LiveStatusFlightBox` draws that part and `LiveStatusArrival` has the picture leave it out, so a change to either has to
keep the two in the same place. The card is laid out once at its full size. `LiveStatusCardFlow` spans
the page and moves it, and `LiveStatusCardShape` is where it takes touches, so a tap reaches only what is on the screen.
It is drawn from a snapshot on its way, retaken when its card is built anew, and live once it asks or opens a list: an
action that a tap can reach has to be the one in the picture, so it comes from `cardOf` and not from a widget below it.

- `LiveStatusRun` holds the springs, and every run starts from where the last one is with the speed it has.
  `LiveStatusRoute` therefore stays the navigator's until it is back in the button: its `popDisposition` is `doNotPop`,
  and a tap on the button meanwhile turns the same route round instead of pushing another.
- Whatever takes the statuses or the button away sends the deck off as a swipe does, since there is nothing to go back
  into. A button that goes while the deck is already on its way back is still what the deck shrinks to.
- With motion reduced the deck only fades. Without a button, as from the About page, it fades too and shrinks into
  place as an alert does.
- The cards behind are drawn from snapshots that hold their shadow while anything moves, and are built a frame each:
  three live cards cost a Mi 11 half as much again per frame as one.

The dashboard's probe cards, `ServiceStatusCard` and the status card's `ExitStatusContent`, hold nothing back
themselves: a card shows what the host says as it is. What keeps one from flashing a failure through a start and taking
it back is in the host (Route Consistency): no probe leaves on the tap, since the route turns with the Core's epoch
once the listeners are up, and a failure that came back before its deadline stays checking until a second attempt
agrees.

The status card, `StatusCard`, takes two settings that combine freely. `AppSettingProps.statusCardStyle` is how it
looks: its backdrop and start button. `statusCardExitAddress` is what it says: `ExitStatusContent` with the exit
address, or `RunTimeStatusContent` with the run time over the profile and the outbound mode. The second is for a user
who wants no exit address looked up: it never reads `outboundIpProbeProvider`, so nothing it shows may come to depend
on a probe, and the previews in the settings sheet draw `ExitStatusPreview` for the same reason. Both contents lay out
by `statusMetricsOf` and stand equally tall. The card holds the start button and is never removed, so in the
dashboard's edit mode it wears `StatusSettingsBadge` where another card wears its remove badge.

An edit badge hangs `DashboardEditBadge.overhang` past its card's corner, and a tap outside a render box reaches
nothing. So each box in `DashboardFlow` is `DashboardEditBadge.room` larger than its card, editing or not, which keeps
the cards from moving as an edit begins; the gap between boxes and the page's padding are that much smaller.

## Route Consistency

A probe result on the dashboard — the exit IP, a node's exit IP, a service check — either describes the route in
force or is being asked again. The mechanism has three parts.

- The Core is the source of truth for the route. `RouteCounters` (`concord/crates/engine/src/route.rs`) keeps two
  counters. The epoch is a reset, which no answer outlives: a config apply, an IPv6 switch, a start and a stop (the
  listeners, and on Android the TUN with them), and a network change the host reports with `interfaceChanged`, which
  closes every connection. The epoch moves once that work is done, so a probe that left while the listeners or the
  TUN were changing, or over the network just left, carries the older epoch and its failure goes with it. The route
  version is a move, which may send a host to another exit: a Selector, URLTest or Fallback pick changing, a proxy
  provider that updated, a rule set that loaded new content, a GeoIP or GeoSite update, and a mode switch. The groups
  move the version themselves, a health check's pick included, so nothing is polled. `proxy.select` answers `changed`,
  so the connection reset only runs when the pick moved. `route.watch` returns the current counters and, while the
  host holds the watch, every later advance arrives as an event of it; both carry `running`, whether the
  listeners were up as of the last reset. It is read only as the epoch moves, so the host never pairs it with an
  epoch from before a start or a stop finished. Every probe answer carries the counters it started under. Outbound
  IP lookups are cancelled
  by the first lookup under a newer epoch, which frees their probe slots; lookups under one epoch are left alone,
  since the routed target while stopped and a pinned `DIRECT` send the same request.
- The host decides what is asked and what is shown (`engine/probes/` in `services/host`). Its `Route` adds to the
  Core's counters which Core they are of, how often the network changed and whether the Core listens, which decides
  whether the current exit and the services are asked through the rules or through `DIRECT`; an Android start is
  accepted before the VPN exists, so the run itself is no sign of it. Only a Developer build, whose Core never
  listens, takes the run for it. `route.rs` follows `route.watch` while a client can be seen and shows a target. Until
  it has told a route, and again once the Core has gone, no answer describes anything; a new Core is another route
  even where its counters are the same. An answer newer than the route means a move was missed, and the watch is
  opened again.
- `Routed` (`probes/routed.rs`) holds the one answer for each target, a service or an outbound, with one request out
  for each. An answer is taken only if the route is still the one it was asked under. A reset, any change but the
  version's, drops every answer: a watched target shows as checking and is asked again once 300 ms have passed since
  the first of a burst, for a network switch reports more than once and a launch applies the config and starts the
  listeners back to back. That overtakes a request still out. A new route version may have moved any exit, so a
  watched answer is asked again in the same way, but with the `route` the Core gave it, by which the Core says whether
  it stands (`reused`); the host never infers that from groups or chains. What nobody watches is dropped by either.
  Except for the user's own requests and resets, a target is asked at most every five seconds, so a config whose
  providers, rule sets and URL tests land one by one costs one request for each of those. A target waits for one
  reason at a time (`Ask`, least first), and gives it up only for a greater one. A proxy the user switched, in the app
  or the tray, is no churn: what is not answered yet or failed is asked at once. `probe.refresh` is the user's request
  too, and also runs for what nobody watches: the service sheet reads the answers and never watches its rows, because
  one service check is one to four full HTTPS fetches.
  A failure back before its deadline may be the route settling, or a connection that something else closed, as a proxy
  switch does. A watched target therefore stays checking and is asked once more after a second, and shows as failed
  when that agrees under the same route version; one that spent its whole deadline shows at once. A service that
  failed is checked again after one, two and then every five minutes while a client can be seen, with the failure on
  show meanwhile. An outbound waits for a change of route, or for `probe.resumed`, which the app sends each time it
  comes to the front.
  Without a Core the host itself looks up the current exit, directly, and nothing else.
- The app says what it shows and draws the topic `probes`. A widget `watch`es a target of `ServiceStatus` or
  `OutboundIpProbe` and `unwatch`es it on the way out; `WatchedProbes` (`lib/providers/probes.dart`) sends the whole
  list with `probe.watch`, once for the changes of a turn, so a lost or repeated call leaves nothing counted wrong,
  and a client that goes takes its list along. A report of the network (`engine/default_network.rs`) moves the route
  unless the VPN turned with it; in a tunnel extension the Core follows the network.

The quality of an address is looked up by the same task and shown by the same topic, but holds whatever the route:
`ipQualityProvider(ip)` in `lib/providers/ip_quality.dart` is keyed by the outbound IP found, so a route change reaches
it as a new IP and an unchanged IP reuses the result. It is watched for as long as the provider is listened to.

A lookup asks every source that reports VPN, proxy and Tor and waits for all of them, so an address scores the same
whichever answers first; the other sources are asked only while the type is still unknown, and cannot give a score
unless they report those three. The score (`IpQualityExt` in `lib/host/ip_quality.dart`) is the app's own: 100, less
points for the address type and each flag, VPN and proxy in proportion to the sources reporting them, Tor and abuse in
full for any one. No third-party score is read: Scamalytics' terms forbid scraping its pages, and its API quota cannot
serve every install from one key.

A success is saved to the `ip_qualities` table and answers for that IP, across restarts, for three days; a shown result
is asked again when it expires, and `probe.refresh` (the sheet's check again) skips the saved record. A record this
build cannot read is asked again. A failure is not saved and is not tried again by itself, because a retry after an HTTP
429 spends the same per-outbound-IP quota again; a page opened again within five minutes shows it. An address that
nobody shows any more is no longer asked for.

## UI Layer

The UI comes in two layers, plus the app's own widgets:

- `prism_ui`, a path dependency on the submodule `plugins/prism_ui` (repository `chen08209/prism_ui`), is the UI library: the components and design tokens that know nothing of FlClash. Shapes,
  surfaces, motion, colors, the scaffold's layout (`PrismScaffold`, `ScaffoldBar`, `AppBar`), sheets, popups, list rows and groups, buttons, glass, and the glyph engine with the few
  glyphs the components draw themselves (`Glyphs`). It ships no app assets and names nothing from the app; its own
  shader, `plugins/prism_ui/shaders/liquid_glass.frag`, ships with it as a package asset. A change to it lands and publishes there
  first, then this app moves its version constraint. Its `pubspec.yaml`
  is the boundary: it cannot import `package:fl_clash`, Riverpod, or
  anything else it does not declare.
- `lib/ui/` is what FlClash adds on top: the app's glyphs (`AppGlyphs`), the fonts it bundles (`FontFamily`,
  `toJetBrainsMono`), the illustrations of its empty pages (`NullStatusIllustration`), the delay colors,
  `ProfileIdProvider`, and the page chrome built on the package's slots: `Scaffold` in `ui/scaffold/` (search, sort
  mode, keywords, action folding, form sheet foot) and `ListItem` (rows that open a page, menu or dialog). Its barrel `ui/ui.dart` re-exports `prism_ui`, and `ui/icons/icons.dart` re-exports the
  package's icons, so app code imports one barrel for both layers.
- Code ported from other packages keeps only what the app uses, under its upstream license header:
  `plugins/prism_ui/lib/hct/` (material_color_utilities, the three scheme variants at standard contrast),
  `lib/shapes/` (material_new_shapes) and `lib/sliver_list/` (super_sliver_list) in the package, and the QR encoder
  `lib/ui/qr_matrix.dart` in the app. What belongs to the app's own content stays out of the package: QR codes
  and the emoji pattern live in `lib/ui/`, and `PrismApp.emojiFont` hands the pattern down. The package has no native code: the app reads the
  system's colors through `plugins/dynamic_color` and hands them down as seeds.
- `lib/widgets/` holds the components built from them that read a provider or a model: settings rows, subscription
  and profile pieces. `widgets/widgets.dart` re-exports `ui/ui.dart`.

A component that decides what a page does rather than how it lays out belongs in `lib/ui/`, on the slots the package
exposes: `PrismScaffold` takes a bar, header, foot and foot actions and knows nothing of what fills them.

Where the package needs something only the app knows, it takes it from above instead of naming it: `EmojiFont`
gives `EmojiText` the emoji font, which the app passes `PrismApp` as the bundled Twemoji, and `NullStatus` draws any
`Illustration`, which `NullStatusIllustration` implements.

`test/lint/ui_layering_test.dart` walks the imports of every file under `lib/ui`. Nothing they reach may leave
`lib/ui` and `prism_ui`, except `lib/common` files whose own imports stay out of the app, never the `common.dart`
barrel, and none may import Riverpod. A component that needs app state reads what the app provides above its
navigator:

- `ViewScope` (`plugins/prism_ui/lib/view_scope.dart`): the window size, whether the layout is mobile, and the window controls
  over a page. `AppViewScope` in `lib/manager/theme_manager.dart` fills it from `viewSizeProvider`,
  `isMobileViewProvider` and `versionProvider`. It is an `InheritedModel`, so a reader of one value does not rebuild
  when another changes; `context.isMobileView` reads it without listening.
- `MeasureScope` (`plugins/prism_ui/lib/measure.dart`): the `Measure` `PrismApp` builds at the app text scale, which
  `ThemeManager` also assigns to `globalState.measure`.
- The `MediaQuery` text scaler that `PrismApp` sets from its `textScale`: the app text scale behind `.ap(context)`, `.mAp(context)` and
  the `...Of(context)` paddings in `plugins/prism_ui/lib/metrics.dart`. Reading it there makes a widget sized by them rebuild when the
  scale changes; a global copy or a top-level final would keep the scale it was first read at.
- `UiLocalizations` (`plugins/prism_ui/lib/l10n.dart`): the strings the components show themselves. `AppUiLocalizations.delegate`
  in `lib/common/app_localizations.dart` serves them from the ARB strings; a new one needs a getter on both.

A test that builds its own app registers `appLocalizationsDelegate` and `AppUiLocalizations.delegate` and returns `wrapAppScopes` from
`test/helpers/test_app.dart` in its builder, as `TestApp` does.

## Icons

`plugins/prism_ui/lib/icons/` holds the glyph engine and `lib/ui/icons/` the app's glyphs; between them they hold
every icon the app shows. Nothing in `lib/` uses the Material icon font, and
`test/lint/material_icons_test.dart` fails on any `Icons.*` or `AnimatedIcons.*`, so every icon shares one stroke and
can animate its shape.
A `Glyph` is a list of shapes on a 24-unit grid, stroked at `Glyph.strokeWidth` with round caps and joins and
superellipse corners; a curve the primitive shapes cannot draw is a `GlyphPath`, SVG path data traced along the
stroke's center. Each shape has a role that decides its filled form, the way SF Symbols and Fluent pair an
outlined icon with its filled variant:

- `body` fills;
- `detail` is cut out of the fill, and a `solid` detail such as a dot is cut as an area;
- `line` stays a stroke, for parts that belong to no body, like a handle or a link between nodes; it thickens from
  `Glyph.strokeWidth` toward 2.2 as the glyph fills, so a glyph of lines alone still carries weight in a filled button.
  A `solid` line, such as the dots of `AppGlyphs.more`, scales by the same ratio.

`GlyphPainter` paints any point between the two forms. Each body fills inward from its outline, reaching half its
shorter side, which no point of the body lies beyond, as `fill` reaches 1. Details thin away over the first half and
return as cutouts over the second, so a detail is never a stroke and a cutout at once. The glyph is painted opaque into
one layer that carries the color's alpha: a translucent color, such as a disabled one, then stays even where strokes
cross the fill, and a cutout clears only the glyph's own pixels. `GlyphIcon` shows a glyph at a fixed `fill`, taking
its size, color, and fill from `IconTheme` unless it is given its own, as `Icon` does, and mirroring it in right-to-left
text when `Glyph.matchTextDirection` is set.
`AnimatedGlyph` drives a `GlyphIcon` from its `filled` flag and pops briefly when it fills. A glyph whose shape follows
some other state, like the sidebar toggle that tracks the pane's width, is a builder such as
`Glyphs.sidebar(progress)`. A glyph a `prism_ui` component draws goes in `Glyphs`, which `AppGlyphs` forwards under
the same name; any other glyph goes in `AppGlyphs`. Either way it goes in the list `test/icons/glyph_painter_test.dart` runs
through its checks; it is named for what it means in the app, one glyph per meaning, with SF Symbols and Fluent as the
reference for the metaphor. Tests find one with `find.byGlyph` from `test/helpers/glyph_finders.dart`.

Icons are outlined by default and filled inside a filled button: `FilledButton.icon` draws its glyph with `fill: 1`,
because an outline on a tinted container reads weaker than the container it sits in. A glyph with no body only thickens
its lines and still takes `fill: 1`, so the rule holds if the glyph later gains one.
`test/lint/filled_button_glyphs_test.dart` checks every `GlyphIcon` written inside such a button; an icon that reaches
the button from elsewhere, as through a helper that picks the button variant, gets its fill by hand or from
`IconThemeData.fill`. The same goes for a glyph on a solid badge or segment that shows something is on or selected, such
as a dashboard switch's badge or the current outbound mode: it is filled while on and outlined while off, and only by
hand, as the lint does not reach it. Everywhere else fill marks state only: the selected destination, a pinned window, a
lit torch. The phone's floating navigation bar is the one exception: like an iOS tab bar it fills every destination and
marks the selected one by colour alone.

The theme's "filled prefix icons" switch (`ThemeProps.filledPrefixIcons`, on for a new install and off where settings
from before lack it, read only by Flutter so it takes no path and applies live) puts the row prefix glyphs on colored
plates: `AppViewScope` gives `ListLeadingStyle` the table `glyphToneOf` when it is on, and `ListRow` does the swap. Keep the glyph-to-function mapping in
`lib/ui/icons/glyph_tones.dart`, with connections and routing as the fallback. `seededColorScheme` builds the
four plate and ink pairs once per scheme. `GlyphBadge` reads the pair for its group. See Filled prefix icons in
`surfaces.md` for the section rules. Rows with an existing badge or well keep it.

Framework widgets that draw their own icon take it from the theme: a `DropdownMenu` is given its chevrons. The bar's
back and close buttons are the scaffold's own, with `Glyphs.backFor` picking the platform's back glyph. A framework widget added later that paints a Material icon needs the same treatment.

Empty states draw no image assets either. `NullStatus` in `plugins/prism_ui/lib/null_status.dart` shows the glyph of
its `Illustration` (for the app's pages, a `NullStatusIllustration` in `lib/ui/null_status_illustration.dart`) filled
on a shape and among accent marks, each picked at random when it mounts: a circle, a scallop (`cookie9Sided`,
`cookie12Sided`) or a rounded square, as a freer shape cuts in too close to the glyph, and one of
eight arrangements of marks. It enters with one of three choreographies, also picked at random: the shape spins in,
morphs out of a circle, or springs in while the accents orbit into place. It takes one color, `primary` or `error`:
the shape is that color at 15%, the glyph and strong marks the color itself.

`CaptionIcon` is the one icon that does not follow the glyph grid: the window caption buttons keep the one pixel,
pixel-aligned stroke of Windows' 10-pixel caption glyphs on every platform.

## App Bar Actions

`Scaffold` (`lib/ui/scaffold/`) shows at most three bar buttons in the mobile view and four in other views,
including the overflow menu button. `ViewScope.isMobileOf` follows the view width, so a narrow desktop window
also uses the mobile limit. A page supplies foldable actions through `primaryAction`, `iconActions`, `menuItems`
and, while searching, `searchActions`. Custom widgets in `actions` never fold. When actions overflow, reserve one
button for the menu and keep search first, then the primary action, then as many other actions as fit. A folded
action that is loading appears disabled. Group the first two buttons when possible and keep the menu separate.
When three actions precede the menu and search leads, search stands alone and the next two form a group.
On the proxies tab the mobile view shows search, locate and the menu, which holds the folded delay test; a pull
tests delays too. Other views show search, a group with the filled delay bolt and locate, and the menu. The
dashboard tab picker keeps the delay bolt at every width and omits locate.
The bar holds `primaryAction` everywhere, a phone's home page above the fixed navigation bar included, and nothing in
the app floats an action button: a secondary action such as selecting every app goes into `menuItems`. Saving or
confirming, in a page, a side sheet or a form, is a check in `confirmationAction`, never among `iconActions`: it ends
the bar and never folds, and only a form sheet moves it to its foot (Forms). Bar buttons are glyphs with tooltips,
select all included. The pages that edit the current profile in place, its extension, the dashboard's profile detail
and a custom profile, share `ApplyScope` (`lib/views/profiles/apply_scope.dart`), which gives Apply now for
`confirmationAction`, gray until the host says that something is unapplied, absent for another profile or without a
Core, and has the host apply what is left of the running profile as the page closes. Its glyph is an arrow into a ring, `AppGlyphs.apply`: a
check saves, the arrow sends what is already saved to the Core. Actions on a
multi-selection, such as delete and select all, go into `selectionActions` instead: the bar keeps them in sight as
one button group that takes a single slot beside the search button, so they never fold. A sheet's close button
always leads its bar, whatever actions follow, as SwiftUI places a close in `.cancellationAction`; a pushed page puts
its back button there instead. A report of the page's state, such as the dashboard's config warnings count, goes in
`statusActions`, which stand before every button and never fold, so an action such as edit keeps the bar's end.

The search button opens its field in place, as iOS 27 does on a page above a tab bar (Search in
`ios-measurements.md`): the button's group grows into the field on one spring while what it covers fades out, and
the selection and `searchActions` buttons lead the field. A compact bar, a phone's or a side sheet's, gives the field its whole width,
title and back or close button included, and ends it with a cancel button that clears the query and closes it; a
regular bar keeps its title and opens a 280 dp field at its end, as iPadOS does, which folds back once it is left empty
and loses focus. Closing, the field settles on the button group before it fades, so the group's glyphs come up inside
one pill. A bottom sheet, and a phone page pushed over the one with the tab bar, keep their field docked over their foot
instead, as iOS 27 docks the search of a page with no tab bar under it: in sight at rest, with a cancel button beside
it while the field has focus or a query, under a bar that keeps its own buttons. The buttons beside a field share its
`TextFieldTapRegion`, since a mouse press anywhere else takes the field's focus before the button sees a tap.

Every search field is a `SearchField`: iOS 27's glyph and filled clear button, and a focus ring only where a key or a
remote moved focus. The bar's field, the docked one and the editor's find bar stand with the buttons beside them on one
`GooSurface` (`plugins/prism_ui/lib/goo.dart`), which draws its `GooPane`s, pills in rows, as one fill or one pane of glass. A field
swells and stretches under a finger as a button does, and a pressed pane flows into its neighbors in the row, as iOS
merges glass that shares a container; at rest the blend reaches no further than buttons stand apart, so nothing bulges.
The buttons beside a bar's or a sheet's field grow out of its ends as it opens and sink back as it closes. Under a
`GooSurface`, `TonalButtonTheme` puts each icon button on a pane and `TonalButtonGroup` its group on one; every button
beside a search field is a bar button that way, the docked field's cancel in `TonalButtonSize.docked`, as tall as the
field, never a bare Material one. The outline is a path built from the same smooth minimum the glass shader blends with
(`gooGeometry`), so the clip and the bevel agree.

Actions on what the page edits as a whole, such as renaming the custom profile or viewing its final config, go into
`titleMenuItems` rather than the bar: the title shows a chevron and opens them, as an iOS document's title menu does.
The menu opens from the title's start edge (`PopupPlacement.overAnchorStart`), since the bar's own menus, which open
from their end edge, would cover the back button there. The title has no glass at rest (`PopupAnchor.bare`), so its
drop of glass stands 12 by 6 dp clear of the text and fades in over 100 ms and out as the return is absorbed.

A bar under a sheet drops its actions and keeps its title and back or close button. `Scaffold` fades the actions
out with the entrance of a sheet laid over its page, or over the sheet it is a page of, so none on the layer below
reads as an action of the sheet on top; `sheetCoverOf` in `plugins/prism_ui/lib/sheet_navigator.dart` reads that entrance, which a sheet route hands
down through `SheetCoverRouteMixin`, as `SnapSheetRoute` and `ModalSideSheetRoute` do.

## Tab Switchers

Two controls switch a page between a few views, and each has one place.

- `SegmentedControl` (`plugins/prism_ui/lib/segmented_control.dart`) is iOS 27's UISegmentedControl as measured, at 44 tall
  with 15 pt labels (iOS is 32 and 13; Segmented control in `.agents/ios-measurements.md`), and the theme page's
  switcher: the text scale choice, the palette's pickers, the traffic statistics' day, week and month, the requests
  page's connections, HTTP and DNS, the log level filter on desktop, and the tabs of a record's detail
  (`DetailTabs`, full width on a phone, on desktop `140` a tab at most, narrower in a pane that cannot hold them, where
  a label ellipsizes rather than the control scrolling). A page leaves
  `segmentedControlOverhangY` above and below it for the lens. At rest it is solid, a raised track under a `primary`
  thumb with `onPrimary` labels. A press on the thumb lifts it to a droplet that follows the finger and stretches
  with its speed; letting go chooses the segment under the finger. With Liquid Glass on the lifted droplet is the
  dock's `lens`, its fill fading out as it lifts and the labels in it turning `onSurface`; the track stays a plain
  fill, as iOS's is. It parts no colors, unlike the dock's: over the track's edges that drew blotches at its corners.
  On `ultra` a second pane bends the labels at its rim, through `LensContent` (`plugins/prism_ui/lib/lens_content.dart`)
  as the dock's lens bends its destinations, but shallower and without magnifying them, as iOS magnifies nothing
  here. The lens casts its shadow through `LiquidGlass.shadows`, which keeps it outside the pane: drawn as a
  decoration under the clear pane it showed through, a grey smudge 15 levels darker than the track on a light page.
- `ConnectedButton` and `ConnectedButtonGroup` are M3 Expressive's connected buttons and stay on the home page's
  dashboard cards (outbound mode, the live connections feed), where the switch is the card's content and may carry a
  glyph or a count. No other page uses them. Do not add a fourth look.
- The proxies page's group tabs are none of these: a strip of chips that scrolls and offers a menu of every group once
  they overflow is navigation among dozens of groups, not a switch between a few views, so it stays a run of choice
  chips (Chosen segment in `.agents/surfaces.md`).

A held or sliding `SegmentedControl` lens reaches past the control, 6.3 above and below and 11.4 past its ends where
it stands, and more when dragged and flicked: up to 10 above and below when it squashes on stopping, and up to 36
past an end it is dragged to while it stretches (segments up to 120 wide; wider ones stretch further).
`segmentedControlOverhangY` is the first of those, and the theme page's text scale control leaves it between itself
and the card under it: a clipping ancestor cuts the lens and a later sibling paints over it. A glass lens's shadow
reaches further than that, past the palette's 16 too, so the text scale control is painted after its card and the
palette's after its picker, and the shadow falls on them. Across, a page margin is 16 to 20, so a lens dragged to an
end goes up to 20 past the screen's edge on a phone.

The control itself is sized by its constraints alone and is its own repaint boundary, so a lens's frames lay out and
repaint nothing outside it, and a frame of a drag on glass takes one snapshot, for the lens and on `ultra` the pane
that bends its labels: `segmented_control_test.dart` in `prism_ui` pins both, with the labels' boundary left
unpainted.

On a Mi 11 (Snapdragon 888 at 120 Hz, release), before `ultra` bent the labels, which adds a pane and an offscreen
layer to every frame of the lens and has not been timed: pressing, dragging and tapping across a three segment control,
2.8 to 3.0% of the frames on `ultra` glass took the raster thread past 8.3 ms, against 1.9 to 2.0% for the earlier control
with a glass track and 0 or 1 frame in 3150 with glass off; `standard` had none. With the GPU's lowest clock raised to
540 MHz `ultra` had 0 or 1 late frame against the earlier control's 26 or 27, and at the default clock leaving the
shadow out changed nothing, so the late frames are put down to the GPU idling at a low clock between gestures. The
clock itself was not sampled, so that is an inference. It is accepted: nothing holds the clock up, and `ultra` keeps
its look.

## Popup Motion

`AnchoredPopupRoute` follows WWDC25's account of iOS 26 menus: one that grows out of a control keeps the two continuous,
so closing returns it into the control on the same platter, its content blurring out first. Apple documents only the
opening; one opened at a point (a context menu) has no control to return into and shrinks toward the point to
`_dismissScale` as it fades, as iOS context menus do.

The opening follows iOS 27 as traced from a bar button's menu: one spring swells a round platter out of the control
into the card while the control's glass sinks into it as a droplet, flowing into the platter as goo, and a second,
later spring squares off the corners. The measured springs and timings, and where FlClash deliberately departs from
them, are in Bar button menu open and return in `ios-measurements.md`.

What turns into the popup is the nearest `PopupSource` above the `PopupAnchor`: a `TonalButtonGroup` is one, so the
whole group goes and returns whichever of its buttons was pressed, and an anchor outside a group brings its own. The
source is captured without its surface and hidden, and `GooPaneHider` takes its pane off a `GooSurface`, which paints
the panes itself. A group is captured again as the popup closes, since its other buttons may have changed meanwhile, and
any popup returns to where its source then stands. When the source is gone by then, as when a group falls to one button
and the bar builds that one alone, there is nothing to return into and the popup dissolves like one opened at a point.

A sub menu is a `PopupMenuCard` laid out once at full size. One spring (`_unfold` in `plugins/prism_ui/lib/popup.dart`) moves
its surface and clip from the item that opened it to its bounds, recedes the parent, and reveals the items, so a fold
caught mid-unfold turns back with the speed it had. The parent's item hides under the sub menu's header, which draws
it again, and the sub menu is removed only once it stands on that item. A popup closed with a sub menu open returns
that sub menu alone, as iOS does: the platter starts from its card (`_PopupSurface`) and the levels below drop out,
since bare glass cards would show the parent's rows through the sub menu.

A `PopupAnchor` opens on its button's pointer down, as an iOS menu that is a button's primary action does, and the
press carries on into the menu. `_PopupPressRecognizer` claims the pointer then, so the button's own tap and its
tooltip's long press stand down. In a scroll view, as the settings rows are, it first waits `kPressTimeout`, as iOS
scroll views hold back a touch, so a drag from the button scrolls and a quicker tap opens the popup on its release. The
pointer's moves and release keep reaching the button, so the box hands them on (`_CarriedPress`) and lets go of the
`ElasticPress` around it. The menu follows them only once they leave the slop, since it covers the button and a press
let go where it went down would pick what now lies under it, and drives its own `ElasticPress` with them through
`ElasticPress.maybeOf`. The box tells a disabled button by the `onTap` of its first `InkResponse`, and holds the popup's
`placement`, since it opens before the button's `onPressed` would run.

The menu stands in an `ElasticPress` of its own with `pullPastEdges`: it swells under a press and stretches only toward
a finger that strays past it, so sliding over the items or scrolling leaves it in place. A press on a row belongs to the
menu rather than the row's `InkWell`, which keeps only hover, focus, and keys: `_RowPressRecognizer` highlights the row
under the finger as it slides, hit testing where the menu paints (`ElasticPress.paintBoundsOf`), with a selection click
on each change, and picks the one it is let go on, or none off the rows. It claims the pointer only on release, so a
menu long enough to scroll takes a drag first and drops the press. A press that rests for `_dwellDuration` on an item
with a sub menu opens it, and one that rests on an open sub menu's header folds it back, each with a click as the
highlight moves; the finger then stands on the header or on the item it folded into, and letting go there changes
nothing. A tap that opens or folds a sub menu clicks no more than a tap on any item does, as iOS menus give selection
feedback only to a sliding press.

## Row Actions And Sort Mode

A list row or card carries no trailing more button. Its secondary actions go into a `ContextMenuRegion`, which opens
them on a right click, a touch long press, the menu key or Shift+F10 of a focused row, and, under an enabled
`RemoteFocusAdapter` (Android TV), a select key held past the long-press timeout; a short select there still presses
the row, on key up rather than key down. A tap keeps the row's main action. A row whose tap does something other than
open its page, as a profile card's tap selects the profile, may carry a trailing button to that page, as iOS's detail
button does, built as a `DetailButton`, whose icon box is fixed at the `DisclosureIndicator`'s size so it stays on the column the
indicator and the handle share; a trailing button that repeats the row's own tap is never added. A row whose tap opens a page shows
a `DisclosureIndicator` there instead, as a script or a rule-set proxy provider does. A provider opens its content on
a tap, read-only unless it is a local text file the app owns, and keeps a second action on its trailing button: editing
for a proxy provider backed by a text file, the options dialog for an app rule provider.

A long press can mean only one thing on a row. Where rows have no context menu, as in a plain list editor, the global or
profile rules or the custom proxies, the row drags from itself and there is no sort button.
Where they have one, the list reorders only in a sort mode. When the list is the page, `Scaffold` owns the mode as
it owns search and selection, and the page passes `canSort` for the toggle in its bar. Changes apply as they are made,
so nothing confirms them: while the mode is on, the bar shows only its toggle, selected, and the back or close button
fades in place rather than offer the same way out twice, as iOS hides its back button while editing; a system back still
ends the mode. A list that is one section of its page, as the custom profile's proxy groups are, keeps its own
`SortModeScope` around its rows and its toggle in its header and leaves the page bar alone, back button included; its
header keeps adding while it sorts, and a system back ends its mode before it leaves the page. Each row sits in a
`SortableItem`, which reads the scope: while it sorts `DecorationListItem` drops its tap and context menu, anywhere on
the row drags it, and `SortableTrailing` springs a `SortHandle` in from the row's trailing edge while the
trailing it replaces shrinks away. The motion is painted, not built, and the row relayouts only while the two widths
differ, since every row on screen animates at once. A page that only reorders, such as the profiles sort sheet or a
group's members, shows its `SortHandle`s without a mode. A row lifts through `ReorderDragStartListener`, by the pointer
and not the platform, the dashboard's edit mode included: every pointer but a mouse or trackpad waits for a long press,
so a swipe that starts on a row or its handle scrolls; those two need none, with a wheel to scroll and a right click for
the menu, so a vertical drag from a row reorders where it would scroll, and a click or a sideways drag still reaches what the row
holds. `BaseScrollBehavior` lets a mouse drag scroll at the same 1 dp, and the row wins that tie only because its
recognizer is nearer the pointer, so a larger threshold would hand the drag to the scroll view. The dashboard
places its cards itself, in one column or two, so `DashboardFlow` holds recognizers of its own, which follow a drag
both ways and keep this rule but for the wait: a touch lifts a card after the tenth of a second the iOS home screen
waits in its edit mode (Home screen edit mode in `ios-measurements.md`). A handle only marks the row, which carries the listener itself, so a press anywhere on the row lifts it. With focus a
select key lifts a handle's row for the up and down keys to move through the enclosing `SliverReorderableList`'s own
`onReorderItem`, which is how a remote sorts.

## Quick Edit

Quick edit, the compose button that opens what a page edits as text in an `EditorPage`, appears only where that text is
the whole of it: a full list or section, such as a custom profile's rules, its proxies as share links, or its DNS, NTP
and sniffer sections, or one isolated item, such as the definition of the proxy group or proxy a form edits. A page
that edits only part of something other settings also write offers none, since its document would show a fragment and
reject what it leaves out. The app-wide DNS page is that case, a few keys laid over the DNS of every URL and file
profile, so only the profile's DNS spec mixes in `OverrideQuickEdit`. So is the custom profile's TUN page: it picks a
few keys of a `tun` section the network settings own, so its spec does not mix in `OverrideQuickEdit`.

## Where A Route Opens

On desktop each navigation destination has its own `Navigator` (`_NavigationPage` in `lib/pages/home.dart`). A mobile
destination normally opens everything on the root navigator, `rootNavigatorKey` in `plugins/prism_ui/lib/navigator.dart`.
When a desktop window narrows, a destination with a route above its first page keeps its navigator through the last
route's exit transition. That preserves the page's state, including unsaved input. While that destination is shown,
both kinds of bottom bar give way and the page gets the full safe area. A desktop-only destination with an open
stack stays in `homePagesProvider` but gains no mobile bar item. Back goes through the shown navigator's `maybePop`
so the page can still decline it. A search layer on the first page alone does not keep the navigator.

A route takes the navigator of the context it opens from: `BaseNavigator.push`, `showExtend`, `showSheet`, `showFormSheet` and
`showSnapSheet` all do, so a page or sheet opened from a destination stays beside the navigation rail, leaves the rail usable, and
stays in that destination's stack when the user switches away and back. `sheetNavigatorOf` lifts a sheet out of a
paged sheet's own `SheetPagesNavigator`, never past the destination.

The root navigator is only for what belongs to no single destination:

- dialogs, which `dialogs` in `lib/common/dialog.dart` hosts on the root unless it is given a context, and the notifier;
- a gate in front of the whole app, such as `requestDisclaimerConsent`;
- work that starts with no page behind it: a deep link, the tray, a hotkey, the update check.

Never reach for the root to open a page or sheet from a page, whether through `rootNavigatorKey`,
`globalState.navigatorKey`, `rootNavigator: true` or `useRootNavigator: true`, and never push a page from the context of
something on the root, such as a dialog: the page lands on the root too and covers the rail.

The mistake only shows in the desktop layout, and `TestApp` has nothing but the root navigator. A test that guards
where a route opens hosts the page in a nested `Navigator`, as the desktop case of a new custom profile in
`test/features/profile_views_test.dart` does.

## Settings Rows

`lib/widgets/config_item.dart` holds the shared settings-row vocabulary: `ConfigToggleItem`, `ConfigOptionsItem`,
`ConfigTextItem`, and `ConfigListEditItem`. Each takes a `selector` (a `ProviderListenable`, normally
`someProvider.select(...)`) and an `onChanged(ref, value)` writer, and watches its own selector so changing one setting
rebuilds one row instead of the whole section. Titles and subtitles are `ConfigLabel` callbacks that receive
`AppLocalizations`, which keeps literal labels such as `IPv6` and localized labels in the same shape.

Build settings screens from these directly, or from a file-local helper that binds one provider once — see `_networkToggle`
in `lib/views/config/network.dart` and `_appSettingToggle` in `lib/views/config/general.dart`. Declare a named
`ConsumerWidget` only when a row is genuinely reused across screens. Rows with bespoke behaviour — a custom dialog, a derived value, or a
second provider write — stay hand-written rather than growing extra parameters on the shared items.

In an inset grouped list (`generateSection`, `generateAnimatedSection`), a row's subtitle shows its value or state,
never what the setting does, and holds one piece of information: two facts are never joined into one subtitle with
`·`. A module's arguments are the exception: a third party names them, so each row's subtitle is its author's
description, and a text argument's value stands at the row's end. Most groups have no `footer`.
A footer, when a group has one, is drawn by `ListFooter` and holds only what the
row cannot say and what changes the outcome, one sentence per setting that names it, such as a platform limit; a
note that depends on a state shows only in that state, and steps to install or do something belong in the dialog
that starts them. A list or map edit page is the exception: its description says what to enter and when it takes
effect. A section header carries its title, set as iOS 27 sets a grouped list's header in `headline` and the
footer's `onSurfaceVariant`, and at most a few actions on the group, as `IconButtonData`: `ListHeader` draws them
bare, as 22 dp glyphs in `primary` without a fill, each in a target `listRowMinHeight` wide, the last glyph's ink on
the end inset. A toggled one shows a check. A header ends its title 6 dp above the group, as iOS does, and actions
neither move the title nor grow the header: their targets reach up into the gap above it, never below it. No header
gains or loses all its actions while shown. A group with a selection swaps them for delete and select all, never a text
button.
`generateSection` is the only section builder. Pages and sheets lay their groups inside `context.listInsets.page()`,
the width rule of the Inset grouped list section in `.agents/ios-measurements.md`, never a literal margin.
A grouped page or sheet starts at `contentTopPadding`. `SectionsView` and `SliverSections` mark the opening
section after any banner. Its title or untitled card starts there without a gap. Subsequent sections get the
usual spacing from `ListHeader` or `ListSectionGap`. Omit empty sections and use `SectionColumn` when a
single child builds several sections. Keep an `ErrorBanner` in the banner slot, pinned for slivers.
`generateGroup` gives the rows alone, for a group under a header its caller lays out, such as an `InfoHeader`.
Such self-drawn sections stand `infoSectionSpacing` apart with their content `infoSectionContentGap` below the header,
never `listSectionGap`. A row's own padding starts at `listInsets.leading` and ends a trailing glyph at
`listInsets.trailing` less what its widget leaves beside the glyph (`Checkbox.edgeInset`, `Switch.edgeInset`,
`IconButton.edgeInsetOf`, `MinIconButtonTheme.edgeInsetOf`, `ListItem.chevronInset`). A grid or card whose height is a
row's takes it from `listRowExtent`, the rule `ListRow` lays out by.

A row that opens a page, `ListItem.open`, ends in `AppGlyphs.chevronForward` unless it passes its own
`trailing`, as iOS settings rows do. A row that opens a dialog in place, `ListItem.input`, has no chevron. A setting
that takes one of a few values is an iOS pop-up row, `ListItem.options` or `ConfigOptionsItem`: it ends in its value and
`AppGlyphs.picker`, and a tap anywhere on it opens a `PopupMenu` out of that value with the current option
checked. Its items are text alone, as an iOS picker's are; glyphs belong to menus of actions. One value is never picked
from a radio dialog or a row of selectable chips; a button that picks one, as the theme's scheme variant does, opens the
same menu through a `PopupAnchor`. A pick from a menu that returns into its control runs only once the popup has
landed, so a setting that rebuilds the app, such as the language, never does so under the returning platter; the
control shows its value with `PopupValueText`, which blurs across to the new value while the control eases to its
width. A menu opened at a point, as a context menu or the editor's is, runs its pick at once. A menu capped by
`maxVisibleItems`, such as the proxy group tabs' more menu with every group in it, builds only the rows in view and
takes its width from its labels measured as `EmojiText` lays them out.

Copy calls a proxy a proxy (`Proxy`, 代理) everywhere except the members of a custom profile's proxy group, the one
place it says node (`Node`, 节点): the member list and the picker its add entry opens. A key names one concept in
every locale, and a key two contexts share is split into two.

## Forms

A form that edits more than one value opens with `showFormSheet` (`plugins/prism_ui/lib/sheet.dart`): a bottom sheet in the mobile
layout, and elsewhere a card `FormSheetRoute` centers over the navigator, as iPad and macOS present a form sheet, moving
as an alert does. An open desktop form keeps its card when the window narrows, even while a new form opens as a
bottom sheet over it. Both give the page `SheetType.bottomSheet` or `SheetType.formSheet`, compact sheets that share
`Scaffold`'s sheet bar, so one page serves both: `FormPage` for a plain form, or the page a `NestedPagedSheet`
pushes for the custom profile editors. Its values sit in `FormRow`s inside `generateSection` groups, each field a
`FormRowTextField`, bare and set against the end in both, so a focused field's only outline is its row's focus ring.
`RenderEditable` ends a field's text short of its end by the caret's margin, so the field ends its hint as short and
reaches as far into the row's padding: the caret follows the hint or the text, and the text ends where another row's
value does. The
save is the scaffold's `confirmationAction`: last in a bottom sheet's bar, and in a form sheet the filled default beside
Cancel, which takes the close's place, in a row of alert buttons at the first page's foot, as SwiftUI places a
confirmation action on macOS; other actions, such as quick edit, stay in the bar. A row cannot hold an error line, so a
save the form refuses marks the row `invalid` and says why in the `ErrorBanner` above the groups, which follows each
edit from then on. A prompt for one value, such as a URL import, a rename or a password, stays an alert (`AlertDialog`,
`InputDialog`), as on every Apple platform; a key with its value, as `MapEditView` adds, is two values and a form.
An alert raised while focus is in a form sheet opens on the sheet's
navigator, centered on the card rather than on the window: `Dialogs` follows the focused route when it is an
`AlertHostRoute`, which the form sheet and every alert are.

## Keyboard Insets

The soft keyboard moves `MediaQuery.viewInsets` on every frame of its animation, so whatever depends on them rebuilds
and relays out at frame rate for a few hundred milliseconds. `ThemeManager` wraps the whole app in a `LayoutBuilder`,
which runs every one of those rebuilds inside the layout phase; in a profile trace they show up there, not under
`BUILD`.

- A page the user is not typing in holds its bottom inset through `KeyboardInsetHold`
  (`plugins/prism_ui/lib/keyboard_inset_hold.dart`). Pages under another route and inactive tabs are still laid out, offstage or
  not, and without it every page the app keeps relaid out, and rebuilt under its `LayoutBuilder`s, with each frame of a
  keyboard raised by a dialog or sheet on top. The home route, each home tab, `CardPageRoute`, `FadePageRoute` and
  the open-container route wrap their page in one; a new page route type does the same.
- A widget high in the tree reads the aspect it needs (`MediaQuery.paddingOf`, `viewInsetsOf`, ...), never
  `MediaQuery.of` or `MediaQuery.removePadding(context: ...)` on its own context, which subscribes it to every inset
  change. Move such a read into a small widget of its own below it, as `_AppMediaQuery` in `ThemeManager`,
  `_BodyPadding` in `lib/pages/home.dart`, `_SidePaddingRemoved` in `AppSidebarContainer`, `_KeyboardViewport` in
  `plugins/prism_ui/lib/snap_sheet.dart` and the `SafeArea` around the docked search field in `Scaffold` do.
- A bottom sheet makes room for the keyboard itself: the keyboard raises the sheet's foot (Bottom Sheet Motion), and
  `_WithoutKeyboard` removes the bottom inset from the content's `MediaQuery`, so nothing inside a sheet,
  `Scaffold` included, adds keyboard space. A nested sheet must not carry the keyboard through its pages:
  `NavigatorResizable` learns a page's new size a frame late, and the sheet would trail the keyboard by a frame.
- The keyboard moves a bottom sheet as it is painted. `_RenderSheetViewport` lays the surface out as tall as the view
  whatever the keyboard. A keyboard frame then lays out and paints nothing inside the sheet unless the height it shows
  changes.
- Android lowers the inset one to three frames after the focus leaves a field, so a sheet that waits for the inset
  moves after the page it holds. `KeyboardDeparture` (`plugins/prism_ui/lib/keyboard_departure.dart`) starts the
  keyboard's departure on the focus change instead: the focus leaves editable text while the inset is up, and the
  departure ends when the inset is down or rises past where it left; only another focus change starts one again.
  Whether a focus types is `editableTextOf` in `plugins/prism_ui/lib/focus_keyboard.dart`, the one place that
  decides it. What a sheet does meanwhile is in Bottom Sheet Motion.

## Rebuild Scopes

A `LayoutBuilder` runs the rebuilds of everything under it inside its own layout, so a widget rebuilding there marks
the builder for layout, and that climbs to the nearest relayout boundary. Flutter marks every render object it lays
out for paint, so the nearest repaint boundary above that path repaints too. Under the home shell's `LayoutBuilder`
that was the whole home route: a spinner turning in a page, or the dock's lens moving, relaid out and repainted the
page on every frame, and the glass over it captured every band again, the bar's included, though nothing under the
bar had changed. `Scaffold` itself lays out without one: its body takes the bar's height from the bar's preferred
size, not from a layout.

So the body and the dock each take their rebuilds in a scope of their own: a `LayoutBuilder` under a repaint boundary
that is also a relayout boundary. `Scaffold`'s `_BodyScope` sizes itself to the most the scaffold allows, which
the scaffold never reads back, and lays the body out under it as before; `NavigationDock` sizes itself as it always
was, full width and its bar's height, and lays its boundary out tight. A rebuild inside either relays out and
repaints only that layer.

Inside `_BodyScope`, `PrismScaffold` gives `header`, `body` and `foot` their own `RepaintBoundary` layers (and
`FloatingHeaderBody` and `FloatingFootBar` isolate their floating chrome from their scrolling `body` the same way).
`FloatingScrollbar` and other scroll-driven paint invalidations inside `body` then stay on `body`'s layer instead of
repainting `header` or `foot` on every scroll frame, while `_BodyScope` still absorbs rebuilds from both `body` and
`foot`. A `LiquidGlass` pane inside `foot` marks `alwaysNeedsAddToScene`, so `LiquidGlassHost` still recaptures the
scrolling backdrop at compositing time with zero repaints of `foot`. `test/widgets/scaffold_repaint_test.dart` and
`plugins/prism_ui/test/widgets/scaffold_repaint_test.dart` pin this.

`ThemeManager`'s view-size `LayoutBuilder` encloses the whole app, so every rebuild outside a nearer scope runs in its
layout, among them each route's transition builder on every frame of a push or pop. It sits between two repaint
boundaries, so such a frame repaints that one builder rather than the app from the root. A bar item lifted into an
overlay (`BarItemPresence`) and a row a push opens from (`OpenContainer`) each keep a boundary of their own as well:
the one animates over the routes, and the other's ink keeps spreading through the push, which would otherwise repaint
the overlay or the whole section with them on every frame. `test/widgets/route_transition_repaint_test.dart` pins this.

A value that only moves things reaches layout without a rebuild. `TableCells` and `TableColumnResizer`
(`plugins/prism_ui/lib/table_layout.dart`) listen to the column widths `TableColumnWidthsMixin` holds, so dragging a
column's edge or resizing the window lays the built rows out again. In a table that uses the mixin, a row's
`MemoBuilder` therefore takes the columns it shows as an input, never their widths. The mixin's `columnWidths` goes only
to the subtree of the builder that calls `layOutColumns`, which may notify it in the middle of that build.

## Bottom Sheet Motion

`SnapSheetRoute` follows the iOS 27 sheet as measured (Sheet in `ios-measurements.md`).

- A sheet rests at 9/16 of the view and drags up to 0.9 (`snapSheetDetents` in `plugins/prism_ui/lib/snap_sheet.dart`),
  whatever its content: short content leaves the rest blank, and a page pushed inside the sheet does not resize it. Only
  the form card of the desktop layout sizes to its content. A sheet that needs other heights passes
  `SheetProps(detents: ...)` where it is shown, never a fixed `SizedBox` or `ConstrainedBox` inside its content.
- One spring, UIKit's, moves a sheet: presenting, closing, a detent change and a spring back all trace it within a
  point. A release thrown toward its target keeps its velocity and lands with UIKit's slight overshoot; a release away
  from its target loses its velocity and lands dead.
- A release lands on the detent, or the dismissal, nearest to where `UIScrollView.DecelerationRate.fast` projects it.
  With no velocity a sheet closes once it is let go past half of its shortest detent.
- The sheet follows the finger one to one below its shortest detent and stops at its tallest, with no stretch.
- On the content, a drag up grows the sheet first and scrolls the content with what is left, in one gesture. A drag
  down moves the sheet only when it began with the content at its top; one that scrolls the content back to its top
  stops there, as iOS bounces it rather than handing it to the sheet.
- The keyboard raises the sheet's foot: a detent keeps what it shows above the keyboard, as a custom detent does on
  iOS, up to a peek below the top. iOS lifts a medium sheet to its large detent instead, which a phone's keyboard,
  about as tall as the gap between them, makes nearly the same. Since the sheet's height is a function of the inset,
  it moves with the keyboard on every frame and lands back where it was.
- While the keyboard leaves, a sheet heads for where it rests without the keyboard, from where it stands, along one
  critically damped sheet spring, as iOS 27 runs a content-sized detent re-resolved with the push
  (`.agents/ios-measurements.md`, Sheet). It no longer stands on the inset, and what is still behind the keyboard
  stays there. Before, a push, pop or drag back to a taller page in a nested sheet grew the pages from the
  transition's first frame while the inset started down a few frames later, so the sheet rose toward the taller page
  and then fell with the keyboard.
- A bottom sheet's spring heads for the detent it rests at. A form card's heads for where the card rests on the page its
  pages' transition ends on: `NavigatorResizable`, which measures the pages and runs their size from one to the next,
  gives that page's measured height (`KeyboardDeparture.destination`), and the card fits it to its room. With no
  transition, or before the page it ends on is measured, the target is where the card rests now, so it can move when
  the measure comes. The target is read on every frame and moves only with that measured height, another transition, a
  drag back let go short, or the focus coming back to a field; the spring then starts again from where the card stands
  and may turn it.
- On a phone the spring is `_SheetModel`'s `_Gliding` activity, so the sheet's height, its placement, its drag and
  its settle read one height; the form card on a tablet runs its top the same way (`_RenderFormSheetLayout`).
  Neither asks for a frame once the spring has arrived; the inset, the focus or the pages wake them. A drag that
  holds the sheet when the keyboard starts to leave keeps it throughout: the sheet stays on the inset and follows
  the finger, back up too, and only the drag's own release or cancel, through `dragEnd`, decides whether a sheet or
  route it pulled down comes back or closes; the spring takes the sheet from there if the keyboard is still leaving.
  Only a drag or a wheel that starts once the spring runs is dropped until the inset is down, as iOS 27 drops a pan
  begun after the keyboard starts down (`.agents/ios-measurements.md`, Sheet). After that a drag by the
  handle or the content takes the sheet from where it stands, past the tallest detent too: the handle moves it 1:1
  down or stretches it up, the content scrolls over a sheet that stands, and the release settles to a detent from
  there.
- `test/widgets/sheet_keyboard_leaving_test.dart` holds these for a phone and a tablet, a 330 keyboard over 16 frames
  and a 200 one, an 8-frame one for the drag, and an inset 1 to 3 frames behind the focus: every sheet moves one way,
  starts within four frames of the focus change, never stands still before it rests, and moves in no frame more than the
  spring would. In every frame the test drives, every sheet pushed, phone or tablet, stacked ones included, must have
  its card and its pages from its push until its exit transition completes, its close included, and must paint them
  unless a form card's alert fade, worked out from its route on the alert spring rather than read from the fade, rounds
  to no alpha; a presented one shows a row of its pages above the keyboard, and one opening or closing shows its pages
  wherever its card shows, as clipped by that sheet's own clip (the phone viewport's superellipse, the form card
  surface's path) and every clip between it and the pages. A drag by the handle or the content held from before the
  keyboard leaves follows the finger back and keeps the sheet; one begun after is dropped until the inset is down, and
  one let go while the keyboard still leaves hands the sheet to the spring where it stands, with no jump. They do not
  show that the card's foot never goes blank.
- Where the keyboard lifts the tallest detent to the peek, that function rounds its corner (`_rounded`), so the sheet's
  speed changes smoothly: with a sharp corner the detent hit the peek at the keyboard's full speed. It slows into the
  peek over as much keyboard again as it takes to get there, up to `_peakEase`.
- Below its tallest detent a sheet floats as a card, as iOS 27's medium sheet does: it shrinks about its top to leave
  `sheetFloatInset` (8 dp) at each side and at its foot and its foot rounds to 38, in step with how far it is from the
  tallest detent (`_SheetModel.float`); the keyboard lifts it to the full width. Its top corners stay 38 at every
  detent, as iOS 27's measure in pixels, or the display's own where those are tighter. Flutter reports the display's
  corners on Android from API 31 only: iOS takes the 38 and keeps a docked foot square for its display to cut, and
  anything else takes 28. Content that fills the sheet lays out taller (`slackFor`) so that, shrunk, it still reaches
  the card's foot. Flutter measures a whole gesture at the scale the sheet had when the finger came down, so the model
  converts drags at that scale (`fingerDown`) and hands the content what is left in its pixels now. A bar item lifted
  out of a floating sheet lays out at its slot's size and paints at the slot's scale. A sheet page's bar items ride the
  page through a push rather than hold still as a full screen push's do (`PagedSheetRoute.computeBarItems`): a form
  card resizes with the push, and an item held still drifted off its slot.

`_SheetModel` keeps the sheet as an activity, resting at a detent, held at a height or settling toward a detent as an
offset from it, and layout resolves the detents again every frame from the view and the keyboard. A resting or settling
sheet therefore follows the keyboard without being told, where a stored height would have to be patched after each
change. Below the shortest detent a drag moves the route's own
animation, so the barrier, a sheet stepped back behind this one, and the page bar under it follow the finger, and the
close continues from the release on the presentation spring (`createSimulation`).

The page under a sheet is drawn from a snapshot (`SheetCover.snapshotsPage`, with glass off) while the sheet presents or
leaves and while a drag or a settle moves it between detents, which `_SheetModel._activity` tells it through
`SheetCoverRouteMixin`: the presentation animation is complete during a detent change, and the dashboard behind a
sheet, with about 80 more layers and several `saveLayer`s than an empty page, was drawn live and in full on every frame
of it. It is live again once the sheet rests.

## Page Arrival

A pushed page is built, laid out and painted through every frame of its transition. Impeller has no raster cache, and
every offscreen pass is paid again each frame on a phone GPU. Even so, a page loads what it shows as it
mounts, and moves in with whatever a short hold of its push brings in: a page that waits for its route to settle before
it reads slides in empty and stays so for longer than the read takes. What a transition must not carry is content built
into a page already moving, and work that repeats on every refresh or every frame.

- Loads start as the widget mounts, never behind `whenRouteSettled`. `CommonTargetIcon` and `PackageIcon` show what is
  already in memory at once and load the rest right away; the editor has Rust open its file as it mounts, so the text
  itself never passes through the UI isolate. An icon still loading leaves a blank slot of its size and shows its
  fallback only once the load ends
  without an image, so a grid of placeholders is never painted only to be replaced. `whenRouteSettled`
  (`plugins/prism_ui/lib/route_motion_hold.dart`) puts off what follows a move, never a read: a page opened once the
  sheet above it is gone, or content loaded after its push set off.
- `AccessView` reads the installed apps as it mounts: they are listed on an IO thread and decoded in an isolate. A list
  this run has already read shows from the first frame and is read again once the page is still. `MitmOptionsView`
  reads again whether its certificate is trusted only once its route has settled and its bar items have faded in
  (`whenNothingAnimates`).
- A live feed holds its refreshes while its page moves and replays the latest once it is still, so a list does not
  re-rank, reorder or grow under a transition. `RouteMotionHoldMixin` (`plugins/prism_ui/lib/route_motion_hold.dart`) holds them
  while `isRouteMoving`: the page's route or a sheet carrying it is pushed, popped or dragged, a page is pushed over it,
  a sheet covers it (`sheetCoverOf`) or the home page switches tabs (`PageSwitchScope`), and until what the stop set
  off, such as the bar items fading in, has finished (`whenNothingAnimates`). `LiveContent` (Background Work) holds
  through it for the requests, DNS and logs lists, the capture overview and the dashboard's tables, and the connection
  polls wait with it. A card is up to date in the frame that brings its page back; a list, which may have a screen of
  rows to build, catches up once the page is still. A widget that only
  watches live values extends `LiveConsumerWidget` (`lib/widgets/live_page.dart`) in place of `ConsumerWidget`, as the
  proxies list does for its groups; the proxies tab view holds its groups together with its tab controller. A feed's
  first content is no refresh: `showFirstContent` applies it at once while `ArrivalHold` still holds the push, and past
  `arrivalHoldLimit` keeps it until the route has settled, as `RequestsView` does with its first poll. A feed that
  trims at a cap lists through `RecordFeedList`, whose rows follow their keys and keep their stripes, so a refresh
  builds only what it added. Per-frame work spread over frames pauses the same way: the font family page switches one
  name to its own family per frame and stops while `isRouteMoving`.
- A scroll view of image tiles takes `arrivalCacheExtent` from `ArrivalCacheExtentMixin`: the rows past the viewport
  would otherwise be built in the same frame as the ones on screen, which for a screen of icon cards is most of the
  push. The extent widens at the end of the first frame after the route settles that leaves no ticker running: on a
  phone, the rows built ahead as the route settled overran a frame of the bar items still fading in. The icon grids
  (`IconGridScrollView`) and the access control list do this, and so does `ListEditorPage`, whose rows are heavy
  enough that only its list rebuilds as the extent widens, reusing the rows already built.
- A page whose content waits on what it loads (lists read from the database, file sizes, the installed fonts) shows
  nothing of it until all of it is in, then the finished content in one step: `NullStatusSwitcher.isLoading`. The
  switcher holds the push through `ArrivalHold` for at most `arrivalHoldLimit`, 100 ms counted from the end of the
  page's first frame as the spinner's delay is, and the page moves in with its content, without a fade, as soon as the
  load ends. Past the limit the page moves in with its loading state turning, a page `ActivityIndicator` unless the page
  passes a `loadingStatus`, as the font family sheet does with its `NullStatus` illustration. The read goes on
  meanwhile, and its content comes in once the route has settled (`whenRouteSettled`), or the moment it is loaded if
  that is later, under a veil of the surface color fading off it rather than through an `Opacity` layer. It does not
  wait for the bar items to fade in. A route dragged back, covered or uncovered counts as moving; a page that has begun
  to pop does not take its content at all. Only a route with `DeferredPushRouteMixin` can be held: the side sheet of a
  wide window (`ModalSideSheetRoute`) moves at once, takes what is loaded within the limit on its way and keeps to the
  same rule past it. A home page, which nothing brings in, shows its loading state at once, and takes its content the
  moment it is loaded even while the tabs switch; so does any page under reduced motion. `FirstLoadBuilder` holds this
  rule for `NullStatusSwitcher` and for a page of slivers: `CustomProfileView` shows its section rows from the first
  frame, a row's number empty until it is known, and hands it only the groups below them. Never a skeleton screen of
  placeholder rows: it has to guess how many rows are coming, fills in piece by piece, and rebuilds every row it stood
  in for. `SkeletonText` is for a single value inside a card that is already on screen, such as the dashboard's service
  status.
- `GlyphPainter` paints a translucent glyph through an offscreen layer. A placeholder repeated in every tile blends its
  color over the surface instead of carrying an alpha.
- `PagedSheetRoute` and `CardPageRoute` share `CardRouteMixin` (`plugins/prism_ui/lib/page_transition.dart`), iOS 27's push as
  measured on the simulator, so a page moves alike in a sheet and on its own: a critically damped 0.3 s spring set off
  at nine times its distance a second, the page below sliding back three tenths and dimming. A run of the route's
  controller that starts between frames is read a frame ahead (`DeferredPushRouteMixin`), since its first tick would
  show again what is on screen; the value it starts from stays put, as the route below links its secondary animation
  only while the two still meet. A settle or a release that pops ends once it reaches its bound
  (`ArrivingSimulation`): the controller holds an overshoot there, and a page gone off the screen would otherwise
  keep the routes below from taking taps for another half second. A spring back from a drag runs on the drag's
  follower instead, which lets it overshoot past rest as iOS's does.
- A card page going out of view, covered by a push or popping or dragged away, is drawn from a snapshot taken as it
  sets off, and live again once it rests: Impeller would draw it again in full every frame. A page coming into view,
  pushed or uncovered, stays live, since a snapshot of it would hold what it showed when last covered, such as a press
  ripple its stopped tickers froze, until it rests; for the same reason a press surface drops its sparkles once its
  tickers stop. Clipping a page to the card's corners is the dearest part of a move on a phone, so only a page pushed in
  is clipped each frame: one popping or dragged away takes its surface and corners into its snapshot, clipped once
  (`_CardFace`), and a covered one has the backdrop laid over its corners. The snapshot has no `LiquidGlassHost` over it, so each page holds one of its own: it takes the page's
  panes while the snapshot is taken, so that glass in the snapshot is drawn from a capture of the page alone, and
  leaves them to the host above while the page is live, which it finds among its parent layers. A bar item lifted into
  its overlay retakes the snapshot of its route (`retakeSnapshot`). The card moves on whole physical pixels so the
  snapshot draws as sharp as the page, and its shadow is the falloff past its leading edge, a gradient, not a blurred
  card. A pop starts at once and snapshots the page leaving even though, on a phone, that snapshot costs the raster
  thread 6 to 13 ms for the custom profile page, with or without glass: holding the pop still for one or two frames
  first moved its missed vsyncs a frame later without fewer of them, and drawing the leaving page live dropped more.
  `FadePageRoute` fades in place through a plain 200 ms `FadeTransition`.
- A home tab switch draws both pages from snapshots, but for a page arriving with a progress indicator turning
  (`ProgressScope`), which stays live: its indicator would stand still until the switch ended.

## Requests Page View State

- `AppSettingProps.requestsView` holds what the requests page shows and how: its segment and, per segment, the status,
  the connection order, the filter conditions and the values picked from a row. It is read as the page is built and
  written as the user changes it (`views/connection/requests_memory.dart`). The search, the scroll position and the
  selection are not kept.
- A dashboard card opens the page on its own list (`RequestsEntry`): that status, newest first and unfiltered, whatever
  was last picked. Opening writes nothing; a change made there writes only what it changed, the status, the order or the
  filter (conditions and picked values together), so changing the filter on a card's list replaces the remembered
  conditions and picked values.
- The page in the navigation and a sheet over the dashboard each read the setting only as they are built, so where both
  change the same part of a segment, the later change is the one remembered.
- A condition on the text shown for a connection without a rule (global, or no rule) or on a DNS query's initiator holds
  the translated text, so it matches nothing after a language change. The condition block still shows and removes it.
- Conditions hold host names, app names and paths the user picked or typed, and go into backups with the other settings,
  as rules and bypass domains do.

## State Management

### Reaching Singletons

`lib/common/` publishes process-wide singletons (`system`, `preferences`, `appPath`,
`request`, and others). Code that already has a
`Ref` or a `WidgetRef` reads them through a provider instead, so a test can scope a
fake to one `ProviderContainer` rather than swapping a global and relying on a
tearDown to put it back.

`coreHandlerProvider` is the established case. Every call site under
`lib/providers/`, `lib/manager/` and `lib/views/` goes through it; notifiers and
`ConsumerState` classes that touch Core repeatedly hold it as
`CoreController get _core => ref.read(coreHandlerProvider)`.

Tests override it with `coreHandlerProvider.overrideWithValue(CoreController(fake))`.
There is no global controller, so each `ProviderContainer` stays isolated.

One deliberate exception: `globalState` owns the `ProviderContainer`, so it cannot
itself live in one. Code without a `Ref` in scope, a singleton or a platform callback,
reaches providers through `globalState.container.read(...)`.

The UI layer must not reach a process-wide singleton directly.
`test/lint/ui_layer_singleton_test.dart` scans `lib/ui`, `lib/views`, `lib/widgets`,
`lib/pages` and `lib/features` for `globalState.container`, a `HostedCore` of their own
and direct imports of `package:system`, failing the run on any match. `host`, the client of
`services/host`, is the exception: pages call `host.client` directly, and the test lets them. Widgets reach Core
through `coreHandlerProvider` / `separateCoreProvider` (typically
`CoreController get _core => ref.read(coreHandlerProvider)`) and the system's calls through `systemActionProvider`.

`globalState.measure` and `globalState.theme` stay global on purpose. Both are
context-derived caches assigned by `ThemeManager`, and tests already scope them by
assigning in the app builder (see `wrapAppScopes` in `test/helpers/test_app.dart`);
moving them into providers would touch every layout call site without changing
behaviour. `prism_ui` cannot read `globalState`, so it takes the same `Measure` from
`MeasureScope`; see UI Layer.

Startup orchestration is not on `globalState`: `init` and `attach` live in
`lib/bootstrap.dart`, above `lib/common`, because they drive the window and the
permission prompts.

### Platform Layering

`lib/common/common.dart` deliberately does not export `window.dart` or `launch.dart`. The first
imports `package:bridge/window.dart` and the second the `system` plugin, for the launcher's shortcuts; exporting them
would put those packages in the compile graph of every file that imports the barrel for a string helper. Import the
specific module instead.

`test/lint/platform_layering_test.dart` enforces four rules. Three are local: the
barrel never re-exports one of those modules, nothing under `lib/common`,
`lib/enum` or `lib/models` other than those imports a desktop platform
package, and `lib/common` never imports the `lib/manager/manager.dart` barrel
(import the single manager needed, not the barrel). The fourth walks the barrel's whole transitive
closure and fails if *any* file in it imports one of those packages. That one is
the real invariant — the local rules only stop the shortest path, and every leak
found so far arrived through a longer one.

The shapes that keep the closure small:

- `SystemAction` talks to `WindowPort` from `lib/common/app_ports.dart` instead
  of importing `common/window.dart`. `lib/bootstrap.dart` binds `windowPort` to
  the real implementation; it stays null in tests, where every call through it
  is a no-op.
- `lib/providers/providers.dart` re-exports `action.dart`, so `lib/state.dart`
  imports `providers/app.dart` and `providers/config.dart` directly; the barrel
  would reach the whole action layer.
- A data type in a lower layer never holds the widget that renders it, because
  that drags the whole view tree into the barrel's closure. The route table is
  `lib/views/navigation.dart` implementing `NavigationPort`, which
  `providers/state/navigation.dart` reads through and `bootstrap.init` binds;
  unbound it yields no items, so a test that renders navigation assigns
  `navigationPort` itself, as `test/pages/home_test.dart` does. `DashboardWidget`
  is plain data, since it is persisted in the app settings; the card mapping
  lives in `lib/views/dashboard/widget_registry.dart`.

`test/lint/platform_layering_test.dart` also pins that the barrel's closure
contains no `lib/views` file. Data the provider layer needs from the UI layer
goes through a port in `lib/common/app_ports.dart` rather than an import in the
other direction.

`test/lint/layer_direction_test.dart` reads the imports of `lib/common`,
`lib/enum` and `lib/models`: beyond each other they reach only `lib/ui` and
`lib/l10n`. Code there that needs a layer above moves to that layer, as
`lib/core/error_message.dart` did, or that layer binds a port. The imports that
still point up are listed in the test, which fails on a new one and on a listed
one that is gone. Inside `lib/common` a file
imports the files it uses, never the barrel.

### High-Frequency Buffers

`logsProvider`, `dnsQueriesProvider` and `trafficsProvider` hold a `FixedList`
(`lib/common/fixed.dart`), which trades a normal copy-on-write for a shared
buffer tagged with a generation counter. `requestsProvider` holds a
`ConnectionLog` (`lib/models/connection_log.dart`), which shares its entries the
same way: `open`, `close`, `poll` and `updateTraffic` change them in place and
return a wrapper one `revision` ahead, and the rules below hold for it too.

- `append` mutates the buffer in place and returns a new wrapper one generation
  ahead. That is what providers publish, so `updateShouldNotify` still fires.
- `list` returns an immutable copy, cached until the next mutation. It must stay
  eager: an older wrapper shares the buffer, so its contents move on. Anything
  that needs a stable view has to read `list` at the moment it is notified, not
  hold the wrapper and read later.
- Consumers that only need to know *that* the buffer changed watch the provider
  itself. Wrappers compare by buffer and `revision`, so that is cheap; selecting
  on `revision` alone misses a buffer replaced by another at the same count, and
  selecting on `list` snapshots and deep-compares the whole buffer on every
  arrival. See `lib/views/logs.dart` for the pattern: watch the provider,
  snapshot inside the throttled callback.

`add`/`clear` mutate in place without advancing the generation; use them only on
a buffer you own outright (seeding, resets, tests), never on published state.

### Background Work

A proxy client runs for days with nobody looking at it, so work that only feeds the UI stops when the UI cannot be
seen. There are three levels of gating:

- `appVisibleProvider` is false while the desktop window is hidden or the Android activity is in the background
  (`hidden`, `paused`, `detached`). `AppStateManager` writes it. The one-second run-time and traffic ticker in
  `RunClock` follows it. The macOS menu bar title is the host's and has a feed of its own, which stops while nobody
  sees the screens. `WatchedProbes` tells the host of it too, as described under Route Consistency.
  `refreshWhileVisible` holds the timed refresh of a provider to it, and `CoreManager` drops the connection counters:
  their first frame has the totals. `HostRecords` closes its stream too and reads all of it again on return.
  `CoreRecords` only pauses its connection, DNS and log watches, as the Core holds back what comes meanwhile.
- `ActivePollingMixin` is stricter for per-widget polls such as connections and memory. It polls only while the app is
  `resumed`, its home page is the current one, and no opaque route covers its page: the overlay turns tickers off on a
  covered page once the route over it has finished moving in, and the mixin follows `TickerMode`.
- `_NavigationPage` puts every page except the current one under a disabled `TickerMode`. Home pages are kept alive in
  the `PageView`, and Flutter does not mute tickers on a kept-alive page off screen. A spinner left on one would
  otherwise keep scheduling frames. Riverpod pauses `ref.watch` with the tickers but not `ref.listenManual`: a state
  that rebuilds on a feed the Core pushes takes `LivePageMixin` and tells its `live` content what changed, as the
  dashboard's counts and tables and the proxies tab view do. `LiveContent` (`lib/widgets/live_page.dart`) alone decides
  when that reaches the screen: at most once every `renderThrottleDuration`, once the page is still, and behind a
  hidden page not before the frame that shows it again. The state only says how to take the latest. Other manual
  listeners need no gate: `TrafficBeatMixin` only releases what its widget already asked to show, and the memory
  cards listen to a history their own poll fills, which rests with the page. The requests, DNS and logs lists hold a
  `LiveContent` whose `rests` also asks whether the list follows the newest: one that does not takes new records while
  hidden, before the cap drops them, and the connections let go of old rows once all have closed.

A provider's own `ref.listen` delivers nothing while no one listens to that provider. That is the usual state of an
action notifier, which is only ever read. A derived provider it listens to is never recomputed, and even a `ref.read`
of it returns a stale value. So an action that has to follow a signal listens to the keep-alive provider that holds
it, as `RunClock` does with `appVisibleProvider`, not to a provider derived from that.

On Android the Core does not react to the screen, and Doze does not suspend it: on entering Doze the service only has it
close the proxy connections nothing uses (`IdleModeModule`), whose keepalives would go on through the night, and the
next flow dials again. iOS does the same as the device goes to sleep. HarmonyOS does not: its guide says an app in the
background gets no common events, and `COMMON_EVENT_DEVICE_IDLE_MODE_CHANGED` is one.

Doze's firewall keeps apps without an exemption off the network before their traffic reaches the TUN, so what still
arrives is traffic Doze allows, FCM among it; suspending the tunnel rejects exactly that and stalls push reconnects
until their backoff runs out. The VPN service keeps its own network as a foreground service (`dumpsys netpolicy` shows
its `DOZE` block allowed by `FOREGROUND`), so health checks keep producing real results: holding them blocks the
re-check mihomo runs after repeated dial failures, which is how a `url-test` group leaves a dead node, and hiding their
failures hides the truth. Nothing re-probes on resume either: every proxy group is a provider, `select` groups included,
and checking one tests every node in it. Should a ROM be shown to cut the VPN's own network while the screen is off,
holding back failures measured then needs only a screen on/off signal.

## Database

The app's rows live in `database.sqlite`, which only `services/host/` opens, together with the files the rows name. Its
`user_version` is the migration counter in `schema.rs`; a schema change bumps it and goes into the one step the coming
release takes, as the Migrations section of `.agents/rules.md` describes.

Traffic statistics live apart in `usage.sqlite`, which `usage/` in the same crate alone opens, on a thread of its own and
only when it is first needed; one that did not open is tried again the next time. It names the apps and domains visited,
so app backups never carry it, system backups leave it and its files out (`res/xml/backup_rules.xml`,
`data_extraction_rules.xml`), and clearing app data deletes it. Its tables are spelled as Drift spelled them, and its
`user_version` is still 1, so an older build goes on with the file.

A batch says when its quarter hour began, and the host counts it to the day and the hour of the system's time zone. The
pages name their days in Dart, so `usage/day.rs` asks each system the way the Dart VM does. SQLite's own `'localtime'`
does not: on Linux and Windows it misses a time zone changed while the app runs.

The Core counts in memory only, and one side takes batches from it: `Collector` (`run/collector.rs`) on a desktop and on
Android, the extension on iOS and HarmonyOS. A client's own `usage.take`, `usage.ack` and `usage.stop` are refused by
the relay; what the extension or Concord's own controller asks does not pass there. A collection takes one batch, since a
busy connection never leaves the Core with nothing to give, and acknowledges it only once it is stored.

`Collector` takes when a Core is set up, by its `Pace` from then on, when the switch is turned on, and when a client asks
(`usage.collect`, sent when the app or the statistics page comes to be seen). The switch is read at every take. Turning
it off takes the last two batches and sends `usage.stop`; one that failed is sent again before the next take.

On a desktop it takes every minute. Before the lifecycle stops a Core that is connected, for whatever reason, `leaving`
in its `Config` takes twice, and is waited for no longer than a second: a batch being stored then is still stored whole.
A Core that is gone took its recording along.

On Android it takes with or without the app, only while the run is `ready`: every minute with the screen on, just after
each quarter hour, as the Core closes a slot, with it off, and at each change of the screen, which `ServiceState` tells as
`ground.screen`. As the run ends it takes twice, since the first may only answer a batch left over. The Core outlives the
host there, so a host asks it for `usage.stop` before the first take of all: what it counted before the app data were
cleared never comes back, whether or not the clear reached it.

Earlier Android versions had the service keep batches in `usage-spool` in `noBackupFilesDir`. The host stores what is
left there as it starts (`import_kept`), before the first take and without holding up a run. The extension still keeps
files, which `UsageAction` in Dart asks for (`collectUsage`) and has the host store (`usage.import`). The host is told
the directory as it starts, and by an import only the names. Files are stored oldest first, `FILES_AT_ONCE` at a time,
each group in one transaction and deleted only after it commits; only the host deletes them, but for a clear of the app
data, which deletes the directory before the erase. The database marks only the last batch it stored, which is enough
with one taker: files stored but not deleted come again at the head of the list with that one among them, so everything
up to it is skipped.

Counts of a process the system kills are lost with the Core's memory: on Android up to a minute of them with the screen
on and a quarter hour with it off.

What MCP was asked is counted in the same file (`usage/calls.rs`), a minute after the first call not yet written.
`mcp_totals` holds the calls and failures of each client, address and tool for good, so the total never falls; beyond 20
of them the one used the longest ago loses its address, then its name, and keeps its count. A row without a tool counts
requests with a wrong token, which are not calls. `mcp_today` holds the hours of the last day with a call alone. A
client names itself; one of the 2025 revision does so in the handshake only, so its session id is that name.
The extension of iOS and HarmonyOS leaves its counts each minute, and as MCP is turned off, in `tunnel/calls` of the shared directory,
by quarter hours, as only the app knows the day. The host stores them as it starts and with each apply, whether MCP is on
or not (`hand_over`), and the mark `mcp_left` keeps a file from counting twice. With 2000 files there the extension counts
on in memory, and beyond 256 rows it counts new clients as one without a name.

`remembered` holds, by key, the JSON of what the app last found, for a page to open with: today whether the MITM
certificate is trusted, and whether a MITM module is on.

- It takes only what a look finds again, and what does no harm while it is wrong for a moment. Nothing decides by it.
- A page shows it at once, or its usual default where there is none, with no word that a look is under way. The look
  runs behind it, and only another result replaces what is shown and stored.
- It takes no setting and nothing about the present run, such as whether the VPN is on. Backups leave it out.

The topic of that name is there before the first frame, and `lib/providers/remembered.dart` reads and writes it. The
first write makes the table, without a schema change.

`IpQualities` is a cache of IP quality lookups that backups carry and a restore never reads. `MitmModules` holds the
Surge modules and Loon plugins of HTTPS decryption with their argument values; their content and the files they
download live under `mitm/` (HTTPS Decryption).

`Profiles.type` is `file`, `url` or `custom`, fixed when the profile is created. A rule belongs to whoever its
`profile_id` names: no profile makes it global, a file or url profile's rules are what its standard extension adds, and
a custom profile's rules are all the rules it has. `DisabledRules` lets a profile leave out a global rule. Proxy groups
and dialers exist only on custom profiles. Every one of these rows cascades with its profile. Rule and proxy-group
ordering use fractional indexing.

A custom profile has no file and no extension: the host writes its config from its groups and rules
(`services/host/src/recipe/source.rs`), and `sourcePreviewProvider` answers null for it. Its groups
name app-level custom proxies directly, and the config declares the profile's own (`profile-proxies` in its overrides,
filled by an import and edited on the profile's page) with those some group names; they take nodes from every file or url
profile too, each a file proxy provider under its label. A custom profile is never a provider itself. App-level
`ClashProviders` rows are rule providers only, and only custom profiles are offered them.

A custom profile names groups, local proxies, provider profiles and rule sets by name, mihomo's own strings included
(a DNS server's `#proxy`, a `rule-set:` policy key, the sniffer's lists). The host follows a rename through every such
place (`follow.rs`), says before a delete who names what (`queries.rs`) and declares the providers a config needs. The
checks an editor shows ask it for the names in the overrides (`overrides.names`) and read a rule's own in
`lib/models/references.dart`. A rename is detected
where the row is written, so every path carries it. A local proxy may not share a name with any custom profile's
group, as both live in mihomo's one namespace; where older data has both, the name means the group in that profile
and a proxy rename leaves it alone. An edit names only the fields it changes and the host runs one command at a time, so
a rename is not written over by an edit sent before it. An option edited under a provider's old name, after the rename
was sent and before it shows, stays under that name.

An app-level rule set's behavior and format are what the Core's `ruleSet.inspect` found in its source, never a user
choice, and are stored only to show them. The host asks it before it stores the set, from a URL or from a file the user
gave (`resources.add`, `resources.move`, `resources.rewrite_rule_set`). The config names the source at
`getProviderCachePath(fileName)` and neither type, so the Core reads both from the content at every load. The host
downloads a remote set too and mihomo sees it as a `file` provider, so a sync goes through the host's
`resources.update`, not mihomo's HTTP vehicle. Backups carry only local sources, so the host downloads a missing remote
one before it makes a config that uses it, and a config is made without one it cannot get, with a warning. For the Core
in an extension the host tries for 5 seconds in all, while the tunnel is down; that Core downloads what is still missing
itself. A set the user adds or moves while that tunnel is down is stored without a download, for the same Core.

`IconSets` and `IconRecords` only feed the proxy-group icon picker. A set is an icon gallery in the format Quantumult X
and Loon subscribe to, kept whole as one JSON column; a record is an icon the user saved on a group, written on save and
never by merely displaying it. The host downloads and reads a set (`fetch/icon_sets.rs`), updates one that is due with
the rest, and takes one added under a URL it has as an update. A group stores the icon string itself, a URL or a data
URI, never a reference to a set, so renaming, syncing or deleting a set leaves every group as it was.

The host downloads the icons themselves (`services/host/src/icon_cache.rs`) over its own connections (`net/`): through the
Core's port while the Core routes this device's traffic, and direct otherwise. They lie in `icons/` of the system's cache
directory, each under the SHA-256 of its URL with a `.json` beside it for the ETag and the expiry, and are in no
backup. `icons.get` answers the file at once if there is one, even past its expiry; Dart shows it and then asks
`icons.refresh`. Dart decodes, and keeps a cache in memory only. An erase waits until no download and no backup can write
any more, then deletes the directory. The name `icons` is the host's alone: `package_icons` and `app_icons` lie beside
it.

Two copies of SQLite in one process may not open the same file, since closing it in one drops the locks the other holds,
so nothing in Dart opens `database.sqlite` or `usage.sqlite`, or writes a file a row names
(`test/lint/state_owner_test.dart`). The app
reaches the crate through `host` in `lib/host/app_host.dart`, over the in-process pipe of `HostLink` in `bridge`. It opens
in `bootstrap` before the settings are migrated, and a database that does not open ends on the page that offers to clear
the data, which `state.erase` does. A file goes to `temp/` first (`withStagedFile`), and what follows it is shown only
once the command has put it in place (`HostCache.settle`).

`test/drift/` keeps the Drift code the app read the database with before, so tests can check that such a build still
reads what the crate wrote and that the crate upgrades like it. `UPDATE_STATE_SAMPLES=1 flutter test
test/database/state_samples_test.dart` writes beside each sample in `services/host/tests/upgrade/` what that code makes
of it, which is what the crate's own tests expect. It also writes `names.json`, the names a row's enum columns may hold:
a value added to one of those enums goes into the crate too, or a restore there cannot read the row. The nodes that
refuse a connection are there as well, which the host's tests hold to `services/query` and to the Core.

Its `Host` answers JSON-RPC over any `MessageChannel`, with the Core's own sessions (`concord-message`), and passes the
Core's calls to the one session it holds with it, so a client has one connection for both. Calls that change what the
Core runs or leave something behind are the state's to make, and refused to clients. Commands run one at a time on the
thread that owns the database and answer `{rev, result}`; queries read what is committed beside them.
`state.watch` sends each topic whole at the revision that changed it, so `HostCache` in `lib/host/` shows an edit at once
and drops its own copy when that revision arrives. Lists in no topic work the same through `HostRows`: they are read again
when the `tables` topic counts a write, and a read confirms the edits up to the revision known when it began. An edit is a
function from the old rows to the new ones that changes nothing where the host's already have it, so it can run over any
read. What only the host can work out, such as a name made unique or the references that follow a new one, is not
guessed: `HostCache.settle` completes once the host's answer shows. Subscription ids from `FIRST_STATE_SUB` on are the state's, those
below the Core's. `services/host/tests/wire/` holds the frames both sides are tested against.

A command names the fields it changes, never a whole row: `update` takes `set` and `unset`, where a path such as
`overrides/dns/enable` reaches into a JSON column, so two edits of one row do not undo each other. A value the crate
could not read back is refused. A rename follows every name it is stored under in the same transaction
(`follow.rs`). `profiles` is a topic of its own; of the other tables `tables` only counts the
commits that wrote them. Each file in `services/host/tests/commands/` holds the calls one change makes and the rows they
must leave: `test/database/state_*_commands_test.dart` holds the notifiers to the calls, the crate's tests the rows.

A command that comes with a file names one the client wrote to the data directory's `temp/`. `Changes` in `files.rs`
puts it in place inside the transaction, takes it back out when the row fails, and deletes what a row left behind only
after the commit. An edit that follows a download gives `expect`, the values its row had when it started, and answers
false without touching anything once they differ.

What a command replaces waits in `temp/replaced/` until the command is done. An original still there could not be put
back or belongs to a command the process did not outlive, so a later one takes a free name beside it, and the sweep of
`temp/` when the host starts passes over it; only `state.erase` removes it. When one cannot be put back, the command
fails with `not_put_back`, whose message names each file and where its original is, and `HostClient.command` shows it
until the user closes it.

Backups are the host's alone: `backup.pack`, `backup.unpack`, `backup.upload` and `backup.download` pack, move, unpack
and restore, and Dart only picks the file or saves the one it is answered. Each begins with `Transfer::begin`
(`engine/backups.rs`), one at a time. An archive comes from anywhere, so `backup/mod.rs` checks its sizes before and
while it unpacks and skips a name that leads out of its directory in `temp/`. `backup/web_dav.rs` reads the account from
the settings, and `net/login.rs` logs in, with a digest where the server asks for one.

Every upload is a new file in `FlClash/`, named after the system and the time in UTC (`backup/names.rs`), and never takes
the place of another. It is sent as `part-<sender>` first and gets its name with a `MOVE` that does not overwrite. The
sender (`backup/sender.rs`) is each install's own, also after its files were copied to another device, so a later upload
replaces what this install left behind and never what another is sending. Only where the server says that it cannot
rename does the backup go to its own name at once, with a marker `part-<sender>-<name>` beside it until it is whole; a
list leaves out what has a marker, and the next upload deletes both. A `MOVE` that was not answered is no such refusal:
the name is looked up, and it counts as done if it is there.

The topic `web_dav` is the one place that says what is on the server and what is going on: the list, the progress, the
last failure. The app lists once each time Backup and Restore opens, and `backup.sign_in` stores an account only once
its backups could be listed. Names in a list come from the server, so only single plain names are downloaded or
deleted, except for the one `davProps.fileName` holds.

`state.restore` takes a directory in `temp/` a backup was unpacked to, and reads its `config.json` itself. A backup takes
the place of what is here: every table in `STORED` (`snapshot.rs`) is cleared first, also one a backup from before the
database never had. Only the icon sets stay where the backup has none or its profiles alone are restored. One with a row
this build cannot read is refused as `unreadable_backup`, or that row would be deleted here. Of a backup from before the
database, what cannot be converted is skipped, as at an upgrade, and one without a single row restores the settings alone
and leaves the rows here. Once a backup is committed, the files no row names are swept.

The rows of an install from before there was a database take the same way at its first start, but delete nothing: the
database may hold what a newer build left before an older one was used again. Nor are files swept after them: until the
settings are saved too, the next start reads the rows again, with their files under the old names. The
settings go into `pending_settings` with the rows and from there to their store, so a restore the process did not
outlive is finished by the next start. `state.erase` is the one command that works where the database does not open, so
there the app can only clear its data, and restore a backup afterwards.

`state.erase` removes everything in `Home`'s `files` directory but the geo files and the lock the app holds open, the
settings last. It keeps a list of what stays, not of what goes, since a profile may name any directory for a node's
state (`state-dir`). The file `erasing` stands beside the database from before the first deletion until after the last:
a start that finds it without a database finishes the erase, and one that finds both forgets it. The Core is stopped
first, or it would write its files back. On phones the app clears its preferences before it asks for the erase, or the
next host would take over what it kept there. An erase that ends between the two leaves the data as it is, to be erased
again.

`services/host/src/settings/` alone reads, upgrades and saves the settings. `SETTINGS` there names each one with its type
and default, `Effects` what a change to it asks for, and `former.rs`, `upgrades.rs` and `legacy.rs` what older versions
stored. The samples in `services/host/tests/settings/` come from the Dart models
(`test/host/settings_samples_test.dart`), so a setting added on one side only fails a test; `former`, `upgraded` and
`stores` are what the app made of old settings while it read them itself, and are not written again.

Each group of settings is a topic (`lib/host/settings.dart`), which its provider follows. A provider's setter shows the
value at once and sends only what differs from the last one, so an edit does not undo what the Core changed beside it.
The host keeps the settings itself: in the app's preferences on macOS, and elsewhere in `shared_preferences.json`, which
no plugin may open. On phones the app of v0.9.7 kept them in its preferences, which only the app reaches. Whoever opens
the host hands it those as `Former`: it takes them over while it has no file, saves them whole with the first save, and
does not look at them afterwards. They are never written, so a return to that app finds the settings of the day it was
left. What cannot be read is told apart from a new install, and fails the start.

A start that cannot save goes on, and the topic `unsaved` says why; `pending_settings` stays until a save works.
`settings.flush` saves at once, before an exit, a backup and a restore, and when a phone puts the app away. A damaged
store or one of a newer version fails the start before anything is written; a damaged one is asked about before the
failure page, and only a yes takes it away.

The read connection never creates the file. An erase closes the host, and a closed one refuses every later command. `Home` names two directories because on iOS and HarmonyOS the files lie where the tunnel's process reaches them
and the database does not.

`lib/host/state_queries.dart` reads what a page needs beyond the
topics and `state_rows.dart` turns rows into the app's models; `services/host/tests/queries.json` holds the crate's
answers, which `test/host/state_queries_test.dart` compares with what Drift reads from the same rows. The crate writes
it with `UPDATE_STATE_SAMPLES=1 cargo test queries_answer`.

`api.rs` holds `commands!`, which makes `find` from a table of names, parameters and answers, and `Topic`. In a test
build the same table gives the schemas of its types, from which `tests/dart.rs` writes
`lib/host/generated/host_api.dart`; the derives are under `cfg(test)`, so no release of the host holds the schemas. A
time is annotated `"format" = "unix-ms"` and a type that needs another name in Dart `schemars(rename = "…")`; the
generator knows no type by name but `ErrorObject`. A variant without fields is read as a constant, so that two of them
are equal. A union flattened among fields becomes a type of its own, called after the outer one and the tag, or `What`
without one. A `Stream` names a stream with the types of its snapshot and events, and the `streams()` of its module
lists it. `methods.rs` makes the same of the commands on rows, whose answers stay untyped.

`desktop/` is the Core's process on a desktop, as Desktop Lifecycle describes. `Launchers`
starts it through the Helper or directly, and falls back to the second only after an answer that says the Helper started
none. `Tun` holds the user's leave to use a TUN in this run, and `CorePort`, of which a host has one, takes the Core's
connection.

`recipe/` makes the recipe of a profile from its rows and the settings, and writes a custom profile's source.
`tests/settings.json` holds the names and defaults of the settings, which the tables in `settings/` are held to.
`fetch/` first downloads what the recipe needs and this device lacks, a subscription and rule sets, through `net/`. The
Core only names a rule set's behavior and format, from the file, and refuses one without rules. It downloads one itself
in one case: while it runs its empty config, which refuses every request but its own, so that the next config has its
rule sets.
A download is checked in `temp/` and takes its place only where no file came meanwhile and the row still has its URL;
otherwise its command answers `superseded`, which the app does not report as a failure.

What each system does its own way is behind `Platform`, which `desktop/system/` implements and the tests stand in for.
`means` is how a Core gets the rights a TUN needs: from the Helper, from a setuid file, or not at all in an AppImage,
which mounts the Core where no file may be setuid. `services_starting` is true while the system still starts its own
services, so that a session which begins by itself waits for the Helper instead of asking to install it. Windows
installs the Helper through its own prompt, `install_windows_helper`; elsewhere `run` does, with `pkexec` or `sudo`.

On Linux the Dart VM waits for any child of the process while it runs one of its own, so how a child of the library
ended can be told to it instead. A wait that fails with `ECHILD` means that the child ended, its exit code is then
unknown, and whether it still runs is asked before a signal, since its id may be another's by then.

`run/` decides, on every platform, what the Core runs and whether it listens.
`Run` takes applies, hot patches, picks and network changes in the order they were asked for. A start or a stop goes to
`Listening` beside that queue, so it never waits for an apply. Both hold a `Caller`, which reaches one Core and fails
once that Core is gone, and the next Core is first given the whole config. A pick names its profile. It is saved in its
turn and reaches the Core once no other in its group has followed for 600 ms, or not at all when the Core runs another
profile's config by then. It is put back only when the Core refuses it or does not answer: without a Core it stays, as
the next one has it from its first config. `Sync` tells which of the Core's own changes are saved, and for which
profile. Clients read the topic `run` for how things are, and show each entry of `notices` once. An entry brings its
`text` in the user's language, which a desktop notification and Android's toast show as it is. A desktop notifies of an
entry when no window is shown, and of a lost Core also when the window is not in front (`ui.focused`): there the app
holds its banner back, and shows it once the window comes to the front if no Core is connected by then.

`Inputs` is what `run/` asks of the rest of the crate:

- `compose` fetches missing files first, and leaves nothing half done when it is dropped because the Core is gone. It is
  told whether the Core may have a TUN, and gives it one only when the user's setting asks for one too. The config
  carries the picks that are saved. It always answers parameters for `config.apply`: those of the empty config when the
  profile makes none, with the reason in `made`. `patch_when_unchanged` is the `config.patch` sent when the Core already
  runs that config, with what an apply carries beside it. `summary` goes to clients, so it holds no secret.
- `pick` saves a pick and answers the one before it. `undo_pick` puts that back unless something else was picked since.
- `adopt` saves in one step what a dashboard changed in the Core, all but a port the app cannot use, which it answers. It
  must not lead to `edited`, since the Core has these settings already.
- `starts_run` is false where the system starts and stops the run. `may_listen` is false there too, and in a developer's
  build, whose Core would take the ports of the installed app.

`Ground` is what the system is to have up while the Core listens. `Listening` raises it before `engine.start`, gives that
up when the start is taken back, and lowers it before `engine.stop`. It is `()` where the Core needs nothing.

`desktop/run.rs` joins the two for a desktop. A lost Core keeps the user's wish to run, and one that cannot start or
refuses its first config ends it. A restart asked for during another is the same one, and all who wait hear how the last
of them ended. Asking for the rights of a TUN holds nothing up: the Core runs without one, and is restarted once the
user agrees.

### Unreadable Stored Data

Preferences, database rows and backups can hold values this build cannot read: an enum a newer build wrote before a
downgrade, a fork sharing the data directory, a hand edit. Reading them gives up the smallest unit it can and never
fails startup. A restore is refused where that unit is a whole row.

- The host mends the stored settings before the app reads them: `former.rs` turns the names of older versions into
  today's, and `salvage.rs` keeps each value it can read, descending into maps and lists, and leaves the rest at their
  defaults. A list or section none of whose entries can be read falls back to its default rather than to empty. The
  models read only what it sends. `decodeSalvaging` does the same in Dart for a database row's overrides and groups.
- The host's queries read through `readable` (`snapshot.rs`), which skips a row it cannot read and leaves it in the
  table. A profile's JSON columns that hold selection state, subscription info or overrides fall back to empty instead,
  so the profile stays listed.
- Rules, disabled rules and proxy groups are the exception and read strictly, in the app and from a backup alike; a
  damaged row fails loudly (Invalid Configuration in `rules.md`).
- Code that deletes files or rows by comparing against what a query listed must take the names from the table itself, as
  `unnamed` in `files.rs` does, or it deletes what a skipped row owns.

## Host Kinds and Core Hosting

`system.hostKind` (`HostKind` in `lib/common/system.dart`) sorts the platform into Android, desktop, or a host whose
Core runs in a VPN tunnel extension (iOS, HarmonyOS). A choice between host implementations is an exhaustive switch
over it, never a two-way check whose other branch a new platform would fall into. `unsupportedOnHost` is for a platform
that registered nothing, and `test/lint/unsupported_host_test.dart` lists its calls. `system.isAndroid` is for Android APIs, `system.isDesktop` for desktop ones, and
`system.isMobile` for what any mobile VPN host shares.

What the app does not offer on a host, such as Tailscale in an extension, is a missing `HostFeature`
(`hostFeaturesProvider`), decided once in `HostFeature.of`; its pages and entries are left out, not disabled. A backup
can still bring such a setting: the host restores Tailscale switched off. Every host offers MITM and scripts, which
every Core is built with. A script that fails in the app's preview ends the start of an extension there, with the Core's
reason, as the extension can only say that the script did not run.

On a computer the host looks at and changes the trust of the MITM CA (`trust.*`, `services/host/src/desktop/trust/`),
and records the CA it found trusted. It asks the Core which CA that is, so no command takes a certificate or a path, and
it judges a change by another look at the store rather than by how the system's tool ended. The stores of phones are in
Dart (`AppMitmTrustStore`), and `MitmTrustState` hands what those found to the host with `trust.found`, which records it.

iOS and HarmonyOS let no app install a CA, so their trust stores are a `GuidedMitmTrustStore`
(`lib/common/mitm_trust_guided.dart`): it hands the certificate over and words the steps left to the user. On iOS a
Safari page in the app takes a configuration profile from a loopback server that lives as long as the page; on
HarmonyOS the user saves a file. The system's half of all three stores is `Certificates` in `plugins/system`. Android and
iOS answer with the fingerprint of the certificate they found trusted.

What follows from where the Core runs, such as who owns the run and who takes usage records, is read from the
backend's `CoreBackend.hosting` (`coreHostingProvider` in providers), not from the platform.

On iOS the app and its `PacketTunnel` extension load one `Concord.framework`, which the project's `Build Core` phase
makes with `buildIosCore`. The app's offline Core and the extension's are therefore the same build, and a config one
previews is a config the other takes. `ios/Config/App.xcconfig` holds the identifiers: the app is `com.follow.clash`,
as on every other platform.

`Concord.framework` ships without local symbols, and its dSYM keeps the symbol table: the `Concord` target strips in
Release and Profile, `build` too.

On iOS and HarmonyOS the extension's run is `services/tunnel`: a `libtunnel.a` that `PacketTunnel` links beside
`Concord.framework`, and a `libtunnel.so` that `libflclash.so` loads. It owns the order of a start and its time limits,
the end of a run and the system's reasons for one, `run.json`, the usage batches, the session with the Core, the network
reports, on iOS the proxy port the system is told and on HarmonyOS on demand, on a thread of its own, so a record is
written whatever the system's threads do. It asks the platform for what only the system does (`ask` in `platform.rs`)
and is told what the system, the app and the platform answer (`Tell`). The other side is `ios/PacketTunnel/`, with the
system calls in `ios/TunnelRun/` that `ios/RunnerTests/` tests, and `vpn/ExtensionHost.ts`, which `ohos/test/` tests.
A stop arms the exit on the thread that tells it, so the process leaves within the limit whatever the run is busy with.
On HarmonyOS the stop returns once the run has written its end or failed to, or after a second, and the library ends the
process; on iOS Swift answers the system from the completion it keeps and ends the process on `leave`. Where the library
does not start, the platform answers the system or ends the process itself and nothing is recorded.

`services/tunnel/src/rules.rs` says what on-demand rules say of a network: the first that holds in it decides. The host
makes the rules of the settings, and takes them and `ground.rs`, the steps of Android's VPN, and nothing else of the
crate (`default-features = false`; the run is its feature `run`). The crate names no `crate-type`, or every build of
the host would link a library of it too; each build hook asks Cargo for the one it needs.

On demand on iOS is the system's: the app writes the host's rules and whether they pause the run here to `standing.json`,
and `TunnelManager` turns them into `NEOnDemandRule`s of the VPN configuration (`ios/Shared/OnDemand.swift`, held to
`test/fixtures/on_demand.json`). While there are rules `NetworkWatch` reads the network below the VPN, which the app
tells the host (`run.network`), and the host judges it: `run.observed` says only whether the system holds the tunnel
down (`held`). A run resumed once is the first rule, in the system's configuration too, until the app sees another
network or is next started, so it stays in force while the app is closed. A start in a paused network leaves its
`start-<id>.json`, which the extension takes when the system starts it without a request. While the system holds the
tunnel down, each change of the config (`configEdits`) writes that file again, and removes it where the new one cannot
be composed. A stop turns on demand off and removes the file before it stops, and stops nothing where that could not be
saved, or the system starts the tunnel again.

The `Widget` extension is the switch in Control Center, for iOS 18 and later, and has no Core in it. It starts the tunnel
without a request, so the extension runs the start the app left, or else what its Core saved last, and it never creates the VPN configuration, which
asks for the user's consent. The system reads the switch again when the app or the tunnel's extension asks it to
(`ios/Shared/TunnelControl.swift`).

## Manager Stack

`buildManagerStack()` in `lib/application.dart` nests the managers of `lib/manager/`, and `test/application_test.dart`
asserts the whole order. The order is an ownership contract, not a layout detail. `NetworkManager`, which a tunnel
extension's app has no use for, sits below `CoreManager` because the callback for a changed network reads
Core-backed state, so Core must already be mounted when it fires. `ThemeManager` sits above the platform managers so a
platform manager can read the theme. The platform slots are exclusive: no desktop manager appears on mobile and no
mobile manager on desktop.

## Core Controller and Actions

An answer of the Core that matches an app model is decoded straight into it, by the functions of
`lib/core/api/mapping.dart`. A type in `dto.dart` is one the app has no model for, or whose raw values something reads,
such as the time in `LogEntry`.

The action notifiers live under `lib/providers/actions/` as `part`s of `lib/providers/action.dart`, which consumers
import.

`UpdatingKeys` in `lib/providers/app.dart` owns every per-entity updating flag; `isUpdatingProvider(key)` is the
read-only view widgets watch. What the host downloads it shows itself in the topic `updating`, and those keys survive a
Core restart, but for the geo files: the Core downloads these, and the host shows what its events tell. Why the last
download of each failed is in the topic `update_failures`, in memory only, until the next one begins. A key started here is of something the Core does: callers pair `start(key)` with `stop(key, operation)`
using the returned token, so overlapping operations on one key are reference counted and a late `stop` from a
superseded operation cannot clear a newer one. `UpdatingKeys` discards these itself when `coreStatusProvider` leaves
`connected` — that is the state's own invariant, not a policy, and it must stay inside the notifier where no warm-up
ordering can miss it. `UpdatingAction` holds only the policy half: the periodic sweep that discards such a key stuck
past `updatingStaleTimeout`. Do not move the timeout back into `UpdatingKeys`.

## Developer Build

`--dart-define=DEVELOPER=true` builds a FlClash that never changes the host network, so a development build can run
next to an installed one. It is a compile-time constant with two faces: `developerBuild` in `lib/common/constant.dart`
for the process-wide handles that exist before the provider container, and `isDeveloperBuildProvider` in
`lib/providers/app.dart` for everything reached through Riverpod, which is also what tests override. Settings are never
rewritten; each owner reads the flag where it would otherwise act:

- Core config: what the host sends (`Params` in `engine/params.rs` and `recipe/`) carries no TUN and an empty
  `external-controller`, which binds no controller port, while the settings keep the user's values and the installed app
  keeps `127.0.0.1:9090`. Nobody is asked for the rights of a TUN.
- System clock, profile listeners and firewall rules: every recipe goes with `host-effects: false`, so the Core turns
  off `ntp.write-to-system`, `listeners`, `tunnels`, `ss-config`, `vmess-config`, `tuic-server`, `iptables` and
  `dns.listen` whoever set them, and a later `config.patch` that would turn on TUN or the controller is refused.
- System proxy: the host's `Computer` has no `SystemProxy`, so neither a start nor an exit writes the OS setting, not
  even the stop that would clear what the installed app configured.
- System DNS: with no TUN in the generated profile the Core registers no resolver, and the host does not run
  `resident/legacy_dns.rs`. The restore matters because a profile or release build shares the preferences of the
  installed app (only a macOS or Android debug build has its own bundle id) and would restore from its record.
- Login item: the host does not start `engine/autostart.rs` in it, so nothing registers the build's executable or
  removes the installed app's entry, which on Windows is the same `FlClash` value in the user's Run key. On Android
  `ServiceState` leaves the boot receiver alone in it, and in a debug build.
- Privileged Core: the host runs the desktop's Core with `by_helper` false, so it starts it directly on every platform;
  the Helper keeps managing the installed app's Core.
- Core listeners: `Inputs::may_listen` is false, so a start never sends `engine.start`, for a run or after an on-demand
  suspension, and the Core binds nothing, while the topic `run` and every apply behave as usual. The installed app keeps
  the mixed, DNS and other loopback ports.
- Android: `recipe/vpn.rs` hands the service `enable: false` and `systemProxy: false`, so the
  foreground service runs without a `VpnService`.
- Wi-Fi SSID: neither `WifiNames` nor the desktop host reads the SSID and `LocationPermissions.refresh`
  neither checks nor requests location authorization, so a pause in a named Wi-Fi never trips. The host's macOS
  `wifi` module builds its `CLLocationManager` on the first call, so a build that never
  asks never reaches locationd or wifid.
- Global hotkeys: the host does not start `engine/hotkeys.rs`, which registers them with the OS; the in-window `Shortcuts` (close window, escape) stay.
- URL schemes and launcher shortcuts: the host skips the Windows registry and Linux desktop-entry registration
  of the `clash` schemes, and Android never calls `setShortcuts`.
- Trust store: neither the host nor, on phones, `MitmTrustState` installs a CA or removes the one a new CA replaces, and the HTTPS
  decryption page offers no install row, so no CA reaches or leaves the keychain, the Windows root store, the Linux
  anchors and NSS databases, or Android's installer; the read-only trust check and the export still work.
- Presentation: `AppEnvManager` shows a `DEVELOPER` banner ahead of the channel banner, and the host gives
  the tray the `status_4` bug icon and a tooltip of `developerAppTitle` over `developerNoSystemChanges`; the menu and the macOS traffic title are the normal ones.

A new host integration, anything that changes the OS's routes, proxy, DNS, login items, privileges or VPN state, or
that asks the OS for a permission, a global shortcut or a registration, must consult the flag at its owner in the same way and get a test that overrides `isDeveloperBuildProvider`.

## Build System

`tool/package.dart` is the release build orchestrator (see Packaging below): it writes `env.json` (`APP_ENV`, and
`RELEASE_TAG` for a tagged build), runs
`flutter build`, and leaves the Core artifacts to the build hook.

The desktop Concord core and the Rust helper are built by a Dart build hook; Android's Core is built by Gradle (see Android
Core Build). For HarmonyOS the same hook builds the Core and `services/tunnel`; for iOS the `Build Core` phase builds
both. `plugins/setup/hook/build.dart` only
constructs
`CoreBuilder`, a `package:hooks` `Builder` in `plugins/setup/setup_hooks/`, the same shape `bridge` uses. Flutter
runs it for every platform build and for `flutter test`, once per target architecture. `CoreBuilder` turns the hook
input into a `BuildRequest` (repository root, `Target`) and hands it to `buildPlatform`. It lives in
`setup_hooks` so `dart test` there can cover it; a test run of `plugins/setup` itself would execute the hook.

What the hook protocol forces:

- `PATH` arrives unextended, so `runCommand` appends the Homebrew and `~/.cargo/bin` locations that Xcode's and Gradle's
  stripped `PATH` hides.
- `SDKROOT` does not arrive either, and inside Xcode's build phases `clang` on `PATH` is the toolchain's own, which
  finds no system header without it. The hook gives the `cargo` that runs dist `SDKROOT` from `xcrun`, and dist hands
  it on to the Core's compile. A `flutter test` whose `PATH` picks `/usr/bin/clang`, which supplies an SDK itself, can
  fill the cache and hide a missing one, so only a cold build proves it.
- The hook does not know the build mode: the protocol carries none and `linkingEnabled` only says whether link hooks
  run, so nothing in the hook branches on debug versus release. It cannot tell `flutter test` from a build either, so
  tests turn it off with an environment variable (Building in `.agents/commands.md`).
- hooks_runner sees that variable, but the Flutter target that runs the hooks does not and would keep an app without the
  Core once the variable is gone. A skipped hook therefore declares its `hook/` directory: Flutter takes a directory
  for a missing file and runs the hooks on every build, which was tried on macOS. Gradle's Flutter task does not
  declare the variable either, so a hook asked to skip fails when it runs for any system but the host's.
- The hook declares the files it read, the *directory* it published and the `current` file: `hooks_runner` hashes a
  file by content and a directory by child names, so the set directory catches a removed member without MD5-ing a
  55 MB Core on every build, and `current`, which installers read to choose the set, reruns the hook when it is
  removed or changed. A rebuild touches those directories after the runner's cutoff, so the next build runs the hook once more and
  Cargo answers it; that extra run is expected. It also declares every directory dist lists as read, so a source file
  added to one, such as a new `.go` file in a vendored package, reruns the hook.
- The runner discards hook output on success, even under `-v`, so the hook mirrors it into
  `.dart_tool/setup_build_cache/hook.log` (rotated at 512 KB), one `===` header per invocation.

Platform projects copy the artifacts out of `libclash/`; application code must not import `plugins/setup`. The hook
publishes each target's artifacts as one set: a directory under `libclash/<target>/` named by the files' content and
modes, written in full under `.partial/` and renamed into place, then a one-line `current` naming it, renamed over the
old one. The set's `manifest.json` lists its members; CMake's `install(CODE)` (CMake 3.19 or later, for
`string(JSON)`; it says so and stops on an older one) and Xcode's `Stage Core` read `current` once and copy exactly
those members, failing on a missing one and leaving anything else in the directory behind. An interrupted publish or a
failed Helper build therefore leaves the last whole set installed. The rename is `MoveFileExW` with
`MOVEFILE_REPLACE_EXISTING` on Windows, which fails while an install holds `current` open; the hook then fails and the
build is rerun. The hook never changes or removes a published set, since nothing knows when the last install reading
it is done: it reuses a set whose members still have their bytes and permissions, as Concord's dist reuses its own
output, and fails naming the directory to delete when they do not. Old sets stay until someone deletes
`libclash/<target>/` (`.agents/commands.md`). The file names are fixed: `FlClashCore` (`coreFileName` in
`lib/common/release_asset.dart`) and `FlClashHelperService` (`services/helper/names.txt`), which `artifact_set.dart`
repeats; `test/tool/delivered_names_test.dart` checks them, the layout root, `current` and `manifest.json` against
the fields CMake, Xcode and the installer actually use. `dist.json` names the Core, its hash and every file and
directory the build read. What each platform gets:

- Android: nothing. The hook returns without building, because the `:core` Gradle module runs dist for every ABI in
  one `cargoCore` task, builds `libcore_jni.so` against it, and copies exactly the two named files of this run's ABIs
  into its cleared output, failing on a missing one, so an ABI left out of a later build leaves nothing behind.
- macOS: a standalone `FlClashCore` in `Contents/MacOS`, `FlClashHost`, which `Embed Host` puts into an app of its own,
  and `flc`, which `Copy CLI` puts into `Contents/Helpers`, from the set `libclash/macos/current` names; its
  `manifest.json` lists the three and stays out of the bundle. `Release.xcconfig` pins release and profile `ARCHS` to
  the host because
  flutter_tools otherwise builds a universal binary and every artifact ships one slice. The packager overrides it with
  `FLUTTER_XCODE_ARCHS`, which reaches xcodebuild's command line and so the Swift packages too, and one Mac builds either
  package. It also sets `FLUTTER_MACOS_ARM64_ONLY=false`, because flutter_tools puts its own `ARCHS=arm64` after that one
  when the feature is on; a global `flutter config` outranks the variable, so the packager reads the slice back from the
  app and the programs in it. The hook builds the Core for whichever slice Flutter asks for, into the same
  `libclash/macos/`. The `Stage Core` phase copies the set after the hook may have published a new one and fails when none
  is published or a file lacks a slice for `ARCHS`, so a skipped hook cannot stage a stale Core silently.
- Linux and Windows: `FlClashCore`, the Rust `FlClashHelperService`, `FlClashHost` (`host/FlClash.exe` on Windows) and
  `bin/flc`, and a `manifest.json` holding `coreSha256` and listing all five, in one set under
  `libclash/<Flutter target platform>/` (`libclash/windows-arm64/`), which CMake reads as
  `libclash/${FLUTTER_TARGET_PLATFORM}`, so building one architecture never rewrites another's artifacts and a skipped
  hook still finds its own; the Core builds before the Helper because the Helper embeds its hash, and the set is
  published only after both. The Windows bundle places `manifest.json` beside the executable. A Helper running from a Debug build keeps its exe open and the install
  fails behind an opaque `MSB3073`, so `windows/CMakeLists.txt` stops it from an `install(CODE)` step for the `Debug`
  configuration only, and only when the staged Helper differs from the installed one; that step is where the
  configuration is known, and a Release install never stops a registered service. The step matches the process by
  executable path rather than image name, so a Helper registered from an installed release keeps running.

The Core has no cache of setup's own: Cargo decides what is stale. The hook runs dist on every call, under the target's
lock in `.dart_tool/setup_build_cache/`:

- dist publishes into `.dart_tool/setup_build_cache/dist/<target>/`. The set's name hashes each file's SHA-256 and
  permissions, so an unchanged build finds `current` already naming it and writes nothing.
- A failed dist leaves no `dist.json`; the hook fails and the published set stays as it was.
- The Helper, `FlClashHost` and `flc` have no cache of setup's own either: Cargo runs on every call, and its `.d` file names
  what the build read. The Helper's build script reruns when the Core SHA256 it is given changes.
- `flutter clean` removes `.dart_tool` and forces one full rebuild.

Build configuration defaults live in `plugins/setup/setup_hooks/lib/src/options.dart` and can be overridden via the root
`build_config.yaml`, which holds `core_bundle_id`, `product_name` and `helper_dir`. On macOS the hook hands dist a plist with `core_bundle_id`, which it links into the Core as its
`__info_plist`, so codesign signs the
Core under that identifier instead of `FlClashCore-<hash>`; macOS 27 shows a Core that is not root the sockets of other
processes, which `PROCESS-NAME` rules need, only when its identifier contains a dot.

### Packaging

`tool/package.dart` (sources in `tool/src/package/`) runs one
`flutter build` per platform, then the native tool of each format: Inno Setup's `ISCC` for the installer, `appdmg`,
`dpkg-deb`, `rpmbuild` and `appimagetool`; the portable zip is written in Dart. `--dry-run` prints every artifact name
and step without building, for any platform. `appimagetool` and the runtime it embeds are fixed releases, kept in
`.dart_tool/appimage/` and used only when their SHA-256 is the one in `tools.dart`.

- Inputs stay per format in `<os>/packaging/<format>/make_config.yaml`; the packager reads only the keys it uses. The
  Linux binary name and window class come from `BINARY_NAME` and `APPLICATION_ID` in `linux/CMakeLists.txt`.
  `windows/packaging/exe/inno_setup.iss` takes `{{NAME}}` placeholders, filled by `innoVariables`, and nothing else.
- Names come from `releaseAssetName` in `lib/common/release_asset.dart`, whose names `engine/app_update/release.rs` in the host asks for:
  `FlClash-<version>-<os>-<arch>[-<form>].<ext>`. The version is the `v*` tag on `HEAD` without its `v` and with `+`
  turned into `.` (GitHub rewrites `+` in asset names), else `<pubspec version>-nightly.<commit date>.<sha7>`. The
  packager refuses a tag that is not `vX.Y.Z` or `vX.Y.Z-pre.N[+M]`, such as an old `-rs.N` one. The form is `setup`
  or `portable` on Windows and absent elsewhere.
- The iOS package (`tool/src/package/ios.dart`) is built with `--no-codesign`, then each program in it is signed with no
  identity and its own entitlements: the tools that sign it again read what the app needs from its signature. They may
  rename the app group, as AltStore appends the team, and leave `APP_GROUP_IDENTIFIER` in `Info.plist` alone. So the app
  and its extensions all take the group from the signature of the app's program (`ios/Shared/SignedGroups.swift`), and
  the built name only where that cannot be read or names none, as in a simulator.
- `ios` and `ohos` check the machine before they build and list what is missing (`tool/src/package/requirements.dart`).
  `ohos` runs `tool/ohos.dart`, whose Flutter writes the version into the copy of `app.json5`. Its HAP is not
  signed: whoever installs it signs it. A release carries it and its notes link to it, but the site does not offer it
  and the in-app updater does not download it: there an update opens the release page.
- Only the zip carries a `portable` folder, with nothing but a README in it, so unzipping an update over the app leaves
  the data alone (Portable Data below).
- Each run writes `dist/manifest.json` and `FlClash-<version>-SHA256SUMS`. The release job merges the per-platform
  runs with `dart run tool/package.dart merge`, checks the result with `check` (Release File Names in the `release` skill),
  and its release notes, Homebrew cask and F-Droid copy read names from the merged manifest.
- Kept from the fork's patches: package trees normalized to 0755/0644 before `dpkg-deb`, `rpmbuild` and
  `appimagetool` (see Linux Helper below); `dpkg-deb -Zxz`, because the dpkg of UOS and other Debian derivatives
  cannot unpack Ubuntu's default zstd; `StartupWMClass` in every desktop entry; an `AppRun` that passes its arguments
  on and appends to `LD_LIBRARY_PATH`; and an AppImage that leaves `libstdc++`, glibc, the GL stack and the other
  libraries in `appImageSystemLibraries` to the host, since a bundled `libstdc++` older than the host's breaks Mesa.

#### Android Core Sessions

`libconcord.so` holds one Core per process, and every client reaches it through a session of its JSON-RPC server, opened in
`concord-ffi` (`crates/ffi`; its C ABI is `concord_open`, `concord_open_callback`, `concord_send`, `concord_close`,
`concord_adopt_fd`, `concord_init_dart_api`). A session lives until its owner closes it or its receiver reports the host
gone, and ending one cancels every subscription it started. Two clients hold one each, independently:

- The app's, which the host opens on `concord_open_callback` (`attach_core` in `plugins/bridge/rust/src/api/host.rs`).
  Dart only looks up the addresses of the library's functions and hands them over, once `CoreHere` is asked to attach.
  The session is the host's, so it outlives a Flutter engine, and one that attaches later finds it served. Dart opens
  none itself: a callback into an isolate that is gone is undefined behavior, and the VPN service outlives the engine.
- The service's own, `CoreClient` in `:core` over `NativeCore`, opened on first use. The VPN service, `NetworkObserver`,
  the notification (a `traffic.watch`) and the memory callbacks reach the Core through `Core.kt`'s typed calls on it, so none
  needs a Flutter engine. Its callbacks run on the Core's threads and must not block. When the Core releases the receiver,
  JNI notifies that session so pending calls fail and watches can reopen even if no further frame is sent.

`PlatformHost` (`protect`, `resolveUid`, `resolvePackage`) is no session: it is registered through JNI beside `tun.start`,
whose `inherited` source names the descriptor `concord_adopt_fd` took over. `Core.startTun` registers the host before the call
and `stopTun` clears it after; a start that fails clears it too.

Loading follows one rule: Kotlin's `System.loadLibrary("core_jni")` loads `libconcord.so` with it and runs the glue's
`JNI_OnLoad`, which starts the Core with `concord_start` and attaches every Core thread to the JVM, and Dart's
`DynamicLibrary.open('libconcord.so')` then finds the same image. `ServicePlugin`'s `init` therefore answers only
after the load, and Dart opens the library only after `init`.

#### Android Core Build

`android/core/build.gradle.kts` registers `cargoCore`, which per ABI runs Concord's `xtask dist` for the Android triple
into the task's temporary directory, then builds `android/core/jni` against the Core dist published there
(`CONCORD_LIB_DIR`) in the same target directory. It then clears `build/cargo/jniLibs` and copies, by name, each ABI's
Core as `dist.json` names it (`libconcord.so`) and its `libcore_jni.so`; a source missing by then fails the task, and an
ABI this run did not build leaves nothing behind.
The directory reaches every variant through `variant.sources.jniLibs.addGeneratedSourceDirectory`. The glue pins its own toolchain and lockfile; only `open.rs`, which says what `openSession` answers from what Concord
answered at load (0 only for a core known not to have started), builds on the host, where `cargo test --lib` runs it; the Kotlin
sources, `Mobile` included, are in `android/core/src/main/java`. Gradle runs the cargo build before any task that needs the
library, in every variant and whether or not Flutter started the build. The task is never up to date
(`outputs.upToDateWhen { false }`): dist and Cargo decide what to rebuild, as they do for the hook.

- `cargo` is found on `PATH` or in `~/.cargo/bin`, `/opt/homebrew/bin` and `/usr/local/bin`, which Android Studio's GUI
  `PATH` leaves out; the build fails with a message when it is missing.
- The ABIs come from the `target-platform` property Flutter passes, and default to all three for a Gradle build Flutter
  did not start. The NDK is AGP's `ndkVersion` NDK, so the Core and the app share one NDK, and the clang API level is the
  app's `minSdk`.
- The task points the C and C++ compilers, `ar`, the linker and a CMake toolchain file at that NDK for `boring-sys`, and
  links libc++ statically because the APK ships no `libc++_shared.so`.
- `android/core/consumer-rules.pro` keeps `com.follow.clash.core.mobile.**`, `FrameReceiver` and `PlatformHost`, the
  classes JNI looks up by name.
- The CI `android` job compiles `:core` without Flutter, so it passes `-Ptarget-platform=android-arm64` to build one ABI.

## code_forge Plugin

`CodeForgeController` is the document; its text lives in the Rust `RopeBridge`.

- A document arrives as a `CodeForgeDocument`, which `load` swaps in as a copy of its rope that costs nothing to make.
  `openFile` reads the file, checks it is UTF-8 and turns CRLF into LF on a Rust worker thread; `fromText` encodes a
  string of 128K UTF-16 code units or more in an isolate first. Bytes past 256 KiB go over in pieces through
  `RopeUpload`, since the Dart side copies all a call carries in one go. `EditorPage` drops a document that a later one
  supersedes while it builds.
- A text that long is never held as a Dart string. `isModified` compares the rope with a copy of the one loaded inside
  Rust; `readBytes` and `readText` copy it out off the UI isolate; find searches, and replace-all rewrites, a byte copy
  in an isolate, keeps the matches packed in an `Int32List`, and records replace-all as one `DocumentOperation` that
  swaps whole ropes. `EditorPage` hands its callbacks an `EditorContent` to read the text from for the same reason.
- Rust counts offsets in Unicode scalars and Flutter in UTF-16 code units. Convert at the boundary with
  `text_offsets.dart`; a mixed-up offset only shows up with astral characters such as emoji, so tests use them.
- The renderer learns what changed from `takeChange()`, whose `lines` (first line, lines removed, lines inserted) let it
  follow edits without reading the whole text; a whole-text `text =` assignment marks the change `replaced` and resets
  the renderer instead.
- The input method is handed a window of the document around the caret, at most 4096 characters, and its deltas are
  mapped through that window, so the platform has to hold the current one: a caret move that shifts the window, the
  input method's own included, sends it again. A selection can reach past the window; when the platform removes the
  selection it sees, the controller removes the rest with it, as one undo step. Gboard does that by collapsing the
  selection and deleting what it saw, then composes the typed letter before a newly sent window reaches it: deltas
  made on a window already replaced are not mapped through the new one, and only what they typed is kept. A line
  longer than the window gets one cut by character count, which stays where it is until the caret nears an end of it,
  or every key would replace it. A caret move can put a window of the very same text further along; an edit the
  platform then makes at the caret it had is mapped through the window it still holds.
- A selection the input method collapsed is still the one to replace only while the caret rests at the end it was
  left at; Gboard's spacebar caret gesture collapses to the middle and moves on, which lets it go. The platform's own
  cut (Gboard's text-editing panel) arrives as a lone deletion of the live selection and copies only the window's
  part, so the controller rewrites the clipboard with the whole selection. That panel's select-all and copy still
  reach only the window. Gboard types over a selection in two batches, the removal and then the letter: the second
  joins the undo step of the first, and undoing it gives the selection back.
- A composition is drawn over the document and written into it only when it ends, so whatever reads or rewrites the
  document from outside the input method commits it first: saving, leaving the page, accepting a suggestion, a
  snippet, find's replace, and `UndoRedoController`'s `undo`/`redo` through the `settleInput` callback the controller
  registers. Losing focus and a closing connection commit it too rather than drop it. Typing that ends a composition,
  Enter or a bracket, goes through the typing path so it still indents and pairs. Android ends one with an empty
  delta batch when the keyboard is hidden.
- A caret the input method moves has to set `selection` on the change record like any other move, or the renderer
  neither repaints nor follows it.
- A line's fold comes from the renderer's `_computeFoldRangeForLine` up to 10000 lines and from `compute_all` in
  `bridge`'s `editor/folds.rs` past that, and the two must find the same ranges; `folding_test.dart` compares them on
  one document. The per-line pass reads the lines below a line in batches that grow as it goes: one call into the
  rope per line spends a frame on a key heading thousands of lines. A folded range, and the folded ranges inside it
  that it folds again when it opens, outlive an edit
  only while the text still gives that range. An edit reports the lines it changed, not where in them, so a fold
  heading a line inside an edit that changes the line count is opened rather than guessed at; `replaceText`, which
  find's replace-all uses on a shorter text, rewrites only the span that differs to keep that to the lines between its
  matches.
- The caret never rests on a line a fold hides: folding over it moves it to the heading line, the keyboard steps over
  the fold, and a caret put there any other way opens it.
- The controller reaches the mounted editor only through the `CodeForgeView` it attaches, which the editor's state
  implements by forwarding to its renderer.
- FlClash supplies the suggestion popup, context menu and scrollbar; the package has no built-in versions of them.
  It also passes the vertical scroll controller, `sheetScrollController`, so the editor in a sheet grows and closes
  the sheet as a list does.
- `Rope` keeps its length and line count between its own `insert` and `delete`, which every edit goes through, so
  `core` is only for Rust calls that read.
- `isMobile` comes from `Platform`, so host tests never reach the touch branches (selection handles, long press,
  magnifier); check those on an Android emulator.
- A touch drag that moves the selection (a handle, the gutter, a long press that moves on) is won by
  `_SelectionDragHold`: the scroll views stand aside for it, and a sheet or route around the editor would take it.

## Desktop Window

`package:bridge/window.dart` exposes `desktopWindow` (`DesktopWindow`) over `bridge`'s `window/` module.
`lib/common/window.dart` and
`lib/manager/window_manager.dart` are the only application callers; tests swap in `FakeDesktopWindow`
(`test/helpers/fake_desktop_window.dart`) through `DesktopWindow.instance`. Coordinates and sizes are logical pixels with
a top-left origin on every platform; Windows converts with `GetDpiForWindow`. The `activate` event (another launch or
a Dock reopen asked for the window) shows nothing natively.

- Threading: every `api/window.rs` function is an ordinary asynchronous bridge call that hands its work to the
  platform's main thread and waits for it there: a job posted to the top-level window (a registered `flclash.window.job`
  message) on Windows, the main dispatch queue on macOS, a GLib idle source on Linux. None that touches the window is
  `#[frb(sync)]` (`window_is_blank` reads one atomic), though Flutter 3.50 runs the UI isolate on that thread: a
  resize or a drag runs a nested loop that services engine tasks, which must not find Dart in the middle of an FFI
  call. State lives in a thread-local on the main thread in `Cell`s, never borrowed across a platform call, because
  those calls re-enter the module's own handlers synchronously.
- Finding the window and its messages: Windows' runner loads `bridge.dll` before the engine (`windows/runner/bridge.h`)
  and keeps it, so Dart's later load gets the same module. `FlutterWindow::MessageHandler` calls the exported
  `flclash_window_message` after `HandleTopLevelWindowProc`, where a plugin's top-level delegate ran, rather than
  `SetWindowSubclass`, which would run first and consume the minimize `WM_SIZE` before the runner forwards it to the
  engine. The first message records the top-level `HWND`; `ensureInitialized` finds the `FLUTTERVIEW` child. macOS takes
  the `NSApp` window whose content view controller is a `FlutterViewController` and becomes its delegate; the
  `AppDelegate` posts `FlClashApplicationShouldTerminate` and `FlClashApplicationReopen` notifications that the module
  observes. Linux takes the toplevel whose child is the `FlView`, connects GTK signals, and adds an `activate-window`
  action to the `GApplication`, which the runner activates when a relaunch reaches the running instance.
- The blank window, on desktops: the window opens before the engine starts, natively and in the page color alone, unless
  the app starts at login, silently or not. The page shows as soon as it is drawn, with nothing in between. Until Dart
  calls `show`, `DesktopWindow.isBlank` holds, and closing the window before Dart asked for `setPreventClose` ends the
  process, as nobody would answer; the host goes on. `WindowManager` asks for it once it listens, not before.
- How it opens (`blank/opening.rs` in `bridge`) comes from the stored settings alone, found by `Own::of` as the host
  finds them, once `ui.open` told that an app about to leave has left. The page colors, light and dark, are
  `themeProps.pageLight` and `pageDark`: only `lib/` can work them out, and `ThemeAction.keepPageColors` stores them
  when the app starts and whenever the theme changes them. A backup carries them like the rest of the theme, and the
  app sets them right when it next starts. Without them the colors are neutral. A system that does not tell if it is
  dark counts as light.
- While the window is blank, `Window` moves it only where `landedWindow` would not have left it there, and cuts one that
  has no room: it opens where it was, unjudged. The window settings also tell if it was maximized, beside the size and
  place it had before; `Window` sees to it when the window first shows, for a start at login. With no size kept, the
  default one is fitted to the monitor the window opens on. A portable copy reads its own settings, or the system's on a
  first start, when the host is about to copy them.
- The page color on Linux: the runner calls `flclash_blank_open` before the engine starts, and GTK draws it. The view
  gets its full size before it has a surface, so the engine starts with that size, and shows with its first frame, at
  the latest three seconds later. The window has the focus before the engine watches it, so `ensure_initialized`
  reports the lifecycle state then. Without the library the window stays hidden until Dart shows it.
- The page color on Windows: `FlutterWindow::OnCreate` calls `flclash_blank_open` before it creates the engine. It
  places and shows the window, cloaked until a child window over the view has painted the page color.
  `SetNextFrameCallback` or, after three seconds, a timer destroys that child. If it cannot be made,
  `flclash_blank_open` returns false and the window stays hidden until Dart shows it.
- The page color on macOS: `AppDelegate` opens the window once it knows whether the app started at login, so
  `MainFlutterWindow` makes the view controller then and not from the nib. The window and the view take the page color
  as their background; nothing covers the view, as it shows its background until it has a frame.
- Messages that need an answer at once (`WM_NCCALCSIZE`, `WM_NCHITTEST`, `WM_GETMINMAXINFO`, `WM_CLOSE`,
  `windowShouldClose:`, `delete-event`) are answered in Rust from state Dart set earlier (`setPreventClose`,
  `setMinimumSize`, the title bar style), never by asking Dart.
- Lifecycle: where the engine's view of the window keeps an unseen window rendering, the module sends a lifecycle
  signal and `DesktopWindow` pushes it on `flutter/lifecycle` through `ServicesBinding.channelBuffers`, as the engine
  would. Linux: Wayland has no minimized state, so a focus loss within 500 ms of `minimize`, seen from a
  `window-state-event` handler connected after the engine's, is reported `hidden`. macOS: after every activation change
  the module reports `hidden` while the window is not visible, and `resumed` or `inactive` once `show` or a
  deminiaturize brings it back, since the occlusion notification may never come. Windows: the runner forwards the
  top-level window's `WM_SHOWWINDOW` and `WM_SIZE` to the engine for the view, which it counts as hidden only once
  sized to zero; the module consumes a minimize's `WM_SIZE` so the view keeps its size.
- Focus: while `Window.shown` is false, `HiddenWindowFocusGuard` excludes focus from the whole app. A focus request
  makes the framework ask the engine to focus its view, and on Windows the engine's `SetFocus` activates the hidden
  window and takes the foreground from the app in front, which drops an exclusive full-screen game out of full screen.
  The guard gives back the focus it took once the window shows: the framework's own restore on resume can arrive
  before the frame that lifts the exclusion and would be refused.
- Each platform keeps one style record (title bar style everywhere, rounded corners on Windows, effect, tint and
  brightness on Windows and macOS) and reapplies it whole from a single `apply` routine, so DWM margins on Windows and
  the window's opacity and effect views on macOS have one writer. Add a visual setting to that record, never a second
  code path.
- Position and size changes surface as one `geometryChanged` that each platform coalesces natively (150 ms after the
  last `WM_WINDOWPOSCHANGED`, did-move/did-resize, or configure-event); `WindowManager` only debounces the capture on
  top of it.
- `getDisplays` and `getCursorPosition` give coordinates with a top-left origin at the primary
  display, in the units `getBounds` uses. On Windows that is physical pixels over the window's current scale for the
  displays, the cursor and the window alike, so they compare directly; a display's own `scaleFactor` only tells what
  size the window takes once it lands there, which `landedWindow` goes by. A move onto a monitor with
  another DPI lets the runner apply the `WM_DPICHANGED` rect and then puts the top-left back where `setBounds` was
  asked to. `restoredWindowPosition` keeps a saved position only while half of its title bar lies in some display's
  work area. A window larger than the work area it lands on is cut to it, on Wayland to the largest one, and
  `captureNormalGeometry` keeps the saved size until the user resizes the window. GDK names no primary monitor on
  Wayland, so the first one stands in.
- Windows: with `TitleBarStyle.hidden`, `WM_NCCALCSIZE` takes the frame insets from `AdjustWindowRectExForDpi` and
  keeps the client rect at the top edge (plus the frame height when maximized, so the taskbar stays uncovered; plus
  one physical pixel on Windows 11, which draws the top border only into a non-client strip; none on Windows 10,
  where DWM draws the whole caption over any strip shorter than one). Windows 10 gets its top border the Windows
  Terminal way instead: while no accent effect is on, the DWM frame is extended over the caption height, the module
  places the Flutter view one physical pixel lower, paints that row black, which DWM treats as alpha 0, and hit-tests
  it as `HTTOP`. The module therefore owns the view placement on `WM_SIZE`. On both versions the top resize band is as
  tall as the sizing frame of the other edges: the module subclasses the `FLUTTERVIEW` child, which answers
  `HTTRANSPARENT` inside the band so the top-level window takes the hit test, except over the caption buttons, whose
  width `WindowHeaderBar` reports through `setCaptionButtonsWidth`. Until it does, only the one-pixel row above
  resizes, and on Windows 10 under an accent effect, which has no such row, the top edge does not. Mica extends the
  whole frame, under which DWM would draw its own caption buttons, so a hidden title bar under Mica clears `WS_SYSMENU`.
  Fullscreen is emulated: the module raises `enterFullScreen` and `leaveFullScreen` itself and mutes `WM_SIZE` while it
  is on. Single instance: the runner calls the exported `flclash_find_running_window`, `flclash_forward_links` and
  `flclash_activate_window` before any engine exists; the activate message is registered from the executable path and
  allowed through UIPI, with the links' `WM_COPYDATA`, so a non-elevated launcher reaches an elevated instance.
  `flclash_find_running_window` first claims a session-local mutex named from the same path: a launch that finds it
  taken waits up to ten seconds for the other instance's window instead of exiting on the data-directory lock with its
  link, and an elevated owner's mutex, which a non-elevated launch is denied, counts as taken. The runner's window
  exists before its engine, and a message it gets until then is dropped with the default answer 0, so each link and the
  activate message are resent until `bridge` answers `HANDLED`.
- Links (`package:bridge/link.dart`) share one buffer in `window/link.rs`: a link that
  arrives while no Dart listener can take it waits for the next listener, so each is delivered once. The first listen
  adds the process's own `://` arguments on Windows and Linux. A relaunch forwards its arguments: on Windows by
  `WM_COPYDATA` from `flclash_forward_links`; on Linux the runner's `command_line` handler activates the `open-link`
  action, or holds them under the `flclash-pending-links` object data until the module adds it. On macOS the app
  delegate installs the `kAEGetURL` handler in `applicationWillFinishLaunching`, holds events until the module calls
  `takePendingLinks`, and posts `FlClashApplicationOpenLink` after. On Android, iOS and HarmonyOS links come from the
  `system` package through `openedLinks`; its native side holds the link that opened the app and any later one until
  Dart calls `LinksApi.take`, and again any that Dart did not answer. Registering the schemes is not part of this; `LinkManager` drops any
  scheme outside `protocolSchemes`.
- Linux: GTK drops the placement of an unmapped window, so `hide` saves the geometry and the `map-event` handler
  applies it, then corrects the placement for 150 ms while the window manager settles (it may place the window
  after the map handler ran). `isPositionSupported` is X11-only; Wayland owns placement and re-shown windows land where
  the compositor puts them. A tray click reaches the app over D-Bus with no input event, so `focus` presents with the X
  server time. `startDragging` uses the press a global `button-press-event` emission hook recorded and sends Flutter
  the release the window manager swallowed. Linux supports no effect: GTK 3 has no desktop-neutral blur protocol.
- macOS: `MainFlutterWindow` hides itself on its first `order` so the window stays hidden until Dart shows it.
  `ensureInitialized` makes an `NSVisualEffectView` the window's content view and the Flutter view its subview, as
  macos_window_utils does for flutter_acrylic: as a sibling beneath the Flutter view it would take the unhandled
  `mouseDown`s first. `none` masks the material out and parks the view. `glass` holds the Flutter view in an
  `NSGlassEffectView` as its `contentView`, with the private variant and adaptive appearance copied off the sidebar of a
  split view laid out offscreen once, so it follows each release's own sidebar; without sidebar glass it is
  unsupported. `ensureInitialized` also installs the back-buffer guard (`.agents/flutter-upgrade.md`).
- Window effects (`blur`, `mica`, `glass`) are capability-gated by `isEffectSupported`; the Flutter content must paint a
  translucent background for them to show. `ThemeProps.sidebarBlur` (off by default) drives them, taking the material
  the same release's system apps give their sidebars: `Window.setBlur` tries `glass` then `blur` on macOS (Liquid Glass
  on 26+, the `.sidebar` vibrancy before) and `mica` then `blur` on Windows (Mica on 11, the accent blur before, since
  Windows 10's acrylic makes the window trail the pointer while dragged), and caches only a successful probe, so a
  platform that answered unsupported is asked again the next time blur is turned on. Linux draws none, as GNOME and KDE
  draw opaque sidebars. `WindowManager` reapplies it whenever the setting or the app brightness changes and records in
  `windowBlurProvider` how opaque the sidebar and caption strip keep their own color over the backdrop, null while
  there is none. Every material keeps that color at 50%, or the rail takes the hue of whatever lies behind the window
  while the content beside it keeps the theme's; the Windows 10 accent blur also takes the same tint natively, as it
  draws nothing without one. Glass, the macOS vibrancy and Mica each go opaque on their own where the system does (an
  inactive window, Reduce Transparency, transparency effects off).
- Releases stored `sidebarBlur: true` while the toggle was hidden, so upgrade 4 in `services/host/src/settings/upgrades.rs` turns it
  off once. With blur off, `WindowManager` still sends its request at startup: the macOS effect view stays active
  from `ensureInitialized` until the first `setEffect`, so the `none` request is what makes the window opaque and
  parks the effect view.

## Portable Data

On Windows the app keeps its data in `portable/user` and `portable/cache` when a `portable` folder lies beside the
program, and in the system's directories otherwise. `services/host/src/desktop/portable/` decides it, in
`FlClashHost` alone. `startHost` gives `appPath` the directories the host names, and nothing may ask `appPath` before:
an assertion holds that.

- The first start, which has no `portable/user`, copies what the installed app left in `%APPDATA%\com.follow\clash`.
  The copy is made in `user.tmp` and renamed once each file is on the disk, so a `user` directory is always whole, and
  one that is empty means there is nothing to copy. While it copies the host writes a line now and then, which keeps
  the app waiting past its ten seconds and has it show `CopyingApp`; without the app the host gives up. Clearing the
  data therefore empties `user` and never removes it.
- It holds `portable/FlClash.lock` and, where there is one, the system directory's `FlClash.lock` for as long as it
  runs, so the installed app and a portable one never run together. Two portable copies in different folders can, where the
  system directory has no such file. It is the host that holds them, so also while no window is open.
- A folder that cannot be written, another FlClash and a failed copy each end the start with an error. Nothing falls
  back to the system's directories.
- Nothing the app reads again may name a file by its absolute path, or a folder that was moved would still use the old
  one. The host sends the Core absolute paths, made anew for each apply; the Core's `accepted.json` keeps them, which
  only phones replay, and it is not copied.
- The Core refuses a data directory that is not the user's when the Helper starts it. exFAT names no owner, and a disk
  from another computer names an account of that one. `System` answers `Means::Direct` there, for portable data alone:
  the app starts the Core itself, which has a TUN only when the app runs as administrator.

## `bridge`

`plugins/bridge` has no platform folders: its Dart build hook (`hook/build.dart`) compiles the crate with Cargo for
every platform build and for `flutter test` and registers the library as a code asset that Flutter bundles and signs.
The build runs `rustup run <channel>`, so `rust/rust-toolchain.toml` must pin an exact channel and list every target
the project ships; the hook refuses `stable` and a target missing from that list.

- The generated bindings (`flutter_rust_bridge_codegen generate`, see `.agents/commands.md`) are never edited by hand.
  `rust/src/api/` is the only input the generator parses; every function there is a thin delegation and compiles on
  every platform, so one set of bindings serves them all.
- What a platform does not use, it does not compile: a dependency is declared under the target that needs it, and a
  module Android lacks (`window`) swaps in its `unsupported.rs` there. A new capability takes the
  same shape: its own module, a target-gated dependency, an unconditional `api/` entry. What the desktop host does
  itself lives in `services/host/src/desktop/`; an `api/` entry that calls it answers for a platform without one.
- Code asks for a desktop with `cfg(desktop)`, which the `build.rs` of `services/host` and of the bridge set on Windows,
  macOS and Linux. HarmonyOS is `target_os = "linux"` too, so code for Linux alone is
  `all(desktop, target_os = "linux")`. A `Cargo.toml` cannot read it and spells the condition out.
- `RustLib.init()` runs in `main` on every platform, on the main isolate only, so an isolate hands its result back and
  the main isolate makes the call; `transcodeCharset` returns UTF-8 bytes rather than a `String` so that decoding them
  stays off the UI isolate as well (`mitmBody` in `lib/providers/mitm.dart`). The editor shows its unavailable state
  when `RustLib` is not initialized rather than loading the library itself.
- A bridge function that takes a `StreamSink` must not return an error: the generated Dart code drops that call's
  future, so an `Err` surfaces as an unhandled async error instead of reaching the caller.
- macOS main thread: every entry point that touches AppKit or Carbon is `#[frb(sync)]`, so with Flutter 3.50's merged
  UI and platform threads it already runs on the main thread. `desktop/tray/macos/` checks `MainThreadMarker` and
  `desktop/hotkey/owner.rs` checks `pthread_main_np`, and each refuses an off-thread call instead of dispatching it. The host's own
  thread, and work that has to run after a call returns, such as tracking a menu, go to a main run-loop block
  (`desktop/main_thread.rs`), not the main dispatch queue, which a nested event loop would hold.
- Global hotkeys are the host's (`services/host/src/engine/hotkeys.rs`), and so is what they do (`engine/actions.rs`).
  Only the window and the exit are asked of the app, through the stream `ui.watch`, which repeats nothing to a client
  that was away. None is registered while the stream `hotkeys.recording` is open. The topic `hotkeys` says why the
  system refused one. They register on the thread the platform binds them to. Linux is X11 only; a Wayland session without
  XWayland gets an error rather than a silent no-op.
- The tray is the host's too: `engine/tray/` builds the menu, the group lists and the macOS title, `desktop/tray/` puts
  them on the screen, and `engine/actions.rs` does what an item asks. Its words come from `arb/`, which the host's
  `build.rs` compiles in, in the language of the settings, else in the one the app reports with `ui.language`.
- The tray's `show` and `hide` call `Shell_NotifyIconW` on the caller's thread on Windows so that a hide before `exit`
  has landed. Linux exports a StatusNotifierItem over D-Bus, so it needs neither GTK nor libappindicator, and GNOME
  shows the item only with the AppIndicator extension.
- Autostart belongs to the host (`services/host/src/engine/autostart.rs`). At a start and when a restore changes the
  setting it adds a missing entry, removes one the setting has off, and gives one an older build wrote its new command
  line. An entry the user turned off in the system (Task Manager, `Hidden=true`) stays off, and the switch in the
  settings and the tray shows that from the topic `autostart`. Both turn it with `autostart.set`, which writes the entry
  even where the setting does not change. The entry carries `--login` on Windows and Linux, and only such a start is
  silent. On macOS the system registers only the app that asks, so the host runs `FlClash --login-item`, which answers
  before it has a window, and the app learns from the event it was opened with that it was started at login
  (`started_at_login`). An AppImage
  registers `$APPIMAGE`, as its mount path is new each time. On Linux `X-FlClash-Exec` holds the command the app wrote,
  and an `Exec` that differs from it is the user's own and is left alone.
- The URL schemes are the host's on Windows and Linux (`services/host/src/desktop/links/`): it writes them anew each
  time the app comes, as it outlives the app and another program may have taken them since. On Linux that is a desktop
  entry of the user's and an `xdg-mime` call.
- The Windows OS major version comes from `RtlGetVersion`, which reports 10 on Windows 11 as well.
- Libraries a host may lack load at run time: `libfontconfig.so.1` for the font list, so a host without it gets an
  empty list and a logged error, and `wlanapi.dll` for the SSID, since an install without the Wireless LAN feature has
  none and a load-time import would stop the app from starting.
- The SSID needs location, which macOS gives to the program that reads it, so there the app has the host check and ask
  (`wifi.permission`): macOS keeps a `CLLocationManager` and its delegate on the main thread, because the prompt
  and the callbacks need the main run loop, and reads the SSID from CoreWLAN only once location is authorized (macOS
  14 and later); Windows asks for the `wiFiControl` capability from build 26100. Linux asks NetworkManager, iwd and
  ConnMan over D-Bus and needs no permission; `nmcli` would ask the same NetworkManager.
- The desktop host follows the network itself (`engine/network.rs`). Its watch coalesces a burst, reading once 300 ms
  pass quietly or 1 s after it began, and reports the state even when it reads the same, because a new address alone
  still moves the route tracker's host epoch and the Core's network change. The topic `network` numbers the reports so
  that two alike are two; `NetworkManager` refreshes the local IP from it, and says when the location permission
  changed (`run.wifi_permission`). With the default uplink the host sends `interfaceChanged`, which
  closes every connection and drops pooled sessions, only when that becomes another interface; another interface coming
  or going only refreshes the Core's interface and DNS readings. The Core's own wintun or TUN never counts as a VPN.
- The desktop host sets the system proxy itself (`engine/system_proxy.rs`), from whether the Core is to listen, the
  settings and what the modules of the last config make of the bypassed hosts. One change is under way at a time and
  only the latest goal follows it; a goal that comes back during a change is compared with how that change ended. Each
  change is tried once, and a failure is the notice `proxy_failed`; `run.retry_proxy` tries one that could not be set
  again.
- On macOS each network service has a proxy of its own, and a set reaches those of the current network location. When
  one that came after, as with a new adapter, has the default route, it is set for that one alone, so a proxy the user
  turned off elsewhere stays off. None is set in another location, where it could not be cleared from this one.
- What came of the TUN and the system proxy is in the topic `run`, as `tun` and `proxy`: off, pending, on, or failed
  with what the notice said, whatever the setting says. `tun` is pending while the user is asked and until the Core is
  given the TUN, and on from then, so it works only while the run is also `ready`. A system proxy that could not be
  cleared is off, and only the notice tells of it.
- On Linux it runs `gsettings` or `kwriteconfig`. While any `dart:io` child is alive, the Dart VM's exit code thread
  (`process_linux.cc`) reaps every child of the app, and `wait` fails with `ECHILD`. Only then is a command whose exit
  code is lost taken as done, and logged; a code other than zero or a signal is a failure. PAC mode serves the script
  from a loopback listener and adds a new `?v=` query on each start, so a system that caches PAC files by URL fetches
  the edited script. On Windows a hidden window turns a proxy this run set back off at `WM_ENDSESSION`, since shutdown
  kills the process before the exit path runs.
- The package installer and uninstaller have the host quit, end what is left, and then run the host with
  `--clear-stale-proxy` (the installer once the new files are in place), which turns off only a proxy or `/flclash.pac`
  URL still set to FlClash's `127.0.0.1:<port>` with nothing listening on that port. The app itself clears the system
  proxy on a stop or exit only when this run set it, since a stop also clears a proxy, PAC or auto-detect setting
  someone else made. An app whose host died while a run had the proxy set clears it itself (`clearLeftProxy`) before it
  offers a restart, since after an exit nothing would.
- What a crash, a power cut or a shutdown left on goes off as the next host starts, before a run sets its own
  (`clear_unserved_proxy`): a proxy at `127.0.0.1` and the mixed port of the settings, or a `/flclash.pac` URL, whose
  port nobody listens on. Nothing is stored for it, so one left at a port that was changed since stays, and on macOS so
  does one in another network location until the app starts in that.

## `plugins/system`

What only Android, iOS and HarmonyOS can do for the interface, behind channels Pigeon generates from
`plugins/system/pigeons/`. Each platform has only what it can really do: one without a capability has no value for it in
Dart, rather than a method that does nothing. The Android module depends on `:common` alone, and `android/app` on it, so
what the service needs of it is read from there. Nothing here keeps a setting.

- A Pigeon method runs on the main thread, `@async` ones included. One that may wait, for a binder call or a file, does
  its work on `Dispatchers.IO`; `InstalledApps` also answers from there, as the reply is encoded on the thread that
  sends it and the list of every app is long.
- `ActivityRequests` holds what is open on the activity. One question asked twice gets one dialog and one answer, a
  rotation keeps it waiting, and an activity that goes ends it.
- HarmonyOS is written by hand against the generated channel names (`PigeonChannel.ets`), and only text crosses, so it
  has no codec to keep in step. No answer from Dart means that nobody listened.
- In Swift the module is named as libc's `system` function, so `system.SomeType` does not compile; a bare type does.

## Profile Scripts

A profile's script runs in the host, as a step of its recipe: `main(config)` takes the source and returns the profile,
and the patch goes over what it returns. Dart has no JavaScript engine. A bound script whose file is gone still goes in
the recipe, so making the config fails and the Core runs its fallback with the reason (Invalid Configuration in
`rules.md`).

## Rust Helper Service

`services/helper/` is the privileged helper that starts the core elevated so TUN works. It ships on Windows and Linux
and is built by the setup build hook alongside the Core, which always compiles the Helper in Rust release mode
after calculating the SHA256 of the Core produced for the active Flutter configuration.

The helper owns its Windows Service Control Manager lifecycle through two elevated commands:

- `FlClashHelperService.exe install --owner-pid <pid>` reads the account of that process (the app, which the host names
  with its own PID because the elevated installer may be another administrator), stops and removes any stale
  registration, copies itself, the Core and the Core's library (the names the setup hook gives the Helper build beside
  the Core SHA256, so no manifest on disk is read) to `%ProgramFiles%\<service name>` (the shell's Program Files folder,
  not the environment variable; the Core is hashed against the SHA256 embedded in the Helper before anything is written,
  and a copy already holding the same bytes is left alone), then creates the auto-start service for the copied
  executable with `--owner-sid <SID>` as its launch argument, starts it, and waits for the running state. The folder the
  app was unpacked to is the user's to choose and other accounts may write it, so the SYSTEM service and the Core it
  starts never run from there; only administrators can write under Program Files, and nothing writes a custom ACL. A
  service started without an owner exits instead of serving anyone.
- `install` also replaces the inbound Windows Firewall rule named after the service with one for the copied Core, and
  `uninstall` deletes it: a Core in session 0 gets no firewall prompt, so LAN clients could not reach its listeners
  otherwise. Both deletions match name, direction and the copied Core's path, so another program's rule of that name
  stays. The Helper is the only owner of that rule; a failure is printed and does not fail the command. The rule
  does not follow allow-LAN, which the Core's listen address already enforces.
- `FlClashHelperService.exe uninstall` stops the service, waits for shutdown, removes its registration and the copy
  under Program Files, and is also used by the Windows package installer and uninstaller. An update therefore
  unregisters the service and deletes the copy, and the next TUN authorization installs a fresh one; a portable copy
  has no such step, so the host also compares the installed Helper with the packaged one and treats a
  difference as not ready.

The host only launches the helper's `install` command through `ShellExecuteExW`; it does not compose `sc.exe`,
`taskkill`, or `cmd.exe` command lines.

Linux takes the same shape with systemd in place of the Service Control Manager, and the same install timing: nothing
is registered at package install, and the host asks for elevation only when TUN authorization needs it. Elevation
goes through `pkexec` so polkit raises the system prompt. When pkexec is missing, or exits 127 because no polkit agent
runs (common under tiling window managers), the host falls back to `sudo`: cached credentials first, then a password it
has the app ask for and hands to `sudo -S` on stdin. A 126 means the user dismissed the polkit dialog and is final.
Changing the anchors of the system for the MITM CA goes the same way, with a script the host fixes, which is given the
certificate itself rather than the path of a file another program could change meanwhile.

- `FlClashHelperService install`, run by the host (`desktop/privilege.rs`), writes
  `/etc/systemd/system/flclash-helper.service` for the current executable path and enables and restarts it. It reads
  `PKEXEC_UID`/`SUDO_UID` to learn who asked, and refuses to install without one — there would be no account to grant
  the socket to. It also refuses a Helper whose binary or directory is not root-owned and non-writable (a unit runs it
  as root at every boot, so an unpacked bundle would be a standing escalation), and refuses to replace a unit already
  installed for a different UID rather than restart the service out from under that account.
- That ownership check is why `tool/package.dart` normalizes the packaging tree to 0755/0644 before
  `dpkg-deb`, `rpmbuild` and `appimagetool` run: they record modes verbatim, and Ubuntu's per-user default umask
  of 002 would otherwise ship `/opt/FlClash` as 0775, which the installer rejects as group-writable.
- The rpm spec sets `debug_package` and `__os_install_post` to nil for the same reason: rpmbuild's find-debuginfo and
  brp-strip rewrite `FlClashCore`, and a Core whose SHA256 no longer matches the Helper's embedded value is refused at
  `/start`, which silently degrades every launch to the direct Core.
- `FlClashHelperService uninstall` disables the unit, removes it and reloads systemd.
- The unit carries `Group=` (the owner's primary GID), `RuntimeDirectory=flclash`, the owner's UID/GID in
  `FLCLASH_HELPER_OWNER_UID` and `FLCLASH_HELPER_OWNER_GID`, a double-quoted `ExecStart=` with `%` escaped, and `Restart=on-failure` under a
  start limit so a broken unit ends up failed instead of restarting forever. The helper serves
  `/run/flclash/helper.sock` at mode `0660`, additionally drops any connection whose `SO_PEERCRED` UID is not the
  owner's, logs and retries an `accept` failure instead of letting hyper end the server, and handles SIGTERM so
  `systemctl stop` still runs its own Core teardown.
- `/start` additionally requires the Core address to be a socket owned by the owner UID before spawning, since the
  Core connects to it as root.
- The Core is spawned with the owner's real UID and an effective UID of 0, which is what a setuid Core would have had.
  It is the signal the Core uses to hand the files it created back to the user; without it a root
  service would leave a root-owned config tree in the owner's home.
- An AppImage has neither a stable executable path nor a writable Core, and its FUSE mount is `nosuid`, so
  the host refuses TUN authorization there instead of having a password asked for that cannot help.
- A Linux host without systemd (`/run/systemd/system` absent) has no Helper:
  readiness is the `stat` check, and the same elevation sets the setuid bit on the bundled Core as before.

A setuid Core is a root process for whoever gives it an address to dial (`argv[1]`) and a token to prove it with, so its
mode never lets others execute it: macOS runs `chown root:admin` and `chmod 4750` (and refuses an account outside the
`admin` group, which could not run the result), and a Linux host without systemd hands it to the primary group of the
user that `PKEXEC_UID` or `SUDO_UID` names. The host (`desktop/privilege.rs`) reads a Core that others can execute as
unauthorized, so one that an earlier version marked `+sx` is re-authorized on the next TUN enable.

In every Flutter build mode `/start` opens the fixed Core executable beside the Helper without write/delete sharing,
validates it against the SHA256 embedded only in the Helper, and keeps that handle open through process creation.
`/ping` only compares the requested `coreSha256` with the Helper's embedded value and checks the fixed Core path exists;
it never hashes the Core. `services/helper/names.txt` holds the protocol version, its header, the service's names
and where the Core listens, and both build scripts read it. The session ID doubles as the Core's IPC token, so an older
Helper must be reinstalled.
Session ownership uses 32-character lowercase-hex IDs:

- `GET /ping?coreSha256=...` returns the current Helper executable path with `x-flclash-helper-protocol` when the
  requested SHA matches.
- `POST /start` rejects unknown JSON fields and validates `{address, sessionId}` and, on Linux, the socket owner, which
  leaves a running Core alone. Each independent launch attempt uses a fresh `sessionId`. Under the one manager lock it
  releases any previously managed Core, verifies the Core binary and spawns it. If the Helper cannot confine the new
  Core or hand it its session, that `/start` answers HTTP 500 `internalError`, even when retiring the child fails too. A
  Core whose exit cannot be confirmed stays the managed Core: a later `/start` releases it first and, while its exit
  stays unconfirmed, answers HTTP 500 `coreStopFailed` without verifying or spawning. Once the Core is confined, the
  Helper passes `sessionId` to it as one line on its standard input, then closes it; it is the Core's IPC token and
  appears in no argument list, environment, or log. On Windows, `/start` also sets `CONCORD_HOME_OWNER_SID` in the
  Core's environment to the service's registered owner SID so the elevated Core can verify home-directory ownership.
- `POST /stop` validates `{sessionId}` and only acts on the matching session; another one is HTTP 409 `sessionMismatch`,
  and an empty slot is `notRunning`. When a `/start` fails and may have left a Core, the host sends one best-effort
  `/stop` and reports the failure. The app keeps no record of that session, so only the Helper's slot keeps the next
  launch from running a second Core there. A direct launch made then is not covered by it: a Core the Helper may still
  hold was given no configuration, and exits when the app's listener drops it.
- `GET /logs` exposes the bounded recent Helper/Core stderr buffer with `no-store` caching.

The host reads the Core SHA256 for `/ping` from the bundled `manifest.json`, and checks the Helper path and protocol the
answer names against the current installation (on Windows the copy under Program Files, whose bytes must equal the
packaged Helper's). Every Flutter build mode uses the same protocol and may use TUN.

- The launcher picks the Helper only when `/ping` reports ready; any other readiness (missing manifest, unavailable
  Helper, a Helper built for a different Core) falls back to the direct Core without asking for elevation. A pre-spawn
  `/start` failure, `coreVerificationFailed` or `processLaunchFailed`, also degrades to the direct Core; `/start`
  released the previous Core before verifying, so the direct retry cannot race a Helper-managed one. A mismatched
  Helper is reinstalled through the explicit TUN authorization flow, never at startup.
- TUN is not a required run condition. A direct Core runs unelevated and cannot bring up TUN, so any degrade silently
  drops TUN and keeps the Core running: an unverified Core carries no privilege the direct launch path did not already
  have. Without the bundled manifest no Helper is asked, TUN stays refused and the user is told to reinstall, because
  the installation itself is incomplete.
- The Core must not outlive the Helper. On Linux the systemd unit's cgroup and `Restart=on-failure` cover that. On
  Windows the Helper creates the Core suspended and resumes its main thread only after assigning it to a Job Object
  with `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`. The kernel then kills the Core when the Helper process ends for any reason.
  The `install` subcommand configures SCM failure actions (three restarts, 5 s apart,
  reset after 24 h). Stopping a Core sends SIGTERM first on Linux, because only a shutdown removes the policy routes
  sing-tun installed; the Core runs the same teardown itself when its IPC host disconnects or it receives a termination
  signal. The host's `STOP_WITHIN` must stay above the Helper's graceful-plus-kill budget.
- Never take `MANAGED_CORE` or `LOGS` with `lock().unwrap()`. The Helper is a long-lived service running as SYSTEM, so a
  single panic while a lock is held would poison it and turn every later request into another panic — the service stays
  dead until Windows restarts it. `lock_surviving_poison` recovers the guard through `PoisonError::into_inner` instead.
  `hub.rs` uses it at every lock site, tests included, and two tests in that file pin the behaviour.

`/start` and `/stop` take at most 4096 bytes and need a `Content-Length` (HTTP 413 and 411 otherwise); the host
always sends one. All endpoints reject `Origin` headers and non-local `Host` values, preventing browser requests and DNS
rebinding through an owner-account browser, which would otherwise pass the Windows account check. The accepted
authorities are `127.0.0.1`, `localhost` and the Linux Unix-socket placeholder `FlClashHelperService`. The Helper grants
no CORS access.

Endpoints bind only to `127.0.0.1` on Windows and to `/run/flclash/helper.sock` on Linux, and do not use request-token
authentication. The Windows port is picked by the system, because Hyper-V and WinNAT reserve ranges that can cover any
fixed one, and published as the `Port` DWORD of a volatile `Runtime` key under the service's own registry key, which
only administrators can write; the host reads it per request, and a Helper without it is not ready. Who may call them
is decided per connection, before any request is read: the Linux socket drops a peer whose `SO_PEERCRED` UID is not
the owner's, and the Windows listener (`service/peer.rs`) traces the connection through the TCP table to the process
holding its client end and drops it unless that process runs as the owner SID the service was registered with. The
Windows Core runs as SYSTEM and dials whatever pipe `/start` names, so without that check any local account would host a
SYSTEM Core. What no per-connection check closes is a process that runs as the owner itself, on either platform.
Lifecycle safety also comes from the fixed executable/hash, the strict address namespace
(`\\.\pipe\FlClashCore_<32 hex>` on Windows, `/run/user/<uid>/FlClash/<32 hex>.sock` or `/tmp/FlClash/<32 hex>.sock` on
Linux, the directory owned by the Helper owner and closed to others), the session-scoped stop contract, the host
checking the peer PID on Windows and, on Unix, the Core socket that `services/host/src/access.rs` sets to mode `0600` in
a `0700` directory so only the owning user (and the root-effective Core) can connect, and the transport handshake that a
listener without the token cannot complete. When the Helper service itself shuts down, it marks shutdown monotonically
so no new `/start` can commit, clears any `Verifying` slot, marks any `Spawning` slot cancelled (preserving ownership so
a returning child is bound and retired), and stops any running Core without dropping an unconfirmed child before
unpublishing its Windows runtime port registry entry; under systemd the unit's control group does the same.
