import 'package:flutter/physics.dart';
import 'package:prism_ui/prism_ui.dart';

SpringDescription _spring(int milliseconds, [double bounce = 0]) =>
    SpringDescription.withDurationAndBounce(
      duration: Duration(milliseconds: milliseconds),
      bounce: bounce,
    );

final _scrimSpring = _spring(275);
final _liftSpring = _spring(440, 0.2);
final _foldSpring = _spring(210);
final _returnSpring = _spring(340);
final _fadeSpring = _spring(170);

const _slowdown = 1.2;

const _liftFrom = 0.6;
const _liftStagger = 0.04;
const _foldLead = 0.04;
const _tolerance = Tolerance(distance: 1e-3, velocity: 1e-2);

/// One value on its way to [to], which it starts for after [delay] seconds.
class _Track {
  _Track(this.spring, this.from, this.to, this.speed, [this.delay = 0]);

  final SpringDescription spring;
  final double from;
  final double to;
  final double speed;
  final double delay;

  late final _simulation = SpringSimulation(
    spring,
    from,
    to,
    speed,
    snapToEnd: true,
    tolerance: _tolerance,
  );

  bool get _isStill => from == to && speed == 0;

  double x(double time) =>
      _isStill || time <= delay ? from : _simulation.x(time - delay);

  double dx(double time) => _isStill || time <= delay || isDone(time)
      ? 0
      : _simulation.dx(time - delay);

  bool isDone(double time) =>
      _isStill || time > delay && _simulation.isDone(time - delay);

  double timeTo(double value) {
    const step = 1 / 240;
    var time = 0.0;
    while (x(time) < value && time < 1) {
      time += step;
    }
    return time;
  }

  _Track on(
    double now,
    SpringDescription spring,
    double to, [
    double delay = 0,
  ]) => _Track(spring, x(now), to, dx(now), delay);
}

typedef _Tracks = ({
  _Track scrim,
  _Track rise,
  _Track second,
  _Track third,
  _Track leave,
});

final _none = _Track(_fadeSpring, 0, 0, 0);

/// A deck on its way in or out, whose scrim is the route's own animation. Each
/// run starts from where the last one has got to, at the speed it had.
class LiveStatusRun extends Simulation {
  LiveStatusRun._(this._tracks) : fades = false;

  LiveStatusRun._fade(_Track fade)
    : _tracks = (
        scrim: fade,
        rise: fade,
        second: _none,
        third: _none,
        leave: _none,
      ),
      fades = true;

  factory LiveStatusRun.open(LiveStatusRun? from, {required bool fades}) {
    final now = from?._now ?? 0;
    final (:scrim, :rise, :second, :third, leave: _) =
        from?._tracks ?? LiveStatusRun._fade(_none)._tracks;
    if (fades) return LiveStatusRun._fade(rise.on(now, _fadeSpring, 1));
    final risen = rise.on(now, popupOpenSpring, 1);
    final lift = risen.timeTo(_liftFrom);
    double after(_Track card, double wait) => card.x(now) > 0 ? 0 : wait;
    return LiveStatusRun._((
      scrim: scrim.on(now, _scrimSpring, 1),
      rise: risen,
      second: second.on(now, _liftSpring, 1, after(second, lift)),
      third: third.on(now, _liftSpring, 1, after(third, lift + _liftStagger)),
      leave: _none,
    ));
  }

  factory LiveStatusRun.close(LiveStatusRun from) {
    final now = from._now;
    final (:scrim, :rise, :second, :third, leave: _) = from._tracks;
    if (from.fades) return LiveStatusRun._fade(rise.on(now, _fadeSpring, 0));
    final folds = second.x(now) > 0 && !from.flies;
    return LiveStatusRun._((
      scrim: scrim.on(now, _scrimSpring, 0),
      rise: rise.on(now, _returnSpring, 0, folds ? _foldLead : 0),
      second: second.on(now, _foldSpring, 0),
      third: third.on(now, _foldSpring, 0),
      leave: _none,
    ));
  }

  /// Away from a button there is nothing to go back to: the front card as a
  /// swipe takes it, the ones behind in place.
  factory LiveStatusRun.leave(LiveStatusRun from) {
    if (from.fades) return LiveStatusRun.close(from);
    final now = from._now;
    final (:scrim, :rise, :second, :third, :leave) = from._tracks;
    _Track on(_Track track, SpringDescription spring) =>
        track.x(now) > 0 ? track.on(now, spring, 1) : _none;
    return LiveStatusRun._((
      scrim: scrim.on(now, _scrimSpring, 0),
      rise: on(rise, popupOpenSpring),
      second: on(second, _liftSpring),
      third: on(third, _liftSpring),
      leave: leave.on(now, _returnSpring, 1),
    ));
  }

  /// Whether nothing flies, with motion reduced or no button to come from: one
  /// fade then stands for every track.
  final bool fades;

  final _Tracks _tracks;
  double _now = 0;

  double get rise => _tracks.rise.x(_now);

  /// How much the cards behind show: a small front leaves their corners bare.
  double get uncovered => ((rise - _liftFrom) / 0.2).clamp(0, 1);

  double get gone => _tracks.leave.x(_now);

  bool get flies => rise != 1;

  bool get moves => !_isDone(_now);

  double get _pace => fades ? 1 : _slowdown;

  /// How far the card [depth] places behind the front has come out of it.
  double liftAt(double depth) {
    final second = _tracks.second.x(_now);
    if (depth <= 1) return second;
    return second + (_tracks.third.x(_now) - second) * (depth - 1).clamp(0, 1);
  }

  @override
  double x(double time) {
    _now = time / _pace;
    return _tracks.scrim.x(_now);
  }

  @override
  double dx(double time) => _tracks.scrim.dx(time / _pace) / _pace;

  @override
  bool isDone(double time) => _isDone(time / _pace);

  bool _isDone(double time) {
    final (:scrim, :rise, :second, :third, :leave) = _tracks;
    return [
      scrim,
      rise,
      second,
      third,
      leave,
    ].every((track) => track.isDone(time));
  }
}
