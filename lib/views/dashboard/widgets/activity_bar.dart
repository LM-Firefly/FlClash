import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'live_status.dart';
import 'live_status_builtin.dart';
import 'live_status_route.dart';
import 'run_live_status.dart';
import 'run_phase.dart';
import 'status_badge.dart';
import 'switch_kind.dart';

const _segment = 36.0;
const _inset = 4.0;

/// From the best to the worst.
enum _Look {
  good,
  idle,
  busy,
  warning,
  error;

  ({Color? fill, Color ink}) colorsOf(ColorScheme scheme) => switch (this) {
    good => (fill: scheme.successFill, ink: scheme.onSuccessFill),
    idle || busy => (fill: null, ink: scheme.onSurfaceVariant),
    warning => (fill: scheme.warningFill, ink: scheme.onWarningFill),
    error => (fill: scheme.errorFill, ink: scheme.onErrorFill),
  };
}

typedef _Part = ({
  Object key,
  LiveStatus? Function(WidgetRef ref) watch,
  String tooltip,
  _Look look,
  Widget glyph,
});

/// What runs now, on a desktop's dashboard: the Core, before it the system
/// proxy and the TUN while they are switched on, and first what passes.
/// Without [room] for them, one button stands for all.
class ActivityBar extends ConsumerWidget {
  const ActivityBar({super.key, required this.room});

  final double room;

  _Part? _corePart(BuildContext context, CorePhase phase) {
    if (phase == CorePhase.idle) return null;
    final status = CoreRunStatus(phase);
    return (
      key: status.key,
      watch: CoreRunStatus.watch,
      tooltip:
          '${context.appLocalizations.coreTitle}, '
          '${status.markOf(context, const Color(0x00000000)).text}',
      look: switch (phase) {
        CorePhase.running => _Look.good,
        CorePhase.starting => _Look.busy,
        CorePhase.idle || CorePhase.paused => _Look.idle,
        CorePhase.unconfigured => _Look.warning,
        CorePhase.stopped => _Look.error,
      },
      glyph: status.pillOf(context).glyph,
    );
  }

  _Part _takeoverPart(
    BuildContext context,
    TakeoverKind kind,
    TakeoverPhase phase,
  ) {
    final status = TakeoverStatus(kind, phase);
    final name = status.nameOf(context);
    final plain = kind.switchKind.glyph;
    final (look, glyph) = switch (phase) {
      TakeoverPhase.on => (_Look.good, GlyphIcon(plain, fill: 1)),
      TakeoverPhase.pending => (_Look.busy, liveStatusSpinner),
      TakeoverPhase.failed => (_Look.warning, status.pillOf(context).glyph),
      TakeoverPhase.off ||
      TakeoverPhase.unstarted ||
      TakeoverPhase.paused ||
      TakeoverPhase.unconfigured => (_Look.idle, GlyphIcon(plain, fill: 0)),
    };
    return (
      key: status.key,
      watch: (ref) =>
          TakeoverStatus(kind, ref.watch(takeoverPhaseProvider(kind))),
      tooltip: phase == TakeoverPhase.failed
          ? name
          : '$name, ${status.stateOf(context.appLocalizations)}',
      look: look,
      glyph: glyph,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ViewScope.isMobileOf(context)) return const LiveStatusButton();
    final passing = watchPassingStatuses(ref);
    final core = _corePart(context, ref.watch(corePhaseProvider));
    final takeovers = <TakeoverKind, _Part?>{};
    for (final kind in TakeoverKind.values) {
      final phase = ref.watch(takeoverPhaseProvider(kind));
      final wanted = ref.watch(takeoverWantedProvider(kind));
      takeovers[kind] = wanted || phase != TakeoverPhase.off
          ? _takeoverPart(context, kind, phase)
          : null;
    }
    final top = passing.firstOrNull;
    final more = passing.length > 1 ? '+${passing.length - 1}' : null;
    final width = [
      if (more != null) _MoreButton.widthOf(context, more) + barButtonGap,
      if (top != null) LiveStatusButtonFace.widthOf(context, top),
      if (takeovers.values.nonNulls.length case final count when count > 0)
        barButtonGap + _inset * 2 + _segment * count,
      if (core != null) barButtonGap + _inset * 2 + _segment,
    ].fold(0.0, (sum, it) => sum + it);
    if (width > room) return const LiveStatusButton();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (more != null) ...[
          _MoreButton(text: more),
          const SizedBox(width: barButtonGap),
        ],
        if (top != null) _PassingButton(key: ValueKey(top.key), status: top),
        _Group(
          key: const ValueKey(TakeoverKind),
          parts: takeovers,
          duration: context.motionDuration(PressSurface.lookMotion.duration),
        ),
        FocusHandOff(
          leaving: core == null,
          child: _Group(
            key: const ValueKey(CorePhase),
            parts: {CorePhase: core},
            duration: context.motionDuration(PressSurface.lookMotion.duration),
          ),
        ),
      ],
    );
  }
}

/// Parts on one ground in the colors of the worst of them. A part that is null
/// gives up its width as it leaves, the last one the group's and its gap too.
class _Group extends ImplicitlyAnimatedWidget {
  const _Group({super.key, required this.parts, required super.duration})
    : super(curve: Curves.fastOutSlowIn);

  final Map<Object, _Part?> parts;

  @override
  ImplicitlyAnimatedWidgetState<_Group> createState() => _GroupState();
}

class _GroupState extends AnimatedWidgetBaseState<_Group> {
  final _shares = <Object, Tween<double>?>{};

  /// The parts drawn, those leaving as they last were.
  final _drawn = <Object, _Part>{};
  bool _pressed = false;

  /// A pointer may lift once the bar is gone.
  void _press(bool pressed) {
    if (mounted) setState(() => _pressed = pressed);
  }

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) {
    for (final MapEntry(:key, value: part) in widget.parts.entries) {
      _shares[key] =
          visitor(
                _shares[key],
                part == null ? 0.0 : 1.0,
                (value) => Tween<double>(begin: value as double),
              )
              as Tween<double>?;
    }
  }

  @override
  Widget build(BuildContext context) {
    final shares = <Object, double>{};
    for (final MapEntry(:key, value: part) in widget.parts.entries) {
      final share = _shares[key]!.evaluate(animation);
      if (part != null) _drawn[key] = part;
      if (part == null && share == 0) {
        _drawn.remove(key);
      } else {
        shares[key] = share;
      }
    }
    if (shares.isEmpty) return const SizedBox.shrink();
    final reach = shares.values.reduce(math.max);
    final staying = widget.parts.values.nonNulls;
    final look = (staying.isEmpty ? _drawn.values : staying)
        .map((part) => part.look)
        .reduce((a, b) => a.index > b.index ? a : b);
    final (:fill, :ink) = look.colorsOf(context.colorScheme);
    Color inkOf(_Part part) => fill == null && part.look == _Look.busy
        ? context.colorScheme.primary
        : ink;
    final first = _drawn[shares.keys.first]!;
    final alone = shares.length == 1;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: barButtonGap * reach),
      child: ElasticPress(
        child: Listener(
          onPointerDown: (event) => _press(event.buttons == kPrimaryButton),
          onPointerUp: (_) => _press(false),
          onPointerCancel: (_) => _press(false),
          child: _PartSource(
            part: first,
            fill: fill,
            ink: inkOf(first),
            builder: (context, open) => StatusGround(
              fill: fill,
              pressed: _pressed,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: _inset * reach,
                  vertical: _inset,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final MapEntry(:key, value: share) in shares.entries)
                      ClipRect(
                        key: ValueKey(key),
                        clipBehavior: share < 1 ? Clip.hardEdge : Clip.none,
                        child: Align(
                          widthFactor: share,
                          heightFactor: 1,
                          child: _PartSource(
                            part: _drawn[key]!,
                            fill: fill,
                            ink: inkOf(_drawn[key]!),
                            builder: (context, openPart) => _Segment(
                              part: _drawn[key]!,
                              ink: inkOf(_drawn[key]!),
                              onPressed: alone ? open : openPart,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What a deck of one [part] grows out of: the segment, or the whole group
/// where it is the only one.
class _PartSource extends StatelessWidget {
  const _PartSource({
    required this.part,
    required this.fill,
    required this.ink,
    required this.builder,
  });

  final _Part part;
  final Color? fill;
  final Color ink;
  final Widget Function(BuildContext context, VoidCallback open) builder;

  @override
  Widget build(BuildContext context) => LiveStatusSource(
    watch: () =>
        (ref) => [?part.watch(ref)],
    place: LiveStatusPlace.underAnchor,
    look: liveStatusLook(
      context,
      key: part.key,
      fill: fill ?? statusGroundOf(context),
      ink: ink,
      glyph: part.glyph,
      glyphSize: TonalButtonSize.bar.icon,
    ),
    builder: builder,
  );
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.part,
    required this.ink,
    required this.onPressed,
  });

  final _Part part;
  final Color ink;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: part.tooltip,
    button: true,
    onTap: onPressed,
    excludeSemantics: true,
    child: Tooltip(
      message: part.tooltip,
      child: PressSurface(
        fill: const Color(0x00000000),
        shape: AppShape.full,
        foreground: ink,
        iconSize: TonalButtonSize.bar.icon,
        onPressed: onPressed,
        child: SizedBox.square(
          dimension: _segment,
          child: Center(
            child: SizedBox.square(
              dimension: TonalButtonSize.bar.icon,
              child: part.glyph,
            ),
          ),
        ),
      ),
    ),
  );
}

class _PassingButton extends StatelessWidget {
  const _PassingButton({super.key, required this.status});

  final LiveStatus status;

  @override
  Widget build(BuildContext context) => ElasticPress(
    child: LiveStatusButtonFace(
      status: status,
      count: 1,
      tooltip: status.pillOf(context).label,
      watch: () =>
          (ref) => [
            ...watchPassingStatuses(ref).where((it) => it.key == status.key),
          ],
      place: LiveStatusPlace.underAnchor,
      ground: statusGroundOf(context),
    ),
  );
}

class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.text});

  final String text;

  static double widthOf(BuildContext context, String text) {
    final style = AppTextStyle.subheadline
        .of(context, emphasized: true)
        .toTabular;
    final size = MeasureScope.of(
      context,
    ).computeTextSize(Text(text, style: style));
    return size.width + TonalButtonTheme.filledHorizontalPadding * 2;
  }

  @override
  Widget build(BuildContext context) {
    final label = context.appLocalizations.liveStatus;
    return ElasticPress(
      child: LiveStatusSource(
        watch: () => watchPassingStatuses,
        place: LiveStatusPlace.stackUnderAnchor,
        look: liveStatusLook(
          context,
          fill: statusGroundOf(context),
          ink: context.colorScheme.onSurface,
          glyph: null,
          number: text,
        ),
        builder: (context, open) => Semantics(
          label: '$label, $text',
          button: true,
          onTap: open,
          excludeSemantics: true,
          child: Tooltip(
            message: label,
            child: FilledButton(
              onPressed: open,
              style: statusBadgeStyle(
                context,
                ground: statusGroundOf(context),
                glyphSize: TonalButtonSize.section.icon,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TonalButtonTheme.filledHorizontalPadding,
                ),
                child: Text(
                  text,
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
