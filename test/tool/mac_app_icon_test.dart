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
    expect(svg, isNot(contains('#edf2ff')));
    String? opacityOf(String id, String offset) {
      final gradient = RegExp(
        '<radialGradient id="$id"[\\s\\S]*?</radialGradient>',
      ).firstMatch(svg)![0]!;
      return RegExp(
        '<stop offset="${RegExp.escape(offset)}" [^>]*stop-opacity="([^"]+)"',
      ).firstMatch(gradient)?[1];
    }

    expect(opacityOf('warm', '0'), '0.2');
    expect(opacityOf('warm', '0.45'), '0.13');
    expect(opacityOf('cool', '0'), '0.15');
    expect(opacityOf('cool', '0.45'), '0.1');
  });

  test('the dark art changes only the shadow and lights of app.svg', () {
    final source = File('assets_source/images/icon/app.svg').readAsStringSync();

    final svg = darkArtDocument(source, 1024);

    for (final light in [
      'fill="#ff6a5c" transform="translate(0 19.72)" filter="url(#glow)" opacity="0.28"',
      'fill="#120204" transform="translate(0 4.28)" filter="url(#drop)" opacity="0.7"',
      'fill="#ffffff" mask="url(#innerlight)" opacity="0.15"',
      'fill="#ffc2ae" mask="url(#toplight)" opacity="0.28"',
    ]) {
      expect(svg, contains(light));
    }
    final body = RegExp(r'<g id="body">[\s\S]*?\n    </g>');
    expect(body.firstMatch(svg)![0], body.firstMatch(source)![0]);
    expect(
      () => darkArtDocument(source.replaceFirst('#ff9789', '#ff9788'), 1024),
      throwsStateError,
    );
  });

  test('the macOS icon swaps both layers under the dark icon style', () {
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
    for (final name in ['art', 'plate']) {
      expect(layers[name], isNot(contains('image-name')));
      expect(layers[name]!['image-name-specializations'], [
        {'value': '$name.png'},
        {'appearance': 'dark', 'value': '${name}_dark.png'},
      ]);
    }
    for (final name in [
      'art.png',
      'art_dark.png',
      'plate.png',
      'plate_dark.png',
    ]) {
      expect(File('$icon/Assets/$name').existsSync(), isTrue, reason: name);
    }
  });
}
