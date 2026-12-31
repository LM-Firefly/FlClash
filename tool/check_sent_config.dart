import 'dart:convert';
import 'dart:io';

const _usage = '''
Checks that Concord takes every key FlClash sends it.

usage: dart tool/check_sent_config.dart

Each services/host/tests/sent_config/<os>.yaml, a config the tests of
services/host hold the host to making, goes through `concord -t`, which must
load it with no unknown_key, unsupported_key or not_applied warning.''';

const _fixtures = 'services/host/tests/sent_config';

const _failing = {'unknown_key', 'unsupported_key', 'not_applied'};

Future<void> main(List<String> arguments) async {
  if (arguments.contains('-h') || arguments.contains('--help')) {
    stdout.writeln(_usage);
    return;
  }
  final failures = <String>[];
  final goldens =
      Directory(_fixtures)
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.yaml'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  if (goldens.isEmpty) {
    failures.add('$_fixtures has no goldens');
  }
  for (final golden in goldens) {
    failures.addAll(await _checkProfile(golden));
  }
  if (failures.isNotEmpty) {
    stderr.writeln(failures.join('\n'));
    exitCode = 1;
    return;
  }
  stdout.writeln('ok: ${goldens.length} profiles');
}

Future<List<String>> _checkProfile(File golden) async {
  final os = golden.uri.pathSegments.last.replaceAll('.yaml', '');
  final result = await Process.run('cargo', [
    'run',
    '--quiet',
    '--locked',
    '-p',
    'concord-desktop',
    '--',
    '-t',
    '-c',
    golden.absolute.path,
    if (os == 'android') '--android',
  ], workingDirectory: 'concord');
  final Object? report;
  try {
    report = jsonDecode(result.stdout as String);
  } on FormatException {
    return ['$os: concord -t printed no report\n${result.stderr}'];
  }
  if (report is! Map || result.exitCode != 0) {
    return ['$os: does not load: ${report is Map ? report['error'] : report}'];
  }
  return [
    for (final Map warning in report['warnings'] as List)
      if (_failing.contains(warning['code']))
        '$os: ${warning['code']} ${warning['path']}: ${warning['message']}',
  ];
}
