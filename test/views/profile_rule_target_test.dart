import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/host/run.dart' show OutboundRef, ProfilePreview;
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/profiles/extend/added_rules.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/added_rules_page.dart';
import '../helpers/selection_sheet.dart';
import '../helpers/test_database_providers.dart';

void main() {
  testWidgets('a rule naming an outbound the profile lacks shows invalid', (
    tester,
  ) async {
    await pumpAddedRulesPage(
      tester,
      profile: Profile.normal(),
      own: TestProfileRules([
        Rule.parse('DOMAIN,kept.example,Final', id: 1),
        Rule.parse('DOMAIN,gone.example,Gone', id: 2),
        Rule.parse('DOMAIN,global.example,GLOBAL', id: 3),
      ]),
    );

    final invalid = find.byTooltip(currentAppLocalizations.tip);
    expect(invalid, findsOneWidget);
    expect(
      tester
          .widget<RuleItem>(
            find.ancestor(of: invalid, matching: find.byType(RuleItem)),
          )
          .rule
          .ruleTarget,
      'Gone',
    );
  });

  Future<void> openRuleTarget(WidgetTester tester, {String? edit}) async {
    final l10n = currentAppLocalizations;
    await tester.tap(
      edit == null ? find.byTooltip(l10n.add).last : find.text(edit),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.splitStrategy).last);
    await tester.pumpAndSettle();
  }

  testWidgets('a rule picks a group from the profile and saves its name', (
    tester,
  ) async {
    final l10n = currentAppLocalizations;
    final own = TestProfileRules([exitRule(1, 'Own')]);
    await pumpAddedRulesPage(
      tester,
      profile: Profile.normal(),
      global: [exitRule(2, 'Media'), exitRule(3, 'Off')],
      disabled: [3],
      own: own,
    );
    await openRuleTarget(tester);

    const inSheet = inSelectionSheet;
    await openSection(tester, l10n.existingExits);
    expect(inSheet('Media'), findsOneWidget);
    expect(inSheet('Off'), findsNothing);
    expect(inSheet('Own'), findsNothing);
    expect(inSheet(l10n.customExit), findsNothing);
    expect(inSheet(l10n.exitDefault), findsNothing);
    await pickInSection(tester, l10n.ruleTarget, 'Final');
    await tester.enterText(find.byType(TextFormField), 'new.example');
    await tester.tap(find.widgetWithText(TextButton, l10n.save));
    await tester.pumpAndSettle();

    expect(own.saved.single.ruleTarget, 'Final');
    expect(own.saved.single.customExit, isFalse);
    expect(tester.takeException(), null);
  });

  testWidgets('a group of a type the app does not know can still be picked', (
    tester,
  ) async {
    final l10n = currentAppLocalizations;
    await pumpAddedRulesPage(
      tester,
      profile: Profile.normal(),
      own: TestProfileRules(const []),
      config: const AsyncData(
        ProfilePreview(
          proxies: [],
          proxyGroups: [
            OutboundRef(name: 'Known', type: 'url-test'),
            OutboundRef(name: 'Strange', type: 'future'),
            OutboundRef(name: 'Untyped', type: ''),
          ],
        ),
      ),
    );
    await openRuleTarget(tester);
    await openSection(tester, l10n.ruleTarget);

    for (final text in ['Known', 'URLTest', 'Strange', 'future', 'Untyped']) {
      expect(inSelectionSheet(text), findsOneWidget, reason: text);
    }
    expect(tester.takeException(), null);
  });

  testWidgets('the target sheet follows the exit node in offering TAILSCALE', (
    tester,
  ) async {
    final container = await pumpAddedRulesPage(
      tester,
      profile: Profile.normal(),
      own: TestProfileRules(const []),
    );
    Future<void> useExit(String exitNode) async {
      container.read(tailscaleSettingProvider.notifier).value = Tailscale(
        enable: true,
        exitNode: exitNode,
      );
      await tester.pumpAndSettle();
    }

    final tailscale = inSelectionSheet(tailscaleOutbound);
    await useExit('');
    await openRuleTarget(tester);
    expect(inSelectionSheet('GLOBAL'), findsOneWidget);
    expect(tailscale, findsNothing);

    await useExit('100.64.0.2');
    expect(tailscale, findsOneWidget);
    await useExit('');
    expect(tailscale, findsNothing);
    expect(tester.takeException(), null);
  });

  testWidgets(
    'without an exit node only the exit on TAILSCALE still lists it',
    (tester) async {
      final container = await pumpAddedRulesPage(
        tester,
        profile: Profile.normal().copyWith(
          exitTargets: const {'Media': tailscaleOutbound},
        ),
        own: TestProfileRules([exitRule(1, 'Media'), exitRule(2, 'AI')]),
      );
      container.read(tailscaleSettingProvider.notifier).value = const Tailscale(
        enable: true,
      );
      await tester.pumpAndSettle();
      Future<void> openExit(String exit) async {
        await tester.tap(
          find.descendant(
            of: find.byType(ExitsSection),
            matching: find.text(exit),
          ),
        );
        await tester.pumpAndSettle();
      }

      final tailscale = inSelectionSheet(tailscaleOutbound);
      await openExit('Media');
      expect(tailscale, findsNWidgets(2), reason: 'the header and the row');
      await tester.tap(tailscale.last);
      await tester.pumpAndSettle();
      expect(
        container.read(profilesProvider).single.exitTargets['Media'],
        tailscaleOutbound,
      );

      await openExit('AI');
      await openSection(tester, currentAppLocalizations.basicStrategy);
      expect(inSelectionSheet('GLOBAL'), findsOneWidget);
      expect(tailscale, findsNothing);
    },
  );

  testWidgets('a rule picks an exit global rules use', (tester) async {
    final l10n = currentAppLocalizations;
    final own = TestProfileRules(const []);
    await pumpAddedRulesPage(
      tester,
      profile: Profile.normal(),
      global: [exitRule(2, 'Media')],
      own: own,
    );
    await openRuleTarget(tester);
    final media = inSelectionSheet('Media');
    await openSection(tester, l10n.existingExits);
    expect(media, findsOneWidget);
    // Clears the docked search, which floats over the end of the list.
    await Scrollable.ensureVisible(tester.element(media), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(media);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'new.example');
    await tester.tap(find.widgetWithText(TextButton, l10n.save));
    await tester.pumpAndSettle();

    expect(own.saved.single.ruleTarget, 'Media');
    expect(own.saved.single.customExit, isTrue);
  });

  testWidgets('editing a rule on an exit no global rule uses keeps it', (
    tester,
  ) async {
    final l10n = currentAppLocalizations;
    final own = TestProfileRules([exitRule(1, 'Legacy')]);
    await pumpAddedRulesPage(tester, profile: Profile.normal(), own: own);
    await openRuleTarget(tester, edit: '1.example');

    final sheet = find.byType(SelectionSheet<OutboundPick>);
    expect(
      find.descendant(of: sheet, matching: find.text(l10n.existingExits)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('Legacy')),
      findsNWidgets(2),
    );
    await tester.tap(
      find.descendant(of: sheet, matching: find.text('Legacy')).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, l10n.save));
    await tester.pumpAndSettle();

    expect(own.saved.single.ruleTarget, 'Legacy');
    expect(own.saved.single.customExit, isTrue);
  });
}
