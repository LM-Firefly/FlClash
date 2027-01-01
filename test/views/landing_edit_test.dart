import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/profiles/extend/landing_edit.dart';
import 'package:fl_clash/views/profiles/extend/landings.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/landings.dart';
import '../helpers/test_app.dart';

const _home = LinkedProxy(proxy: 1, name: 'Home');
const _far = LinkedProxy(name: 'far');

void main() {
  late ProviderContainer container;

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  Future<LandingChoices> choices() async =>
      listedChoices(['G', 'H', 'I'], ['near', 'far']);

  Future<void> open(
    WidgetTester tester,
    Widget Function(int profileId) page, {
    ProfileOverrides overrides = const ProfileOverrides(),
    List<Landing> Function()? landings,
    Future<LandingChoices> Function()? ask,
  }) async {
    setTestView(tester, const Size(500, 1400));
    container = landingContainer(
      overrides: overrides,
      landings: landings,
      choices: ask ?? choices,
    );
    addTearDown(container.dispose);
    final profileId = container.read(currentProfileIdProvider)!;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: HostScaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => BaseNavigator.push(context, page(profileId)),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  ProfileOverrides stored() =>
      container.read(currentProfileProvider)!.overrides;

  int writes() =>
      (container.read(profilesProvider.notifier) as CountedProfiles).writes;

  Finder save() => find.byWidgetPredicate(
    (widget) =>
        widget is IconButton && widget.tooltip == currentAppLocalizations.save,
  );

  bool canSave(WidgetTester tester) =>
      tester.widget<IconButton>(save()).onPressed != null;

  // After the head of its block, which names what is picked.
  Finder row(String name) => find.widgetWithText(DecorationListItem, name).last;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, warnIfMissed: false);
    await tester.pumpAndSettle();
  }

  Future<void> unfold(WidgetTester tester, {bool ofProfile = false}) async {
    final l = currentAppLocalizations;
    await tap(tester, find.text(l.proxyGroup));
    await tap(
      tester,
      find.text(ofProfile ? l.landingFromProfile : l.localProxies).last,
    );
  }

  bool isPicked(WidgetTester tester, String name) =>
      tester.widget<DecorationListItem>(row(name)).isSelected ?? false;

  testWidgets('groups picked together are written once, and one that already '
      'exits by a proxy cannot be picked', (tester) async {
    await open(
      tester,
      LandingEditView.new,
      overrides: const ProfileOverrides(landingProxies: {'G': _far}),
      landings: () => [landing('G', 'far')],
    );
    await unfold(tester);
    expect(
      find.text(currentAppLocalizations.landingPairedWith('far')),
      findsOneWidget,
    );

    for (final name in ['G', 'H', 'I']) {
      await tap(tester, row(name));
    }
    expect(isPicked(tester, 'G'), isFalse);
    expect(canSave(tester), isFalse);
    await tap(tester, row('Home'));
    await tap(tester, save());

    expect(writes(), 1);
    expect(stored().landingProxies, {'G': _far, 'H': _home, 'I': _home});
    expect(find.byType(LandingEditView), findsNothing);
  });

  testWidgets('an edited pair does not stand in its own way, and keeps its '
      'place', (tester) async {
    await open(
      tester,
      (id) => LandingEditView(
        id,
        editing: (kind: LinkKind.group, key: 'G', to: _far),
      ),
      overrides: const ProfileOverrides(
        landingProxies: {'G': _far, 'H': _home},
      ),
      landings: () => [landing('G', 'far'), landing('H', 'Home')],
    );
    await unfold(tester);
    expect(isPicked(tester, 'G'), isTrue);
    expect(canSave(tester), isTrue);

    await tap(tester, row('I'));
    expect(isPicked(tester, 'G'), isFalse);
    await tap(tester, save());

    expect(stored().landingProxies.entries.map((it) => (it.key, it.value)), [
      ('I', _far),
      ('H', _home),
    ]);
  });

  testWidgets('a side the host calls broken has to be replaced before saving, '
      'though it is still listed', (tester) async {
    await open(
      tester,
      (id) => LandingEditView(
        id,
        editing: (kind: LinkKind.group, key: 'G', to: _home),
      ),
      overrides: const ProfileOverrides(landingProxies: {'G': _home}),
      landings: () => [
        landing('G', 'Home', exitFault: LandingFault.unreadable),
      ],
    );
    await unfold(tester);
    expect(isPicked(tester, 'Home'), isFalse);
    expect(canSave(tester), isFalse);

    await tap(tester, row('H'));
    await tap(tester, row('Home'));
    expect(canSave(tester), isFalse);

    await tap(
      tester,
      find.text(currentAppLocalizations.landingFromProfile).last,
    );
    await tap(tester, row('near'));
    await tap(tester, save());
    expect(stored().landingProxies, {'H': const LinkedProxy(name: 'near')});
  });

  testWidgets('nothing is saved while what can be picked is read again', (
    tester,
  ) async {
    var answer = Completer<LandingChoices>()..complete(choices());
    await open(
      tester,
      (id) => LandingEditView(
        id,
        editing: (kind: LinkKind.group, key: 'G', to: _home),
      ),
      overrides: const ProfileOverrides(landingProxies: {'G': _home}),
      landings: () => [landing('G', 'Home')],
      ask: () => answer.future,
    );
    await unfold(tester);
    expect(canSave(tester), isTrue);

    answer = Completer();
    container.invalidate(
      landingChoicesProvider(container.read(currentProfileIdProvider)!),
    );
    await tester.pump();
    expect(isPicked(tester, 'G'), isTrue);
    expect(canSave(tester), isFalse);

    answer.complete(listedChoices(['H'], ['near']));
    await tester.pumpAndSettle();
    expect(canSave(tester), isFalse);
    expect(find.widgetWithText(DecorationListItem, 'G'), findsNothing);
    await tap(tester, row('H'));
    expect(canSave(tester), isTrue);
  });

  testWidgets(
    'both sides start folded with what is picked beside the fold, and '
    'a note stands under the name',
    (tester) async {
      final l = currentAppLocalizations;
      await open(
        tester,
        (id) => LandingEditView(
          id,
          editing: (kind: LinkKind.group, key: 'G', to: _far),
        ),
        overrides: const ProfileOverrides(landingProxies: {'G': _far}),
        landings: () => [landing('G', 'far')],
        ask: () async => listedChoices(
          ['G', 'H'],
          ['near', 'far'],
          dialers: {'far': 'near'},
        ),
      );
      expect(find.widgetWithText(DecorationListItem, 'H'), findsNothing);
      expect(find.text('G'), findsOneWidget);
      expect(find.text('far'), findsOneWidget);
      final exits = tester.getTopLeft(find.text(l.landing)).dy;

      await unfold(tester, ofProfile: true);

      expect(tester.getTopLeft(find.text(l.landing)).dy, greaterThan(exits));
      expect(isPicked(tester, 'far'), isTrue);
      final name = tester.getRect(find.text('far').last);
      final note = tester.getRect(find.text(l.landingOwnFront('near')));
      expect(note.top, greaterThanOrEqualTo(name.bottom));
      expect(note.left, name.left);
      expect(
        tester.getTopLeft(find.text(l.delete)).dy,
        greaterThan(note.bottom),
      );
    },
  );

  testWidgets('a search lists both sides, from which a proxy of the profile is '
      'paired with a local exit', (tester) async {
    final l = currentAppLocalizations;
    await open(tester, LandingEditView.new);
    await tap(
      tester,
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == l.search,
      ),
    );
    await tester.enterText(find.byType(EditableText), 'far');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(DecorationListItem, 'far'), findsNWidgets(2));
    expect(find.widgetWithText(DecorationListItem, 'near'), findsNothing);
    await tap(tester, find.widgetWithText(DecorationListItem, 'far').first);

    await tester.enterText(find.byType(EditableText), 'Home');
    await tester.pumpAndSettle();
    final sides = [l.landingVia, l.landing];
    final [fronts, exits] = [
      for (final side in sides) tester.getTopLeft(find.text(side)).dy,
    ];
    expect(tester.getTopLeft(row('far')).dy, inExclusiveRange(fronts, exits));
    expect(tester.getTopLeft(row('Home')).dy, greaterThan(exits));
    await tap(tester, row('Home'));
    await tester.enterText(find.byType(EditableText), '');
    await tester.pumpAndSettle();
    await tap(
      tester,
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == l.cancel,
      ),
    );
    await tap(tester, save());

    expect(stored().proxyExits, {'far': _home});
    expect(stored().landingProxies, isEmpty);
    expect(stored().dialerProxies, isEmpty);
  });

  testWidgets('a pair is deleted only once that is confirmed', (tester) async {
    await open(
      tester,
      (id) => LandingEditView(
        id,
        editing: (kind: LinkKind.group, key: 'G', to: _home),
      ),
      overrides: const ProfileOverrides(landingProxies: {'G': _home}),
      landings: () => [landing('G', 'Home')],
    );
    final l = currentAppLocalizations;

    await tap(tester, find.text(l.delete));
    expect(find.text(l.deleteTip(l.landing)), findsOneWidget);
    await tap(tester, find.text(l.cancel));
    expect(stored().landingProxies, isNotEmpty);

    await tap(tester, find.text(l.delete));
    await tap(tester, find.text(l.delete).last);
    expect(stored().landingProxies, isEmpty);
    expect(find.byType(LandingEditView), findsNothing);
  });

  testWidgets('a screen reader opens a pair of the list', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(
      tester,
      LandingsView.new,
      overrides: const ProfileOverrides(landingProxies: {'G': _home}),
      landings: () => [landing('G', 'Home')],
    );

    final label = currentAppLocalizations.landingRowLabel('G', 'Home');
    tester.semantics.performAction(
      find.semantics.byPredicate(
        (node) =>
            node.label.contains(label) &&
            node.getSemanticsData().hasAction(SemanticsAction.tap),
      ),
      SemanticsAction.tap,
    );
    await tester.pumpAndSettle();

    expect(find.byType(LandingEditView), findsOneWidget);
    semantics.dispose();
  });
}
