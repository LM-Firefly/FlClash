import 'package:fl_clash/common/iterable.dart';
import 'package:test/test.dart';

void main() {
  group('ListExt.truncate', () {
    test('removes from beginning when over max', () {
      final list = [1, 2, 3, 4, 5];
      list.truncate(3);
      expect(list, [3, 4, 5]);
    });

    test('does nothing when within max', () {
      final list = [1, 2, 3];
      list.truncate(5);
      expect(list, [1, 2, 3]);
    });

    test('does nothing when maxLength is 0', () {
      final list = [1, 2, 3];
      list.truncate(0);
      expect(list, [1, 2, 3]);
    });
  });

  group('RowsExt', () {
    const rows = [_Row(1), _Row(2), _Row(3)];
    List<int> ids(List<_Row> rows) => [for (final row in rows) row.id];

    final edits = <String, (List<_Row> Function(List<_Row> rows), List<int>)>{
      'without': ((rows) => rows.without({2}), [1, 3]),
      'inserted first': (
        (rows) => rows.inserted([const _Row(4)]),
        [4, 1, 2, 3],
      ),
      'inserted after': (
        (rows) => rows.inserted(const [_Row(4), _Row(5)], after: 2),
        [1, 2, 4, 5, 3],
      ),
      'inserted after one that is gone': (
        (rows) => rows.inserted([const _Row(4)], after: 9),
        [1, 2, 3],
      ),
      'moved first': ((rows) => rows.moved(3), [3, 1, 2]),
      'moved down': ((rows) => rows.moved(1, after: 3), [2, 3, 1]),
      'moved after one that is gone': (
        (rows) => rows.moved(1, after: 9),
        [1, 2, 3],
      ),
      'moved when gone': ((rows) => rows.moved(9), [1, 2, 3]),
      'arranged': ((rows) => rows.arranged([3, 9, 1]), [3, 1, 2]),
    };
    for (final MapEntry(key: name, value: (edit, expected)) in edits.entries) {
      test('$name comes to the same when run again', () {
        final once = edit(rows);
        expect(ids(once), expected);
        expect(ids(edit(once)), expected);
      });
    }
  });

  group('ListExt.copyAndReorder', () {
    test('uses final insertion index when moving an item forward', () {
      final result = ['a', 'b', 'c', 'd'].copyAndReorder(1, 3);

      expect(result, ['a', 'c', 'd', 'b']);
    });

    test('uses final insertion index when moving an item backward', () {
      final result = ['a', 'b', 'c', 'd'].copyAndReorder(3, 1);

      expect(result, ['a', 'd', 'b', 'c']);
    });

    test('does not mutate original list', () {
      final list = ['a', 'b', 'c'];
      final result = list.copyAndReorder(0, 2);

      expect(list, ['a', 'b', 'c']);
      expect(result, ['b', 'c', 'a']);
    });
  });

  group('ListExt.safeLast', () {
    test('returns last element', () {
      expect([1, 2, 3].safeLast(0), 3);
    });

    test('returns default for empty list', () {
      expect(<int>[].safeLast(0), 0);
    });
  });

  group('ListExt.addOrRemove', () {
    test('adds when not present', () {
      final list = [1, 2, 3];
      list.addOrRemove(4);
      expect(list, [1, 2, 3, 4]);
    });

    test('removes when present', () {
      final list = [1, 2, 3];
      list.addOrRemove(2);
      expect(list, [1, 3]);
    });
  });

  group('SetExt.addOrRemove', () {
    test('adds when not present', () {
      final set = {1, 2, 3};
      set.addOrRemove(4);
      expect(set, {1, 2, 3, 4});
    });

    test('removes when present', () {
      final set = {1, 2, 3};
      set.addOrRemove(2);
      expect(set, {1, 3});
    });
  });
}

class _Row implements HasId {
  @override
  final int id;

  const _Row(this.id);
}
