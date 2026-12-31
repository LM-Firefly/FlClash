import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'sources.dart';

const _rows = r'(?:Selected)?DecorationListItem|ListRow|ListItem(?:<\w+>)?';

final _heights = {
  RegExp(r'\bitemExtent: (?!itemExtent\b)'): 'pass estimatedItemExtent instead',
  RegExp(r'^ +(?:this|super)\.min(?:Tile)?Height,', multiLine: true):
      'a row takes no height',
  RegExp(
    r'\b(?:SizedBox|Container)\(\s*height: [^;]{0,80}?child: (?:const )?'
    '(?:$_rows)'
    r'(?:\.\w+)?\(',
  ): 'pad the row instead',
};

const _allowed = {
  'lib/features/connection/mitm_body.dart': 'the lines of a hex view',
  'lib/features/editor/completion_popup.dart': 'a popup under the caret',
  'lib/views/connection/capture_hosts.dart': 'a table',
  'lib/views/dashboard/widgets/connections_table.dart': 'a table',
  'lib/views/usage/usage_table.dart': 'a table',
  'plugins/prism_ui/lib/popup.dart': 'a popup menu',
};

void main() {
  test('list rows stand by their content and the padding around it', () {
    final offenders = <String>[];
    final used = <String>{};
    for (final entity in sourceEntities(uiSourceRoots)) {
      if (entity is! File || !entity.path.endsWith('.dart')) {
        continue;
      }
      final path = p.relative(entity.path);
      final source = entity.readAsStringSync();
      for (final MapEntry(key: height, value: advice) in _heights.entries) {
        for (final match in height.allMatches(source)) {
          if (_allowed.containsKey(path)) {
            used.add(path);
            continue;
          }
          final line = '\n'.allMatches(source.substring(0, match.start)).length;
          offenders.add('$path:${line + 1} — ${match[0]!.trim()}: $advice.');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
    expect(_allowed.keys.toSet().difference(used), isEmpty);
  });
}
