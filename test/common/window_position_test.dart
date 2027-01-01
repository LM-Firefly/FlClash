import 'package:bridge/window.dart';
import 'package:fl_clash/common/window.dart';
import 'package:fl_clash/models/config.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const primary = DesktopDisplay(
    bounds: Rect.fromLTWH(0, 0, 1000, 800),
    workArea: Rect.fromLTWH(0, 40, 1000, 760),
    isPrimary: true,
  );
  const secondary = DesktopDisplay(
    bounds: Rect.fromLTWH(1000, 0, 600, 400),
    workArea: Rect.fromLTWH(1000, 0, 600, 400),
  );

  late Offset cursor;
  late List<DesktopDisplay> displays;

  setUp(() {
    cursor = Offset.zero;
    displays = const [secondary, primary];
  });

  Offset centered(double width, double height, {double? currentScale}) =>
      landedWindow(
        WindowProps(width: width, height: height),
        displays: displays,
        cursor: cursor,
        currentScale: currentScale,
      ).position;

  test('centers inside the work area of the display under the cursor', () {
    cursor = const Offset(100, 100);

    final position = centered(400, 300);

    expect(position, const Offset(300, 270));
  });

  test('falls back to the primary display when the cursor is nowhere', () {
    cursor = const Offset(-500, -500);

    expect(centered(1000, 760), const Offset(0, 40));
  });

  // Windows reports every display in physical pixels over the window's
  // current scale; the window takes the target display's own scale once it
  // lands there.
  group('mixed scales', () {
    test('centers on a 150% display right of a 100% primary', () {
      displays = const [
        DesktopDisplay(
          bounds: Rect.fromLTWH(0, 0, 1920, 1080),
          workArea: Rect.fromLTWH(0, 0, 1920, 1040),
          isPrimary: true,
        ),
        DesktopDisplay(
          bounds: Rect.fromLTWH(1920, 0, 2560, 1440),
          workArea: Rect.fromLTWH(1920, 0, 2560, 1400),
          scaleFactor: 1.5,
        ),
      ];
      cursor = const Offset(3000, 500);

      final position = centered(800, 600, currentScale: 1);

      expect(position, const Offset(2600, 250));
    });

    test('centers on a 100% display right of a 150% primary', () {
      displays = const [
        DesktopDisplay(
          bounds: Rect.fromLTWH(0, 0, 1920, 1080),
          workArea: Rect.fromLTWH(0, 0, 1920, 1040),
          scaleFactor: 1.5,
          isPrimary: true,
        ),
        DesktopDisplay(
          bounds: Rect.fromLTWH(1920, 0, 1280, 720),
          workArea: Rect.fromLTWH(1920, 0, 1280, 700),
        ),
      ];
      cursor = const Offset(2500, 300);

      final position = centered(800, 600, currentScale: 1.5);

      expect(position.dx * 1.5, closeTo(2880 + 560, 0.001));
      expect(position.dy * 1.5, closeTo(225, 0.001));
    });

    test('centers on a display left of and above the primary', () {
      displays = const [
        DesktopDisplay(
          bounds: Rect.fromLTWH(0, 0, 1920, 1080),
          workArea: Rect.fromLTWH(0, 0, 1920, 1040),
          isPrimary: true,
        ),
        DesktopDisplay(
          bounds: Rect.fromLTWH(-2560, -200, 2560, 1440),
          workArea: Rect.fromLTWH(-2560, -200, 2560, 1400),
          scaleFactor: 1.5,
        ),
      ];
      cursor = const Offset(-1000, 300);

      final position = centered(800, 600, currentScale: 1);

      expect(position, const Offset(-1880, 50));
    });

    test('centers on a 100% display above a 125% primary', () {
      displays = const [
        DesktopDisplay(
          bounds: Rect.fromLTWH(0, 0, 2048, 1152),
          workArea: Rect.fromLTWH(0, 0, 2048, 1120),
          scaleFactor: 1.25,
          isPrimary: true,
        ),
        DesktopDisplay(
          bounds: Rect.fromLTWH(0, -864, 1536, 864),
          workArea: Rect.fromLTWH(0, -864, 1536, 864),
        ),
      ];
      cursor = const Offset(700, -400);

      final position = centered(800, 600, currentScale: 1.25);

      expect(position.dx * 1.25, closeTo((1920 - 800) / 2, 0.001));
      expect(position.dy * 1.25, closeTo(-1080 + (1080 - 600) / 2, 0.001));
    });

    test('keeps the window size on the display it already has', () {
      displays = const [
        DesktopDisplay(
          bounds: Rect.fromLTWH(0, 0, 1920, 1080),
          workArea: Rect.fromLTWH(0, 0, 1920, 1040),
          isPrimary: true,
        ),
        DesktopDisplay(
          bounds: Rect.fromLTWH(1920, 0, 2560, 1440),
          workArea: Rect.fromLTWH(1920, 0, 2560, 1400),
          scaleFactor: 1.5,
        ),
      ];
      cursor = const Offset(100, 100);

      final position = centered(800, 600, currentScale: 1);

      expect(position, const Offset(560, 220));
    });
  });

  group('a size without room', () {
    ({Offset position, Size size, bool isCut, bool isLost}) land(
      WindowProps props, {
      double? currentScale,
      bool isPlacedByApp = true,
    }) => landedWindow(
      props,
      displays: displays,
      cursor: isPlacedByApp ? cursor : null,
      currentScale: currentScale,
    );

    test('is cut to the display the title bar is on', () {
      const kept = WindowProps(width: 900, height: 700, left: 1050, top: 10);
      expect(land(kept), (
        position: const Offset(1000, 0),
        size: const Size(600, 400),
        isCut: true,
        isLost: false,
      ));
    });

    test('is cut in one direction alone', () {
      const kept = WindowProps(width: 500, height: 900, left: 60, top: 50);
      final landed = land(kept);
      expect(landed.position, const Offset(60, 40));
      expect(landed.size, const Size(500, 760));
    });

    test('is cut in the middle of the display once its own is gone', () {
      const kept = WindowProps(width: 1200, height: 900, left: -3000, top: 50);
      expect(land(kept), (
        position: const Offset(0, 40),
        size: const Size(1000, 760),
        isCut: true,
        isLost: true,
      ));
    });

    test('keeps the least size a window has, with its title bar in reach', () {
      displays = const [
        DesktopDisplay(
          bounds: Rect.fromLTWH(0, 0, 320, 300),
          workArea: Rect.fromLTWH(0, 20, 320, 280),
          isPrimary: true,
        ),
      ];
      final landed = land(const WindowProps(width: 900, height: 700));
      expect(landed.size, const Size(380, 400));
      expect(landed.position.dy, 20);
    });

    test('that fits is left alone, even past an edge', () {
      for (final kept in const [
        WindowProps(width: 1000, height: 760, left: 0, top: 40),
        WindowProps(width: 800, height: 700, left: 300, top: 300),
      ]) {
        final landed = land(kept);
        expect(landed.position, Offset(kept.left!, kept.top!));
        expect((landed.size, landed.isCut), (kept.size, false));
      }
    });

    test('only has to fit the largest display of a compositor', () {
      const fits = WindowProps(width: 900, height: 700, left: 5000, top: 0);
      final landed = land(fits, isPlacedByApp: false);
      expect((landed.isCut, landed.isLost), (false, false));
      const large = WindowProps(width: 1200, height: 700);
      final cut = land(large, isPlacedByApp: false);
      expect(cut.size, const Size(1000, 700));
    });

    test('is cut by the scale of a 150% display', () {
      displays = const [
        DesktopDisplay(
          bounds: Rect.fromLTWH(0, 0, 1920, 1080),
          workArea: Rect.fromLTWH(0, 0, 1920, 1040),
          isPrimary: true,
        ),
        DesktopDisplay(
          bounds: Rect.fromLTWH(1920, 0, 1920, 1080),
          workArea: Rect.fromLTWH(1920, 0, 1920, 1020),
          scaleFactor: 1.5,
        ),
      ];
      WindowProps on150(double width, double height) => WindowProps(
        width: width,
        height: height,
        left: 1920 / 1.5,
        top: 0,
        scale: 1.5,
      );

      final landed = land(on150(1500, 900), currentScale: 1);
      expect(landed.size, const Size(1296, 688));
      expect(landed.position, const Offset(1908, 0));

      final filling = on150(1294, 687);
      expect(land(filling, currentScale: 1).isCut, isFalse);
    });
  });
}
