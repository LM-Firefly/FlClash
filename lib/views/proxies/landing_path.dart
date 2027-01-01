import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart' show clock;
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/landing.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/widgets.dart';

part 'landing_road.dart';

const _speed = 0.2;
const _frame = Duration(milliseconds: 34);
const _pause = Duration(milliseconds: 1400);
const _flowsFor = Duration(minutes: 1);
const _probeMs = 900;

/// A light runs from this device to the site along one line, which parts round
/// each hop's ring and meets again under it.
class LandingPath extends StatefulWidget {
  const LandingPath({
    super.key,
    required this.hops,
    required this.delays,
    required this.pending,
    required this.isRunning,
  });

  static const textStart = 64.0;

  final List<PathHop> hops;

  /// Of the path up to each hop.
  final List<int?> delays;

  /// Whether each of [delays] is being tested.
  final List<bool> pending;
  final bool isRunning;

  @override
  State<LandingPath> createState() => _LandingPathState();
}

class _LandingPathState extends State<LandingPath>
    with
        WidgetsBindingObserver,
        TickerProviderStateMixin,
        ActivePollingMixin<LandingPath> {
  /// How far along the road is joined.
  late final _head = AnimationController.unbounded(vsync: this)
    ..addStatusListener(_handleJoined);
  late final _finish = AnimationController(vsync: this)
    ..addStatusListener(_handleFinished);

  /// Where the light is that runs along the joined road, or that waits for the
  /// answer of a hop.
  final _light = ValueNotifier<double?>(null);
  var _flowsSince = clock.now();
  var _isFlowing = false;
  var _isOpening = true;
  var _isStill = false;
  _Road? _laid;

  /// The hops that a test has lit, all of them where none runs.
  var _lit = 0;
  var _shown = <({int? delay, int? before})>[];

  _Road get _road => _laid!;

  bool get _isTesting => _isTestingOf(widget);

  static bool _isTestingOf(LandingPath path) =>
      path.isRunning &&
      path.pending.contains(true) &&
      path.hops.every((hop) => hop.fault == null);

  /// The stop the road is cut before, or -1.
  int get _cut {
    final hop = widget.hops.indexWhere((hop) => hop.fault != null);
    return hop == -1 ? -1 : hop + 1;
  }

  double get _goal => _cut == -1 ? _road.length : _road.cutAt(_cut);

  @override
  bool get canPoll => super.canPoll && !_isStill && (_isTesting || _isFlowing);

  @override
  Duration get pollInterval =>
      _isFlowing && _light.value == null ? _pause : _frame;

  @override
  Future<void> poll(PollGuard isCurrent) async {
    final at = _light.value;
    if (_isTesting) {
      final (from, to) = _road.wait(_lit);
      final step = (to + _probeTail - from) * _frame.inMilliseconds / _probeMs;
      _light.value = at == null || at > to + _probeTail ? from : at + step;
      return;
    }
    final next = at == null ? 0.0 : at + _speed * _frame.inMilliseconds;
    _light.value = next > _road.length + 2 * _tail ? null : next;
    if (clock.now().difference(_flowsSince) + pollInterval > _flowsFor) {
      _halt();
    }
  }

  void _handleJoined(AnimationStatus status) {
    if (status.isCompleted && !_isTesting && _head.value == _goal) {
      _finish.duration = Duration(milliseconds: _cut == -1 ? 460 : 380);
      unawaited(_finish.forward(from: 0));
    }
  }

  void _handleFinished(AnimationStatus status) {
    if (status.isCompleted && _cut == -1 && widget.isRunning && !_isTesting) {
      _flowsSince = clock.now();
      _isFlowing = true;
      restartPolling();
    }
  }

  void _halt() {
    _isFlowing = false;
    _light.value = null;
    stopPolling();
  }

  void _joinTo(double end, int milliseconds, {Curve curve = Curves.easeOut}) {
    if (_isStill) {
      _head.value = end;
      return;
    }
    unawaited(
      _head.animateTo(
        end,
        duration: Duration(milliseconds: milliseconds),
        curve: curve,
      ),
    );
  }

  void _open() {
    _halt();
    _isOpening = !_isTesting;
    _lit = widget.hops.length;
    if (_isTesting) {
      _test(isNew: true);
    } else if (_isStill || !widget.isRunning) {
      _head.value = widget.isRunning ? _goal : 0;
      _finish.value = 1;
    } else {
      _finish.value = 0;
      _head.value = 0;
      const wait = 160;
      final joining = 620 + 130 * widget.hops.length;
      _joinTo(
        _goal,
        wait + joining,
        curve: Interval(
          wait / (wait + joining),
          1,
          curve: const Cubic(0.35, 0.2, 0.65, 0.8),
        ),
      );
    }
  }

  void _test({required bool isNew}) {
    final lit = _isTesting ? widget.pending.indexOf(true) : widget.hops.length;
    if (!isNew && lit == _lit) {
      return;
    }
    _halt();
    _isOpening = false;
    _lit = lit;
    if (isNew) {
      _finish.value = _isStill ? 1 : 0;
      _head.value = _road.stops[lit].to;
    } else if (_isTesting) {
      _joinTo(_road.stops[lit].to, 220);
    } else {
      _joinTo(_goal, 480);
    }
    restartPolling();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isStill = MediaQuery.disableAnimationsOf(context);
    final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
    final laid = _Road(widget.hops.length, scale);
    if (_laid != laid || _isStill != isStill) {
      _laid = laid;
      _isStill = isStill;
      _open();
      _readDelays();
    }
  }

  @override
  void didUpdateWidget(LandingPath oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isRunning != widget.isRunning ||
        !listEquals(oldWidget.hops, widget.hops)) {
      _laid = _Road(widget.hops.length, _road.scale);
      _shown = const [];
      _open();
    } else {
      final wasTesting = _isTestingOf(oldWidget);
      if (wasTesting || _isTesting) {
        _test(isNew: !wasTesting);
      }
    }
    _readDelays();
  }

  @override
  void dispose() {
    _head.dispose();
    _finish.dispose();
    _light.dispose();
    super.dispose();
  }

  /// A hop keeps its last answer until the light of a test gets to it.
  void _readDelays() {
    final delays = widget.delays;
    _shown = [
      for (final (index, delay) in delays.indexed)
        index < _lit || index >= _shown.length
            ? (delay: delay, before: index == 0 ? 0 : delays[index - 1])
            : _shown[index],
    ];
  }

  /// Of the whole path, which has not answered where any hop timed out.
  int get _whole => _shown.any((it) => (it.delay ?? 0) < 0)
      ? delayTimedOutValue
      : _shown.lastOrNull?.delay ?? 0;

  /// Past the first a hop shows what it adds.
  String? _delayOf(int index) {
    final (:delay, :before) = _shown[index];
    if (delay == null || delay == 0) {
      return null;
    }
    if (delay < 0) {
      return delayFailureText(delay, context.appLocalizations);
    }
    if (index == 0) {
      return '$delay ms';
    }
    return before == null || before <= 0
        ? null
        : '${delay < before ? '−' : '+'}${(delay - before).abs()} ms';
  }

  String _captionOf(PathHop hop) {
    final l = context.appLocalizations;
    return hop.fault?.textOf(hop.name, l) ??
        '${hop.isExit ? l.landing : l.landingVia} ${hop.type}';
  }

  Widget _buildStop(
    _RoadLook look,
    int index,
    Widget Function(Color color) mark,
    Widget text,
  ) => SizedBox(
    height: _road.stops[index].height,
    child: AnimatedBuilder(
      animation: Listenable.merge([_head, if (index == look.cut) _finish]),
      builder: (_, child) {
        final lit = look.litOf(index, _head.value, _finish.value);
        final isNext = look.isRunning && (look.cut == -1 || index <= look.cut);
        final seen = index == look.cut
            ? lit
            : (_head.value - _road.stops[index].from + 6) / 40;
        return Row(
          children: [
            SizedBox(
              width: 2 * _railX,
              child: Center(
                child: Transform.translate(
                  offset: Offset(look.shakeOf(index, _finish.value), 0),
                  child: Transform.scale(
                    scale: look.growthOf(index, _head.value),
                    child: mark(look.markOf(index, lit)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: LandingPath.textStart - 2 * _railX),
            Expanded(
              child: Opacity(
                opacity: _isOpening && isNext ? 0.45 + 0.55 * _unit(seen) : 1,
                child: child,
              ),
            ),
          ],
        );
      },
      child: text,
    ),
  );

  Widget _buildEnd(_RoadLook look, int index, Glyph glyph, String label) {
    final colorScheme = look.colors;
    final whole = _whole;
    final faded = _isTesting ? 0.38 : 1.0;
    return _buildStop(
      look,
      index,
      (color) => GlyphIcon(glyph, size: 20, color: color),
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
          if (index > 0 && whole > 0 && _cut == -1)
            Text.rich(
              TextSpan(
                text: '${context.appLocalizations.landingWholePath} ',
                children: [
                  TextSpan(
                    text: '$whole ms',
                    style: TextStyle(
                      color: colorScheme
                          .delayColor(whole)
                          ?.withValues(alpha: faded),
                    ),
                  ),
                ],
              ),
              style: context.listCaptionStyle.toTabular.copyWith(
                color: colorScheme.onSurfaceVariant.withValues(alpha: faded),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHop(_RoadLook look, int index, PathHop hop) {
    final colorScheme = look.colors;
    final error = hop.fault == null ? null : colorScheme.error;
    final title = AppTextStyle.headline.of(context);
    final caption = AppTextStyle.footnote
        .of(context)
        .copyWith(color: error ?? colorScheme.onSurfaceVariant);
    final hasFailed = (_shown[index - 1].delay ?? 0) < 0;
    return _buildStop(
      look,
      index,
      (color) => hop.fault != null || hop.isExit
          ? GlyphIcon(
              hop.fault == null ? AppGlyphs.send : AppGlyphs.warning,
              size: 20,
              fill: 1,
              color: color,
            )
          : Text(
              hop.name.characters.first,
              style: title.copyWith(color: color),
            ),
      Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EmojiText(
            hop.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: title.copyWith(color: error ?? colorScheme.onSurface),
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Text(
                  _captionOf(hop),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: caption,
                ),
              ),
              if (_delayOf(index - 1) case final delay?)
                Text(
                  delay,
                  style: caption.toTabular.copyWith(
                    color: (hasFailed ? colorScheme.error : caption.color)
                        ?.withValues(alpha: index <= _lit ? 1 : 0.38),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final hops = widget.hops;
    final look = _RoadLook(
      road: _road,
      cut: _cut,
      exit: hops.indexWhere((hop) => hop.isExit) + 1,
      waiting: _isTesting ? _lit : -1,
      isRunning: widget.isRunning,
      isOpening: _isOpening,
      isReached: _whole >= 0,
      colors: colorScheme,
      disc: LiquidGlassScope.of(context)
          ? glassFillOf(colorScheme)
          : context.raisedSurfaceLevel.colorOf(colorScheme),
    );
    return Semantics(
      container: true,
      label: [
        l.tailnetThisDevice,
        for (final (index, hop) in hops.indexed) ...[
          _captionOf(hop),
          hop.name,
          ?_delayOf(index),
        ],
        l.landingSite,
      ].join(', '),
      excludeSemantics: true,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _RoadPainter(look, _head, _finish, _light),
              ),
            ),
          ),
          Column(
            children: [
              _buildEnd(
                look,
                0,
                context.isMobileView ? AppGlyphs.phone : AppGlyphs.computer,
                l.tailnetThisDevice,
              ),
              for (final (index, hop) in hops.indexed)
                _buildHop(look, index + 1, hop),
              _buildEnd(
                look,
                hops.length + 1,
                AppGlyphs.proxies,
                l.landingSite,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
