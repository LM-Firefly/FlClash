@TestOn('!windows')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory home;
  late String repo;
  const kept = {
    'new-file': 'dirty',
    'new-file-below': 'dirty',
    'ignored-file': 'ignored',
    'ignored-file-below': 'ignored',
    'broken': 'unknown',
  };
  const files = [
    'new-file/new',
    'new-file-below/library/new',
    'ignored-file/local',
    'ignored-file-below/library/local',
  ];

  // Nothing of the caller's environment, whose GIT_DIR could name the real
  // repository.
  ProcessResult run(String command, List<String> arguments, {String? at}) =>
      Process.runSync(
        command,
        arguments,
        workingDirectory: at ?? repo,
        includeParentEnvironment: false,
        environment: {
          'PATH': Platform.environment['PATH']!,
          'HOME': home.path,
          'GIT_CONFIG_NOSYSTEM': '1',
        },
      );

  void git(List<String> arguments, {String? at}) {
    final result = run('git', arguments, at: at);
    expect(result.exitCode, 0, reason: '$arguments\n${result.stderr}');
  }

  void create(String path) {
    Directory(path).createSync();
    git(['init', '-q'], at: path);
    File(p.join(path, '.gitignore')).writeAsStringSync('local');
    git(['add', '.'], at: path);
    git(['commit', '-qm', 'init'], at: path);
  }

  String tree(String name) => p.join(home.path, name);

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('flclash-worktrees-');
    addTearDown(() => temp.deleteSync(recursive: true));
    home = Directory(temp.resolveSymbolicLinksSync());
    repo = tree('main');
    File(tree('.gitconfig')).writeAsStringSync('''
[user]
  name = Worktree test
  email = worktree-test@example.com
[status]
  showUntrackedFiles = no
[protocol "file"]
  allow = always
''');
    create(tree('library'));
    create(repo);
    git(['submodule', '--quiet', 'add', tree('library'), 'library']);
    git(['commit', '-qm', 'library']);
    for (final name in ['clean', ...kept.keys]) {
      git(['worktree', 'add', '-q', '--detach', tree(name)]);
      git(['submodule', '--quiet', 'update', '--init'], at: tree(name));
    }
    for (final file in files) {
      File(tree(file)).writeAsStringSync('text');
    }
    File(
      p.join(repo, '.git', 'worktrees', 'broken', 'index'),
    ).writeAsStringSync('no index');
  });

  test('prune removes only what it knows to be clean, unless forced', () {
    final script = p.absolute('tool/worktrees.sh');
    List<String> prune([String? option]) {
      final result = run('bash', [script, 'prune', ?option]);
      final lines = (result.stdout as String).trim().split('\n');
      return [for (final line in lines) line.trim()];
    }

    expect(
      prune(),
      unorderedEquals([
        'removed: ${tree('clean')}',
        for (final MapEntry(key: name, value: state) in kept.entries) ...[
          'keep ($state): ${tree(name)}',
          'git worktree remove --force ${tree(name)}',
        ],
      ]),
    );
    for (final file in files) {
      expect(File(tree(file)).existsSync(), isTrue, reason: file);
    }

    prune('--force');
    for (final name in kept.keys) {
      expect(Directory(tree(name)).existsSync(), isFalse, reason: name);
    }
    expect(Directory(repo).existsSync(), isTrue);
  });
}
