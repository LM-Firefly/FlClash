import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/rule.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/test_app.dart';
import '../helpers/test_database_providers.dart';
import '../helpers/host_scaffold.dart';
import 'package:prism_ui/prism_ui.dart';

class _RecordingGlobalRules extends TestGlobalRules {
  _RecordingGlobalRules(super.initial);

  final deleted = <List<int>>[];

  @override
  void delAll(Iterable<int> ruleIds) {
    deleted.add(List<int>.from(ruleIds));
  }
}

Rule _rule(int id, String content) {
  return Rule(id: id, content: content, ruleTarget: 'DIRECT');
}

Finder _barAction(String tooltip) =>
    find.descendant(of: find.byType(AppBar), matching: find.byTooltip(tooltip));

Future<void> _tapBarAction(WidgetTester tester, String tooltip) async {
  await tester.tap(find.byTooltip(tooltip).hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  late _RecordingGlobalRules rules;

  Future<void> pumpRules(
    WidgetTester tester,
    List<Rule> initial, {
    bool pushed = false,
  }) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    rules = _RecordingGlobalRules(initial);
    container = ProviderContainer(
      overrides: [globalRulesProvider.overrideWith(() => rules)],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1200, 2400));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: pushed
              ? HostScaffold(
                  body: Builder(
                    builder: (context) => TextButton(
                      onPressed: () => Navigator.of(context).push(
                        CardPageRoute<void>(
                          builder: (_) => const AddedRulesView(),
                        ),
                      ),
                      child: const Text('open'),
                    ),
                  ),
                )
              : const AddedRulesView(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (pushed) {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('shows the empty state without any rule', (tester) async {
    await pumpRules(tester, const []);

    expect(find.byType(NullStatus), findsOneWidget);
    expect(find.byTooltip(currentAppLocalizations.add), findsOneWidget);
  });

  testWidgets('lists every rule when the store is populated', (tester) async {
    await pumpRules(tester, [_rule(1, 'a.com'), _rule(2, 'b.com')]);

    expect(find.byType(NullStatus), findsNothing);
    expect(find.text('a.com'), findsOneWidget);
    expect(find.text('b.com'), findsOneWidget);
  });

  testWidgets('a spaced rule row keeps the height of a divided one', (
    tester,
  ) async {
    await pumpRules(tester, [_rule(1, 'a.com'), _rule(2, 'b.net')]);
    Rect row(int index) => tester.getRect(
      find.descendant(
        of: find.byType(RuleItem).at(index),
        matching: find.byType(CardSurface),
      ),
    );
    final height = row(0).height;

    container
        .read(themeSettingProvider.notifier)
        .update((state) => state.copyWith(listStyle: ListStyle.segmented));
    await tester.pumpAndSettle();

    expect(row(1).top - row(0).bottom, 2);
    expect(row(0).height, height);
  });

  testWidgets('the TAILSCALE policy is valid only while Tailscale is on', (
    tester,
  ) async {
    await pumpRules(tester, const [
      Rule(id: 1, content: 'ts.net', ruleTarget: tailscaleOutbound),
    ]);
    final invalid = find.byTooltip(currentAppLocalizations.tip);
    expect(invalid, findsOneWidget);

    container.read(tailscaleSettingProvider.notifier).value = const Tailscale(
      enable: true,
    );
    await tester.pumpAndSettle();
    expect(invalid, findsNothing);

    container.read(tailscaleSettingProvider.notifier).value = const Tailscale();
    await tester.pumpAndSettle();
    expect(invalid, findsOneWidget);
  });

  testWidgets('the rule form offers TAILSCALE only with an exit node or once '
      'picked', (tester) async {
    await pumpRules(tester, [_rule(1, 'a.com')]);
    void useExit(String exitNode) =>
        container.read(tailscaleSettingProvider.notifier).value = Tailscale(
          enable: true,
          exitNode: exitNode,
        );
    Finder inMenu(String text) =>
        find.descendant(of: find.byType(PopupMenu), matching: find.text(text));
    Future<void> openTargets() async {
      await tester.tap(find.text(currentAppLocalizations.splitStrategy));
      await tester.pumpAndSettle();
    }

    Future<void> pick(String target) async {
      await tester.ensureVisible(inMenu(target));
      await tester.pumpAndSettle();
      await tester.tap(inMenu(target));
      await tester.pumpAndSettle();
    }

    useExit('');
    await tester.tap(find.text('a.com'));
    await tester.pumpAndSettle();
    await openTargets();
    expect(inMenu('GLOBAL'), findsOneWidget);
    expect(inMenu(tailscaleOutbound), findsNothing);
    await pick('DIRECT');

    useExit('100.64.0.2');
    await tester.pumpAndSettle();
    await openTargets();
    await pick(tailscaleOutbound);

    useExit('');
    await tester.pumpAndSettle();
    await openTargets();
    expect(inMenu(tailscaleOutbound), findsOneWidget);
    await pick('DIRECT');
    await openTargets();
    expect(inMenu(tailscaleOutbound), findsNothing);
  });

  testWidgets('a policy only a profile can define is not marked invalid', (
    tester,
  ) async {
    await pumpRules(tester, const [
      Rule(id: 1, content: 'a.com', ruleTarget: 'Scripted'),
    ]);

    expect(find.text('Scripted'), findsOneWidget);
    expect(find.byTooltip(currentAppLocalizations.tip), findsNothing);
  });

  testWidgets('checking a rule enters selection mode', (tester) async {
    await pumpRules(tester, [_rule(1, 'a.com'), _rule(2, 'b.com')]);

    expect(_barAction(currentAppLocalizations.delete), findsNothing);

    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();

    expect(_barAction(currentAppLocalizations.selectAll), findsOneWidget);
    expect(_barAction(currentAppLocalizations.delete), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byGlyph(AppGlyphs.more),
      ),
      findsNothing,
    );
  });

  testWidgets('select all covers every rule and toggles back off', (
    tester,
  ) async {
    await pumpRules(tester, [_rule(1, 'a.com'), _rule(2, 'b.com')]);

    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await _tapBarAction(tester, currentAppLocalizations.selectAll);
    await _tapBarAction(tester, currentAppLocalizations.delete);
    await tester.tap(find.text(currentAppLocalizations.delete));
    await tester.pumpAndSettle();

    expect(rules.deleted, [
      unorderedEquals(<int>[1, 2]),
    ]);
  });

  testWidgets('declining the delete dialog keeps every rule', (tester) async {
    await pumpRules(tester, [_rule(1, 'a.com'), _rule(2, 'b.com')]);

    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await _tapBarAction(tester, currentAppLocalizations.delete);
    await tester.tap(find.text(currentAppLocalizations.cancel));
    await tester.pumpAndSettle();

    expect(rules.deleted, isEmpty);
    expect(_barAction(currentAppLocalizations.delete), findsOneWidget);
  });

  testWidgets('deleting only removes the selected rule', (tester) async {
    await pumpRules(tester, [_rule(1, 'a.com'), _rule(2, 'b.com')]);

    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await _tapBarAction(tester, currentAppLocalizations.delete);
    await tester.tap(find.text(currentAppLocalizations.delete));
    await tester.pumpAndSettle();

    expect(rules.deleted, [
      [2],
    ]);
  });

  testWidgets('drags back to its opener unless rules are selected', (
    tester,
  ) async {
    await pumpRules(tester, [_rule(1, 'a.com')], pushed: true);
    Future<void> dragBack() async {
      await tester.timedDrag(
        find.text('a.com'),
        const Offset(800, 0),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await dragBack();
    expect(find.text('a.com'), findsOneWidget);

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await dragBack();
    expect(find.text('a.com'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  group('search', () {
    Future<void> search(WidgetTester tester, String query) async {
      await tester.tap(find.byGlyph(AppGlyphs.search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
    }

    testWidgets('lists only the matching rules and stops reordering', (
      tester,
    ) async {
      await pumpRules(tester, [_rule(1, 'a.com'), _rule(2, 'b.net')]);
      expect(find.byType(SliverPrismReorderableList), findsOneWidget);

      await search(tester, 'NET');

      expect(find.text('b.net'), findsOneWidget);
      expect(find.text('a.com'), findsNothing);
      expect(find.byType(SliverPrismReorderableList), findsNothing);
    });

    testWidgets('tells a screen reader how many rules there are', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpRules(tester, [
        _rule(1, 'a.com'),
        _rule(2, 'b.net'),
        _rule(3, 'c.net'),
      ]);
      final list = find.semantics.byPredicate(
        (node) => node.getSemanticsData().scrollChildCount != null,
      );
      int? count() =>
          list.evaluate().single.getSemanticsData().scrollChildCount;
      expect(count(), 3);

      await search(tester, 'NET');

      expect(count(), 2);
      semantics.dispose();
    });

    testWidgets('matches the rule type and the target', (tester) async {
      await pumpRules(tester, [
        _rule(1, 'a.com'),
        const Rule(id: 2, ruleAction: RuleAction.GEOIP, content: 'CN'),
      ]);

      await search(tester, 'geoip');
      expect(find.text('CN'), findsOneWidget);
      expect(find.text('a.com'), findsNothing);

      await tester.enterText(find.byType(TextField), 'direct');
      await tester.pumpAndSettle();
      expect(find.text('a.com'), findsOneWidget);
      expect(find.text('CN'), findsNothing);
    });

    testWidgets('entering and leaving selection keep the search results', (
      tester,
    ) async {
      await pumpRules(tester, [
        for (var index = 0; index < 100; index++)
          _rule(index + 1, 'node$index.test'),
      ]);
      await search(tester, 'node9');

      for (final editing in [true, false]) {
        await tester.tap(find.byType(Checkbox).first);
        await tester.pumpAndSettle();
        final rows = tester.widgetList<RuleItem>(find.byType(RuleItem));
        expect(rows.first.isSelected, editing);
        expect(rows, hasLength(11));
        expect(rows.every((row) => row.isEditing == editing), isTrue);
      }
    });

    testWidgets('checking another match only rebuilds the changed rule', (
      tester,
    ) async {
      await pumpRules(tester, [
        _rule(1, 'a.com'),
        _rule(2, 'b.com'),
        _rule(3, 'c.net'),
      ]);
      await search(tester, 'com');
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();

      final rebuilt = <int>[];
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget case RuleItem(:final rule)) rebuilt.add(rule.id);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      await tester.tap(find.byType(Checkbox).last);
      await tester.pumpAndSettle();

      expect(rebuilt, [2]);
      expect(
        tester
            .widgetList<RuleItem>(find.byType(RuleItem))
            .map((row) => row.isSelected),
        [true, true],
      );
    });

    testWidgets('select all and delete reach only the matches', (tester) async {
      await pumpRules(tester, [
        _rule(1, 'a.com'),
        _rule(2, 'b.com'),
        _rule(3, 'c.net'),
      ]);

      await search(tester, 'com');
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await _tapBarAction(tester, currentAppLocalizations.selectAll);
      await _tapBarAction(tester, currentAppLocalizations.delete);
      await tester.tap(find.text(currentAppLocalizations.delete));
      await tester.pumpAndSettle();

      expect(rules.deleted, [
        unorderedEquals(<int>[1, 2]),
      ]);
    });
  });
}
