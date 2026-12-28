import 'dart:io';

import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/database.dart';
import '../helpers/test_profiles.dart';

void main() {
  group('ScriptsAction', () {
    setUp(() async {
      final root = await Directory.systemTemp.createTemp('scripts_action');
      addTearDown(() => root.delete(recursive: true));
      await useAppPaths(root);
      useTestDatabase();
    });

    ProviderContainer scriptsContainer(
      Profile profile,
      _ApplyRecordingSetupAction setupAction,
    ) {
      final container = ProviderContainer(
        overrides: [
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          profilesProvider.overrideWith(() => TestProfiles([profile])),
          setupActionProvider.overrideWith(() => setupAction),
        ],
      );
      addTearDown(container.dispose);
      container.listen(scriptsProvider, (_, _) {});
      return container;
    }

    Script script(int id, {String? url}) => Script(
      id: id,
      label: 'Script $id',
      lastUpdateTime: DateTime(2026),
      url: url,
    );

    test(
      'saving re-applies only a current profile running that script',
      () async {
        final profile = Profile.normal().copyWith(scriptId: 1);
        final setupAction = _ApplyRecordingSetupAction();
        final container = scriptsContainer(profile, setupAction);
        final action = container.read(scriptsActionProvider.notifier);

        await db.database.scriptsDao.setAll([script(2), script(1)]);
        await action.save('Second', 'two', id: 2);
        expect(setupAction.applyCount, 0);

        await action.save('First', 'one', id: 1);
        expect(setupAction.applyCount, 1);
        expect(
          (await db.database.scriptsDao.query().get()).map(
            (item) => item.label,
          ),
          ['First', 'Second'],
        );

        container
            .read(profilesProvider.notifier)
            .put(profile.copyWith(scriptId: null));
        await action.save('First', 'one', id: 1);
        expect(setupAction.applyCount, 1);
      },
    );

    test(
      'deleteScript takes the script off every profile running it',
      () async {
        final current = Profile.normal(label: 'current').copyWith(scriptId: 1);
        final other = Profile.normal(label: 'other').copyWith(scriptId: 1);
        final unrelated = Profile.normal(
          label: 'unrelated',
        ).copyWith(scriptId: 2);
        final setupAction = _ApplyRecordingSetupAction();
        final container = scriptsContainer(current, setupAction);
        container.read(profilesProvider.notifier).put(other);
        container.read(profilesProvider.notifier).put(unrelated);
        final action = container.read(scriptsActionProvider.notifier);
        await db.database.scriptsDao.setAll([script(1), script(2)]);
        final appliesBefore = setupAction.applyCount;

        await action.deleteScript(1);

        expect(await db.database.scriptsDao.ids().get(), [2]);
        expect(
          {
            for (final profile in container.read(profilesProvider))
              profile.label: profile.scriptId,
          },
          {'current': null, 'other': null, 'unrelated': 2},
        );
        expect(setupAction.applyCount, appliesBefore + 1);

        await action.deleteScript(2);
        expect(setupAction.applyCount, appliesBefore + 1);
      },
    );

    test(
      'updateScript releases the updating key when the download fails',
      () async {
        final profile = Profile.normal().copyWith(scriptId: 1);
        final setupAction = _ApplyRecordingSetupAction();
        final container = scriptsContainer(profile, setupAction);
        final remote = script(1, url: 'bad-url');

        await expectLater(
          container.read(scriptsActionProvider.notifier).updateScript(remote),
          throwsA(anything),
        );

        expect(container.read(isUpdatingProvider(remote.updatingKey)), isFalse);
        expect(await db.database.scriptsDao.ids().get(), isEmpty);
        expect(setupAction.applyCount, 0);
      },
    );
  });
}

class _ApplyRecordingSetupAction extends SetupAction {
  int applyCount = 0;

  @override
  void applyProfileDebounce({bool silence = false, bool force = false}) {
    applyCount++;
  }
}
