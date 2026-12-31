import 'dart:async';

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

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _StreamedRules extends ProfileRules {
  final Stream<List<Rule>> rules;

  _StreamedRules(this.rules);

  @override
  Stream<List<Rule>> build(int profileId) => rules;
}

class _NoGroups extends ProxyGroups {
  @override
  Stream<List<ProxyGroup>> build(int profileId) => Stream.value(const []);
}

class _NoProxies extends CustomProxies {
  @override
  Stream<List<CustomProxy>> build() => Stream.value(const []);
}

class _IdleSetupAction extends SetupAction {
  @override
  void autoApplyEdits() {}
}

enum _Edit { none, settings, rules }

void main() {
  final editor = find.byType(CustomProfileView);

  // The page turns a spinner for as long as its rules are not read.
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<ProviderContainer> open(
    WidgetTester tester,
    Profile profile,
    Stream<List<Rule>> rules,
  ) async {
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        profileRulesProvider.overrideWith2((_) => _StreamedRules(rules)),
        proxyGroupsProvider.overrideWith2((_) => _NoGroups()),
        customProfileDataProvider.overrideWith(
          (_, _) => const CustomProfileData(ruleTargets: {'DIRECT'}),
        ),
        setupActionProvider.overrideWith(_IdleSetupAction.new),
        customProxiesProvider.overrideWith(_NoProxies.new),
        customProxyCoreErrorsProvider.overrideWith((_) async => const {}),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: SizedBox()),
      ),
    );
    final navigator = globalState.navigatorKey.currentState!;
    unawaited(
      BaseNavigator.push(
        navigator.context,
        CustomProfileView(profileId: profile.id, isNew: true),
      ),
    );
    return container;
  }

  testWidgets('rows taller than the window leave its groups room to load', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rules = StreamController<List<Rule>>();
    addTearDown(rules.close);

    await open(tester, Profile.custom(label: 'mine'), rules.stream);
    await tester.pump();
    expect(find.byType(ActivityIndicator), findsNothing);
    expect(tester.takeException(), isNull);
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: editor, matching: find.byType(Scrollable)),
        )
        .position;
    expect(position.maxScrollExtent, greaterThan(0));
    await pumpFrames(tester);
  });

  for (final (name, edit) in [
    ('is dropped', _Edit.none),
    ('keeps its settings', _Edit.settings),
    ('keeps its rules', _Edit.rules),
  ]) {
    for (final pops in [true, false]) {
      testWidgets('a new profile left before its rules are read $name, '
          'pops: $pops', (tester) async {
        final profile = Profile.custom(label: 'Unnamed');
        final rules = StreamController<List<Rule>>();
        addTearDown(rules.close);
        final container = await open(tester, profile, rules.stream);
        final navigator = globalState.navigatorKey.currentState!;
        await pumpFrames(tester);
        if (edit == _Edit.settings) {
          container
              .read(profilesProvider.notifier)
              .updateProfile(
                profile.id,
                (profile) => profile.copyWith.overrides(
                  tunOverrideKeys: {TunOverrideKey.excludeInterface},
                ),
              );
          await tester.pump();
        }

        if (pops) {
          unawaited(navigator.maybePop());
        } else {
          navigator.removeRoute(ModalRoute.of(tester.element(editor))!);
        }
        await pumpFrames(tester);
        if (edit == _Edit.settings && pops) {
          await tester.tap(find.text(currentAppLocalizations.cancel));
          await pumpFrames(tester);
        }
        expect(editor, findsNothing);
        expect(container.read(profilesProvider), hasLength(1));

        rules.add([
          if (edit == _Edit.rules)
            const Rule(id: 1, content: 'a.example', ruleTarget: 'DIRECT'),
        ]);
        await pumpFrames(tester);
        expect(
          container.read(profilesProvider),
          hasLength(edit == _Edit.none ? 0 : 1),
        );
      });
    }
  }
}
