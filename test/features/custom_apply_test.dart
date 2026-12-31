import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/custom/custom.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/apply_button.dart';
import '../helpers/shown_run.dart';
import '../helpers/test_app.dart';
import '../helpers/test_database_providers.dart';
import '../helpers/test_profiles.dart';

class _RecordingSetupAction extends SetupAction {
  int leaveCalls = 0;

  @override
  void autoApplyEdits() => leaveCalls++;
}

class _ProxyGroups extends ProxyGroups {
  @override
  Stream<List<ProxyGroup>> build(int profileId) => Stream.value(_groups);
}

const _groups = [
  ProxyGroup(id: 1, name: 'Proxy', type: GroupType.Selector, proxies: ['n']),
];

Profile _overridden(Profile profile) => profile.copyWith.overrides(
  tunOverrideKeys: {TunOverrideKey.excludeInterface},
);

Profile _renamed(Profile profile) => profile.copyWith(label: 'renamed');

void main() {
  final created = DateTime(2020);
  final profile = Profile.custom(
    label: 'mine',
  ).copyWith(lastUpdateDate: created);
  late _RecordingSetupAction setup;

  Future<ProviderContainer> pumpCustom(
    WidgetTester tester, {
    bool current = true,
  }) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    setup = _RecordingSetupAction();
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        currentProfileIdProvider.overrideWithBuild(
          (_, _) => current ? profile.id : profile.id + 1,
        ),
        runStateProvider.overrideWith(ShownRun.new),
        profileRulesProvider.overrideWith2((_) => TestProfileRules()),
        proxyGroupsProvider.overrideWith2((_) => _ProxyGroups()),
        customProxiesProvider.overrideWithBuild(
          (_, _) => Stream.value(const []),
        ),
        customProfileDataProvider(profile.id).overrideWithValue(
          const CustomProfileData(
            proxyGroups: _groups,
            ruleTargets: {'DIRECT', 'Proxy'},
            proxies: {'n'},
          ),
        ),
        customProxyCoreErrorsProvider.overrideWith((_) async => const {}),
        setupActionProvider.overrideWith(() => setup),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1400, 1000));
    container.shownRun.showCore(CoreStatus.connected);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: CustomProfileView(profileId: profile.id)),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> edit(
    WidgetTester tester,
    ProviderContainer container,
    Profile Function(Profile profile) change,
  ) async {
    container.read(profilesProvider.notifier).updateProfile(profile.id, change);
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  for (final (name, change) in [
    ('an override', _overridden),
    ('a new name', _renamed),
  ]) {
    testWidgets('$name stamps the profile', (tester) async {
      final container = await pumpCustom(tester);
      await edit(tester, container, change);

      await unmount(tester);

      expect(setup.leaveCalls, 1);
      final stamp = container.read(profileProvider(profile.id))!.lastUpdateDate;
      expect(stamp!.isAfter(created), isTrue);
    });
  }

  testWidgets('leaving a profile not in use asks the host once, which applies '
      'what that changed of the running one', (tester) async {
    final container = await pumpCustom(tester, current: false);
    await edit(tester, container, _overridden);
    expect(applyButton(), findsNothing);

    await unmount(tester);
    expect(setup.leaveCalls, 1);
  });
}
