import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/test_app.dart';
import 'package:prism_ui/prism_ui.dart';

void _noop() {}

const _width = 390.0;

const _data = [
  IconButtonData(glyph: AppGlyphs.delete, tooltip: 'Delete', onPressed: _noop),
  IconButtonData(
    glyph: AppGlyphs.selectAll,
    tooltip: 'Select all',
    onPressed: _noop,
  ),
];

Future<void> _pumpHeader(WidgetTester tester, Widget header) async {
  tester.view.physicalSize = const Size(_width, 200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    TestApp(
      child: Builder(
        builder: (context) {
          globalState.measure = Measure.of(context, 1);
          return Surface(
            child: Align(alignment: Alignment.topCenter, child: header),
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a list header ends its last glyph\'s ink on the lists\' inner '
      'inset, its tap targets side by side', (tester) async {
    await _pumpHeader(
      tester,
      Builder(
        builder: (context) => Padding(
          padding: context.listInsets.page(),
          child: const ListHeader(title: 'Exclude SSIDs', actions: _data),
        ),
      ),
    );
    final context = tester.element(find.byType(ListHeader));
    final insets = ListInsets.of(context);
    final glyph = tester.getRect(find.byGlyph(AppGlyphs.selectAll));
    final ink = listLeadingGlyphInkInset * glyph.width / Glyph.size;
    final first = tester.getRect(find.byTooltip('Delete'));
    final second = tester.getRect(find.byTooltip('Select all'));

    expect(
      _width - (glyph.right - ink),
      closeTo(insets.margin + insets.leading, 0.001),
    );
    expect(second.left, first.right);
  });

  testWidgets('a header sets its label a glyph gap past its glyph, and the '
      'glyph ink on the lists inner inset', (tester) async {
    await _pumpHeader(
      tester,
      const InfoHeader(
        info: Info(label: 'Added rules', glyph: AppGlyphs.rules),
      ),
    );
    final context = tester.element(find.byType(InfoHeader));
    final insets = ListInsets.of(context);
    final glyph = tester.getRect(find.byGlyph(AppGlyphs.rules));
    final label = tester.getRect(find.text('Added rules'));
    final bare = listLeadingGlyphInkInset * glyph.width / Glyph.size;

    expect(glyph.left + bare, closeTo(insets.margin + insets.leading, 0.001));
    expect(label.left - glyph.right, infoHeaderGlyphGap);
  });

  testWidgets('an info header ends its actions where a list header does and '
      'keeps its label where it stands without them', (tester) async {
    await _pumpHeader(
      tester,
      Builder(
        builder: (context) => Padding(
          padding: context.listInsets.page(),
          child: const ListHeader(title: 'Exclude SSIDs', actions: _data),
        ),
      ),
    );
    final list = tester.getRect(find.byGlyph(AppGlyphs.selectAll));
    Offset labelInHeader() =>
        tester.getTopLeft(find.text('Added rules')) -
        tester.getTopLeft(find.byType(InfoHeader));
    await _pumpHeader(
      tester,
      const InfoHeader(
        info: Info(label: 'Added rules', glyph: AppGlyphs.rules),
      ),
    );
    final bare = labelInHeader();
    final bareSize = tester.getSize(find.byType(InfoHeader));
    await _pumpHeader(
      tester,
      const InfoHeader(
        info: Info(label: 'Added rules', glyph: AppGlyphs.rules),
        actions: _data,
      ),
    );
    final info = tester.getRect(find.byGlyph(AppGlyphs.selectAll));
    final surface = tester.widget<PressSurface>(
      find.ancestor(
        of: find.byTooltip('Select all'),
        matching: find.byType(PressSurface),
      ),
    );

    expect(info.right, list.right);
    expect(labelInHeader(), bare);
    expect(tester.getSize(find.byType(InfoHeader)), bareSize);
    expect(surface.fill.a, 0);
  });

  testWidgets('actions stand bare beside a list header\'s title, which keeps '
      'the place and height it has without them', (tester) async {
    Offset titleInHeader() =>
        tester.getTopLeft(find.text('Rules')) -
        tester.getTopLeft(find.byType(ListHeader));
    await _pumpHeader(tester, const ListHeader(title: 'Rules'));
    final bare = titleInHeader();
    final bareSize = tester.getSize(find.byType(ListHeader));
    await _pumpHeader(tester, const ListHeader(title: 'Rules', actions: _data));
    final title = tester.getRect(find.text('Rules'));
    final glyph = tester.getRect(find.byGlyph(AppGlyphs.delete));
    final surface = tester.widget<PressSurface>(
      find.ancestor(
        of: find.byTooltip('Delete'),
        matching: find.byType(PressSurface),
      ),
    );
    final context = tester.element(find.byGlyph(AppGlyphs.delete));

    expect(titleInHeader(), bare);
    expect(tester.getSize(find.byType(ListHeader)), bareSize);
    expect(glyph.center.dy, closeTo(title.center.dy, 0.5));
    expect(surface.fill.a, 0);
    expect(IconTheme.of(context).color, context.colorScheme.primary);
    expect(tester.widget<GlyphIcon>(find.byGlyph(AppGlyphs.delete)).fill, 0);
  });

  testWidgets('a list header\'s action takes a press above its glyph but not '
      'one on the card below the header', (tester) async {
    final semantics = tester.ensureSemantics();
    var pressed = 0;
    await _pumpHeader(
      tester,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListHeader(
            title: 'Rules',
            actions: [
              IconButtonData(
                glyph: AppGlyphs.delete,
                tooltip: 'Delete',
                onPressed: () => pressed++,
              ),
            ],
          ),
          const SizedBox(height: 44),
        ],
      ),
    );
    final glyph = tester.getRect(find.byGlyph(AppGlyphs.delete));
    final header = tester.getRect(find.byType(ListHeader));

    await tester.tapAt(Offset(glyph.center.dx, glyph.top - 8));
    await tester.tapAt(Offset(glyph.center.dx, header.bottom - 1));
    expect(pressed, 2);
    await tester.tapAt(Offset(glyph.center.dx, header.bottom + 1));
    expect(pressed, 2);
    expect(
      tester.getSemantics(find.byTooltip('Delete')),
      isSemantics(isButton: true, tooltip: 'Delete', isEnabled: true),
    );
    semantics.dispose();
  });

  testWidgets('a toggled list header action stands on a filled circle and '
      'reads as selected', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpHeader(
      tester,
      const ListHeader(
        title: 'Rules',
        actions: [
          IconButtonData(
            glyph: AppGlyphs.delete,
            tooltip: 'Sort',
            isSelected: true,
            onPressed: _noop,
          ),
        ],
      ),
    );
    final context = tester.element(find.byType(ListHeader));
    final circle = find.ancestor(
      of: find.byGlyph(AppGlyphs.delete),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is ShapeDecoration &&
            (widget.decoration as ShapeDecoration).color ==
                context.colorScheme.primary,
      ),
    );

    expect(circle, findsOneWidget);
    expect(
      tester.getSemantics(find.byTooltip('Sort')),
      isSemantics(isButton: true, isSelected: true),
    );
    semantics.dispose();
  });

  testWidgets('under reduced motion and after rapid presses, a list header\'s '
      'action rests where it started and counts every press', (tester) async {
    var pressed = 0;
    await _pumpHeader(
      tester,
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: ListHeader(
          title: 'Rules',
          actions: [
            IconButtonData(
              glyph: AppGlyphs.delete,
              tooltip: 'Delete',
              onPressed: () => pressed++,
            ),
          ],
        ),
      ),
    );
    final rest = tester.getRect(find.byGlyph(AppGlyphs.delete));
    await tester.tap(find.byTooltip('Delete'));
    await tester.pump();

    expect(pressed, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.getRect(find.byGlyph(AppGlyphs.delete)), rest);

    for (var i = 1; i < 12; i++) {
      await tester.tap(find.byTooltip('Delete'));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(pressed, 12);
    expect(tester.getRect(find.byGlyph(AppGlyphs.delete)), rest);
  });
}
