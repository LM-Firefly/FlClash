import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// What a status in no color of its own stands on in a desktop's bar, a step
/// back from the buttons there. On glass it is as they are.
Color statusGroundOf(BuildContext context) => TonalButtonTheme.glassOf(context)
    ? context.raisedSurfaceLevel.colorOf(context.colorScheme)
    : context.colorScheme.chromeSurface;

ButtonStyle statusBadgeStyle(
  BuildContext context, {
  Color? background,
  Color? foreground,
  Color? ground,
  required double glyphSize,
}) {
  final scheme = context.colorScheme;
  final glass = TonalButtonTheme.glassOf(context);
  return ButtonStyle.from(
    iconSize: glyphSize,
    padding: EdgeInsets.zero,
    pressLook: PressLook.none,
    foregroundColor: background == null ? scheme.onSurface : foreground,
    backgroundColor: glass
        ? Colors.transparent
        : background ?? ground ?? context.raisedSurfaceLevel.colorOf(scheme),
    backgroundLayer: glass
        ? ButtonBackground(
            (context, states, child) => _StatusGlass(
              fill: background,
              pressed: states.contains(WidgetState.pressed),
              child: child,
            ),
            fill: WidgetStatePropertyAll(background),
          )
        : null,
  );
}

/// What a status that is no single button stands on: its [fill], or
/// [statusGroundOf] without one.
class StatusGround extends StatelessWidget {
  const StatusGround({
    super.key,
    required this.fill,
    required this.pressed,
    required this.child,
  });

  final Color? fill;
  final bool pressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (TonalButtonTheme.glassOf(context)) {
      return _StatusGlass(fill: fill, pressed: pressed, child: child);
    }
    return AnimatedContainer(
      duration: context.motionDuration(PressSurface.lookMotion.duration),
      curve: PressSurface.lookMotion.curve,
      decoration: ShapeDecoration(
        color: fill ?? statusGroundOf(context),
        shape: AppShape.full,
      ),
      child: child,
    );
  }
}

class _StatusGlass extends StatelessWidget {
  const _StatusGlass({
    required this.fill,
    required this.pressed,
    required this.child,
  });

  final Color? fill;
  final bool pressed;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return TweenAnimationBuilder<LiquidGlassStyle>(
      tween: _GlassTween(
        end: switch (fill) {
          null => LiquidGlassStyle.regular(scheme),
          final fill => LiquidGlassStyle.tinted(scheme, fill),
        },
      ),
      duration: context.motionDuration(PressSurface.lookMotion.duration),
      curve: PressSurface.lookMotion.curve,
      builder: (context, pane, child) =>
          LiquidGlass(style: pane, pressed: pressed, child: child),
      child: child,
    );
  }
}

class _GlassTween extends Tween<LiquidGlassStyle> {
  _GlassTween({required super.end});

  @override
  LiquidGlassStyle lerp(double t) => LiquidGlassStyle.lerp(begin!, end!, t);
}
