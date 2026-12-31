---
name: core-platform
description: Use when changing FlClash Core integration, lifecycle/process ownership, Core event delivery, Android services, desktop IPC, platform managers, build hooks, system proxy, tray, VPN/TUN, or the Windows or Linux Helper.
---

# Core And Platform

## When To Use

Use this for changes touching `lib/core/`, `lib/manager/`, `concord/`, `services/helper/`, Android app/service modules,
build hooks, system proxy, tray, VPN, TUN, or platform-specific desktop/mobile behavior.

## Read First

- `.agents/ownership.md`: which layer a decision, a stored value or a call belongs to. Settle that before the design.
- `.agents/rules.md`: Core API Safety and Lifecycle Rules are binding. They carry the desktop IPC and token rules,
  the Android frame channel, `BootGuard`, tray and SSID rules and every lifecycle invariant.
- `.agents/setting-changes.md`: a setting the Core or the Android VPN reads is patched live, re-applied with the
  profile, or left to a restart the user confirms; it says which, and what adding a setting to each path takes.
- `concord/AGENTS.md` and `concord/.agents/`: for a change inside `concord/`, Concord's own layering, fix rules,
  performance gate and known gaps. This skill covers only the integration side.
- `.agents/architecture.md`: Core Integration, Lifecycle Ownership And Convergence, Core Protocol And Event Delivery,
  Developer Build, Build System, and Rust Helper Service describe the current mechanisms, including the Helper protocol,
  the applied/coalesced/superseded outcomes, and the leftover lease.

## Owners

Every behavior here has one authoritative owner, and a change lands there:

- Shared facade/protocol: `lib/core/controller.dart`, `lib/core/backend.dart`, `lib/host/hosted_core.dart`, and `lib/core/api/`
  (`CoreApi`, `RpcClient`, DTOs).
- The session with the Core, and what it runs: `services/host/src/{relay.rs,run,engine}`; Dart asks with `run.*`
  commands (`lib/host/run.dart`) and reads `runStateProvider`.
- Android Core connection: `lib/host/here.dart`, `lib/host/service.dart`, and Android `ServicePlugin`.
- Android start/stop: `run/listening.rs`, `engine/ground.rs`, and its steps in `services/tunnel/src/ground.rs`;
  `ServiceState` asks, `ServiceGround` carries each step out.
- Desktop lifecycle and process ownership: `services/host/src/desktop/lifecycle.rs`; the token handshake that precedes
  `core.hello` is `desktop/session.rs` (host) and `concord_ipc::initiate` (Core), keyed by the launch's token, which
  reaches the Core on its standard input only.
- Desktop launch ownership: `desktop/launch.rs` there; Windows and Linux Helper HTTP contract: `desktop/helper.rs` and
  `services/helper/`; the user's leave for a TUN: `desktop/authorization.rs`.
- Flutter orchestration: `lib/providers/actions/setup.dart` and `system.dart`; UI/event observation:
  `lib/manager/`. Application exit: `handleExit` in the latter, timed by `services/host/src/exit.rs`.

An owner has more entry paths than the UI: Quick Settings, notifications, exit, recovery, Always-on VPN
(`VPN_START_REQUESTED`) and revoke (`VPN_REVOKED`). Service creation or destruction is never read as intent.

## Config Keys Sent To The Core

The wire key is the contract; the Dart field and the Rust field are not. When a change adds, drops, gates or renames
a key in the recipe's patch (`services/host/src/recipe/patch.rs`) or in `Params::patch` (`engine/params.rs`):

1. Give the setting a value of its own in `services/host/tests/sent_config/settings.json` if it is new, so every
   platform's golden carries it.
2. Run `UPDATE_STATE_SAMPLES=1 cargo test every_setting` in `services/host`, read the diff of the goldens beside it,
   which are the configs the host makes of those settings and `source/profile.yaml`, and commit both.
3. Run `make core-sent-config`. Each golden must load under `concord -t` with no `unknown_key` or
   `not_applied`; a key the Core cannot honour on some platform is not sent there, or sent as 0, as the recipe's patch
   does with `redir-port` and `tproxy-port`.

Whether the key takes effect is decided by those two checks, as the rule in `.agents/rules.md` says.

## Verification

Focused tests live at the narrowest layer, and the matching commands are in `.agents/commands.md`:

- Desktop lifecycle, launch and handshake, applies and listening: `cargo test` in `services/host/`.
- Cross-language wire contract: `test/core/api/contract_test.dart` against `concord/schema/api.json`, and `cargo test` in `concord/`, scoped by Test Scope in
  `concord/.agents/commands.md`.
- Provider/exit convergence: `test/providers/action_test.dart` and `test/providers/system_action_test.dart`.
- Android Kotlin: compile each touched Gradle module with JDK 17.
- Helper: `cargo fmt --check` and `cargo test`; the `windows-service` feature only builds on Windows.

State host gaps explicitly. Always-on VPN, VPN permission, system revoke, named-pipe peer identity, polkit and systemd
on Linux, and Windows Service Control Manager behavior need their real platform even when portable tests pass.

## Pitfalls

- A `200` from Helper `/stop` means the Core is gone. When termination cannot be confirmed the Helper keeps the child
  and answers `coreStopFailed`, and `/start` reports the same code instead of spawning a replacement. Keep that code
  out of the host's pre-spawn fallback set in `desktop/launch.rs`, or the direct launch races a Core the Helper still
  owns.
- The Helper owns executable integrity: Core SHA256 validation and the protocol stay identical across Flutter build
  modes, so a debug build is not exempt.
- `plugins/setup/` is a build harness, not a Dart API plugin, and its hooks can trigger Rust (cargo) compilation
  indirectly through Flutter platform builds; a missing toolchain fails `flutter test`, not only `flutter build`.
