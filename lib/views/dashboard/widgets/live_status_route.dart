import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import 'live_status.dart';
import 'live_status_card.dart';
import 'live_status_deck.dart';
import 'live_status_motion.dart';

const _cardSize = Size(320, liveStatusCardHeight);
const _growMargin = 24.0;
const _anchorGap = 8.0;
const _windowEdge = 16.0;
// Room above the front card for the cards behind it to show.
const _stackRise = 48.0;
const _rightGutter = 24.0;

/// Where the front card rests and how far an opened list may grow it: about
/// its center where a phone's alert sits, down from under the bar on a
/// desktop.
typedef DeckPlacement = ({Rect front, bool growDown, double maxHeight});

enum LiveStatusPlace { windowEdge, underAnchor, stackUnderAnchor }

DeckPlacement placementOf(
  BuildContext context,
  Size size, {
  required Rect anchor,
  required LiveStatusPlace place,
}) {
  final padding = MediaQuery.paddingOf(context);
  final width = _cardSize.width;
  final height = _cardSize.height;
  if (ViewScope.isMobileOf(context)) {
    final safe = padding.deflateRect(Offset.zero & size);
    final left = math.min(
      safe.center.dx - width / 2,
      safe.right - width - _rightGutter,
    );
    return (
      front: Rect.fromLTWH(
        math.max(0, left),
        safe.center.dy - height / 2,
        width,
        height,
      ),
      growDown: false,
      maxHeight: (safe.height - _growMargin * 2).clamp(
        height,
        liveStatusMaxCardHeight,
      ),
    );
  }
  final bottom = size.height - padding.bottom - _windowEdge;
  final top = math.min(
    anchor.bottom +
        _anchorGap +
        (place == LiveStatusPlace.underAnchor ? 0 : _stackRise),
    bottom - height,
  );
  final last = size.width - _windowEdge - width;
  final left = switch (place) {
    LiveStatusPlace.windowEdge => last - _rightGutter,
    LiveStatusPlace.underAnchor || LiveStatusPlace.stackUnderAnchor => math.max(
      _windowEdge,
      math.min(
        anchor.center.dx - width / 2,
        place == LiveStatusPlace.underAnchor ? last : last - _rightGutter,
      ),
    ),
  };
  return (
    front: Rect.fromLTWH(math.max(0, left), math.max(0, top), width, height),
    growDown: true,
    maxHeight: (bottom - math.max(0, top)).clamp(
      height,
      liveStatusMaxCardHeight,
    ),
  );
}

/// The deck over an alert's scrim, grown out of [source]. It stays the
/// navigator's while it closes, so that a tap on the button can reopen it.
class LiveStatusRoute extends PopupRoute<void> {
  LiveStatusRoute({
    this.source,
    required this.anchor,
    required this.watch,
    this.place = LiveStatusPlace.windowEdge,
    required this.barrierColor,
    required this.barrierLabel,
  });

  final LiveStatusSourceState? source;

  final WatchStatuses watch;

  final LiveStatusPlace place;

  /// Where the button was as the deck opened, which places the cards.
  final Rect anchor;

  late Rect button = anchor;

  late LiveStatusLook? look = source?.widget.look;

  final awayFromBar = ValueNotifier<bool>(false);

  LiveStatusRun get run => _run!;
  LiveStatusRun? _run;

  bool _leaving = false;

  @override
  final Color barrierColor;

  @override
  final String barrierLabel;

  @override
  bool get barrierDismissible => true;

  // Each run is a simulation, which the durations say nothing of.
  @override
  Duration get transitionDuration => Duration.zero;

  bool get _isClosing => animation!.status == AnimationStatus.reverse;

  @override
  void install() {
    super.install();
    animation!.addStatusListener((status) {
      if (status != AnimationStatus.dismissed) {
        // The barrier lets go of the page only once it is built again.
        if (isActive && !status.isCompleted) changedInternalState();
        return;
      }
      awayFromBar.value = false;
      if (isActive) navigator!.removeRoute(this);
    });
  }

  @override
  void dispose() {
    awayFromBar.dispose();
    super.dispose();
  }

  LiveStatusRun _start(LiveStatusRun run) {
    awayFromBar.value = !run.fades && !_leaving;
    return _run = run;
  }

  LiveStatusRun _open() => _start(
    LiveStatusRun.open(
      _run,
      fades: source == null || navigator!.context.disableAnimations,
    ),
  );

  LiveStatusRun _close() =>
      _start(_leaving ? LiveStatusRun.leave(run) : LiveStatusRun.close(run));

  // Popped by the navigator, a deck not on its way into the button leaves.
  @override
  Simulation createSimulation({required bool forward}) {
    if (forward) return _open();
    _leaving = _leaving || !_isClosing;
    return _close();
  }

  void close({bool leave = false}) {
    if (!isActive || _leaving || _isClosing) return;
    if (!isCurrent) {
      awayFromBar.value = false;
      navigator!.removeRoute(this);
      return;
    }
    final place = leave ? null : source?.rectIn(navigator!);
    _leaving = place == null && source != null;
    if (place != null) {
      button = place;
      look = source!.widget.look;
    }
    unawaited(
      controller!.animateBackWith(_close()).orCancel.catchError((_) {}),
    );
  }

  /// Turns a closing deck round, and tells whether it did.
  bool reopen() {
    if (!isActive || _leaving || !_isClosing) return false;
    unawaited(controller!.animateWith(_open()).orCancel.catchError((_) {}));
    return true;
  }

  @override
  RoutePopDisposition get popDisposition => RoutePopDisposition.doNotPop;

  @override
  void onPopInvokedWithResult(bool didPop, void result) {
    super.onPopInvokedWithResult(didPop, result);
    if (!didPop) close();
  }

  @override
  Widget buildModalBarrier() => LiquidGlassVeil(
    color: animation!.drive(
      ColorTween(begin: barrierColor.withValues(alpha: 0), end: barrierColor),
    ),
    child: ModalBarrier(
      semanticsLabel: barrierLabel,
      barrierSemanticsDismissible: semanticsDismissible,
      onDismiss: close,
    ),
  );

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => LayoutBuilder(
    builder: (context, constraints) => LiveStatusDeck(
      route: this,
      placement: placementOf(
        context,
        constraints.biggest,
        anchor: anchor,
        place: place,
      ),
    ),
  );
}

/// A bar button its deck grows out of, whose place stays empty meanwhile.
class LiveStatusSource extends StatefulWidget {
  const LiveStatusSource({
    super.key,
    required this.look,
    required this.watch,
    this.place = LiveStatusPlace.windowEdge,
    required this.builder,
  });

  final LiveStatusLook look;

  final WatchStatuses Function() watch;

  final LiveStatusPlace place;

  final Widget Function(BuildContext context, VoidCallback open) builder;

  @override
  State<LiveStatusSource> createState() => LiveStatusSourceState();
}

class LiveStatusSourceState extends State<LiveStatusSource> {
  LiveStatusRoute? _route;

  Rect? rectIn(NavigatorState navigator) {
    if (!mounted) return null;
    final box = context.findRenderObject()! as RenderBox;
    final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
    return box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  }

  void _open() {
    if (_route?.reopen() ?? false) return;
    final navigator = Navigator.of(context);
    final route = LiveStatusRoute(
      source: this,
      anchor: rectIn(navigator)!,
      watch: widget.watch(),
      place: widget.place,
      barrierColor: context.colorScheme.alertScrim,
      barrierLabel: context.appLocalizations.close,
    );
    setState(() => _route = route);
    unawaited(
      navigator.push(route).whenComplete(() {
        if (mounted && _route == route) setState(() => _route = null);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.builder(context, _open);
    return ValueListenableBuilder(
      valueListenable:
          _route?.awayFromBar ?? const AlwaysStoppedAnimation(false),
      builder: (context, away, child) => Opacity(
        opacity: away ? 0 : 1,
        alwaysIncludeSemantics: true,
        child: child,
      ),
      child: child,
    );
  }
}
