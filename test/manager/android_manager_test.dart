import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/manager/android_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/preferences.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _RecordingSetupAction extends SetupAction {
  static final requests = <bool>[];
  static final adopts = <int>[];
  static var adopting = true;

  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) async {
    requests.add(running);
    return true;
  }

  @override
  Future<bool> adoptServiceStop(int revision) async {
    adopts.add(revision);
    return adopting;
  }
}

class _KeepingService implements Service {
  var lists = 0;
  var collects = 0;

  @override
  Future<List<String>> listUsage() async {
    lists++;
    return const [];
  }

  @override
  Future<void> collectUsage() async => collects++;

  @override
  void removeListener(ServiceListener listener) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  late SharedPreferences store;

  setUp(() async {
    await mockPreferences();
    store = await SharedPreferences.getInstance();
    _RecordingSetupAction.requests.clear();
    _RecordingSetupAction.adopts.clear();
    _RecordingSetupAction.adopting = true;
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        setupActionProvider.overrideWith(_RecordingSetupAction.new),
        // Bypassing private addresses computes the routes in Isolate.run, which
        // the fake clock never lets finish.
        networkSettingProvider.overrideWithBuild(
          (_, _) => const NetworkProps(bypassPrivateRoute: false),
        ),
      ],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pumpAndroidManager(WidgetTester tester) async {
    await container.read(vpnOptionsProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          child: AndroidManager(child: SizedBox(key: Key('child'))),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders its child unchanged', (tester) async {
    await pumpAndroidManager(tester);

    expect(find.byKey(const Key('child')), findsOneWidget);
    expect(tester.takeException(), null);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a batch the service kept is stored while the app is on screen, '
      'without another take', (tester) async {
    await pumpAndroidManager(tester);
    final listener =
        tester.state(find.byType(AndroidManager)) as ServiceListener;
    final service = _KeepingService();
    debugService = service;
    addTearDown(() => debugService = null);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;

    listener.onUsageKept();
    await tester.pump();
    expect(service.lists, 1);

    container.read(appVisibleProvider.notifier).shown = false;
    listener.onUsageKept();
    await tester.pump();
    expect(service.lists, 1);
    expect(service.collects, 0);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a stop the service reports is adopted without a command', (
    tester,
  ) async {
    await pumpAndroidManager(tester);
    final listener =
        tester.state(find.byType(AndroidManager)) as ServiceListener;

    listener.onServiceStopped(7);
    await tester.pump();

    expect(_RecordingSetupAction.adopts, [7]);
    expect(_RecordingSetupAction.requests, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a start the service gave up says why it turned off', (
    tester,
  ) async {
    loadAppLocalizations(const Locale('en'));
    await pumpAndroidManager(tester);
    final listener =
        tester.state(find.byType(AndroidManager)) as ServiceListener;

    listener.onServiceStopped(7, ServiceStartFailure.vpnPermission);
    await tester.pump();
    await tester.pump();

    expect(_RecordingSetupAction.adopts, [7]);
    expect(
      find.text(currentAppLocalizations.vpnPermissionNotGranted),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a failure for a start Flutter has since replaced stays quiet', (
    tester,
  ) async {
    loadAppLocalizations(const Locale('en'));
    _RecordingSetupAction.adopting = false;
    await pumpAndroidManager(tester);
    final listener =
        tester.state(find.byType(AndroidManager)) as ServiceListener;

    listener.onServiceStopped(7, ServiceStartFailure.vpnPermission);
    await tester.pump();
    await tester.pump();

    expect(
      find.text(currentAppLocalizations.vpnPermissionNotGranted),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('persists shared state after the debounce window', (
    tester,
  ) async {
    await pumpAndroidManager(tester);
    expect(store.getString('sharedState'), isNull);

    container.read(patchClashConfigProvider.notifier).value =
        const PatchClashConfig(testUrl: 'http://shared.test');
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    final raw = store.getString('sharedState');
    expect(raw, isNotNull);
    final restored = SharedState.fromJson(
      json.decode(raw!) as Map<String, Object?>,
    );
    expect(restored.onlyStatisticsProxy, isFalse);
    expect(tester.takeException(), null);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('does not persist when shared state is unchanged', (
    tester,
  ) async {
    await pumpAndroidManager(tester);

    container.read(appSettingProvider.notifier).value = const AppSettingProps();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(store.getString('sharedState'), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
