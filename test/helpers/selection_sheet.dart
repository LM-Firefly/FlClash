import 'package:fl_clash/features/form/form.dart';
import 'package:flutter_test/flutter_test.dart';

Finder inSelectionSheet(String text) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) => widget is SelectionSheet,
    description: 'selection sheet',
  ),
  matching: find.text(text),
);

Future<void> openSection(WidgetTester tester, String label) async {
  await tester.tap(inSelectionSheet(label));
  await tester.pumpAndSettle();
}

Future<void> pickInSection(
  WidgetTester tester,
  String label,
  String item,
) async {
  await openSection(tester, label);
  await tester.tap(inSelectionSheet(item));
  await tester.pumpAndSettle();
}
