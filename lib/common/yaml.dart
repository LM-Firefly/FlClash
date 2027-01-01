import 'package:yaml/yaml.dart';

/// Applies `<<` merge keys as mihomo does; package:yaml keeps them as keys.
Object? loadPlainYaml(String content) => _plainYaml(loadYaml(content));

Object? _plainYaml(Object? node) => switch (node) {
  YamlMap() => _plainYamlMap(node),
  YamlList() => [for (final item in node) _plainYaml(item)],
  _ => node,
};

Map<String, Object?> _plainYamlMap(YamlMap node) {
  final map = <String, Object?>{};
  final merged = <Object?>[];
  for (final MapEntry(:key, :value) in node.entries) {
    if (key == '<<') {
      merged.addAll(value is YamlList ? value : [value]);
    } else {
      map[key.toString()] = _plainYaml(value);
    }
  }
  for (final item in merged) {
    if (item is YamlMap) {
      for (final MapEntry(:key, :value) in _plainYamlMap(item).entries) {
        map.putIfAbsent(key, () => value);
      }
    }
  }
  return map;
}

final _yamlQuoted = RegExp(r'''^(?:'(?:[^']|'')*'|"(?:[^"\\]|\\.)*")''');

bool isYamlQuoted(String text) => text.startsWith("'") || text.startsWith('"');

/// Where a comment follows the scalar [text] opens with, or -1.
int yamlCommentStart(String text) {
  if (text.startsWith('#')) {
    return 0;
  }
  if (!isYamlQuoted(text)) {
    return text.indexOf(' #');
  }
  final quoted = _yamlQuoted.firstMatch(text);
  return quoted == null ? -1 : text.indexOf(' #', quoted.end);
}

String stripYamlComment(String text) {
  final start = yamlCommentStart(text);
  return start < 0 ? text : text.substring(0, start).trimRight();
}

String unquoteYaml(String text) {
  final value = stripYamlComment(text.trim());
  if (value.length >= 2 &&
      (value.startsWith("'") && value.endsWith("'") ||
          value.startsWith('"') && value.endsWith('"'))) {
    return value.substring(1, value.length - 1);
  }
  return value;
}
