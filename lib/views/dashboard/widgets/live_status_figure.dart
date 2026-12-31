import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:prism_ui/shapes/shapes.dart'
    show CornerRounding, RoundedPolygon;

import 'live_status.dart';
import 'live_status_card.dart';

/// The one color family a run card is drawn in.
enum FigureTone {
  on,
  off,
  pending,
  failed,
  stopped;

  Color groundOf(ColorScheme scheme, Color neutral) => switch (this) {
    on => scheme.successContainer,
    off || pending => neutral,
    failed => scheme.warningContainer,
    stopped => scheme.errorContainer,
  };

  Color _inkOf(ColorScheme scheme) => switch (this) {
    on => scheme.onSuccessContainer,
    off => scheme.onSurfaceVariant,
    pending => scheme.onSurface,
    failed => scheme.onWarningContainer,
    stopped => scheme.error,
  };

  Color dotOf(ColorScheme scheme, Color neutral) => switch (this) {
    on => scheme.successFill,
    off => Color.lerp(neutral, scheme.onSurfaceVariant, 0.36)!,
    pending => scheme.primary,
    failed => scheme.warningFill,
    stopped => scheme.errorFill,
  };

  Color markInkOf(ColorScheme scheme) => switch (this) {
    on => scheme.success,
    off => scheme.onSurfaceVariant,
    pending => scheme.onSurface,
    failed => scheme.warning,
    stopped => scheme.error,
  };
}

enum FigureArt {
  proxy,
  tunnel(growth: 0.16, pivot: Offset(212, 78)),
  core(growth: 0.16, pivot: Offset(206, 78)),
  wifi;

  const FigureArt({this.growth = 0, this.pivot = Offset.zero});

  final double growth;
  final Offset pivot;

  LiveStatusLanding landingOf(
    FigureTone tone,
    ColorScheme scheme,
    Color neutral, {
    required bool tall,
  }) {
    final look = _Look.of(tone, scheme, neutral);
    final failed = tone == FigureTone.failed;
    return LiveStatusLanding(
      look.hole,
      main: look.main,
      parts: switch (this) {
        proxy => _ProxyPainter.mainOf(look),
        tunnel when failed => _TunnelPainter.mark,
        tunnel => _TunnelPainter.boltPart,
        core when failed => _CorePainter.mark,
        core => _CorePainter.core,
        wifi => _WifiPainter.dot,
      },
      outline: this == tunnel && !failed ? _TunnelPainter.boltOutline : null,
      growth: growth,
      pivot: pivot,
      tall: tall,
    );
  }
}

LiveStatusPart _rod(Offset a, Offset b, double stroke) => (
  center: (a + b) / 2,
  size: Size((b - a).distance + stroke, stroke),
  corner: stroke / 2,
  turn: (b - a).direction,
);

LiveStatusPart _square(Offset center, double side, double corner) =>
    (center: center, size: Size.square(side), corner: corner, turn: 0);

/// How far a picture has turned: its three steps of color, where the proxy's
/// pills lie, how wide the failed one breaks and how far the chip's lines are
/// cut off.
@immutable
class _Look {
  const _Look({
    required this.main,
    required this.mid,
    required this.soft,
    required this.hole,
    required this.cut,
    required this.streak,
    required this.shifts,
    required this.gap,
  });

  factory _Look.of(FigureTone tone, ColorScheme scheme, Color neutral) {
    final ground = tone.groundOf(scheme, neutral);
    final off = tone == FigureTone.off;
    // An off picture steps up from its ground, never down into gray.
    final main = off
        ? SurfaceLevel.floatingOf(scheme).colorOf(scheme)
        : tone.dotOf(scheme, neutral);
    final (mid, soft) = switch (tone) {
      FigureTone.on || FigureTone.failed => (0.45, 0.2),
      FigureTone.off => (0.72, 0.42),
      FigureTone.pending => (0.26, 0.12),
      FigureTone.stopped => (0.45, 0.3),
    };
    return _Look(
      main: main,
      mid: Color.lerp(ground, main, mid)!,
      soft: Color.lerp(ground, main, off ? 0.42 : soft)!,
      hole: ground,
      cut: tone == FigureTone.stopped ? 30 : 0,
      streak: switch (tone) {
        FigureTone.on || FigureTone.pending => 0.6,
        _ => 0,
      },
      shifts: switch (tone) {
        FigureTone.off => (60, 72, 55),
        FigureTone.failed => (30, 0, 23),
        _ => (0, 0, 0),
      },
      gap: tone == FigureTone.failed ? 56 : 0,
    );
  }

  final Color main;
  final Color mid;
  final Color soft;
  final Color hole;
  final double cut;
  final double streak;
  final (double, double, double) shifts;
  final double gap;

  static _Look lerp(_Look a, _Look b, double t) => _Look(
    main: Color.lerp(a.main, b.main, t)!,
    mid: Color.lerp(a.mid, b.mid, t)!,
    soft: Color.lerp(a.soft, b.soft, t)!,
    hole: Color.lerp(a.hole, b.hole, t)!,
    cut: lerpDouble(a.cut, b.cut, t)!,
    streak: lerpDouble(a.streak, b.streak, t)!,
    shifts: (
      lerpDouble(a.shifts.$1, b.shifts.$1, t)!,
      lerpDouble(a.shifts.$2, b.shifts.$2, t)!,
      lerpDouble(a.shifts.$3, b.shifts.$3, t)!,
    ),
    gap: lerpDouble(a.gap, b.gap, t)!,
  );

  @override
  bool operator ==(Object other) =>
      other is _Look &&
      main == other.main &&
      mid == other.mid &&
      soft == other.soft &&
      hole == other.hole &&
      cut == other.cut &&
      streak == other.streak &&
      shifts == other.shifts &&
      gap == other.gap;

  @override
  int get hashCode =>
      Object.hash(main, mid, soft, hole, cut, streak, shifts, gap);
}

class _LookTween extends Tween<_Look> {
  _LookTween(_Look look) : super(end: look);

  @override
  _Look lerp(double t) => _Look.lerp(begin!, end!, t);
}

/// One figure over one flat picture. A name takes the figure's place where
/// there is nothing to count.
class LiveStatusFigureHero extends StatelessWidget {
  const LiveStatusFigureHero({
    super.key,
    required this.art,
    required this.tone,
    required this.neutral,
    required this.label,
    required this.value,
    this.named = false,
  });

  final FigureArt art;
  final FigureTone tone;
  final Color neutral;
  final String label;
  final String value;
  final bool named;

  static const _nameWidth = 106.0;
  static const _figureWidth = 176.0;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final ink = tone._inkOf(scheme);
    final figure = named
        ? Padding(
            padding: const EdgeInsets.only(top: 6),
            child: SizedBox(
              width: _nameWidth,
              child: Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.title3
                    .of(context, emphasized: true)
                    .copyWith(color: ink),
              ),
            ),
          )
        : ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _figureWidth),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: AppTextStyle.custom(
                  context,
                  size: 52,
                  leading: 56,
                  weight: FontWeight.w700,
                ).toTabular.copyWith(color: ink, letterSpacing: -1),
              ),
            ),
          );
    return ClipRSuperellipse(
      borderRadius: AppRadius.all(liveStatusHeroCorner),
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: TweenAnimationBuilder<_Look>(
              tween: _LookTween(_Look.of(tone, scheme, neutral)),
              duration: context.motionDuration(liveStatusTurn),
              curve: liveStatusTurnCurve,
              builder: (_, look, _) =>
                  _Picture(art: art, tone: tone, look: look),
            ),
          ),
          Positioned(
            left: 20,
            top: 16,
            right: 20,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.footnote
                        .of(context, emphasized: true)
                        .copyWith(color: ink),
                  ),
                  figure,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Picture extends StatefulWidget {
  const _Picture({required this.art, required this.tone, required this.look});

  final FigureArt art;
  final FigureTone tone;
  final _Look look;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture>
    with SingleTickerProviderStateMixin {
  final _seconds = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(
    (elapsed) => _seconds.value =
        elapsed.inMicroseconds / Duration.microsecondsPerSecond,
  );

  bool get _moves =>
      !context.disableAnimations &&
      switch (widget.art) {
        FigureArt.proxy =>
          widget.tone == FigureTone.on || widget.tone == FigureTone.pending,
        FigureArt.tunnel || FigureArt.core => widget.tone == FigureTone.pending,
        FigureArt.wifi => false,
      };

  void _sync() {
    if (_moves == _ticker.isActive) return;
    if (_moves) {
      _ticker.start();
    } else {
      _ticker.stop();
      _seconds.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Picture oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final painter = switch (widget.art) {
      FigureArt.proxy => _ProxyPainter.new,
      FigureArt.tunnel => _TunnelPainter.new,
      FigureArt.core => _CorePainter.new,
      FigureArt.wifi => _WifiPainter.new,
    };
    return CustomPaint(
      painter: painter((
        art: widget.art,
        look: widget.look,
        failed: widget.tone == FigureTone.failed,
        waits: _moves,
        awaited: LiveStatusArrival.maybeOf(context)?.awaited ?? false,
      ), _seconds),
    );
  }
}

RSuperellipse superellipseOf(Rect rect, double corner) =>
    RSuperellipse.fromRectAndRadius(rect, Radius.circular(corner));

void drawLiveStatusParts(
  Canvas canvas,
  List<LiveStatusPart> parts,
  Paint paint,
) {
  for (final (:center, :size, :corner, :turn) in parts) {
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(turn)
      ..drawRSuperellipse(
        superellipseOf(
          Rect.fromCenter(
            center: Offset.zero,
            width: size.width,
            height: size.height,
          ),
          corner,
        ),
        paint,
      )
      ..restore();
  }
}

/// The main part is left out while [awaited], still on its way.
typedef _Scene = ({
  FigureArt art,
  _Look look,
  bool failed,
  bool waits,
  bool awaited,
});

/// Paints a picture drawn for the resting hero. In a taller one it stays in the
/// middle and grows by up to [FigureArt.growth].
abstract class _FigurePainter extends CustomPainter {
  const _FigurePainter(this.scene, this.seconds) : super(repaint: seconds);

  final _Scene scene;
  final ValueNotifier<double> seconds;

  _Look get look => scene.look;

  static const _lap = 1.5;
  static const _peak = 0.4;

  void paintFigure(Canvas canvas);

  /// A part's paint, which waiting lights in turn, [delay] seconds in.
  Paint lit(Color color, double delay) {
    if (!scene.waits) return Paint()..color = color;
    final at = ((seconds.value - delay) / _lap) % 1;
    final rise = at < _peak ? at / _peak : (1 - at) / (1 - _peak);
    final share = 0.35 + 0.65 * Curves.easeInOut.transform(rise);
    return Paint()..color = Color.lerp(look.hole, color, share)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final spare = size.height - liveStatusHeroHeight;
    final FigureArt(:growth, :pivot) = scene.art;
    final scale = liveStatusFigureScale(size.height, growth);
    canvas
      ..save()
      ..translate(pivot.dx, pivot.dy + spare / 2)
      ..scale(scale)
      ..translate(-pivot.dx, -pivot.dy);
    paintFigure(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FigurePainter oldDelegate) =>
      oldDelegate.scene != scene;
}

/// Three pills on one slant. On, a streak runs along each; off, they draw back
/// to the edge; failed, the middle one is broken.
class _ProxyPainter extends _FigurePainter {
  const _ProxyPainter(super.scene, super.seconds);

  static const _main = Offset(196, 122);
  static const _mainLength = 150.0;
  static const _broken = 26.0;
  static const _stroke = 34.0;

  static List<LiveStatusPart> mainOf(_Look look) {
    final from = _main + _slant * look.shifts.$2;
    LiveStatusPart rod(double a, double b) =>
        _rod(from + _slant * a, from + _slant * b, _stroke);
    return look.gap == 0
        ? [rod(0, _mainLength)]
        : [rod(0, _broken), rod(_broken + look.gap, _mainLength)];
  }

  static const _slant = Offset(0.866, -0.5);
  static const _dash = 22.0;
  static const _pitch = 120.0;

  @override
  void paintFigure(Canvas canvas) {
    final (first, second, third) = look.shifts;
    _pill(canvas, const Offset(150, 196), 190, look.soft, first, 46, 2.3);
    if (!scene.awaited) {
      _pill(
        canvas,
        _main,
        _mainLength,
        look.main,
        second,
        72,
        1.5,
        gap: look.gap,
      );
    }
    _pill(canvas, const Offset(238, 52), 120, look.mid, third, 98, 1.9);
  }

  void _pill(
    Canvas canvas,
    Offset start,
    double length,
    Color color,
    double shift,
    double lead,
    double lap, {
    double gap = 0,
  }) {
    final from = start + _slant * shift;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = _stroke
      ..color = color;
    void line(double a, double b) =>
        canvas.drawLine(from + _slant * a, from + _slant * b, stroke);
    if (gap > 0) {
      line(0, _broken);
      line(_broken + gap, length);
      return;
    }
    line(0, length);
    if (look.streak == 0) return;
    stroke
      ..strokeWidth = 12
      ..color = Color.lerp(color, look.hole, look.streak)!;
    final phase = (lead + seconds.value / lap * _pitch) % _pitch;
    for (var at = phase - _pitch; at < length; at += _pitch) {
      final a = math.max(0.0, at);
      final b = math.min(length, at + _dash);
      if (b > a) line(a, b);
    }
  }
}

/// The TUN's glyph in outline, large, one part in each of the three steps.
class _TunnelPainter extends _FigurePainter {
  const _TunnelPainter(super.scene, super.seconds);

  static final boltPart = [_square(const Offset(253, 108), 0, 0)];

  static final boltOutline = RoundedPolygon.fromVertices(
    const [
      10.66, -36.08, 3.69, -7.79, 28.7, -7.79, //
      -10.66, 36.08, -3.69, 7.79, -28.7, 7.79,
    ],
    perVertexRounding: const [
      CornerRounding(radius: 1.27),
      CornerRounding(radius: 1.61),
      CornerRounding(radius: 2.27),
      CornerRounding(radius: 1.27),
      CornerRounding(radius: 1.61),
      CornerRounding(radius: 2.27),
    ],
    centerX: 0,
    centerY: 0,
  );

  static final mark = [
    _rod(const Offset(255, 84), const Offset(255, 110), 16),
    _square(const Offset(255, 137), 18, 9),
  ];

  static const _plate = GlyphPath(
    'M263 59V52Q263 22 233 22H187Q157 22 157 52V98Q157 128 187 128H196',
  );
  static const _port = GlyphPath(
    'M181.2 86.6Q177 86.6 177 82.4V67Q177 62.8 181.2 62.8H187.5'
    'Q189.6 62.8 189.6 60.7V51.6Q189.6 47.4 193.8 47.4H209.2'
    'Q213.4 47.4 213.4 51.6V60.7Q213.4 62.8 215.5 62.8H221.8'
    'Q226 62.8 226 67V82.4Q226 86.6 221.8 86.6Z',
  );
  static const _bolt = GlyphPath(
    'M262.44 76.86Q263.66 71.92 260.26 75.7L227.7 112.01'
    'Q224.3 115.79 229.38 115.79H247.26Q249.31 115.79 248.82 117.78'
    'L243.56 139.14Q242.34 144.08 245.74 140.3L278.3 103.99'
    'Q281.7 100.21 276.62 100.21H258.74Q256.69 100.21 257.18 98.22Z',
  );

  @override
  void paintFigure(Canvas canvas) {
    canvas
      ..drawPath(
        _plate.path,
        lit(look.soft, 0)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 17,
      )
      ..drawPath(_port.path, lit(look.mid, 0.2));
    if (scene.awaited) return;
    final mark = lit(look.main, 0.4);
    if (!scene.failed) {
      canvas.drawPath(_bolt.path, mark);
      return;
    }
    drawLiveStatusParts(canvas, _TunnelPainter.mark, mark);
  }
}

/// A chip and its lines, one part in each of the three steps. Its core stays
/// lit while the rest waits, stopped its lines come off, and failed the core
/// is an exclamation mark.
class _CorePainter extends _FigurePainter {
  const _CorePainter(super.scene, super.seconds);

  static final core = [_square(_center, 32, 11)];
  static final mark = [
    _rod(const Offset(206, 60), const Offset(206, 80), 13),
    _square(const Offset(206, 97.5), 14, 7),
  ];

  static const _center = Offset(206, 78);
  static const _lines = [
    GlyphPath('M250 50H256Q261 50 264.5 46.5L276.5 34.5Q280 31 285 31H340'),
    GlyphPath('M254 78H340'),
    GlyphPath(
      'M250 106H256Q261 106 264.5 109.5L276.5 121.5Q280 125 285 125H340',
    ),
  ];

  @override
  void paintFigure(Canvas canvas) {
    final line = lit(look.soft, 0.4)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 15;
    for (final path in _lines) {
      canvas.drawPath(path.path.shift(Offset(look.cut, 0)), line);
    }
    canvas.drawRSuperellipse(
      superellipseOf(Rect.fromCircle(center: _center, radius: 42), 29),
      lit(look.mid, 0.2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 17,
    );
    if (scene.awaited) return;
    drawLiveStatusParts(
      canvas,
      scene.failed ? mark : core,
      Paint()..color = look.main,
    );
  }
}

class _WifiPainter extends _FigurePainter {
  const _WifiPainter(super.scene, super.seconds);

  static final dot = [_square(_center, 24, 12)];

  static const _center = Offset(204, 131);

  @override
  void paintFigure(Canvas canvas) {
    void arc(double radius, Color color) => canvas.drawArc(
      Rect.fromCircle(center: _center, radius: radius),
      -math.pi * 3 / 4,
      math.pi / 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 18
        ..color = color,
    );
    arc(94, look.soft);
    arc(65, look.mid);
    arc(36, look.main);
    if (scene.awaited) return;
    drawLiveStatusParts(canvas, dot, Paint()..color = look.main);
  }
}
