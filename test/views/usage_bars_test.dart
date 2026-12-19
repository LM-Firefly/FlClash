import 'dart:math' as math;
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/usage_period.dart';
import 'package:fl_clash/ui/percent_ring.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/usage/usage_bars.dart';
import 'package:fl_clash/views/usage/usage_summary.dart';
import 'dart:ui' show ClipOp;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

final _today = DateTime(2024, 3, 14);
final _week = UsageRange(UsagePeriod.week, 0, _today);
final _otherWeek = UsageRange(UsagePeriod.week, 1, _today);
final _curveAtHalf = Curves.easeOutCubic.transform(0.5);
const _half = Duration(milliseconds: 200);

UsageRange _range(UsagePeriod period) => UsageRange(period, 0, _today);

List<UsageSum> _proxied(List<int> bytes) => [
  for (final value in bytes) UsageSum(proxyDown: value),
];

List<UsageSum> _rhythm(int count, int Function(int index) bytes) => [
  for (var index = 0; index < count; index++)
    UsageSum(proxyDown: bytes(index), directDown: bytes(index) ~/ 2),
];

class _Recorder extends Fake implements Canvas {
  final shapes = <(RSuperellipse, int)>[];
  final clips = <Object>[];
  final rects = <(Rect, int)>[];

  @override
  void drawRSuperellipse(RSuperellipse rsuperellipse, Paint paint) =>
      shapes.add((rsuperellipse, paint.color.toARGB32()));

  @override
  void clipRSuperellipse(
    RSuperellipse rsuperellipse, {
    bool doAntiAlias = true,
  }) => clips.add(rsuperellipse);

  @override
  void clipRect(
    Rect rect, {
    ClipOp clipOp = ClipOp.intersect,
    bool doAntiAlias = true,
  }) => clips.add(rect);

  @override
  void drawRect(Rect rect, Paint paint) =>
      rects.add((rect, paint.color.toARGB32()));

  @override
  void save() {}

  @override
  void restore() {}

  List<Rect> get outlines => [
    for (final (shape, _) in shapes) shape.outerRect,
    for (final clip in clips)
      switch (clip) {
        RSuperellipse() => clip.outerRect,
        _ => clip as Rect,
      },
  ]..sort((a, b) => a.left.compareTo(b.left));
}

class _Chart extends StatelessWidget {
  const _Chart({
    required this.range,
    required this.bars,
    this.selected,
    this.onSelect,
    this.reduceMotion = false,
    this.width = 310,
  });

  final UsageRange range;
  final List<UsageSum> bars;
  final int? selected;
  final ValueChanged<int?>? onSelect;
  final bool reduceMotion;
  final double width;

  @override
  Widget build(BuildContext context) {
    final chart = UsageBars(
      range: range,
      bars: bars,
      selected: selected,
      onSelect: onSelect,
      height: 100,
      peakLabelHeight: 16,
      peakLabel: (context, peak) => peak,
    );
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, child: chart),
      ),
    );
  }
}

Future<void> _pump(WidgetTester tester, _Chart chart) =>
    tester.pumpWidget(TestApp(child: chart));

final _painted = find.descendant(
  of: find.byType(UsageBars),
  matching: find.byType(CustomPaint),
);

_Recorder _draw(WidgetTester tester) {
  final recorder = _Recorder();
  tester
      .widget<CustomPaint>(_painted)
      .painter!
      .paint(recorder, tester.getSize(_painted));
  return recorder;
}

String _peak(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(of: find.byType(UsageBars), matching: find.byType(Text)),
    )
    .data!;

Rect _bar(double left, double width, double height) =>
    Rect.fromLTWH(left, 100 - height, width, height);

void _expectRects(List<Rect> actual, List<Rect> expected) {
  expect(actual, hasLength(expected.length));
  for (var index = 0; index < expected.length; index++) {
    final (a, e) = (actual[index], expected[index]);
    for (final (x, y) in [
      (a.left, e.left),
      (a.top, e.top),
      (a.right, e.right),
      (a.bottom, e.bottom),
    ]) {
      expect(x, moreOrLessEquals(y), reason: 'bar $index: $a against $e');
    }
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

// Seven week bars 28 wide, centred in slots of 226/7 with gaps of 14 at 310
// points, and filling slots of 166/7 at 250.
const _weekLefts = {
  310: [15 / 7, 339 / 7, 663 / 7, 987 / 7, 1311 / 7, 1635 / 7, 1959 / 7],
  250: [0.0, 264 / 7, 528 / 7, 792 / 7, 1056 / 7, 1320 / 7, 1584 / 7],
};
const _weekWidths = {310: 28.0, 250: 166 / 7};

List<Rect> _weekBars(List<double> heights, {int width = 310}) => [
  for (final (index, height) in heights.indexed)
    if (height > 0)
      _bar(_weekLefts[width]![index], _weekWidths[width]!, height),
];

List<UsageSum> _periodBars(UsagePeriod period) =>
    _rhythm(_range(period).barCount, (index) => 7 * index % 11 + 1);

Future<_Recorder> _fresh(WidgetTester tester, _Chart chart) async {
  await tester.pumpWidget(const SizedBox());
  await _pump(tester, chart);
  return _draw(tester);
}

void _expectSamePicture(_Recorder actual, _Recorder expected) {
  expect(actual.shapes, expected.shapes);
  expect(actual.clips, expected.clips);
  expect(actual.rects, expected.rects);
}

void main() {
  setUpAll(initializeDateFormatting);

  testWidgets('a split starts as copies stacked on each old bar and spreads '
      'them out on the curve', (tester) async {
    // Two bars over 310 points sit at 60–88 and 222–250; four at 19.5 + 81j.
    await _pump(
      tester,
      _Chart(
        range: _week,
        bars: [
          const UsageSum(proxyDown: 8, directDown: 2),
          const UsageSum(proxyDown: 4),
        ],
      ),
    );

    await _pump(
      tester,
      _Chart(range: _otherWeek, bars: _proxied([1, 2, 3, 4])),
    );

    _expectRects(_draw(tester).outlines, [
      _bar(60, 28, 100),
      _bar(222, 28, 40),
    ]);
    expect(_peak(tester), dashboardTraffic(10));

    await tester.pump(_half);
    final t = _curveAtHalf;
    final scale = _lerp(10, 4, t);
    _expectRects(_draw(tester).outlines, [
      _bar(_lerp(60, 19.5, t), 28, 100 * _lerp(10, 1, t) / scale),
      _bar(_lerp(60, 100.5, t), 28, 100 * _lerp(10, 2, t) / scale),
      _bar(_lerp(222, 181.5, t), 28, 100 * _lerp(4, 3, t) / scale),
      _bar(_lerp(222, 262.5, t), 28, 100 * _lerp(4, 4, t) / scale),
    ]);
    expect(_peak(tester), dashboardTraffic(scale.round()));

    await tester.pump(_half + const Duration(milliseconds: 1));
    _expectRects(_draw(tester).outlines, [
      _bar(19.5, 28, 25),
      _bar(100.5, 28, 50),
      _bar(181.5, 28, 75),
      _bar(262.5, 28, 100),
    ]);
    expect(_peak(tester), dashboardTraffic(4));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a merge slides the old bars together onto the new ones', (
    tester,
  ) async {
    await _pump(tester, _Chart(range: _week, bars: _proxied([1, 2, 3, 4])));

    await _pump(
      tester,
      _Chart(
        range: _otherWeek,
        bars: [
          const UsageSum(proxyDown: 8, directDown: 2),
          const UsageSum(proxyDown: 4),
        ],
      ),
    );
    await tester.pump(_half);

    final t = _curveAtHalf;
    final scale = _lerp(4, 10, t);
    _expectRects(_draw(tester).outlines, [
      _bar(_lerp(19.5, 60, t), 28, 100 * _lerp(1, 10, t) / scale),
      _bar(_lerp(100.5, 60, t), 28, 100 * _lerp(2, 10, t) / scale),
      _bar(_lerp(181.5, 222, t), 28, 100 * _lerp(3, 4, t) / scale),
      _bar(_lerp(262.5, 222, t), 28, 100 * _lerp(4, 4, t) / scale),
    ]);

    await tester.pump(_half + const Duration(milliseconds: 1));
    _expectRects(_draw(tester).outlines, [
      _bar(60, 28, 100),
      _bar(222, 28, 40),
    ]);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a merge dims no bar until the bars it picks from are its own', (
    tester,
  ) async {
    await _pump(
      tester,
      _Chart(range: _week, bars: _proxied([1, 2, 3, 4]), selected: 1),
    );
    await _pump(
      tester,
      _Chart(range: _otherWeek, bars: _proxied([4, 4]), selected: 1),
    );
    final full = tester.element(_painted).colorScheme.primary.toARGB32();
    await tester.pump(_half);

    expect(
      [for (final (_, color) in _draw(tester).shapes) color],
      [full, full, full, full],
    );

    await tester.pump(_half + const Duration(milliseconds: 1));
    final dim = Color(full).withValues(alpha: 0.35).toARGB32();
    expect([for (final (_, color) in _draw(tester).shapes) color], [dim, full]);
  });

  // Bar [index] of [count] belongs to the one of [other] bars it overlaps
  // most in time, the later on a tie.
  int mostOverlapped(int index, int count, int other) {
    final from = index * other;
    final to = from + other;
    var owner = 0;
    var most = 0;
    for (var under = 0; under < other; under++) {
      final int overlap =
          math.min(to, (under + 1) * count) - math.max(from, under * count);
      if (overlap >= most) {
        owner = under;
        most = overlap;
      }
    }
    return owner;
  }

  // Bar edges at 310 points: a week's 28 wide in slots of 226/7, a month's
  // 220/31 wide with gaps of 3, a day's 241/24 wide with gaps of 3.
  final edges = {
    UsagePeriod.week: [
      for (var index = 0; index < 7; index++)
        ((324 * index + 15) / 7, (324 * index + 211) / 7),
    ],
    UsagePeriod.month: [
      for (var index = 0; index < 31; index++)
        (313 * index / 31, (313 * index + 220) / 31),
    ],
    UsagePeriod.day: [
      for (var index = 0; index < 24; index++)
        (313 * index / 24, (313 * index + 241) / 24),
    ],
  };

  for (final (from, to, after) in [
    (UsagePeriod.week, UsagePeriod.month, null),
    (UsagePeriod.month, UsagePeriod.week, null),
    (UsagePeriod.day, UsagePeriod.month, null),
    (UsagePeriod.month, UsagePeriod.day, null),
    (UsagePeriod.week, UsagePeriod.day, UsagePeriod.month),
  ]) {
    final merged = after == null ? '' : ' after a merge from ${after.name}';
    testWidgets('${from.name} to ${to.name}$merged pairs each bar with the '
        'one it overlaps most in time', (tester) async {
      if (after != null) {
        await _pump(
          tester,
          _Chart(range: _range(after), bars: _periodBars(after)),
        );
      }
      await _pump(tester, _Chart(range: _range(from), bars: _periodBars(from)));
      await tester.pump(usageMorphDuration + const Duration(milliseconds: 1));
      await _pump(tester, _Chart(range: _range(to), bars: _periodBars(to)));
      await tester.pump(_half);

      final old = edges[from]!;
      final next = edges[to]!;
      final split = next.length >= old.length;
      final moving = [
        for (var index = 0; index < math.max(old.length, next.length); index++)
          split
              ? (
                  old[mostOverlapped(index, next.length, old.length)],
                  next[index],
                )
              : (
                  old[index],
                  next[mostOverlapped(index, old.length, next.length)],
                ),
      ];
      final drawn = _draw(tester).outlines;
      expect(drawn, hasLength(moving.length));
      for (final (index, ((startLeft, startRight), (endLeft, endRight)))
          in moving.indexed) {
        expect(
          drawn[index].left,
          moreOrLessEquals(_lerp(startLeft, endLeft, _curveAtHalf)),
          reason: 'bar $index',
        );
        expect(
          drawn[index].right,
          moreOrLessEquals(_lerp(startRight, endRight, _curveAtHalf)),
          reason: 'bar $index',
        );
      }
    });
  }

  testWidgets('the gaps between bars open and close on the bars\' curve', (
    tester,
  ) async {
    await _pump(
      tester,
      _Chart(range: _week, bars: _periodBars(UsagePeriod.week)),
    );
    await _pump(
      tester,
      _Chart(
        range: _range(UsagePeriod.month),
        bars: _periodBars(UsagePeriod.month),
      ),
    );

    for (final elapsed in [0, 100, 200, 300]) {
      final t = Curves.easeOutCubic.transform(elapsed / 400);
      final drawn = _draw(tester).outlines;
      if (elapsed == 0) {
        expect(drawn, hasLength(7));
      } else {
        // Copies of one week bar start on top of each other, a whole bar
        // apart; copies of neighbouring week bars start a week's gap apart.
        for (var index = 1; index < 31; index++) {
          final apart =
              mostOverlapped(index, 31, 7) != mostOverlapped(index - 1, 31, 7);
          expect(
            drawn[index].left - drawn[index - 1].right,
            moreOrLessEquals(_lerp(apart ? 128 / 7 : -28, 3, t)),
            reason: 'gap before bar $index at $elapsed ms',
          );
        }
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
  });

  for (final (from, to) in [
    (UsagePeriod.week, UsagePeriod.month),
    (UsagePeriod.month, UsagePeriod.week),
    (UsagePeriod.day, UsagePeriod.week),
    (UsagePeriod.week, UsagePeriod.day),
    (UsagePeriod.day, UsagePeriod.month),
    (UsagePeriod.month, UsagePeriod.day),
  ]) {
    testWidgets('${from.name} to ${to.name} begins on the old chart and ends '
        'on the new one', (tester) async {
      final before = _Chart(range: _range(from), bars: _periodBars(from));
      final after = _Chart(range: _range(to), bars: _periodBars(to));
      final old = await _fresh(tester, before);
      final settled = await _fresh(tester, after);

      await tester.pumpWidget(const SizedBox());
      await _pump(tester, before);
      await _pump(tester, after);
      _expectSamePicture(_draw(tester), old);

      await tester.pump(usageMorphDuration + const Duration(milliseconds: 1));
      _expectSamePicture(_draw(tester), settled);
      expect(tester.hasRunningAnimations, isFalse);
    });
  }

  for (final (first, second, third) in [
    (UsagePeriod.week, UsagePeriod.month, UsagePeriod.day),
    (UsagePeriod.month, UsagePeriod.week, UsagePeriod.day),
    (UsagePeriod.day, UsagePeriod.month, UsagePeriod.week),
  ]) {
    testWidgets('${first.name} to ${second.name} turned to ${third.name} '
        'midway carries on from the bars drawn', (tester) async {
      await _pump(
        tester,
        _Chart(range: _range(first), bars: _periodBars(first)),
      );
      await _pump(
        tester,
        _Chart(range: _range(second), bars: _periodBars(second)),
      );
      await tester.pump(const Duration(milliseconds: 150));
      final midway = _draw(tester);

      await _pump(
        tester,
        _Chart(range: _range(third), bars: _periodBars(third)),
      );

      _expectSamePicture(_draw(tester), midway);
    });
  }

  testWidgets('a move up from an empty week interrupted midway carries on '
      'from the heights drawn and the peak shown', (tester) async {
    await _pump(
      tester,
      _Chart(range: _week, bars: _proxied(List.filled(7, 0))),
    );
    await _pump(
      tester,
      _Chart(range: _otherWeek, bars: _proxied([100, 50, 0, 0, 0, 0, 0])),
    );
    await tester.pump(const Duration(milliseconds: 83));
    final midway = _draw(tester).outlines;
    final shown = _peak(tester);
    expect(shown, dashboardTraffic(100));
    expect(midway[0].height / midway[1].height, moreOrLessEquals(2));
    expect(midway[0].height, inExclusiveRange(40, 60));

    await _pump(
      tester,
      _Chart(range: _week, bars: _proxied([10, 10, 10, 10, 10, 10, 10])),
    );

    _expectRects(_draw(tester).outlines.take(2).toList(), midway);
    expect(_peak(tester), shown);
  });

  testWidgets('a move down to an empty week keeps the old scale, then shows '
      'none', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      _Chart(range: _week, bars: _proxied([100, 50, 0, 0, 0, 0, 0])),
    );
    await _pump(
      tester,
      _Chart(range: _otherWeek, bars: _proxied(List.filled(7, 0))),
    );

    await tester.pump(_half);
    final left = 1 - _curveAtHalf;
    _expectRects(_draw(tester).outlines, _weekBars([100 * left, 50 * left]));
    expect(_peak(tester), dashboardTraffic(100));
    expect(find.bySemanticsLabel(dashboardTraffic(100)), findsOneWidget);

    await tester.pump(_half + const Duration(milliseconds: 1));
    expect(_draw(tester).outlines, isEmpty);
    expect(_peak(tester), dashboardTraffic(0));
    expect(find.bySemanticsLabel(dashboardTraffic(0)), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
    semantics.dispose();
  });

  testWidgets('a refresh landing in a switch moves on from the bars drawn', (
    tester,
  ) async {
    await _pump(
      tester,
      _Chart(range: _range(UsagePeriod.day), bars: _rhythm(24, (i) => i + 1)),
    );
    await _pump(tester, _Chart(range: _week, bars: _rhythm(7, (i) => i + 1)));
    await tester.pump(const Duration(milliseconds: 150));
    final midway = _draw(tester).outlines;
    final shown = _peak(tester);

    await _pump(tester, _Chart(range: _week, bars: _rhythm(7, (i) => 3 * i)));

    _expectRects(_draw(tester).outlines, midway);
    expect(_peak(tester), shown);
  });

  testWidgets('a refresh of the same period moves only the heights, on the '
      'curve', (tester) async {
    await _pump(
      tester,
      _Chart(range: _week, bars: _proxied([2, 4, 4, 4, 4, 4, 4])),
    );

    await _pump(
      tester,
      _Chart(range: _week, bars: _proxied([4, 2, 2, 2, 2, 2, 2])),
    );
    await tester.pump(_half);

    final t = _curveAtHalf;
    final first = 100 * _lerp(2, 4, t) / 4;
    final rest = 100 * _lerp(4, 2, t) / 4;
    _expectRects(
      _draw(tester).outlines,
      _weekBars([first, rest, rest, rest, rest, rest, rest]),
    );
  });

  testWidgets('reduced motion switches at once', (tester) async {
    await _pump(
      tester,
      _Chart(
        range: _range(UsagePeriod.day),
        bars: _rhythm(24, (i) => i),
        reduceMotion: true,
      ),
    );

    await _pump(
      tester,
      _Chart(
        range: _week,
        bars: _proxied([1, 2, 4, 4, 4, 4, 4]),
        reduceMotion: true,
      ),
    );

    _expectRects(
      _draw(tester).outlines,
      _weekBars([25, 50, 100, 100, 100, 100, 100]),
    );
    expect(_peak(tester), dashboardTraffic(4));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('reduced motion turned on midway ends the move at once', (
    tester,
  ) async {
    final bars = _proxied([1, 2, 4, 4, 4, 4, 4]);
    await _pump(
      tester,
      _Chart(range: _range(UsagePeriod.day), bars: _rhythm(24, (i) => i)),
    );
    await _pump(tester, _Chart(range: _week, bars: bars));
    await tester.pump(const Duration(milliseconds: 100));

    await _pump(tester, _Chart(range: _week, bars: bars, reduceMotion: true));

    _expectRects(
      _draw(tester).outlines,
      _weekBars([25, 50, 100, 100, 100, 100, 100]),
    );
    expect(_peak(tester), dashboardTraffic(4));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a new width midway ends the move at that width', (tester) async {
    final bars = _proxied([1, 2, 4, 4, 4, 4, 4]);
    await _pump(
      tester,
      _Chart(range: _range(UsagePeriod.day), bars: _rhythm(24, (i) => i)),
    );
    await _pump(tester, _Chart(range: _week, bars: bars));
    await tester.pump(const Duration(milliseconds: 100));

    await _pump(tester, _Chart(range: _week, bars: bars, width: 250));

    _expectRects(
      _draw(tester).outlines,
      _weekBars([25, 50, 100, 100, 100, 100, 100], width: 250),
    );
    expect(_peak(tester), dashboardTraffic(4));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('each tick repaints the chart and the peak', (tester) async {
    await _pump(
      tester,
      _Chart(range: _range(UsagePeriod.day), bars: _rhythm(24, (i) => i)),
    );
    await _pump(tester, _Chart(range: _week, bars: _rhythm(7, (i) => i + 1)));
    final boundary = tester.renderObject(_painted).parent!;
    var picture = boundary.debugLayer!.firstChild;
    var peak = _peak(tester);

    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final next = boundary.debugLayer!.firstChild;
      expect(identical(next, picture), isFalse, reason: 'frame $frame');
      picture = next;
      if (frame < 8) {
        expect(_peak(tester), isNot(peak), reason: 'frame $frame');
        peak = _peak(tester);
      }
    }
  });

  testWidgets('each bar is picked by a tap on its slot and named in full', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final bars = _proxied([1024, 0, 2048, 1024, 1024, 1024, 1024]);
    final picked = <int?>[];
    await _pump(
      tester,
      _Chart(range: _week, bars: bars, selected: 2, onSelect: picked.add),
    );

    final names = [
      for (final (index, day) in [
        'Mar 11 Mon',
        'Mar 12 Tue',
        'Mar 13 Wed',
        'Mar 14 Thu',
        'Mar 15 Fri',
        'Mar 16 Sat',
        'Mar 17 Sun',
      ].indexed)
        '$day, ${dashboardTraffic(bars[index].total)}',
    ];
    for (final (index, name) in names.indexed) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(name)),
        isSemantics(
          label: name,
          isButton: index != 1,
          isSelected: index == 2,
          hasTapAction: index != 1,
        ),
        reason: name,
      );
    }
    await tester.tap(find.bySemanticsLabel(names[2]));
    await tester.tap(find.bySemanticsLabel(names[0]));
    await tester.tap(find.bySemanticsLabel(names[1]));
    expect(picked, [null, 0]);
    semantics.dispose();
  });

  testWidgets('settled bars keep the shape of the bars they replace', (
    tester,
  ) async {
    await _pump(
      tester,
      _Chart(
        range: _week,
        bars: [
          const UsageSum(proxyDown: 1000, directDown: 1000),
          const UsageSum(directDown: 1),
          const UsageSum(proxyDown: 1, directDown: 999),
          const UsageSum(proxyDown: 500),
          const UsageSum(),
          const UsageSum(),
          const UsageSum(),
        ],
        selected: 0,
      ),
    );
    final context = tester.element(_painted);
    final proxy = context.colorScheme.primary;
    final direct = DashboardColors.of(context).series2;
    int dim(Color color) => color.withValues(alpha: 0.35).toARGB32();

    final drawn = _draw(tester);

    final bars = _weekBars([100, 3, 50, 25]);
    void expectShape(Object drawn, Rect bar) {
      expect(drawn, isA<RSuperellipse>());
      final shape = drawn as RSuperellipse;
      _expectRects([shape.outerRect], [bar]);
      const corner = Radius.circular(7);
      expect(
        [shape.tlRadius, shape.trRadius, shape.blRadius, shape.brRadius],
        [corner, corner, corner, corner],
      );
    }

    expect(drawn.clips, hasLength(2));
    expectShape(drawn.clips[0], bars[0]);
    expectShape(drawn.clips[1], bars[2]);
    _expectRects(
      [for (final (rect, _) in drawn.rects) rect],
      [
        Rect.fromLTRB(bars[0].left, 0, bars[0].right, 50),
        Rect.fromLTRB(bars[0].left, 50, bars[0].right, 100),
        Rect.fromLTRB(bars[2].left, 50, bars[2].right, 98),
        Rect.fromLTRB(bars[2].left, 98, bars[2].right, 100),
      ],
    );
    expect(
      [for (final (_, color) in drawn.rects) color],
      [direct.toARGB32(), proxy.toARGB32(), dim(direct), dim(proxy)],
    );
    expect(drawn.shapes, hasLength(2));
    expectShape(drawn.shapes[0].$1, bars[1]);
    expectShape(drawn.shapes[1].$1, bars[3]);
    expect(
      [for (final (_, color) in drawn.shapes) color],
      [dim(direct), dim(proxy)],
    );
  });

  group('the ring', () {
    Future<void> show(
      WidgetTester tester,
      UsageSum sum, {
      bool reduceMotion = false,
    }) => tester.pumpWidget(
      TestApp(
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reduceMotion),
            child: Center(
              child: SizedBox(
                width: 260,
                child: UsageFigures(sum: sum, ringSize: 70),
              ),
            ),
          ),
        ),
      ),
    );
    final ringFinder = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is PercentRingPainter,
    );
    PercentRingPainter ring(WidgetTester tester) =>
        tester.widget<CustomPaint>(ringFinder).painter! as PercentRingPainter;

    testWidgets('moves its share and colour on the bars\' curve', (
      tester,
    ) async {
      await show(tester, const UsageSum());
      final track = ring(tester).off;
      final series2 = DashboardColors.of(tester.element(ringFinder)).series2;

      await show(tester, const UsageSum(proxyDown: 1, directDown: 3));
      expect(ring(tester).value, 0);
      expect(ring(tester).off, track);

      await tester.pump(_half);
      expect(ring(tester).value, moreOrLessEquals(0.25 * _curveAtHalf));
      expect(ring(tester).off, Color.lerp(track, series2, _curveAtHalf));

      await tester.pump(const Duration(milliseconds: 199));
      expect(ring(tester).value, lessThan(0.25));
      await tester.pump(const Duration(milliseconds: 1));
      expect(ring(tester).value, 0.25);
      expect(ring(tester).off, series2);
      await tester.pump(const Duration(milliseconds: 1));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('shows a new share at once with reduced motion', (
      tester,
    ) async {
      await show(tester, const UsageSum(proxyDown: 1));
      await show(tester, const UsageSum(directDown: 1), reduceMotion: true);

      expect(ring(tester).value, 0);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('ends a move under way when reduced motion turns on', (
      tester,
    ) async {
      await show(tester, const UsageSum(proxyDown: 1));
      await show(tester, const UsageSum(directDown: 1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(ring(tester).value, inExclusiveRange(0, 1));

      await show(tester, const UsageSum(directDown: 1), reduceMotion: true);

      expect(ring(tester).value, 0);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
