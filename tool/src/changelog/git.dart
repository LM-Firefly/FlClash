import 'dart:io';

import 'package:fl_clash/common/release_version.dart';

import 'models.dart';

const _fieldSeparator = '\u001f';
const _recordSeparator = '\u001e';

class GitException implements Exception {
  GitException(this.message);

  final String message;

  @override
  String toString() => message;
}

class Git {
  Git({this.workingDirectory});

  final String? workingDirectory;

  /// The `vX.Y.Z` tags, newest first; `backup-pre-squash-*` and other
  /// bookkeeping tags are no versions.
  List<ReleaseVersion> stableTags({String revision = 'HEAD'}) => [
    for (final tag in _run(['tag', '--merged', revision]).split('\n'))
      if (tag.startsWith('v'))
        if (ReleaseVersion.tryParse(tag) case final version?
            when version.isPublished && !version.isPrerelease)
          version,
  ]..sort((a, b) => b.compareTo(a));

  bool tagExists(String name) =>
      _run(['tag', '--list', name]).trim().isNotEmpty;

  /// Whether this branch holds [name]; [tagExists] is also true of a tag on
  /// another one, from which no version is derived here.
  bool tagIsReachable(String name, {String revision = 'HEAD'}) =>
      _run(['tag', '--merged', revision, '--list', name]).trim().isNotEmpty;

  String tagDate(String name) =>
      _run(['log', '-1', '--format=%cs', name]).trim();

  String head() => _run(['rev-parse', 'HEAD']).trim();

  List<RawCommit> commits({String? from, required String to}) {
    final range = from == null ? to : '$from..$to';
    final output = _run([
      'log',
      '--no-merges',
      '--format=%H$_fieldSeparator%s$_fieldSeparator%b$_recordSeparator',
      range,
    ]);
    return output
        .split(_recordSeparator)
        .map((record) => record.trim())
        .where((record) => record.isNotEmpty)
        .map((record) {
          final fields = record.split(_fieldSeparator);
          return RawCommit(
            hash: fields[0].trim(),
            subject: fields.length > 1 ? fields[1] : '',
            body: fields.length > 2 ? fields[2] : '',
          );
        })
        .toList();
  }

  String _run(List<String> arguments) {
    final result = Process.runSync(
      'git',
      arguments,
      workingDirectory: workingDirectory,
    );
    if (result.exitCode != 0) {
      throw GitException('git ${arguments.join(' ')} failed: ${result.stderr}');
    }
    return result.stdout as String;
  }
}
