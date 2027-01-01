---
name: test-scope
description: Use when about to run `flutter test`, `dart run tool/test.dart`, `cargo test`, the Concord gate, Gradle unit tests or `tool/check_plugins.sh`; when deciding which checks a change needs, including changes under `concord/`, `android/`, `plugins/`, `services/helper`, `tool/` or `.github/`; when finishing a change or reporting it done; or when a run lists files that failed in a shared isolate.
---

# Test Scope

Size every check to the change. The commands live in `.agents/commands.md` (Testing, Native Component Verification,
Verify) and `make help`; this skill decides which of them a change runs, and where.

## When

- While editing, run the static checks: `flutter analyze` for Dart, and `cargo fmt --check`, `cargo check` and clippy
  for the Rust crates you changed. Run one or two related tests where reading the code cannot settle a question.
- When the change is finished, write its tests and run the checks below once, on the final commit. After a repair, rerun
  only what it affects.
- A database schema change, a migration, or any other change that rewrites data a user already has is tested as it is
  written.

## What a Change Runs

| Change under | Checks | Where |
|---|---|---|
| `lib/`, `test/`, `arb/`, `assets/` | Which Tests below, `flutter analyze`; `make rust-check` for a file one of our crates builds in, as `services/host` does `arb/`, the tray icons and samples in `test/fixtures/` | host |
| `plugins/prism_ui`, `plugins/code_forge`, `plugins/dynamic_color`, `plugins/system`, Dart in `plugins/bridge` | `make plugins-check`; the root `test/plugins/` files for the plugin | host |
| `plugins/setup` | `dart analyze` and `dart test` in `plugins/setup/setup_hooks` | host |
| `plugins/bridge/rust` | `make rust-check`; the root tests that load the library, such as `test/plugins/code_forge/` and those that open a host with `test/helpers/host.dart` | host; CI for `cfg(target_os = "linux")` |
| `services/helper` | `make rust-check` | host; CI for `--features windows-service` |
| `services/host` | `make rust-check`; for `services/host/tests/`, the root tests that read the sample | host |
| `services/door`, `services/cli` | `make rust-check` | host |
| `services/tunnel` | `make rust-check`; for a change to what it asks or is told, `make ohos-test` and the iOS `RunnerTests` | host; `make ohos` for `cfg(target_env = "ohos")`, an iOS build for `cfg(target_os = "ios")` |
| Concord sources in `concord/` | Concord's own scope, Test Scope in `concord/.agents/commands.md` | host; another platform where Concord's scope says so |
| the `concord` pointer | `make core-gate`; `dart run tool/generate_concord_tiers.dart`, then the root tests that read `concord/`; `make rust-check`, whose crates build on it | host |
| `android/` | compile the touched modules, the JVM unit tests; `make rust-check` for `android/core/jni` | host; a device or emulator for system callbacks such as always-on VPN, revoke, the permission UI, rapid start and stop |
| `ohos/` | `make ohos-test`; `make ohos` compiles it | host |
| `linux/`, `macos/`, `windows/`, `plugins/*/{linux,macos,windows}` | none locally; CI's `desktop` job builds each desktop platform on a branch push | CI |
| `tool/` scripts, `Makefile` | `test/tool/` | host |
| `tool/package.dart` and packaging config | `test/tool/`, a `DRY=1` package target | host; that platform for a real package |
| `tool/hooks/` | `make hooks-test` | host |
| `site/` | `test/tool/site_palette_test.dart`, `test/tool/site_shapes_test.dart` | host |
| `changelog.json`, `CHANGELOG.md` | `make changelog-verify` | host |
| `.github/scripts/`, `.github/ISSUE_TEMPLATE/` | `node --test .github/scripts/` | host |
| `.github/workflows/` | none locally; only a run proves it | CI |

- Gradle, which also builds Concord for Android, a cold `cargo` build, a Concord release build, a desktop debug build
  and the build hook's first Concord build each take long and load the whole machine.
- Report a check you could not run as skipped, with the reason: a missing toolchain (`make doctor` names it), another
  platform, or no device. Never report it as passed.

## Which Tests

The root package's Flutter and Dart tests, sized to the change.

- The tests related to a file are the mirrored path (`lib/a/b.dart` → `test/a/b_test.dart`), test files named for the
  same feature, and tests that import the file directly. For a file that is no Dart source they are the tests that name
  its path, alone or through a helper. `bash tool/check_changed.sh` finds both, and which files our crates build in.
- On the final commit, run the test directories the change touches with `dart run tool/test.dart <dir>...`, adding
  `test/lint` whenever `lib/` changed, since those tests scan all of `lib/`. Name the directories and the test count
  from the run's last line in the report.
- Stay at the directories the change touches plus `test/lint`, even for a change to a shared base, such as
  `pubspec.yaml`, the build hook in `plugins/setup`, regenerated models, `lib/common/`, a barrel file,
  `plugins/prism_ui`, the lint options or `test/helpers/`: CI's `dart` job runs the full suite
  (`dart run tool/test.dart`) on every push.
- A test that only runs on another platform, such as a `cfg(target_os = "linux")` Rust test in `plugins/bridge/rust` or
  a test that needs a display, never runs on the host. CI runs it, or a machine of that platform where One Platform
  below asks for one.
- What a UI test may assert, and the four checks a motion change gets, are under
  [Verification in the `ui-work` skill](../ui-work/SKILL.md#verification).
- A host test never starts the real app or Core and never changes the host's network, proxy or system settings; see
  Running the App Locally and the `@visibleForTesting` seams under Shared Test Isolate in `.agents/rules.md`.

## One Platform

- Compile for the host only. For Rust that only another platform compiles, add `cargo check --target <triple>` for the
  changed crates on the host. Start no virtual machine and build no package to learn that something compiles: CI builds
  Windows, Linux, macOS and Android on a branch push, and a failure is repaired by a further change. No CI job builds
  iOS or HarmonyOS, so check those when their own code changes.
- Exercise a change on one platform, the one it affects most or where it is likeliest to fail. A change to one
  platform's own code uses that platform; code moved unchanged is not tried again.
- Use every affected platform only where a fault is hard for a user to undo: lost data, traffic that bypasses the proxy
  or takes the wrong node, a network left broken after exit, or an install that does not start.
- Name the platforms the change was not tried on in the report.

## Reading a `tool/test.dart` Run

The script imports the test files into 32 entrypoints, and the files of one entrypoint share an isolate. When files
fail there, it prints `N file(s) failed in a shared isolate; running them on their own:` with their paths, then runs
them alone, and that run decides the exit code; the bundle failures printed above that line do not.

- `Every file above passes on its own` and exit 0: the run passed. Each listed file leans on, or is broken by, state
  another file left; name it in the report. If the change touched the file or the global it trips on, fix it as Shared
  Test Isolate in `.agents/rules.md` says.
- The rerun fails: a real failure.
- `The run still fails: other failures came from files that ran on their own, or from no file the report names`: a
  real failure whatever the rerun found. Files with a library-level annotation such as `@TestOn` always run alone.
- Passing your own `--file-reporter` turns the rerun off, so any failure fails the run.

After a rerun, report the first run's count and the rerun's result, not just the last line.

## A Worktree Without the Concord Build

By default the build hook builds Concord for `flutter test`, which needs `cargo` and the toolchain pinned in
`concord/rust-toolchain.toml`. For a Dart-only run in a worktree that cannot build it:

1. Check out the submodules at the commits the tree records (`git submodule status`), or extract them from another
   checkout's submodule with `git -C <checkout>/<submodule> archive <commit> | tar -x -C <submodule>`.
   `flutter pub get` needs `plugins/prism_ui`; every `flutter test` needs the asset
   `concord/assets/ca-certificates.crt` and stops at `No file or variants found for asset` without it; tests under
   `test/core/api/`, `test/models/`, `test/features/` and `test/providers/` read `concord/schema/` and Concord's
   config goldens.
2. Set `CARGO_FLCLASH_SKIP_CORE=1` on the test command. Building in `.agents/commands.md` says what it skips and
   when `CARGO_FLCLASH_SKIP_BRIDGE` may join it.
