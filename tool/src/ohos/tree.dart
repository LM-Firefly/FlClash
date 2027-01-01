import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;

import 'signing.dart';

const ohosTreePath = 'build/ohos/tree';

const hapOutputs = '$ohosTreePath/ohos/entry/build/default/outputs/default';

const unsignedHapPath = '$hapOutputs/entry-default-unsigned.hap';

class Patch {
  const Patch(this.file, this.from, this.to, {required this.reason});

  final String file;
  final String from;
  final String to;
  final String reason;

  String apply(String content) {
    if (from.allMatches(content).length != 1) {
      throw OhosBuildException(
        '$file no longer holds what the HarmonyOS build replaces in it. '
        '$reason\n--- expected once:\n$from',
      );
    }
    return content.replaceFirst(from, to);
  }
}

class OhosBuildException implements Exception {
  const OhosBuildException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Only the tests use it, but a debug build runs its hook too, which takes the
/// target for Linux and would fetch a glibc library.
const sqlitePatch = Patch('pubspec.yaml', '\ndependencies:\n', '''

hooks:
  user_defines:
    sqlite3:
      source: system

dependencies:
''', reason: 'The sqlite3 build hook is configured there.');

const _appManifest = 'ohos/AppScope/app.json5';

/// An override given to hvigor misses a generated name, and the HAP then exits.
Patch? bundlePatch(String checkout) {
  final settings = localSettings(checkout);
  if (settings == null) return null;
  final name = settings['bundleName'];
  if (name == null || !RegExp(r'^[\w.]+$').hasMatch(name)) {
    throw const OhosBuildException('$localSettingsFile names no bundleName');
  }
  return Patch(
    _appManifest,
    '"bundleName": "com.follow.clash"',
    '"bundleName": "$name"',
    reason: 'The bundle name is set there.',
  );
}

/// Files already right keep their modification time, for incremental builds.
void syncTree({
  required String checkout,
  required String tree,
  required List<String> files,
  required List<Patch> patches,
}) {
  const overrides = 'pubspec_overrides.yaml';
  if (File(p.join(checkout, overrides)).existsSync()) {
    throw const OhosBuildException(
      '$overrides in the checkout changes what every platform resolves; the '
      'HarmonyOS one belongs in ohos/',
    );
  }
  final sources = {
    for (final file in files)
      // Git lists a file the working tree no longer has until that is staged.
      if (FileSystemEntity.typeSync(p.join(checkout, file), followLinks: false)
          case FileSystemEntityType.file)
        file: p.join(checkout, file),
    overrides: p.join(checkout, 'ohos', overrides),
  };
  final missing = patches.map((patch) => patch.file).toSet()
    ..removeAll(sources.keys);
  if (missing.isNotEmpty) {
    throw OhosBuildException('Not in the checkout: ${missing.join(', ')}');
  }
  final list = File('$tree.files');
  final previous = list.existsSync() ? list.readAsLinesSync() : <String>[];
  for (final stale in previous.toSet().difference(sources.keys.toSet())) {
    final file = File(p.join(tree, stale));
    if (file.existsSync()) file.deleteSync();
  }
  for (final MapEntry(key: name, value: source) in sources.entries) {
    final isWritten = _syncFile(
      File(source),
      File(p.join(tree, name)),
      patches.where((patch) => patch.file == name),
    );
    if (isWritten && name == _appManifest) {
      for (final cache in ['ohos/entry/build', 'ohos/.hvigor']) {
        final directory = Directory(p.join(tree, cache));
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      }
    }
  }
  list.writeAsStringSync(sources.keys.join('\n'));
}

bool _syncFile(File source, File target, Iterable<Patch> patches) {
  final List<int> content;
  if (patches.isEmpty) {
    content = source.readAsBytesSync();
  } else {
    content = utf8.encode(
      patches.fold(
        source.readAsStringSync(),
        (text, patch) => patch.apply(text),
      ),
    );
  }
  if (target.existsSync() &&
      const ListEquality<int>().equals(target.readAsBytesSync(), content)) {
    return false;
  }
  target.parent.createSync(recursive: true);
  source.copySync(target.path);
  if (patches.isNotEmpty) target.writeAsBytesSync(content);
  return true;
}

/// A hook that does not find the HarmonyOS compiler builds for desktop Linux
/// without a word.
String? libraryProblem(String readelf) {
  if (!RegExp(r'Machine:\s+AArch64').hasMatch(readelf)) {
    return 'not an arm64 library';
  }
  final needed = RegExp(
    r'\(NEEDED\).*\[(.+)\]',
  ).allMatches(readelf).map((match) => match[1]!);
  final glibc = needed.where(
    (name) => name.startsWith('libc.so.') || name.startsWith('ld-linux'),
  );
  return glibc.isEmpty ? null : 'needs ${glibc.join(', ')} of desktop Linux';
}

/// The HarmonyOS halves [overrides] name whose Dart side [registrant] does not register: a
/// package of the same name without one leaves every call of that plugin throwing.
List<String> unregistered(String overrides, String registrant) => [
  for (final match in RegExp(
    r'^  (\w+_ohos):',
    multiLine: true,
  ).allMatches(overrides))
    if (!RegExp('\\b${match[1]}\\.\\w+\\.registerWith\\b').hasMatch(registrant))
      match[1]!,
];
