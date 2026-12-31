import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/run.dart' show OutboundRef, ProfilePreview;
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/extend/extend.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/apply_button.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/shown_run.dart';
import '../helpers/test_app.dart';
import '../helpers/test_database_providers.dart';
import '../helpers/test_profiles.dart';

class _RecordingSetupAction extends SetupAction {
  int leaveCalls = 0;
  int applyCalls = 0;
  bool applies = true;

  @override
  void autoApplyEdits() => leaveCalls++;

  @override
  Future<bool> applyProfile() async {
    applyCalls++;
    return applies;
  }
}

void main() {
  Future<_RecordingSetupAction> pumpExtendView(
    WidgetTester tester, {
    bool current = true,
    CoreStatus core = CoreStatus.connected,
    bool unapplied = false,
  }) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final profile = Profile.normal();
    final setupAction = _RecordingSetupAction();
    final container = ProviderContainer(
      overrides: [
        initProvider.overrideWithBuild((_, _) => true),
        runStateProvider.overrideWith(ShownRun.new),
        globalRulesProvider.overrideWith(TestGlobalRules.new),
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        currentProfileIdProvider.overrideWithBuild(
          (_, _) => current ? profile.id : profile.id + 1,
        ),
        profileRulesProvider.overrideWith2((_) => TestProfileRules()),
        profileDisabledRuleIdsProvider.overrideWith2(
          (_) => TestProfileDisabledRuleIds(),
        ),
        scriptsProvider.overrideWith(
          () => TestScripts([
            Script(id: 10, label: 'alpha', lastUpdateTime: DateTime(2026)),
          ]),
        ),
        sourcePreviewProvider(profile.id).overrideWithValue(
          const AsyncData(
            ProfilePreview(
              proxies: [OutboundRef(name: 'DIRECT', type: 'Direct')],
              proxyGroups: [],
            ),
          ),
        ),
        setupActionProvider.overrideWith(() => setupAction),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1400, 1000));
    container.shownRun.showCore(core, {'unapplied': unapplied});
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: HostScaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  CardPageRoute<void>(
                    builder: (_) => ExtendView(profileId: profile.id),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return setupAction;
  }

  Future<void> selectScript(WidgetTester tester) async {
    await tester.tap(find.text(currentAppLocalizations.extendScript));
    await tester.pumpAndSettle();
    await tester.tap(find.text('alpha'));
    await tester.pumpAndSettle();
  }

  testWidgets('runs the script ahead of the added rules', (tester) async {
    await pumpExtendView(tester);
    final l10n = currentAppLocalizations;
    expect(find.text('alpha'), findsNothing);
    expect(find.text(l10n.addedRulesAfterScript), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(l10n.extendScript)).dy,
      lessThan(tester.getTopLeft(find.text(l10n.addedRules)).dy),
    );

    await selectScript(tester);
    expect(find.text('alpha'), findsOneWidget);
  });

  Future<void> leave(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  }

  testWidgets('can apply at once what the host says is not applied', (
    tester,
  ) async {
    final setupAction = await pumpExtendView(tester);
    final run = globalState.container.shownRun;
    expect(canApply(tester), isFalse);

    run.showCore(CoreStatus.connected, {'unapplied': true});
    await tester.pump();
    expect(canApply(tester), isTrue);
    await tester.tap(applyButton());
    await tester.pump();
    expect(canApply(tester), isFalse);
    run.showCore(CoreStatus.connected);
    await tester.pumpAndSettle();

    expect(setupAction.applyCalls, 1);
    expect(find.text(currentAppLocalizations.applied), findsOneWidget);
    expect(canApply(tester), isFalse);
  });

  testWidgets('a failed apply can be tried again', (tester) async {
    final setupAction = await pumpExtendView(tester, unapplied: true);
    setupAction.applies = false;
    await tester.tap(applyButton());
    await tester.pumpAndSettle();

    expect(setupAction.applyCalls, 1);
    expect(find.text(currentAppLocalizations.applied), findsNothing);
    expect(canApply(tester), isTrue);
  });

  testWidgets('has no button without a Core', (tester) async {
    await pumpExtendView(
      tester,
      core: CoreStatus.disconnected,
      unapplied: true,
    );
    expect(applyButton(), findsNothing);
  });

  testWidgets('applies on leaving without asking', (tester) async {
    final setupAction = await pumpExtendView(tester);
    await selectScript(tester);
    await leave(tester);

    expect(find.byType(AlertDialog), findsNothing);
    expect(setupAction.leaveCalls, 1);
  });

  testWidgets('leaving a profile not in use asks the host once', (
    tester,
  ) async {
    final setupAction = await pumpExtendView(
      tester,
      current: false,
      unapplied: true,
    );
    expect(applyButton(), findsNothing);
    await leave(tester);

    expect(setupAction.leaveCalls, 1);
  });
}
