import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/custom/custom.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/custom_profile_fakes.dart';
import '../helpers/shown_run.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _Setup extends SetupAction {
  var asked = 0;
  var applied = 0;

  @override
  void autoApplyEdits() => asked++;

  @override
  void applyProfileLater() => applied++;
}

class _Groups extends ProxyGroups {
  @override
  Stream<List<ProxyGroup>> build(int profileId) => Stream.value(const [
    ProxyGroup(id: 1, name: 'Proxy', type: GroupType.Selector, proxies: ['HK']),
  ]);
}

CustomProxy _proxy(int id, String name) => CustomProxy(
  id: id,
  definition: {
    'name': name,
    'type': 'ss',
    'server': 'example.com',
    'port': 443,
    'cipher': 'aes-128-gcm',
    'password': 'password',
  },
);

void main() {
  setUpAll(() => registerFallbackValue(<Map<String, dynamic>>[]));

  final profile = Profile.custom(
    label: 'mine',
  ).copyWith(overrides: const ProfileOverrides(profileProxies: [1, 2]));
  late _Setup setup;
  late RecordingCustomProxies proxies;

  /// Another profile is the one in use.
  Future<ProviderContainer> open(WidgetTester tester) async {
    setTestView(tester, const Size(1400, 1000));
    setup = _Setup();
    proxies = RecordingCustomProxies([_proxy(1, 'HK'), _proxy(2, 'JP')]);
    final mocks = coreMocks();
    when(
      () => mocks.api.validateProxies(any()),
    ).thenAnswer((_) async => const {});
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        currentProfileIdProvider.overrideWithBuild((_, _) => profile.id + 1),
        runStateProvider.overrideWith(ShownRun.new),
        ...emptyCustomSources(),
        proxyGroupsProvider.overrideWith2((_) => _Groups()),
        customProxiesProvider.overrideWith(() => proxies),
        customGroupNamesProvider.overrideWith((_) => Stream.value(const {})),
        customProxyCoreErrorsProvider.overrideWith((_) async => const {}),
        setupActionProvider.overrideWith(() => setup),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1400, 1000));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: CustomProfileView(profileId: profile.id)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(currentAppLocalizations.proxies));
    await tester.pumpAndSettle();
    return container;
  }

  Finder removeOf(String name) => find.descendant(
    of: find.widgetWithText(DecorationListItem, name),
    matching: find.byType(IconButton),
  );

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  testWidgets('removing takes a proxy from the profile alone, and one a group '
      'names stays', (tester) async {
    final container = await open(tester);
    expect(tester.widget<IconButton>(removeOf('HK')).onPressed, isNull);

    await tester.tap(removeOf('JP'));
    await tester.pumpAndSettle();

    final overrides = container.read(profileProvider(profile.id))!.overrides;
    expect(overrides.profileProxies, [1]);
    expect(find.text('JP'), findsNothing);
    expect(proxies.deleted, isEmpty);
    expect(proxies.value.map((proxy) => proxy.name), ['HK', 'JP']);
  });

  testWidgets('a proxy opened and left as it was applies nothing on leaving '
      'the page', (tester) async {
    await open(tester);
    await tester.tap(find.text('JP'));
    await tester.pumpAndSettle();
    await back(tester);
    await back(tester);

    expect(find.text(currentAppLocalizations.rule), findsOneWidget);
    expect((setup.asked, setup.applied), (0, 0));
  });

  testWidgets('a proxy edited from a profile not in use is for the host to '
      'apply, once, as the profile is left', (tester) async {
    await open(tester);
    await tester.tap(find.text('JP'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'example.com'),
      'other.example.com',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(TextButton, currentAppLocalizations.save),
    );
    await tester.pumpAndSettle();
    expect(proxies.saved.single.server, 'other.example.com');
    await back(tester);
    expect((setup.asked, setup.applied), (0, 0));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect((setup.asked, setup.applied), (1, 0));
  });
}
