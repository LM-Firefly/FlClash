import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/usage/usage_period.dart';
import 'package:fl_clash/views/usage/usage_summary.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../helpers/test_app.dart';

Future<void> _show(
  WidgetTester tester,
  UsagePeriod period,
  int offset, {
  int? selected,
}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final range = UsageRange(period, offset, DateTime(2024, 3, 14));
  await tester.pumpWidget(
    TestApp(
      wrapInProviderScope: true,
      child: SingleChildScrollView(
        child: UsageSummary(
          range: range,
          bars: List.filled(range.barCount, const UsageSum()),
          selected: selected,
          onSelect: (_) {},
          onOlder: () {},
          onNewer: () {},
          wide: false,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectHeader(WidgetTester tester, String first, String second) {
  expect(find.text(first), findsOneWidget);
  expect(find.text(second), findsOneWidget);
  expect(
    tester.getTopLeft(find.text(first)).dy,
    lessThan(tester.getTopLeft(find.text(second)).dy),
  );
}

void main() {
  setUpAll(initializeDateFormatting);

  for (final (period, offset, first, second) in [
    (UsagePeriod.day, 0, 'Today', 'Mar 14 Thu'),
    (UsagePeriod.day, 1, 'Yesterday', 'Mar 13 Wed'),
    (UsagePeriod.day, 2, 'Mar 12 Tue', '2 days ago'),
    (UsagePeriod.week, 0, 'This week', 'Mar 11 – Mar 17'),
    (UsagePeriod.week, 1, 'Last week', 'Mar 4 – Mar 10'),
    (UsagePeriod.week, 2, 'Feb 26 – Mar 3', '2 weeks ago'),
    (UsagePeriod.month, 0, 'This month', 'Mar 2024'),
    (UsagePeriod.month, 1, 'Last month', 'Feb 2024'),
    (UsagePeriod.month, 2, 'Jan 2024', '2 months ago'),
  ]) {
    testWidgets('${period.name} $offset back is headed $first, $second', (
      tester,
    ) async {
      await _show(tester, period, offset);

      _expectHeader(tester, first, second);
    });
  }

  testWidgets('a picked bar is named above its period', (tester) async {
    await _show(tester, UsagePeriod.week, 2, selected: 0);

    _expectHeader(tester, 'Feb 26 Mon', 'Feb 26 – Mar 3');
    expect(find.text('2 weeks ago'), findsNothing);
  });
}
