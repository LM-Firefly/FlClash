import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart' show ListStyle, ViewMode;
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/gestures.dart' show DeviceGestureSettings;
import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/state.dart';

/// A rebuilt ThemeData never equals the last, and ThemeCrossFade fades on that.
final _appThemes = <Brightness, ({Object inputs, ThemeData theme})>{};

ThemeData watchAppTheme(WidgetRef ref, Brightness brightness) {
  final locale = ref.watch(appSettingProvider.select((state) => state.locale));
  final fontFamily = ref.watch(
    themeSettingProvider.select((state) => state.fontFamily),
  );
  final colorScheme = ref.watch(genColorSchemeProvider(brightness));
  final locales = [
    ?getLocaleForString(locale),
    ...WidgetsBinding.instance.platformDispatcher.locales,
  ];
  final inputs = (
    platform: defaultTargetPlatform,
    fontFamily: fontFamily,
    colorScheme: colorScheme,
    locales: locales.join(','),
  );
  if (_appThemes[brightness] case (
    inputs: final cached,
    :final theme,
  ) when cached == inputs) {
    return theme;
  }
  final theme = ThemeData(
    colorScheme: colorScheme,
    fontFamily: fontFamily,
    fontFamilyFallback: appFontFamilyFallback(
      platform: defaultTargetPlatform,
      locales: locales,
      fontFamily: fontFamily,
    ),
  );
  _appThemes[brightness] = (inputs: inputs, theme: theme);
  return theme;
}

class ThemeManager extends ConsumerWidget {
  final Widget child;
  final bool? isOhos;

  const ThemeManager({super.key, required this.child, this.isOhos});

  Widget _buildSystemUi(Widget child) {
    if (!system.isAndroid) {
      return child;
    }
    return Consumer(
      builder: (context, ref, _) {
        final brightness = ref.watch(currentBrightnessProvider);
        final iconBrightness = brightness == Brightness.light
            ? Brightness.dark
            : Brightness.light;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: iconBrightness,
            systemNavigationBarIconBrightness: iconBrightness,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarDividerColor: Colors.transparent,
            // Pages scroll under the navigation bar. Android scrims only a
            // three-button bar for it; the gesture handle stays clear.
            systemNavigationBarContrastEnforced: true,
          ),
          sized: false,
          child: child,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, ref) {
    globalState.measure = MeasureScope.of(context);
    final isOhos = this.isOhos ?? system.isOhos;
    return _AppMediaQuery(
      isOhos: isOhos,
      child: RepaintBoundary(
        // Every rebuild outside a nearer LayoutBuilder, a route transition's
        // on each of its frames, relays this one out; the boundaries keep
        // that from repainting the app from the root.
        child: LayoutBuilder(
          builder: (_, constraints) {
            final size = constraints.biggest;
            ref.read(themeActionProvider.notifier).updateViewSize(size);
            return AppViewScope(
              size: size,
              child: RepaintBoundary(
                child: PasteScope(
                  // HarmonyOS grants READ_PASTEBOARD to few apps.
                  canPaste: !isOhos,
                  child: _buildSystemUi(child),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class AppViewScope extends ConsumerWidget {
  const AppViewScope({super.key, required this.size, required this.child});

  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isMobile = getViewMode(size.width) == ViewMode.mobile;
    final filledPrefixIcons = ref.watch(
      themeSettingProvider.select((state) => state.filledPrefixIcons),
    );
    final listStyle = ref.watch(
      themeSettingProvider.select((state) => state.listStyle),
    );
    return ViewScope(
      size: size,
      isMobile: isMobile,
      windowControls: windowControlsOverPage(
        isMacOS: system.isMacOS,
        version: ref.watch(versionProvider),
        isMobileView: isMobile,
      ),
      child: SegmentedListScope(
        segmented: listStyle == ListStyle.segmented,
        child: ListLeadingStyle(
          toneOf: filledPrefixIcons ? glyphToneOf : null,
          child: child,
        ),
      ),
    );
  }
}

/// How far a finger goes on a UIScrollView before it scrolls.
const _iosTouchSlop = 10.0;

class _AppMediaQuery extends StatelessWidget {
  const _AppMediaQuery({required this.isOhos, required this.child});

  final bool isOhos;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    final padding = data.padding;
    final adjusted = data.copyWith(
      padding: padding.copyWith(
        top: padding.top > data.size.height * 0.3 ? 20.0 : padding.top,
      ),
      gestureSettings: defaultTargetPlatform == TargetPlatform.iOS
          ? const DeviceGestureSettings(touchSlop: _iosTouchSlop)
          : null,
    );
    if (!isOhos) return MediaQuery(data: adjusted, child: child);
    // Flutter for HarmonyOS reports only where the keyboard ends up.
    return TweenAnimationBuilder<double>(
      tween: Tween(end: data.viewInsets.bottom),
      duration: data.disableAnimations
          ? Duration.zero
          : _KeyboardSpring.duration,
      curve: _KeyboardSpring(data.viewInsets.bottom > 0 ? 0 : 4),
      child: child,
      builder: (_, keyboard, child) => MediaQuery(
        data: adjusted.copyWith(
          viewInsets: data.viewInsets.copyWith(bottom: keyboard),
          padding: adjusted.padding.copyWith(
            bottom: math.max(0, data.viewPadding.bottom - keyboard),
          ),
        ),
        child: child!,
      ),
    );
  }
}

/// The system keyboard's own spring, as its window reports it on API 24.
class _KeyboardSpring extends Curve {
  const _KeyboardSpring(this.velocity);

  static const duration = Duration(milliseconds: 500);

  final double velocity;

  @override
  double transformInternal(double t) => SpringSimulation(
    const SpringDescription(mass: 1, stiffness: 342, damping: 37),
    0,
    1,
    velocity,
  ).x(t * duration.inMilliseconds / 1000);
}
