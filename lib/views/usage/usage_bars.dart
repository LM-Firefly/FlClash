import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show lerpDouble;

import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/usage_period.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import 'usage_summary.dart';

const usageMorphDuration = Duration(milliseconds: 400);
const usageMorphCurve = Curves.easeOutCubic;

/// Every bar of a chart as drawn: its edges in pixels and its bytes.
final class _BarsFrame {
  factory _BarsFrame.laidOut(
    List<UsageSum> bars, {
    required double width,
    required double spacing,
    required double maxWidth,
  }) {
    final count = bars.length;
    final peak = bars.fold(0, (value, bar) => math.max(value, bar.total));
    final frame = _BarsFrame._sized(count, peak.toDouble());
    final slot = (width - spacing * (count - 1)) / count;
    final barWidth = math.min(maxWidth, math.max(0.0, slot));
    for (var index = 0; index < count; index++) {
      final bar = bars[index];
      final start = index * (slot + spacing) + (slot - barWidth) / 2;
      frame.left[index] = start;
      frame.right[index] = start + barWidth;
      frame.proxy[index] = bar.proxy.toDouble();
      frame.direct[index] = bar.direct.toDouble();
    }
    return frame;
  }

  _BarsFrame._sized(int count, this.peak)
    : left = Float64List(count),
      right = Float64List(count),
      proxy = Float64List(count),
      direct = Float64List(count);

  final Float64List left;
  final Float64List right;
  final Float64List proxy;
  final Float64List direct;
  final double peak;

  int get length => left.length;

  _BarsFrame _copiedOnto(int count) {
    final frame = _BarsFrame._sized(count, peak);
    for (var index = 0; index < count; index++) {
      // The bar holding its middle in time is the one it overlaps most.
      final owner = (2 * index + 1) * length ~/ (2 * count);
      frame.left[index] = left[owner];
      frame.right[index] = right[owner];
      frame.proxy[index] = proxy[owner];
      frame.direct[index] = direct[owner];
    }
    return frame;
  }
}

final class _Transition {
  _Transition._(this.from, this.to, this.end)
    : _scaleFrom = from.peak > 0 ? from.peak : to.peak,
      _scaleTo = to.peak > 0 ? to.peak : from.peak;

  _Transition.settled(_BarsFrame frame) : this._(frame, frame, frame);

  factory _Transition.between(_BarsFrame shown, _BarsFrame next) =>
      next.length >= shown.length
      ? _Transition._(shown._copiedOnto(next.length), next, next)
      : _Transition._(shown, next._copiedOnto(shown.length), next);

  final _BarsFrame from;
  final _BarsFrame to;
  final _BarsFrame end;

  // An empty chart has no scale of its own: bars rising from or falling to
  // it keep the other one's, so they grow and shrink rather than jump.
  final double _scaleFrom;
  final double _scaleTo;

  double scaleAt(double t) =>
      t >= 1 ? end.peak : lerpDouble(_scaleFrom, _scaleTo, t)!;

  _BarsFrame sampleAt(double t) {
    if (t >= 1) {
      return end;
    }
    final frame = _BarsFrame._sized(to.length, scaleAt(t));
    for (var index = 0; index < to.length; index++) {
      frame.left[index] = lerpDouble(from.left[index], to.left[index], t)!;
      frame.right[index] = lerpDouble(from.right[index], to.right[index], t)!;
      frame.proxy[index] = lerpDouble(from.proxy[index], to.proxy[index], t)!;
      frame.direct[index] = lerpDouble(
        from.direct[index],
        to.direct[index],
        t,
      )!;
    }
    return frame;
  }
}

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
  late final _controller = AnimationController(
    vsync: this,
    duration: usageMorphDuration,
    value: 1,
  );
  late final _progress = CurvedAnimation(
    parent: _controller,
    curve: usageMorphCurve,
  );
  _Transition? _transition;
  double? _width;
  UsageRange? _range;
  List<UsageSum>? _bars;
  bool? _wide;

  _BarsFrame _laidOut(double width) => _BarsFrame.laidOut(
    widget.bars,
    width: width,
    spacing: UsageBars.spacingOf(widget.range, wide: widget.wide),
    maxWidth: widget.wide ? 44 : 28,
  );

  void _settle(_BarsFrame frame) {
    _transition = _Transition.settled(frame);
    if (_controller.value != 1) {
      _controller.value = 1;
    }
  }

  void _commit(double width, {required bool reduceMotion}) {
    final transition = _transition;
    final relaid = width != _width || widget.wide != _wide;
    final changed = widget.range != _range || !listEquals(widget.bars, _bars);
    _width = width;
    _wide = widget.wide;
    _range = widget.range;
    _bars = widget.bars;
    if (transition == null || relaid || reduceMotion) {
      if (transition == null || relaid || changed || _controller.isAnimating) {
        _settle(_laidOut(width));
      }
      return;
    }
    if (!changed) {
      return;
    }
    final next = _laidOut(width);
    final shown = transition.sampleAt(_progress.value);
    if (shown.length == 0 || next.length == 0) {
      _settle(next);
      return;
    }
    _transition = _Transition.between(shown, next);
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _progress.dispose();
    _controller.dispose();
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
    return SizedBox(
      height: labelHeight + widget.height,
      child: WidthBuilder(
        builder: (context, width) {
          _commit(width, reduceMotion: context.disableAnimations);
          final transition = _transition!;
          final onSelect = widget.onSelect;
          final bars = SizedBox(
            height: widget.height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _BarsPainter(
                      transition: transition,
                      progress: _progress,
                      selected: widget.selected,
                      proxy: context.colorScheme.primary,
                      direct: DashboardColors.of(context).series2,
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
                    listenable: _progress,
                    builder: (context, _) => Text(
                      dashboardTraffic(
                        transition.scaleAt(_progress.value).round(),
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

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.transition,
    required this.progress,
    required this.selected,
    required this.proxy,
    required this.direct,
  }) : super(repaint: progress);

  static const _dimmed = 0.35;

  final _Transition transition;
  final Animation<double> progress;
  final int? selected;
  final Color proxy;
  final Color direct;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final peak = transition.scaleAt(t);
    if (peak <= 0) {
      return;
    }
    final settled = t >= 1;
    final from = settled ? transition.end : transition.from;
    final to = settled ? transition.end : transition.to;
    final selected = to.length == transition.end.length ? this.selected : null;
    for (var index = 0; index < to.length; index++) {
      final proxyBytes = lerpDouble(from.proxy[index], to.proxy[index], t)!;
      final directBytes = lerpDouble(from.direct[index], to.direct[index], t)!;
      final total = proxyBytes + directBytes;
      final left = lerpDouble(from.left[index], to.left[index], t)!;
      final right = lerpDouble(from.right[index], to.right[index], t)!;
      if (total <= 0 || right <= left || _repeats(from, index, t)) {
        continue;
      }
      final height = math.max(3.0, size.height * total / peak);
      final lower = proxyBytes == 0
          ? 0.0
          : math.min(height, math.max(2.0, height * proxyBytes / total));
      final rect = Rect.fromLTRB(
        left,
        size.height - height,
        right,
        size.height,
      );
      final shape = usageBarShape(rect);
      final alpha = selected == null || selected == index ? 1.0 : _dimmed;
      final proxyColor = proxy.withValues(alpha: alpha);
      final directColor = direct.withValues(alpha: alpha);
      if (lower == 0 || lower == height) {
        _paint.color = lower == 0 ? directColor : proxyColor;
        canvas.drawRSuperellipse(shape, _paint);
        continue;
      }
      final split = size.height - lower;
      canvas
        ..save()
        ..clipRSuperellipse(shape)
        ..drawRect(
          Rect.fromLTRB(left, rect.top, right, split),
          _paint..color = directColor,
        )
        ..drawRect(
          Rect.fromLTRB(left, split, right, size.height),
          _paint..color = proxyColor,
        )
        ..restore();
    }
  }

  // Copies stacked on one bar draw once, or their edges would darken.
  static bool _repeats(_BarsFrame from, int index, double t) =>
      t == 0 &&
      index > 0 &&
      from.left[index] == from.left[index - 1] &&
      from.right[index] == from.right[index - 1];

  @override
  bool shouldRepaint(_BarsPainter oldDelegate) =>
      !identical(oldDelegate.transition, transition) ||
      oldDelegate.progress != progress ||
      oldDelegate.selected != selected ||
      oldDelegate.proxy != proxy ||
      oldDelegate.direct != direct;
}
