import 'package:fl_clash/manager/android_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/run.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/core_mocks.dart';
import '../helpers/host.dart';
import '../helpers/preferences.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';
import '../helpers/vpn_options.dart';

class _RecordingSetupAction extends SetupAction {
  static final requests = <bool>[];

  @override
  Future<void> setRunning(bool running) async {
    requests.add(running);
  }
}

class _CountingSystemAction extends SystemAction {
  int loadCount = 0;

  @override
  Future<List<Package>> getPackages() async {
    loadCount++;
    return const [];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() async {
    await mockPreferences();
    _RecordingSetupAction.requests.clear();
    container = ProviderContainer(
      overrides: [
        coreHostingProvider.overrideWithValue(androidHosting),
        profilesProvider.overrideWith(TestProfiles.new),
        setupActionProvider.overrideWith(_RecordingSetupAction.new),
        systemActionProvider.overrideWith(_CountingSystemAction.new),
        vpnOptionsStateProvider.overrideWith(VpnOptionsOfSettings.new),
      ],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pumpAndroidManager(WidgetTester tester) async {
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

  hostWidgets('tells the host the language the app has loaded', (tester) async {
    Matcher told(String language) => contains(
      isA<(String, Object?)>()
          .having((call) => call.$1, 'method', 'ui.language')
          .having((call) => call.$2, 'params', {'language': language}),
    );
    await pumpAndroidManager(tester);
    expect(
      widgetStore.channel.calls.map((call) => call.$1),
      isNot(contains('ui.language')),
    );

    for (final locale in const [Locale('fr'), Locale('zh', 'CN')]) {
      container.read(loadedLocaleProvider.notifier).value = locale;
      await tester.pumpAndSettle();
      expect(widgetStore.channel.calls, told(locale.toLanguageTag()));
    }
  });

  for (final isListed in [true, false]) {
    testWidgets('an app change during the first scan, listed: $isListed', (
      tester,
    ) async {
      await pumpAndroidManager(tester);
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'dev.flutter.pigeon.system.InstalledAppsListener.changed',
        const StandardMessageCodec().encodeMessage(null),
        (_) {},
      );
      if (isListed) {
        container.read(packagesProvider.notifier).value = const [
          Package(
            packageName: 'com.example.chat',
            label: 'Chat',
            system: false,
            internet: true,
            lastUpdateTime: 0,
          ),
        ];
      }
      await tester.pump(const Duration(seconds: 3));

      final action = container.read(systemActionProvider.notifier);
      expect((action as _CountingSystemAction).loadCount, isListed ? 1 : 0);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
