import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/dns_profile_page.dart';
import '../helpers/selection_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  const policy = ServerPolicy({
    '+.a.com': '1.1.1.1#My%20Group; 8.8.8.8',
    'geosite:cn': '223.5.5.5',
    'b.com': '9.9.9.9',
  });

  Future<void> pumpPolicy(WidgetTester tester) => pumpDnsProfile(
    tester,
    dns: const Dns(nameserverPolicy: policy),
    keys: {DnsOverrideKey.nameserverPolicy},
  );

  List<String> shown(WidgetTester tester) {
    final titles = tester.widgetList<ChipTitle>(find.byType(ChipTitle));
    return titles
        .map((title) => title.title)
        .where(const {'a.com', 'cn', 'b.com'}.contains)
        .toList();
  }

  testWidgets('moving one saves and shows the new order', (tester) async {
    await pumpPolicy(tester);
    expect(shown(tester), ['a.com', 'cn', 'b.com']);

    tester
        .widget<SliverPrismReorderableList>(
          find.byType(SliverPrismReorderableList),
        )
        .onReorderItem!(2, 0);
    await tester.pumpAndSettle();

    expect(dnsProfileOverrides().dns.nameserverPolicy.servers.keys, [
      'b.com',
      '+.a.com',
      'geosite:cn',
    ]);
    expect(shown(tester), ['b.com', 'a.com', 'cn']);
  });

  testWidgets('only the domains in sight are built', (tester) async {
    await pumpDnsProfile(
      tester,
      dns: Dns(
        nameserverPolicy: ServerPolicy({
          for (var i = 0; i < 2000; i++) '+.$i.com': '1.1.1.1',
        }),
      ),
      keys: {DnsOverrideKey.nameserverPolicy},
    );
    expect(
      find.byType(ReorderDragStartListener, skipOffstage: false).evaluate(),
      hasLength(lessThan(60)),
    );
  });

  testWidgets('one saved as it was opened keeps its text', (tester) async {
    await pumpPolicy(tester);
    await tapOn(tester, find.text('a.com'));
    await saveForm(tester);

    expect(dnsProfileOverrides().dns.nameserverPolicy, policy);
  });

  testWidgets('changing one of its servers leaves the others as written', (
    tester,
  ) async {
    await pumpPolicy(tester);
    final l = currentAppLocalizations;
    await tapOn(tester, find.text('a.com'));
    await tapOn(tester, find.text('8.8.8.8'));
    await tester.enterText(formField(l.address), '8.8.4.4');
    await saveForm(tester);
    await saveForm(tester);

    expect(dnsProfileOverrides().dns.nameserverPolicy.servers, {
      ...policy.servers,
      '+.a.com': '1.1.1.1#My%20Group, 8.8.4.4',
    });
    expect(
      dnsProfileOverrides().dns.nameserverPolicy.servers.keys.first,
      '+.a.com',
    );
  });

  testWidgets('one can be added and deleted', (tester) async {
    await pumpPolicy(tester);
    final l = currentAppLocalizations;
    await tapOn(tester, find.text(l.addDomain));
    await tester.enterText(formField(l.content), 'c.com');
    await tapOn(tester, find.text(l.addDnsServer).last);
    await tester.enterText(formField(l.address), '1.0.0.1');
    await saveForm(tester);
    await saveForm(tester);
    expect(
      dnsProfileOverrides().dns.nameserverPolicy.servers.entries.last,
      isA<Object>().having(
        (it) => '$it',
        'entry',
        'MapEntry(+.c.com: 1.0.0.1)',
      ),
    );

    await tapOn(tester, find.text('b.com'));
    await tapOn(tester, find.text(l.delete));
    await tapOn(tester, find.text(l.delete).last);
    expect(dnsProfileOverrides().dns.nameserverPolicy.servers.keys, [
      '+.a.com',
      'geosite:cn',
      '+.c.com',
    ]);
  });

  testWidgets('several domains typed at once open again as they were typed', (
    tester,
  ) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(
        nameserverPolicy: ServerPolicy({'+.a.example,+.b.example': '1.1.1.1'}),
      ),
      keys: {DnsOverrideKey.nameserverPolicy},
    );
    final l = currentAppLocalizations;
    List<String> keys() =>
        dnsProfileOverrides().dns.nameserverPolicy.servers.keys.toList();
    await tapOn(tester, find.text('a.example,b.example'));
    expect(find.text('DOMAIN-SUFFIX'), findsWidgets);
    await saveForm(tester);
    expect(keys(), ['+.a.example,+.b.example']);

    await tapOn(tester, find.text('a.example,b.example'));
    await tester.enterText(formField(l.content), 'a.example, c.example.');
    await saveForm(tester);
    expect(keys(), ['+.a.example,+.c.example']);
  });

  testWidgets('a domain already listed is not taken twice', (tester) async {
    await pumpPolicy(tester);
    final l = currentAppLocalizations;
    await tapOn(tester, find.text('cn'));
    await tapOn(tester, find.text('GEOSITE').last);
    await tester.tap(inSelectionSheet('DOMAIN'));
    await tester.pumpAndSettle();
    await tester.enterText(formField(l.content), 'b.com');
    await saveForm(tester);

    expect(find.text(l.existsTip(l.content)), findsOneWidget);
    expect(dnsProfileOverrides().dns.nameserverPolicy, policy);
  });

  testWidgets('one that differs only in case is not added, only changed', (
    tester,
  ) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(
        nameserverPolicy: ServerPolicy({
          'geosite:CN': '1.1.1.1',
          'geosite:cn': '8.8.8.8',
          '+.b.com': '9.9.9.9',
        }),
      ),
      keys: {DnsOverrideKey.nameserverPolicy},
    );
    final l = currentAppLocalizations;
    await tapOn(tester, find.text('b.com'));
    await tester.enterText(formField(l.content), 'B.com');
    await saveForm(tester);
    await tapOn(tester, find.text('cn'));
    await tester.enterText(formField(l.content), 'Cn');
    await saveForm(tester);
    expect(find.text(l.existsTip(l.content)), findsOneWidget);

    await tester.enterText(formField(l.content), 'cn');
    await tapOn(tester, find.text('8.8.8.8').last);
    await tester.enterText(formField(l.address), '8.8.4.4');
    await saveForm(tester);
    await saveForm(tester);
    expect(dnsProfileOverrides().dns.nameserverPolicy.servers, {
      'geosite:CN': '1.1.1.1',
      'geosite:cn': '8.8.4.4',
      '+.B.com': '9.9.9.9',
    });
  });

  Future<void> setServer(
    WidgetTester tester,
    String domain,
    String from,
    String to,
  ) async {
    final l = currentAppLocalizations;
    await tapOn(tester, find.text(domain));
    await tapOn(tester, find.text(from).last);
    await tester.enterText(formField(l.address), to);
    await saveForm(tester);
    await saveForm(tester);
  }

  testWidgets('changing one after another keeps both', (tester) async {
    await pumpPolicy(tester);
    await setServer(tester, 'cn', '223.5.5.5', '119.29.29.29');
    await setServer(tester, 'b.com', '9.9.9.9', '8.8.4.4');

    expect(dnsProfileOverrides().dns.nameserverPolicy.servers, {
      '+.a.com': '1.1.1.1#My%20Group; 8.8.8.8',
      'geosite:cn': '119.29.29.29',
      'b.com': '8.8.4.4',
    });
  });

  testWidgets('changing one that was not moved keeps the new order', (
    tester,
  ) async {
    await pumpPolicy(tester);
    tester
        .widget<SliverPrismReorderableList>(
          find.byType(SliverPrismReorderableList),
        )
        .onReorderItem!(1, 0);
    await tester.pumpAndSettle();
    await setServer(tester, 'b.com', '9.9.9.9', '8.8.4.4');

    expect(dnsProfileOverrides().dns.nameserverPolicy.servers.keys, [
      'geosite:cn',
      '+.a.com',
      'b.com',
    ]);
  });

  testWidgets('a server its text cannot hold is refused with a reason', (
    tester,
  ) async {
    const server = 'https://dns.example/dns-query?x=a;b';
    await pumpDnsProfile(
      tester,
      dns: const Dns(
        nameserver: [server, '1.1.1.1#My Group'],
        nameserverPolicy: ServerPolicy({'b.com': '9.9.9.9'}),
      ),
      keys: {DnsOverrideKey.nameserver, DnsOverrideKey.nameserverPolicy},
    );
    final l = currentAppLocalizations;
    await tapOn(tester, find.text('b.com'));
    await tapOn(tester, find.text(l.addDnsServer).last);
    await tapOn(tester, find.text('dns.example/dns-query?x=a;b').last);
    expect(find.text(l.dnsAddressInvalid), findsOneWidget);

    await tapOn(tester, find.text('1.1.1.1').last);
    await saveForm(tester);
    expect(dnsProfileOverrides().dns.nameserverPolicy.servers, {
      'b.com': '9.9.9.9, 1.1.1.1#My%20Group',
    });
  });
}
