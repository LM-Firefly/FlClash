import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Picture, PictureRecorder;

import 'package:clock/clock.dart';
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/usage_period.dart';
import 'package:fl_clash/ui/percent_ring.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/usage/usage_bars.dart';
import 'package:fl_clash/views/usage/usage_summary.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

final _thursday = DateTime(2024, 3, 14, 15, 30);
final _mondayEarly = DateTime(2024, 3, 11, 0, 15);
final _monthStart = DateTime(2024, 3, 1, 0, 15);
final _curveAtHalf = Curves.easeOutCubic.transform(0.5);
const _half = Duration(milliseconds: 200);
const _pace = Duration(milliseconds: 450);

UsageRange _range(UsagePeriod period, DateTime now, [int offset = 0]) =>
    UsageRange(period, offset, DateTime(now.year, now.month, now.day));

bool _arrived(UsageRange range, int index, DateTime now) {
  final today = usageDay(now);
  return range.period == UsagePeriod.day
      ? range.from < today || (range.from == today && index <= now.hour)
      : usageDay(range.dateOfBar(index)) <= today;
}

/// Traffic in the slots [now] has reached, some of them empty.
List<UsageSum> _traffic(UsageRange range, DateTime now, {int seed = 0}) => [
  for (var i = 0; i < range.barCount; i++)
    if (!_arrived(range, i, now) || (i + seed) % 5 == 2)
      const UsageSum()
    else
      UsageSum(
        proxyDown: 1000 * ((7 * i + seed) % 11 + 1),
        directDown: 400 * ((3 * i + seed) % 7),
      ),
];

List<UsageSum> _proxied(List<int> bytes) => [
  for (final value in bytes) UsageSum(proxyDown: value),
];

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
      wide: width >= 600,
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

_Chart _period(
  UsagePeriod period,
  DateTime now, {
  double width = 310,
  int offset = 0,
  int seed = 0,
}) {
  final range = _range(period, now, offset);
  return _Chart(
    range: range,
    bars: _traffic(range, now, seed: seed),
    width: width,
  );
}

const _dim = 0.35;

Future<void> _pump(WidgetTester tester, Widget chart) =>
    tester.pumpWidget(TestApp(child: chart));

final _painted = find.descendant(
  of: find.byType(UsageBars),
  matching: find.byType(CustomPaint),
);

CustomPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(_painted).painter!;

String _peak(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(of: find.byType(UsageBars), matching: find.byType(Text)),
    )
    .data!;

/// The chart as painted, one pixel per dp, premultiplied RGBA.
final class _Frame {
  _Frame(this.width, this.height, this.pixels);

  final int width;
  final int height;
  final Uint8List pixels;

  int at(int x, int y, int channel) => pixels[4 * (y * width + x) + channel];

  double alpha(double x, double y) => at(x.floor(), y.floor(), 3) / 255;
}

Picture _record(
  WidgetTester tester, [
  void Function(Canvas canvas, Size size)? paint,
]) {
  final recorder = PictureRecorder();
  (paint ?? _painter(tester).paint)(Canvas(recorder), tester.getSize(_painted));
  return recorder.endRecording();
}

Future<_Frame> _raster(WidgetTester tester, Picture picture) async {
  final size = tester.getSize(_painted);
  final (width, height) = (size.width.ceil(), size.height.ceil());
  final bytes = await tester.runAsync(() async {
    final image = await picture.toImage(width, height);
    final data = await image.toByteData();
    image.dispose();
    return data!;
  });
  return _Frame(width, height, bytes!.buffer.asUint8List());
}

Future<_Frame> _render(
  WidgetTester tester, [
  void Function(Canvas canvas, Size size)? paint,
]) async {
  final picture = _record(tester, paint);
  final frame = await _raster(tester, picture);
  picture.dispose();
  return frame;
}

List<UsageBarShown> _shown(WidgetTester tester) =>
    usageBarsShown(_painter(tester));

Future<_Frame> _fresh(WidgetTester tester, Widget chart) async {
  await tester.pumpWidget(const SizedBox());
  await _pump(tester, chart);
  return _render(tester);
}

void _expectSamePixels(
  _Frame actual,
  _Frame expected,
  String reason, {
  int tolerance = 2,
}) {
  expect(actual.width, expected.width, reason: reason);
  for (var i = 0; i < actual.pixels.length; i++) {
    if ((actual.pixels[i] - expected.pixels[i]).abs() > tolerance) {
      final pixel = i ~/ 4;
      fail(
        '$reason: pixel (${pixel % actual.width}, ${pixel ~/ actual.width}) '
        'channel ${i % 4} is ${actual.pixels[i]}, not ${expected.pixels[i]}',
      );
    }
  }
}

void _expectPixel(_Frame frame, double x, double y, Color color, String why) {
  final a = color.a;
  final want = [color.r * a, color.g * a, color.b * a, a];
  for (var k = 0; k < 4; k++) {
    expect(
      frame.at(x.floor(), y.floor(), k),
      closeTo(want[k] * 255, 2),
      reason: '$why: channel $k',
    );
  }
}

bool _visible(UsageBarShown bar) =>
    bar.opacity > 0.004 && bar.height > 0.01 && bar.right > bar.left;

void _expectApart(List<UsageBarShown> bars, String reason) {
  for (final (i, a) in bars.indexed) {
    for (final b in bars.skip(i + 1)) {
      final overlap = math.min(a.right, b.right) - math.max(a.left, b.left);
      if (a.right > a.left && b.right > b.left && overlap > 1e-6) {
        fail('$reason: $a over $b');
      }
    }
  }
}

const _coarse = Duration(milliseconds: 16);

/// A ratio the screen often has that puts a dp edge inside a device pixel.
const _ratio = 2.625;

Future<_Frame> _composite(WidgetTester tester, double ratio) async {
  final boundary =
      tester.renderObject(_painted).parent! as RenderRepaintBoundary;
  final frame = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData();
    image.dispose();
    return _Frame(image.width, image.height, data!.buffer.asUint8List());
  });
  return frame!;
}

void _expectSane(List<UsageBarShown> bars, double width, String reason) {
  for (final bar in bars) {
    final sane =
        [
          bar.left,
          bar.right,
          bar.height,
          bar.proxy,
        ].every((value) => value.isFinite) &&
        -2 <= bar.left &&
        bar.left <= bar.right + 1e-9 &&
        bar.right <= width + 2 &&
        bar.height >= 0 &&
        0 <= bar.proxy &&
        bar.proxy <= bar.height + 1e-9 &&
        0 <= bar.opacity &&
        bar.opacity <= 1 &&
        0 <= bar.active &&
        bar.active <= 1;
    expect(sane, isTrue, reason: '$reason: $bar');
  }
}

/// Bars closing in leave a gap under a device pixel for up to 3 frames.
const _lasting = 5;

/// Fails on a seam line, an empty bar or a flicker held in one place on
/// screen for [_lasting] frames; an open gap between bars is not a seam.
final class _Watch {
  _Watch(this.ratio);

  final double ratio;
  var _lines = <int, int>{};
  var _empty = <int, int>{};
  var _flicker = <int, (int, int, int)>{};

  static int _run(Map<int, int> runs, int x) =>
      1 + [x - 1, x, x + 1].map((u) => runs[u] ?? 0).reduce(math.max);

  void add(_Frame frame, List<UsageBarShown> bars, String reason) {
    int alpha(int x, int y) => frame.at(x, y, 3);
    final drawn = bars.where(_visible).toList()
      ..sort((a, b) => a.left.compareTo(b.left));
    final gaps = [
      for (var i = 1; i < drawn.length; i++)
        if (drawn[i].left - drawn[i - 1].right > 1e-6)
          (drawn[i - 1].right * ratio, drawn[i].left * ratio),
    ];
    bool open(int x) => gaps.any((gap) => gap.$1 < x + 1 && x < gap.$2);
    int? middle(int x) {
      for (final bar in drawn) {
        if (bar.opacity >= 0.5 &&
            bar.height >= 3 &&
            bar.left * ratio + 1 <= x &&
            x + 2 <= bar.right * ratio) {
          return ((100 - bar.height / 2) * ratio).floor();
        }
      }
      return null;
    }

    final base = (98.5 * ratio).floor();
    final lines = <int, int>{};
    for (final y in [base, (80 * ratio).floor()]) {
      for (var x = 2; x < frame.width - 2; x++) {
        final (a, b) = (alpha(x - 2, y), alpha(x + 2, y));
        if (!open(x) &&
            a >= 200 &&
            b >= 200 &&
            (a - b).abs() <= 24 &&
            math.min(a, b) - alpha(x, y) > 24) {
          lines[x] = _run(_lines, x);
          expect(
            lines[x],
            lessThan(_lasting),
            reason:
                '$reason: a seam line at device x $x for ${lines[x]} frames',
          );
        }
      }
    }
    final empty = <int, int>{};
    final flicker = <int, (int, int, int)>{};
    for (var x = 0; x < frame.width; x++) {
      final y = middle(x);
      if (y == null) {
        continue;
      }
      final a = alpha(x, y);
      if (a == 0) {
        empty[x] = _run(_empty, x);
        expect(
          empty[x],
          lessThan(_lasting),
          reason:
              '$reason: nothing drawn at device x $x for ${empty[x]} frames',
        );
      }
      final (last, sign, flips) = _flicker[x] ?? (a, 0, 0);
      final step = a - last;
      final next = step.abs() <= 48 ? 0 : step.sign;
      final turns = next != 0 && sign != 0 && next != sign ? flips + 1 : 0;
      flicker[x] = (a, next == 0 ? sign : next, turns);
      expect(turns, lessThan(3), reason: '$reason: device x $x flickers');
    }
    _lines = lines;
    _empty = empty;
    _flicker = flicker;
  }
}

/// Plays [events] in 16 ms frames composited at [_ratio]: bars stay apart and
/// in range, nothing wrong lasts, and the chart settles as one built fresh.
Future<void> _play(
  WidgetTester tester,
  String name,
  Widget start,
  List<(int, Widget)> events, {
  double width = 310,
}) async {
  await tester.pumpWidget(const SizedBox());
  await _pump(tester, start);
  final pending = [...events];
  final watch = _Watch(_ratio);
  var elapsed = 0;
  while (pending.isNotEmpty || tester.hasRunningAnimations) {
    if (pending.isNotEmpty && pending.first.$1 <= elapsed) {
      await _pump(tester, pending.removeAt(0).$2);
      continue;
    }
    await tester.pump(_coarse);
    elapsed += 16;
    final reason = '$name at $elapsed ms';
    final now = _shown(tester);
    _expectSane(now, width, reason);
    _expectApart(now, reason);
    if (tester.hasRunningAnimations) {
      watch.add(await _composite(tester, _ratio), now, reason);
    }
    expect(elapsed, lessThan(5000), reason: '$name never settles');
  }
  _expectSamePixels(
    await _render(tester),
    await _fresh(tester, events.last.$2),
    '$name settles where a fresh chart starts',
    tolerance: 0,
  );
}

void main() {
  setUpAll(initializeDateFormatting);

  const periods = UsagePeriod.values;
  final nows = {
    'Thursday afternoon': _thursday,
    'Monday 00:15': _mondayEarly,
    'the 1st at 00:15': _monthStart,
  };
  final layouts = [
    for (final MapEntry(key: moment, value: now) in nows.entries)
      for (final width in [310.0, 600.0]) (moment, now, width),
  ];

  void sweep(
    String moment,
    DateTime now,
    double width, {
    required Iterable<int> frames,
    String? tag,
  }) {
    final tags = tag == null ? null : [tag];
    final what = tag == null ? '' : ' ($tag sweep)';
    testWidgets(
      'every switch on $moment at $width dp moves without a lasting seam, '
      'gap or flicker and settles on the new chart$what',
      tags: tags,
      (tester) async {
        await withClock(Clock.fixed(now), () async {
          for (final from in periods) {
            for (final to in periods) {
              if (from == to) {
                continue;
              }
              await _play(
                tester,
                '${from.name} to ${to.name}',
                _period(from, now, width: width),
                [(0, _period(to, now, width: width))],
                width: width,
              );
            }
          }
        });
      },
    );

    testWidgets(
      'a switch in flight on $moment at $width dp, at any frame and '
      'to any period, carries on without a lasting seam, gap or flicker$what',
      tags: tags,
      (tester) async {
        await withClock(Clock.fixed(now), () async {
          for (final from in periods) {
            for (final to in periods) {
              for (final then in periods) {
                if (from == to) {
                  continue;
                }
                for (final frame in frames) {
                  await _play(
                    tester,
                    '${from.name} to ${to.name}, then ${then.name} at frame '
                    '$frame',
                    _period(from, now, width: width),
                    [
                      (0, _period(to, now, width: width)),
                      (16 * frame, _period(then, now, width: width, seed: 3)),
                    ],
                    width: width,
                  );
                }
              }
            }
          }
        });
      },
    );

    testWidgets(
      'quick taps and second switches on $moment at $width dp move '
      'without a lasting seam, gap or flicker$what',
      tags: tags,
      (tester) async {
        await withClock(Clock.fixed(now), () async {
          Widget at(UsagePeriod period, [int offset = 0]) =>
              _period(period, now, width: width, offset: offset);
          Widget empty(UsagePeriod period) {
            final range = _range(period, now);
            return _Chart(
              range: range,
              bars: List.filled(range.barCount, const UsageSum()),
              width: width,
            );
          }

          const day = UsagePeriod.day;
          const week = UsagePeriod.week;
          const month = UsagePeriod.month;
          final runs = <String, (Widget, List<(int, Widget)>)>{
            'quick taps': (
              at(day),
              [
                (0, at(week)),
                (110, at(month)),
                (230, at(day)),
                (350, at(week)),
                (470, at(month)),
              ],
            ),
            'taps 80 ms apart': (
              at(month),
              [for (var i = 0; i < 6; i++) (80 * i, at(periods[i % 3]))],
            ),
            'back and on': (
              at(day),
              [(0, at(week)), (130, at(day)), (270, at(month))],
            ),
            'two turns': (
              at(week),
              [(0, at(month)), (150, at(week)), (250, at(month))],
            ),
            'a page back and forth': (
              at(week),
              [(0, at(week, 1)), (200, at(week))],
            ),
            'a page into a shorter month': (
              at(month),
              [(0, at(month, 1)), (120, at(day))],
            ),
            'this month, partly ahead, to all of last month': (
              at(month),
              [(0, at(month, 1))],
            ),
            'from no traffic to traffic and back': (
              empty(day),
              [(0, at(day)), (140, empty(day)), (300, at(week))],
            ),
          };
          for (final MapEntry(key: name, value: (start, events))
              in runs.entries) {
            await _play(tester, name, start, events, width: width);
          }
        });
      },
    );
  }

  sweep('Thursday afternoon', _thursday, 310, frames: [1, 7, 14, 21, 28]);
  sweep('Monday 00:15', _mondayEarly, 600, frames: [2, 9, 17, 26]);
  for (final (moment, now, width) in layouts) {
    sweep(
      moment,
      now,
      width,
      frames: [for (var frame = 1; frame <= 28; frame++) frame],
      tag: 'slow',
    );
  }

  test('overlapping bars give way all at once, not pair by pair', () {
    final apart = usageBarsApart([(0, 10, 1), (6, 11, 1), (4, 12, 1)]);
    for (final (i, (left, right)) in apart.indexed) {
      for (final (otherLeft, otherRight) in apart.skip(i + 1)) {
        expect(
          math.min(right, otherRight) - math.max(left, otherLeft),
          lessThanOrEqualTo(1e-9),
          reason: '$apart',
        );
      }
    }
  });

  testWidgets('a group cut apart by a second switch shows no lasting seam', (
    tester,
  ) async {
    await withClock(Clock.fixed(_mondayEarly), () async {
      final week = _range(UsagePeriod.week, _mondayEarly);
      final month = _range(UsagePeriod.month, _mondayEarly);
      await _play(
        tester,
        'yesterday to this week, then this month',
        _Chart(
          range: _range(UsagePeriod.day, _mondayEarly, 1),
          bars: [
            for (var hour = 0; hour < 24; hour++)
              UsageSum(proxyDown: hour < 3 ? [100, 25, 100][hour] : 60),
          ],
        ),
        [
          (0, _Chart(range: week, bars: _traffic(week, _mondayEarly))),
          (160, _Chart(range: month, bars: _traffic(month, _mondayEarly))),
        ],
      );
    });
  });

  testWidgets('a bar fading in and cut by a second switch shows no lasting '
      'seam', (tester) async {
    final now = DateTime(2024, 3, 14, 0, 15);
    await withClock(Clock.fixed(now), () async {
      final today = _range(UsagePeriod.day, now);
      final week = _range(UsagePeriod.week, now);
      final month = _range(UsagePeriod.month, now);
      await _play(
        tester,
        'today to this week, then this month as Tuesday fades in',
        _Chart(range: today, bars: _traffic(today, now)),
        [
          (
            0,
            _Chart(
              range: week,
              bars: [
                for (var day = 0; day < 7; day++)
                  day == 1
                      ? const UsageSum(directDown: 9000)
                      : day == 3
                      ? const UsageSum(proxyDown: 3000)
                      : const UsageSum(),
              ],
            ),
          ),
          (253, _Chart(range: month, bars: _traffic(month, now))),
        ],
      );
    });
  });

  testWidgets('bars meeting as they fade show no lasting seam or flicker', (
    tester,
  ) async {
    await withClock(Clock.fixed(_mondayEarly), () async {
      const mixed = UsageSum(proxyDown: 3000, directDown: 2000);
      final week = _range(UsagePeriod.week, _mondayEarly);
      await _play(
        tester,
        'today to yesterday, then this week',
        _Chart(
          range: _range(UsagePeriod.day, _mondayEarly),
          bars: [
            for (var hour = 0; hour < 24; hour++)
              hour == 0 ? mixed : const UsageSum(),
          ],
        ),
        [
          (
            0,
            _Chart(
              range: _range(UsagePeriod.day, _mondayEarly, 1),
              bars: List.filled(24, mixed),
            ),
          ),
          (48, _Chart(range: week, bars: _traffic(week, _mondayEarly))),
        ],
      );
    });
  });

  testWidgets('bars joined as they merge or split show no seam at any '
      'pixel ratio', (tester) async {
    await withClock(Clock.fixed(_thursday), () async {
      final yesterday = _Chart(
        range: _range(UsagePeriod.day, _thursday, 1),
        bars: _proxied([
          for (var hour = 0; hour < 24; hour++) 900 + 37 * (hour % 5),
        ]),
      );
      final week = _Chart(
        range: _range(UsagePeriod.week, _thursday),
        bars: _proxied(List.filled(7, 5000)),
      );
      addTearDown(tester.view.reset);
      final logical = tester.view.physicalSize / tester.view.devicePixelRatio;
      for (final ratio in [1.5, _ratio, 2.75, 3.0]) {
        tester.view
          ..devicePixelRatio = ratio
          ..physicalSize = logical * ratio;
        for (final (name, from, to) in [
          ('merge', yesterday, week),
          ('split', week, yesterday),
        ]) {
          await tester.pumpWidget(const SizedBox());
          await _pump(tester, from);
          await _pump(tester, to);
          final watch = _Watch(ratio);
          for (var ms = 16; tester.hasRunningAnimations; ms += 16) {
            await tester.pump(_coarse);
            watch.add(
              await _composite(tester, ratio),
              _shown(tester),
              '$name at $ratio at $ms ms',
            );
          }
        }
      }
      tester.view.reset();
    });
  });

  testWidgets('a refresh landing in a switch carries on and settles', (
    tester,
  ) async {
    await withClock(Clock.fixed(_thursday), () async {
      for (final period in periods) {
        for (var frame = 2; frame <= 26; frame += 4) {
          await _play(
            tester,
            'refresh of ${period.name} at frame $frame',
            _period(UsagePeriod.week, _thursday),
            [
              if (period != UsagePeriod.week)
                (0, _period(period, _thursday))
              else
                (0, _period(period, _thursday, offset: 1)),
              (16 * frame, _period(period, _thursday, seed: 7)),
            ],
          );
        }
      }
    });
  });

  testWidgets('a merge holds the old heights and scale while the bars '
      'gather, then each height moves toward the new one', (tester) async {
    await withClock(Clock.fixed(_thursday), () async {
      final day = _range(UsagePeriod.day, _thursday);
      // Tall, flat and tall hours under one week bar: the flat one must not
      // rise and fall back.
      final spikes = [
        for (var i = 0; i < 24; i++)
          UsageSum(proxyDown: i > 15 ? 0 : (i % 3 == 1 ? 3 : 100)),
      ];
      await _pump(tester, _Chart(range: day, bars: spikes));
      final start = _shown(tester);
      final peak = _peak(tester);
      await _pump(tester, _period(UsagePeriod.week, _thursday));
      final heights = {for (final bar in start) bar.height};
      final phases = <List<double>>[];
      for (var ms = 16; ms <= 400; ms += 16) {
        await tester.pump(_coarse);
        final now = _shown(tester);
        if (ms <= 160) {
          expect(_peak(tester), peak, reason: 'at $ms ms');
          for (final bar in now) {
            expect(heights, contains(bar.height), reason: 'at $ms ms');
          }
        }
        if (ms == 160 || ms == 288 || ms == 400) {
          phases.add([for (final bar in now) bar.height]);
        }
      }
      final [gathered, midway, late] = phases;
      for (var i = 0; i < gathered.length; i++) {
        expect(
          (midway[i] - gathered[i]) * (late[i] - midway[i]),
          greaterThanOrEqualTo(-0.25),
          reason: 'bar $i turns back: ${gathered[i]}, ${midway[i]}, ${late[i]}',
        );
      }
      await tester.pump(_pace);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  testWidgets('a split keeps the new heights and scale once they are reached '
      'and the gaps open', (tester) async {
    await withClock(Clock.fixed(_thursday), () async {
      final split = _period(UsagePeriod.month, _thursday);
      final settled = await _fresh(tester, split);
      final peak = _peak(tester);
      final heights = {
        for (final bar in _shown(tester))
          if (bar.opacity > 0) bar.height,
      };
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, _period(UsagePeriod.week, _thursday));
      await _pump(tester, split);
      await tester.pump(const Duration(milliseconds: 290));
      for (var ms = 290; ms < 450; ms += 16) {
        expect(_peak(tester), peak, reason: 'at $ms ms');
        for (final bar in _shown(tester).where(_visible)) {
          expect(
            heights.any((height) => (height - bar.height).abs() < 1e-3),
            isTrue,
            reason: '${bar.height} at $ms ms',
          );
        }
        await tester.pump(_coarse);
      }
      await tester.pump(_pace);
      _expectSamePixels(
        await _render(tester),
        settled,
        'settled split',
        tolerance: 2,
      );
    });
  });

  testWidgets('the scale holds while bars gather and moves on after', (
    tester,
  ) async {
    await withClock(Clock.fixed(_thursday), () async {
      final week = _range(UsagePeriod.week, _thursday);
      final day = _range(UsagePeriod.day, _thursday);
      await _pump(
        tester,
        _Chart(range: day, bars: _proxied([for (var i = 0; i < 24; i++) 0])),
      );
      expect(_peak(tester), dashboardTraffic(0));
      await _pump(
        tester,
        _Chart(range: week, bars: _proxied([4000, 2000, 0, 1000, 0, 0, 0])),
      );
      for (var ms = 16; ms <= 144; ms += 16) {
        await tester.pump(_coarse);
        expect(_peak(tester), dashboardTraffic(0), reason: 'at $ms ms');
      }
      await tester.pump(const Duration(milliseconds: 144));
      expect(
        _peak(tester),
        isNot(anyOf(dashboardTraffic(0), dashboardTraffic(4000))),
        reason: 'at 288 ms',
      );
      await tester.pump(_pace);
      expect(_peak(tester), dashboardTraffic(4000));
    });
  });

  testWidgets('an empty slot that has arrived keeps a base in the track '
      'colour and one still ahead draws nothing', (tester) async {
    await withClock(Clock.fixed(_thursday), () async {
      await _pump(
        tester,
        _Chart(
          range: _range(UsagePeriod.week, _thursday),
          bars: _proxied([0, 4, 0, 4, 0, 0, 0]),
        ),
      );
      final track = DashboardColors.of(tester.element(_painted)).track;
      final drawn = await _render(tester);
      final centres = [for (var i = 0; i < 7; i++) 15 / 7 + i * 324 / 7 + 14];
      for (final slot in [0, 2]) {
        _expectPixel(drawn, centres[slot], 98.5, track, 'base $slot');
        expect(drawn.alpha(centres[slot], 95.5), 0, reason: 'above $slot');
      }
      for (final slot in [4, 5, 6]) {
        expect(drawn.alpha(centres[slot], 99.5), 0, reason: 'ahead $slot');
      }
    });
  });

  testWidgets('reduced motion switches at once', (tester) async {
    await withClock(Clock.fixed(_thursday), () async {
      final week = _period(UsagePeriod.week, _thursday);
      final settled = await _fresh(tester, week);
      await tester.pumpWidget(const SizedBox());
      await _pump(
        tester,
        _Chart(
          range: _range(UsagePeriod.day, _thursday),
          bars: _traffic(_range(UsagePeriod.day, _thursday), _thursday),
          reduceMotion: true,
        ),
      );
      await _pump(
        tester,
        _Chart(range: week.range, bars: week.bars, reduceMotion: true),
      );
      _expectSamePixels(
        await _render(tester),
        settled,
        'reduced motion',
        tolerance: 2,
      );
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  testWidgets('reduced motion turned on midway ends the move at once', (
    tester,
  ) async {
    await withClock(Clock.fixed(_thursday), () async {
      final week = _period(UsagePeriod.week, _thursday);
      final settled = await _fresh(tester, week);
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, _period(UsagePeriod.day, _thursday));
      await _pump(tester, week);
      await tester.pump(const Duration(milliseconds: 100));
      await _pump(
        tester,
        _Chart(range: week.range, bars: week.bars, reduceMotion: true),
      );
      _expectSamePixels(
        await _render(tester),
        settled,
        'reduced motion midway',
      );
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  testWidgets('a new width midway ends the move at that width', (tester) async {
    await withClock(Clock.fixed(_thursday), () async {
      final narrow = _period(UsagePeriod.week, _thursday, width: 250);
      final settled = await _fresh(tester, narrow);
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, _period(UsagePeriod.day, _thursday));
      await _pump(tester, _period(UsagePeriod.week, _thursday));
      await tester.pump(const Duration(milliseconds: 100));
      await _pump(tester, narrow);
      _expectSamePixels(
        await _render(tester),
        settled,
        'new width',
        tolerance: 2,
      );
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  testWidgets('each tick repaints the chart and moves the peak', (
    tester,
  ) async {
    await withClock(Clock.fixed(_thursday), () async {
      await _pump(tester, _period(UsagePeriod.day, _thursday));
      await _pump(tester, _period(UsagePeriod.week, _thursday, seed: 3));
      final boundary = tester.renderObject(_painted).parent!;
      var picture = boundary.debugLayer!.firstChild;
      final peaks = <String>{};
      for (var frame = 0; frame < 27; frame++) {
        await tester.pump(_coarse);
        final next = boundary.debugLayer!.firstChild;
        expect(identical(next, picture), isFalse, reason: 'frame $frame');
        picture = next;
        peaks.add(_peak(tester));
      }
      expect(peaks.length, greaterThan(5));
    });
  });

  testWidgets('a merge dims no bar until the bars it picks from are its own', (
    tester,
  ) async {
    await withClock(Clock.fixed(_thursday), () async {
      final week = _range(UsagePeriod.week, _thursday);
      final last = _range(UsagePeriod.week, _thursday, 1);
      await _pump(
        tester,
        _Chart(range: week, bars: _proxied([1, 2, 3, 4, 0, 0, 0]), selected: 1),
      );
      await _pump(
        tester,
        _Chart(
          range: _range(UsagePeriod.month, _thursday),
          bars: _proxied([for (var day = 1; day <= 31; day++) day % 4 + 1]),
          selected: 1,
        ),
      );
      await tester.pump(const Duration(milliseconds: 380));
      final whole = [
        for (final bar in _shown(tester))
          if (bar.opacity > 0.999 && bar.right - bar.left > 2)
            (bar.left + bar.right) / 2,
      ];
      final merging = await _render(tester);
      expect(whole, isNotEmpty);
      for (final x in whole) {
        expect(merging.alpha(x, 99.5), greaterThan(0.99), reason: 'bar at $x');
      }
      await _pump(
        tester,
        _Chart(range: last, bars: _proxied([4, 4, 4, 4, 4, 4, 4]), selected: 1),
      );
      await tester.pump(_pace * 2);
      final settled = await _render(tester);
      expect(
        [
          for (var i = 0; i < 7; i++)
            (settled.alpha(15 / 7 + i * 324 / 7 + 14, 99.5) * 100).round(),
        ],
        [35, 100, 35, 35, 35, 35, 35],
      );
    });
  });

  testWidgets('each bar is picked by a tap on its slot and named in full', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final bars = _proxied([1024, 0, 2048, 1024, 1024, 1024, 1024]);
    final picked = <int?>[];
    await _pump(
      tester,
      _Chart(
        range: _range(UsagePeriod.week, _thursday),
        bars: bars,
        selected: 2,
        onSelect: picked.add,
      ),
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

  testWidgets('settled bars keep their shape, split and colours', (
    tester,
  ) async {
    await withClock(Clock.fixed(_thursday), () async {
      await _pump(
        tester,
        _Chart(
          range: _range(UsagePeriod.week, _thursday),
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

      final lefts = [15 / 7, 339 / 7, 663 / 7, 987 / 7];
      final expected = await _render(tester, (canvas, size) {
        final paint = Paint();
        for (final (i, (height, lower)) in [
          (100.0, 50.0),
          (3.0, 0.0),
          (50.0, 2.0),
          (25.0, 25.0),
        ].indexed) {
          final (left, right) = (lefts[i], lefts[i] + 28);
          final rect = Rect.fromLTRB(left, 100 - height, right, 100);
          final shape = usageBarShape(rect);
          final alpha = i == 0 ? 1.0 : _dim;
          if (lower == 0 || lower == height) {
            paint.color = (lower == 0 ? direct : proxy).withValues(
              alpha: alpha,
            );
            canvas.drawRSuperellipse(shape, paint);
            continue;
          }
          final split = 100 - lower;
          canvas
            ..save()
            ..clipRSuperellipse(shape)
            ..drawRect(
              Rect.fromLTRB(left, rect.top, right, split),
              paint..color = direct.withValues(alpha: alpha),
            )
            ..drawRect(
              Rect.fromLTRB(left, split, right, 100),
              paint..color = proxy.withValues(alpha: alpha),
            )
            ..restore();
        }
      });
      _expectSamePixels(
        await _render(tester),
        expected,
        'settled',
        tolerance: 0,
      );
    });
  });

  testWidgets('a settled bar with a sliver of direct traffic draws both '
      'shares', (tester) async {
    await withClock(Clock.fixed(_mondayEarly), () async {
      await _pump(
        tester,
        _Chart(
          range: _range(UsagePeriod.week, _mondayEarly),
          bars: [
            const UsageSum(proxyDown: 999999999, directDown: 1),
            for (var day = 1; day < 7; day++) const UsageSum(),
          ],
        ),
      );
      await tester.pump(_pace * 2);
      final context = tester.element(_painted);
      final proxy = context.colorScheme.primary;
      final direct = DashboardColors.of(context).series2;
      final thin = await _render(tester, (canvas, size) {
        const left = 15 / 7;
        const rect = Rect.fromLTRB(left, 0, left + 28, 100);
        const split = 100 - 100 * 999999999 / 1000000000;
        canvas
          ..save()
          ..clipRSuperellipse(usageBarShape(rect))
          ..drawRect(
            const Rect.fromLTRB(left, 0, left + 28, split),
            Paint()..color = direct,
          )
          ..drawRect(
            const Rect.fromLTRB(left, split, left + 28, 100),
            Paint()..color = proxy,
          )
          ..restore();
      });
      _expectSamePixels(
        await _render(tester),
        thin,
        'a thin direct share',
        tolerance: 0,
      );
    });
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
