# Setting Changes

A changed setting takes one of three paths. The path depends on who reads the setting and when it reads it, not on
which page edits it. Choose the path when you add a setting or move one.

| Path    | Who reads the setting               | Listed in              | Acts                       | Effect                                |
|---------|-------------------------------------|------------------------|----------------------------|---------------------------------------|
| Update  | Core, and it can change it in place | `PATCHED`              | the host, as it is saved   | Patches the running config, no reload |
| Apply   | Core, only when it parses a config  | `APPLIED`              | the host, as it is saved   | Makes the profile's config again      |
| Restart | Android service, when it starts     | `recipe/vpn.rs`        | `VpnManager` asks the user | One `restart` command to the service  |

The two lists are in `settings/effects.rs`; the Rust paths here are below `services/host/src/`. Update and apply run on
their own, put off for a moment: `Effects::between` compares what `settings.edit` changed and tells the run
(`Engine::settings_changed`), so no page and no provider asks for either. A restart never runs on its own: rebuilding
the tunnel cuts every connection through it, so `VpnManager` only shows a notifier and the user taps its restart action.
A setting that only Flutter reads takes no path.

## Update

600 ms after the last change `Run` sends one `config.patch` with everything on this path (`Params::patch` in
`engine/params.rs`). The Core writes the fields into the running config and calls the runtime setter for each one, or
rebinds the inbounds. Nothing is re-parsed. With no Core nothing is sent: the next one is first given the whole config.

On desktop, the Core rebuilds the TUN from the patched `tun`. It is patched in only once this run may have a TUN: a
grant the running Core can use is followed by another patch, and any other restarts the Core. On Android, the Core skips
TUN, so a `tun` update reaches the VPN only through a restart.

To move a setting onto this path:

1. Add it to `Params::patch`, and to `ConfigPatchParams` in `concord/crates/proto/src/types/config.rs`, and apply it in
   the Core's `config_patch`.
2. List its path in `PATCHED`. If you skip this, a change of a `patchClashConfig` field makes the config again.
3. Keep writing it in the recipe (`recipe/patch.rs`), so a full apply hands the Core the same value. A general override
   is written there and patched only while picked, so both paths leave an unpicked one to the profile.
   `external-controller` and `secret` are the exception: a hosted Core takes them, with the host credential, only from
   its host and warns about any it finds in a config, so the recipe leaves them out. Every apply carries them as
   `config.apply`'s `host` (`HostSettings`), and an apply that finds nothing changed patches them in
   (`Params::unchanged`).

Prefer update whenever the Core has a setter for the setting, because an apply reloads the whole config.

## Apply

Each change `APPLIED` covers leads to one `apply_later(false)`, which composes the profile's recipe and hands it to
the Core's `config.apply`. A new field of `patchClashConfig` is covered without further work, once the recipe writes
it; a value the recipe takes from another settings object is added to the list. `bypassPrivateRoute` is on this path
on desktop only.

The patch writes `Config.tailscale` as the whole `mesh` section, or removes the section while it is off, whatever the
profile says, so only the app joins a network. A backup carries no auth key. Its inbound ports are not in the profile:
`config.apply` carries them as `tailscaleInbound`, and `Made::beside` holds them so that a change of them alone
is sent. While the user lets tailnet peers reach MCP, its port is among them unless the Core listens there
(`Params::tailscale_inbound`), so any setting that changes the table leads to an apply too. That one does not wait
(`Run::apply_at_once`): the user may close a port and leave the app, which the system then suspends. It also comes
before the patch of the same change, which the Core would refuse for a port the table it has still lists.

`apply_later` waits for the changes to stop for at least 2 s, and no less than the last apply took, up to 10 s
(`APPLY_AFTER` in `run/applying.rs`). The floor takes in a few switches flipped in a row and keeps a change made just
before leaving a page from reloading during the transition; the time of the last apply keeps a run of changes on a large
profile from queuing one reload right behind another. The ceiling is for an apply that waited for a download, which says
little of the next. A setting therefore reaches the Core a little after it is changed, not at once; until then the Core
keeps running what it had.

A page waits for its own close to apply only behind a save or an apply-now button. The list editors
(`EditViewState`: Hosts, bypass domains, route addresses, DNS lists and policies, sniff ports) hand their entries back
through their save button alone, and leaving with unsaved entries asks first.

An apply without `force` sends no config when the Core runs one with the same digest and the same `Made::beside`. A
value that `config.apply` carries beside the profile is not in the digest, so it has to be put in the other
(`engine/compose.rs`).

What a profile is made of besides settings is applied by whoever knows that it is complete:

- What profiles share, which is the global added rules, the app-level rule sets, scripts and MITM modules, is compared
  around each command of the state (`engine/shared.rs`), so no writer has to remember the apply. It follows only when the
  current profile uses what changed. A rule set that differs by its file alone is only reloaded.
- What one profile has of its own is applied once its editor is left, or each edit would make the config again: the
  profile's edit form calls `autoApplyProfile` as it closes. The custom profile editor, the extension page and the
  dashboard's profile detail share `ApplyScope`, and the host knows what they edit (`Setup::own`): it tells in
  `unapplied` of the topic `run` whether some of it is not applied yet, and `run.apply_own`, asked for as one of them
  closes, the current profile's or not, applies what that gives of the current one unless a config was made of it already.
  Another input a profile's own editor writes belongs in what that gives. `ApplyScope` also gives the apply-now button,
  while a Core is connected and the profile is the current one; it is gray while nothing is unapplied.
- A profile switch applies at once, and a restore as soon as `apply_later` does, forced so that its picks reach the Core.
  A downloaded file is applied when the current profile uses it.
- A start applies again only when the Core was left without the user's config.

## Restart

`VpnService.openTunnel` builds the tunnel once from `VpnOptions` and never reads them again.
`AndroidServiceSystem.binding` uses `enable` to choose between `VpnService` and `ProxyService`.

The host makes the options the service would start with now, from the settings and the MITM modules in force
(`recipe/vpn.rs`), and shows them in the topic `vpn_options`, which `vpnOptionsStateProvider` follows. They are null until
the first are made: a module is read by a Core, and so is the config whose fake-ip ranges stay in the VPN. On Android
each set-up makes them anew and gives them to the service in the topic `ground`. The extension of iOS and HarmonyOS gets
them from `run.compose` along with its config, with every edit so far.

On Android the host compares what the service was given with what it would be given now, and shows a difference as
`stale` in the topic `run`. `VpnManager` offers a restart then, which is `run.renew`. For the extensions `VpnManager`
compares by itself.

`effective` in `recipe/vpn.rs` leaves out every field the service does not read under the options it holds, such as the
access list's sort and filter, so changing one does not ask for a restart.

To add a VPN option:

1. Add it to `recipe/vpn.rs` and to Dart and Kotlin `VpnOptions`, or to `tunnel` in `recipe/vpn.rs` and both
   `TunnelNetwork`s when it is part of the interface.
2. If the service reads it only under a condition, put that condition in `effective`, which mirrors
   `ServiceGround` and `VpnService.openTunnel`.

The notice stays off while nothing runs, during on-demand suspension, in a Developer build, and on desktop, where
`VpnManager` is not mounted.

## One Setting, Several Paths

A single setting can take more than one path:

- `mixedPort`: update moves the Core's listener. The VPN system proxy has an address of its own, so no restart follows.
- TUN switch and stack: update rebuilds the desktop TUN. On Android the update reaches no TUN, and the restart notice
  carries the stack.
- MTU, congestion control and routes: Android's rows take the restart path; on desktop they are TUN overrides, applied
  with the profile.
- `bypassPrivateRoute`: apply on desktop, restart on Android.
- Local authentication: update applies it to the inbounds. It also switches the VPN system proxy, which needs a
  restart.

## Choosing The Path

For a new or moved setting, answer each question. More than one answer can be yes.

1. Does the Android service read it when it starts? Then it belongs in `VpnOptions` and takes the restart path.
2. Does the Core read it, and can it change it in place? Then it belongs in `Params::patch` and `PATCHED`, and takes the
   update path.
3. Does the Core read it only when it parses a config? Then write it into the generated config, and it takes the
   apply path.
4. Does only Flutter read it? Then it takes no path.

Tests that hold these rules:

- `services/host/src/tests/settings.rs` and `services/host/src/engine/tests/` (which change patches, which applies).
- `services/host/src/tests/store.rs` (settings saved by older versions).
- `test/views/general_config_test.dart` (removing an override resets its value).
- `test/manager/vpn_manager_test.dart` (the restart notice).
