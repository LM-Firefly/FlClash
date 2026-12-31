import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status_deck.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status_figure.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status_flight.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status_route.dart';
import 'package:fl_clash/views/dashboard/widgets/run_live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/run_phase.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../helpers/shown_run.dart';
import '../../helpers/test_app.dart';

const _phone = Size(390, 844);
const _desktop = Size(1200, 760);
const _resting = Color(0xff204080);
const _changed = Color(0xff802040);

const _button = ValueKey('button');
const _discard = ValueKey('discard');
const _page = ValueKey('page');

void main() {
  late ProviderContainer container;
  late List<String> calls;

  setUp(() {
    calls = [];
    container = ProviderContainer();
    addTearDown(container.dispose);
    globalState.container = container;
  });

  Future<void> frames(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> settle(WidgetTester tester) => frames(tester, 90);

  Future<void> pumpSource(
    WidgetTester tester,
    Size size, {
    int count = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container.read(viewSizeProvider.notifier).value = size;
    container.read(_statuses.notifier).value = [
      for (var i = 1; i <= count; i++) _TestStatus('Card $i', calls),
    ];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: _page,
          child: TestApp(
            locale: const Locale('en'),
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Consumer(
                  builder: (context, ref, _) => !ref.watch(_sourced)
                      ? const SizedBox.shrink()
                      : LiveStatusSource(
                          look: liveStatusLook(
                            context,
                            fill: _resting,
                            ink: const Color(0xffffffff),
                            glyph: const SizedBox(),
                          ),
                          watch: () =>
                              (ref) => ref.watch(_statuses),
                          place: LiveStatusPlace.underAnchor,
                          builder: (_, open) => GestureDetector(
                            key: _button,
                            behavior: HitTestBehavior.opaque,
                            onTap: open,
                            child: const SizedBox.square(dimension: 44),
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> tapSource(WidgetTester tester) =>
      tester.tapAt(tester.getCenter(find.byKey(_button)));

  Future<void> tapScrim(WidgetTester tester) =>
      tester.tapAt(Offset(12, tester.view.physicalSize.height - 40));

  Finder deck() => find.byType(LiveStatusDeck);

  Finder action(String label) => find.ancestor(
    of: find.descendant(of: deck(), matching: find.text(label)),
    matching: find.byType(FilledButton),
  );

  LiveStatusRoute routeOf(WidgetTester tester) =>
      tester.widget<LiveStatusDeck>(deck()).route;

  bool sourceShows(WidgetTester tester) =>
      tester
          .widget<Opacity>(
            find
                .ancestor(
                  of: find.byKey(_button),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity ==
      1;

  Offset onFront(WidgetTester tester, Offset point) => tester
      .renderObject<RenderBox>(find.byType(LiveStatusFlightBox).last)
      .localToGlobal(point);

  /// What is painted beside the label of [button], a snapshot included.
  Future<Color> drawnOn(WidgetTester tester, Finder button) async {
    final rect = tester.getRect(button);
    final at = Offset(rect.left + rect.height / 2, rect.center.dy);
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_page),
    );
    final color = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = (await image.toByteData())!;
      final start = (at.dy.floor() * image.width + at.dx.floor()) * 4;
      image.dispose();
      return Color.fromARGB(
        255,
        bytes.getUint8(start),
        bytes.getUint8(start + 1),
        bytes.getUint8(start + 2),
      );
    });
    return color!;
  }

  for (final (name, size) in [('phone', _phone), ('desktop', _desktop)]) {
    testWidgets('on its way a card on a $name takes a tap where it is drawn, '
        'and one where it is not yet only closes it', (tester) async {
      await pumpSource(tester, size);
      await tapSource(tester);
      await settle(tester);
      final resting = tester.getCenter(action('Act'));
      await tapScrim(tester);
      await settle(tester);
      expect(deck(), findsNothing);

      await tapSource(tester);
      await frames(tester, 6);
      await tester.tapAt(resting);
      await settle(tester);
      expect(calls, isEmpty);
      expect(deck(), findsNothing);

      await tapSource(tester);
      await frames(tester, 9);
      await tester.tapAt(tester.getCenter(find.byKey(_discard)));
      expect(calls, ['discard']);

      await settle(tester);
      await tapScrim(tester);
      await frames(tester, 4);
      await tapSource(tester);
      await frames(tester, 3);
      await tester.tapAt(tester.getCenter(find.byKey(_discard)));
      expect(calls, ['discard', 'discard']);
      await settle(tester);
      expect(deck(), findsOneWidget);
    });
  }

  testWidgets('a question asked on the way is drawn at once, and a second tap '
      'in the same place does not answer it', (tester) async {
    await pumpSource(tester, _phone);
    await tapSource(tester);
    await frames(tester, 9);
    final asked = tester.getCenter(action('Act'));
    await tester.tapAt(asked);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.tapAt(asked);
    await frames(tester, 15);

    expect(routeOf(tester).run.moves, isTrue);
    expect(
      await drawnOn(tester, action('Erase')),
      isSameColorAs(tester.element(deck()).colorScheme.errorFill),
    );
    expect(calls, isEmpty);
    await settle(tester);
  });

  testWidgets('an action that changes on the way changes in the picture too', (
    tester,
  ) async {
    await pumpSource(tester, _phone);
    await tapSource(tester);
    await frames(tester, 9);
    expect(await drawnOn(tester, action('Act')), isSameColorAs(_resting));

    container.read(_acted.notifier).value = true;
    await frames(tester, 2);
    expect(routeOf(tester).run.moves, isTrue);
    expect(await drawnOn(tester, action('Undo')), isSameColorAs(_changed));
    await settle(tester);
  });

  testWidgets('at rest the bare parts of a card hold and drag it, and beyond '
      'its corner a tap closes it', (tester) async {
    await pumpSource(tester, _phone, count: 2);
    await tapSource(tester);
    await settle(tester);
    const bare = Offset(3, 150);

    await tester.tapAt(onFront(tester, bare));
    await settle(tester);
    expect(find.text('Card 1').hitTestable(), findsOneWidget);

    await tester.timedDragFrom(
      onFront(tester, bare),
      const Offset(0, 170),
      const Duration(milliseconds: 220),
    );
    await settle(tester);
    expect(find.text('Card 2').hitTestable(), findsOneWidget);
    expect(find.text('Card 1').hitTestable(), findsNothing);

    await tester.tapAt(onFront(tester, const Offset(2, 2)));
    await settle(tester);
    expect(deck(), findsNothing);
    expect(calls, isEmpty);
  });

  testWidgets('a tap on the button turns a closing deck round, and closed it '
      'rests with its button back', (tester) async {
    await pumpSource(tester, _phone, count: 3);
    await tapSource(tester);
    await settle(tester);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(sourceShows(tester), isFalse);
    final route = routeOf(tester);

    await tapScrim(tester);
    await frames(tester, 4);
    await tapSource(tester);
    await settle(tester);
    expect(routeOf(tester), same(route));

    await tapScrim(tester);
    await settle(tester);
    expect(deck(), findsNothing);
    expect(sourceShows(tester), isTrue);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tapSource(tester);
    await settle(tester);
    expect(deck(), findsOneWidget);
  });

  testWidgets('a deck whose statuses end leaves its button in place and goes', (
    tester,
  ) async {
    await pumpSource(tester, _phone);
    await tapSource(tester);
    await settle(tester);

    container.read(_statuses.notifier).value = const [];
    await frames(tester, 4);
    expect(deck(), findsOneWidget);
    expect(sourceShows(tester), isTrue);
    await settle(tester);
    expect(deck(), findsNothing);
  });

  testWidgets('a deck whose button is gone still closes', (tester) async {
    await pumpSource(tester, _phone);
    await tapSource(tester);
    await settle(tester);

    container.read(_sourced.notifier).value = false;
    await settle(tester);
    await tapScrim(tester);
    await settle(tester);
    expect(deck(), findsNothing);
  });

  for (final (kind, art) in [
    ('wifi', FigureArt.wifi),
    ('ethernet', FigureArt.core),
  ]) {
    testWidgets('a core paused on $kind arrives as the picture its card has', (
      tester,
    ) async {
      final paused = ProviderContainer(
        overrides: [
          runStateProvider.overrideWith(ShownRun.new),
          corePhaseProvider.overrideWithValue(CorePhase.paused),
        ],
      );
      addTearDown(paused.dispose);
      paused.shownRun.show({
        'network': {'kind': kind, 'ssid': null},
      });
      const neutral = Color(0xff808080);
      late LiveStatusLanding landing;
      late ColorScheme colorScheme;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: paused,
          child: TestApp(
            child: Consumer(
              builder: (context, ref, _) {
                final status = CoreRunStatus.watch(ref)!;
                landing = status.landingOf(context, neutral);
                colorScheme = context.colorScheme;
                final scope = LiveStatusCardScope(
                  ask: () {},
                  neutral: neutral,
                  expansion: kAlwaysDismissedAnimation,
                  listOpen: false,
                  toggleList: () {},
                );
                return SizedBox(
                  width: 300,
                  height: 200,
                  child: status.cardOf(context, ref, scope).hero,
                );
              },
            ),
          ),
        ),
      );
      final hero = tester.widget<LiveStatusFigureHero>(
        find.byType(LiveStatusFigureHero),
      );
      expect(hero.art, art);
      expect(
        landing.parts,
        art.landingOf(hero.tone, colorScheme, neutral, tall: false).parts,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

class _Held<T> extends Notifier<T> {
  _Held(this._first);

  final T _first;

  @override
  T build() => _first;

  set value(T value) => state = value;
}

final _statuses = NotifierProvider<_Held<List<LiveStatus>>, List<LiveStatus>>(
  () => _Held(const []),
);
final _sourced = NotifierProvider<_Held<bool>, bool>(() => _Held(true));
final _acted = NotifierProvider<_Held<bool>, bool>(() => _Held(false));

final class _TestStatus extends LiveStatus {
  const _TestStatus(this.name, this.calls);

  final String name;
  final List<String> calls;

  @override
  Object get key => name;

  @override
  bool get confirms => true;

  @override
  LiveStatusPill pillOf(BuildContext context) =>
      (fill: null, content: null, label: name, glyph: const SizedBox());

  @override
  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    final acted = ref.watch(_acted);
    return (
      hero: Align(
        alignment: Alignment.topRight,
        child: GestureDetector(
          key: name == 'Card 1' ? _discard : null,
          behavior: HitTestBehavior.opaque,
          onTap: () => calls.add('discard'),
          child: const SizedBox.square(dimension: 44),
        ),
      ),
      title: name,
      body: 'body',
      action: (
        label: acted ? 'Undo' : 'Act',
        onPressed: scope.ask,
        background: acted ? _changed : _resting,
        foreground: const Color(0xffffffff),
      ),
      ask: (
        title: 'Sure?',
        body: 'body',
        label: 'Erase',
        run: () => calls.add('erase'),
      ),
    );
  }
}
