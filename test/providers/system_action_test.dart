import 'dart:async';
import 'dart:ui' show Brightness, Color;

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/common/network.dart';
import 'package:fl_clash/models/config.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart' show EditableText;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/on_demand.dart';
import '../helpers/test_app.dart';

class TestSystemAction extends SystemAction {
  final List<String> calls = [];
  final List<bool> cleanupNeedSave = [];
  Completer<void>? closeCoreGate;
  Object? cleanupError;
  bool asksToClose = false;

  /// The host lets the app end once the Core has.
  final hostExit = Completer<void>();

  @override
  Future<void> cleanupExitResources(bool needSave) async {
    calls.add('cleanup');
    cleanupNeedSave.add(needSave);
    final error = cleanupError;
    if (error != null) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
  }

  @override
  Future<void> beginExit() {
    calls.add('begin');
    return hostExit.future;
  }

  @override
  Future<void> closeWindow() async {
    calls.add('window');
    if (asksToClose) {
      await handleClose(false);
    }
  }

  @override
  Future<void> savePreferences() async => calls.add('save');

  @override
  Future<void> closeCore() async {
    calls.add('core');
    final gate = closeCoreGate;
    if (gate != null) {
      await gate.future;
    }
    if (!hostExit.isCompleted) {
      hostExit.complete();
    }
  }

  @override
  Future<void> exitApplication() async => calls.add('exit');
}

class _PersistenceSystemAction extends SystemAction {
  Future<void> persist() => savePreferences();

  Future<void> leave() => cleanupExitResources(true);
}

class _GeometryWindowPort implements WindowPort {
  final WindowProps geometry;
  final Error? error;
  final void Function()? onHide;

  _GeometryWindowPort(this.geometry, {this.error, this.onHide});

  @override
  Future<WindowProps?> captureNormalGeometry(WindowProps current) async {
    final failure = error;
    if (failure != null) {
      throw failure;
    }
    return geometry;
  }

  @override
  Future<double?> setBlur({
    required bool enabled,
    required Brightness brightness,
    required Color tint,
  }) async => null;

  @override
  Future<void> close() async {}

  @override
  Future<void> yieldForeground() async {}

  @override
  void forceExit() {}

  @override
  Future<void> hide() async => onHide?.call();

  @override
  Future<void> toggle() async => onHide?.call();

  @override
  Future<void> show() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTemporaryAppPaths();

  group('SystemAction exit orchestration', () {
    late TestSystemAction action;
    late ProviderContainer container;

    setUp(() {
      action = TestSystemAction();
      container = ProviderContainer(
        overrides: [systemActionProvider.overrideWith(() => action)],
      );
      globalState.container = container;
      container.read(systemActionProvider.notifier);
    });

    tearDown(() {
      final gate = action.closeCoreGate;
      if (gate != null && !gate.isCompleted) {
        gate.complete();
      }
      container.dispose();
    });

    SystemAction notifier() => container.read(systemActionProvider.notifier);

    test('runs cleanup, window, Core and application exit in order', () async {
      await notifier().handleExit();

      expect(action.calls, ['begin', 'cleanup', 'window', 'core', 'exit']);
      expect(action.cleanupNeedSave, [true]);
    });

    test('forwards an explicit save opt-out to resource cleanup', () async {
      await notifier().handleExit(false);

      expect(action.cleanupNeedSave, [false]);
    });

    test('concurrent exit requests share one shutdown', () async {
      action.closeCoreGate = Completer<void>();

      final first = notifier().handleExit();
      final second = notifier().handleExit(true);
      await Future<void>.delayed(Duration.zero);

      expect(action.calls, ['begin', 'cleanup', 'window', 'core']);

      action.closeCoreGate!.complete();
      await Future.wait([first, second]);

      expect(action.calls, ['begin', 'cleanup', 'window', 'core', 'exit']);
      expect(action.cleanupNeedSave, [true]);
    });

    test('a later exit request never restarts a finished shutdown', () async {
      await notifier().handleExit();
      await notifier().handleExit();

      expect(action.calls, ['begin', 'cleanup', 'window', 'core', 'exit']);
    });

    test(
      'the app exits when the host lets it, though the Core hangs',
      () async {
        action.closeCoreGate = Completer<void>();
        final operation = notifier().handleExit();
        await pumpEventQueue();
        expect(action.calls, ['begin', 'cleanup', 'window', 'core']);

        action.hostExit.complete();
        await pumpEventQueue();
        expect(action.calls, ['begin', 'cleanup', 'window', 'core', 'exit']);

        action.closeCoreGate!.complete();
        await operation;
        expect(action.calls.where((call) => call == 'exit').length, 1);
      },
    );

    test('a window closed by an exit does not save again', () async {
      await notifier().handleClose(false);
      expect(action.calls, ['save']);

      action.calls.clear();
      action.asksToClose = true;
      await notifier().handleExit();
      expect(action.calls, ['begin', 'cleanup', 'window', 'core', 'exit']);
    });

    test('a cleanup failure still closes the window, Core and app', () async {
      action.cleanupError = StateError('cleanup failed');

      await expectLater(notifier().handleExit(), throwsStateError);

      expect(action.calls, ['begin', 'cleanup', 'window', 'core', 'exit']);
    });
  });

  test(
    'saving preferences captures the latest normal window geometry',
    () async {
      final store = await useTestHost();
      const geometry = WindowProps(
        width: 1180,
        height: 760,
        left: 72,
        top: 48,
        maximized: true,
      );
      windowPort = _GeometryWindowPort(geometry);
      final action = _PersistenceSystemAction();
      final container = ProviderContainer(
        overrides: [systemActionProvider.overrideWith(() => action)],
      );
      globalState.container = container;
      addTearDown(() {
        windowPort = null;
        container.dispose();
      });

      container.read(systemActionProvider.notifier);
      await action.persist();

      expect(container.read(windowSettingProvider), geometry);
      final stored =
          store.storedConfig['windowGeometry']! as Map<String, Object?>;
      expect(WindowProps.fromJson(stored), geometry);
    },
  );

  for (final (name, hides) in <(String, Future<void> Function(SystemAction))>[
    ('the shortcut', (action) => action.updateVisible()),
    ('the close button', (action) => action.handleClose(false)),
  ]) {
    test('$name saves the window as it was before it hides', () async {
      await useTestHost();
      const geometry = WindowProps(width: 900, height: 700, maximized: true);
      final container = ProviderContainer();
      globalState.container = container;
      WindowProps? asItHid;
      windowPort = _GeometryWindowPort(
        geometry,
        onHide: () => asItHid = container.read(windowSettingProvider),
      );
      addTearDown(() {
        windowPort = null;
        container.dispose();
      });

      await hides(container.read(systemActionProvider.notifier));

      expect(asItHid, geometry);
    });
  }

  test(
    'a geometry failure does not prevent saving the current config',
    () async {
      final store = await useTestHost();
      const current = WindowProps(width: 900, height: 640, left: 24, top: 16);
      windowPort = _GeometryWindowPort(
        const WindowProps(),
        error: StateError('window unavailable'),
      );
      final action = _PersistenceSystemAction();
      final container = ProviderContainer(
        overrides: [systemActionProvider.overrideWith(() => action)],
      );
      globalState.container = container;
      addTearDown(() {
        windowPort = null;
        container.dispose();
      });

      container.read(systemActionProvider.notifier);
      container.read(windowSettingProvider.notifier).value = current;
      await action.persist();

      final stored =
          store.storedConfig['windowGeometry']! as Map<String, Object?>;
      expect(WindowProps.fromJson(stored), current);
    },
  );

  for (final full in [true, false]) {
    hostWidgets('an exit says so when nothing was saved: $full', (
      tester,
    ) async {
      final action = _PersistenceSystemAction();
      final container = ProviderContainer(
        overrides: [systemActionProvider.overrideWith(() => action)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(child: HostScaffold()),
        ),
      );
      container.read(systemActionProvider.notifier);
      pauseIn(container, ['home']);
      if (full) widgetStore.isFull = true;

      var left = false;
      unawaited(action.leave().then((_) => left = true));
      await tester.pumpAndSettle();

      final notice = find.byWidgetPredicate(
        (it) =>
            it is EditableText &&
            it.controller.text == currentAppLocalizations.settingsNotSaved,
      );
      expect(notice, full ? findsOneWidget : findsNothing);
      expect(left, !full);
      await tester.pump(const Duration(seconds: 2));
      expect(left, isTrue);
    });
  }

  test(
    'keeps the local IP shown while it reads the interfaces again',
    () async {
      final lister = listNetworkInterfaces;
      addTearDown(() => listNetworkInterfaces = lister);
      listNetworkInterfaces = ({bool includeLoopback = false}) async => [];
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.listen(localIpProvider, (_, _) {});
      container.read(localIpProvider.notifier).value = '192.168.1.23';
      final seen = <String?>[];
      container.listen(localIpProvider, (_, next) => seen.add(next));

      await container.read(systemActionProvider.notifier).updateLocalIp();

      expect(seen, ['']);
    },
  );

  group('SystemAction setting toggles', () {
    late ProviderContainer container;

    setUp(() {
      container = ProviderContainer();
      globalState.container = container;
    });

    tearDown(() => container.dispose());
  });
}
