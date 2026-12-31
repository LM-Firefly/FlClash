import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/age_secret_key_dialog.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:yaml/yaml.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/host.dart';
import '../helpers/local_network.dart';
import '../helpers/record_host.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;
  late CoreMocks mocks;
  late RecordHost host;
  late ProviderContainer container;

  setUpAll(() async {
    loadAppLocalizations(const Locale('en'));
    home = Directory.systemTemp.createTempSync('flclash-profiles-action-');
    await useAppPaths(home);
  });

  tearDownAll(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  setUp(() {
    mocks = coreMocks();
    host = RecordHost();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        coreHandlerProvider.overrideWithValue(mocks.controller),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
  });

  void decodesTo(String link, List<Map<String, dynamic>> proxies) {
    when(
      () => mocks.api.decodeLinks([link]),
    ).thenAnswer((_) async => [proxies]);
  }

  Future<void> pumpHost(WidgetTester tester) async {
    const size = Size(1200, 1000);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: SizedBox()),
      ),
    );
  }

  Future<List<Map>> savedProxies(Profile profile) async {
    final config = loadYaml(await (await profile.file).readAsString()) as Map;
    return [for (final proxy in config['proxies'] as List) proxy as Map];
  }

  group('addProfileFromLink with a share link', () {
    test('saves a file profile named after the proxy it holds', () async {
      const link = 'vless://id@hk.example.com:443#HK';
      decodesTo(link, [
        {'name': 'HK', 'type': 'vless', 'server': 'hk.example.com'},
      ]);

      await container
          .read(profilesActionProvider.notifier)
          .addProfileFromLink(link);

      final profile = container.read(profilesProvider).single;
      expect(profile.type, ProfileType.file);
      expect(profile.url, isEmpty);
      expect(profile.label, 'HK');
      expect(await savedProxies(profile), [
        {'name': 'HK', 'type': 'vless', 'server': 'hk.example.com'},
      ]);
      expect(host.checks, 1);
    });

    test('names an unnamed proxy after its server', () async {
      const link = 'ss://YWVzLTEyOC1nY206cGFzcw@ss.example.com:8388';
      decodesTo(link, [
        {'name': '', 'type': 'ss', 'server': 'ss.example.com'},
      ]);

      await container
          .read(profilesActionProvider.notifier)
          .addProfileFromLink(link, label: 'Mine');

      final profile = container.read(profilesProvider).single;
      expect(profile.label, 'Mine');
      expect((await savedProxies(profile)).single['name'], 'ss.example.com');
    });

    test('moves a proxy off a name mihomo reserves', () async {
      const link = 'trojan://pass@t.example.com:443#DIRECT';
      decodesTo(link, [
        {'name': 'DIRECT', 'type': 'trojan', 'server': 't.example.com'},
      ]);

      await container
          .read(profilesActionProvider.notifier)
          .addProfileFromLink(link);

      final profile = container.read(profilesProvider).single;
      expect((await savedProxies(profile)).single['name'], 'DIRECT-01');
    });

    testWidgets('reports a link no proxy can be read from and adds nothing', (
      tester,
    ) async {
      const link = 'vmess://not-base64';
      decodesTo(link, const []);
      await pumpHost(tester);

      await container
          .read(profilesActionProvider.notifier)
          .addProfileFromLink(link);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.text(currentAppLocalizations.shareLinksInvalid), findsOne);
      expect(container.read(profilesProvider), isEmpty);
      expect(host.checks, 0);
    });
  });

  test('an encrypted file without its password asks for it', () async {
    host.refusal = () async => {
      'code': -32602,
      'message': 'the subscription is encrypted and has no key',
      'data': {'kind': 'invalid_params', 'path': 'age_secret_key'},
    };
    final saving = container
        .read(profilesActionProvider.notifier)
        .saveContent(Profile.normal(label: 'a'), Uint8List(1));
    await expectLater(saving, throwsA(isA<AgeSecretKeyRequiredException>()));
    expect(container.read(profilesProvider), isEmpty);
  });

  group('an encrypted subscription', () {
    late List<Object?> keys;
    late Completer<void> landing;
    late Future<void> importing;

    Future<void> submit(WidgetTester tester, String key) async {
      await tester.enterText(find.byType(EditableText), key);
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();
    }

    Future<void> import(WidgetTester tester) async {
      keys = [];
      landing = Completer();
      widgetStore.run.answers['resources.add'] = (params) async {
        final key = (params['row'] as JsonMap)['age_secret_key'];
        keys.add(key);
        final (code, details) = switch (key) {
          null => ('invalid_params', {'path': 'age_secret_key'}),
          'typo' => ('rejected', {'reason': 'age_key_invalid'}),
          'other' => ('rejected', {'reason': 'age_undecryptable'}),
          _ => (null, null),
        };
        if (code != null) {
          final data = {'kind': code, ...?details};
          throw CoreMethodException(code: code, message: 'x', details: data);
        }
        await landing.future;
        return null;
      };
      await pumpHost(tester);
      container.read(initProvider.notifier).value = true;
      importing = container
          .read(profilesActionProvider.notifier)
          .addProfileFromLink('https://a.test/sub');
      await tester.pumpAndSettle();
    }

    final box = find.byType(AgeSecretKeyDialog);

    hostWidgets('asks again, saying why, until a key decrypts it', (
      tester,
    ) async {
      await import(tester);
      final l = currentAppLocalizations;
      await submit(tester, 'typo');
      expect(find.text(l.ageSecretKeyInvalid), findsOneWidget);
      await submit(tester, 'other');
      expect(find.text(l.ageSecretKeyInvalid), findsNothing);
      expect(find.text(l.ageUndecryptable), findsOneWidget);

      landing.complete();
      await submit(tester, 'right');
      await importing;
      await tester.pumpAndSettle();
      expect(keys, [null, 'typo', 'other', 'right']);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.pump(const Duration(seconds: 1));
    });

    hostWidgets('is given up only by cancelling', (tester) async {
      await import(tester);
      await submit(tester, 'typo');
      expect(box, findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await importing;
      await tester.pumpAndSettle();
      expect(box, findsNothing);
      expect(keys, [null, 'typo']);
      await tester.pump(const Duration(seconds: 1));
    });

    hostWidgets('closes its own box, not one that opened above it', (
      tester,
    ) async {
      await import(tester);
      await submit(tester, 'right');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(box, findsOneWidget);

      unawaited(dialogs.showMessage(message: const TextSpan(text: 'above')));
      await tester.pumpAndSettle();
      landing.complete();
      await importing;
      await tester.pumpAndSettle();
      expect(box, findsNothing);
      expect(find.text('above'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('addProfilesFromLinks with share links', () {
    const links = [
      'vless://id@hk.example.com:443#HK',
      'trojan://pass@hk2.example.com:443#HK',
      'ss://YWVzLTEyOC1nY206cGFzcw@ss.example.com:8388',
    ];

    test('makes one profile of all their proxies', () async {
      when(() => mocks.api.decodeLinks(links)).thenAnswer(
        (_) async => [
          [
            {'name': 'HK', 'type': 'vless', 'server': 'hk.example.com'},
          ],
          [
            {'name': 'HK', 'type': 'trojan', 'server': 'hk2.example.com'},
          ],
          [
            {'name': '', 'type': 'ss', 'server': 'ss.example.com'},
          ],
        ],
      );

      await container
          .read(profilesActionProvider.notifier)
          .addProfilesFromLinks(links);

      final profile = container.read(profilesProvider).single;
      expect(profile.type, ProfileType.file);
      expect(
        profile.label,
        currentAppLocalizations.proxiesProfileLabel('HK', 3),
      );
      expect(
        [for (final proxy in await savedProxies(profile)) proxy['name']],
        ['HK', 'HK-01', 'ss.example.com'],
      );
      verify(() => mocks.api.decodeLinks(links)).called(1);
    });

    Future<void> expectBatchFailure(
      WidgetTester tester,
      List<String> links,
    ) async {
      final logs = <String>[];
      final previous = debugPrint;
      addTearDown(() => debugPrint = previous);
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      await pumpHost(tester);
      container.read(initProvider.notifier).value = true;

      await container
          .read(profilesActionProvider.notifier)
          .addProfilesFromLinks(links);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(logs.join(), contains('#1'));
    }

    hostWidgets(
      'keeps the task number in the log and message when a subscription fails',
      (tester) async {
        widgetStore.run.answers['resources.add'] = (_) =>
            throw const CoreMethodException(
              code: 'unavailable',
              message: 'no such host',
            );
        await expectBatchFailure(tester, ['https://a.test/sub']);
        final l10n = currentAppLocalizations;
        expect(
          find.text(
            l10n.failedItem('#1', l10n.networkRequestFailed('no such host')),
          ),
          findsOne,
        );
      },
    );

    testWidgets('a decoder failure reports its reason', (tester) async {
      when(
        () => mocks.api.decodeLinks(links),
      ).thenThrow(StateError('user:pass token=first-secret'));
      await expectBatchFailure(tester, links);
      expect(find.textContaining('user:pass token=first-secret'), findsOne);
    });

    testWidgets('names the unreadable link inside a numbered batch', (
      tester,
    ) async {
      const links = [
        'vless://user:pass@a.test:443?token=first-secret',
        'trojan://user:pass@b.test:443?token=second-secret',
      ];
      when(() => mocks.api.decodeLinks(links)).thenAnswer(
        (_) async => [
          [
            {'name': 'HK', 'type': 'vless', 'server': 'hk.example.com'},
          ],
          const [],
        ],
      );
      await expectBatchFailure(tester, links);
      final l10n = currentAppLocalizations;
      expect(
        find.text(l10n.failedItem('#1', l10n.shareLinkUnreadable(links[1]))),
        findsOne,
      );
      expect(container.read(profilesProvider), isEmpty);
      expect(host.checks, 0);
    });
  });

  group('the local network permission', () {
    const local = 'http://192.168.1.2/sub';
    const public = 'http://example.com/sub';
    late List<String> events;

    Future<void> import(
      WidgetTester tester,
      Future<void> Function(ProfilesAction action) run, {
      bool? granted,
    }) async {
      events = [];
      widgetStore.run.answers['resources.add'] = (params) {
        events.add((params['row'] as JsonMap)['url'] as String);
        return null;
      };
      container.dispose();
      container = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(TestProfiles.new),
          coreHandlerProvider.overrideWithValue(mocks.controller),
          if (granted != null)
            systemActionProvider.overrideWith(
              () => LocalNetworkSystemAction(events, granted: granted),
            ),
        ],
      );
      globalState.container = container;
      container.read(initProvider.notifier).value = true;
      await pumpHost(tester);
      await run(container.read(profilesActionProvider.notifier));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    }

    Finder denied() =>
        find.text(currentAppLocalizations.localImportPermissionDenied);

    hostWidgets('is asked for before a local link downloads', (tester) async {
      await import(
        tester,
        (action) => action.addProfileFromLink(local),
        granted: true,
      );

      expect(events, ['ask', local]);
      expect(denied(), findsNothing);
    });

    hostWidgets('once denied sends nothing and offers the settings', (
      tester,
    ) async {
      await import(
        tester,
        (action) => action.addProfileFromLink(local),
        granted: false,
      );

      expect(events, ['ask']);
      expect(denied(), findsOne);

      await tester.tap(find.text(currentAppLocalizations.settings));
      await tester.pumpAndSettle();
      expect(events, ['ask', 'settings']);
    });

    hostWidgets('is not asked for by a public or a share link', (tester) async {
      const share = 'trojan://pass@192.168.1.2:443#LAN';
      decodesTo(share, [
        {'name': 'LAN', 'type': 'trojan', 'server': '192.168.1.2'},
      ]);
      await import(
        tester,
        (action) => tester.runAsync(() async {
          await action.addProfileFromLink(public);
          await action.addProfileFromLink(share);
          await action.addProfilesFromLinks([public, share]);
        }),
        granted: false,
      );

      expect(events, [public, public]);
      expect(container.read(profilesProvider), hasLength(2));
      expect(denied(), findsNothing);
    });

    hostWidgets('does not stand in the way off Android', (tester) async {
      await import(tester, (action) => action.addProfileFromLink(local));

      expect(events, [local]);
    });

    const batch = [local, public, 'http://nas.local/sub'];

    hostWidgets('is asked for once by a batch', (tester) async {
      await import(
        tester,
        (action) => action.addProfilesFromLinks(batch),
        granted: true,
      );

      expect(events.first, 'ask');
      expect(events.skip(1), unorderedEquals(batch));
    });

    hostWidgets('once denied leaves the public links of a batch', (
      tester,
    ) async {
      await import(
        tester,
        (action) => action.addProfilesFromLinks(batch),
        granted: false,
      );

      expect(events, ['ask', public]);
      expect(denied(), findsOne);
    });
  });
}
