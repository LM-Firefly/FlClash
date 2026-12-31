import 'dart:io';

import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/config/icon_sets.dart';
import 'package:fl_clash/views/config/mitm_modules.dart';
import 'package:fl_clash/views/config/providers.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:fl_clash/views/resources.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/test_app.dart';
import '../helpers/test_database_providers.dart';
import '../helpers/test_profiles.dart';

var _locked = true;

Stream<List<T>> _read<T>() => _locked
    ? Stream.error(const FileSystemException('locked'))
    : Stream.value(const []);

class _LockedScripts extends TestScripts {
  @override
  Stream<List<Script>> build() => _read();
}

class _LockedIconSets extends TestIconSets {
  @override
  Stream<List<IconSet>> build() => _read();
}

class _LockedRuleSets extends TestClashProviders {
  @override
  Stream<List<ClashProvider>> build() => _read();
}

class _LockedModules extends TestMitmModules {
  @override
  Stream<List<MitmModule>> build() => _read();
}

class _LockedApps extends SystemAction {
  var locked = true;

  @override
  Future<List<Package>> getPackages() async {
    if (locked) throw const FileSystemException('locked');
    return ref.read(packagesProvider.notifier).value = const [
      Package(
        packageName: 'com.example.chat',
        label: 'Chat',
        system: false,
        internet: true,
        lastUpdateTime: 0,
      ),
    ];
  }

  @override
  Future<bool> isInstalledAppsPermissionGranted() async => true;
}

void main() {
  useTemporaryAppPaths();
  setUp(() => _locked = true);

  Future<void> show(
    WidgetTester tester,
    ProviderContainer container,
    Widget view,
  ) async {
    addTearDown(container.dispose);
    globalState.container = container;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: view),
      ),
    );
  }

  testWidgets('the app list says it could not be read and is read again', (
    tester,
  ) async {
    final apps = _LockedApps();
    await show(
      tester,
      ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(TestProfiles.new),
          systemActionProvider.overrideWith(() => apps),
        ],
      ),
      const AccessView(),
    );
    await tester.pumpAndSettle();
    expect(find.text("Couldn't read"), findsOneWidget);

    apps.locked = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't read"), findsNothing);
    expect(find.text('Chat'), findsOneWidget);
  });

  for (final view in const [
    ScriptsView(),
    IconSetsView(),
    ClashProvidersView(),
    MitmModulesView(),
  ]) {
    testWidgets('$view says that its first read failed, until a retry reads '
        'it', (tester) async {
      await show(
        tester,
        ProviderContainer(
          overrides: [
            scriptsProvider.overrideWith(_LockedScripts.new),
            iconSetsProvider.overrideWith(_LockedIconSets.new),
            clashProvidersProvider.overrideWith(_LockedRuleSets.new),
            mitmModulesProvider.overrideWith(_LockedModules.new),
          ],
        ),
        view,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text("Couldn't read"), findsOneWidget);

      _locked = false;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't read"), findsNothing);
      expect(find.byType(NullStatus), findsOneWidget);
    });
  }

  testWidgets('the resources say at once that one could not be read, until a '
      'retry reads it', (tester) async {
    final container = ProviderContainer(
      overrides: [
        iconSetsProvider.overrideWith(TestIconSets.new),
        clashProvidersProvider.overrideWith(TestClashProviders.new),
        scriptsProvider.overrideWith(_LockedScripts.new),
        mitmModulesProvider.overrideWith(TestMitmModules.new),
      ],
    );
    await show(tester, container, const ResourcesView());

    // The files are read on the real event loop, outside fake-async.
    Future<void> settle(bool Function() done, Duration step) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(step);
      }
      expect(done(), isTrue);
    }

    final banner = find.byType(ErrorBanner);
    await settle(
      () => banner.evaluate().isNotEmpty,
      const Duration(milliseconds: 1),
    );

    _locked = false;
    await settle(
      () => banner.evaluate().isEmpty,
      const Duration(milliseconds: 50),
    );
  });
}
