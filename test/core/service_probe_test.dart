import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/host/probes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ServiceProbeStatus', () {
    test('maps every status the Core can report', () {
      for (final status in ServiceProbeStatus.values) {
        expect(ServiceProbeStatus.byId(status.id), status);
      }
    });

    test('an unknown status reads as a failure rather than throwing', () {
      expect(ServiceProbeStatus.byId('brand-new'), ServiceProbeStatus.failed);
    });
  });

  group('ServiceTarget', () {
    test('ids are unique', () {
      final ids = ServiceTarget.values.map((target) => target.id).toSet();
      expect(ids, hasLength(ServiceTarget.values.length));
    });

    test('resolves an id back to its target', () {
      expect(ServiceTarget.byId('disney-plus'), ServiceTarget.disneyPlus);
      expect(ServiceTarget.byId('nope'), isNull);
    });
  });

  group('orderServiceTargets', () {
    test('an empty order keeps the declared one', () {
      expect(orderServiceTargets(const []), ServiceTarget.values);
    });

    test('drops unknown and repeated ids and appends the missing', () {
      final ordered = orderServiceTargets(const [
        'netflix',
        'retired',
        'google',
        'netflix',
      ]);

      expect(ordered.take(2), [ServiceTarget.netflix, ServiceTarget.google]);
      expect(ordered.skip(2), [
        for (final target in ServiceTarget.values)
          if (target != ServiceTarget.netflix && target != ServiceTarget.google)
            target,
      ]);
    });
  });

  group('ServiceItem', () {
    const base = {
      'name': 'netflix',
      'checkedAt': 1700000000000,
      'epoch': 7,
      'version': 42,
    };

    test('reads what the Core says of a service', () {
      final check = ServiceItem.fromJson(const {
        ...base,
        'status': 'originals-only',
        'region': 'JP',
        'ip': '198.51.100.9',
        'delay': 87,
        'chains': ['JP-02', 'auto'],
      });

      expect(check.verdict, ServiceProbeStatus.originalsOnly);
      expect(check.region, 'JP');
      expect(check.ip, '198.51.100.9');
      expect(check.delay, 87);
      expect(check.node, 'JP-02');
      expect(check.chains, ['JP-02', 'auto']);
    });

    test('has nothing for what the Core leaves out', () {
      final check = ServiceItem.fromJson(const {...base, 'status': 'failed'});

      expect(check.verdict, ServiceProbeStatus.failed);
      expect(
        [check.delay, check.region, check.ip, check.node],
        [null, null, null, null],
      );
    });
  });
}
