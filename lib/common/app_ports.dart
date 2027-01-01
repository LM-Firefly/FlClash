import 'dart:ui' show Brightness, Color;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/widgets.dart' show BuildContext;

abstract interface class WindowPort {
  Future<WindowProps?> captureNormalGeometry(WindowProps current);

  /// Returns the opacity the sidebar keeps its own color at over the backdrop
  /// now drawn behind the content, or null when none is drawn.
  Future<double?> setBlur({
    required bool enabled,
    required Brightness brightness,
    required Color tint,
  });

  Future<void> show();

  Future<void> hide();

  Future<void> toggle();

  Future<void> close();

  /// Lets a window of another process come to the front, which Windows allows
  /// only while the user is in this one.
  Future<void> yieldForeground();

  void forceExit();
}

abstract interface class NavigationPort {
  List<NavigationItem> getItems({
    bool openLogs,
    bool hasProxies,
    bool capturing,
    bool trafficStatistics,
  });

  Future<void> editProfile(BuildContext context, Profile profile);
}

typedef LogPort = void Function(LogLevel level, String line);

WindowPort? windowPort;
NavigationPort? navigationPort;
LogPort? logPort;
