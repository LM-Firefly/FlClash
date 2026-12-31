import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';

/// Rows are numbered from the top of the screen down, whichever way they stack.
void main() {
  const count = 5;
  const selected = 2;

  Finder rowOf(int number) =>
      find.widgetWithText(DecorationListItem, 'row $number');

  Future<void> pump(
    WidgetTester tester, {
    bool reverse = false,
    TextDirection textDirection = TextDirection.ltr,
  }) => tester.pumpWidget(
    HostApp(
      home: Directionality(
        textDirection: textDirection,
        child: HostScaffold(
          body: PrismListView(
            reverse: reverse,
            itemCount: count,
            itemBuilder: (_, index) {
              final number = reverse ? count - 1 - index : index;
              final row = DecorationListItem(
                title: Text('row $number'),
                onPressed: () {},
              );
              return ItemPositionProvider(
                position: ItemPosition.get(number, count),
                child: number == selected ? RecordSelectedRow(child: row) : row,
              );
            },
          ),
        ),
      ),
    ),
  );

  bool hasLine(WidgetTester tester, int number) {
    final color = Divider.colorOf(tester.element(rowOf(number))).toARGB32();
    final pattern = paints
      ..something(
        (method, arguments) =>
            method == #drawRect &&
            (arguments[1] as Paint).color.toARGB32() == color,
      );
    return (pattern as Matcher).matches(
      tester.renderObject(rowOf(number)),
      <dynamic, dynamic>{},
    );
  }

  List<bool> linesOf(WidgetTester tester) => [
    for (var number = 0; number < count; number++) hasLine(tester, number),
  ];

  /// What the row last painted, a new layer each time it paints again.
  Layer? pictureOf(WidgetTester tester, int number) {
    RenderObject node = tester.renderObject(rowOf(number));
    while (!node.isRepaintBoundary) {
      node = node.parent!;
    }
    return node.debugLayer!.firstChild;
  }

  for (final reverse in [false, true]) {
    final kind = reverse ? 'reversed' : 'forward';

    for (final (name, pressed, lines) in [
      ('a selected row', selected, [true, false, false, true, false]),
      (
        'the row below a selected one',
        selected + 1,
        [true, true, false, false, false],
      ),
    ]) {
      testWidgets('pressing $name of a $kind list hides the lines on both its '
          'edges until release', (tester) async {
        await pump(tester, reverse: reverse);
        expect(linesOf(tester), [true, true, true, true, false]);
        final above = pictureOf(tester, pressed - 1);

        final gesture = await tester.startGesture(
          tester.getCenter(rowOf(pressed)),
        );
        // A list waits to see whether the touch scrolls it.
        await tester.pump(const Duration(milliseconds: 200));
        expect(linesOf(tester), lines);
        expect(pictureOf(tester, pressed - 1), isNot(same(above)));

        await gesture.up();
        await tester.pumpAndSettle();
        expect(linesOf(tester), [true, true, true, true, false]);
      });
    }
  }

  testWidgets('a selected row is marked halfway down its start edge', (
    tester,
  ) async {
    for (final textDirection in TextDirection.values) {
      await pump(tester, textDirection: textDirection);

      final row = find.byType(RecordSelectedRow);
      final size = tester.getSize(row);
      final left = textDirection == TextDirection.rtl ? size.width - 3 : 0.0;
      final mark = AppRadius.full.toRSuperellipse(
        Rect.fromLTWH(left, (size.height - 16) / 2, 3, 16),
      );
      final color = tester.element(row).colorScheme.primary.toARGB32();
      expect(
        tester.renderObject(row),
        paints..something(
          (method, arguments) =>
              method == #drawRSuperellipse &&
              arguments[0] == mark &&
              (arguments[1] as Paint).color.toARGB32() == color,
        ),
        reason: '$textDirection',
      );
    }
  });
}
