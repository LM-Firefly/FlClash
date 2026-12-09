import 'dart:async';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prism_ui/banner.dart';

import '../helpers/core_mocks.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _link = 'https://login.example.com/a/1';
const _newLink = 'https://login.example.com/a/2';
const _pending = 'Getting sign-in link…';

MeshStatus _needsLogin([MeshLogin login = const MeshLoginIdle()]) =>
    MeshStatus(state: MeshState.needsLogin, login: login);

void main() {
  late CoreMocks core;
  late StreamController<MeshStatus> statuses;
  late List<Uri> opened;

  setUp(() {
    core = coreMocks();
    statuses = StreamController<MeshStatus>.broadcast();
    addTearDown(statuses.close);
    opened = [];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'launch');
      opened.add(Uri.parse(call.arguments['url'] as String));
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    when(() => core.api.loginTailnet()).thenAnswer((_) async {});
    when(() => core.api.watchTailnet()).thenAnswer((_) => statuses.stream);
  });

  // The pending state spins, so nothing here ever settles on its own.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> report(WidgetTester tester, MeshStatus status) async {
    statuses.add(status);
    await settle(tester);
  }

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget child, {
    MeshStatus? first,
  }) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(core.controller),
        profilesProvider.overrideWith(() => TestProfiles([])),
        mitmModulesToAgreeProvider.overrideWith((ref) => []),
        tailnetDefaultHostnameProvider.overrideWith((_) async => 'mi-11'),
        tailnetPhaseProvider.overrideWithValue(TailnetPhase.needsLogin),
        tailnetStatusProvider.overrideWith((ref) async* {
          yield first ?? _needsLogin();
          yield* statuses.stream;
        }),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(appSettingProvider, (_, _) {});
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container
        .read(tailscaleSettingProvider.notifier)
        .update((state) => state.copyWith(enable: true));
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(800, 1600));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: HostApp(
          navigatorKey: globalState.navigatorKey,
          locale: const Locale('en'),
          builder: (context, navigator) => wrapAppScopes(
            context,
            BannerHost(stacked: false, topInset: 0, child: navigator!),
          ),
          home: child,
        ),
      ),
    );
    await settle(tester);
    return container;
  }

  testWidgets('the settings page asks for a link and opens it as it arrives', (
    tester,
  ) async {
    await pump(tester, const TailscaleView(isAndroid: true));
    expect(find.text('Copy link'), findsNothing);

    await tester.tap(find.text('Sign in'));
    await settle(tester);

    verify(() => core.api.loginTailnet()).called(1);
    expect(find.text(_pending), findsOneWidget);

    await report(tester, _needsLogin(const MeshLoginFetching()));
    expect(find.text(_pending), findsOneWidget);
    expect(opened, isEmpty);

    await report(tester, _needsLogin(const MeshLoginReady(_link)));

    expect(opened, [Uri.parse(_link)]);
    expect(find.text(_pending), findsNothing);
    expect(find.text('Copy link'), findsOneWidget);
  });

  testWidgets('a failed request shows why, and tapping again retries', (
    tester,
  ) async {
    await pump(tester, const TailscaleView(isAndroid: true));
    await tester.tap(find.text('Sign in'));
    await settle(tester);

    await report(tester, _needsLogin(const MeshLoginFailed('no route')));

    expect(find.text('no route'), findsOneWidget);
    expect(find.text(_pending), findsNothing);
    expect(opened, isEmpty);

    await tester.tap(find.text('Sign in'));
    await settle(tester);
    verify(() => core.api.loginTailnet()).called(2);
    await report(tester, _needsLogin(const MeshLoginReady(_link)));
    expect(opened, [Uri.parse(_link)]);
  });

  testWidgets('a tap asks for a new link even when one is already there', (
    tester,
  ) async {
    await pump(
      tester,
      const TailscaleView(isAndroid: true),
      first: _needsLogin(const MeshLoginReady(_link)),
    );

    await tester.tap(find.text('Sign in'));
    await settle(tester);

    verify(() => core.api.loginTailnet()).called(1);
    expect(opened, isEmpty);

    await report(tester, _needsLogin(const MeshLoginReady(_newLink)));

    expect(opened, [Uri.parse(_newLink)]);
  });

  testWidgets('a link that is not a web page is shown before it opens', (
    tester,
  ) async {
    const link = 'file:///etc/hosts';
    await pump(tester, const TailscaleView(isAndroid: true));

    await tester.tap(find.text('Sign in'));
    await settle(tester);
    await report(tester, _needsLogin(const MeshLoginReady(link)));

    expect(opened, isEmpty);
    expect(find.text(link, findRichText: true), findsOneWidget);
  });

  Future<void> tapWhenTheCoreRefuses(
    WidgetTester tester,
    String kind,
    String message,
  ) async {
    when(() => core.api.loginTailnet()).thenAnswer(
      (_) async => throw CoreMethodException(
        code: kind,
        message: message,
        details: {'kind': kind},
      ),
    );
    await pump(tester, const TailscaleView(isAndroid: true));
    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(find.text(_pending), findsNothing);
  }

  testWidgets('a refused request says why', (tester) async {
    await tapWhenTheCoreRefuses(tester, 'timeout', 'the Core took too long');

    expect(find.text('the Core took too long'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a login the Core just finished raises no error', (tester) async {
    await tapWhenTheCoreRefuses(tester, 'unavailable', 'no login needed');

    expect(find.text('no login needed'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the home card asks for a link without leaving the card', (
    tester,
  ) async {
    await pump(
      tester,
      const HostScaffold(
        body: Align(
          alignment: Alignment.topRight,
          child: SizedBox(
            height: 44,
            child: LiveStatusButton(separateCore: false),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Live status'));
    await settle(tester);

    await tester.tap(find.text('Sign in').hitTestable());
    await settle(tester);
    // The card's button stays enabled while it waits.
    await tester.tap(find.text(_pending).hitTestable());
    await settle(tester);

    verify(() => core.api.loginTailnet()).called(1);
    expect(find.text(_pending).hitTestable(), findsOneWidget);
    expect(find.byType(TailscaleView), findsNothing);

    await report(tester, _needsLogin(const MeshLoginReady(_link)));

    expect(opened, [Uri.parse(_link)]);
  });
}
