part of 'landing_path.dart';

const _railX = 26.0;
const _stroke = 3.0;
const _tail = 64.0;
const _probeTail = 30.0;

double _unit(double t) => t.clamp(0, 1);

/// Lengths run along the road; [from] and [to] are a ring's top and foot.
typedef _RoadStop = ({
  double y,
  double height,
  double ring,
  double from,
  double to,
});

@immutable
class _Road {
  _Road(this.hops, this.scale) {
    var top = 0.0;
    var length = 0.0;
    for (var index = 0; index <= hops + 1; index++) {
      final isEnd = index == 0 || index == hops + 1;
      final height = (isEnd ? 48 : (hops > 2 ? 66 : 78)) * scale;
      final ring = isEnd ? 16.5 : 24.0;
      final y = top + height / 2;
      if (stops.lastOrNull case final last?) {
        length += y - ring - last.y - last.ring;
      }
      final from = length;
      length += math.pi * ring;
      stops.add((y: y, height: height, ring: ring, from: from, to: length));
      top += height;
    }
  }

  final int hops;
  final double scale;
  final List<_RoadStop> stops = [];

  double get length => stops.last.to;

  double cutAt(int stop) => (stops[stop - 1].to + stops[stop].from) / 2;

  /// What the light runs through for the answer after [lit] hops.
  (double, double) wait(int lit) => (stops[lit].to, stops[lit + 1].to);

  Path between(double from, double to) {
    final path = Path();
    for (final (index, stop) in stops.indexed) {
      final start = math.max(from, stop.from) - stop.from;
      final end = math.min(to, stop.to) - stop.from;
      if (end > start) {
        final rect = Rect.fromCircle(
          center: Offset(_railX, stop.y),
          radius: stop.ring,
        );
        for (final side in const [1, -1]) {
          path.addArc(
            rect,
            -math.pi / 2 + side * start / stop.ring,
            side * (end - start) / stop.ring,
          );
        }
      }
      if (index + 1 == stops.length) {
        break;
      }
      final foot = stop.y + stop.ring - stop.to;
      final top = math.max(from, stop.to);
      final bottom = math.min(to, stops[index + 1].from);
      if (bottom > top) {
        path
          ..moveTo(_railX, foot + top)
          ..lineTo(_railX, foot + bottom);
      }
    }
    return path;
  }

  @override
  bool operator ==(Object other) =>
      other is _Road && other.hops == hops && other.scale == scale;

  @override
  int get hashCode => Object.hash(hops, scale);
}

@immutable
class _RoadLook {
  const _RoadLook({
    required this.road,
    required this.cut,
    required this.exit,
    required this.waiting,
    required this.isRunning,
    required this.isOpening,
    required this.isReached,
    required this.colors,
    required this.disc,
  });

  final _Road road;

  /// The stop the road is cut before, or -1.
  final int cut;
  final int exit;

  /// The hops lit so far by a running test, or -1.
  final int waiting;
  final bool isRunning;
  final bool isOpening;
  final bool isReached;
  final ColorScheme colors;
  final Color disc;

  bool isEnd(int index) => index == 0 || index == road.hops + 1;

  double litOf(int index, double head, double finish) => index == cut
      ? _unit(finish * 2.7)
      : !isRunning || cut != -1 && index > cut
      ? 0
      : _unit((head - road.stops[index].from) / 22);

  double growthOf(int index, double head) =>
      !isOpening || !isRunning || index == 0 || cut != -1 && index >= cut
      ? 1
      : 0.84 +
            0.16 *
                Curves.easeOutBack.transform(
                  _unit((head - road.stops[index].from) / _tail),
                );

  double shakeOf(int index, double finish) => index == cut && finish < 1
      ? 3 * math.sin(finish * math.pi * 6) * (1 - finish)
      : 0;

  Color markOf(int index, double lit) => lit < 0.5 || isEnd(index)
      ? colors.onSurfaceVariant
      : index == cut
      ? colors.onError
      : index == exit
      ? colors.onPrimary
      : colors.primary;

  @override
  bool operator ==(Object other) =>
      other is _RoadLook &&
      other.road == road &&
      other.cut == cut &&
      other.exit == exit &&
      other.waiting == waiting &&
      other.isRunning == isRunning &&
      other.isOpening == isOpening &&
      other.isReached == isReached &&
      other.colors == colors &&
      other.disc == disc;

  @override
  int get hashCode => Object.hash(
    road,
    cut,
    exit,
    waiting,
    isRunning,
    isOpening,
    isReached,
    colors,
    disc,
  );
}

class _RoadPainter extends CustomPainter {
  _RoadPainter(this.look, this.head, this.finish, this.light)
    : super(repaint: Listenable.merge([head, finish, light]));

  final _RoadLook look;
  final Animation<double> head;
  final Animation<double> finish;
  final ValueListenable<double?> light;

  final _paint = Paint();
  late Canvas _canvas;

  _Road get _road => look.road;

  void _draw(double from, double to, Color color, [double opacity = 1]) {
    if (to > from && opacity > 0) {
      _canvas.drawPath(
        _road.between(from, to),
        _paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke
          ..color = color.withValues(alpha: _unit(opacity)),
      );
    }
  }

  void _fill(Offset center, double radius, Color color) => _canvas.drawCircle(
    center,
    radius,
    _paint
      ..style = PaintingStyle.fill
      ..color = color,
  );

  void _drawLight(
    double at,
    double tail,
    double opacity,
    double from,
    double to,
  ) {
    const parts = 12;
    var under = 0.0;
    for (var part = 0; part < parts; part++) {
      final share = opacity * math.pow((part + 1) / parts, 2);
      // Laid over one another up to the head, since strokes end to end show
      // where they meet.
      _draw(
        math.max(from, at - tail + tail * part / parts),
        math.min(to, at),
        look.colors.primary,
        1 - (1 - share) / (1 - under),
      );
      under = share;
    }
  }

  void _drawHalo(double t) {
    if (!look.isReached || t <= 0 || t >= 1) {
      return;
    }
    final site = _road.stops.last;
    _canvas.drawCircle(
      Offset(_railX, site.y),
      site.ring + 10 * Curves.easeOutCubic.transform(t),
      _paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5 + 2.5 * (1 - t)
        ..color = look.colors.primary.withValues(alpha: 0.5 * (1 - t)),
    );
  }

  void _drawCut() {
    final before = _road.stops[look.cut - 1];
    final stop = _road.stops[look.cut];
    final at = _road.cutAt(look.cut);
    final red = look.litOf(look.cut, head.value, finish.value);
    final color = look.colors.error;
    _draw(stop.from, stop.to, look.colors.outlineVariant, 0.55 * (1 - red));
    if (red == 0) {
      return;
    }
    _canvas
      ..save()
      ..translate(look.shakeOf(look.cut, finish.value), 0);
    _draw(before.to, at, color, red);
    _fill(
      Offset(_railX, before.y + before.ring + at - before.to),
      4,
      color.withValues(alpha: red),
    );
    _draw(stop.from + 0.24 * (stop.to - stop.from), stop.to, color, 0.5 * red);
    _canvas.restore();
  }

  void _drawDisc(int index, double? shone) {
    final stop = _road.stops[index];
    final lit = look.litOf(index, head.value, finish.value);
    final center = Offset(_railX + look.shakeOf(index, finish.value), stop.y);
    final radius =
        (stop.ring - (look.isEnd(index) ? 4 : 5.5)) *
        look.growthOf(index, head.value);
    final glow = shone == null
        ? 0.0
        : _unit((shone - stop.from) / 34) * (1 - _unit((shone - stop.to) / 90));
    final color = index == look.cut ? look.colors.error : look.colors.primary;
    _fill(center, radius, look.disc);
    if (look.isEnd(index)) {
      _fill(center, radius, color.withValues(alpha: 0.24 * glow));
      return;
    }
    final isSolid = index == look.cut || index == look.exit;
    _fill(
      center,
      radius,
      color.withValues(alpha: (isSolid ? 1 : 0.16 + 0.2 * glow) * lit),
    );
    if (isSolid && glow > 0) {
      _fill(
        center,
        radius,
        look.colors.onPrimary.withValues(alpha: 0.18 * glow * lit),
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    _canvas = canvas;
    final colors = look.colors;
    final joined = head.value;
    final isCut = look.cut != -1;
    final at = light.value;
    if (!look.isRunning) {
      _draw(
        0,
        isCut ? _road.stops[look.cut - 1].to : _road.length,
        colors.outlineVariant,
      );
    } else {
      final kept = isCut
          ? math.min(joined, _road.stops[look.cut - 1].to)
          : joined;
      _draw(0, kept, colors.primary, 0.34);
      _draw(
        kept,
        joined,
        colors.primary,
        0.34 * (1 - _unit(finish.value * 2.7)),
      );
    }
    if (look.isRunning && !isCut) {
      _draw(joined, _road.length, colors.outlineVariant, 0.55);
    } else if (isCut) {
      _draw(
        _road.stops[look.cut].to,
        _road.length,
        colors.outlineVariant,
        look.isRunning ? 0.55 : 1,
      );
      _drawCut();
    }
    final fading = 1 - finish.value;
    double? shone;
    if (look.isRunning && !isCut) {
      if (at != null && look.waiting == -1) {
        shone = at;
        _drawLight(at, _tail, 1, 0, _road.length);
        _drawHalo((at - _road.length) / _tail);
      } else if (at != null) {
        final (from, to) = _road.wait(look.waiting);
        _drawLight(at, _probeTail, 1, from, to);
      }
      _drawHalo(finish.value);
    }
    if (look.isRunning && look.isOpening) {
      _drawLight(joined, _tail, fading, 0, joined);
      shone ??= isCut || fading == 0 ? null : joined;
    }
    for (var index = 0; index < _road.stops.length; index++) {
      _drawDisc(index, shone);
    }
  }

  @override
  bool shouldRepaint(_RoadPainter oldDelegate) => oldDelegate.look != look;
}
