import 'dart:io';

import 'package:test/test.dart';

const _privateNames = 'concord/docs/private/public-tree-deny.txt';

/// The check itself, which spells out what it looks for.
const _self = 'test/lint/internal_marks_test.dart';

/// Names an example path uses for a home that is nobody's.
const _nobody = {'a', 'me', 'u', 'user', 'runner'};

const _publicResolvers = {
  '1.1.1.1',
  '1.0.0.1',
  '8.8.8.8',
  '8.8.4.4',
  '9.9.9.9',
  '114.114.114.114',
  '119.29.29.29',
  '223.5.5.5',
  '223.6.6.6',
};

final _word = RegExp(r'[A-Za-z0-9_.\-]+');
final _home = RegExp(r'(?<![\w.])/(?:Users|home)/([\w.\-]+)');
final _dotted = RegExp(r'(?<![A-Za-z0-9.])\d+(?:\.\d+){3}(?!\.?\d)(/?)');
final _date = RegExp(
  r'(?<![A-Za-z0-9])20[23]\d-(?:0[1-9]|1[0-2])-(?:0[1-9]|[12]\d|3[01])(?!\d)',
);
final _hash = RegExp(
  r'(?<![A-Za-z0-9])(?=\d*[a-f])[0-9a-f]{7,40}(?![A-Za-z0-9])',
);

Iterable<String> _words(String line) => _word
    .allMatches(line)
    .map((match) => match[0]!.replaceAll(RegExp(r'^\.+|\.+$'), ''));

/// Names kept out of the tree without being listed in it. One ending in `_` or
/// `-` stands for the words it starts, one ending in `/` for the paths it
/// starts, and any other for itself.
class PrivateNames {
  PrivateNames(String text) {
    for (final line in text.split('\n')) {
      final name = line.split('#').first.trim().split(RegExp(r'\s')).first;
      if (name.isEmpty) continue;
      if (name.endsWith('/')) {
        _paths.add(RegExp('(?<![A-Za-z0-9_/])${RegExp.escape(name)}'));
      } else {
        _names.add(name);
      }
    }
  }

  final _names = <String>{};
  final _paths = <RegExp>[];

  List<String> find(String line) {
    if (_names.isEmpty && _paths.isEmpty) return const [];
    return [
      for (final word in _words(line))
        if (_holds(word)) '`$word` is a private name',
      for (final path in _paths)
        for (final match in path.allMatches(line))
          '`${match[0]}` is a private name',
    ];
  }

  bool _holds(String word) {
    if (_names.contains(word)) {
      return !word.endsWith('_') && !word.endsWith('-');
    }
    for (var i = 1; i < word.length; i++) {
      if ((word[i - 1] == '_' || word[i - 1] == '-') &&
          _names.contains(word.substring(0, i))) {
        return true;
      }
    }
    return false;
  }
}

List<String> homes(String line) => [
  for (final match in _home.allMatches(line))
    if (!_nobody.contains(match[1]))
      '`${match[0]}` is a home directory; use `\$HOME` or a relative path',
];

List<String> publicHosts(String line) => [
  for (final match in _dotted.allMatches(line))
    if (match[1]!.isEmpty)
      if (InternetAddress.tryParse(match[0]!) case final address?
          when !_reserved(address))
        '`${match[0]}` is a public host; use one like 192.0.2.1',
];

bool _reserved(InternetAddress address) {
  final [a, b, c, _] = address.rawAddress;
  return _publicResolvers.contains(address.address) ||
      address.address == '0.0.0.0' ||
      a == 10 ||
      a == 127 ||
      a >= 224 ||
      (a == 172 && b >= 16 && b < 32) ||
      (a == 192 && b == 168) ||
      (a == 169 && b == 254) ||
      (a == 100 && b >= 64 && b < 128) ||
      (a == 198 && (b == 18 || b == 19)) ||
      (a == 192 && b == 0 && c == 2) ||
      (a == 198 && b == 51 && c == 100) ||
      (a == 203 && b == 0 && c == 113);
}

List<String> history(String line, Set<String> commits) => [
  for (final match in _date.allMatches(line))
    '`${match[0]}` dates history; state the rule as it stands',
  for (final match in _hash.allMatches(line))
    if (commits.contains(match[0]))
      '`${match[0]}` is a commit of this repository; state what it changed',
  if (line.contains('docs/private'))
    '`docs/private` is git-ignored; say here what a reader needs',
];

/// The words of [text] that name a commit of this repository.
Set<String> _commits(Iterable<String> text) {
  final words = {
    for (final doc in text)
      for (final match in _hash.allMatches(doc)) match[0]!,
  };
  return {
    for (final word in words)
      if (Process.runSync('git', [
            'rev-parse',
            '--verify',
            '--quiet',
            '$word^{commit}',
          ]).exitCode ==
          0)
        word,
  };
}

bool _skipped(String path) =>
    path == _self ||
    path.contains('/vendor/') ||
    path.endsWith('.lock') ||
    path.endsWith('.g.dart') ||
    path.endsWith('.freezed.dart') ||
    path.contains('/generated/');

bool _isDoc(String path) =>
    path.endsWith('.md') && !path.endsWith('CHANGELOG.md');

/// Source and test data, whose sample addresses have to look real.
bool _holdsSamples(String path) =>
    path.startsWith('test/') ||
    path.contains('/test/') ||
    path.contains('/tests/') ||
    RegExp(r'\.(?:dart|rs|js|html|svg)$').hasMatch(path);

/// A plain word that drawing code uses for what it draws.
bool _drawn(String path, String problem) =>
    path.startsWith('site/assets/') &&
    RegExp('^`[a-z]+` is a private name').hasMatch(problem);

Map<String, String> _tracked() {
  final listed = Process.runSync('git', ['ls-files', '-z']);
  expect(listed.exitCode, 0, reason: '${listed.stderr}');
  final files = <String, String>{};
  for (final path in (listed.stdout as String).split('\x00')) {
    if (path.isEmpty || _skipped(path) || !File(path).existsSync()) continue;
    try {
      files[path] = File(path).readAsStringSync();
    } on FileSystemException {
      continue;
    }
  }
  return files;
}

void main() {
  test('reports a private name without saying where it is listed', () {
    final names = PrivateNames(
      '# fake\nzzq_ a run\nzzqres/ a directory\nZzqboss\nzzq-ledger.md\n',
    );
    for (final line in [
      '`zzq_land_2`',
      'read `zzqres/x`',
      'the Zzqboss approves',
      'the `zzq-ledger.md` entry',
    ]) {
      final found = names.find(line);
      expect(found, hasLength(1), reason: line);
      expect(found.single, endsWith('is a private name'), reason: line);
    }
    for (final line in ['`zzq_` alone', 'a/zzqres/x', 'Zzqbosses', 'zzqx_a']) {
      expect(names.find(line), isEmpty, reason: line);
    }
    expect(PrivateNames('').find('zzq_land_2'), isEmpty);
  });

  test('reports a home directory unless it is an example', () {
    expect(homes('cd /Users/someone/x'), hasLength(1));
    expect(homes('cd /home/someone'), hasLength(1));
    expect(homes(r'cd $HOME/x; /home/user/x; ../../home/accepted'), isEmpty);
  });

  test('reports a public host unless it is reserved or a resolver', () {
    expect(publicHosts('server: 45.77.10.3'), hasLength(1));
    for (final line in [
      'server: 192.0.2.1, 198.51.100.7, 203.0.113.9',
      'nameserver: [223.5.5.5, 8.8.8.8]',
      'route: 128.0.0.0/1, 198.18.0.1/16',
      '10.0.0.2 127.0.0.1 100.64.0.1 0.0.0.0 172.16.0.1 192.168.1.1',
      'build 10.0.26300.9818, v1.19.33.1, 1.2.3.4.5',
    ]) {
      expect(publicHosts(line), isEmpty, reason: line);
    }
  });

  test('reports history in a doc', () {
    final head = Process.runSync('git', ['rev-parse', 'HEAD']);
    final commit = (head.stdout as String).trim();
    final commits = _commits(['made in $commit, sing-box 0123456789a']);
    expect(commits, {commit});
    expect(history('made in `$commit`', commits), hasLength(1));
    expect(history('decided 2026-11-10', const {}), hasLength(1));
    expect(history('see docs/private/x', const {}), hasLength(1));
    expect(
      history('v0.9.7-0.20261023115510, 1900-01-01, `0123456789a`', commits),
      isEmpty,
    );
  });

  test('the published files hold nothing private', () {
    final list = File(_privateNames);
    final names = PrivateNames(
      list.existsSync() ? list.readAsStringSync() : '',
    );
    final files = _tracked();
    final commits = _commits([
      for (final MapEntry(key: path, value: text) in files.entries)
        if (_isDoc(path)) text,
    ]);
    final problems = <String>[];
    for (final MapEntry(key: path, value: text) in files.entries) {
      final doc = _isDoc(path);
      final samples = _holdsSamples(path);
      final lines = text.split('\n');
      for (var i = 0; i < lines.length; i++) {
        for (final problem in [
          for (final name in names.find(lines[i]))
            if (!_drawn(path, name)) name,
          ...homes(lines[i]),
          if (!samples) ...publicHosts(lines[i]),
          if (doc) ...history(lines[i], commits),
        ]) {
          problems.add('$path:${i + 1}: $problem');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
