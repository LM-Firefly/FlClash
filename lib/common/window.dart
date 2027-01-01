import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:bridge/window.dart';
import 'package:collection/collection.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'app_ports.dart';
import 'constant.dart';
import 'print.dart';
import 'system.dart';

const _minimumSize = Size(380, 400);

/// Windows counts the resize border to a window, past every edge one sees but
/// the top, so one that fills the work area measures that much more.
const _unseenEdge = 8.0;

class Window implements WindowPort {
  static const _tintOpacity = 0.5;
  static Window? _instance;
  bool _supportsPosition = false;

  Size? _cutSize;

  /// Until the window shows: on Windows it cannot be maximized without that.
  bool _opensMaximized = false;
  WindowEffect? _blurEffect;
  late final WindowVisibilityController _visibility =
      WindowVisibilityController(
        showWindow: _showWindow,
        hideWindow: _hideWindow,
        isWindowVisible: _isWindowVisible,
        setSkipTaskbar: (skip) => desktopWindow.setSkipTaskbar(skip),
        dockSettleDuration: system.isMacOS
            ? const Duration(seconds: 1)
            : Duration.zero,
      );

  final _shown = ValueNotifier(false);
  _EarlyWindowListener? _early;

  Window._internal();

  factory Window() {
    _instance ??= Window._internal();
    return _instance!;
  }

  Future<void> init(int version, WindowProps props) async {
    await desktopWindow.ensureInitialized();
    final isPlaced = _early == null && isBlank;
    _endEarly();
    _supportsPosition = await desktopWindow.isPositionSupported();
    if (!system.isMacOS || version > 10) {
      await desktopWindow.setTitleBarStyle(TitleBarStyle.hidden);
    }
    _opensMaximized = props.maximized;
    await _place(props, isOpen: isPlaced);
    await desktopWindow.setMinimumSize(_minimumSize);
  }

  /// One already open by the same [props] moves only if it cannot stay so.
  Future<void> _place(WindowProps props, {bool isOpen = false}) async {
    final landed = landedWindow(
      props,
      displays: await desktopWindow.getDisplays(),
      cursor: _supportsPosition
          ? await desktopWindow.getCursorPosition()
          : null,
      currentScale: system.isWindows ? _windowScale : null,
    );
    _cutSize = landed.isCut ? landed.size : null;
    if (isOpen && !landed.isCut && !landed.isLost) {
      return;
    }
    if (isOpen && await desktopWindow.isMaximized()) {
      await desktopWindow.unmaximize();
    }
    await desktopWindow.setBounds(
      position: _supportsPosition ? landed.position : null,
      size: landed.size,
    );
  }

  @override
  Future<void> yieldForeground() => desktopWindow.yieldForeground();

  double get _windowScale =>
      PlatformDispatcher.instance.implicitView?.devicePixelRatio ?? 1;

  @override
  Future<WindowProps?> captureNormalGeometry(WindowProps current) async {
    final [
      isVisible,
      isMaximized,
      isFullScreen,
      isMinimized,
    ] = await Future.wait<bool>([
      desktopWindow.isVisible(),
      desktopWindow.isMaximized(),
      desktopWindow.isFullScreen(),
      desktopWindow.isMinimized(),
    ]);
    // Linux may not tell of a hidden window that it is maximized.
    if (!isVisible || isFullScreen || isMinimized) {
      return null;
    }

    if (isMaximized) {
      return current.copyWith(maximized: true);
    }

    final measured = await _measure(current);
    if (measured == null) {
      return null;
    }
    final isCut = _isCut(measured.size);
    if (!isCut) {
      _cutSize = null;
    }
    return measured.copyWith(
      width: isCut ? current.width : measured.width,
      height: isCut ? current.height : measured.height,
      maximized: false,
    );
  }

  Future<WindowProps?> _measure(WindowProps current) async {
    final bounds = await desktopWindow.getBounds();
    if (!bounds.width.isFinite ||
        !bounds.height.isFinite ||
        bounds.width <= 0 ||
        bounds.height <= 0) {
      return null;
    }
    final hasValidPosition =
        bounds.left.isFinite && bounds.top.isFinite && _supportsPosition;
    return current.copyWith(
      width: bounds.width,
      height: bounds.height,
      left: hasValidPosition ? bounds.left : current.left,
      top: hasValidPosition ? bounds.top : current.top,
      scale: hasValidPosition && system.isWindows
          ? _windowScale
          : current.scale,
    );
  }

  /// Within the pixel that rounding between two scales may take.
  bool _isCut(Size size) => switch (_cutSize) {
    final cut? =>
      (size.width - cut.width).abs() <= 1 &&
          (size.height - cut.height).abs() <= 1,
    null => false,
  };

  /// A probe that finds no effect is not cached, so a failure at startup
  /// does not pin the toggle to off for the rest of the session.
  Future<WindowEffect> _resolveBlurEffect() async {
    final cached = _blurEffect;
    if (cached != null) {
      return cached;
    }
    // Windows 10's acrylic accent makes the window trail the pointer while it
    // is dragged, so Windows 10 takes the plain accent blur.
    final candidates = system.isMacOS
        ? const [WindowEffect.glass, WindowEffect.blur]
        : const [WindowEffect.mica, WindowEffect.blur];
    for (final effect in candidates) {
      if (await desktopWindow.isEffectSupported(effect)) {
        return _blurEffect = effect;
      }
    }
    return WindowEffect.none;
  }

  /// Only Windows 10's accent blur takes the tint natively; it draws nothing
  /// without one. Every material still keeps the sidebar's own color half over
  /// it, or the rail takes the hue of whatever lies behind the window while
  /// the content beside it keeps the theme's.
  @override
  Future<double?> setBlur({
    required bool enabled,
    required Brightness brightness,
    required Color tint,
  }) async {
    if (system.isLinux) {
      return null;
    }
    final effect = enabled ? await _resolveBlurEffect() : WindowEffect.none;
    await desktopWindow.setEffect(
      effect,
      tint: system.isWindows ? tint.withValues(alpha: _tintOpacity) : null,
      brightness: brightness,
    );
    return effect == WindowEffect.none ? null : _tintOpacity;
  }

  void _endEarly() {
    if (_early case final early?) {
      desktopWindow.removeListener(early);
      _early = null;
    }
  }

  /// Nothing of the app shows until [show], except by this.
  Future<void> showBeforeInit({required AsyncCallback onExit}) async {
    _endEarly();
    desktopWindow.addListener(_early = _EarlyWindowListener(onExit));
    try {
      await desktopWindow.ensureInitialized();
      await desktopWindow.setPreventClose(true);
      await desktopWindow.setTitleBarStyle(TitleBarStyle.normal);
      if (await desktopWindow.isVisible()) {
        return;
      }
      if (isBlank) {
        _supportsPosition = await desktopWindow.isPositionSupported();
        final placed = await _measure(const WindowProps());
        if (placed != null && !await desktopWindow.isMaximized()) {
          await _place(placed, isOpen: true);
        }
      } else {
        await _place(const WindowProps(width: 680, height: 580));
      }
      await desktopWindow.show();
      await desktopWindow.focus();
    } catch (e) {
      commonPrint.log(
        'Failed to show the window early: $e',
        logLevel: LogLevel.warning,
      );
    }
  }

  bool get isBlank => desktopWindow.isBlank;

  /// Whether [show] or [hide] ran last. A blank window does not count.
  ValueListenable<bool> get shown => _shown;

  @override
  Future<void> show() => _visibility.show();

  @override
  Future<void> hide() => _visibility.hide();

  @override
  Future<void> toggle() => _visibility.toggle();

  Future<void> _showWindow() async {
    if (_opensMaximized) {
      _opensMaximized = false;
      await desktopWindow.maximize();
    }
    await _turn(true, desktopWindow.show);
    await desktopWindow.focus();
  }

  Future<void> _hideWindow() => _turn(false, desktopWindow.hide);

  /// Turns [shown] ahead of the platform, so focus goes before the window
  /// does, and back where the platform refuses.
  Future<void> _turn(bool shown, Future<void> Function() platform) async {
    final was = _shown.value;
    _shown.value = shown;
    try {
      await platform();
    } catch (_) {
      _shown.value = was;
      rethrow;
    }
  }

  Future<bool> _isWindowVisible() async {
    return desktopWindow.isVisible();
  }

  @override
  Future<void> close() async {
    await desktopWindow.close();
  }

  @override
  void forceExit() {
    exit(0);
  }
}

/// The position is in the units of [displays], the size in logical pixels. No
/// [cursor] means the compositor picks the display, so the largest one counts.
@visibleForTesting
({Offset position, Size size, bool isCut, bool isLost}) landedWindow(
  WindowProps props, {
  required List<DesktopDisplay> displays,
  required Offset? cursor,
  double? currentScale,
}) {
  final kept = cursor == null
      ? null
      : restoredWindowPosition(
          props,
          displays: displays,
          currentScale: currentScale,
        );
  final isLost =
      cursor != null && kept == null && props.left != null && props.top != null;
  double areaOf(DesktopDisplay display) =>
      display.workArea.width * display.workArea.height;
  final display = switch (cursor) {
    null => displays.sortedBy<num>(areaOf).lastOrNull,
    _ when kept != null =>
      displays
          .sortedBy<num>(
            (display) => _seenWidth(_titleBar(props, currentScale), display),
          )
          .last,
    final cursor =>
      displays.firstWhereOrNull((display) => display.bounds.contains(cursor)) ??
          displays.firstWhereOrNull((display) => display.isPrimary) ??
          displays.firstOrNull,
  };
  if (display == null) {
    return (
      position: Offset.zero,
      size: props.size,
      isCut: false,
      isLost: isLost,
    );
  }

  final area = display.workArea;
  final by = currentScale == null ? 1.0 : display.scaleFactor / currentScale;
  final edge = currentScale == null ? 0.0 : _unseenEdge * by;
  final room = Rect.fromLTRB(
    area.left - edge,
    area.top,
    area.right + edge,
    area.bottom + edge,
  );
  final saved = props.savedSize;
  final size = saved == null
      ? fittedWindowSize(area.size / by)
      : Size(
          math.min(saved.width, math.max(room.width / by, _minimumSize.width)),
          math.min(
            saved.height,
            math.max(room.height / by, _minimumSize.height),
          ),
        );
  final isNarrower = saved != null && size.width < saved.width;
  final isShorter = saved != null && size.height < saved.height;
  final middle = area.center - (size * by).center(Offset.zero);
  return (
    position: Offset(
      kept == null ? middle.dx : (isNarrower ? room.left : kept.dx),
      kept == null
          ? math.max(area.top, middle.dy)
          : (isShorter ? area.top : kept.dy),
    ),
    size: size,
    isCut: isNarrower || isShorter,
    isLost: isLost,
  );
}

/// Keeps a margin of the work area around a first window on a small screen.
@visibleForTesting
Size fittedWindowSize(Size visible) => Size(
  math.min(defaultWindowSize.width, visible.width * 0.9),
  math.min(defaultWindowSize.height, visible.height * 0.9),
);

Rect _titleBar(WindowProps props, double? currentScale) {
  final scale = currentScale == null
      ? 1.0
      : (props.scale ?? currentScale) / currentScale;
  return Offset(props.left!, props.top!) * scale &
      Size(props.size.width, kHeaderHeight) * scale;
}

double _seenWidth(Rect titleBar, DesktopDisplay display) {
  final area = display.workArea;
  return titleBar.top < area.top || titleBar.bottom > area.bottom
      ? 0
      : math.max(
          0,
          math.min(titleBar.right, area.right) -
              math.max(titleBar.left, area.left),
        );
}

@visibleForTesting
Offset? restoredWindowPosition(
  WindowProps props, {
  required List<DesktopDisplay> displays,
  double? currentScale,
}) {
  if (props.left == null || props.top == null) {
    return null;
  }
  final titleBar = _titleBar(props, currentScale);
  final seen = displays.map((display) => _seenWidth(titleBar, display)).sum;
  return seen >= titleBar.width / 2 ? titleBar.topLeft : null;
}

class _EarlyWindowListener with WindowListener {
  final AsyncCallback onExit;

  _EarlyWindowListener(this.onExit);

  @override
  void onWindowClose() => unawaited(onExit());

  @override
  void onWindowShouldTerminate() => unawaited(onExit());
}

/// Serializes visibility requests so a burst of hotkey toggles lands in
/// order, and holds back the Dock-hiding activation policy switch while a
/// preceding regular switch settles: flipping regular → accessory → regular
/// within about a second leaves macOS with stray Dock icons.
class WindowVisibilityController {
  WindowVisibilityController({
    required Future<void> Function() showWindow,
    required Future<void> Function() hideWindow,
    required Future<bool> Function() isWindowVisible,
    required Future<void> Function(bool skip) setSkipTaskbar,
    required this.dockSettleDuration,
  }) : _showWindow = showWindow,
       _hideWindow = hideWindow,
       _isWindowVisible = isWindowVisible,
       _setSkipTaskbar = setSkipTaskbar;

  final Future<void> Function() _showWindow;
  final Future<void> Function() _hideWindow;
  final Future<bool> Function() _isWindowVisible;
  final Future<void> Function(bool skip) _setSkipTaskbar;
  final Duration dockSettleDuration;

  Future<void>? _queue;
  Timer? _dockSettleTimer;
  bool _dockHidePending = false;

  Future<void> show() => _enqueue(_show);

  Future<void> hide() => _enqueue(_hide);

  Future<void> toggle() => _enqueue(() async {
    if (await _isWindowVisible()) {
      await _hide();
    } else {
      await _show();
    }
  });

  Future<void> _enqueue(Future<void> Function() step) {
    final previous = _queue;
    final result = previous == null ? step() : previous.then((_) => step());
    final tail = result.catchError((_) {});
    _queue = tail;
    tail.whenComplete(() {
      if (identical(_queue, tail)) {
        _queue = null;
      }
    });
    return result;
  }

  Future<void> _show() async {
    _dockHidePending = false;
    await _showWindow();
    await _setSkipTaskbar(false);
    _dockSettleTimer?.cancel();
    _dockSettleTimer = dockSettleDuration == Duration.zero
        ? null
        : Timer(dockSettleDuration, _onDockSettled);
  }

  Future<void> _hide() async {
    await _hideWindow();
    if (_dockSettleTimer?.isActive ?? false) {
      _dockHidePending = true;
      return;
    }
    await _setSkipTaskbar(true);
  }

  void _onDockSettled() {
    _dockSettleTimer = null;
    if (!_dockHidePending) {
      return;
    }
    unawaited(
      _enqueue(() async {
        if (!_dockHidePending) {
          return;
        }
        _dockHidePending = false;
        await _setSkipTaskbar(true);
      }),
    );
  }
}

final window = system.isDesktop ? Window() : null;
