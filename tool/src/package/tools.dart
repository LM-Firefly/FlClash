import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/release_asset.dart';
import 'package:path/path.dart' as p;

import 'steps.dart';

Future<bool> _hasCommand(String command) async {
  final result = Platform.isWindows
      ? await Process.run('where', [command])
      : await Process.run('sh', ['-c', 'command -v "\$1"', 'sh', command]);
  return result.exitCode == 0;
}

const _source = 'tool/src/package/tools.dart';

const _appImageReleases = 'https://github.com/AppImage';

/// The release of appimagetool, and of the runtime it puts in front of an
/// AppImage, which it would otherwise download unchecked.
const _appImageFiles = {
  'aarch64': {
    'appimagetool': (
      'appimagetool/releases/download/1.9.1/appimagetool-aarch64.AppImage',
      'f0837e7448a0c1e4e650a93bb3e85802546e60654ef287576f46c71c126a9158',
    ),
    'runtime': (
      'type2-runtime/releases/download/20251108/runtime-aarch64',
      '00cbdfcf917cc6c0ff6d3347d59e0ca1f7f45a6df1a428a0d6d8a78664d87444',
    ),
  },
  'x86_64': {
    'appimagetool': (
      'appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage',
      'ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0',
    ),
    'runtime': (
      'type2-runtime/releases/download/20251108/runtime-x86_64',
      '2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d',
    ),
  },
};

String appImageToolArch(ReleaseArch arch) {
  return arch == ReleaseArch.arm64 ? 'aarch64' : 'x86_64';
}

String appImageFile(String root, String name) =>
    p.join(root, '.dart_tool', 'appimage', name);

/// Installs the native packaging tools a host is missing; CI runners start
/// without them.
Future<void> ensurePackagingTools(
  String root,
  ReleaseOs os,
  ReleaseArch arch,
) async {
  switch (os) {
    case ReleaseOs.macos:
      if (await _hasCommand('appdmg')) return;
      await const Command('npm', ['install', '-g', 'appdmg@0.6.6']).run();
    case ReleaseOs.linux:
      await _ensureLinuxTools(root, arch);
    case ReleaseOs.windows ||
        ReleaseOs.android ||
        ReleaseOs.ios ||
        ReleaseOs.ohos:
      return;
  }
}

const _linuxPackages = [
  ['ninja-build', 'libgtk-3-dev'],
  ['rpm', 'patchelf'],
];

Future<bool> _isDebianPackageInstalled(String package) async {
  final result = await Process.run('dpkg', ['-s', package]);
  return result.exitCode == 0 &&
      (result.stdout as String).contains('Status: install ok installed');
}

Future<void> _ensureLinuxTools(String root, ReleaseArch arch) async {
  final missing = <List<String>>[];
  for (final group in _linuxPackages) {
    final absent = [
      for (final package in group)
        if (!await _isDebianPackageInstalled(package)) package,
    ];
    if (absent.isNotEmpty) missing.add(absent);
  }
  if (missing.isNotEmpty) {
    await _sudo(['apt-get', 'update', '-y'], mayFail: true);
    for (final group in missing) {
      await _sudo(['apt-get', 'install', '-y', ...group], mayFail: true);
      for (final package in group) {
        if (!await _isDebianPackageInstalled(package)) {
          throw PackageError('apt-get could not install $package');
        }
      }
    }
  }
  for (final MapEntry(key: name, value: (url, hash))
      in _appImageFiles[appImageToolArch(arch)]!.entries) {
    final file = File(appImageFile(root, name));
    if (_sha256(file) != hash) {
      file.parent.createSync(recursive: true);
      await Command('wget', ['-O', file.path, '$_appImageReleases/$url']).run();
      if (_sha256(file) != hash) {
        throw PackageError(
          '$url has the sha256 ${_sha256(file)}, not the one in $_source; '
          'check why it changed before changing it there',
        );
      }
    }
    await Command('chmod', ['755', file.path]).run();
  }
}

String? _sha256(File file) => file.existsSync()
    ? sha256.convert(file.readAsBytesSync()).toString()
    : null;

Future<void> _sudo(List<String> command, {bool mayFail = false}) async {
  final full = [
    'env',
    'DEBIAN_FRONTEND=noninteractive',
    'NEEDRESTART_MODE=a',
    ...command,
  ];
  stdout.writeln('\$ sudo ${full.join(' ')}');
  final process = await Process.start('sudo', full);
  await Future.wait([
    process.stdout.transform(utf8.decoder).forEach(stdout.write),
    process.stderr.transform(utf8.decoder).forEach(stderr.write),
  ]);
  final code = await process.exitCode;
  if (code != 0 && !mayFail) {
    throw PackageError('sudo ${command.join(' ')} exited with $code');
  }
}
