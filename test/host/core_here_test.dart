import 'package:fl_clash/host/here.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a Core that could not be opened is opened again when asked', () async {
    var opens = 0;
    final here = CoreHere(() async {
      opens++;
      throw StateError('no library');
    }, onLost: () => fail('it was never there'));

    final asked = [here.attach(), here.attach()];
    for (final attached in asked) {
      await expectLater(attached, throwsStateError);
    }
    expect(opens, 1);

    await expectLater(here.restart(), throwsStateError);
    expect(opens, 2);
  });
}
