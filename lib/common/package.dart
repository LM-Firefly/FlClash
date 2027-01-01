import 'dart:io';

import 'package:package_info_plus/package_info_plus.dart';

import 'constant.dart' as constant;
import 'release_changelog.dart';

extension PackageInfoExtension on PackageInfo {
  String get ua => [
    '${constant.appName}/v$version',
    'clash-verge',
    'Platform/${Platform.operatingSystem}',
  ].join(' ');
}

List<String> parseReleaseBody(String? body) {
  if (body == null) return [];
  final regex = RegExp(r'^[ \t]*-[ \t]+(.*)$', multiLine: true);
  return regex
      .allMatches(scopeReleaseNotes(body))
      .map((match) => match.group(1)?.trim() ?? '')
      .where((item) => item.isNotEmpty)
      .toList();
}

String scopeReleaseNotes(String body) {
  final begin = body.indexOf(releaseBeginMarker);
  if (begin < 0) return body;
  final start = begin + releaseBeginMarker.length;
  final end = body.indexOf(releaseEndMarker, start);
  return end < 0 ? body.substring(start) : body.substring(start, end);
}
