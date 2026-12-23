import 'dart:io';

import 'package:fl_clash/common/constant.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/color.dart';
import 'package:prism_ui/color_scheme.dart';

// The names the page gives the theme colors, in the order of defaultPrimaryColors.
final _accents = RegExp(r"'(\w+)'")
    .allMatches(
      RegExp(
        r'const ACCENTS = \[(.*?)\];',
      ).firstMatch(File('site/assets/scene.js').readAsStringSync())!.group(1)!,
    )
    .map((match) => match.group(1)!)
    .toList();

const _header =
    "/* The app's seededColorScheme of each theme color and style, written by\n"
    '   flutter test --update-goldens test/tool/site_palette_test.dart */\n';

const _supported = '(color: light-dark(#000, #fff))';

final _file = File('site/assets/palette.css');

typedef _Roles = Map<String, Color>;

String _hex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

ColorScheme _scheme(int index, ColorStyle style, Brightness brightness) =>
    seededColorScheme(
      seedColor: Color(defaultPrimaryColors[index]),
      brightness: brightness,
      style: style,
    );

// The page, card, block and inset levels `.agents/surfaces.md` gives each brightness.
_Roles _roles(int index, ColorStyle style, Brightness brightness) {
  final scheme = _scheme(index, style, brightness);
  final dark = brightness == Brightness.dark;
  return {
    'page': dark ? scheme.surface : scheme.surfaceContainer,
    'card': dark ? scheme.surfaceContainer : scheme.surfaceBright,
    'block': dark ? scheme.surfaceContainerHigh : scheme.surfaceContainer,
    'inset': scheme.surfaceContainerHighest,
    'on-surface': scheme.onSurface,
    'on-surface-variant': scheme.onSurfaceVariant,
    'primary': scheme.primary,
    'on-primary': scheme.onPrimary,
    'primary-container': scheme.primaryContainer,
    'on-primary-container': scheme.onPrimaryContainer,
    'success-fill': scheme.successFill,
    'on-success-fill': scheme.onSuccessFill,
  };
}

_Roles _textRoles(int index, ColorStyle style, Brightness brightness) {
  final scheme = _scheme(index, style, brightness);
  return {
    'success': scheme.success,
    'warning': scheme.warning,
    'error': scheme.error,
  };
}

String _single(String selector, _Roles roles, [String indent = '']) => [
  '$indent$selector {',
  for (final MapEntry(:key, :value) in roles.entries)
    '$indent  --$key: ${_hex(value)};',
  '$indent}\n',
].join('\n');

String _paired(String selector, _Roles light, _Roles dark) => [
  '  $selector {',
  for (final MapEntry(:key, :value) in light.entries)
    '    --$key: light-dark(${_hex(value)}, ${_hex(dark[key]!)});',
  '  }\n',
].join('\n');

String _palette() {
  _Roles initial(Brightness brightness) => {
    ..._roles(0, ColorStyle.vivid, brightness),
    ..._textRoles(0, ColorStyle.vivid, brightness),
  };
  final out = StringBuffer(_header)
    ..write('\n${_single(':root', initial(Brightness.light))}')
    ..write('\n@media (prefers-color-scheme: dark) {\n')
    ..write(_single(':root', initial(Brightness.dark), '  '))
    ..write('}\n')
    ..write('\n@supports $_supported {\n')
    ..write(
      _paired(
        ':root',
        _textRoles(0, ColorStyle.vivid, Brightness.light),
        _textRoles(0, ColorStyle.vivid, Brightness.dark),
      ),
    );
  for (final style in ColorStyle.values) {
    final accents = style == ColorStyle.monochrome
        ? _accents.take(1)
        : _accents;
    for (final (index, accent) in accents.indexed) {
      final selector = style == ColorStyle.monochrome
          ? '[data-style="${style.name}"]'
          : '[data-accent="$accent"][data-style="${style.name}"]';
      out.write('\n');
      out.write(
        _paired(
          selector,
          _roles(index, style, Brightness.light),
          _roles(index, style, Brightness.dark),
        ),
      );
    }
  }
  out.write('}\n');
  return out.toString();
}

void main() {
  test('every theme color has a name on the site', () {
    expect(_accents, hasLength(defaultPrimaryColors.length));
  });

  test('the roles the site writes once hold for every seed and style', () {
    for (final brightness in Brightness.values) {
      final text = _textRoles(0, ColorStyle.vivid, brightness);
      final mono = _roles(0, ColorStyle.monochrome, brightness);
      for (var index = 0; index < _accents.length; index++) {
        for (final style in ColorStyle.values) {
          expect(_textRoles(index, style, brightness), text);
        }
        expect(_roles(index, ColorStyle.monochrome, brightness), mono);
      }
    }
  });

  test('the site palette is the app scheme of every seed and style', () {
    final expected = _palette();
    final actual = _file.existsSync() ? _file.readAsStringSync() : '';
    if (autoUpdateGoldenFiles && actual != expected) {
      _file.writeAsStringSync(expected);
      return;
    }
    expect(actual, expected);
  });
}
