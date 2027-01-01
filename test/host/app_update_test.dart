import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/app_update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sample =
      json.decode(
            File('services/host/tests/wire/app_update.json').readAsStringSync(),
          )
          as JsonMap;

  test('what becomes of an update is read as the host tells it', () {
    final topics = sample['topics']! as JsonMap;
    AppUpdateState state(String name) =>
        appUpdateTopic.decode(topics[name]).state;

    expect(state('idle'), isA<AppUpdateStateIdle>());
    expect(state('checking'), isA<AppUpdateStateChecking>());
    expect(
      state('downloading'),
      isA<AppUpdateStateDownloading>()
          .having((it) => it.tag, 'tag', 'v1.2.3')
          .having((it) => (it.received, it.total), 'progress', (500, 1000)),
    );
    expect(state('ready'), isA<AppUpdateStateReady>());
  });

  test('every answer of the host is known', () {
    final found = (sample['found']! as List).cast<JsonMap>().map(
      UpdateFound.fromJson,
    );
    expect(found, [
      isA<UpdateFoundRelease>().having((it) => (it.tag, it.notes), 'release', (
        'v1.2.3',
        'notes',
      )),
      isA<UpdateFoundNothing>(),
      isA<UpdateFoundDownloaded>(),
    ]);
    expect(
      (sample['installed']! as List).map(UpdateInstall.fromJson),
      unorderedEquals(UpdateInstall.values),
    );
  });

  test('a failure is told in words of the app where it has some', () {
    final l10n = loadAppLocalizations(const Locale('en'));
    String text(Object? reason) {
      final update = appUpdateTopic.decode({
        ...(sample['topics']! as JsonMap)['idle']! as JsonMap,
        'failure': {
          'tag': 'v1.2.3',
          'error': {
            'code': -32000,
            'message': 'why',
            'data': {'kind': 'rejected', 'reason': reason},
          },
        },
      });
      return userFacingErrorMessage(update.failure!.error, l10n);
    }

    // The first opens the release page, with a banner of its own.
    expect((sample['failures']! as List).map(text), [
      'why',
      l10n.updateNotVerified,
      l10n.updateDownloadFailed,
      l10n.updateInstallFailed,
      'why',
    ]);
  });
}
