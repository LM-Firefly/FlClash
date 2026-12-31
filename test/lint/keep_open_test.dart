import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'sources.dart';

final _opened = RegExp(r'\bshowFloatingDialog(<\w+>)?\(');

const _keeping = {'lib/common/dialog.dart', 'lib/ui/list_item.dart'};

void main() {
  test('what is typed into a dialog keeps the app from ending', () {
    final offenders = [
      for (final entity in sourceEntities())
        if (entity is File && entity.path.endsWith('.dart'))
          if (p.relative(entity.path) case final path
              when !_keeping.contains(path) &&
                  _opened.hasMatch(entity.readAsStringSync()))
            path,
    ];
    expect(offenders, isEmpty, reason: 'open it with dialogs.showCommonDialog');
  });
}
