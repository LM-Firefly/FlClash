import 'dart:io';

import 'package:test/test.dart';

import 'sources.dart';

/// A second copy of SQLite in the process drops the locks the first one holds
/// as soon as it closes the file.
const _openers = {
  r'package:drift|package:sqlite3|package:sqflite': <String>{},
  r"usage\.sqlite'": <String>{},
  // Portable mode only stats these names to see whether local data exists.
  r"database\.sqlite'": {
    'lib/common/constant.dart',
    'lib/common/portable.dart',
  },
  'SharedPreferences|package:shared_preferences': {
    'lib/common/preferences.dart',
  },
  "'(clash_config|host_credential|upgradeVersion)'": {
    'lib/common/preferences.dart',
  },
  r'shared_preferences\.json': {'lib/common/portable.dart'},
  // Another writer of the system's proxy is not ordered against an exit.
  r'org\.gnome\.system\.proxy|kioslaverc|InternetSetOption|'
          r'[sS](tart|top)SystemProxy\b|'
          r'-set(web|secureweb|socksfirewall|autoproxy|proxybypass)':
      <String>{},
  // The host draws the tray, registers the hotkeys and queues the delay tests.
  r"'delay\.test'|package:bridge/(tray|hotkey|autostart)|"
          r'package:(launch_at_startup|hotkey_manager|tray_manager)/':
      <String>{},
};

final _writes = RegExp(
  r'(?<!dialogs)\.(safeWrite\w*|writeAs\w+|openWrite|copy|copySync|rename\w*|'
  r'safeDelete|delete|deleteSync|createSync|create)\(',
);
final _ownedFiles = RegExp(
  r'\b(getProfilePath|getScriptPath|mitmModulesDirPath|getProviderCachePath)\b'
  r'|\b(profile|script|module|provider)\.(file|path)\b',
);
final _assigned = RegExp(r'\bfinal (\w+) = ');

void main() {
  final sources = {
    for (final entity in sourceEntities())
      if (entity is File &&
          entity.path.endsWith('.dart') &&
          !entity.path.contains('/generated/'))
        entity.path: entity.readAsStringSync(),
  };

  for (final MapEntry(key: pattern, value: allowed) in _openers.entries) {
    test('only the host reaches the database and the settings: $pattern', () {
      final users = {
        for (final MapEntry(key: path, value: text) in sources.entries)
          if (RegExp(pattern, multiLine: true).hasMatch(text)) path,
      };
      expect(users, allowed);
    });
  }

  test('only the host and the Core write a file a row or a config names', () {
    bool writes(String text) {
      final statements = text.split(';');
      final names = {
        for (final statement in statements)
          if (_ownedFiles.hasMatch(statement))
            ?_assigned.firstMatch(statement)?.group(1),
      };
      final named = RegExp('\\b(${names.join('|')})\\b');
      return statements.any(
        (statement) =>
            _writes.hasMatch(statement) &&
            (_ownedFiles.hasMatch(statement) ||
                names.isNotEmpty && named.hasMatch(statement)),
      );
    }

    final writers = {
      for (final MapEntry(key: path, value: text) in sources.entries)
        if (writes(text)) path,
    };
    expect(writers, isEmpty);
  });

  test('Android reads no setting itself and hands over what the app does', () {
    final read = File(
      'android/app/src/main/kotlin/com/follow/clash/Ext.kt',
    ).readAsStringSync();
    final keys = RegExp(r'getString\("flutter\.(\w+)"').allMatches(read);
    expect({for (final key in keys) key[1]}, {'sharedState'});
    final hosted = [
      for (final (path, list) in const [
        (
          'android/app/src/main/kotlin/com/follow/clash/HostLink.kt',
          r'HOSTED = listOf\(([^)]*)\)',
        ),
        ('lib/common/preferences.dart', r'_hostedKeys = \[([^\]]*)\]'),
      ])
        RegExp(r'\w+')
            .allMatches(
              RegExp(list).firstMatch(File(path).readAsStringSync())![1]!,
            )
            .map((key) => key[0])
            .toSet(),
    ];
    expect(hosted.first, hosted.last);
    expect(hosted.first, contains('host_credential'));
  });
}
