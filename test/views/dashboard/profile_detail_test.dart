import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/dashboard/widgets/profile_detail.dart';
import 'package:fl_clash/views/proxies/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/added_rules_page.dart';
import '../../helpers/host_scaffold.dart';
import '../../helpers/shown_run.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_database_providers.dart';

class _RecordingSetupAction extends SetupAction {
  int applies = 0;

  @override
  void autoApplyEdits() => applies++;
}

class _RecordingProxiesAction extends ProxiesAction {
  final updated = <String>[];

  @override
  Future<void> updateProvider(
    ExternalProvider provider, {
    bool showLoading = false,
  }) async => updated.add(provider.name);
}

class _DisabledRuleIds extends ProfileDisabledRuleIds {
  _DisabledRuleIds(this.changes);

  final List<(int profile, int rule, bool disabled)> changes;

  @override
  Stream<List<int>> build(int profileId) => Stream.value(const []);

  @override
  void put(int ruleId) {
    changes.add((profileId, ruleId, true));
    state = AsyncData([...value, ruleId]);
  }

  @override
  void del(int ruleId) {
    changes.add((profileId, ruleId, false));
    state = AsyncData([...value]..remove(ruleId));
  }
}

ExternalProvider _provider(String name, String type) => ExternalProvider(
  name: name,
  type: type,
  count: 1,
  vehicleType: 'HTTP',
  updateAt: DateTime(2026),
);

Rule _rule(int id, String content) => Rule(
  id: id,
  ruleAction: RuleAction.DOMAIN,
  content: content,
  ruleTarget: 'DIRECT',
);

void main() {
  late _RecordingSetupAction setup;
  late _RecordingProxiesAction proxies;
  late List<(int, int, bool)> changes;

  final profile = Profile.normal(label: 'Mine').copyWith(id: 7);
  final tabs = find.byType(SegmentedControl<int>);

  Future<ProviderContainer> pumpDetail(
    WidgetTester tester, {
    List<ExternalProvider> providers = const [],
  }) async {
    setup = _RecordingSetupAction();
    proxies = _RecordingProxiesAction();
    changes = [];
    final container = containerFor(
      tester,
      profiles: [profile],
      overrides: [
        currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
        runStateProvider.overrideWith(ShownRun.new),
        providersProvider.overrideWithBuild((_, _) => providers),
        setupActionProvider.overrideWith(() => setup),
        proxiesActionProvider.overrideWith(() => proxies),
        scriptsProvider.overrideWith(TestScripts.new),
        profileRulesProvider.overrideWith2(
          (_) => TestProfileRules([_rule(1, 'own.example')]),
        ),
        globalRulesProvider.overrideWith(
          () => TestGlobalRules([_rule(2, 'shared.example')]),
        ),
        profileDisabledRuleIdsProvider.overrideWith2(
          (_) => _DisabledRuleIds(changes),
        ),
        sourcePreviewProvider(
          profile.id,
        ).overrideWithValue(const AsyncData(addedRulesOutbounds)),
      ],
    );
    container.shownRun.showCore(CoreStatus.connected);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: HostScaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showProfileDetailSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return container;
  }

  Finder switchOf(String content) => find.descendant(
    of: find.ancestor(of: find.text(content), matching: find.byType(RuleItem)),
    matching: find.byType(Switch),
  );

  testWidgets('has no tabs without providers', (tester) async {
    await pumpDetail(tester);

    expect(tabs, findsNothing);
    expect(find.text('own.example'), findsOneWidget);
    expect(find.text('shared.example'), findsOneWidget);
  });

  testWidgets('each group of providers updates only its own', (tester) async {
    await pumpDetail(
      tester,
      providers: [
        _provider('nodes', 'Proxy'),
        _provider('ads', 'Rule'),
        _provider('lan', 'Rule'),
      ],
    );
    await tester.tap(
      find.descendant(of: tabs, matching: find.text('External resources')),
    );
    await tester.pumpAndSettle();

    final groups = find.byType(ExternalProvidersSliver);
    expect(groups, findsNWidgets(2));
    Future<void> updateAll(int group) async {
      await tester.tap(
        find.descendant(
          of: find.descendant(
            of: groups.at(group),
            matching: find.byType(ListHeader),
          ),
          matching: find.byTooltip('Update'),
        ),
      );
      await tester.pumpAndSettle();
    }

    await updateAll(1);
    expect(proxies.updated, ['ads', 'lan']);
    proxies.updated.clear();
    await updateAll(0);
    expect(proxies.updated, ['nodes']);
  });

  testWidgets('a global rule is switched for this profile alone, and applied '
      'on closing, not on turning to another tab', (tester) async {
    await pumpDetail(tester, providers: [_provider('nodes', 'Proxy')]);
    await tester.tap(switchOf('shared.example'));
    await tester.pumpAndSettle();
    expect(changes, [(profile.id, 2, true)]);

    await tester.tap(
      find.descendant(of: tabs, matching: find.text('External resources')),
    );
    await tester.pumpAndSettle();
    expect(setup.applies, 0);

    await tester.tap(find.descendant(of: tabs, matching: find.text('Extend')));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(switchOf('shared.example')).value, isFalse);
    expect(setup.applies, 0);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ProfileDetailSheet), findsNothing);
    expect(setup.applies, 1);
  });
}
