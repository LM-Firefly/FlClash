import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/generate_app_icons.dart';

void main() {
  test('the dark plate draws the plate layer of app.svg as it stands', () {
    final source = File('assets_source/images/icon/app.svg').readAsStringSync();
    const cool = 'fill="url(#cool)"';
    final edited = source.replaceFirst(cool, '$cool opacity="0.5"');
    expect(edited, isNot(source));

    final svg = darkPlateDocument(edited, 1024);

    final layer = RegExp(r'<g id="plate-fill">[\s\S]*?</g>');
    expect(layer.firstMatch(svg)![0], layer.firstMatch(edited)![0]);
    expect(svg, endsWith('</defs><use xlink:href="#plate-fill"/></svg>'));
    expect(svg, contains('stop-color="#4a5684"'));
    expect(svg, isNot(contains('#d9e3ff')));
  });

  test('the macOS icon swaps only its plate under the dark icon style', () {
    const icon = 'macos/Runner/AppIcon.icon';
    final document =
        jsonDecode(File('$icon/icon.json').readAsStringSync())
            as Map<String, dynamic>;
    final layers = {
      for (final group in document['groups'] as List)
        for (final layer in (group as Map)['layers'] as List)
          (layer as Map)['name']: layer,
    };

    expect(layers.keys, ['art', 'plate']);
    expect(layers['art'], containsPair('image-name', 'art.png'));
    expect(layers['art'], isNot(contains('image-name-specializations')));
    expect(layers['plate'], isNot(contains('image-name')));
    expect(layers['plate']!['image-name-specializations'], [
      {'value': 'plate.png'},
      {'appearance': 'dark', 'value': 'plate_dark.png'},
    ]);
    for (final name in ['art.png', 'plate.png', 'plate_dark.png']) {
      expect(File('$icon/Assets/$name').existsSync(), isTrue, reason: name);
    }
  });
}
