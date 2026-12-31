import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/views/config/dns_server_form.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/dns_profile_page.dart';
import '../helpers/selection_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  Future<void> pickExit(
    WidgetTester tester,
    String section,
    String exit,
  ) async {
    await tapOn(tester, find.text(currentAppLocalizations.outboundExit));
    if (inSelectionSheet(exit).evaluate().isEmpty) {
      await openSection(tester, section);
    }
    await tester.tap(inSelectionSheet(exit));
    await tester.pumpAndSettle();
  }

  testWidgets('shows what the Core goes by and stores nothing', (tester) async {
    await pumpDnsProfile(tester);
    final l = currentAppLocalizations;

    expect(find.text('redir-host'), findsOneWidget);
    expect(find.byType(DnsServerRow), findsNothing);
    expect(find.text(l.dnsNoServersDesc), findsOneWidget);
    expect(find.text(l.notSpecified), findsNWidgets(3));
    expect(find.text(l.fakeipFilter), findsNothing);
    expect(find.text(l.statusDesc), findsOneWidget);
    expect(dnsProfileOverrides(), const ProfileOverrides());
  });

  testWidgets('a switch is written once it is turned, back again too', (
    tester,
  ) async {
    await pumpDnsProfile(tester);
    final l = currentAppLocalizations;
    await tapOn(tester, find.text(l.status));
    expect(
      dnsProfileOverrides().dns.overrideJson(DnsOverrideKey.values.toSet()),
      {
        ...defaultDns.overrideJson(DnsOverrideKey.values.toSet()),
        'enable': true,
      },
    );
    expect(dnsProfileOverrides().dnsOverrideKeys, {DnsOverrideKey.enable});
    expect(find.text(l.statusDesc), findsNothing);

    await tapOn(tester, find.text(l.status));
    expect(dnsProfileOverrides().dnsOverrideKeys, {DnsOverrideKey.enable});
    expect(dnsProfileOverrides().dns.enable, isFalse);
  });

  testWidgets('an emptied Fake-IP filter is written as empty', (tester) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(enhancedMode: DnsMode.fakeIp, fakeIpFilter: ['+.lan']),
      keys: {DnsOverrideKey.enhancedMode, DnsOverrideKey.fakeIpFilter},
    );
    final l = currentAppLocalizations;
    expect(find.text(l.itemsCount(1)), findsOneWidget);
    await tapOn(tester, find.text(l.fakeipFilter));
    await tapOn(tester, find.byType(Checkbox));
    await tapOn(tester, find.byTooltip(l.delete));
    await tapOn(tester, find.text(l.delete));
    await tapOn(tester, find.byTooltip(l.save));
    expect(dnsProfileOverrides().dns.fakeIpFilter, isEmpty);
    expect(
      dnsProfileOverrides().dnsOverrideKeys,
      contains(DnsOverrideKey.fakeIpFilter),
    );
    expect(find.text(l.none), findsOneWidget);
  });

  testWidgets('a group whose name has a space is written for the Core', (
    tester,
  ) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(nameserver: ['tls://1.1.1.1']),
      keys: {DnsOverrideKey.nameserver},
    );
    await tapOn(tester, find.text('1.1.1.1'));
    await pickExit(tester, currentAppLocalizations.proxyGroup, 'My Group');
    await saveForm(tester);

    expect(dnsProfileOverrides().dns.nameserver, ['tls://1.1.1.1#My%20Group']);
    expect(find.text('My Group'), findsOneWidget);
  });

  testWidgets('a group no server can name is not taken and says why', (
    tester,
  ) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(nameserver: ['1.1.1.1']),
      keys: {DnsOverrideKey.nameserver},
    );
    await tapOn(tester, find.text('1.1.1.1'));
    await pickExit(tester, currentAppLocalizations.proxyGroup, 'A&B');

    expect(inSelectionSheet('A&B'), findsOneWidget);
    expect(
      inSelectionSheet(currentAppLocalizations.dnsExitUnusable),
      findsOneWidget,
    );
  });

  testWidgets('with the rules respected, Direct is written out', (
    tester,
  ) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(nameserver: ['1.1.1.1'], respectRules: true),
      keys: {DnsOverrideKey.nameserver, DnsOverrideKey.respectRules},
    );
    final l = currentAppLocalizations;
    expect(find.text(l.dnsFollowRules), findsOneWidget);
    await tapOn(tester, find.text('1.1.1.1'));
    await pickExit(tester, l.basicStrategy, l.direct);
    await saveForm(tester);

    expect(dnsProfileOverrides().dns.nameserver, ['1.1.1.1#DIRECT']);
  });

  testWidgets('a server saved as it was opened keeps its text', (tester) async {
    const text = 'https://dns.google/dns-query#My%20Group&h3=true';
    await pumpDnsProfile(
      tester,
      dns: const Dns(nameserver: [text, 'udp://8.8.8.8:53']),
      keys: {DnsOverrideKey.nameserver},
    );
    await tapOn(tester, find.text('dns.google/dns-query'));
    await saveForm(tester);

    expect(dnsProfileOverrides().dns.nameserver, [text, 'udp://8.8.8.8:53']);
  });

  testWidgets('a text no form can hold is edited as it is', (tester) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(nameserver: ['dhcp://en0']),
      keys: {DnsOverrideKey.nameserver},
    );
    final l = currentAppLocalizations;
    await tapOn(tester, find.text('dhcp://en0'));
    expect(find.text(l.dnsServerWholeDesc), findsOneWidget);
    await tester.enterText(formField(l.address), 'dhcp://en1');
    await saveForm(tester);

    expect(dnsProfileOverrides().dns.nameserver, ['dhcp://en1']);
  });

  Future<void> type(WidgetTester tester, String text) async {
    final box = formField(currentAppLocalizations.address);
    for (final letter in text.split('')) {
      final shown = tester.widget<EditableText>(box).controller.text;
      await tester.enterText(box, '$shown$letter');
      await tester.pump();
    }
  }

  Future<void> enterAddress(WidgetTester tester, String text) =>
      tester.enterText(formField(currentAppLocalizations.address), text);

  Future<void> leaveAddress(WidgetTester tester) async {
    primaryFocus!.unfocus();
    await tester.pumpAndSettle();
  }

  String textIn(WidgetTester tester, String title) =>
      tester.widget<EditableText>(formField(title)).controller.text;

  testWidgets('what follows # stays in the address until it is left', (
    tester,
  ) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(nameserver: ['tls://1.1.1.1#ecs=1.2.3.0/24']),
      keys: {DnsOverrideKey.nameserver},
    );
    final l = currentAppLocalizations;
    await tapOn(tester, find.text('1.1.1.1'));
    expect(textIn(tester, l.address), 'tls://1.1.1.1');

    const typed = 'https://dns.google/dns-query#My%20Group';
    await enterAddress(tester, '');
    await type(tester, typed);
    expect(textIn(tester, l.address), typed);
    expect(textIn(tester, l.additionalParameters), 'ecs=1.2.3.0/24');
    expect(find.text('My Group'), findsNothing);

    await leaveAddress(tester);
    expect(textIn(tester, l.address), 'https://dns.google/dns-query');
    expect(textIn(tester, l.additionalParameters), 'ecs=1.2.3.0/24');
    expect(find.text('My Group'), findsOneWidget);
  });

  testWidgets('what was read once is kept by an address that leaves it out', (
    tester,
  ) async {
    await pumpDnsProfile(tester);
    final l = currentAppLocalizations;
    await tapOn(tester, find.text(l.addDnsServer).last);
    await enterAddress(tester, 'https://dns.example/dns-query');
    await leaveAddress(tester);
    await enterAddress(tester, 'https://dns.example/dns-query#h3=true');
    await leaveAddress(tester);
    await enterAddress(tester, 'https://other.example/dns-query#DIRECT');
    await leaveAddress(tester);
    expect(textIn(tester, l.additionalParameters), 'h3=true');
    await saveForm(tester);

    expect(
      dnsProfileOverrides().dns.nameserver.last,
      'https://other.example/dns-query#h3=true&DIRECT',
    );
  });

  testWidgets('a parameter changed after it was typed in the address is kept', (
    tester,
  ) async {
    await pumpDnsProfile(tester);
    final l = currentAppLocalizations;
    await tapOn(tester, find.text(l.addDnsServer).last);
    await type(tester, 'https://dns.example/dns-query#h3=true');
    await tester.enterText(formField(l.additionalParameters), 'h3=false');
    await saveForm(tester);

    expect(
      dnsProfileOverrides().dns.nameserver.last,
      'https://dns.example/dns-query#h3=false',
    );
  });

  testWidgets('an exit picked last is kept, and one picked first too', (
    tester,
  ) async {
    await pumpDnsProfile(tester);
    final l = currentAppLocalizations;
    await tapOn(tester, find.text(l.addDnsServer).last);
    await type(tester, '1.1.1.1#DIRECT');
    await pickExit(tester, l.proxyGroup, 'My Group');
    await type(tester, '#ecs=1.2.3.0/24');
    await saveForm(tester);

    expect(
      dnsProfileOverrides().dns.nameserver.last,
      '1.1.1.1#ecs=1.2.3.0/24&My%20Group',
    );
  });

  final ways = <String, Future<void> Function(WidgetTester)>{
    'the button': saveForm,
    'enter': (tester) async {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    },
    'the question on leaving': (tester) async {
      final l = currentAppLocalizations;
      await tapOn(tester, find.text(l.cancel).last);
      expect(find.text(l.saveChanges), findsOneWidget);
      await tapOn(tester, find.text(l.confirm));
    },
  };
  for (final MapEntry(key: way, value: save) in ways.entries) {
    testWidgets('an address still being typed is read on saving by $way', (
      tester,
    ) async {
      await pumpDnsProfile(
        tester,
        dns: const Dns(nameserver: ['1.1.1.1#ecs=1.2.3.0/24']),
        keys: {DnsOverrideKey.nameserver},
      );
      await tapOn(tester, find.text('1.1.1.1'));
      await enterAddress(tester, '');
      await type(tester, '8.8.8.8#DIRECT');
      await save(tester);

      expect(dnsProfileOverrides().dns.nameserver, [
        '8.8.8.8#ecs=1.2.3.0/24&DIRECT',
      ]);
    });
  }

  testWidgets('what cannot be split stays in the address as it is', (
    tester,
  ) async {
    await pumpDnsProfile(tester);
    final l = currentAppLocalizations;
    const typed = 'tls://1.1.1.1#A&B';
    await tapOn(tester, find.text(l.addDnsServer).last);
    await type(tester, typed);
    await tapOn(tester, find.text(l.outboundExit));
    expect(textIn(tester, l.address), typed);
    expect(find.text(l.dnsServerWholeDesc), findsOneWidget);
    expect(find.text(l.outboundExit), findsNothing);
    await saveForm(tester);

    expect(dnsProfileOverrides().dns.nameserver.last, typed);
  });

  testWidgets('parameters no longer shown do not keep it from being saved', (
    tester,
  ) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(nameserver: ['1.1.1.1']),
      keys: {DnsOverrideKey.nameserver},
    );
    final l = currentAppLocalizations;
    await tapOn(tester, find.text('1.1.1.1'));
    await tester.enterText(formField(l.additionalParameters), 'ecs');
    await saveForm(tester);
    expect(find.text(l.dnsParamsInvalid), findsOneWidget);

    await tester.enterText(formField(l.address), 'system');
    await saveForm(tester);
    expect(dnsProfileOverrides().dns.nameserver.first, 'system');
  });

  testWidgets('a plain list takes an address with a separator', (tester) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(nameserver: ['1.1.1.1']),
      keys: {DnsOverrideKey.nameserver},
    );
    final l = currentAppLocalizations;
    const server = 'https://dns.example/dns-query?x=a;b';
    await tapOn(tester, find.text('1.1.1.1'));
    await tester.enterText(formField(l.address), server);
    await saveForm(tester);
    expect(dnsProfileOverrides().dns.nameserver.first, server);
  });

  testWidgets('an opening the Core does not read is refused with a reason', (
    tester,
  ) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(nameserver: ['htps://old.example']),
      keys: {DnsOverrideKey.nameserver},
    );
    final l = currentAppLocalizations;
    final reason = find.text(l.dnsOpeningUnknown('htps://'));
    await tapOn(tester, find.text(l.addDnsServer).last);
    await tester.enterText(formField(l.address), 'htps://dns.google');
    await saveForm(tester);
    expect(reason, findsOneWidget);
    expect(dnsProfileOverrides().dns.nameserver, hasLength(1));

    await tester.enterText(formField(l.address), '');
    await saveForm(tester);
    expect(reason, findsNothing);
    expect(find.text(l.emptyTip(l.address)), findsOneWidget);

    await tester.enterText(formField(l.address), 'system');
    await saveForm(tester);
    expect(dnsProfileOverrides().dns.nameserver, [
      'htps://old.example',
      'system',
    ]);

    await tapOn(tester, find.text('htps://old.example'));
    expect(reason, findsNothing);
    await saveForm(tester);
    expect(dnsProfileOverrides().dns.nameserver, [
      'htps://old.example',
      'system',
    ]);
  });

  testWidgets('a server the Core asks directly offers and shows no exit', (
    tester,
  ) async {
    const servers = ['system://', 'dhcp://en0', 'dhcp://en1#My%20Group'];
    await pumpDnsProfile(
      tester,
      dns: const Dns(nameserver: servers, respectRules: true),
      keys: {DnsOverrideKey.nameserver, DnsOverrideKey.respectRules},
    );
    final l = currentAppLocalizations;
    expect(find.text(l.dnsFollowRules), findsNothing);
    for (final shown in [l.systemDns, ...servers.skip(1)]) {
      await tapOn(tester, find.text(shown));
      expect(find.text(l.outboundExit), findsNothing);
      await saveForm(tester);
    }
    expect(dnsProfileOverrides().dns.nameserver, servers);
  });

  testWidgets('a server that names a missing exit keeps it and says so', (
    tester,
  ) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(nameserver: ['1.1.1.1#Gone']),
      keys: {DnsOverrideKey.nameserver},
    );
    final message = find.byWidgetPredicate(
      (widget) =>
          widget is InfoMessageButton &&
          widget.message ==
              currentAppLocalizations.customIssueMissingProxies('Gone'),
    );

    expect(find.text('Gone'), findsOneWidget);
    expect(message, findsOneWidget);
    expect(dnsProfileOverrides().dns.nameserver, ['1.1.1.1#Gone']);
  });

  testWidgets('warns while proxy servers could only be found through a proxy', (
    tester,
  ) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(enable: true, nameserver: ['tls://1.1.1.1#My%20Group']),
      keys: {DnsOverrideKey.enable, DnsOverrideKey.nameserver},
    );
    final l = currentAppLocalizations;
    expect(find.text(l.dnsProxyServerLoopTip), findsOneWidget);

    await tapOn(tester, find.text(l.dnsSpecify));
    await tapOn(tester, find.text(l.addDnsServer).last);
    await tester.enterText(formField(l.address), '223.5.5.5');
    await saveForm(tester);
    expect(dnsProfileOverrides().dns.proxyServerNameserver, ['223.5.5.5']);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(l.dnsProxyServerLoopTip), findsNothing);
  });

  testWidgets('says the profile cannot be loaded while the rules are respected '
      'with no server for the proxies', (tester) async {
    await pumpDnsProfile(
      tester,
      dns: const Dns(enable: true, respectRules: true),
      keys: {DnsOverrideKey.enable, DnsOverrideKey.respectRules},
    );
    final l = currentAppLocalizations;
    expect(find.text(l.dnsProxyServerRequiredTip), findsOneWidget);
    expect(find.text(l.dnsProxyServerLoopTip), findsNothing);
    expect(find.text(l.dnsSpecify), findsOneWidget);
  });

  testWidgets('an advanced switch shows the value of the Core', (tester) async {
    await pumpDnsProfile(tester);
    final l = currentAppLocalizations;
    await tapOn(tester, find.text(l.advancedSettings));
    await tapOn(tester, find.text(l.useHosts));
    expect(dnsProfileOverrides().dnsOverrideKeys, {DnsOverrideKey.useHosts});
    expect(dnsProfileOverrides().dns.useHosts, isFalse);

    await tapOn(tester, find.text(l.useHosts));
    expect(dnsProfileOverrides().dnsOverrideKeys, {DnsOverrideKey.useHosts});
    expect(dnsProfileOverrides().dns.useHosts, isTrue);
  });

  testWidgets(
    'a setting added under Advanced starts at what the Core goes by',
    (tester) async {
      await pumpDnsProfile(tester);
      final l = currentAppLocalizations;
      await tapOn(tester, find.text(l.advancedSettings));
      await tapOn(tester, find.text(l.addSettingEntry));
      await tapOn(tester, inSelectionSheet(l.fakeipRange));

      expect(dnsProfileOverrides().dnsOverrideKeys, {
        DnsOverrideKey.fakeIpRange,
      });
      expect(dnsProfileOverrides().dns.fakeIpRange, '198.18.0.1/16');
    },
  );

  group('quick edit', () {
    Future<EditorPage> open(WidgetTester tester) async {
      final ready = editorNativeReady;
      editorNativeReady = () => false;
      addTearDown(() => editorNativeReady = ready);
      await tester.tap(find.byTooltip(currentAppLocalizations.add).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(currentAppLocalizations.quickEdit));
      await tester.pumpAndSettle();
      return tester.widget<EditorPage>(find.byType(EditorPage));
    }

    testWidgets('opens the section and applies it in its order on exit', (
      tester,
    ) async {
      await pumpDnsProfile(
        tester,
        dns: const Dns(
          ipv6: true,
          nameserverPolicy: ServerPolicy({
            'a.com': '1.1.1.1',
            'b.com': '1.1.1.1',
          }),
        ),
        keys: {DnsOverrideKey.ipv6, DnsOverrideKey.nameserverPolicy},
      );
      final editor = await open(tester);
      expect(editor.content, contains('ipv6: true'));

      final popped = await editor.onPop!(
        tester.element(find.byType(EditorPage)),
        'DNS',
        const EditorContent.text(
          'nameserver-policy:\n  b.com: 1.1.1.1\n  a.com: 1.1.1.1\n',
        ),
      );
      expect(popped, isTrue);
      expect(dnsProfileOverrides().dnsOverrideKeys, {
        DnsOverrideKey.nameserverPolicy,
      });
      expect(dnsProfileOverrides().dns.nameserverPolicy.servers.keys, [
        'b.com',
        'a.com',
      ]);
    });

    testWidgets('a server list written empty is not set', (tester) async {
      await pumpDnsProfile(
        tester,
        dns: const Dns(nameserver: ['1.1.1.1']),
        keys: {DnsOverrideKey.nameserver},
      );
      final editor = await open(tester);
      await editor.onPop!(
        tester.element(find.byType(EditorPage)),
        'DNS',
        const EditorContent.text('nameserver: []'),
      );
      expect(dnsProfileOverrides(), const ProfileOverrides());
    });

    testWidgets('an unknown key is refused', (tester) async {
      await pumpDnsProfile(tester);
      final editor = await open(tester);

      final popped = editor.onPop!(
        tester.element(find.byType(EditorPage)),
        'DNS',
        const EditorContent.text('bogus: 1'),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining(currentAppLocalizations.discardChanges),
        findsOneWidget,
      );
      await tester.tap(find.text(currentAppLocalizations.cancel));
      await tester.pumpAndSettle();
      expect(await popped, isFalse);
      expect(dnsProfileOverrides().dnsOverrideKeys, isEmpty);
    });
  });
}
