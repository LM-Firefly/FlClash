import 'package:bridge/window.dart';
import 'package:fl_clash/common/window.dart';
import 'package:fl_clash/models/config.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_desktop_window.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const primary = DesktopDisplay(
    bounds: Rect.fromLTWH(0, 0, 1440, 900),
    workArea: Rect.fromLTWH(0, 25, 1440, 800),
    isPrimary: true,
  );
  const leftAbove = DesktopDisplay(
    bounds: Rect.fromLTWH(-2560, -500, 2560, 1440),
    workArea: Rect.fromLTWH(-2560, -475, 2560, 1415),
  );
  late FakeDesktopWindow fake;
  late List<DesktopDisplay> displays;
  late Rect bounds;
  late bool isMaximized;
  late bool isBlank;
  late bool supportsPosition;

  setUp(() {
    displays = const [primary, leftAbove];
    isBlank = false;
    supportsPosition = true;
    bounds = const Rect.fromLTWH(20, 30, 1000, 800);
    isMaximized = false;
    fake = FakeDesktopWindow(
      (call) => switch (call.method) {
        'isBlank' => isBlank,
        'isPositionSupported' => supportsPosition,
        'getDisplays' => displays,
        'getCursorPosition' => const Offset(700, 400),
        'getBounds' => bounds,
        'isMaximized' => isMaximized,
        'isVisible' => true,
        'isFullScreen' || 'isMinimized' => false,
        _ => null,
      },
    ).install();
  });

  Future<Map<Object?, Object?>> opened(WindowProps props) async {
    fake.calls.clear();
    await Window().init(0, props);
    return {
      for (final call in fake.calls)
        if (call.method == 'setBounds') ...call.arguments as Map,
    };
  }

  test(
    'a kept window is saved with its place, left of and above the primary',
    () async {
      await opened(const WindowProps());
      bounds = const Rect.fromLTWH(-2000, -300, 1000, 800);

      final kept = await Window().captureNormalGeometry(const WindowProps());

      expect((kept?.left, kept?.top), (-2000, -300));
    },
  );

  test(
    'a kept window opens where it was, left of and above the primary',
    () async {
      const kept = WindowProps(width: 900, height: 700, left: -2000, top: -300);
      expect(await opened(kept), {
        'x': -2000,
        'y': -300,
        'width': 900,
        'height': 700,
      });
    },
  );

  test('a kept window opens in the middle once its display is gone', () async {
    displays = const [primary];
    const kept = WindowProps(width: 900, height: 700, left: -2000, top: -300);
    const middle = {'x': 270, 'y': 75, 'width': 900, 'height': 700};
    expect(await opened(kept), middle);
    expect(await opened(const WindowProps(width: 900, height: 700)), middle);
  });

  test('a kept window larger than its display is cut to it', () async {
    const kept = WindowProps(width: 2000, height: 1200, left: 0, top: 25);
    const cut = {'x': 0, 'y': 25, 'width': 1440, 'height': 800};
    for (final blank in [false, true]) {
      isBlank = blank;
      expect(await opened(kept), cut, reason: 'blank: $blank');
    }
  });

  test(
    'a kept window cut keeps its own size until the user resizes it',
    () async {
      const kept = WindowProps(width: 2000, height: 1200, left: 0, top: 25);
      await opened(kept);

      bounds = const Rect.fromLTWH(0, 25, 1440, 799.5);
      expect(await Window().captureNormalGeometry(kept), kept);
      bounds = const Rect.fromLTWH(10, 40, 1440, 800);
      expect(
        await Window().captureNormalGeometry(kept),
        kept.copyWith(left: 10, top: 40),
      );
      bounds = const Rect.fromLTWH(10, 40, 1200, 700);
      final resized = await Window().captureNormalGeometry(kept);
      expect(resized?.size, const Size(1200, 700));
      bounds = const Rect.fromLTWH(10, 40, 1440, 800);
      expect(
        (await Window().captureNormalGeometry(resized!))?.size,
        const Size(1440, 800),
      );
    },
  );

  test(
    'a kept window cut to the whole screen can still be maximized',
    () async {
      const kept = WindowProps(width: 2000, height: 1200, left: 0, top: 25);
      await opened(kept);
      bounds = const Rect.fromLTWH(0, 25, 1440, 800);
      isMaximized = true;
      final maximized = await Window().captureNormalGeometry(kept);
      expect(maximized, kept.copyWith(maximized: true));
      isMaximized = false;
      expect(await Window().captureNormalGeometry(maximized!), kept);
    },
  );

  test('a kept window is cut where the compositor places it', () async {
    supportsPosition = false;
    displays = const [primary];
    const kept = WindowProps(width: 2000, height: 700, left: 5000, top: 0);
    expect(await opened(kept), {'width': 1440, 'height': 700});
  });
}
