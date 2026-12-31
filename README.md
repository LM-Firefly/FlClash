<div align="center">

<img src="assets/images/icon.png" alt="FlClash" width="88">

# FlClash

A multi-platform proxy client based on the Concord core. Simple to use, open source and ad-free.

**English** · [简体中文](README_zh_CN.md)

[![Release](https://img.shields.io/github/v/release/concord-net/FlClash?style=flat-square&label=release)](https://github.com/concord-net/FlClash/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/concord-net/FlClash/total?style=flat-square&logo=github)](https://github.com/concord-net/FlClash/releases)
[![License](https://img.shields.io/github/license/concord-net/FlClash?style=flat-square)](LICENSE)
[![Telegram](https://img.shields.io/badge/Telegram-channel-26A5E4?style=flat-square&logo=telegram&logoColor=white)](https://t.me/FlClash)

[Website](https://concord-net.github.io/FlClash) · [Download](#download) · [Changelog](CHANGELOG.md) · [Build from source](#build-from-source)

</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="snapshots/preview-dark.png">
    <img alt="FlClash dashboard on a MacBook and a phone" src="snapshots/preview.png" width="92%">
  </picture>
</p>

## Features

- **One app for Android, Windows, macOS and Linux**, with x64 and ARM64 builds on the desktop.
- **Concord core** with rule routing, proxy groups, latency tests, system proxy and TUN mode.
- **Profiles** from a subscription link or a file, with a built-in editor, override scripts, and custom rules,
  proxies and proxy groups. A custom profile does not support `extended-matching`, nor `requires-resolve` on a `SCRIPT`
  rule: importing a file with either tells you which rule it is. A profile used as it is keeps both.
- **Live views** of connections, requests, DNS queries and logs.
- **Material You design with Apple-style interaction**: dynamic color, light and dark themes, continuous corners,
  sheets that snap between heights, and layouts that adapt from phones to desktops, built on the
  [prism_ui](https://github.com/chen08209/prism_ui) component library.
- **Backup and restore** through WebDAV or a local file.
- **Platform touches**: a Quick Settings tile, per-app proxy and Android TV support on Android; a tray menu and
  global hotkeys on the desktop.
- **Open source and ad-free**, licensed under GPL-3.0.

## Download

Get the latest build from [GitHub Releases](https://github.com/concord-net/FlClash/releases/latest), or open the
[website](https://concord-net.github.io/FlClash#download), which picks the right file for your device.

| Platform | Packages | Notes |
| --- | --- | --- |
| Android | APK for `arm64` (arm64-v8a), `armv7` (armeabi-v7a) and `amd64` (x86_64) | Most phones use `arm64`. Also on the F-Droid repository below. |
| iPhone and iPad, iOS 15 and later | `.ipa` for `arm64`, not signed | Sign it yourself, see below. |
| HarmonyOS 5.0.5 and later | `.hap` for `arm64`, not signed | Sign it yourself, see below. |
| Windows 10 and later | Installer (`.exe`) or portable `.zip`, for x64 and ARM64 | Pick ARM64 on Snapdragon and other ARM laptops. The `.zip` keeps its data in its `portable` folder. |
| macOS 12 and later | DMG for Apple Silicon and Intel | Also on Homebrew. |
| Linux | `.deb`, `.rpm` and AppImage, for x64 and ARM64 | See the tray note below. |

<p>
  <a href="https://chen08209.github.io/FlClash-fdroid-repo/repo?fingerprint=789D6D32668712EF7672F9E58DEEB15FBD6DCEEC5AE7A4371EA72F2AAE8A12FD"><img alt="Get it on F-Droid" src="snapshots/get-it-on-fdroid.svg" height="56"></a>
  <a href="https://github.com/concord-net/FlClash/releases/latest"><img alt="Get it on GitHub" src="snapshots/get-it-on-github.svg" height="56"></a>
</p>

**iPhone and iPad**

The `.ipa` is not signed, so it does not install as it is. Sign the app and its two extensions with your own
provisioning profiles, which need the Network Extensions and App Groups capabilities. That takes a paid Apple Developer
account: Apple [offers no Network Extensions](https://developer.apple.com/support/app-capabilities/) to a free one, so a
copy signed with a free account cannot connect the VPN. Updates are signed and installed the same way.

**HarmonyOS**

The `.hap` is not signed, so it does not install as it is. Sign it with your own certificate and a profile for
`com.follow.clash`, both from AppGallery Connect. If you cannot get a profile for that name,
[build it under your own](.agents/commands.md#harmonyos). Sign updates with the same certificate and profile.

**Homebrew**

```bash
brew tap chen08209/tap
brew install --cask flclash
```

**macOS first launch**

The app is not notarized, so macOS refuses to open it the first time. After dragging it to Applications, run
`xattr -dr com.apple.quarantine /Applications/FlClash*.app`, or choose Open Anyway under System Settings > Privacy &
Security. Later updates install from inside the app.

**Linux tray icon**

The tray icon is a StatusNotifierItem. KDE Plasma, XFCE and most panels show it as is; GNOME needs the
AppIndicator and KStatusNotifierItem Support extension.

**Unattended desktop**

FlClash starts the core only after the disclaimer is accepted. Where nobody can click it, such as a container, set
`FLCLASH_ACCEPT_DISCLAIMER=1` in the app's environment to accept it on first launch.

## Usage

**Import a profile from a link.** Opening a link in this form imports the subscription into FlClash. The `clashmeta://`
and `flclash://` schemes work the same way.

```text
clash://install-config?url=<URL-encoded subscription link>
```

**Install a module from a link.** Opening a link in this form adds a MITM module to FlClash once you confirm it. All
three schemes work, and so does `install-override`, the form Stash uses.

```text
flclash://install-module?url=<URL-encoded module address>
```

**Automate on Android.** Tasker, MacroDroid and similar apps can start, stop or toggle the proxy by starting an
activity with one of these actions:

```text
com.follow.clash.action.START
com.follow.clash.action.STOP
com.follow.clash.action.TOGGLE
```

From a computer, the same works over adb:

```bash
adb shell am start -a com.follow.clash.action.TOGGLE
```

**Ask an AI assistant.** An assistant on the same or another device can look into FlClash and control it over MCP; on an
iPhone and on HarmonyOS it can do less. See [Use FlClash From An AI Assistant](MCP.md).

## Build from source

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50 (release builds use 3.50.3),
[Rust](https://rustup.rs/) installed through rustup, and [CMake](https://cmake.org/download/) for the core's C libraries.
Each platform builds on its own host, except Android, which builds anywhere.

```bash
git clone --recursive https://github.com/concord-net/FlClash.git
cd FlClash
flutter pub get
dart run tool/package.dart android   # or windows, macos, linux
```

Packages land in `dist/`. The Rust core and libraries are compiled as part of the Flutter build.

| Platform | Also needed |
| --- | --- |
| Android | Android SDK with the NDK, and libclang (from Xcode or LLVM). Add `--arch arm64` to build a single ABI. |
| Windows | Visual Studio's C++ build tools, [LLVM](https://releases.llvm.org/), NASM on x64 or Ninja on Arm64, and [Inno Setup](https://jrsoftware.org/isinfo.php) 6 for the installer. |
| macOS | Xcode and Node.js. The script installs `appdmg` through npm. |
| Linux | Debian or Ubuntu with `build-essential` and `libclang-dev`. The script installs the other build packages with apt and downloads `appimagetool`. |

Run `dart run tool/package.dart --help` for the remaining options, such as `--targets` to build only some package formats or `--dry-run` to list the files a run would write.

## Support

Starring the repository is the easiest way to support the project. Questions and announcements go to the
[Telegram channel](https://t.me/FlClash); bugs and feature requests go to
[GitHub Issues](https://github.com/concord-net/FlClash/issues).

<a href="https://star-history.com/#concord-net/FlClash&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=concord-net/FlClash&type=Date&theme=dark">
    <img alt="Star history" src="https://api.star-history.com/svg?repos=concord-net/FlClash&type=Date" width="640">
  </picture>
</a>

## License

FlClash is released under the [GPL-3.0 license](LICENSE).
