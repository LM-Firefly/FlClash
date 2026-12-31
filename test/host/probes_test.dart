import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/host/ip_quality.dart';
import 'package:fl_clash/host/probes.dart';
import 'package:fl_clash/providers/probes.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host.dart';

void main() {
  final sample =
      json.decode(
            File('services/host/tests/wire/probes.json').readAsStringSync(),
          )
          as JsonMap;

  test('what the host found is read as it tells it', () {
    final probes = probesTopic.decode(sample['topic']);

    final service = probes.services['claude']!;
    expect(service.state, ProbeState.found);
    expect(service.found?.region, 'US');
    expect(service.found?.chains, ['n', 'Proxy']);
    expect(
      probes.outbounds[''],
      const ExitEntry(
        state: ProbeState.found,
        found: IpInfo(ip: '1.1.1.1', countryCode: 'US'),
      ),
    );
    expect(probes.outbounds['n']?.state, ProbeState.failed);
    expect(probes.outbounds['m'], isNull);

    final found = probes.qualities['1.1.1.1']!;
    expect((found.isLoading, found.failures), (false, null));
    expect(found.quality?.organization, 'Example');
    expect(found.quality?.asn, 64500);
    expect(found.quality?.reports.single.source, IpQualitySource.ipQuery);
  });

  test('every source and every reason of the host is known', () {
    final failed = probesTopic.decode(sample['topic']).qualities['2.2.2.2']!;

    expect(failed.quality, isNull);
    final sources = {for (final failure in failed.failures!) failure.source};
    expect(sources, IpQualitySource.values.toSet());
    final reasons = {for (final failure in failed.failures!) failure.status};
    expect(reasons, IpQualitySourceStatus.values.toSet());
  });

  hostWidgets('the host hears once of all that is watched', (tester) async {
    final watched = WatchedProbes(true)
      ..watch(ProbeKind.qualities, '2.2.2.2')
      ..watch(ProbeKind.qualities, '1.1.1.1')
      ..watch(ProbeKind.outbounds, 'n')
      ..watch(ProbeKind.outbounds, '')
      ..watch(ProbeKind.outbounds, '')
      ..watch(ProbeKind.services, 'claude');
    List<Object?> told() => [
      for (final (method, params) in widgetStore.calls)
        if (method == 'probe.watch') params,
    ];
    await tester.pump();
    expect(told(), [sample['watch']]);

    watched.unwatch(ProbeKind.outbounds, '');
    await tester.pump();
    expect(told(), hasLength(1), reason: 'another still watches it');

    watched.shown = false;
    await tester.pump();
    expect(told().last, {...sample['watch']! as JsonMap, 'shown': false});

    watched
      ..unwatch(ProbeKind.qualities, '2.2.2.2')
      ..unwatch(ProbeKind.qualities, '1.1.1.1')
      ..unwatch(ProbeKind.outbounds, 'n')
      ..unwatch(ProbeKind.outbounds, '')
      ..unwatch(ProbeKind.services, 'claude');
    await tester.pump();
    expect(told().last, isEmpty);
    expect(told(), hasLength(3));
  });
}
