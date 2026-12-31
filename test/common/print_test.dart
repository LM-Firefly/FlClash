import 'package:fl_clash/common/print.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compactError keeps the message', () {
    expect(compactError(StateError('boom')), contains('boom'));
  });
}
