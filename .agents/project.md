# Project Context

FlClash is a multi-platform proxy client built with Flutter around Concord, a Rust core in `concord/` that reads
Clash configuration. It supports Android, Windows, macOS, and Linux, drawing its own components in `plugins/prism_ui`: a Material You color scheme with Apple's Human Interface interaction conventions.

## Branches

`main` is the published line. `pre` publishes prereleases: it fast-forwards to `main`, is pushed, and the prerelease
is tagged on it. A stable release commits on `main`.

## Version Notes

- Flutter stays on the 3.50.x line. Release CI pins 3.50.3 or later, which `test/tool/flutter_pin_test.dart` guards;
  its failure message names the SDK bugs below that version. Local SDKs for debug builds and tests may sit on any 3.50
  patch: `pubspec.yaml` requires Flutter 3.50.0, because the app imports `ScrollCacheExtent` through
  `package:flutter/widgets.dart`, which re-exports it only from 3.50.
- Before moving the pin, walk `flutter-upgrade.md`: it lists the workarounds tied to
  the current SDK, such as Impeller disabled on the Intel macOS release build.
- The Dart SDK lower bound in `pubspec.yaml` sets the package language
  version. `flutter analyze` excludes `lib/**/generated/**`, so a raise is
  proven by `flutter test`, which parses the generated code, not by analyze.
  The root package stays at 3.10 while the SDK is 3.14: at 3.13 and above
  `dart format` rewrites about 190 files and `final` parameters stop compiling,
  and APIs marked `@Since("3.14")`, such as `rangeEquals` on typed data, fail
  analysis with `sdk_version_since` until the bound moves.

## Build Dependencies

Builds need Flutter and `cargo` with the toolchain pinned in `concord/rust-toolchain.toml`, and for the Core's C
libraries, on every platform:

- CMake, which builds BoringSSL.
- A C and C++ compiler: Xcode's, GCC or Clang on Linux, the MSVC build tools on Windows, and the NDK's clang for Android.
- A libclang of the host's (Xcode's, or LLVM's on Linux and Windows), with which bindgen reads BoringSSL's headers and,
  in a build for Android, the script engine's, for the Core and for the bridge.

The `rust-version` field in `services/helper/Cargo.toml` requires Rust 1.100 or later for Helper builds on all platforms.
The Windows Helper uses `ChildExt::main_thread_handle`, which became stable in Rust 1.100.

### System Packages

Linux:

```bash
sudo apt-get install build-essential cmake libclang-dev ninja-build libgtk-3-dev
```

Windows:

- Visual Studio's C++ build tools with CMake, and LLVM, whose `bin` goes into `LIBCLANG_PATH`.
- For BoringSSL's assembly, NASM on x64 (CI installs it with `choco install nasm`), and LLVM's `clang-cl` and Ninja on
  Arm64.
- Inno Setup.

macOS:

```bash
npm install -g appdmg@0.6.6
```

## Vendored Code

- `lib/common/yaml_writer.dart` quotes every key that the Core's YAML parser would otherwise read as a parse error or
  a non-string, such as `!a`, `'a` or `0x1F`. A merge key `<<` stays plain on purpose, because `package:yaml` keeps it
  as an ordinary key and the Core applies the merge.
- `plugins/code_forge` and the `editor/` module of `plugins/bridge` are upstream code_forge trimmed to what FlClash
  uses: `plugins/code_forge/README.md` records what was kept and removed, and upstream's MIT notice stays in
  `plugins/code_forge/LICENSE`.

## Dependency Ceilings

`intl` is intentionally unbounded (`any`), which is not a bound this repository
sets.

`flutter_riverpod` 3.5 depends on `material_ui`, which brings it and
`cupertino_ui` into the lock file. Nothing imports them, which
`test/lint/design_package_test.dart` checks, and gen-l10n picks a design package
only from the dependencies `pubspec.yaml` names, so `lib/l10n/l10n.dart` keeps
`flutter_localizations`.

The rest trail their latest releases only because the lock file was not
refreshed, except for these:

- `freezed` 4.0.3 and `build_runner` 2.17 need `analyzer` 14, which the
  `analyzer: ^13.3.0` dev dependency keeps out; they move with that constraint.
- `test` 1.33.0 needs `test_api` 0.7.15, and `flutter_test` on Flutter 3.50 pins
  0.7.14. It moves with the SDK.

When an upgrade fails version solving, record the blocker here with
what has to change upstream before the pin can move, so the next
`flutter pub outdated` run does not rediscover it.
