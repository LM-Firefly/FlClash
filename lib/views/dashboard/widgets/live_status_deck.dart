import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'live_status.dart';
import 'live_status_card.dart';
import 'live_status_flight.dart';
import 'live_status_focus.dart';
import 'live_status_route.dart';

const _dragExtent = 220.0;
const _flipDistance = 60.0;
const _flipVelocity = 700.0;
const _overscroll = 0.3;
const _settleDuration = Duration(milliseconds: 460);
const _settleCurve = Cubic(0.2, 0.9, 0.25, 1);
const _wheelInterval = Duration(milliseconds: 350);
const _askDuration = Duration(milliseconds: 200);
const _expandDuration = Duration(milliseconds: 320);
const _listStep = 48.0;

typedef _Pose = ({
  double x,
  double y,
  double z,
  double tilt,
  double turn,
  double opacity,
});

typedef _Slot = ({_Pose pose, double depth});

// Positions -1 (swiped away) to 3, in the design's CSS frame: z points at the
// viewer and a positive tilt leans the top away.
const List<_Pose> _poses = [
  (x: 0, y: 110, z: 80, tilt: -14, turn: 0, opacity: 0),
  (x: 0, y: 0, z: 0, tilt: 0, turn: 0, opacity: 1),
  (x: -10, y: -44, z: -70, tilt: 14, turn: 8, opacity: 1),
  (x: 10, y: -92, z: -140, tilt: 24, turn: -8, opacity: 0.85),
  (x: 0, y: -120, z: -220, tilt: 32, turn: 0, opacity: 0),
];

_Pose _lerpPose(_Pose a, _Pose b, double t) {
  double mix(double from, double to) => from + (to - from) * t;
  return (
    x: mix(a.x, b.x),
    y: mix(a.y, b.y),
    z: mix(a.z, b.z),
    tilt: mix(a.tilt, b.tilt),
    turn: mix(a.turn, b.turn),
    opacity: mix(a.opacity, b.opacity),
  );
}

_Pose _faded(_Pose pose) => (
  x: pose.x,
  y: pose.y,
  z: pose.z,
  tilt: pose.tilt,
  turn: pose.turn,
  opacity: 0,
);

_Pose _poseAt(double position) {
  final t = position.clamp(-1.0, 3.0) + 1;
  final i = math.min(t.floor(), _poses.length - 2);
  return _lerpPose(_poses[i], _poses[i + 1], t - i);
}

_Slot _lerpSlot(_Slot a, _Slot b, double t) => (
  pose: _lerpPose(a.pose, b.pose, t),
  depth: a.depth + (b.depth - a.depth) * t,
);

/// A front card leaves as a swipe takes it; one behind fades in place.
_Slot _exitOf(_Slot slot) => slot.depth < 0.5
    ? (pose: _poseAt(-1), depth: -1)
    : (pose: _faded(slot.pose), depth: slot.depth);

bool _isFlat(_Pose pose) =>
    pose.x == 0 &&
    pose.y == 0 &&
    pose.z == 0 &&
    pose.tilt == 0 &&
    pose.turn == 0;

// A negative perspective entry keeps the CSS frame of [_poses].
Matrix4 _transformOf(_Pose pose) => _isFlat(pose)
    ? Matrix4.identity()
    : (Matrix4.identity()
        ..setEntry(3, 2, -0.001)
        ..multiply(Matrix4.translationValues(pose.x, pose.y, pose.z))
        ..rotateX(pose.tilt * math.pi / 180)
        ..rotateY(pose.turn * math.pi / 180));

const _depth = 3;

typedef _Placed = ({LiveStatus status, _Slot slot, bool leaving});

/// The live statuses as a stack of cards, the next ones leaning back above the
/// front one. A drag down brings the next card forward and a drag up takes it
/// back; the deck keeps the card it shows while the statuses change under it.
class LiveStatusDeck extends ConsumerStatefulWidget {
  const LiveStatusDeck({
    super.key,
    required this.route,
    required this.placement,
  });

  final LiveStatusRoute route;

  final DeckPlacement placement;

  @override
  ConsumerState<LiveStatusDeck> createState() => _LiveStatusDeckState();
}

class _LiveStatusDeckState extends ConsumerState<LiveStatusDeck>
    with TickerProviderStateMixin {
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
  );
  late final AnimationController _reflow = AnimationController(
    vsync: this,
    duration: _settleDuration,
  )..addStatusListener(_onReflowStatus);
  late final Animation<double> _reflowProgress = CurvedAnimation(
    parent: _reflow,
    curve: _settleCurve,
  );
  late final AnimationController _asking = AnimationController(
    vsync: this,
    duration: _askDuration,
  )..addStatusListener(_onAskingStatus);
  late final Animation<double> _askProgress = CurvedAnimation(
    parent: _asking,
    curve: Curves.easeOut,
  );
  late final AnimationController _opening = AnimationController(
    vsync: this,
    duration: _expandDuration,
  )..addStatusListener(_onOpeningStatus);
  late final Animation<double> _expansion = CurvedAnimation(
    parent: _opening,
    curve: _settleCurve,
  );
  late final ScrollController _listScroll;

  /// How many cards stand in the stack. The ones behind come in a frame each,
  /// so that no frame of an opening deck lays out more than one.
  late final _built = ValueNotifier(widget.route.run.fades ? _depth : 1);
  final FocusNode _focus = FocusNode(skipTraversal: true);
  List<LiveStatus> _statuses = const [];
  int _count = 0;
  Object? _shownKey;
  Object? _askKey;
  Object? _openKey;
  int _target = 0;
  double _dragOrigin = 0;
  double _dragDistance = 0;
  bool _dragging = false;
  bool _leaves = false;
  Duration? _lastWheel;

  Map<Object, _Slot>? _reflowFrom;
  List<({LiveStatus status, _Slot from})> _leaving = const [];

  Animation<double> get _route => widget.route.animation!;

  bool get _cycles => _statuses.length > 1;

  bool get _held => _askKey != null || _openKey != null;

  int _indexOf(int target) => target % _statuses.length;

  @override
  void initState() {
    super.initState();
    _listScroll = sheetScrollController(context);
    _route.addStatusListener(_onRouteStatus);
    WidgetsBinding.instance.addPostFrameCallback(_buildNext);
  }

  void _buildNext(Duration _) {
    if (!mounted || _built.value == _depth) return;
    _built.value++;
    WidgetsBinding.instance.addPostFrameCallback(_buildNext);
  }

  @override
  void dispose() {
    _route.removeStatusListener(_onRouteStatus);
    _focus.dispose();
    _built.dispose();
    _position.dispose();
    _reflow.dispose();
    _asking.dispose();
    _opening.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  void _follow(List<LiveStatus> statuses) {
    if (_statuses.isNotEmpty &&
        statuses.isNotEmpty &&
        !_sameKeys(_statuses, statuses) &&
        !context.disableAnimations) {
      _startReflow(statuses);
    }
    if (statuses.isEmpty) {
      _leave();
      return;
    }
    _leaves = false;
    _statuses = statuses;
    if (_askKey != null &&
        !statuses.any((it) => it.key == _askKey && it.confirms)) {
      _askKey = null;
      _asking.value = 0;
    }
    if (_openKey != null &&
        !statuses.any((it) => it.key == _openKey && it.expands)) {
      _openKey = null;
      _opening.value = 0;
    }
    final kept = statuses.indexWhere((status) => status.key == _shownKey);
    final shown = kept >= 0 ? kept : _indexOf(_target);
    _shownKey = statuses[shown].key;
    final recounted = statuses.length != _count;
    _count = statuses.length;
    if (_dragging || shown == _indexOf(_target) && !recounted) return;
    _target = shown;
    _position.value = shown.toDouble();
  }

  static bool _sameKeys(List<LiveStatus> a, List<LiveStatus> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].key != b[i].key) return false;
    }
    return true;
  }

  /// Moves every card on from where it is drawn now, the ones that go too.
  void _startReflow(List<LiveStatus> next) {
    final drawn = _layout();
    final keys = {for (final status in next) status.key};
    _reflowFrom = {for (final it in drawn) it.status.key: it.slot};
    _leaving = [
      for (final it in drawn)
        if (!keys.contains(it.status.key)) (status: it.status, from: it.slot),
    ];
    unawaited(_reflow.forward(from: 0).orCancel.catchError((_) {}));
  }

  void _onReflowStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    setState(() {
      _reflowFrom = null;
      _leaving = const [];
    });
  }

  List<_Placed> _layout() {
    final from = _reflowFrom;
    final t = _reflowProgress.value;
    final position = _position.value;
    _Slot slotAt(int index) {
      final slot = _slotOf(index - position);
      if (from == null) return slot;
      final start =
          from[_statuses[index].key] ??
          (pose: _faded(slot.pose), depth: slot.depth);
      return _lerpSlot(start, slot, t);
    }

    return [
      for (var i = 0; i < _statuses.length; i++)
        (status: _statuses[i], slot: slotAt(i), leaving: false),
      for (final (:status, from: start) in _leaving)
        (
          status: status,
          slot: _lerpSlot(start, _exitOf(start), t),
          leaving: true,
        ),
    ];
  }

  // The cards stay as they last were while the deck goes.
  void _leave() {
    if (_leaves) return;
    _leaves = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.route.close(leave: true);
    });
  }

  void _onRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse) {
      if (!_dragging) return;
      _dragging = false;
      _settle(_position.value.round());
    } else if (status == AnimationStatus.forward) {
      // A closing route has given up focus, and takes it again a frame later.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  void _onAskingStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _askKey != null) {
      setState(() => _askKey = null);
    }
  }

  void _runAsking({required bool forward}) {
    if (context.disableAnimations) {
      _asking.value = forward ? 1 : 0;
    } else if (forward) {
      unawaited(_asking.forward().orCancel.catchError((_) {}));
    } else {
      unawaited(_asking.reverse().orCancel.catchError((_) {}));
    }
  }

  void _onOpeningStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _openKey != null) {
      setState(() => _openKey = null);
    }
  }

  void _toggleList(Object key) {
    final opening = !_opening.status.isForwardOrCompleted;
    setState(() {
      if (opening) _openKey = key;
    });
    if (context.disableAnimations) {
      _opening.value = opening ? 1 : 0;
    } else if (opening) {
      unawaited(_opening.forward().orCancel.catchError((_) {}));
    } else {
      unawaited(_opening.reverse().orCancel.catchError((_) {}));
    }
  }

  void _scrollList(int direction) {
    if (!_listScroll.hasClients) return;
    final position = _listScroll.position;
    final target = (position.pixels + direction * _listStep).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (context.disableAnimations) {
      position.jumpTo(target);
      return;
    }
    unawaited(
      position.animateTo(
        target,
        duration: liveStatusLabelFade,
        curve: Curves.easeOut,
      ),
    );
  }

  void _ask(Object key) {
    setState(() => _askKey = key);
    _runAsking(forward: true);
  }

  void _unask() {
    setState(() {});
    _runAsking(forward: false);
  }

  void _settle(int index) {
    if (_statuses.isEmpty) return;
    final target = _cycles ? index : 0;
    _target = target;
    _shownKey = _statuses[_indexOf(target)].key;
    if (context.disableAnimations) {
      _position.value = target.toDouble();
      return;
    }
    unawaited(
      _position
          .animateTo(
            target.toDouble(),
            duration: _settleDuration,
            curve: _settleCurve,
          )
          .orCancel
          .catchError((_) {}),
    );
  }

  void _step(int delta) => _settle(_target + delta);

  double _resist(double value) => _cycles ? value : value * _overscroll;

  void _onDragStart(DragStartDetails details) {
    _position.stop();
    _dragging = true;
    _dragOrigin = _target.toDouble();
    _dragDistance = 0;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    _dragDistance += details.delta.dy;
    _position.value = _resist(_dragOrigin + _dragDistance / _dragExtent);
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final velocity = details.primaryVelocity ?? 0;
    var target = _dragOrigin.round();
    if (_dragDistance > _flipDistance || velocity > _flipVelocity) {
      target += 1;
    } else if (_dragDistance < -_flipDistance || velocity < -_flipVelocity) {
      target -= 1;
    }
    _settle(target);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || _held) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final scroll = event as PointerScrollEvent;
      final last = _lastWheel;
      if (last != null && scroll.timeStamp - last < _wheelInterval) return;
      if (scroll.scrollDelta.dy.abs() < 1) return;
      _lastWheel = scroll.timeStamp;
      _step(scroll.scrollDelta.dy > 0 ? 1 : -1);
    });
  }

  Widget _landing(LiveStatusDeckCard card) =>
      LandOnArrival(card: card, onArrival: _scheduleLanding);

  void _scheduleLanding() {
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      if (mounted &&
          (ModalRoute.of(context)?.isCurrent ?? false) &&
          FocusMovedByKey.instance.value) {
        landOnFrontCard(_focus);
      }
    });
    binding.ensureVisualUpdate();
  }

  // Past a row's end the page policy moves onto the page behind the deck.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    // The app's own Escape pops the root navigator, not the page's.
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) unawaited(Navigator.of(context).maybePop());
      return KeyEventResult.handled;
    }
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
      LogicalKeyboardKey.arrowRight => TraversalDirection.right,
      _ => null,
    };
    if (direction == null) return KeyEventResult.ignored;
    if (_focus.hasPrimaryFocus && landOnFrontCard(_focus)) {
      return KeyEventResult.handled;
    }
    final step = switch (direction) {
      TraversalDirection.down => 1,
      TraversalDirection.up => -1,
      _ => 0,
    };
    if (_askKey != null || step == 0) {
      moveWithinFrontCard(_focus, direction);
    } else if (_openKey != null) {
      _scrollList(step);
    } else if (!moveWithinFrontCard(_focus, direction)) {
      _step(step);
    }
    return KeyEventResult.handled;
  }

  /// Where a card [offset] places from the front sits in the stack. Once the
  /// deck cycles, the card that passes the front leaves forward over the
  /// first half of the step and over the second drops in from one layer
  /// behind the rear, fading in as it settles there.
  _Slot _slotOf(double offset) {
    final count = _statuses.length;
    if (!_cycles) return (pose: _poseAt(offset), depth: offset);
    var wrapped = offset % count;
    if (wrapped > count - 1) wrapped -= count;
    if (wrapped >= 0) return (pose: _poseAt(wrapped), depth: wrapped);
    final passed = -wrapped;
    if (passed <= 0.5) {
      final forward = -passed * 2;
      return (pose: _poseAt(forward), depth: forward);
    }
    final arrived = passed * 2 - 1;
    final depth = count - arrived;
    final pose = _poseAt(depth);
    return (pose: _lerpPose(_faded(pose), pose, arrived), depth: depth);
  }

  @override
  Widget build(BuildContext context) {
    _follow(widget.route.watch(ref));
    final statuses = _statuses;
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    final fill = SurfaceLevel.floatingOf(colorScheme).colorOf(colorScheme);
    final neutral = SurfaceLevel.floatingOf(
      colorScheme,
    ).next.colorOf(colorScheme);
    final held = _held;
    final asking = _asking.status.isForwardOrCompleted;
    final listOpen = _opening.status.isForwardOrCompleted;
    final cards = <Object, Widget>{
      for (final status in statuses)
        status.key: RepaintBoundary(
          key: ValueKey(status.key),
          child: _landing(
            LiveStatusDeckCard(
              status: status,
              asking: status.key == _askKey
                  ? _askProgress
                  : kAlwaysDismissedAnimation,
              confirming: status.key == _askKey && asking,
              onAsk: () => _ask(status.key),
              onUnask: _unask,
              expansion: status.key == _openKey
                  ? _expansion
                  : kAlwaysDismissedAnimation,
              listScroll: status.key == _openKey ? _listScroll : null,
              listOpen: status.key == _openKey && listOpen,
              onToggleList: () => _toggleList(status.key),
            ),
          ),
        ),
      for (final (:status, from: _) in _leaving)
        status.key: RepaintBoundary(
          key: ValueKey(status.key),
          child: _landing(
            LiveStatusDeckCard(
              status: status,
              asking: kAlwaysDismissedAnimation,
              confirming: false,
              onAsk: _inert,
              onUnask: _inert,
              expansion: kAlwaysDismissedAnimation,
              listOpen: false,
              onToggleList: _inert,
            ),
          ),
        ),
    };
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Semantics(
        container: true,
        value: statuses.length > 1
            ? appLocalizations.liveStatusPosition(
                _indexOf(_target) + 1,
                statuses.length,
              )
            : null,
        child: Listener(
          onPointerSignal: _onPointerSignal,
          child: GestureDetector(
            onVerticalDragStart: held ? null : _onDragStart,
            onVerticalDragUpdate: held ? null : _onDragUpdate,
            onVerticalDragEnd: held ? null : _onDragEnd,
            onVerticalDragCancel: held
                ? null
                : () => _onDragEnd(DragEndDetails()),
            child: AnimatedBuilder(
              animation: Listenable.merge([
                _position,
                _reflow,
                _opening,
                _route,
                _built,
              ]),
              builder: (context, _) {
                final placed = _layout()
                  ..sort((a, b) => b.slot.depth.compareTo(a.slot.depth));
                final away = _openKey == null ? 0.0 : _expansion.value;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (final (:status, :slot, :leaving) in placed)
                      if (slot.depth > -1 && slot.depth < _built.value)
                        _placeCard(
                          card: cards[status.key]!,
                          status: status,
                          neutral: neutral,
                          depth: slot.depth,
                          pose: away == 0 || status.key == _openKey
                              ? slot.pose
                              : _lerpPose(
                                  slot.pose,
                                  _faded(_poseAt(slot.depth + 1)),
                                  away,
                                ),
                          front: !leaving && slot.depth.abs() < 0.5,
                          fill: fill,
                          shadows: slot.depth < 0.5
                              ? _frontShadows(colorScheme)
                              : _backShadows(colorScheme),
                        ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  LiveStatusFlight? _flightOf(LiveStatus status, double depth, Color neutral) {
    final route = widget.route;
    final run = route.run;
    final look = route.look;
    if (look == null || run.fades || !run.flies || depth >= 0.5) return null;
    final landing = status.landingOf(context, neutral);
    return (
      rise: run.rise,
      button: route.button.shift(-widget.placement.front.topLeft),
      centered: !widget.placement.growDown,
      look: look,
      landing: landing,
      bottomHeight: LiveStatusDeckCard.bottomOf(
        context,
        tall: landing.tall,
        expansion: status.key == _openKey ? _expansion.value : 0,
      ),
      behind: (depth * 2).clamp(0, 1),
      joins: status.key != _openKey && landing.joins(look, status.key),
    );
  }

  /// A card behind the front one stays under it on the way, and comes out of
  /// it once it is lifted.
  (_Pose, Matrix4) _entryOf(_Pose pose, double depth) {
    final run = widget.route.run;
    if (run.fades) {
      final arrives =
          widget.route.source == null && _route.status.isForwardOrCompleted;
      final scale = arrives ? 1.2 - 0.2 * run.rise : 1.0;
      return (
        _lerpPose(_faded(pose), pose, run.rise.clamp(0, 1)),
        Matrix4.diagonal3Values(scale, scale, 1),
      );
    }
    final gone = run.gone;
    if (gone > 0) {
      pose = depth < 0.5
          ? _lerpPose(pose, _poses.first, gone)
          : _lerpPose(pose, _faded(pose), gone.clamp(0, 1));
    }
    if (depth <= 0) return (pose, Matrix4.identity());
    final behind = depth.clamp(0.0, 1.0);
    final lift = run.liftAt(depth);
    final lifted = _lerpPose(_poses[1], pose, 1 - behind * (1 - lift));
    final shown = 1 - behind * (1 - math.min(lift * 4, run.uncovered));
    pose = _lerpPose(_faded(lifted), lifted, shown);
    if (!run.flies || depth < 0.5) return (pose, Matrix4.identity());
    final front = widget.placement.front;
    final way = widget.route.button.center - front.center;
    final width = widget.route.button.width;
    final scale = (width + (front.width - width) * run.rise) / front.width;
    final left = way * (1 - run.rise);
    return (
      pose,
      Matrix4.translationValues(left.dx, left.dy, 0)
        ..multiply(Matrix4.diagonal3Values(scale, scale, 1)),
    );
  }

  Widget _placeCard({
    required Widget card,
    required LiveStatus status,
    required _Pose pose,
    required double depth,
    required bool front,
    required Color fill,
    required Color neutral,
    required List<BoxShadow> shadows,
  }) {
    final (entered, way) = _entryOf(pose, depth);
    final flight = _flightOf(status, depth, neutral);
    final moves =
        widget.route.run.moves ||
        _dragging ||
        _position.isAnimating ||
        _reflow.isAnimating ||
        _opening.isAnimating;
    final placed = LiveStatusLeaningRaster(
      leaning: moves && depth >= 0.5,
      content: (status, fill),
      opacity: entered.opacity.clamp(0, 1),
      child: ClipPath(
        clipper: LiveStatusCardShape(flight),
        clipBehavior: Clip.none,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.all(liveStatusShadowRoom),
            child: LiveStatusFlightBox(
              flight: flight,
              color: fill,
              shadows: shadows,
              child: Opacity(
                opacity: flight?.shown ?? 1,
                child: LiveStatusArrival(
                  awaited: flight?.joins ?? false,
                  // A question or a list takes touches as soon as it opens.
                  leaning:
                      (!_isFlat(entered) || widget.route.run.flies) &&
                      !(front && _held && _route.status.isForwardOrCompleted),
                  child: card,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return IgnorePointer(
      key: card.key,
      ignoring: !front || flight?.shown == 0,
      child: Flow.unwrapped(
        clipBehavior: Clip.none,
        delegate: LiveStatusCardFlow(
          widget.placement,
          way..multiply(_transformOf(entered)),
          flight,
        ),
        children: [CardPlace(front: front, child: placed)],
      ),
    );
  }
}

List<BoxShadow> _frontShadows(ColorScheme colorScheme) => [
  BoxShadow(
    color: colorScheme.shadow.withValues(alpha: 0.16),
    blurRadius: 40,
    offset: const Offset(0, 16),
  ),
  BoxShadow(
    color: colorScheme.shadow.withValues(alpha: 0.06),
    blurRadius: 6,
    offset: const Offset(0, 2),
  ),
];

List<BoxShadow> _backShadows(ColorScheme colorScheme) => [
  BoxShadow(
    color: colorScheme.shadow.withValues(alpha: 0.08),
    blurRadius: 18,
    offset: const Offset(0, 6),
  ),
];

void _inert() {}
