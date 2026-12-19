part of 'usage_bars.dart';

/// Per bar at k * [_stride]: left, right, the TL, TR, BL and BR radii, its
/// box's left and right, its seam's join to the next bar and fillet.
const _stride = 10;

final class _Scratch {
  final paint = Paint();
  final path = Path();
  var edges = Float64List(0);

  void fit(int count) {
    if (edges.length < count * _stride) {
      edges = Float64List(count * 2 * _stride);
    }
  }
}

/// 1 once the seam is half a bridge wide: the facing corners square off.
double _bridge(_Look a, _Look b) =>
    (2 - 2 * (b.left - a.right) / _maxBridgeGap).clamp(0.0, 1.0) * _cover(a, b);

/// 1 once the seam has closed: the two bars are cut from one box.
double _join(_Look a, _Look b) =>
    (1 - 2 * (b.left - a.right) / _maxBridgeGap).clamp(0.0, 1.0) * _cover(a, b);

/// None beside a bar of no height, all between slices of one height.
double _cover(_Look a, _Look b) {
  final r = math.max(
    math.min(a.rRight, a.height / 2),
    math.min(b.rLeft, b.height / 2),
  );
  return (math.min(a.height, b.height) / math.max(2 * r, 1e-3)).clamp(0, 1);
}

double _step(_Look a, _Look b) {
  final (tall, short) = a.height >= b.height ? (a, b) : (b, a);
  return math.min(
    math.min(tall.fillet, (tall.height - short.height) / 2),
    math.max(0.0, short.right - short.left) / 2,
  );
}

(double, double) _facing(_Look look, _Look? other, double r, double b) {
  if (other == null) {
    return (r, r);
  }
  final bottom = r * (1 - b);
  return (
    bottom,
    other.height >= look.height
        ? bottom
        : _lerp(r, math.min(r, _step(look, other)), b),
  );
}

/// Draws [bars] from this frame alone; joined bars share one rounded box.
void _paintBars(
  Canvas canvas,
  _Scratch scratch,
  List<_Body> bars,
  Size size, {
  required int? picked,
  required Color proxy,
  required Color direct,
  required Color track,
}) {
  final n = bars.length;
  scratch.fit(n);
  final (e, steps, paint) = (scratch.edges, scratch.path, scratch.paint);
  final bottom = size.height;
  _shape(e, bars);
  final m = canvas.getTransform();
  final aligned = m[1] == 0 && m[4] == 0 && m[0] > 0;
  double cut(double x) =>
      aligned ? ((x * m[0] + m[12]).roundToDouble() - m[12]) / m[0] : x;
  double dim(_Body body) =>
      picked == null || picked == body.slot ? 1 : _BarsPainter._dimmed;
  // Columns drawn apart blend their antialiasing, so alike ones draw once.
  bool alike(_Body a, _Body b) =>
      a.look.height == b.look.height &&
      a.look.opacity == b.look.opacity &&
      a.look.active == b.look.active &&
      a.look.proxy == b.look.proxy &&
      dim(a) == dim(b);
  var (from, k) = (-1.0, 0);
  while (k < n) {
    var last = k;
    while (last + 1 < n &&
        e[last * _stride + 8] >= 1 &&
        alike(bars[last], bars[last + 1])) {
      last++;
    }
    final (look, i, j) = (bars[k].look, k * _stride, last * _stride);
    final join = last + 1 < n ? e[j + 8] : 0.0;
    final mid = join > 0 ? (e[j + 1] + e[j + _stride]) / 2 : 0.0;
    final to = join > 0 ? _lerp(mid, cut(mid), join) : size.width + 1;
    final alpha = look.opacity * dim(bars[k]);
    final top = bottom - look.height;
    if (alpha > 0 && look.height > 0) {
      final box = Rect.fromLTRB(e[i + 6], top, e[i + 7], bottom);
      final shape = RSuperellipse.fromRectAndCorners(
        box,
        topLeft: Radius.circular(e[i + 2]),
        topRight: Radius.circular(e[i + 3]),
        bottomLeft: Radius.circular(e[i + 4]),
        bottomRight: Radius.circular(e[i + 5]),
      );
      steps.reset();
      var stepped = false;
      if (k > 0 && e[i - 1] > 0.01 && look.height < bars[k - 1].look.height) {
        _fillet(steps, from, top, e[i - 1], bottom);
        stepped = true;
      }
      if (e[j + 9] > 0.01 && look.height < bars[last + 1].look.height) {
        _fillet(steps, to, top, -e[j + 9], bottom);
        stepped = true;
      }
      final (l, r) = (math.max(from, box.left), math.min(to, box.right));
      final split = look.proxy == 0
          ? bottom + 1
          : look.proxy == look.height
          ? -1.0
          : bottom - look.proxy;
      final tone = Color.lerp(track, direct, look.active)!.a * alpha;
      // A fillet overlaps its bar, so a translucent one fills opaque in a layer.
      final layered = stepped && tone < 1;
      Color ink(Color color) {
        final mixed = Color.lerp(track, color, look.active)!;
        return mixed.withValues(alpha: layered ? 1 : mixed.a * alpha);
      }

      if (layered) {
        canvas.saveLayer(
          Rect.fromLTRB(l - 1, -1, r + 1, bottom + 1),
          Paint()..color = Color.fromRGBO(0, 0, 0, tone),
        );
      }
      _fill(
        canvas,
        paint,
        shape,
        stepped ? steps : null,
        Rect.fromLTRB(l, top, r, bottom),
        split,
        (ink(direct), ink(proxy)),
        cutLeft: from > box.left,
        cutRight: to < box.right,
        width: size.width,
      );
      if (layered) {
        canvas.restore();
      }
    }
    (from, k) = (join > 0 ? to : -1.0, last + 1);
  }
}

void _shape(Float64List e, List<_Body> bars) {
  final n = bars.length;
  for (var k = 0; k < n; k++) {
    final (look, i) = (bars[k].look, k * _stride);
    final prev = k > 0 ? bars[k - 1].look : null;
    final next = k + 1 < n ? bars[k + 1].look : null;
    final before = prev == null ? 0.0 : _bridge(prev, look);
    final after = next == null ? 0.0 : _bridge(look, next);
    final (bl, tl) = _facing(look, prev, look.rLeft, before);
    final (br, tr) = _facing(look, next, look.rRight, after);
    final join = next == null ? 0.0 : _join(look, next);
    e
      ..[i] = prev == null
          ? look.left
          : look.left - before * (look.left - prev.right) / 2
      ..[i + 1] = next == null
          ? look.right
          : look.right + after * (next.left - look.right) / 2
      ..[i + 2] = tl
      ..[i + 3] = tr
      ..[i + 4] = bl
      ..[i + 5] = br
      ..[i + 8] = join
      ..[i + 9] = next == null ? 0 : join * _step(look, next);
  }
  for (var k = 0; k < n; k++) {
    final (i, j) = (k * _stride, (k - 1) * _stride);
    final t = k > 0 ? e[j + 8] : 0.0;
    e
      ..[i + 6] = k > 0 ? _lerp(e[i], e[j + 6], t) : e[i]
      ..[i + 2] = k > 0 ? _lerp(e[i + 2], e[j + 2], t) : e[i + 2]
      ..[i + 4] = k > 0 ? _lerp(e[i + 4], e[j + 4], t) : e[i + 4];
  }
  for (var k = n - 1; k >= 0; k--) {
    final (i, j) = (k * _stride, (k + 1) * _stride);
    final t = k + 1 < n ? e[i + 8] : 0.0;
    e
      ..[i + 7] = k + 1 < n ? _lerp(e[i + 1], e[j + 7], t) : e[i + 1]
      ..[i + 3] = k + 1 < n ? _lerp(e[i + 3], e[j + 3], t) : e[i + 3]
      ..[i + 5] = k + 1 < n ? _lerp(e[i + 5], e[j + 5], t) : e[i + 5];
  }
}

/// Fills [column] of [shape] and [steps] with the settled chart's commands.
void _fill(
  Canvas canvas,
  Paint paint,
  RSuperellipse shape,
  Path? steps,
  Rect column,
  double split,
  (Color, Color) inks, {
  required bool cutLeft,
  required bool cutRight,
  required double width,
}) {
  final Rect(:left, :top, :right, :bottom) = column;
  final (upper, lower) = (split > -1, split < bottom + 1);
  final joined = cutLeft || cutRight;
  if (upper != lower && !joined && steps == null) {
    canvas.drawRSuperellipse(shape, paint..color = upper ? inks.$1 : inks.$2);
    return;
  }
  // Antialiased fills meeting inside a device pixel would leave a pale seam.
  final exact = upper && lower && !joined;
  final (l, t, r, b) = (
    cutLeft || exact ? left : -1.0,
    exact ? top : -1.0,
    cutRight || exact ? right : width + 1,
    exact ? bottom : bottom + 1,
  );
  canvas
    ..save()
    ..clipRSuperellipse(shape);
  paint.isAntiAlias = !joined;
  if (upper) {
    canvas.drawRect(
      Rect.fromLTRB(l, t, r, lower ? split : b),
      paint..color = inks.$1,
    );
  }
  if (lower) {
    canvas.drawRect(
      Rect.fromLTRB(l, upper ? split : t, r, b),
      paint..color = inks.$2,
    );
  }
  paint.isAntiAlias = true;
  canvas.restore();
  if (steps == null) {
    return;
  }
  for (final (y0, y1, color) in [
    (-1.0, split, inks.$1),
    (split, bottom + 1, inks.$2),
  ]) {
    if (y1 > y0) {
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(left, y0, right, y1), doAntiAlias: false)
        ..drawPath(steps, paint..color = color)
        ..restore();
    }
  }
}

/// A fillet of [size] against the step at [x], leftward when negative.
void _fillet(Path path, double x, double y, double size, double bottom) {
  final (f, depth) = (size.abs(), math.min(size.abs(), bottom - y));
  final (side, past) = size < 0 ? (x - f, x + 1) : (x + f, x - 1);
  path
    ..moveTo(past, y + depth)
    ..lineTo(side, y + depth)
    ..lineTo(side, y)
    ..conicTo(x, y, x, y - f, math.sqrt1_2)
    ..lineTo(past, y - f)
    ..close();
}
