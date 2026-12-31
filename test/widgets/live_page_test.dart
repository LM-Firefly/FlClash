import 'dart:async';

import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/switched_page.dart';
import '../helpers/test_app.dart';

final _value = NotifierProvider<_Value, int>(_Value.new);

class _Value extends Notifier<int> {
  @override
  int build() => 0;

  void set(int value) => state = value;
}

class _Reading extends StatelessWidget {
  const _Reading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(label);
}

class _LiveReading extends LiveConsumerWidget {
  const _LiveReading({this.unit = 'B'});

  final String unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _Reading('${ref.watch(_value)} $unit');
}

class _LiveListener extends ConsumerStatefulWidget {
  const _LiveListener(this.landed, {super.key});

  final List<int> landed;

  @override
  ConsumerState<_LiveListener> createState() => _LiveListenerState();
}

class _LiveListenerState extends ConsumerState<_LiveListener>
    with RouteMotionHoldMixin<_LiveListener>, LivePageMixin<_LiveListener> {
  late var _shown = ref.read(_value);

  @override
  void initState() {
    super.initState();
    ref.listenManual(_value, (_, _) => live.changed());
  }

  @override
  void takeLatest() {
    final latest = ref.read(_value);
    widget.landed.add(latest);
    if (latest < 0) {
      throw StateError('unreadable');
    }
    _shown = latest;
  }

  @override
  Widget build(BuildContext context) => _Reading('$_shown');
}

void main() {
  late ProviderContainer container;
  late PageTabs tabs;

  setUp(() {
    container = ProviderContainer();
    tabs = PageTabs();
  });

  tearDown(() => container.dispose());

  void land(int value) => container.read(_value.notifier).set(value);

  Future<void> pump(WidgetTester tester, Widget page) => tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: HostApp(home: tabs.wrap(page)),
    ),
  );

  group('LiveConsumerWidget', () {
    testWidgets('shows the last of the values that land mid-switch once the '
        'page is still', (tester) async {
      await pump(tester, const _LiveReading());
      land(1);
      await tester.pump();
      expect(find.text('1 B'), findsOneWidget);

      tabs.switching.value = true;
      final moving = await rebuildsDuring(() async {
        land(2);
        await tester.pump();
        land(3);
        await tester.pump();
      });
      expect(moving[_Reading], isNull);
      expect(find.text('1 B'), findsOneWidget);

      tabs.switching.value = false;
      await tester.pumpAndSettle();
      expect(find.text('3 B'), findsOneWidget);
    });

    testWidgets('shows the latest in the frame that brings the page back', (
      tester,
    ) async {
      await pump(tester, const _LiveReading());
      tabs.shown.value = false;
      await tester.pump();
      final hidden = await rebuildsDuring(() async {
        land(1);
        await tester.pump();
      });
      expect(hidden[_LiveReading], isNull);

      tabs.switching.value = true;
      tabs.shown.value = true;
      await tester.pump();
      expect(find.text('1 B'), findsOneWidget);
    });

    testWidgets('takes a new configuration while the page moves', (
      tester,
    ) async {
      await pump(tester, const _LiveReading());
      tabs.switching.value = true;
      await pump(tester, const _LiveReading(unit: 'KB'));
      expect(find.text('0 KB'), findsOneWidget);
    });
  });

  group('LivePageMixin', () {
    late List<int> landed;

    setUp(() => landed = []);

    Future<void> pass(WidgetTester tester, int milliseconds) =>
        tester.pump(Duration(milliseconds: milliseconds));

    testWidgets('shows the last of a burst 300 ms after its first', (
      tester,
    ) async {
      await pump(tester, _LiveListener(landed));
      land(1);
      await pass(tester, 200);
      land(2);
      await pass(tester, 99);
      expect(landed, isEmpty);
      await pass(tester, 1);
      expect(landed, [2]);
      expect(find.text('2'), findsOneWidget);

      await pass(tester, 1000);
      expect(landed, [2]);
      land(3);
      await pass(tester, 300);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('waits for a moving page and shows the latest once', (
      tester,
    ) async {
      await pump(tester, _LiveListener(landed));
      tabs.switching.value = true;
      land(1);
      await pass(tester, 400);
      land(2);
      await pass(tester, 400);
      expect(landed, isEmpty);

      tabs.switching.value = false;
      await tester.pumpAndSettle();
      expect(landed, [2]);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('rests behind a hidden page and catches up as it returns', (
      tester,
    ) async {
      await pump(tester, _LiveListener(landed));
      tabs.shown.value = false;
      await tester.pump();
      land(2);
      await pass(tester, 400);
      land(3);
      await pass(tester, 400);
      expect(landed, isEmpty);

      tabs.switching.value = true;
      tabs.shown.value = true;
      await tester.pump();
      expect(landed, [3]);
      expect(find.text('3'), findsOneWidget);

      tabs.switching.value = false;
      await tester.pumpAndSettle();
      expect(landed, [3]);
    });

    testWidgets('leaves what was due when the page was hidden to its return', (
      tester,
    ) async {
      await pump(tester, _LiveListener(landed));
      land(1);
      await pass(tester, 100);
      tabs.shown.value = false;
      await tester.pump();
      await pass(tester, 400);
      expect(landed, isEmpty);

      tabs.shown.value = true;
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('leaves what a move held when the page was hidden to its '
        'return', (tester) async {
      await pump(tester, _LiveListener(landed));
      tabs.switching.value = true;
      land(1);
      await pass(tester, 400);
      tabs.shown.value = false;
      await tester.pump();
      tabs.switching.value = false;
      await tester.pumpAndSettle();
      expect(landed, isEmpty);

      tabs.shown.value = true;
      await tester.pump();
      expect(landed, [1]);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('takes the latest once as the page returns, told of a change '
        'or not', (tester) async {
      await pump(tester, _LiveListener(landed));
      tabs.shown.value = false;
      await tester.pump();
      tabs.shown.value = true;
      await tester.pump();
      expect(landed, [0]);

      land(1);
      await pass(tester, 100);
      tabs.shown.value = false;
      await tester.pump();
      tabs.shown.value = true;
      await tester.pump();
      expect(landed, [0, 1]);
      await pass(tester, 400);
      expect(landed, [0, 1]);
    });

    testWidgets('a show that fails leaves the next change to be shown', (
      tester,
    ) async {
      await pump(tester, _LiveListener(landed));
      final errors = <Object>[];
      runZonedGuarded(() => land(-1), (error, _) => errors.add(error));
      await pass(tester, 300);
      expect(errors, [isStateError]);
      expect(landed, [-1]);

      land(4);
      await pass(tester, 300);
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('a failure shown as the page settles leaves the next change '
        'to be shown', (tester) async {
      await pump(tester, _LiveListener(landed));
      tabs.switching.value = true;
      land(-1);
      await pass(tester, 300);
      tabs.switching.value = false;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isStateError);

      land(5);
      await pass(tester, 300);
      expect(find.text('5'), findsOneWidget);
    });

    testWidgets('reads nothing while taken out of the tree, and catches up as '
        'it is put back', (tester) async {
      final key = GlobalKey<_LiveListenerState>();
      final listener = _LiveListener(landed, key: key);
      final out = ValueNotifier(false);
      addTearDown(out.dispose);
      List<int>? landedOut;
      await pump(
        tester,
        ValueListenableBuilder(
          valueListenable: out,
          builder: (_, out, _) => Column(
            children: [
              if (!out) listener,
              LayoutBuilder(
                builder: (_, _) {
                  if (!out) {
                    return const SizedBox();
                  }
                  // The key is out of its old place and not in its new one.
                  if (landedOut == null) {
                    key.currentState!.live.showWhenStill();
                    landedOut = [...landed];
                  }
                  return listener;
                },
              ),
            ],
          ),
        ),
      );
      final state = key.currentState;
      out.value = true;
      await tester.pump();
      expect(landedOut, isEmpty);
      expect(key.currentState, same(state));
      expect(landed, [0]);

      land(6);
      await pass(tester, 300);
      expect(find.text('6'), findsOneWidget);
    });

    testWidgets('leaves no timer when the page goes', (tester) async {
      await pump(tester, _LiveListener(landed));
      land(1);
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      expect(landed, isEmpty);
    });
  });
}
