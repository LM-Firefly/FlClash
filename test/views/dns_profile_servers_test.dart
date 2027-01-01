import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/views/config/dns_server_form.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/dns_profile_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  testWidgets('only the servers added are shown, and none once the last is '
      'removed', (tester) async {
    await pumpDnsProfile(tester);
    final l = currentAppLocalizations;
    await tapOn(tester, find.text(l.addDnsServer).last);
    await tester.enterText(formField(l.address), '9.9.9.9');
    await saveForm(tester);
    expect(dnsProfileOverrides().dnsOverrideKeys, {DnsOverrideKey.nameserver});
    expect(dnsProfileOverrides().dns.nameserver, ['9.9.9.9']);
    expect(find.text(l.dnsNoServersDesc), findsNothing);

    await tapOn(tester, find.byTooltip(l.remove));
    expect(dnsProfileOverrides(), const ProfileOverrides());
    expect(find.byType(DnsServerRow), findsNothing);
    expect(find.text(l.dnsNoServersDesc), findsOneWidget);
  });

  for (final (key, title) in [
    (
      DnsOverrideKey.directNameserver,
      (AppLocalizations l) => l.dnsDirectDomains,
    ),
    (
      DnsOverrideKey.proxyServerNameserver,
      (AppLocalizations l) => l.dnsProxyServerDomains,
    ),
  ]) {
    testWidgets(
      '${key.path} is written empty once its last server is removed',
      (tester) async {
        await pumpDnsProfile(
          tester,
          dns: const Dns(
            directNameserver: ['1.1.1.1'],
            proxyServerNameserver: ['1.1.1.1'],
          ),
          keys: {key},
        );
        final l = currentAppLocalizations;
        await tapOn(tester, find.text(title(l)));
        await tapOn(tester, find.byTooltip(l.remove));
        final ProfileOverrides(:dns, :dnsOverrideKeys) = dnsProfileOverrides();
        expect(dnsOverrideKeys, {key});
        expect(dns.overrideJson(dnsOverrideKeys), {key.path: <String>[]});
        expect(find.text(l.dnsNoServersDesc), findsNothing);
      },
    );
  }

  for (final (name, keys) in const [
    ('never set', {DnsOverrideKey.enable}),
    (
      'stored empty',
      {
        DnsOverrideKey.enable,
        DnsOverrideKey.nameserver,
        DnsOverrideKey.defaultNameserver,
      },
    ),
  ]) {
    testWidgets('servers $name are the Core\'s, and no cause for a warning', (
      tester,
    ) async {
      await pumpDnsProfile(
        tester,
        dns: const Dns(enable: true, nameserver: [], defaultNameserver: []),
        keys: keys,
      );
      final l = currentAppLocalizations;
      expect(find.text(l.dnsNoServersDesc), findsOneWidget);
      expect(find.text(l.dnsProxyServerLoopTip), findsNothing);

      await tapOn(tester, find.text(l.dnsServerDomains));
      expect(find.textContaining(l.dnsNoServersDesc), findsOneWidget);
    });
  }
}
