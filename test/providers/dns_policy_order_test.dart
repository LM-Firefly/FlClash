import 'dart:convert';

import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/state_rows.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';

const _id = 1;

Dns _dns(List<String> domains) => Dns.fromJson({
  'nameserver-policy': {for (final domain in domains) domain: '1.1.1.1'},
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestState store;
  late ProviderContainer container;

  useTemporaryAppPaths();

  setUp(() async {
    store = await useTestHost();
    await store.putProfiles([
      Profile(
        id: _id,
        type: ProfileType.custom,
        autoUpdateDuration: Duration.zero,
        overrides: ProfileOverrides(
          dns: _dns(['a.com', '+.com', 'b.com']),
          dnsOverrideKeys: {DnsOverrideKey.nameserverPolicy},
        ),
      ),
    ]);
    container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(profilesProvider, (_, _) {});
    await pumpEventQueue();
  });

  Iterable<Object?> domainsIn(Object? overrides) {
    final read = json.decode(json.encode(overrides)) as Map;
    return ((read['dns'] as Map)['nameserver-policy'] as Map).keys;
  }

  Future<void> save(List<String> domains) async {
    container
        .read(profilesProvider.notifier)
        .updateProfile(
          _id,
          (profile) => profile.copyWith.overrides(dns: _dns(domains)),
        );
    await pumpEventQueue();
  }

  for (final (what, domains) in [
    ('moving a domain alone', ['b.com', 'a.com', '+.com']),
    ('a domain added before another', ['a.com', 'new.com', '+.com', 'b.com']),
    ('a domain added last', ['a.com', '+.com', 'b.com', 'new.com']),
    ('a domain renamed in its place', ['a.com', '+.org', 'b.com']),
    ('a domain taken off', ['a.com', 'b.com']),
  ]) {
    test('$what is stored and read back in that order', () async {
      await save(domains);

      expect(domainsIn(store.profiles.single.overrides), domains);
    });
  }

  test('only a policy is sent for its order', () {
    final (a, b) = ('a.com', 'b.com');
    JsonMap row(String column, List<String> keys) => {
      'overrides': {
        'dns': {
          column: {for (final key in keys) key: '1.1.1.1'},
        },
      },
    };

    for (final column in [
      'nameserver-policy',
      'proxy-server-nameserver-policy',
    ]) {
      expect(rowChanges(row(column, [a, b]), row(column, [b, a])).set, {
        'overrides/dns/$column': {b: '1.1.1.1', a: '1.1.1.1'},
      });
    }
    expect(rowChanges(row('hosts', [a, b]), row('hosts', [b, a])).set, isNull);
  });

  test('a profile whose domains were only moved is another profile', () {
    final [before, after] = [
      ['a.com', '+.com'],
      ['+.com', 'a.com'],
    ].map(_dns).toList();

    expect(after, isNot(before));
  });
}
