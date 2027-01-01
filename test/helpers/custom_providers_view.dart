import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/custom/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';
import 'test_profiles.dart';

const providersProfileId = 1;

class _TestProxyGroups extends ProxyGroups {
  _TestProxyGroups(this.groups);

  final List<ProxyGroup> groups;

  @override
  Stream<List<ProxyGroup>> build(int profileId) => Stream.value(groups);
}

class _TestProfileRules extends ProfileRules {
  _TestProfileRules(this.rules);

  final List<Rule> rules;

  @override
  Stream<List<Rule>> build(int profileId) => Stream.value(rules);
}

const cnRuleProvider = ClashProvider(
  id: 1,
  label: 'cn',
  url: 'https://example.com/cn.yaml',
  behavior: RuleProviderBehavior.domain,
);

class _TestClashProviders extends ClashProviders {
  @override
  Stream<List<ClashProvider>> build() => Stream.value(const [cnRuleProvider]);
}

class _TestCustomProxies extends CustomProxies {
  @override
  Stream<List<CustomProxy>> build() => Stream.value(const []);
}

/// Stands for the host, which answers at once unless [answer] is held.
class TestProvidersAction extends ProfilesAction {
  final saved = <({String? from, String name, String source})>[];
  final deleted = <String>[];
  Completer<void>? answer;

  @override
  Future<void> saveProxyProvider(
    int profileId, {
    String? from,
    required String name,
    required String source,
    required ProxyProviderOptions options,
  }) async {
    saved.add((from: from, name: name, source: source));
    await answer?.future;
    final profiles = ref.read(profilesProvider.notifier);
    final profile = ref.read(profilesProvider).getProfile(profileId)!;
    await profiles.put(
      profile.copyWith(
        overrides: profile.overrides.copyWith(
          proxyProviders: {...profile.overrides.proxyProviders, name: options},
        ),
      ),
    );
  }

  @override
  Future<void> deleteProxyProvider(int profileId, String name) async {
    deleted.add(name);
  }
}

Future<TestProvidersAction> pumpProvidersView(
  WidgetTester tester, {
  List<ProxyGroup> groups = const [],
  List<Rule> rules = const [],
  ProfileOverrides overrides = const ProfileOverrides(),
  bool loaded = true,
  Size size = const Size(1200, 1000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final actions = TestProvidersAction();
  final container = ProviderContainer(
    overrides: [
      profilesActionProvider.overrideWith(() => actions),
      profilesProvider.overrideWith(
        () => TestProfiles([
          Profile(
            id: providersProfileId,
            label: 'mine',
            type: ProfileType.custom,
            autoUpdateDuration: Duration.zero,
            overrides: overrides,
          ),
          Profile.normal(
            label: 'sub',
            url: 'https://example.com/sub',
          ).copyWith(id: 2, lastUpdateDate: DateTime.now()),
        ]),
      ),
      proxyGroupsProvider.overrideWith2((_) => _TestProxyGroups(groups)),
      profileRulesProvider.overrideWith2((_) => _TestProfileRules(rules)),
      clashProvidersProvider.overrideWith(_TestClashProviders.new),
      customProxiesProvider.overrideWith(_TestCustomProxies.new),
      customProfileDataProvider(providersProfileId).overrideWithValue(
        loaded
            ? const CustomProfileData(
                proxyProviders: {'sub'},
                ruleProviders: {'cn'},
              )
            : null,
      ),
    ],
  );
  addTearDown(container.dispose);
  globalState.container = container;
  container.read(viewSizeProvider.notifier).update((_) => size);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const TestApp(child: CustomProvidersView(providersProfileId)),
    ),
  );
  await tester.pump();
  await tester.pump();
  return actions;
}

ProfileOverrides providersOverrides() => globalState.container
    .read(profilesProvider)
    .getProfile(providersProfileId)!
    .overrides;

Finder providerNameField() => find.descendant(
  of: find.widgetWithText(FormRow, currentAppLocalizations.name),
  matching: find.byType(EditableText),
);

Finder providerSaveButton() =>
    find.widgetWithText(TextButton, currentAppLocalizations.save);

const usingSub = [
  ProxyGroup(id: 1, name: 'g', type: GroupType.Selector, use: ['sub']),
];
