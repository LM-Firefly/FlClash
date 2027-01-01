import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';
import '../helpers/test_profiles.dart';

JsonMap _failure(String key, String message) => {
  'item': key,
  'message': message,
  'data': {'kind': 'unavailable'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestState store;
  late ProviderContainer container;
  final script = Script(
    id: 7,
    label: 'Mine',
    url: 'https://a.test/a.js',
    lastUpdateTime: DateTime(2026),
  );
  final profile = Profile.normal(label: 'Sub', url: 'https://a.test/sub');

  useTemporaryAppPaths();

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  setUp(() async {
    store = await useTestHost();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([profile])),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
  });

  test('an update of everything names what failed', () async {
    await store.putScripts([script]);
    store.run.answers['resources.update_all'] = (_) => [
      _failure(GeoResource.ASN.updatingKey, 'one'),
      _failure(script.updatingKey, 'two'),
      _failure('icon_set_9', 'three'),
    ];

    final failures = await container
        .read(resourcesActionProvider.notifier)
        .updateAll();

    final l10n = currentAppLocalizations;
    expect(
      [for (final failure in failures) (failure.label, failure.message)],
      [
        ('ASN', l10n.networkRequestFailed('one')),
        ('Mine', l10n.networkRequestFailed('two')),
        ('icon_set_9', l10n.networkRequestFailed('three')),
      ],
    );
  });

  test('an update of every subscription tells once what failed', () async {
    store.run.answers['resources.update_profiles'] = (_) => [
      _failure(profile.updatingKey, 'refused'),
    ];
    final logs = <String>[];
    final previous = debugPrint;
    addTearDown(() => debugPrint = previous);
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');

    await container.read(profilesActionProvider.notifier).updateProfiles();

    expect(
      logs.where((line) => line.contains('banner: ')).single,
      allOf(contains('Sub'), contains('refused')),
    );
  });

  test('a change of URL says whether it held, and why it failed', () async {
    final l10n = currentAppLocalizations;
    Future<Object?> answered(String kind, [JsonMap data = const {}]) async {
      store.run.answers['resources.move'] = (params) {
        expect(params['item'], {'kind': 'script', 'id': script.id});
        throw CoreMethodException(
          code: kind,
          message: 'why',
          details: {'kind': kind, ...data},
        );
      };
      try {
        return await container
            .read(scriptsActionProvider.notifier)
            .changeUrl(script, 'https://b.test/b.js');
      } on Exception catch (error) {
        return userFacingErrorMessage(error, l10n);
      }
    }

    expect(await answered('conflict', {'state': 'superseded'}), isFalse);
    expect(await answered('timeout'), l10n.networkTimeoutError);
    expect(await answered('unavailable'), l10n.networkRequestFailed('why'));
    expect(
      await answered('unavailable', {'target': 'core'}),
      l10n.coreUnavailableTip,
    );
    store.run.answers.remove('resources.move');
    final moved = container
        .read(scriptsActionProvider.notifier)
        .changeUrl(script, 'https://b.test/b.js');
    expect(await moved, isTrue);
  });

  test('what the host updates outlives the Core', () async {
    container.listen(updatingKeysProvider, (_, _) {});
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    store.run.showUpdating({script.updatingKey});
    await pumpEventQueue();
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    expect(container.read(updatingKeysProvider), {script.updatingKey});
  });
}
