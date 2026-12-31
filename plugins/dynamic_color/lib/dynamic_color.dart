import 'package:flutter/services.dart';

class DynamicColorPlugin {
  static const _channel = OptionalMethodChannel(
    'io.material.plugins/dynamic_color',
  );

  static Future<({Color light, Color dark})?> getSystemSeeds() async {
    final seeds = await _channel.invokeListMethod<int>('getSystemSeeds');
    return switch (seeds) {
      [final light, final dark] => (light: Color(light), dark: Color(dark)),
      _ => null,
    };
  }

  static Future<Color?> getAccentColor() async {
    final result = await _channel.invokeMethod<int>('getAccentColor');
    return result == null ? null : Color(result);
  }
}
