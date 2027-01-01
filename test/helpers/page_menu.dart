import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter_test/flutter_test.dart';

import 'glyph_finders.dart';

/// Opens the overflow menu of the page on top.
Future<void> openPageMenu(WidgetTester tester) async {
  await tester.tap(find.byGlyph(AppGlyphs.more).last);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}
