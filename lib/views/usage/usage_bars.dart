import 'dart:math' as math;
import 'dart:typed_data';

import 'package:clock/clock.dart' show clock;
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/usage_period.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/widgets.dart';

import 'usage_summary.dart';

part 'usage_bars_contour.dart';
part 'usage_bars_motion.dart';

const usageMorphDuration = Duration(milliseconds: 400);
const usageMorphCurve = Curves.easeOutCubic;

class UsageBars extends StatefulWidget {
  const UsageBars({
    super.key,
    required this.range,
    required this.bars,
    required this.selected,
    required this.height,
    this.onSelect,
    this.wide = false,
    this.peakLabel,
    this.peakLabelHeight = 0,
  });

  final UsageRange range;
  final List<UsageSum> bars;
  final int? selected;
  final double height;
  final ValueChanged<int?>? onSelect;
  final bool wide;

  final Widget Function(BuildContext context, Widget peak)? peakLabel;
  final double peakLabelHeight;

  static double spacingOf(UsageRange range, {required bool wide}) =>
      switch ((range.period, wide)) {
        (UsagePeriod.week, false) => 14,
        (UsagePeriod.week, true) => 28,
        (_, false) => 3,
        (_, true) => 6,
      };

  @override
  State<UsageBars> createState() => _UsageBarsState();
}

class _UsageBarsState extends State<UsageBars>
    with SingleTickerProviderStateMixin {
  final _motion = _Motion();
  late final Ticker _ticker = createTicker(_tick);
  final _time = ValueNotifier<double>(0);
  final _scratch = _Scratch();
  double _origin = 0;
  double? _width;
  double? _height;
  UsageRange? _range;
  List<UsageSum>? _bars;
  bool? _wide;

  void _tick(Duration elapsed) {
    final t = _origin + elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (_motion.restingAt(t)) {
      _ticker.stop();
      _motion.settle(_motion.layout!);
    }
    _time.value = t;
  }

  _Layout _laidOut(double width) => _Layout(
    widget.range,
    widget.bars,
    width: width,
    chartHeight: widget.height,
    spacing: UsageBars.spacingOf(widget.range, wide: widget.wide),
    maxWidth: widget.wide ? 44 : 28,
    now: clock.now(),
  );

  void _commit(double width, {required bool reduceMotion}) {
    final relaid =
        width != _width || widget.height != _height || widget.wide != _wide;
    final changed = widget.range != _range || !listEquals(widget.bars, _bars);
    _width = width;
    _height = widget.height;
    _wide = widget.wide;
    _range = widget.range;
    _bars = widget.bars;
    if (relaid || reduceMotion && (changed || _ticker.isActive)) {
      _ticker.stop();
      _motion.settle(_laidOut(width));
    } else if (changed) {
      _motion.retarget(_laidOut(width), _time.value);
      if (!_ticker.isActive) {
        _origin = _time.value;
        _ticker.start();
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  Widget _targets(BuildContext context, ValueChanged<int?> onSelect) {
    final selected = widget.selected;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: UsageBars.spacingOf(widget.range, wide: widget.wide),
      children: [
        for (final (index, bar) in widget.bars.indexed)
          Expanded(
            child: Semantics(
              button: bar.total > 0,
              selected: index == selected,
              label:
                  '${usageBarName(context, widget.range, index)}, '
                  '${dashboardTraffic(bar.total)}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: bar.total == 0
                    ? null
                    : () => onSelect(index == selected ? null : index),
                child: const SizedBox.expand(),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final peakLabel = widget.peakLabel;
    final labelHeight = peakLabel == null ? 0.0 : widget.peakLabelHeight;
    final colors = DashboardColors.of(context);
    return SizedBox(
      height: labelHeight + widget.height,
      child: WidthBuilder(
        builder: (context, width) {
          _commit(width, reduceMotion: context.disableAnimations);
          final onSelect = widget.onSelect;
          final bars = SizedBox(
            height: widget.height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _BarsPainter(
                      motion: _motion,
                      revision: _motion.revision,
                      time: _time,
                      scratch: _scratch,
                      selected: widget.selected,
                      proxy: context.colorScheme.primary,
                      direct: colors.series2,
                      track: colors.track,
                    ),
                  ),
                ),
                if (onSelect != null) _targets(context, onSelect),
              ],
            ),
          );
          if (peakLabel == null) {
            return bars;
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: labelHeight,
                child: peakLabel(
                  context,
                  ListenableBuilder(
                    listenable: _time,
                    builder: (context, _) => Text(
                      dashboardTraffic(
                        math.max(0.0, _motion.scaleAt(_time.value)).round(),
                      ),
                    ),
                  ),
                ),
              ),
              bars,
            ],
          );
        },
      ),
    );
  }
}

typedef UsageBarShown = ({
  double left,
  double right,
  double height,
  double proxy,
  double active,
  double opacity,
});

/// [bars] as left, right and weight, after the give-way the chart applies.
@visibleForTesting
List<(double, double)> usageBarsApart(List<(double, double, double)> bars) {
  final bodies = [
    for (final (left, right, weight) in bars)
      _Body((start: 0, end: 0), _Look(left, right, weight, 0)),
  ];
  _apart(bodies);
  return [for (final body in bodies) (body.look.left, body.look.right)];
}

@visibleForTesting
List<UsageBarShown> usageBarsShown(CustomPainter painter) {
  final motion = (painter as _BarsPainter).motion..sample(painter.time.value);
  return [
    for (final body in motion.bodies)
      (
        left: body.look.left,
        right: body.look.right,
        height: body.look.height,
        proxy: body.look.proxy,
        active: body.look.active,
        opacity: body.look.opacity,
      ),
  ];
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.motion,
    required this.revision,
    required this.time,
    required this.scratch,
    required this.selected,
    required this.proxy,
    required this.direct,
    required this.track,
  }) : super(repaint: time);

  static const _dimmed = 0.35;

  final _Motion motion;
  final int revision;
  final ValueNotifier<double> time;
  final _Scratch scratch;
  final int? selected;
  final Color proxy;
  final Color direct;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    motion.sample(time.value);
    _paintBars(
      canvas,
      scratch,
      motion.bodies,
      size,
      picked: motion.settled || motion.direction == _Direction.same
          ? selected
          : null,
      proxy: proxy,
      direct: direct,
      track: track,
    );
  }

  @override
  bool shouldRepaint(_BarsPainter oldDelegate) =>
      oldDelegate.revision != revision ||
      oldDelegate.selected != selected ||
      oldDelegate.proxy != proxy ||
      oldDelegate.direct != direct ||
      oldDelegate.track != track;
}
