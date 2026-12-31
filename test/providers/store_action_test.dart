import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/fake_tunnel.dart';
import '../helpers/host.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/on_demand.dart';
import '../helpers/phone.dart';
import '../helpers/preferences.dart';
import '../helpers/test_app.dart';

class _RecordingSystemAction extends SystemAction {
  static final exits = <bool>[];

  @override
  Future<void> handleExit([bool needSave = true]) async {
    exits.add(needSave);
  }
}

class _ClosingSystemAction extends SystemAction {
  final exited = Completer<void>();

  @override
  Future<void> exitApplication() async => exited.complete();
}

/// Closing the window asks the app what to do, as it does when the user closes it.
class _ClosingWindowPort extends Fake implements WindowPort {
  _ClosingWindowPort(this._onClose);

  final Future<void> Function() _onClose;

  @override
  Future<WindowProps?> captureNormalGeometry(WindowProps current) async => null;

  @override
  Future<void> hide() async {}

  @override
  Future<void> close() => _onClose();
}

class _RecordingUsageAction extends UsageAction {
  static final events = <String>[];

  @override
  Future<void> close() {
    events.add('close');
    return super.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;
  late CoreMocks mocks;
  late TestState store;

  setUpAll(() async {
    registerFallbackValue(0);
    runAsPhone();
    home = Directory.systemTemp.createTempSync('flclash-store-');
    await useAppPaths(home);
  });

  tearDownAll(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  setUp(() async {
    await mockPreferences({'version': 7});
    mocks = coreMocks();
    when(() => mocks.backend.close()).thenAnswer((_) async {});
    store = await useTestHost();
    _RecordingSystemAction.exits.clear();
    _RecordingUsageAction.events.clear();

    final profilesDir = Directory(await appPath.profilesPath);
    if (profilesDir.existsSync()) profilesDir.deleteSync(recursive: true);
  });

  ProviderContainer buildContainer({
    CoreHosting hosting = const ChildProcessHosting(),
    SystemAction Function() system = _RecordingSystemAction.new,
  }) {
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        coreHostingProvider.overrideWithValue(hosting),
        systemActionProvider.overrideWith(system),
        usageActionProvider.overrideWith(_RecordingUsageAction.new),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    return container;
  }

  void onStop(void Function() stopped) {
    store.run.show({'running': true, 'ready': true});
    store.run.answers['run.stop'] = (_) {
      store.run.show({'running': false});
      Timer(const Duration(milliseconds: 20), stopped);
      return null;
    };
  }

  group('StoreAction.handleClear', () {
    test('empties the preferences it was asked to clear', () async {
      final container = buildContainer();
      expect(await preferences.hosted(), {'version': 7});

      await container.read(storeActionProvider.notifier).handleClear();

      expect(await preferences.hosted(), isEmpty);
    });

    test('stops the traffic statistics collection before clearing', () async {
      final container = buildContainer();

      await container.read(storeActionProvider.notifier).handleClear();

      expect(_RecordingUsageAction.events, ['close']);
    });

    test('removes the profiles directory', () async {
      final profilesDir = Directory(await appPath.profilesPath)
        ..createSync(recursive: true);
      final container = buildContainer();

      await container.read(storeActionProvider.notifier).handleClear();

      expect(profilesDir.existsSync(), isFalse);
    });

    test('removes what the Core writes as it stops', () async {
      final saved = File(join(home.path, 'accepted.json'));
      onStop(() {
        saved.writeAsStringSync('{}');
        store.run.show({'ready': false});
      });
      final container = buildContainer(hosting: androidHosting);

      await container.read(storeActionProvider.notifier).handleClear();

      expect(saved.existsSync(), isFalse);
    });

    test('a window that saves as it closes leaves no settings', () async {
      final system = _ClosingSystemAction();
      final container = buildContainer(system: () => system);
      container.read(appSettingProvider.notifier).value = const AppSettingProps(
        minimizeOnExit: true,
      );
      var closes = 0;
      windowPort = _ClosingWindowPort(() {
        closes++;
        return system.handleClose();
      });
      addTearDown(() => windowPort = null);

      await container.read(storeActionProvider.notifier).handleClear();
      await system.exited.future;

      expect(closes, 1);
      expect(await preferences.hosted(), isEmpty);
    });

    testWidgets('a Core that does not stop leaves everything, and says so', (
      tester,
    ) async {
      onStop(() => store.run.show({'running': true}));
      final container = buildContainer(hosting: androidHosting);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(child: HostScaffold(body: SizedBox.shrink())),
        ),
      );
      late Directory profilesDir;
      late Future<void> cleared;
      await tester.runAsync(() async {
        profilesDir = Directory(await appPath.profilesPath)
          ..createSync(recursive: true);
        cleared = container.read(storeActionProvider.notifier).handleClear();
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      expect(find.textContaining('still running'), findsOneWidget);
      expect(_RecordingSystemAction.exits, isEmpty);
      await tester.tap(find.text(currentAppLocalizations.confirm));
      await tester.pumpAndSettle();
      await tester.runAsync(() => cleared);

      expect(profilesDir.existsSync(), isTrue);
      expect(await tester.runAsync(preferences.hosted), {'version': 7});
      expect(_RecordingSystemAction.exits, [true]);
    });

    test('exits without asking for a save', () async {
      final container = buildContainer();

      await container.read(storeActionProvider.notifier).handleClear();

      expect(
        _RecordingSystemAction.exits,
        [false],
        reason:
            'saving on the way out would write the config back over the '
            'preferences that were just cleared.',
      );
    });

    test('an extension that does not stop keeps its data', () async {
      final host = FakeTunnelHost(connectedAt(1))
        ..stopError = const TunnelStopTimeout();
      final container = buildContainer(hosting: TunnelHosting(host));

      await container.read(storeActionProvider.notifier).handleClear();

      expect(host.stops, 1);
      expect(await preferences.hosted(), {'version': 7});
      expect(_RecordingSystemAction.exits, isEmpty);
    });

    test('a change made just before never lands after the clear', () async {
      final container = buildContainer();
      pauseIn(container, ['home']);

      await container.read(storeActionProvider.notifier).handleClear();
      await Future<void>.delayed(const Duration(milliseconds: 700));

      expect(store.stored, isEmpty);
      expect(await preferences.hosted(), isEmpty);
    });
  });
}
