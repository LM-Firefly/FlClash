import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTemporaryAppPaths();

  test('a proxy a DNS server exits by keeps its name when the host refuses the '
      'new one', () async {
    const overrides = ProfileOverrides(
      dns: Dns(nameserver: ['1.1.1.1#Home']),
      dnsOverrideKeys: {DnsOverrideKey.nameserver},
    );
    const home = CustomProxy(
      id: 1,
      definition: {'name': 'Home', 'type': 'socks5'},
    );
    final store = await useTestHost();
    await store.putProfiles([
      const Profile(
        id: 1,
        type: ProfileType.custom,
        autoUpdateDuration: Duration.zero,
        overrides: overrides,
      ),
    ]);
    await store.putProxies([home]);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(customProxiesProvider, (_, _) {});
    await pumpEventQueue();

    final renamed = {...home.definition, 'name': 'A=1'};
    await expectLater(
      container
          .read(customProxiesProvider.notifier)
          .put(home.copyWith(definition: renamed)),
      throwsA(
        isA<CoreMethodException>().having(
          (error) => error.code,
          'code',
          'dns_exit_unusable',
        ),
      ),
    );
    expect(container.read(customProxiesProvider).value, [home]);
    expect(store.profiles.single.overrides, overrides);
  });
}
