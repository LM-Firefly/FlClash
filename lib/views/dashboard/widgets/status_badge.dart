import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

ButtonStyle statusBadgeStyle(
  BuildContext context, {
  Color? background,
  Color? foreground,
}) {
  final colorScheme = context.colorScheme;
  final pane = TonalButtonTheme.glassOf(context) && background != null
      ? LiquidGlassStyle.tinted(colorScheme, background)
      : null;
  return ButtonStyle.from(
    backgroundColor: pane == null ? background : Colors.transparent,
    foregroundColor: foreground,
    backgroundBuilder: pane == null
        ? null
        : LiquidGlass.buttonBackground((_) => pane),
    pressLook: PressLook.none,
  );
}
