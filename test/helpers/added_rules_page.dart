import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/run.dart' show OutboundRef, ProfilePreview;
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/profiles/extend/extend.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'host_scaffold.dart';
import 'test_app.dart';
import 'test_database_providers.dart';
import 'test_profiles.dart';

ProviderContainer containerFor(
  WidgetTester tester, {
  List<Override> overrides = const [],
  List<Profile>? profiles,
  Size size = const Size(1400, 1000),
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer(
    overrides: [
      initProvider.overrideWithBuild((_, _) => true),
      profilesProvider.overrideWith(
        profiles == null ? TestProfiles.new : () => TestProfiles(profiles),
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  globalState.container = container;
  container.read(viewSizeProvider.notifier).update((_) => size);
  return container;
}

Rule exitRule(int id, String exit) => Rule(
  id: id,
  ruleAction: RuleAction.DOMAIN,
  content: '$id.example',
  ruleTarget: exit,
  customExit: true,
);

const addedRulesOutbounds = ProfilePreview(
  proxies: [OutboundRef(name: 'HK', type: 'ss')],
  proxyGroups: [OutboundRef(name: 'Final', type: 'select')],
);

/// A profile's extension, whose source's last MATCH goes to Final.
Future<ProviderContainer> pumpAddedRulesPage(
  WidgetTester tester, {
  required Profile profile,
  required TestProfileRules own,
  List<Rule> global = const [],
  List<int> disabled = const [],
  AsyncValue<ProfilePreview?> config = const AsyncData(addedRulesOutbounds),
  List<Override> overrides = const [],
}) async {
  final container = containerFor(
    tester,
    profiles: [profile],
    overrides: [
      ...overrides,
      currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
      profileRulesProvider.overrideWith2((_) => own),
      globalRulesProvider.overrideWith(() => TestGlobalRules(global)),
      scriptsProvider.overrideWith(() => TestScripts(const [])),
      profileDisabledRuleIdsProvider.overrideWith2(
        (_) => TestProfileDisabledRuleIds(disabled),
      ),
      sourcePreviewProvider(profile.id).overrideWithValue(config),
      profileMatchTargetProvider(
        profile.id,
      ).overrideWithValue(const AsyncData('Final')),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TestApp(
        child: ProfileIdProvider(
          profileId: profile.id,
          child: const HostScaffold(body: ExtendContent()),
        ),
      ),
    ),
  );
  await tester.pump();
  return container;
}
