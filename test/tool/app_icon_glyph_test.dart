import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

import '../../tool/generate_app_icons.dart';

void main() {
  final source = File('assets_source/images/icon/app.svg').readAsStringSync();
  final body = RegExp(
    r'<g id="body">[\s\S]*?</g>\s*</g>',
  ).firstMatch(source)![0]!;

  String edited(String Function(String body) edit) {
    final next = edit(body);
    expect(next, isNot(body));
    return source.replaceFirst(body, next);
  }

  test('an equivalent XML rewrite of app.svg changes no text product', () {
    final document = XmlDocument.parse(source);
    for (final element in document.descendantElements) {
      final attributes = [
        for (final attribute in element.attributes.reversed)
          XmlAttribute(
            attribute.name,
            attribute.value,
            XmlAttributeType.SINGLE_QUOTE,
          ),
      ];
      element.attributes
        ..clear()
        ..addAll(attributes);
    }
    final rewritten = document.toXmlString();
    expect(
      rewritten,
      contains("<line stroke-width='46.32' stroke='url(#relief1)'"),
    );

    expect(_texts(rewritten), _texts(source));
  });

  test('the tracked vectors and gradients are those app.svg gives', () {
    for (final MapEntry(key: path, value: text) in _texts(source).entries) {
      expect(File(path).readAsStringSync(), text, reason: path);
    }
  });

  test('the inner light strokes in the color of its element', () {
    const light = 'fill="#ffffff" mask="url(#innerlight)"';
    expect(source, contains(light));
    final vector = _drawable(
      source.replaceFirst(light, 'fill="#ffeecc" mask="url(#innerlight)"'),
      'ic_launcher_glyph',
    );
    expect(vector, contains('android:strokeColor="#FFFFEECC"'));
  });

  test('each relief lights the part that names its gradient', () {
    final glyph = _Glyph(source);
    final bar = glyph.reliefs.singleWhere(
      (relief) => relief.path == '${glyph.base.path.split('Z').first}Z',
    );
    expect(glyph.svg(bar.number('startX')), closeTo(111.09, .02));
    expect(glyph.svg(bar.number('startY')), closeTo(63.87, .02));
  });

  test('reordering the parts of #body keeps each relief on its part', () {
    final lines = [
      for (final line in RegExp(r'<line [^>]*>').allMatches(body)) line[0]!,
    ];
    expect(lines, hasLength(2));
    final swapped = edited(
      (body) => body
          .replaceFirst(lines[0], '\u0000')
          .replaceFirst(lines[1], lines[0])
          .replaceFirst('\u0000', lines[1]),
    );

    Map<String, String> pairs(String svg) => {
      for (final relief in _Glyph(svg).reliefs) relief.path: relief.gradient,
    };
    expect(pairs(swapped), pairs(source));
    expect(pairs(source), hasLength(3));
  });

  test('the base color is the gradient #body fills the glyph with', () {
    final face = _Glyph(source);
    expect(face.svg(face.base.number('startX')), closeTo(71.19, .02));

    final glyph = _Glyph(
      edited(
        (body) =>
            body.replaceFirst('fill="url(#face)"', 'fill="url(#basecolor)"'),
      ),
    );
    expect(glyph.svg(glyph.base.number('startX')), closeTo(133.93, .02));
    expect(glyph.svg(glyph.base.number('endY')), closeTo(246.11, .02));
    expect(glyph.base.gradient, contains('android:color="#FFFFFEFD"'));
  });

  test('the reliefs take the scale of their own group', () {
    final glyph = _Glyph(
      edited(
        (body) => body.replaceFirst(
          '<g transform="translate(120 120) scale(.76) translate(-120 -120)"',
          '<g transform="translate(120 120) scale(.74) translate(-120 -120)"',
        ),
      ),
    );
    expect(glyph.radius(glyph.base), closeTo(23.16 * .76, .02));
    for (final relief in glyph.reliefs) {
      expect(glyph.radius(relief), closeTo(23.16 * .74, .02));
    }
    final bar = glyph.reliefs.first;
    expect(glyph.svg(bar.number('startX')), closeTo(111.32, .02));
    expect(glyph.svg(bar.number('endY')), closeTo(95.04, .02));
  });
}

/// The glyph vector of an app.svg, read back in app.svg's coordinates: its
/// group scales about (120, 120), the center app.svg scales the glyph about,
/// and then only moves the glyph to the middle.
final class _Glyph {
  _Glyph(String svg) {
    final vector = _drawable(svg, 'ic_splash_glyph');
    _scale = double.parse(
      RegExp(r'android:scaleX="([\d.]+)"').firstMatch(vector)![1]!,
    );
    _layers = [
      for (final path in RegExp(
        r'<path android:pathData="([^"]+)">([\s\S]*?)</path>',
      ).allMatches(vector))
        (path: path[1]!, gradient: path[2]!),
    ];
  }

  late final double _scale;
  late final List<_Layer> _layers;

  _Layer get base => _layers.first;

  Iterable<_Layer> get reliefs => _layers.skip(1);

  double svg(double value) => 120 + _scale * (value - 120);

  double radius(_Layer layer) =>
      _scale * double.parse(RegExp(r'A([\d.]+),').firstMatch(layer.path)![1]!);
}

typedef _Layer = ({String path, String gradient});

extension on _Layer {
  double number(String name) => double.parse(
    RegExp('android:$name="([-\\d.]+)"').firstMatch(gradient)![1]!,
  );
}

Map<String, String> _texts(String source) => {
  for (final product in iconProducts(source))
    if (product is TextProduct) product.path: product.text,
};

String _drawable(String source, String name) =>
    _texts(source)['android/app/src/main/res/drawable/$name.xml']!;
