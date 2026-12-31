import 'dart:math' as math;

import 'package:fl_clash/ui/percent_ring.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:prism_ui/shapes/shapes.dart' hide Cubic;

import 'live_status.dart';
import 'live_status_card.dart';
import 'live_status_figure.dart';
import 'live_status_route.dart';

// Around a card, for the shadow in the picture of one that moves behind.
const liveStatusShadowRoom = 40.0;

double _share(double value, double from, double to) =>
    ((value - from) / (to - from)).clamp(0.0, 1.0);

double _mix(double a, double b, double t) => a + (b - a) * t;

/// The button's parts get to the card's before the card itself does.
double _soon(double value) {
  final left = 1 - _share(value, 0, 0.8);
  return 1 - left * left;
}

/// Where the front card is, [rise] of the way from the button to its place. The
/// [button] is told from the top left corner of the card at its resting height,
/// which grows about its center where it is [centered], and [behind] how far
/// the card has gone behind another, where it scales as a whole. It [joins]
/// where the button's fill turns into the picture's main part.
typedef LiveStatusFlight = ({
  double rise,
  Rect button,
  bool centered,
  LiveStatusLook look,
  LiveStatusLanding landing,
  double bottomHeight,
  double behind,
  bool joins,
});

extension LiveStatusFlightGeometry on LiveStatusFlight {
  /// How much of the card's own content shows.
  double get shown => _mix(_share(rise, 0.3, 0.65), 1, behind);

  /// What takes a card of [size] from its rest to where it is on its way, and
  /// its shape before that, where a point of the page is [unit] long.
  ({Matrix4 transform, RSuperellipse shape, double unit}) placeIn(Size size) {
    final from = button.center.translate(
      0,
      centered ? (size.height - liveStatusCardHeight) / 2 : 0,
    );
    final width = math.max(8.0, _mix(button.width, size.width, rise));
    final scale = width / size.width;
    final height = math.max(
      8.0,
      _mix(_mix(button.height, size.height, rise), size.height * scale, behind),
    );
    final corner =
        Offset.lerp(from, size.center(Offset.zero), rise)! -
        Offset(width, height) / 2;
    final left = 1 - rise.clamp(0.0, 1.0);
    return (
      transform: Matrix4.translationValues(corner.dx, corner.dy, 0)
        ..scaleByDouble(scale, scale, 1, 1),
      shape: superellipseOf(
        Offset.zero & Size(size.width, height / scale),
        math.min(width, height) /
            scale *
            _mix(AppCorner.alert / size.shortestSide, 0.5, left * left),
      ),
      unit: 1 / scale,
    );
  }
}

/// Lays a card out at its resting place, an opened one as tall as the placement
/// allows, and moves it. Spanning the page, it is touched wherever it is drawn.
class LiveStatusCardFlow extends FlowDelegate {
  const LiveStatusCardFlow(this.placement, this.pose, this.flight);

  final DeckPlacement placement;
  final Matrix4 pose;
  final LiveStatusFlight? flight;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tightFor(
        width: placement.front.width + liveStatusShadowRoom * 2,
      ).copyWith(maxHeight: placement.maxHeight + liveStatusShadowRoom * 2);

  @override
  void paintChildren(FlowPaintingContext context) {
    final box = Offset.zero & context.getChildSize(0)!;
    const room = liveStatusShadowRoom;
    final card = box.deflate(room).size;
    final front = placement.front;
    final middle = placement.growDown
        ? front.topCenter.translate(0, card.height / 2)
        : front.center;
    final transform = Matrix4.translationValues(middle.dx, middle.dy, 0)
      ..multiply(pose)
      ..translateByDouble(-card.width / 2, -card.height / 2, 0, 1);
    if (flight case final flight?) {
      transform.multiply(flight.placeIn(card).transform);
    }
    transform.translateByDouble(-room, -room, 0, 1);
    context.paintChild(0, transform: transform);
  }

  @override
  bool shouldRelayout(LiveStatusCardFlow oldDelegate) =>
      oldDelegate.placement != placement;

  @override
  bool shouldRepaint(LiveStatusCardFlow oldDelegate) =>
      oldDelegate.pose != pose || oldDelegate.flight != flight;
}

class LiveStatusCardShape extends CustomClipper<Path> {
  const LiveStatusCardShape(this.flight);

  final LiveStatusFlight? flight;

  @override
  Path getClip(Size size) {
    final card = (Offset.zero & size).deflate(liveStatusShadowRoom);
    return Path()..addRSuperellipse(
      flight?.placeIn(card.size).shape.shift(card.topLeft) ??
          superellipseOf(card, AppCorner.alert),
    );
  }

  @override
  bool shouldReclip(LiveStatusCardShape oldClipper) =>
      oldClipper.flight != flight;
}

enum LiveStatusFlightSlot { card, glyph, number }

/// A card on its ground. In [flight] the button's fill stays in sight and
/// comes down to the picture's main part, the hero and the card opening
/// behind it; the card itself is only drawn at another size, never laid out.
class LiveStatusFlightBox
    extends
        SlottedMultiChildRenderObjectWidget<LiveStatusFlightSlot, RenderBox> {
  const LiveStatusFlightBox({
    super.key,
    required this.flight,
    required this.color,
    required this.shadows,
    required this.child,
  });

  final LiveStatusFlight? flight;
  final Color color;
  final List<BoxShadow> shadows;
  final Widget child;

  @override
  Iterable<LiveStatusFlightSlot> get slots => LiveStatusFlightSlot.values;

  @override
  Widget? childForSlot(LiveStatusFlightSlot slot) {
    final look = flight?.look;
    return switch (slot) {
      LiveStatusFlightSlot.card => child,
      LiveStatusFlightSlot.glyph => look?.glyph,
      LiveStatusFlightSlot.number => look?.number,
    };
  }

  @override
  RenderLiveStatusFlight createRenderObject(BuildContext context) =>
      RenderLiveStatusFlight(flight, color, shadows);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderLiveStatusFlight renderObject,
  ) {
    renderObject
      ..flight = flight
      ..color = color
      ..shadows = shadows;
  }
}

class RenderLiveStatusFlight extends RenderBox
    with SlottedContainerRenderObjectMixin<LiveStatusFlightSlot, RenderBox> {
  RenderLiveStatusFlight(this._flight, this._color, this._shadows);

  static const _inset = 8.0;
  static const _glyphGap = 8.0;
  static const _heroRing = 152.0;
  static const _ringSide = 132.0;
  static const _heroMiddle = liveStatusHeroHeight / 2;

  LiveStatusFlight? _flight;
  set flight(LiveStatusFlight? value) {
    if (value == _flight) return;
    _flight = value;
    markNeedsPaint();
  }

  Color _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  List<BoxShadow> _shadows;
  set shadows(List<BoxShadow> value) {
    if (listEquals(value, _shadows)) return;
    _shadows = value;
    markNeedsPaint();
  }

  RenderBox get _card => childForSlot(LiveStatusFlightSlot.card)!;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void performLayout() {
    _card.layout(constraints, parentUsesSize: true);
    size = _card.size;
    const loose = BoxConstraints();
    childForSlot(
      LiveStatusFlightSlot.glyph,
    )?.layout(loose, parentUsesSize: true);
    childForSlot(
      LiveStatusFlightSlot.number,
    )?.layout(loose, parentUsesSize: true);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _card.hitTest(result, position: position);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) => visitor(_card);

  void _drawShell(
    Canvas canvas,
    RSuperellipse shell, [
    double strength = 1,
    double unit = 1,
  ]) {
    for (final shadow in _shadows.map((it) => it.scale(unit))) {
      canvas.drawRSuperellipse(
        shell.shift(shadow.offset),
        shadow.toPaint()
          ..color = shadow.color.withValues(alpha: shadow.color.a * strength),
      );
    }
    canvas.drawRSuperellipse(shell, Paint()..color = _color);
  }

  void _paintScaled(
    PaintingContext context,
    RenderBox child,
    Offset center,
    double scale,
    double opacity,
  ) {
    if (opacity <= 0) return;
    context.pushOpacity(Offset.zero, (opacity * 255).round(), (context, _) {
      context.pushTransform(
        true,
        center,
        Matrix4.diagonal3Values(scale, scale, 1),
        (context, offset) =>
            context.paintChild(child, offset - child.size.center(Offset.zero)),
      );
    });
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final flight = _flight;
    if (flight == null) {
      _drawShell(
        context.canvas,
        superellipseOf(offset & size, AppCorner.alert),
      );
      context.paintChild(_card, offset);
      return;
    }
    final LiveStatusFlight(:rise, :behind, :look, :landing) = flight;
    final (transform: _, shape: still, :unit) = flight.placeIn(size);
    final shape = still.shift(offset);
    final shell = shape.outerRect;
    final button = flight.button.size * unit;
    _drawShell(context.canvas, shape, rise.clamp(0, 1), unit);

    final settled = _share(rise, 0, 0.55);
    final inset = _inset * settled;
    final open = shell.height - inset * 2;
    final heroHeight = size.height - _inset * 2 - flight.bottomHeight;
    final heroShare = _mix(_share(rise, 0.1, 0.6), 1, behind);
    final ground = superellipseOf(
      Rect.fromLTWH(
        shell.left + inset,
        shell.top + inset,
        shell.width - inset * 2,
        math.max(unit, _mix(open, math.min(heroHeight, open), heroShare)),
      ),
      math.max(
        shape.tlRadiusX - inset,
        _mix(
          math.min(button.shortestSide, shell.width) / 2,
          liveStatusHeroCorner * math.min(unit, _mix(unit, 1, 0.5)),
          settled,
        ),
      ),
    );
    context.canvas
      ..save()
      ..clipRSuperellipse(shape)
      ..drawRSuperellipse(
        ground,
        Paint()
          ..color = Color.lerp(
            look.fill,
            landing.ground,
            _mix(_share(rise, 0.06, 0.4), 1, behind),
          )!,
      )
      ..restore();
    context.pushClipRSuperellipse(
      true,
      Offset.zero,
      shell,
      shape,
      (context, _) => context.paintChild(_card, offset),
    );
    _paintButton(context, button, shell, ground, unit, heroHeight, flight);
  }

  /// The button's own parts: its fill in the shape of the picture's main part,
  /// the glyph on it for the first half, its number for less.
  void _paintButton(
    PaintingContext context,
    Size button,
    Rect shell,
    RSuperellipse ground,
    double unit,
    double heroHeight,
    LiveStatusFlight flight,
  ) {
    if (flight.joins && flight.landing.ring != null) {
      _paintRing(context.canvas, button, shell, unit, flight);
      return;
    }
    final LiveStatusFlight(:rise, :behind, :look, :landing) = flight;
    var center = Offset(shell.center.dx, ground.center.dy);
    var there = 0.0;
    if (flight.joins) {
      there = _soon(rise);
      final fill = Paint()..color = Color.lerp(look.fill, landing.main, there)!;
      final canvas = context.canvas
        ..save()
        ..clipRSuperellipse(ground);
      center = Offset.zero;
      final from = shell.topLeft + button.center(Offset.zero);
      final parts = [
        for (final part in landing.partsAt(heroHeight))
          (
            center: Offset.lerp(
              from,
              shell.topLeft + part.center + const Offset(_inset, _inset),
              there,
            )!,
            size: Size.lerp(button, part.size, there)!,
            corner: _mix(button.shortestSide / 2, part.corner, there),
            turn: part.turn * there,
          ),
      ];
      for (final part in parts) {
        center += part.center / parts.length.toDouble();
      }
      if (landing.outline case final outline?) {
        final grown = liveStatusFigureScale(heroHeight, landing.growth);
        canvas
          ..translate(center.dx, center.dy)
          ..scale(_mix(unit, grown, there))
          ..drawPath(
            _morphTo(outline, flight.button.size).toPath(progress: there),
            fill,
          );
      } else {
        drawLiveStatusParts(canvas, parts, fill);
      }
      canvas.restore();
      if (landing.cut case final cut?) {
        final paint = Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.35
          ..color = cut.withValues(alpha: cut.a * _share(rise, 0.55, 0.85));
        canvas
          ..drawLine(
            center + const Offset(0, -3.5),
            center + const Offset(0, 0.15),
            paint,
          )
          ..drawCircle(center + const Offset(0, 3.4), 1.05, paint);
      }
    }
    final glyph = childForSlot(LiveStatusFlightSlot.glyph);
    final number = childForSlot(LiveStatusFlightSlot.number);
    final glyphWidth = glyph?.size.width ?? 0;
    final numberWidth = number?.size.width ?? 0;
    final gap = glyph == null || number == null ? 0 : _glyphGap;
    final width = glyphWidth + gap + numberWidth;
    final shown = 1 - behind;
    if (glyph != null) {
      _paintScaled(
        context,
        glyph,
        center + Offset((glyphWidth - width) / 2 * (1 - there) * unit, 0),
        _mix(1, 0.8, there) * unit,
        shown *
            (1 -
                (flight.joins
                    ? _share(rise, 0.28, 0.62)
                    : _share(rise, 0, 0.26))),
      );
    }
    if (number != null) {
      _paintScaled(
        context,
        number,
        center + Offset((width - numberWidth) / 2 * unit, 0),
        unit,
        shown * (1 - _share(rise, 0, flight.joins ? 0.22 : 0.26)),
      );
    }
  }

  (RoundedPolygon, Size)? _morphed;
  Morph? _morph;

  Morph _morphTo(RoundedPolygon outline, Size button) {
    if (_morphed != (outline, button)) {
      _morphed = (outline, button);
      _morph = Morph(
        RoundedPolygon.rectangle(
          width: button.width,
          height: button.height,
          rounding: CornerRounding(radius: button.shortestSide / 2),
        ),
        outline,
      );
    }
    return _morph!;
  }

  /// The ring and its number, growing apart. It turns from the button's ink to
  /// the card's as the ground does, and gives way to the ticks under it.
  void _paintRing(
    Canvas canvas,
    Size button,
    Rect shell,
    double unit,
    LiveStatusFlight flight,
  ) {
    final ring = flight.landing.ring!;
    final there = _soon(flight.rise);
    final turned = _share(flight.rise, 0.17, 0.29);
    final glyph = childForSlot(LiveStatusFlightSlot.glyph)!.size.width * unit;
    final number = childForSlot(LiveStatusFlightSlot.number)!.size.width * unit;
    final width = glyph + _glyphGap * unit + number;
    const hero = Offset(_heroRing + _inset, _heroMiddle + _inset);

    Offset at(double aside, double lift) =>
        shell.topLeft +
        Offset(
          _mix(button.width / 2 + aside, hero.dx, there),
          _mix(button.height / 2, hero.dy - lift, there),
        );

    final center = at((glyph - width) / 2, 0);
    final radius = _mix(glyph * 0.43 - unit, 58, there);
    final color = Color.lerp(flight.look.ink, ring.color, turned)!;
    final left = 1 - _share(flight.rise, 0.75, 1);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = _mix(glyph * 0.14, 8, there)
      ..color = color.withValues(alpha: _mix(0.3, 0.22, there) * left);
    canvas
      ..drawCircle(center, radius, paint)
      ..drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        math.pi * 2 * ring.value.clamp(0, 1),
        false,
        paint..color = color.withValues(alpha: left),
      );

    if (left < 1) {
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..translate(-_ringSide / 2, -_ringSide / 2);
      PercentRingPainter(
        value: ring.value,
        on: color.withValues(alpha: 1 - left),
        off: color.withValues(alpha: 0.22 * (1 - left)),
      ).paint(canvas, const Size.square(_ringSide));
      canvas.restore();
    }

    final text = TextPainter(
      text: TextSpan(
        text: ring.text,
        style: ring.style.copyWith(
          color: Color.lerp(flight.look.ink, ring.style.color, turned),
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: ring.scaler,
    )..layout();
    final middle = at((width - number) / 2, ring.scaler.scale(8));
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..scale(_mix(number / text.width, 1, there));
    text.paint(canvas, -text.size.center(Offset.zero));
    canvas.restore();
    text.dispose();
  }
}
