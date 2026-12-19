part of 'usage_bars.dart';

/// One switch: bars gather sideways over the first [_mergeEnd] of it and
/// change height, width and scale over the part after [_transformStart]; a
/// split plays the same in reverse.
const _pace = 0.45;
const _mergeEnd = 0.52;
const _transformStart = 0.36;
const _maxBridgeGap = 1.0;
const _maxStepFillet = 3.0;
const _emptyHeight = 3.0;

/// How hard a bar is pulled back onto its pace after a switch in flight.
const _omega = 26.0;

const _dt = 1e-5;

/// [Cubic] solves for x to within 0.001, which leaves its output in small
/// steps; a velocity read off it, and so the speed a switch in flight hands
/// on, would be noise. These solve the same curves to full precision.
const _easeInOutCubic = _Exact(0.645, 0.045, 0.355, 1);
const _easeOutCubic = _Exact(0.215, 0.61, 0.355, 1);

final class _Exact extends Curve {
  const _Exact(this.a, this.b, this.c, this.d);

  final double a, b, c, d;

  static double _at(double p, double q, double s) =>
      3 * p * (1 - s) * (1 - s) * s + 3 * q * (1 - s) * s * s + s * s * s;

  @override
  double transformInternal(double t) {
    var lo = 0.0, hi = 1.0;
    for (var i = 0; i < 60; i++) {
      final mid = (lo + hi) / 2;
      if (_at(a, c, mid) < t) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return _at(b, d, (lo + hi) / 2);
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

double _stage(double p) => p <= _transformStart
    ? 0
    : p >= 1
    ? 1
    : _easeInOutCubic.transform((p - _transformStart) / (1 - _transformStart));

double _gap(double p) =>
    _easeInOutCubic.transform((p / _mergeEnd).clamp(0.0, 1.0));

bool _isFuture(UsageRange range, int index, DateTime now) {
  final today = usageDay(now);
  if (range.period == UsagePeriod.day) {
    return range.from > today || (range.from == today && index > now.hour);
  }
  return usageDay(range.dateOfBar(index)) > today;
}

/// A bar as drawn. [active] blends from the track colour to the series
/// colours; [proxy] is the height of the proxy share at the bottom.
final class _Look {
  _Look(
    this.left,
    this.right,
    this.height,
    this.proxy, {
    this.active = 1,
    this.opacity = 1,
    this.rLeft = 0,
    this.rRight = 0,
    this.fillet = 0,
  });

  double left, right, height, proxy, active, opacity, rLeft, rRight, fillet;

  _Look copy() => _Look(
    left,
    right,
    height,
    proxy,
    active: active,
    opacity: opacity,
    rLeft: rLeft,
    rRight: rRight,
    fillet: fillet,
  );

  _Look flat() => copy()
    ..height = 0
    ..proxy = 0
    ..opacity = 0;

  double get share => height > 1e-4 ? (proxy / height).clamp(0.0, 1.0) : 0.0;
}

final class _Offset {
  double _speed = 0;
  double _start = 0;

  void kick(double speed, double t) {
    _speed = speed;
    _start = t;
  }

  double at(double t) {
    final s = t - _start;
    return _speed * s * math.exp(-_omega * s);
  }

  bool restingAt(double t) {
    final s = t - _start;
    final speed = _speed * (1 - _omega * s) * math.exp(-_omega * s);
    return at(t).abs() < 0.01 && speed.abs() < 0.5;
  }
}

typedef _Key = ({double start, double end});

bool _within(_Key inner, _Key outer) {
  final mid = (inner.start + inner.end) / 2;
  return inner.end - inner.start <= outer.end - outer.start + 1e-9 &&
      mid >= outer.start &&
      mid < outer.end;
}

enum _Direction { same, merge, split }

enum _Kind { single, merge, split }

/// Bars that move as one: the members of a merge, the slices of a split, or
/// a single bar on its way to its slot, from nothing, or to nothing.
final class _Unit {
  _Unit(this.pieces, [this.kind = _Kind.single]) {
    for (var c = 1; c < pieces.length; c++) {
      maxGap = math.max(maxGap, pieces[c].many.left - pieces[c - 1].many.right);
    }
  }

  final List<_Body> pieces;
  final _Kind kind;
  var maxGap = 0.0;
}

/// A bar on screen. [many] and [few] are its looks on the side of the switch
/// with more and with fewer bars; the solid edges are where it sits once the
/// gaps in its group have closed.
final class _Body {
  _Body(this.key, this.look);

  _Key key;
  _Look look;
  int slot = -1;
  late _Look many;
  late _Look few;
  double solidLeft = 0;
  double solidRight = 0;
  final offsets = List.generate(4, (_) => _Offset());
}

final class _Layout {
  _Layout(
    UsageRange range,
    List<UsageSum> bars, {
    required double width,
    required double chartHeight,
    required this.spacing,
    required double maxWidth,
    required DateTime now,
  }) : extent = width + spacing,
       peak = bars
           .fold(0, (value, bar) => math.max(value, bar.total))
           .toDouble() {
    final count = bars.length;
    final slot = count == 0 ? 0.0 : (width - spacing * (count - 1)) / count;
    final barWidth = math.min(maxWidth, math.max(0.0, slot));
    final corner = usageBarRadius(barWidth);
    final fillet = math.min(_maxStepFillet, barWidth * 0.36);
    for (final (i, bar) in bars.indexed) {
      final left = i * (slot + spacing) + (slot - barWidth) / 2;
      final height = bar.total > 0
          ? math.max(_emptyHeight, chartHeight * bar.total / peak)
          : _emptyHeight;
      keys.add((start: i / count, end: (i + 1) / count));
      future.add(bar.total == 0 && _isFuture(range, i, now));
      looks.add(
        _Look(
          left,
          left + barWidth,
          height,
          bar.proxy == 0
              ? 0
              : math.min(height, math.max(2.0, height * bar.proxy / bar.total)),
          active: bar.total > 0 ? 1 : 0,
          rLeft: corner,
          rRight: corner,
          fillet: fillet,
        ),
      );
    }
  }

  final double spacing;
  final double extent;
  final double peak;
  final keys = <_Key>[];
  final future = <bool>[];
  final looks = <_Look>[];

  int get length => keys.length;
}

/// Settles every overlap in one sweep, the fainter neighbour giving way.
void _apart(List<_Body> bodies) {
  var floor = double.negativeInfinity;
  for (var i = 0; i < bodies.length; i++) {
    final look = bodies[i].look;
    var (left, right) = (math.max(look.left, floor), look.right);
    if (i + 1 < bodies.length) {
      final next = bodies[i + 1].look;
      final over = look.right - next.left;
      if (over > 0) {
        final (mine, theirs) = (_weight(look), _weight(next));
        final share = mine + theirs > 0 ? theirs / (mine + theirs) : 0.5;
        final cut = look.right - over * share;
        right = math.min(right, cut);
        next.left = math.max(next.left, cut);
      }
    }
    look
      ..left = left
      ..right = math.max(left, right);
    floor = look.right;
  }
}

double _weight(_Look look) => look.height * look.opacity;

/// Every bar on screen follows the pace of the switch last planned, plus an
/// offset that takes the speed the bar had when that switch came in flight;
/// the offset springs back to zero, so the bar settles onto the pace. A
/// switch is planned from the bars as drawn, so the picture never jumps.
final class _Motion {
  var bodies = <_Body>[];
  var units = <_Unit>[];
  _Layout? layout;
  double start = 0;
  var direction = _Direction.same;
  double scaleFrom = 0;
  double scaleTo = 0;
  final scaleOffset = _Offset();
  bool settled = true;
  int revision = 0;

  void settle(_Layout next) {
    layout = next;
    settled = true;
    revision++;
    units = [];
    scaleFrom = scaleTo = next.peak;
    bodies = [
      for (var i = 0; i < next.length; i++)
        if (!next.future[i])
          _Body(next.keys[i], next.looks[i].copy())..slot = i,
    ];
  }

  double progress(double t) => ((t - start) / _pace).clamp(0.0, 1.0);

  double scaleAt(double t) {
    if (settled) {
      return scaleTo;
    }
    final u = progress(t);
    final f = switch (direction) {
      _Direction.merge => _stage(u),
      _Direction.split => 1 - _stage(1 - u),
      _Direction.same => _easeOutCubic.transform(u),
    };
    return _lerp(scaleFrom, scaleTo, f) + scaleOffset.at(t);
  }

  bool restingAt(double t) {
    if (progress(t) < 1 || !scaleOffset.restingAt(t)) {
      return false;
    }
    for (final body in bodies) {
      for (final offset in body.offsets) {
        if (!offset.restingAt(t)) {
          return false;
        }
      }
    }
    return true;
  }

  void sample(double t) {
    if (settled) {
      return;
    }
    final u = progress(t);
    for (final unit in units) {
      final (gap, shape) = _timing(unit, u);
      for (final body in unit.pieces) {
        final (many, few, out) = (body.many, body.few, body.look);
        final left = _lerp(many.left, body.solidLeft, gap);
        final right = _lerp(many.right, body.solidRight, gap);
        out
          ..left = _lerp(left, few.left, shape) + body.offsets[0].at(t)
          ..right = _lerp(right, few.right, shape) + body.offsets[1].at(t)
          ..active = _lerp(many.active, few.active, shape)
          ..opacity = _lerp(many.opacity, few.opacity, shape)
          ..rLeft = _lerp(many.rLeft, few.rLeft, shape)
          ..rRight = _lerp(many.rRight, few.rRight, shape)
          ..fillet = _lerp(many.fillet, few.fillet, shape);
        final height = _lerp(many.height, few.height, shape);
        out.height = math.max(0.0, height + body.offsets[2].at(t));
        // A track bar's share means nothing: the bar keeps the share drawn.
        final drawnMany = unit.kind == _Kind.merge;
        final proxy = many.active > 0 && few.active > 0
            ? _lerp(many.proxy, few.proxy, shape)
            : height *
                  _lerp(
                    many.active > 0 || drawnMany ? many.share : few.share,
                    few.active > 0 || !drawnMany ? few.share : many.share,
                    shape,
                  );
        out.proxy = (proxy + body.offsets[3].at(t)).clamp(0.0, out.height);
      }
    }
    _apart(bodies);
  }

  /// How far [unit]'s gaps have closed, and how far it has turned from its
  /// [_Body.few] look (1) to its [_Body.many] look (0).
  (double, double) _timing(_Unit unit, double u) => unit.kind == _Kind.merge
      ? (_gap(u), _stage(u))
      : unit.kind == _Kind.split || direction == _Direction.split
      ? (unit.maxGap > 0 ? _gap(1 - u) : 1.0, _stage(1 - u))
      : direction == _Direction.same
      ? (1.0, 1 - _easeOutCubic.transform(u))
      : (1.0, 1 - _stage(u));

  Map<_Body, List<double>> _speedsAt(double t, double dt) {
    sample(t);
    final a = [for (final body in bodies) body.look.copy()];
    sample(t + dt);
    return {
      for (final (i, body) in bodies.indexed)
        body: [
          (body.look.left - a[i].left) / dt,
          (body.look.right - a[i].right) / dt,
          (body.look.height - a[i].height) / dt,
          (body.look.proxy - a[i].proxy) / dt,
        ],
    };
  }

  void retarget(_Layout next, double t) {
    final previous = layout!;
    final speeds = _speedsAt(t - _dt, _dt);
    if (!settled) {
      for (final body in bodies) {
        final look = body.look;
        body.key = (
          start: (look.left + next.spacing / 2) / next.extent,
          end: (look.right + next.spacing / 2) / next.extent,
        );
      }
    }
    final scaleNow = scaleAt(t);
    final scaleSpeed = (scaleNow - scaleAt(t - _dt)) / _dt;
    direction = next.length < previous.length
        ? _Direction.merge
        : next.length > previous.length
        ? _Direction.split
        : _Direction.same;
    layout = next;
    start = t;
    revision++;
    scaleFrom = scaleNow;
    scaleTo = next.peak;
    if (direction == _Direction.same) {
      scaleFrom = scaleNow > 0 ? scaleNow : next.peak;
      scaleTo = next.peak > 0 ? next.peak : scaleNow;
    }
    settled = false;
    _plan(next, speeds);
    for (final body in bodies) {
      for (final offset in body.offsets) {
        offset.kick(0, t);
      }
    }
    scaleOffset.kick(0, t);
    final paced = _speedsAt(t, _dt);
    for (final body in bodies) {
      final (had, pace) = (speeds[body]!, paced[body]!);
      for (var k = 0; k < 4; k++) {
        body.offsets[k].kick(had[k] - pace[k], t);
      }
    }
    scaleOffset.kick(scaleSpeed - (scaleAt(t + _dt) - scaleAt(t)) / _dt, t);
  }

  void _plan(_Layout next, Map<_Body, List<double>> speeds) {
    for (final body in bodies) {
      body.slot = -1;
    }
    final held = <int, List<_Body>>{};
    final open = <int>[];
    for (var j = 0; j < next.length; j++) {
      if (next.future[j]) {
        continue;
      }
      final members = [
        for (final body in bodies)
          if (body.slot == -1 && _within(body.key, next.keys[j])) body,
      ];
      for (final body in members) {
        body.slot = j;
      }
      if (members.isEmpty) {
        open.add(j);
      } else {
        held[j] = members..sort((a, b) => a.look.left.compareTo(b.look.left));
      }
    }
    final children = <_Body, List<int>>{};
    final fresh = <int>[];
    for (final j in open) {
      final parent = bodies
          .where(
            (body) =>
                (body.slot == -1 || held[body.slot]!.length == 1) &&
                _within(next.keys[j], body.key),
          )
          .firstOrNull;
      if (parent == null) {
        fresh.add(j);
      } else {
        (children[parent] ??= []).add(j);
      }
    }
    for (final MapEntry(key: parent, value: slots) in children.entries) {
      if (parent.slot != -1) {
        held.remove(parent.slot);
        slots
          ..add(parent.slot)
          ..sort();
      }
      final anchor = math.max(0, slots.indexOf(parent.slot));
      var (from, to) = (anchor, anchor + 1);
      while (from > 0 && slots[from - 1] == slots[from] - 1) {
        from--;
      }
      while (to < slots.length && slots[to] == slots[to - 1] + 1) {
        to++;
      }
      fresh.addAll([...slots.take(from), ...slots.skip(to)]);
      slots.removeRange(to, slots.length);
      slots.removeRange(0, from);
    }
    final planned = [
      for (final MapEntry(key: j, value: members) in held.entries)
        members.length > 1
            ? _merge(members, next.looks[j])
            : _single(members.single, next.looks[j]),
      for (final MapEntry(key: parent, value: slots) in children.entries)
        if (slots.length > 1)
          _split(parent, slots, next, speeds)
        else
          _single(parent..slot = slots.single, next.looks[slots.single]),
      for (final j in fresh)
        _single(
          _Body(next.keys[j], next.looks[j].flat())..slot = j,
          next.looks[j],
        ),
      for (final body in bodies)
        if (body.slot == -1) _single(body, body.look.flat()),
    ];
    for (final unit in planned) {
      for (final body in unit.pieces) {
        speeds[body] ??= const [0, 0, 0, 0];
      }
    }
    double leftOf(_Unit unit) =>
        unit.pieces.map((body) => body.look.left).reduce(math.min);
    units = planned..sort((a, b) => leftOf(a).compareTo(leftOf(b)));
    bodies = [for (final unit in units) ...unit.pieces];
  }

  _Unit _single(_Body body, _Look dst) {
    body
      ..many = dst.copy()
      ..few = body.look.copy()
      ..solidLeft = dst.left
      ..solidRight = dst.right;
    return _Unit([body]);
  }

  /// Packs [members] edge to edge around their middle, then turns the packed
  /// block into [dst], each member keeping its share of the width.
  _Unit _merge(List<_Body> members, _Look dst) {
    final looks = [for (final body in members) body.look];
    final packed = _pack(looks, looks.first.left, looks.last.right);
    final width = math.max(0.0, dst.right - dst.left);
    for (final (c, body) in members.indexed) {
      final (solid, from, to) = packed[c];
      body
        ..many = body.look.copy()
        ..few = (dst.copy()
          ..left = dst.left + width * from
          ..right = dst.left + width * to)
        ..solidLeft = solid
        ..solidRight = solid + _width(body.look);
    }
    return _Unit(members, _Kind.merge);
  }

  /// Cuts [parent] into slices that cover it exactly, one per slot, which
  /// then spread out to the slots: a merge run backwards.
  _Unit _split(
    _Body parent,
    List<int> slots,
    _Layout next,
    Map<_Body, List<double>> speeds,
  ) {
    final looks = [for (final j in slots) next.looks[j]];
    final packed = _pack(looks, looks.first.left, looks.last.right);
    final source = parent.look.copy();
    final speed = speeds[parent]!;
    final pieces = <_Body>[];
    for (final (c, j) in slots.indexed) {
      final (solid, from, to) = packed[c];
      final slice = source.copy()
        ..left = _lerp(source.left, source.right, from)
        ..right = _lerp(source.left, source.right, to);
      final body = c == 0 ? parent : _Body(next.keys[j], slice);
      body
        ..key = next.keys[j]
        ..slot = j
        ..look = slice
        ..many = looks[c].copy()
        ..few = slice.copy()
        ..solidLeft = solid
        ..solidRight = solid + _width(looks[c]);
      speeds[body] = [
        _lerp(speed[0], speed[1], from),
        _lerp(speed[0], speed[1], to),
        speed[2],
        speed[3],
      ];
      pieces.add(body);
    }
    return _Unit(pieces, _Kind.split);
  }

  static double _width(_Look look) => math.max(0.0, look.right - look.left);

  /// Where each of [looks] sits packed edge to edge, centred between [left]
  /// and [right], and the share of the packed width before and after it.
  static List<(double, double, double)> _pack(
    List<_Look> looks,
    double left,
    double right,
  ) {
    final total = looks.fold(0.0, (sum, look) => sum + _width(look));
    final start = (left + right - total) / 2;
    var cursor = start;
    final packed = <(double, double, double)>[];
    for (final (c, look) in looks.indexed) {
      final end = cursor + _width(look);
      packed.add(
        total > 1e-4
            ? (cursor, (cursor - start) / total, (end - start) / total)
            : (cursor, c / looks.length, (c + 1) / looks.length),
      );
      cursor = end;
    }
    return packed;
  }
}
