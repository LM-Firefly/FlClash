import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:prism_ui/shapes/shapes.dart' show RoundedPolygon;

import 'config_warnings_status.dart';
import 'live_status_builtin.dart';
import 'live_status_card.dart';
import 'live_status_route.dart';
import 'mitm_consent_status.dart';
import 'run_live_status.dart';
import 'run_phase.dart';
import 'service_faults_status.dart';
import 'skipped_rules_status.dart';
import 'status_badge.dart';
import 'tailnet_status.dart';
import 'unloaded_rule_sets_status.dart';

/// What is happening now and still needs the user: one card each in the deck.
abstract class LiveStatus {
  const LiveStatus();

  Object get key => runtimeType;

  bool get confirms => false;

  /// Whether its card grows in place to show a list; see
  /// [LiveStatusCardScope.expansion].
  bool get expands => false;

  LiveStatusPill pillOf(BuildContext context);

  /// Laid over the bar button's lower corner.
  Widget? pillBadgeOf(BuildContext context) => null;

  String? pillNumber(int count) => count > 1 ? '$count' : null;

  /// The widest text [pillNumber] takes, whose width the button keeps.
  String? get pillSizer => null;

  /// Told beside the card's title, on a card over [neutral] parts.
  LiveStatusMark? markOf(BuildContext context, Color neutral) => null;

  LiveStatusLanding landingOf(BuildContext context, Color neutral) =>
      LiveStatusLanding(neutral);

  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  );
}

typedef LiveStatusPill = ({
  Color? fill,
  Color? content,
  String label,
  Widget glyph,
});

/// What a button wears, which its deck takes over from it.
typedef LiveStatusLook = ({
  Object? key,
  Color fill,
  Color ink,
  Widget? glyph,
  Widget? number,
});

LiveStatusLook liveStatusLook(
  BuildContext context, {
  Object? key,
  required Color? fill,
  required Color ink,
  Widget? glyph,
  double? glyphSize,
  String? number,
}) => (
  key: key,
  fill: fill ?? context.raisedSurfaceLevel.colorOf(context.colorScheme),
  ink: ink,
  glyph: glyph == null
      ? null
      : IconTheme(
          data: IconThemeData(size: glyphSize, color: ink),
          child: SizedBox.square(dimension: glyphSize, child: glyph),
        ),
  number: number == null
      ? null
      : Text(
          number,
          style: AppTextStyle.subheadline
              .of(context, emphasized: true)
              .toTabular
              .copyWith(color: ink),
        ),
);

typedef LiveStatusPart = ({
  Offset center,
  Size size,
  double corner,
  double turn,
});

typedef LiveStatusRing = ({
  double value,
  String text,
  Color color,
  TextStyle style,
  TextScaler scaler,
});

/// A card's hero as its deck arrives at it: its [ground], and the [parts] in
/// [main] that the button's fill turns into.
class LiveStatusLanding {
  const LiveStatusLanding(
    this.ground, {
    this.main,
    this.cut,
    this.parts = const [],
    this.outline,
    this.ring,
    this.growth = 0,
    this.pivot = Offset.zero,
    this.near = false,
    this.tall = false,
  });

  final Color ground;
  final Color? main;

  /// The exclamation mark on the part, where it is a list's glyph.
  final Color? cut;

  /// Placed as in a hero of [liveStatusHeroHeight].
  final List<LiveStatusPart> parts;

  final RoundedPolygon? outline;

  final LiveStatusRing? ring;

  /// How much the picture grows about [pivot] in the tallest hero.
  final double growth;
  final Offset pivot;

  /// Whether [main] is close enough to its own button's fill to come from it
  /// whatever the button counts.
  final bool near;

  /// Whether the card has no button, and so a taller hero.
  final bool tall;

  bool joins(LiveStatusLook look, Object key) =>
      parts.isNotEmpty &&
          (look.fill == main ||
              look.key == key && (near || look.number == null)) ||
      ring != null && look.key == key && look.number != null;

  List<LiveStatusPart> partsAt(double heroHeight) {
    final spare = heroHeight - liveStatusHeroHeight;
    final scale = liveStatusFigureScale(heroHeight, growth);
    return [
      for (final (:center, :size, :corner, :turn) in parts)
        (
          center: pivot + Offset(0, spare / 2) + (center - pivot) * scale,
          size: size * scale,
          corner: corner * scale,
          turn: turn,
        ),
    ];
  }
}

typedef LiveStatusMark = ({String text, Color dot, Color ink});

typedef LiveStatusAction = ({
  String label,
  VoidCallback onPressed,
  Color background,
  Color foreground,
});

typedef LiveStatusAsk = ({
  String title,
  String body,
  String label,
  VoidCallback run,
});

typedef LiveStatusCard = ({
  Widget hero,
  String title,
  String body,
  LiveStatusAction? action,
  LiveStatusAsk? ask,
});

class LiveStatusCardScope {
  const LiveStatusCardScope({
    required this.ask,
    required this.neutral,
    required this.expansion,
    required this.listOpen,
    required this.toggleList,
    this.listScroll,
  });

  final VoidCallback ask;

  final Color neutral;

  /// How far the card has grown toward its whole list, which its hero lays
  /// out to measure while [listScroll] is set.
  final Animation<double> expansion;

  final bool listOpen;

  final VoidCallback toggleList;

  final ScrollController? listScroll;
}

typedef WatchStatuses = List<LiveStatus> Function(WidgetRef ref);

const liveStatusSources = <WatchStatuses>[
  watchServiceFaultStatuses,
  watchUpdateStatuses,
  watchMitmConsentStatuses,
  watchConfigWarningStatuses,
  watchSkippedRuleStatuses,
  watchUnloadedRuleSetStatuses,
  watchTailnetStatuses,
];

bool _isRunningCore(LiveStatus status) =>
    status is CoreRunStatus && status.phase == CorePhase.running;

/// What stands in the bar only while it lasts, in the order it matters.
List<LiveStatus> watchPassingStatuses(WidgetRef ref) => [
  for (final source in liveStatusSources) ...source(ref),
];

/// The failed takeovers, and those in [kept] whatever they came to since.
List<TakeoverStatus> _watchTakeovers(
  WidgetRef ref,
  Set<TakeoverKind>? kept,
) => [
  for (final kind in TakeoverKind.values)
    if (ref.watch(takeoverPhaseProvider(kind)) case final phase
        when phase == TakeoverPhase.failed || (kept?.contains(kind) ?? false))
      TakeoverStatus(kind, phase),
];

/// A deck passes the same [kept] on every watch, so a card retried in it stays.
List<LiveStatus> watchLiveStatuses(WidgetRef ref, [Set<TakeoverKind>? kept]) {
  final takeovers = _watchTakeovers(ref, kept);
  kept?.addAll(takeovers.map((it) => it.kind));
  final passing = watchPassingStatuses(ref);
  final faults = passing.takeWhile((it) => it is ServiceFaultsStatus).length;
  final separateCore = ref.watch(separateCoreProvider);
  final core = CoreRunStatus.watch(ref);
  return [
    if (core != null &&
        switch (core.phase) {
          CorePhase.unconfigured || CorePhase.stopped => true,
          CorePhase.starting => separateCore,
          CorePhase.idle || CorePhase.paused || CorePhase.running => false,
        })
      core,
    ...passing.take(faults),
    ...takeovers,
    ...passing.skip(faults),
    if (separateCore && core != null && _isRunningCore(core)) core,
  ];
}

void showLiveStatus(BuildContext context, WatchStatuses watch) {
  final navigator = Navigator.of(context);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final top = MediaQuery.paddingOf(context).top;
  final anchor = Rect.fromLTWH(overlay.size.width - 60, top + 8, 44, 44);
  unawaited(
    navigator.push(
      LiveStatusRoute(
        anchor: anchor,
        watch: watch,
        barrierColor: context.colorScheme.alertScrim,
        barrierLabel: context.appLocalizations.close,
      ),
    ),
  );
}

/// The dashboard's bar button: it wears the most important live status and
/// counts the rest. A running core alone shrinks it to a check, and with an
/// in-app core it is gone while nothing is happening.
class LiveStatusButton extends ConsumerWidget {
  const LiveStatusButton({super.key});

  static WatchStatuses _watch() {
    final kept = <TakeoverKind>{};
    return (ref) => watchLiveStatuses(ref, kept);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statuses = watchLiveStatuses(ref);
    final top = statuses.firstOrNull;
    return ElasticPress(
      child: FocusHandOff(
        leaving: top == null,
        child: FadeScaleBox(
          alignment: Alignment.centerRight,
          child: top == null
              ? const SizedBox.shrink()
              : LiveStatusButtonFace(
                  key: const ValueKey(LiveStatusButtonFace),
                  status: top,
                  count: statuses.where((it) => !_isRunningCore(it)).length,
                  tooltip: context.appLocalizations.liveStatus,
                  watch: _watch,
                ),
        ),
      ),
    );
  }
}

// A closing deck hands focus back to the button while it fades out, and once a
// focused node unmounts Flutter picks whichever node held focus before it.
class FocusHandOff extends StatefulWidget {
  const FocusHandOff({super.key, required this.leaving, required this.child});

  final bool leaving;
  final Widget child;

  @override
  State<FocusHandOff> createState() => _FocusHandOffState();
}

class _FocusHandOffState extends State<FocusHandOff> {
  final _node = FocusNode(canRequestFocus: false, skipTraversal: true);

  @override
  void didUpdateWidget(FocusHandOff oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.leaving && !oldWidget.leaving) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _handOff());
    }
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  void _handOff() {
    if (!mounted || !widget.leaving) return;
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null || !focused.ancestors.contains(_node)) return;
    focused.nextFocus();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    includeSemantics: false,
    descendantsAreTraversable: !widget.leaving,
    onFocusChange: (_) => _handOff(),
    child: widget.child,
  );
}

Widget _fillLayout(Widget? current, List<Widget> previous) => Stack(
  alignment: Alignment.center,
  fit: StackFit.expand,
  children: [...previous, ?current],
);

/// The top status's glyph and one number: an update's progress, or how many
/// statuses there are beside others; the cards say the rest. It is one button
/// for every status, easing between their looks.
class LiveStatusButtonFace extends StatelessWidget {
  const LiveStatusButtonFace({
    super.key,
    required this.status,
    required this.count,
    required this.tooltip,
    required this.watch,
    this.place = LiveStatusPlace.windowEdge,
    this.ground,
  });

  static const _numberedPadding = EdgeInsets.symmetric(
    horizontal: TonalButtonTheme.filledHorizontalPadding,
  );

  final LiveStatus status;
  final int count;
  final String tooltip;
  final WatchStatuses Function() watch;
  final LiveStatusPlace place;

  /// Stood on without a fill, in place of the level above the page's.
  final Color? ground;

  static double widthOf(BuildContext context, LiveStatus status) {
    final number = status.pillNumber(1);
    if (number == null) return TonalButtonSize.bar.button;
    return _numberedPadding.horizontal +
        TonalButtonSize.section.icon +
        _PillNumber.widthOf(context, number, status.pillSizer);
  }

  @override
  Widget build(BuildContext context) {
    final duration = context.motionDuration(commonDuration);
    final (:fill, :content, :label, :glyph) = status.pillOf(context);
    final shown = status.pillNumber(count);
    final iconOnly = shown == null;
    final glyphSize = _isRunningCore(status)
        ? TonalButtonSize.bar.icon
        : TonalButtonSize.section.icon;
    final padding = iconOnly
        ? EdgeInsets.symmetric(
            horizontal: (TonalButtonSize.bar.button - glyphSize) / 2,
          )
        : _numberedPadding;
    final style = statusBadgeStyle(
      context,
      background: iconOnly ? fill : fill ?? context.colorScheme.primary,
      foreground: content,
      ground: ground,
      glyphSize: glyphSize,
    );
    final badge = status.pillBadgeOf(context);
    final ink =
        content ??
        (fill == null && !iconOnly
            ? context.colorScheme.onPrimary
            : context.colorScheme.onSurface);
    return LiveStatusSource(
      watch: watch,
      place: place,
      look: liveStatusLook(
        context,
        key: status.key,
        fill: iconOnly ? fill ?? ground : fill ?? context.colorScheme.primary,
        ink: ink,
        glyph: glyph,
        glyphSize: glyphSize,
        number: shown,
      ),
      builder: (context, onPressed) => Stack(
        children: [
          Semantics(
            label: shown == null ? label : '$label, $shown',
            onTap: onPressed,
            excludeSemantics: true,
            button: true,
            child: Tooltip(
              message: tooltip,
              child: FilledButton(
                onPressed: onPressed,
                style: style,
                child: AnimatedSize(
                  duration: duration,
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: padding,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox.square(
                          dimension: glyphSize,
                          child: AnimatedSwitcher(
                            duration: duration,
                            layoutBuilder: _fillLayout,
                            child: KeyedSubtree(
                              key: ValueKey((label, glyph.runtimeType)),
                              child: glyph,
                            ),
                          ),
                        ),
                        if (shown != null)
                          _PillNumber(shown, sizer: status.pillSizer),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedSwitcher(
                duration: duration,
                layoutBuilder: _fillLayout,
                child: KeyedSubtree(
                  key: ValueKey(badge == null ? null : label),
                  child: badge ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PillNumber extends StatelessWidget {
  const _PillNumber(this.text, {this.sizer});

  static const _gap = 8.0;

  final String text;
  final String? sizer;

  static double widthOf(BuildContext context, String text, String? sizer) {
    final measure = MeasureScope.of(context);
    final style = AppTextStyle.subheadline
        .of(context, emphasized: true)
        .toTabular;
    double wide(String text) =>
        measure.computeTextSize(Text(text, style: style)).width;
    return _gap + math.max(wide(text), sizer == null ? 0 : wide(sizer));
  }

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: _gap),
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          if (sizer case final sizer?)
            Opacity(opacity: 0, child: Text(sizer, style: style)),
          Text(text, style: style),
        ],
      ),
    );
  }
}
