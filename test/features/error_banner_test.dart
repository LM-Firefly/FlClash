import 'dart:async';

import 'package:fl_clash/features/form/custom_issue.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

void main() {
  Future<({double before, double after, double rest})> rowTops(
    WidgetTester tester, {
    required Duration messageAfter,
  }) async {
    final message = ValueNotifier<String?>(null);
    addTearDown(message.dispose);
    await tester.pumpWidget(const TestApp(child: SizedBox()));
    unawaited(
      globalState.navigatorKey.currentState!.push(
        CardPageRoute<void>(
          builder: (_) => ValueListenableBuilder(
            valueListenable: message,
            builder: (_, message, _) => ArrivalHold(
              ready: message != null,
              child: Column(
                children: [
                  ErrorBanner(message: message),
                  const Text('row'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    double top() => tester.getTopLeft(find.text('row')).dy;
    await tester.pump();
    await tester.pump(messageAfter);
    await tester.pump(const Duration(milliseconds: 16));
    final before = top();
    message.value = 'broken';
    await tester.pump();
    final after = top();
    await tester.pumpAndSettle();
    return (before: before, after: after, rest: top());
  }

  testWidgets('a message in before the page moves takes its height at once', (
    tester,
  ) async {
    final tops = await rowTops(
      tester,
      messageAfter: const Duration(milliseconds: 20),
    );
    expect(tops.after, greaterThan(tops.before));
    expect(tops.after, tops.rest);
  });

  testWidgets('a later message grows in', (tester) async {
    final tops = await rowTops(tester, messageAfter: arrivalHoldLimit * 2);
    expect(tops.after, tops.before);
    expect(tops.rest, greaterThan(tops.after));
  });
}
