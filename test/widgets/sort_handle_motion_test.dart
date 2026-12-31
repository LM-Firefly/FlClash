import 'dart:typed_data';

import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';

const _pageKey = ValueKey('page');

Widget _sortableRow(
  ValueNotifier<bool> sorting,
  Widget trailing,
  TextDirection direction,
) => TestApp(
  child: RepaintBoundary(
    key: _pageKey,
    child: Directionality(
      textDirection: direction,
      child: HostScaffold(
        body: Padding(
          padding: const EdgeInsets.all(100),
          child: ValueListenableBuilder(
            valueListenable: sorting,
            builder: (_, value, _) => SortModeScope(
              sorting: value,
              child: SortableItem(
                index: 0,
                child: DecorationListItem(
                  title: const Text('a'),
                  trailing: trailing,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

/// The pixels of the page on both sides of [card], along its height.
Future<List<int>> _besideCard(WidgetTester tester, Rect card) async {
  final page = tester.renderObject<RenderRepaintBoundary>(find.byKey(_pageKey));
  final bytes = await tester.runAsync(() async {
    final image = await page.toImage();
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint32List();
  });
  final width = page.size.width.toInt();
  return [
    for (var y = card.top.toInt(); y < card.bottom; y++) ...[
      ...Uint32List.sublistView(
        bytes!,
        y * width,
        y * width + card.left.toInt(),
      ),
      ...Uint32List.sublistView(
        bytes,
        y * width + card.right.toInt(),
        (y + 1) * width,
      ),
    ],
  ];
}

void main() {
  for (final (label, trailing, direction) in [
    ('a switch', const Switch(value: true, onChanged: null), TextDirection.ltr),
    ('a chevron', const DisclosureIndicator(), TextDirection.ltr),
    (
      'a switch, right to left',
      const Switch(value: true, onChanged: null),
      TextDirection.rtl,
    ),
  ]) {
    testWidgets('the handle beside $label leaves past the card unseen', (
      tester,
    ) async {
      final sorting = ValueNotifier(true);
      addTearDown(sorting.dispose);
      await tester.pumpWidget(_sortableRow(sorting, trailing, direction));
      final card = tester.getRect(find.byType(DecorationListItem));
      final beside = await _besideCard(tester, card);

      sorting.value = false;
      await tester.pump();
      late Rect handle;
      while (find.byType(SortHandle).evaluate().isNotEmpty) {
        handle = tester.getRect(find.byType(SortHandle));
        expect(await _besideCard(tester, card), beside);
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(handle.overlaps(card), isFalse);
      expect(find.byType(DecorationListItem), isNot(paints..clipRect()));
    });
  }

  testWidgets('a sort toggled midway carries on from where the handle is', (
    tester,
  ) async {
    final sorting = ValueNotifier(false);
    addTearDown(sorting.dispose);
    await tester.pumpWidget(
      _sortableRow(sorting, const GlyphIcon(AppGlyphs.info), TextDirection.ltr),
    );
    double left() => tester.getTopLeft(find.byType(SortHandle)).dx;

    sorting.value = true;
    await tester.pump();
    for (final next in [false, true, false]) {
      await tester.pump(const Duration(milliseconds: 90));
      final before = left();
      sorting.value = next;
      await tester.pump();
      expect(left(), moreOrLessEquals(before));
    }
    await tester.pumpAndSettle();

    expect(find.byType(SortHandle), findsNothing);
    expect(find.byGlyph(AppGlyphs.info).hitTestable(), findsOneWidget);
  });
}
