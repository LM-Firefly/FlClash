import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/release_asset.dart';
import 'package:fl_clash/common/release_version.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the host's updater is held to as well.
void main() {
  final shared =
      json.decode(
            File('services/host/tests/release_assets.json').readAsStringSync(),
          )
          as Map<String, Object?>;
  List<String> tags(String name) => (shared[name]! as List).cast();

  const arches = {
    'arm': ReleaseArch.armv7,
    'aarch64': ReleaseArch.arm64,
    'x86_64': ReleaseArch.amd64,
  };

  test('the files are packaged under the names the host asks for', () {
    for (final files in (shared['files']! as List).cast<Map>()) {
      final version = releaseVersionOfTag(files['tag'] as String);
      expect(releaseChecksumsName(version), files['sums']);
      for (final asset in (files['assets'] as List).cast<List>()) {
        final [os, arch, name] = asset.cast<String>();
        final (form, extension) = switch (os) {
          'android' => (null, 'apk'),
          'windows' => (ReleaseForm.setup, 'exe'),
          _ => (null, 'dmg'),
        };
        final packaged = releaseAssetName(
          version: version,
          os: ReleaseOs.values.byName(os),
          arch: arches[arch]!,
          form: form,
          extension: extension,
        );
        expect(packaged, name);
      }
    }
    for (final tag in tags('unnamed')) {
      expect(
        () => releaseChecksumsName(releaseVersionOfTag(tag)),
        throwsArgumentError,
        reason: tag,
      );
    }
  });

  test('versions are ordered as the host orders them', () {
    ReleaseVersion parsed(String tag) => ReleaseVersion.tryParse(tag)!;
    final ascending = tags('ascending').map(parsed).toList();
    for (final (at, version) in ascending.indexed) {
      for (final (other, than) in ascending.indexed) {
        expect(version.compareTo(than).sign, (at - other).sign);
      }
    }
    expect(tags('published').map((tag) => parsed(tag).isPublished), [
      for (final _ in tags('published')) isTrue,
    ]);
    expect(tags('unpublished').map((tag) => parsed(tag).isPublished), [
      for (final _ in tags('unpublished')) isFalse,
    ]);
    expect(tags('unparsed').map(ReleaseVersion.tryParse), everyElement(isNull));
  });
}
