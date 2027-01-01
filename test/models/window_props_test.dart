import 'dart:convert';

import 'package:fl_clash/models/config.dart';
import 'package:test/test.dart';

void main() {
  test('default values', () {
    const props = WindowProps();
    expect(props.width, 0);
    expect(props.height, 0);
    expect(props.top, null);
    expect(props.left, null);
  });

  test('size extension falls back to the default window size', () {
    const props = WindowProps();
    expect(props.savedSize, isNull);
    expect(props.size, defaultWindowSize);
  });

  test('size extension uses actual values', () {
    const props = WindowProps(width: 800, height: 600);
    expect(props.size.width, 800);
    expect(props.size.height, 600);
  });

  test('round-trip with values', () {
    const props = WindowProps(
      width: 1024,
      height: 768,
      top: 100,
      left: 200,
      maximized: true,
    );
    final restored = WindowProps.fromJson(
      jsonDecode(jsonEncode(props)) as Map<String, Object?>,
    );
    expect(restored.width, 1024);
    expect(restored.height, 768);
    expect(restored.top, 100);
    expect(restored.left, 200);
    expect(restored.maximized, isTrue);
  });

  test('settings from before it was kept are not maximized', () {
    final old = WindowProps.fromJson({'width': 800.0, 'height': 600.0});
    expect(old.maximized, isFalse);
  });
}
