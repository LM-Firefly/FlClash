// tool/package.dart imports this on the plain Dart VM: no Flutter imports.
import 'dart:convert';

const releaseFilePrefix = 'FlClash';

/// The Core executable beside the app, without the platform's extension.
const coreFileName = 'FlClashCore';

enum ReleaseOs { windows, macos, linux, android, ios, ohos }

enum ReleaseArch { amd64, arm64, armv7, universal }

enum ReleaseForm { setup, portable }

/// GitHub rewrites `+` in asset names, so a rebuild tag such as
/// `v0.9.4-pre.1+2` names its files `0.9.4-pre.1.2`.
String releaseVersionOfTag(String tag) {
  final version = tag.startsWith('v') ? tag.substring(1) : tag;
  return version.replaceAll('+', '.');
}

String nightlyReleaseVersion(String base, DateTime commitDate, String commit) {
  if (commit.length < 7) {
    throw ArgumentError.value(commit, 'commit', 'needs at least 7 characters');
  }
  final utc = commitDate.toUtc();
  final day =
      '${utc.year.toString().padLeft(4, '0')}'
      '${utc.month.toString().padLeft(2, '0')}'
      '${utc.day.toString().padLeft(2, '0')}';
  return '$base-nightly.$day.${commit.substring(0, 7)}';
}

final _version = RegExp(r'^\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?$');

String _checkedVersion(String version) {
  if (!_version.hasMatch(version)) {
    throw ArgumentError.value(version, 'version', 'is not a release version');
  }
  return version;
}

String releaseAssetName({
  required String version,
  required ReleaseOs os,
  required ReleaseArch arch,
  ReleaseForm? form,
  required String extension,
}) {
  final parts = [
    releaseFilePrefix,
    _checkedVersion(version),
    os.name,
    arch.name,
    ?form?.name,
  ];
  return '${parts.join('-')}.$extension';
}

String releaseChecksumsName(String version) {
  return '$releaseFilePrefix-${_checkedVersion(version)}-SHA256SUMS';
}

final _checksumLine = RegExp(r'^([0-9a-fA-F]{64}) [ *](.+)$');

String? releaseChecksum(String sums, String name) {
  for (final line in const LineSplitter().convert(sums)) {
    final match = _checksumLine.firstMatch(line.trim());
    if (match != null && match[2] == name) {
      return match[1]!.toLowerCase();
    }
  }
  return null;
}
