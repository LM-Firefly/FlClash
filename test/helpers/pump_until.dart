import 'package:flutter_test/flutter_test.dart';

/// What a tap starts runs on real async time while the view advances on the test
/// clock, so each turn yields to both.
Future<void> pumpUntil(WidgetTester tester, bool Function() holds) async {
  for (var turn = 0; !holds(); turn++) {
    if (turn == 100) {
      fail('the expected state never came');
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}
