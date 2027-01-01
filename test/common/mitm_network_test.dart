import 'package:fl_clash/common/mitm_network.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a change replaces whole lists and single domains only', () {
    const later = MitmNetwork(
      nameserver: MitmListEdit(replace: true, before: ['b']),
      defaultNameserver: MitmListEdit(after: ['c']),
      hosts: {
        'x.test': ['2.2.2.2'],
      },
    );
    final changes = const MitmNetwork(
      nameserver: MitmListEdit(after: ['a']),
      defaultNameserver: MitmListEdit(replace: true, before: ['a']),
      hosts: {
        'x.test': ['1.1.1.1'],
        'y.test': ['1.1.1.1'],
      },
    ).changes;
    expect(
      [for (final change in changes) change.replacedBy(later)],
      [true, false, true, false],
    );
    expect(
      [for (final change in changes) change.replaces],
      [false, true, true, true],
    );
  });
}
