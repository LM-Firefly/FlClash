import 'dart:math' as math;

import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

const _phone = Size(412, 915);
const _tablet = Size(800, 1280);
var _keyboard = 330.0;
var _keyboardFrames = 16;
const _frame = Duration(milliseconds: 16);

/// What a sheet's top may move against its way while it settles to rest.
const _settleSlack = 3.0;

/// The most of its whole way the sheet spring takes a sheet in a frame, from
/// rest: 0.107 of it in 16 ms.
const _springStep = 0.15;

/// How far from rest a sheet on its way there moves in every frame, and by
/// at least how much.
const _restSlack = 2.0;
const _stallStep = 0.1;

/// The frame by which a sheet the keyboard leaves has started to move: the
/// spring starts on the focus change, however late the inset follows.
const _springStart = 4;

/// How far a sheet the finger holds may stray from it in a frame.
const _followSlack = 0.5;

/// The least of a page a frame shows above the keyboard: one row.
const _shownRow = 44.0;

var _rows = <int>[3, 6, 3];

class _Page extends StatelessWidget {
  const _Page({required this.depth, this.autofocus = false});

  final int depth;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final rows = _rows[depth % _rows.length];
    return FormPage(
      title: 'page $depth',
      onSave: () {},
      children: [
        for (var index = 0; index < rows; index++)
          FormRow(
            title: 'field $depth.$index',
            trailing: FormRowTextField(
              hintText: 'hint $depth.$index',
              autofocus: autofocus && index == 0,
            ),
          ),
        for (final autofocus in [false, true])
          FormRow(
            title: 'next $depth${autofocus ? ' typing' : ''}',
            onPressed: () => Navigator.of(context).push(
              PagedSheetRoute<void>(
                builder: (_) => _Page(depth: depth + 1, autofocus: autofocus),
              ),
            ),
          ),
        FormRow(
          title: 'stack $depth',
          onPressed: () => showFormSheet<void>(
            context: context,
            props: nestedPagedSheetProps,
            builder: (_) =>
                NestedPagedSheet(builder: (_) => _Page(depth: depth + 10)),
          ),
        ),
      ],
    );
  }
}

/// A sheet's top, or the form card's on a tablet, and how much of its pages
/// and of its card show above the keyboard as clipped.
typedef _Sheet = ({double top, double shown, double card, bool presented});

/// `dialog.dart`'s alert spring, which a form card's fade runs on.
final _cardSpring = SpringCurve(
  SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 275),
  ),
  seconds: 0.404,
);

bool _cardFaded(ModalRoute<Object?> route) {
  final animation = route.animation!;
  final curve = animation.status == AnimationStatus.reverse
      ? _cardSpring.flipped
      : _cardSpring;
  return Color.getAlphaFromOpacity(curve.transform(animation.value)) == 0;
}

/// The sheets pushed in a test, lowest first, and those whose exit is done.
class _Sheets extends NavigatorObserver {
  final routes = <PopupRoute<Object?>>[];
  final gone = <Route<Object?>>{};

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute<Object?>) {
      routes.add(route);
      route.completed.whenComplete(() => gone.add(route));
    }
  }
}

/// The sheets of a frame, lowest first.
typedef _Frame = ({double keyboard, List<_Sheet?> sheets});

/// How much of [box] shows above the keyboard within every clip above it, and
/// how much of the [host] clip that holds [edge], which must be there.
({double shown, double card}) _shownOf(
  RenderBox box,
  Size view,
  double keyboard, {
  required bool Function(Layer) host,
  required Offset edge,
}) {
  var level = <RenderObject>[box];
  RenderObject? boundary;
  while (boundary == null && level.isNotEmpty) {
    boundary = level
        .where(
          (child) =>
              child.isRepaintBoundary && (child.debugLayer?.attached ?? false),
        )
        .firstOrNull;
    level = [
      for (final parent in level)
        ...() {
          final children = <RenderObject>[];
          parent.visitChildren(children.add);
          return children;
        }(),
    ];
  }
  expect(boundary, isNotNull, reason: 'no layer paints $box');
  final above = Rect.fromLTRB(0, 0, view.width, view.height - keyboard);
  var shown = MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  ).intersect(above);
  final layers = <Layer>[
    for (
      Layer? layer = boundary!.debugLayer;
      layer != null;
      layer = layer.parent
    )
      layer,
  ].reversed;
  Rect? card;
  var transform = Matrix4.identity();
  for (final layer in layers) {
    final clip = switch (layer) {
      ClipRSuperellipseLayer(:final clipRSuperellipse?) =>
        clipRSuperellipse.outerRect,
      ClipRRectLayer(:final clipRRect?) => clipRRect.outerRect,
      ClipRectLayer(:final clipRect?) => clipRect,
      ClipPathLayer(:final clipPath?) => clipPath.getBounds(),
      _ => null,
    };
    if (clip != null) {
      final global = MatrixUtils.transformRect(transform, clip);
      if (host(layer) && global.inflate(1).contains(edge)) {
        card = global;
      }
      shown = shown.intersect(global);
    }
    if (layer is TransformLayer) {
      transform = transform.multiplied(
        Matrix4.translationValues(layer.offset.dx, layer.offset.dy, 0)
          ..multiply(layer.transform ?? Matrix4.identity()),
      );
    } else if (layer is OffsetLayer) {
      transform = transform.multiplied(
        Matrix4.translationValues(layer.offset.dx, layer.offset.dy, 0),
      );
    }
  }
  expect(card, isNotNull, reason: 'no sheet clips $box at $edge');
  final showing = card!.intersect(above);
  return (
    shown: shown.height > 0 ? shown.height : 0,
    card: showing.height > 0 ? showing.height : 0,
  );
}

void main() {
  late Size view;
  late _Sheets sheets;

  setUp(() {
    _keyboard = 330;
    _keyboardFrames = 16;
  });

  Future<void> open(WidgetTester tester, {Size size = _phone}) async {
    view = size;
    sheets = _Sheets();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      TestApp(
        overrides: [viewSizeProvider.overrideWithBuild((_, _) => size)],
        child: Navigator(
          observers: [sheets],
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (context, _, _) => TextButton(
              onPressed: () => showFormSheet<void>(
                context: context,
                props: nestedPagedSheetProps,
                builder: (_) =>
                    NestedPagedSheet(builder: (_) => const _Page(depth: 0)),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  void setKeyboard(WidgetTester tester, double inset) {
    tester.view.viewInsets = FakeViewPadding(bottom: inset);
  }

  double keyboardAt(int frame, {required bool rising}) {
    final progress = Curves.easeOut.transform(
      (frame / _keyboardFrames).clamp(0.0, 1.0),
    );
    return _keyboard * (rising ? progress : 1 - progress);
  }

  Future<void> type(WidgetTester tester, int depth) async {
    await tester.showKeyboard(
      find.descendant(
        of: find.ancestor(
          of: find.text('field $depth.0'),
          matching: find.byType(FormRow),
        ),
        matching: find.byType(EditableText),
      ),
    );
    for (var frame = 1; frame <= _keyboardFrames; frame++) {
      setKeyboard(tester, keyboardAt(frame, rising: true));
      await tester.pump(_frame);
    }
    await tester.pumpAndSettle();
  }

  Future<void> push(WidgetTester tester, int depth) async {
    await tester.tap(find.text('next $depth'));
    await tester.pumpAndSettle();
  }

  bool focusIsTyping() {
    final focus = FocusManager.instance.primaryFocus;
    final editable = focus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    return editable != null && editable.widget.focusNode == focus;
  }

  _Frame sample(WidgetTester tester) {
    final keyboard = tester.view.viewInsets.bottom;
    final phone = view == _phone;
    final edges = phone
        ? find.byType(SheetDragHandle)
        : find.byWidgetPredicate(
            (widget) => widget is Surface && widget.shape == formSheetShape,
          );
    final pages = {
      for (final pages in find.byType(NavigatorResizable).evaluate())
        ModalRoute.of(pages)!: pages.renderObject! as RenderBox,
    };
    final hosts = {
      for (final edge in edges.evaluate())
        ModalRoute.of(edge)!: edge.renderObject! as RenderBox,
    };
    return (
      keyboard: keyboard,
      sheets: [
        for (final route in sheets.routes)
          if (sheets.gone.contains(route))
            null
          else
            () {
              expect(hosts, contains(route), reason: 'no sheet holds $route');
              expect(pages, contains(route), reason: 'no pages in $route');
              final box = hosts[route]!;
              final top = box.localToGlobal(Offset.zero).dy;
              // The phone viewport's clip layer is private, but it is the only
              // superellipse above the pages; the form card's is its surface's.
              final (:shown, :card) = !phone && _cardFaded(route)
                  ? (shown: 0.0, card: 0.0)
                  : _shownOf(
                      pages[route]!,
                      view,
                      keyboard,
                      host: (layer) => phone
                          ? layer is ClipRSuperellipseLayer
                          : identical(layer, box.debugLayer),
                      edge: box.localToGlobal(box.size.topCenter(Offset.zero)),
                    );
              return (
                top: top,
                shown: shown,
                card: card,
                presented: route.animation!.isCompleted,
              );
            }(),
      ],
    );
  }

  /// Runs [action], which may pump [frame]s of its own, and moves the keyboard
  /// as Android does: [lag] frames after the focus decides whether it is up,
  /// the inset starts to follow. Every frame is sampled.
  Future<List<_Frame>> drive(
    WidgetTester tester,
    Future<void> Function(Future<void> Function() frame) action, {
    required int lag,
  }) async {
    final from = tester.view.viewInsets.bottom;
    final frames = [sample(tester)];
    int? start;
    var count = 0;
    Future<void> frame() async {
      final typing = focusIsTyping();
      if (start == null && (typing ? from == 0 : from > 0)) {
        start = count + lag;
      }
      final moving = start;
      if (moving != null && count >= moving) {
        setKeyboard(tester, keyboardAt(count - moving + 1, rising: typing));
      }
      count++;
      await tester.pump(_frame);
      frames.add(sample(tester));
    }

    await action(frame);
    while (count < 48) {
      await frame();
    }
    await tester.pumpAndSettle();
    frames.add(sample(tester));
    return frames;
  }

  /// The tops of [sheet] from the frame it opens in to the one it is gone in.
  List<double> topsOf(List<_Frame> frames, int sheet) => [
    for (final frame in frames)
      if (frame.sheets.elementAtOrNull(sheet) case final it?) it.top,
  ];

  /// Each sheet, lowest first, moves only the way [down] gives for it, by no
  /// more than a settle's slack back.
  void expectOneWay(List<_Frame> frames, {required List<bool> down}) {
    for (final (sheet, isDown) in down.indexed) {
      final tops = topsOf(frames, sheet);
      expect(tops, isNotEmpty, reason: 'sheet $sheet');
      var furthest = tops.first;
      for (final (index, top) in tops.indexed) {
        furthest = isDown
            ? (top > furthest ? top : furthest)
            : (top < furthest ? top : furthest);
        expect(
          (top - furthest).abs(),
          lessThanOrEqualTo(_settleSlack),
          reason:
              'sheet $sheet frame $index went back to $top from $furthest: '
              '$tops',
        );
      }
    }
  }

  /// Every sheet in the navigator shows its pages above the keyboard in every
  /// frame, as its own layers clip them: a row once presented, and while it
  /// opens or closes as much as its card shows, up to a row.
  void expectShown(List<_Frame> frames) {
    for (final (index, frame) in frames.indexed) {
      for (final (sheet, it) in frame.sheets.indexed) {
        if (it != null) {
          expect(
            it.shown,
            greaterThanOrEqualTo(
              it.presented ? _shownRow : math.min(_shownRow, it.card) - 0.5,
            ),
            reason: 'frame $index sheet $sheet: ${frame.sheets}',
          );
        }
      }
    }
  }

  /// The runs of frames in which [sheet] stands presented.
  List<List<double>> presentedRuns(List<_Frame> frames, int sheet) {
    final runs = <List<double>>[];
    var run = <double>[];
    for (final frame in frames) {
      final it = frame.sheets.elementAtOrNull(sheet);
      if (it != null && it.presented) {
        run.add(it.top);
      } else if (run.isNotEmpty) {
        runs.add(run);
        run = [];
      }
    }
    return [...runs, if (run.isNotEmpty) run];
  }

  /// No presented sheet moves in a frame by more than the sheet spring
  /// would, and none waits to start or stands still on its way to rest.
  void expectSpring(List<_Frame> frames) {
    final most = frames.fold(0, (most, frame) {
      return frame.sheets.length > most ? frame.sheets.length : most;
    });
    for (var sheet = 0; sheet < most; sheet++) {
      for (final tops in presentedRuns(frames, sheet)) {
        final travel =
            tops.reduce((a, b) => a > b ? a : b) -
            tops.reduce((a, b) => a < b ? a : b);
        final moved = tops.indexWhere(
          (top) => (top - tops.first).abs() > _followSlack,
        );
        if (travel > _restSlack) {
          expect(
            moved,
            inInclusiveRange(1, _springStart),
            reason: 'sheet $sheet waits until $moved of $tops',
          );
        }
        for (var index = 1; index < tops.length; index++) {
          final step = (tops[index] - tops[index - 1]).abs();
          expect(
            step,
            lessThanOrEqualTo(travel * _springStep + _settleSlack),
            reason: 'sheet $sheet jumps at $index of $tops',
          );
          if (moved > 0 &&
              index > moved &&
              (tops[index - 1] - tops.last).abs() > _restSlack) {
            expect(
              step,
              greaterThan(_stallStep),
              reason: 'sheet $sheet stands at $index of $tops',
            );
          }
        }
      }
    }
  }

  Future<void> tapAction(WidgetTester tester, String label) =>
      tester.tap(find.text(label));

  Future<void> popAction(WidgetTester tester, String title) async {
    Navigator.of(tester.element(find.text(title))).pop();
  }

  Future<void> dragBack(
    WidgetTester tester,
    Future<void> Function() frame,
  ) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('next 1')),
    );
    for (var step = 0; step < 6; step++) {
      await gesture.moveBy(const Offset(50, 0));
      await frame();
    }
    await gesture.up();
  }

  Future<void> raise(WidgetTester tester) async {
    await tester.fling(
      find.byType(SheetDragHandle),
      const Offset(0, -300),
      1000,
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
  }

  /// What the keyboard leaving does to sheets, each from a page that types:
  /// the pages, how the sheets get there, what the keyboard does, and which
  /// way each sheet moves, lowest first. A guard moved that way before the
  /// sheets ran to rest along the spring.
  final cases =
      <
        ({
          String name,
          Size size,
          List<int> rows,
          double keyboard,
          bool guard,
          Future<void> Function(WidgetTester tester) start,
          Future<void> Function(
            WidgetTester tester,
            Future<void> Function() frame,
          )
          action,
          List<bool> down,
          void Function(WidgetTester tester, List<_Frame> frames)? check,
        })
      >[
        (
          name: 'a push to a taller page',
          size: _phone,
          rows: [3, 6, 3],
          keyboard: 330,
          guard: false,
          start: (tester) => type(tester, 0),
          action: (tester, _) => tapAction(tester, 'next 0'),
          down: [true],
          check: null,
        ),
        (
          name: 'a push to a shorter page',
          size: _phone,
          rows: [6, 3, 6],
          keyboard: 330,
          guard: true,
          start: (tester) => type(tester, 0),
          action: (tester, _) => tapAction(tester, 'next 0'),
          down: [true],
          check: null,
        ),
        (
          name: 'a pop to a taller page',
          size: _phone,
          rows: [6, 3, 6],
          keyboard: 330,
          guard: false,
          start: (tester) async {
            await push(tester, 0);
            await type(tester, 1);
          },
          action: (tester, _) => popAction(tester, 'page 1'),
          down: [true],
          check: null,
        ),
        (
          name: 'a pop to a shorter page',
          size: _phone,
          rows: [3, 6, 3],
          keyboard: 330,
          guard: true,
          start: (tester) async {
            await push(tester, 0);
            await type(tester, 1);
          },
          action: (tester, _) => popAction(tester, 'page 1'),
          down: [true],
          check: null,
        ),
        (
          name: 'a drag back to a taller page',
          size: _phone,
          rows: [6, 3, 6],
          keyboard: 330,
          guard: false,
          start: (tester) async {
            await push(tester, 0);
            await type(tester, 1);
          },
          action: dragBack,
          down: [true],
          check: (tester, _) => expect(find.text('page 1'), findsNothing),
        ),
        (
          name: 'a push to a page taller than the keyboard and the page',
          size: _phone,
          rows: [6, 12],
          keyboard: 200,
          guard: false,
          start: (tester) async {
            await raise(tester);
            await type(tester, 0);
          },
          action: (tester, _) => tapAction(tester, 'next 0'),
          down: [false],
          check: (tester, frames) => expect(
            frames.last.sheets.first!.top,
            lessThan(frames.first.sheets.first!.top - 20),
          ),
        ),
        (
          name:
              'a push, from a page raised over the keyboard to the tallest '
              'detent, to a page taller than the room above the keyboard',
          size: _phone,
          rows: [7, 12],
          keyboard: 200,
          guard: false,
          start: (tester) async {
            await type(tester, 0);
            await raise(tester);
          },
          action: (tester, _) => tapAction(tester, 'next 0'),
          down: [false],
          check: null,
        ),
        (
          name: 'a stacked sheet',
          size: _phone,
          rows: [6, 3, 6],
          keyboard: 330,
          guard: true,
          start: (tester) => type(tester, 0),
          action: (tester, _) => tapAction(tester, 'stack 0'),
          down: [true, false],
          check: null,
        ),
        (
          name: 'closing a stacked sheet and leaving the field',
          size: _phone,
          rows: [6, 3, 6],
          keyboard: 330,
          guard: true,
          start: (tester) async {
            await tester.tap(find.text('stack 0'));
            await tester.pumpAndSettle();
            await type(tester, 10);
          },
          action: (tester, _) async {
            await popAction(tester, 'page 10');
            FocusManager.instance.primaryFocus?.unfocus();
          },
          down: [true, true],
          check: (tester, _) {
            expect(focusIsTyping(), isFalse);
            expect(tester.view.viewInsets.bottom, 0);
          },
        ),
        (
          name:
              'closing a stacked sheet over a field that takes the focus back',
          size: _phone,
          rows: [6, 3, 6],
          keyboard: 330,
          guard: true,
          start: (tester) async {
            await type(tester, 0);
            await tester.tap(find.text('stack 0'));
            await tester.pump();
            setKeyboard(tester, 0);
            await tester.pumpAndSettle();
            await type(tester, 10);
          },
          action: (tester, _) => popAction(tester, 'page 10'),
          down: [true, true],
          check: (tester, frames) {
            expect(focusIsTyping(), isTrue);
            expect(tester.view.viewInsets.bottom, _keyboard);
            expect(
              frames.last.sheets.first!.top,
              closeTo(frames.first.sheets.first!.top, _followSlack),
            );
          },
        ),
        (
          name: 'a tablet form card stacked over another',
          size: _tablet,
          rows: [6, 3, 6],
          keyboard: 330,
          guard: false,
          start: (tester) => type(tester, 0),
          action: (tester, _) => tapAction(tester, 'stack 0'),
          down: [true, true],
          check: null,
        ),
        (
          name: 'closing a stacked tablet form card and leaving the field',
          size: _tablet,
          rows: [6, 3, 6],
          keyboard: 330,
          guard: false,
          start: (tester) async {
            await tester.tap(find.text('stack 0'));
            await tester.pumpAndSettle();
            await type(tester, 10);
          },
          action: (tester, _) async {
            await popAction(tester, 'page 10');
            FocusManager.instance.primaryFocus?.unfocus();
          },
          down: [true, true],
          check: (tester, _) {
            expect(focusIsTyping(), isFalse);
            expect(tester.view.viewInsets.bottom, 0);
          },
        ),
        (
          name: 'a tablet form card for a push',
          size: _tablet,
          rows: [3, 6, 3],
          keyboard: 330,
          guard: false,
          start: (tester) => type(tester, 0),
          action: (tester, _) => tapAction(tester, 'next 0'),
          down: [true],
          check: null,
        ),
        (
          name: 'a tablet form card for a pop',
          size: _tablet,
          rows: [6, 3, 6],
          keyboard: 330,
          guard: false,
          start: (tester) async {
            await push(tester, 0);
            await type(tester, 1);
          },
          action: (tester, _) => popAction(tester, 'page 1'),
          down: [true],
          check: null,
        ),
        (
          name: 'a tablet form card for a drag back',
          size: _tablet,
          rows: [6, 3, 6],
          keyboard: 330,
          guard: false,
          start: (tester) async {
            await push(tester, 0);
            await type(tester, 1);
          },
          action: dragBack,
          down: [true],
          check: (tester, _) => expect(find.text('page 1'), findsNothing),
        ),
        (
          name:
              'a tablet form card for a page taller than the keyboard and '
              'the page',
          size: _tablet,
          rows: [1, 12],
          keyboard: 330,
          guard: false,
          start: (tester) => type(tester, 0),
          action: (tester, _) => tapAction(tester, 'next 0'),
          down: [false],
          check: (tester, frames) => expect(
            frames.last.sheets.first!.top,
            lessThan(frames.first.sheets.first!.top - 20),
          ),
        ),
      ];

  Future<List<_Frame>> run(
    WidgetTester tester,
    ({
      String name,
      Size size,
      List<int> rows,
      double keyboard,
      bool guard,
      Future<void> Function(WidgetTester tester) start,
      Future<void> Function(WidgetTester tester, Future<void> Function() frame)
      action,
      List<bool> down,
      void Function(WidgetTester tester, List<_Frame> frames)? check,
    })
    it, {
    required int lag,
  }) async {
    _rows = it.rows;
    _keyboard = it.keyboard;
    await open(tester, size: it.size);
    await it.start(tester);
    final frames = await drive(
      tester,
      (frame) => it.action(tester, frame),
      lag: lag,
    );
    it.check?.call(tester, frames);
    return frames;
  }

  for (final lag in [1, 2, 3]) {
    group('while the keyboard leaves, $lag frames late,', () {
      for (final it in cases) {
        testWidgets('${it.name} moves each sheet one way'
            '${it.guard ? ', as it did' : ''}', (tester) async {
          final frames = await run(tester, it, lag: lag);
          expectOneWay(frames, down: it.down);
          expectShown(frames);
        });

        testWidgets('${it.name} moves each sheet along the spring', (
          tester,
        ) async {
          expectSpring(await run(tester, it, lag: lag));
        });
      }
    });
  }

  Finder grip(bool handle) =>
      handle ? find.byType(SheetDragHandle) : find.text('field 0.1');

  for (final (by, handle) in [('the handle', true), ('the content', false)]) {
    testWidgets('a drag up by $by that starts once the keyboard leaves waits '
        'for it, then lifts the sheet with the finger from where it stands', (
      tester,
    ) async {
      const step = 8.0;
      const steps = 30;
      const followed = 8;
      _rows = [12];
      Future<List<_Frame>> run({required bool drag}) async {
        await tester.pumpWidget(const SizedBox());
        setKeyboard(tester, 0);
        await open(tester);
        await type(tester, 0);
        return drive(tester, (frame) async {
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.idle();
          final gesture = await tester.startGesture(
            tester.getCenter(grip(handle)),
          );
          await gesture.moveBy(Offset(0, drag ? -kDragSlopDefault : 0));
          for (var index = 0; index < steps; index++) {
            if (drag) {
              await gesture.moveBy(const Offset(0, -step));
            }
            await frame();
          }
          await gesture.up();
        }, lag: 2);
      }

      final still = await run(drag: false);
      final dragged = await run(drag: true);
      final down = still.indexWhere((frame) => frame.keyboard == 0, 1);
      expect(down, inInclusiveRange(1, steps - followed));
      for (var index = 1; index <= down; index++) {
        expect(
          (still[index].sheets.first!.top - dragged[index].sheets.first!.top)
              .abs(),
          lessThan(_followSlack),
          reason: 'frame $index, keyboard ${still[index].keyboard}',
        );
      }
      for (var index = down + 1; index <= down + followed; index++) {
        expect(
          dragged[index].sheets.first!.top -
              dragged[index - 1].sheets.first!.top,
          closeTo(-step, _followSlack),
          reason: 'frame $index after the keyboard left at $down',
        );
      }
    });
  }

  for (final (by, handle) in [('the handle', true), ('the content', false)]) {
    testWidgets(
      'a drag by $by that holds the sheet pulled down past half as the '
      'keyboard starts to leave follows the finger back and keeps it open',
      (tester) async {
        const step = 40.0;
        const held = 4;
        const followed = 6;
        _rows = handle ? [3, 6, 3] : [12];
        final steps = handle ? 10 : 14;
        late ModalRoute<Object?> route;
        late double rest;
        double top() => tester.getTopLeft(find.byType(SheetDragHandle)).dy;
        Future<List<_Frame>> run({required bool back}) async {
          await tester.pumpWidget(const SizedBox());
          setKeyboard(tester, 0);
          await open(tester);
          await type(tester, 0);
          route = ModalRoute.of(tester.element(grip(handle)))!;
          rest = top();
          final gesture = await tester.startGesture(
            tester.getCenter(grip(handle)),
          );
          await gesture.moveBy(const Offset(0, kDragSlopDefault));
          for (var index = 0; index < steps; index++) {
            await gesture.moveBy(const Offset(0, step));
            await tester.pump(_frame);
          }
          expect(top() - rest, greaterThan((_phone.height - rest) / 2));
          final frames = await drive(tester, (frame) async {
            FocusManager.instance.primaryFocus?.unfocus();
            await tester.idle();
            for (var index = 0; index < held; index++) {
              await frame();
            }
            for (var index = 0; index < steps; index++) {
              await gesture.moveBy(Offset(0, back ? -step : 0));
              await frame();
            }
            await gesture.up();
          }, lag: 2);
          await tester.pumpAndSettle();
          return frames;
        }

        final still = await run(back: false);
        final back = await run(back: true);
        expect(route.isActive, isTrue);
        expect(route.animation!.value, 1);
        expect(top(), lessThan(rest + (_phone.height - rest) / 2));
        double gained(int index) =>
            back[index].sheets.first!.top - still[index].sheets.first!.top;
        for (var index = held + 1; index <= held + followed; index++) {
          expect(back[index].keyboard, greaterThan(0));
          expect(
            gained(index) - gained(index - 1),
            inInclusiveRange(-step - _followSlack, -step * 0.8),
            reason: 'frame $index of the pull back',
          );
        }
      },
    );
  }

  for (final (by, handle) in [('the handle', true), ('the content', false)]) {
    testWidgets('a drag by $by let go while the keyboard leaves hands the '
        'sheet to the spring where it stands', (tester) async {
      const held = 3;
      _rows = handle ? [3, 6, 3] : [12];
      await open(tester);
      await type(tester, 0);
      final gesture = await tester.startGesture(tester.getCenter(grip(handle)));
      await gesture.moveBy(const Offset(0, kDragSlopDefault));
      for (var index = 0; index < 2; index++) {
        await gesture.moveBy(const Offset(0, 20));
        await tester.pump(_frame);
      }
      final frames = await drive(tester, (frame) async {
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.idle();
        for (var index = 0; index < held; index++) {
          await frame();
        }
        await gesture.up();
      }, lag: 2);
      expect(frames[held].keyboard, greaterThan(_keyboard / 2));
      final tops = topsOf(frames, 0).sublist(held);
      final travel = tops.reduce(math.max) - tops.reduce(math.min);
      for (var index = 1; index < tops.length; index++) {
        expect(
          (tops[index] - tops[index - 1]).abs(),
          lessThanOrEqualTo(travel * _springStep + _settleSlack),
          reason: 'frame ${held + index} after the release: $tops',
        );
      }
    });
  }

  for (final cancel in [false, true]) {
    const handle = true;
    {
      testWidgets('a drag that pulled the route down when the keyboard '
          'leaves ${cancel ? 'and is cancelled' : 'and lets go'} leaves it open '
          'or closed', (tester) async {
        _rows = [3, 6, 3];
        await open(tester);
        await type(tester, 0);
        final route = ModalRoute.of(tester.element(grip(handle)))!;
        final gesture = await tester.startGesture(
          tester.getCenter(grip(handle)),
        );
        await gesture.moveBy(const Offset(0, kDragSlopDefault));
        for (var step = 0; step < 6; step++) {
          await gesture.moveBy(const Offset(0, 40));
          await tester.pump(_frame);
        }
        expect(route.animation!.value, inExclusiveRange(0.0, 1.0));
        await drive(tester, (frame) async {
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.idle();
          for (var step = 0; step < 6; step++) {
            await frame();
          }
          await (cancel ? gesture.cancel() : gesture.up());
        }, lag: 2);
        if (route.isActive) {
          expect(route.animation!.value, 1);
        }
      });
    }
  }

  for (final (by, handle) in [('the handle', true), ('the content', false)]) {
    testWidgets('a drag up by $by from the tallest detent as the keyboard '
        'leaves takes the sheet where it stands', (tester) async {
      const step = 8.0;
      const steps = 30;
      _rows = [12];
      _keyboardFrames = 8;
      await open(tester);
      await tester.fling(
        find.byType(SheetDragHandle),
        const Offset(0, -300),
        1000,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      await type(tester, 0);
      final frames = await drive(tester, (frame) async {
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.idle();
        final gesture = await tester.startGesture(
          tester.getCenter(
            handle ? find.byType(SheetDragHandle) : find.text('field 0.1'),
          ),
        );
        await gesture.moveBy(const Offset(0, -kDragSlopDefault));
        for (var index = 0; index < steps; index++) {
          await gesture.moveBy(const Offset(0, -step));
          await frame();
        }
        await gesture.up();
      }, lag: 2);
      final tops = topsOf(frames, 0);
      final down = frames.indexWhere((frame) => frame.keyboard == 0, 1);
      expect(down, inInclusiveRange(1, steps - 1));
      for (var index = down + 1; index <= steps; index++) {
        expect(
          tops[index],
          lessThanOrEqualTo(tops[index - 1] + _followSlack),
          reason: 'frame $index after the keyboard left at $down: $tops',
        );
      }
      final settle = (tops.last - tops[steps]).abs();
      for (var index = steps + 1; index < tops.length; index++) {
        expect(
          (tops[index] - tops[index - 1]).abs(),
          lessThanOrEqualTo(settle * _springStep + _followSlack),
          reason: 'frame $index after the release at $steps: $tops',
        );
      }
    });
  }

  for (final (what, size) in [('sheet', _phone), ('form card', _tablet)]) {
    testWidgets('a $what at rest while the keyboard stays leaving asks for '
        'no frames', (tester) async {
      _rows = [3, 6, 3];
      await open(tester, size: size);
      await type(tester, 0);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(tester.view.viewInsets.bottom, _keyboard);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  group('while the keyboard stays up', () {
    for (final (rows, down) in [
      ([3, 6, 3], false),
      ([6, 3, 6], true),
    ]) {
      testWidgets('a push to a page that types moves the sheet one way '
          '(${rows.join('/')})', (tester) async {
        _rows = rows;
        await open(tester);
        await type(tester, 0);
        final frames = await drive(
          tester,
          (_) => tapAction(tester, 'next 0 typing'),
          lag: 2,
        );
        expect(focusIsTyping(), isTrue);
        expect(tester.view.viewInsets.bottom, _keyboard);
        expectOneWay(frames, down: [down]);
        expectShown(frames);
      });
    }
  });

  group('while the keyboard rises', () {
    for (final (rows, down) in [
      ([3, 6, 3], false),
      ([6, 3, 6], false),
    ]) {
      testWidgets('a push to a page that types moves the sheet one way '
          '(${rows.join('/')})', (tester) async {
        _rows = rows;
        await open(tester);
        final frames = await drive(
          tester,
          (_) => tapAction(tester, 'next 0 typing'),
          lag: 2,
        );
        expect(tester.view.viewInsets.bottom, _keyboard);
        expectOneWay(frames, down: [down]);
        expectShown(frames);
      });
    }
  });
}
