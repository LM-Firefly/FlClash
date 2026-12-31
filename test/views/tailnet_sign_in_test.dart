import 'dart:async';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/tailnet.dart';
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
import 'package:prism_ui/loading.dart';

import '../helpers/core_mocks.dart';
import '../helpers/host.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _link = 'https://login.example.com/a/1';
const _newLink = 'https://login.example.com/a/2';
const _byKey = 'Sign in with auth key';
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
    String authKey = '',
  }) async {
    when(() => core.api.watchTailnet()).thenAnswer(
      (_) => (() async* {
        yield first ?? _needsLogin();
        yield* statuses.stream;
      })(),
    );
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(core.controller),
        coreHostingProvider.overrideWithValue(androidHosting),
        profilesProvider.overrideWith(() => TestProfiles([])),
        mitmModulesToAgreeProvider.overrideWith((ref) => []),
        tailnetDefaultHostnameProvider.overrideWith((_) async => 'mi-11'),
        isStartProvider.overrideWithValue(true),
        tailnetAppliedProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(appSettingProvider, (_, _) {});
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container
        .read(tailscaleSettingProvider.notifier)
        .update((state) => state.copyWith(enable: true, authKey: authKey));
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

  hostWidgets('the status page asks for a link and opens it as it arrives', (
    tester,
  ) async {
    await pump(tester, const TailnetView());
    expect(find.text('Copy link'), findsNothing);

    await tester.tap(find.text('Sign in'));
    await settle(tester);

    expect(widgetStore.given('tailnet.login'), hasLength(1));
    expect(find.text(_pending), findsOneWidget);

    await report(tester, _needsLogin(const MeshLoginFetching()));
    expect(find.text(_pending), findsOneWidget);
    expect(opened, isEmpty);

    await report(tester, _needsLogin(const MeshLoginReady(_link)));

    expect(opened, [Uri.parse(_link)]);
    expect(find.text(_pending), findsNothing);
    expect(find.text('Copy link'), findsOneWidget);
  });

  hostWidgets('a link that follows a refusal still opens', (tester) async {
    await pump(tester, const TailnetView());
    await tester.tap(find.text('Sign in'));
    await settle(tester);

    await report(tester, _needsLogin(const MeshLoginFetching()));
    await report(tester, _needsLogin(const MeshLoginFailed('invalid key')));

    expect(find.text('invalid key'), findsOneWidget);
    expect(find.byType(ActivityIndicator), findsOneWidget);
    expect(opened, isEmpty);

    await report(tester, _needsLogin(const MeshLoginReady(_link)));

    expect(opened, [Uri.parse(_link)]);
    expect(find.byType(ActivityIndicator), findsNothing);
    expect(find.text('invalid key'), findsNothing);
  });

  hostWidgets('a request that gets no link gives up, and tapping retries', (
    tester,
  ) async {
    await pump(tester, const TailnetView());
    await tester.tap(find.text('Sign in'));
    await settle(tester);

    const failed = MeshLoginFailed('no route');
    await report(tester, _needsLogin(failed));
    await tester.pump(const Duration(seconds: 20));
    // Another report without a link does not start the time over.
    await tester.pump(const Duration(seconds: 8));

    expect(find.byType(ActivityIndicator), findsOneWidget);
    expect(statuses.hasListener, isTrue);

    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() async {});
    await settle(tester);

    expect(find.byType(ActivityIndicator), findsNothing);
    expect(find.text('no route'), findsOneWidget);
    expect(statuses.hasListener, isTrue);
    expect(opened, isEmpty);

    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(widgetStore.given('tailnet.login'), hasLength(2));
    await report(tester, _needsLogin(const MeshLoginReady(_link)));
    expect(opened, [Uri.parse(_link)]);
  });

  hostWidgets('without a stored key only a link is offered', (tester) async {
    await pump(tester, const TailnetView());
    expect(find.text(_byKey), findsNothing);
  });

  hostWidgets('signing in with the key waits for no link', (tester) async {
    await pump(tester, const TailnetView(), authKey: 'secret');
    await tester.tap(find.text(_byKey));
    await settle(tester);

    expect(widgetStore.given('tailnet.login'), [
      {'by': 'authKey'},
    ]);
    await report(tester, _needsLogin(const MeshLoginFetching()));
    expect(find.byType(ActivityIndicator), findsOneWidget);
    expect(find.text('Connecting…'), findsOneWidget);
    expect(find.text(_pending), findsNothing);
    expect(find.text(_byKey), findsNothing);

    statuses.add(const MeshStatus(state: MeshState.running));
    await tester.pump();
    await tester.runAsync(() async {});
    await settle(tester);
    expect(find.byType(ActivityIndicator), findsNothing);
    expect(opened, isEmpty);
  });

  hostWidgets('a refused key says why and leaves both ways to sign in', (
    tester,
  ) async {
    await pump(tester, const TailnetView(), authKey: 'secret');
    for (var tries = 1; tries <= 2; tries++) {
      await tester.tap(find.text(_byKey));
      await settle(tester);
      expect(widgetStore.given('tailnet.login'), hasLength(tries));
      await report(tester, _needsLogin(const MeshLoginFetching()));
      statuses.add(_needsLogin(const MeshLoginFailed('invalid key')));
      await tester.pump();
      await tester.runAsync(() async {});
      await settle(tester);

      expect(find.text('invalid key'), findsOneWidget);
      expect(find.byType(ActivityIndicator), findsNothing);
      expect(find.text(_byKey), findsOneWidget);
    }

    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(widgetStore.given('tailnet.login').last, {'by': 'link'});
    await report(tester, _needsLogin(const MeshLoginReady(_link)));
    expect(opened, [Uri.parse(_link)]);
  });

  hostWidgets('a login that is no longer needed ends the wait', (tester) async {
    await pump(tester, const TailnetView());
    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(find.byType(ActivityIndicator), findsOneWidget);

    statuses.add(const MeshStatus(state: MeshState.running));
    await tester.pump();
    await tester.runAsync(() async {});
    await settle(tester);

    expect(find.byType(ActivityIndicator), findsNothing);
    expect(statuses.hasListener, isTrue);
    expect(opened, isEmpty);
  });

  hostWidgets('a tap asks for a new link even when one is already there', (
    tester,
  ) async {
    await pump(
      tester,
      const TailnetView(),
      first: _needsLogin(const MeshLoginReady(_link)),
    );

    await tester.tap(find.text('Get a new link'));
    await settle(tester);

    expect(widgetStore.given('tailnet.login'), hasLength(1));
    expect(opened, isEmpty);

    await report(tester, _needsLogin(const MeshLoginReady(_newLink)));

    expect(opened, [Uri.parse(_newLink)]);
  });

  hostWidgets('a link that is not a web page is shown before it opens', (
    tester,
  ) async {
    const link = 'file:///etc/hosts';
    await pump(tester, const TailnetView());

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
    widgetStore.run.answers['tailnet.login'] = (_) =>
        throw CoreMethodException(code: kind, message: message);
    await pump(tester, const TailnetView());
    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(find.text(_pending), findsNothing);
  }

  for (final (kind, message) in [
    ('timeout', 'the Core took too long'),
    ('unavailable', 'no login needed'),
  ]) {
    hostWidgets('a refused request says why ($kind)', (tester) async {
      await tapWhenTheCoreRefuses(tester, kind, message);

      expect(find.text(message), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });
  }

  for (final disable in [true, false]) {
    hostWidgets(
      'a pending link cannot outlive a ${disable ? 'disabled network' : 'server change'}',
      (tester) async {
        final scoped = await pump(tester, const TailnetView());
        await tester.tap(find.text('Sign in'));
        await settle(tester);
        final settings = scoped.read(tailscaleSettingProvider.notifier);
        settings.update(
          (s) => disable
              ? s.copyWith(enable: false)
              : s.copyWith(controlUrl: 'https://other.example'),
        );
        await settle(tester);
        settings.update((s) => s.copyWith(enable: true, controlUrl: ''));
        await settle(tester);
        await report(tester, _needsLogin(const MeshLoginReady(_link)));
        expect(opened, isEmpty);
        expect(scoped.read(tailnetSignInProvider), isNull);
      },
    );
  }

  hostWidgets(
    'a link published before the login reply belongs to that request',
    (tester) async {
      final gate = Completer<void>();
      widgetStore.run.answers['tailnet.login'] = (_) => gate.future;
      await pump(tester, const TailnetView());
      await tester.tap(find.text('Sign in'));
      await report(tester, _needsLogin(const MeshLoginReady(_link)));
      expect(opened, isEmpty);
      gate.complete();
      await settle(tester);
      expect(opened, [Uri.parse(_link)]);
      verify(() => core.api.watchTailnet()).called(1);
    },
  );

  hostWidgets('a server change during non-web confirmation revokes the link', (
    tester,
  ) async {
    final scoped = await pump(tester, const TailnetView());
    await tester.tap(find.text('Sign in'));
    await report(tester, _needsLogin(const MeshLoginReady('example://login')));
    scoped
        .read(tailscaleSettingProvider.notifier)
        .update((s) => s.copyWith(controlUrl: 'https://other.example'));
    await settle(tester);
    await tester.tap(find.text('Go'));
    await settle(tester);
    expect(opened, isEmpty);
  });

  hostWidgets('the home diagram opens the status page during login', (
    tester,
  ) async {
    await pump(
      tester,
      const HostScaffold(
        body: Align(
          alignment: Alignment.topRight,
          child: SizedBox(height: 44, child: LiveStatusButton()),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Live status'));
    await settle(tester);
    await tester.tap(
      find
          .byWidgetPredicate(
            (w) =>
                w is Semantics && w.properties.label == 'View Tailscale status',
          )
          .hitTestable(),
    );
    await settle(tester);
    expect(find.byType(TailnetView), findsOneWidget);
    expect(widgetStore.given('tailnet.login'), isEmpty);
  });

  hostWidgets('the home card asks for a link without leaving the card', (
    tester,
  ) async {
    await pump(
      tester,
      const HostScaffold(
        body: Align(
          alignment: Alignment.topRight,
          child: SizedBox(height: 44, child: LiveStatusButton()),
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

    expect(widgetStore.given('tailnet.login'), hasLength(1));
    expect(find.text(_pending).hitTestable(), findsOneWidget);
    expect(find.byType(TailscaleView), findsNothing);

    await report(tester, _needsLogin(const MeshLoginReady(_link)));

    expect(opened, [Uri.parse(_link)]);
  });

  hostWidgets('the home card shows a login by key under way', (tester) async {
    final container = await pump(
      tester,
      const HostScaffold(
        body: Align(
          alignment: Alignment.topRight,
          child: SizedBox(height: 44, child: LiveStatusButton()),
        ),
      ),
      authKey: 'secret',
    );
    await tester.tap(find.byTooltip('Live status'));
    await settle(tester);
    expect(find.text('Sign in').hitTestable(), findsOneWidget);

    unawaited(
      container
          .read(tailnetSignInProvider.notifier)
          .signIn(MeshLoginBy.authKey),
    );
    await settle(tester);
    expect(find.text('Connecting…').hitTestable(), findsOneWidget);
    expect(find.text('Sign in').hitTestable(), findsNothing);

    await report(tester, const MeshStatus(state: MeshState.running));
  });
}
