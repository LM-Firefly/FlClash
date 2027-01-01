import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_network.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/dns.dart';
import 'package:fl_clash/views/config/override.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/selection_sheet.dart';
import '../helpers/test_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  Future<void> pumpView(
    WidgetTester tester, {
    Future<MitmTakeover> Function()? takeover,
  }) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    container = ProviderContainer(
      overrides: [
        if (takeover != null)
          mitmTakeoverProvider.overrideWith((_) => takeover()),
        noProfiles,
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1200, 1000));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: DnsView()),
      ),
    );
    await tester.pump();
  }

  PatchClashConfig config() => container.read(patchClashConfigProvider);

  void setKeys(Set<DnsOverrideKey> keys) {
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(dnsOverrideKeys: keys));
  }

  String emptyLabel() =>
      currentAppLocalizations.nullTip(currentAppLocalizations.overrideEntries);

  Finder inSheet(String title) => find.descendant(
    of: find.byType(SelectionSheet<DnsOverrideKey>),
    matching: find.text(title),
  );

  Future<void> openAddSheet(WidgetTester tester) async {
    final l = currentAppLocalizations;
    await tester.tap(find.text(l.addOverrideEntry));
    await tester.pumpAndSettle();
  }

  IconButton barButton(WidgetTester tester, String tooltip) =>
      tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip(tooltip),
          matching: find.byType(IconButton),
        ),
      );

  testWidgets('DNS takeover notes update without rebuilding entries', (
    tester,
  ) async {
    final pending = Completer<MitmTakeover>();
    var response = pending.future;
    await pumpView(tester, takeover: () => response);
    setKeys({
      DnsOverrideKey.respectRules,
      DnsOverrideKey.defaultNameserver,
      DnsOverrideKey.nameserver,
    });
    await tester.pumpAndSettle();
    final l = currentAppLocalizations;
    expect(find.text(l.respectRulesDesc), findsOneWidget);

    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is OverrideEntry) builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    const MitmTakeover empty = (keys: {}, hosts: {}, nameserverPolicy: {});
    pending.complete(empty);
    await tester.pumpAndSettle();
    expect(builds, 0);

    Future<void> update(Map<MitmNetworkKey, String> keys) async {
      final MitmTakeover next = (keys: keys, hosts: {}, nameserverPolicy: {});
      response = Future.value(next);
      container.invalidate(mitmTakeoverProvider);
      await tester.pumpAndSettle();
      expect(builds, 0);
    }

    await update({
      MitmNetworkKey.nameserver: 'Remote',
      MitmNetworkKey.defaultNameserver: 'Local',
    });
    final first = 'Default Nameserver: ${l.mitmChangeReplacedBy('Local')}';
    final second = 'Nameserver: ${l.mitmChangeReplacedBy('Remote')}';
    expect(find.text('$first\n$second'), findsOneWidget);
    await update({MitmNetworkKey.nameserver: 'New'});
    final changed = 'Nameserver: ${l.mitmChangeReplacedBy('New')}';
    expect(find.text(changed), findsOneWidget);
    expect(find.textContaining(first), findsNothing);
    await update({});
    expect(find.text(changed), findsNothing);
    expect(find.text(l.respectRulesDesc), findsOneWidget);

    setKeys({DnsOverrideKey.respectRules});
    await tester.pumpAndSettle();
    expect(find.text('Default Nameserver'), findsNothing);
    expect(builds, greaterThan(0));
  });

  testWidgets('a key picked from the sheet starts at its default', (
    tester,
  ) async {
    await pumpView(tester);
    expect(find.text(emptyLabel()), findsOneWidget);

    await openAddSheet(tester);
    expect(inSheet(currentAppLocalizations.addOverrideEntry), findsOneWidget);
    await tester.tap(find.text(currentAppLocalizations.listen));
    await tester.pumpAndSettle();

    expect(config().dnsOverrideKeys, {DnsOverrideKey.listen});
    expect(config().dns.listen, isEmpty);
    expect(find.text(emptyLabel()), findsNothing);
    expect(find.text(currentAppLocalizations.listen), findsOneWidget);
    expect(tester.takeException(), null);
  });

  testWidgets('a key added again starts over from its default', (tester) async {
    await pumpView(tester);
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith.dns(ipv6: true));

    await openAddSheet(tester);
    await tester.tap(find.text('IPv6'));
    await tester.pumpAndSettle();

    expect(config().dnsOverrideKeys, {DnsOverrideKey.ipv6});
    expect(config().dns.ipv6, defaultDns.ipv6);
  });

  testWidgets('offers Prefer H3 for every subscription', (tester) async {
    await pumpView(tester);

    await openAddSheet(tester);
    await tester.tap(find.text('Prefer H3'));
    await tester.pumpAndSettle();

    expect(config().dnsOverrideKeys, {DnsOverrideKey.preferH3});
  });

  testWidgets('the empty page says where the entries apply and adds from it', (
    tester,
  ) async {
    final l = currentAppLocalizations;
    await pumpView(tester);

    expect(find.text(l.dnsOverrideDesc), findsOneWidget);
    expect(find.byTooltip(l.addOverrideEntry), findsNothing);

    setKeys({DnsOverrideKey.ipv6});
    await tester.pumpAndSettle();

    expect(find.text(emptyLabel()), findsNothing);
    expect(find.text(l.dnsOverrideDesc), findsOneWidget);
    await tester.tap(find.byTooltip(l.addOverrideEntry));
    await tester.pumpAndSettle();
    expect(inSheet(l.addOverrideEntry), findsOneWidget);
    expect(inSheet('IPv6'), findsNothing);
  });

  testWidgets('the app-wide page offers only the normal profile keys', (
    tester,
  ) async {
    await pumpView(tester);

    await openAddSheet(tester);

    expect(find.text(currentAppLocalizations.respectRules), findsOneWidget);
    expect(find.text(currentAppLocalizations.fakeipTtl), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Direct Nameserver'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(SelectionSheet<DnsOverrideKey>),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Nameserver Policy'), findsNothing);
    expect(find.text(currentAppLocalizations.fallbackFilter), findsNothing);
  });

  testWidgets('the app-wide page offers no quick edit', (tester) async {
    await pumpView(tester);
    setKeys({DnsOverrideKey.ipv6});
    await tester.pump();

    expect(find.byTooltip(currentAppLocalizations.quickEdit), findsNothing);
  });

  testWidgets('an options key is added without asking for its value', (
    tester,
  ) async {
    await pumpView(tester);

    await openAddSheet(tester);
    await tester.tap(find.text(currentAppLocalizations.dnsMode));
    await tester.pumpAndSettle();

    expect(find.byType(PopupMenu), findsNothing);
    expect(config().dnsOverrideKeys, {DnsOverrideKey.enhancedMode});
    expect(config().dns.enhancedMode, defaultDns.enhancedMode);
    expect(defaultDns.enhancedMode, DnsMode.redirHost);
    expect(find.text('redir-host'), findsOneWidget);
  });

  testWidgets('a server list is added empty', (tester) async {
    await pumpView(tester);
    Finder inList(Finder matching) => find.descendant(
      of: find.byType(SelectionSheet<DnsOverrideKey>),
      matching: matching,
    );
    await openAddSheet(tester);
    for (final name in ['Nameserver', 'Default Nameserver']) {
      final row = inList(find.text(name)).last;
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: inList(find.byType(Scrollable)).first,
      );
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
    }
    expect(config().dnsOverrideKeys, {
      DnsOverrideKey.nameserver,
      DnsOverrideKey.defaultNameserver,
    });
    expect(config().dns.nameserver, isEmpty);
    expect(config().dns.defaultNameserver, isEmpty);
  });

  testWidgets('a server list says that it overrides nothing while empty', (
    tester,
  ) async {
    await pumpView(tester);
    setKeys({DnsOverrideKey.nameserver});
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nameserver').last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(currentAppLocalizations.dnsNoServersKept),
      findsOneWidget,
    );
  });

  testWidgets('a toggle entry writes its value and can be removed', (
    tester,
  ) async {
    await pumpView(tester);
    setKeys({DnsOverrideKey.ipv6});
    await tester.pump();

    expect(find.text('IPv6'), findsOneWidget);
    await tester.tap(find.byType(Switch).last);
    await tester.pump();
    expect(config().dns.ipv6, isTrue);

    await tester.tap(find.byTooltip(currentAppLocalizations.remove));
    await tester.pumpAndSettle();
    expect(config().dnsOverrideKeys, isEmpty);
    expect(config().dns.ipv6, defaultDns.ipv6);
    expect(find.text('IPv6'), findsNothing);
    expect(find.text(emptyLabel()), findsOneWidget);
  });

  testWidgets('a list entry without a description summarises its items', (
    tester,
  ) async {
    await pumpView(tester);
    setKeys({DnsOverrideKey.nameserver, DnsOverrideKey.defaultNameserver});
    container
        .read(patchClashConfigProvider.notifier)
        .update(
          (state) => state.copyWith.dns(
            nameserver: ['1.1.1.1', '8.8.8.8'],
            defaultNameserver: [],
          ),
        );
    await tester.pump();

    expect(find.text(currentAppLocalizations.itemsCount(2)), findsOneWidget);
    expect(find.text(currentAppLocalizations.none), findsOneWidget);
  });

  testWidgets('an entry emptied on the app-wide page overrides with nothing', (
    tester,
  ) async {
    await pumpView(tester);
    setKeys({
      DnsOverrideKey.listen,
      DnsOverrideKey.nameserver,
      DnsOverrideKey.fallback,
    });
    container
        .read(patchClashConfigProvider.notifier)
        .update(
          (state) => state.copyWith.dns(
            listen: ':1053',
            nameserver: ['1.1.1.1'],
            fallback: ['223.5.5.5'],
          ),
        );
    await tester.pump();

    await tester.tap(find.text(currentAppLocalizations.listen));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text(currentAppLocalizations.submit));
    await tester.pumpAndSettle();
    final fallback = find.ancestor(
      of: find.text('Fallback'),
      matching: find.byType(ConfigListEditItem),
    );
    tester
        .widget<ConfigListEditItem>(fallback)
        .onChanged(tester.element(fallback) as WidgetRef, const []);
    await tester.pumpAndSettle();

    expect(config().dnsOverrideKeys, hasLength(3));
    expect(config().dns.overrideJson(config().dnsOverrideKeys), {
      'listen': '',
      'nameserver': ['1.1.1.1'],
      'fallback': <String>[],
    });
  });

  testWidgets('the DNS mode options read as mihomo writes them and leave '
      'out hosts', (tester) async {
    await pumpView(tester);
    setKeys({DnsOverrideKey.enhancedMode});
    await tester.pump();

    await tester.tap(find.text(currentAppLocalizations.dnsMode));
    await tester.pumpAndSettle();

    expect(find.text('normal'), findsOneWidget);
    expect(find.text('fake-ip'), findsOneWidget);
    expect(find.text('redir-host'), findsWidgets);
    expect(find.text(DnsMode.redirHost.name), findsNothing);
    expect(find.text(DnsMode.hosts.name), findsNothing);
  });

  testWidgets('the add button disables while every key is listed', (
    tester,
  ) async {
    await pumpView(tester);
    setKeys(DnsOverrideKey.normalProfileKeys);
    await tester.pump();

    final add = barButton(tester, currentAppLocalizations.addOverrideEntry);
    expect(add.onPressed, isNull);
  });

  group('a server list for every subscription', () {
    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> openList(
      WidgetTester tester,
      DnsOverrideKey key,
      String title, {
      bool? respectRules,
    }) async {
      await pumpView(tester);
      setKeys({key, if (respectRules != null) DnsOverrideKey.respectRules});
      container
          .read(patchClashConfigProvider.notifier)
          .update(
            (state) => state.copyWith.dns(
              respectRules: respectRules ?? false,
              nameserver: ['tls://1.1.1.1#Gone', '8.8.8.8'],
              defaultNameserver: ['8.8.8.8'],
            ),
          );
      await tester.pump();
      await tap(tester, find.text(title).last);
    }

    Finder saveButton() =>
        find.widgetWithText(TextButton, currentAppLocalizations.save).last;

    Future<void> add(WidgetTester tester, String server) async {
      final l = currentAppLocalizations;
      await tap(tester, find.byTooltip(l.add));
      await tap(tester, find.text(l.add).last);
      await tester.enterText(find.byType(EditableText).first, server);
      await tester.pumpAndSettle();
    }

    testWidgets('takes one from the form, and none twice', (tester) async {
      final l = currentAppLocalizations;
      await openList(tester, DnsOverrideKey.nameserver, 'Nameserver');
      await add(tester, '8.8.8.8');
      await tap(tester, saveButton());
      expect(find.text(l.existsTip(l.dnsServer)), findsOneWidget);

      await tester.enterText(find.byType(EditableText).first, '9.9.9.9');
      await tester.pumpAndSettle();
      expect(find.text(l.notSpecified), findsOneWidget);
      await tap(tester, find.text(l.outboundExit));
      expect(inSelectionSheet(l.proxyGroup), findsNothing);
      await tap(tester, inSelectionSheet(l.direct));
      await tap(tester, saveButton());
      expect(find.text('9.9.9.9#DIRECT'), findsOneWidget);
      expect(find.text('tls://1.1.1.1#Gone'), findsOneWidget);

      await tap(tester, find.byTooltip(l.save));
      expect(config().dns.nameserver, [
        'tls://1.1.1.1#Gone',
        '8.8.8.8',
        '9.9.9.9#DIRECT',
      ]);
    });

    testWidgets('says why one that cannot be split is not taken again', (
      tester,
    ) async {
      final l = currentAppLocalizations;
      await openList(tester, DnsOverrideKey.nameserver, 'Nameserver');
      for (var count = 0; count < 2; count++) {
        await add(tester, '9.9.9.9#A&B');
        await tap(tester, saveButton());
      }
      expect(find.text(l.existsTip(l.dnsServer)), findsOneWidget);
    });

    testWidgets('says where they go once that is known', (tester) async {
      final l = currentAppLocalizations;
      await openList(
        tester,
        DnsOverrideKey.nameserver,
        'Nameserver',
        respectRules: true,
      );
      await tap(tester, find.text('8.8.8.8'));
      expect(find.text(l.dnsFollowRules), findsOneWidget);
    });

    testWidgets('takes only addresses to find the servers with', (
      tester,
    ) async {
      final l = currentAppLocalizations;
      await openList(
        tester,
        DnsOverrideKey.defaultNameserver,
        'Default Nameserver',
      );
      await add(tester, 'https://dns.google/dns-query');
      expect(find.text(l.outboundExit), findsNothing);
      await tap(tester, saveButton());
      expect(find.text(l.dnsServerIpOnly), findsOneWidget);
    });
  });
}
