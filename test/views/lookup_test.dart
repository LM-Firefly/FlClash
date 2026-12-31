import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/lookup/lookup.dart';
import 'package:fl_clash/views/navigation.dart';
import 'package:fl_clash/views/tools.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/mitm_fakes.dart';
import '../helpers/test_app.dart';

const _phone = Size(392, 600);
const _desktop = Size(1200, 800);

RuleMatch _routeBy(String payload) => RuleMatch(
  mode: Mode.rule,
  rule: NamedRule(rule: 'DomainSuffix', payload: payload, index: 11),
  chains: const ['Tokyo', 'Auto', 'Proxy'],
);

TrackerInfo _request(int id, String host) => TrackerInfo(
  id: id,
  start: DateTime(2026),
  metadata: Metadata(host: host, destinationIP: '192.0.2.$id'),
  chains: const [],
  rule: '',
  rulePayload: '',
);

void main() {
  late MockCoreApi api;
  late CoreController controller;

  setUp(() {
    final mocks = coreMocks();
    api = mocks.api;
    controller = mocks.controller;
    when(
      () => api.matchRule(any(), port: any(named: 'port')),
    ).thenAnswer((_) async => _routeBy('example.com'));
    when(
      () => api.queryDns(any(), type: 'A'),
    ).thenAnswer((_) async => const DnsLookup(addresses: ['203.0.113.24']));
    when(
      () => api.queryDns(any(), type: 'AAAA'),
    ).thenAnswer((_) async => const DnsLookup(addresses: ['2001:db8::18']));
  });

  Future<void> pumpLookup(
    WidgetTester tester, {
    List<String> requests = const [],
    bool running = true,
    Size size = _phone,
    bool canPaste = true,
    Widget page = const LookupView(),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(controller),
        coreHasConfigProvider.overrideWithValue(running),
        noProfiles,
        noMitmCertificate,
        packageIconSourceProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).update((_) => size);
    container.read(requestsProvider.notifier).addRequests([
      for (final (id, host) in requests.indexed) _request(id + 1, host),
    ]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: PasteScope(
          canPaste: canPaste,
          child: TestApp(locale: const Locale('en'), child: page),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final field = find.descendant(
    of: find.byType(SearchField),
    matching: find.byType(EditableText),
  );

  Future<void> lookUp(WidgetTester tester, String text) async {
    await tester.enterText(field, text);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  Finder textHolding(String text) => find.textContaining(text);

  testWidgets('recent requests list each domain once, newest first, and a tap '
      'looks one up', (tester) async {
    await pumpLookup(
      tester,
      requests: ['a.test', 'b.test', '192.0.2.9', '', 'A.test', 'c.test'],
    );

    final rows = tester
        .widgetList<Text>(textHolding('.test'))
        .map((text) => text.data);
    expect(rows, ['c.test', 'A.test', 'b.test']);
    expect(find.text('192.0.2.9'), findsNothing);

    await tester.tap(find.text('b.test'));
    await tester.pumpAndSettle();

    verify(() => api.matchRule('b.test', port: 443)).called(1);
    expect(find.text('Tokyo'), findsOneWidget);
    expect(tester.widget<EditableText>(field).controller.text, 'b.test');
  });

  testWidgets('typing asks nothing until the button in the one field is '
      'pressed', (tester) async {
    await pumpLookup(tester, requests: ['a.test', 'b.test']);
    final button = find.descendant(
      of: find.byType(SearchField),
      matching: find.byTooltip(currentAppLocalizations.lookup),
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.enterText(field, 'b.t');
    await tester.pumpAndSettle();

    expect(find.text('a.test'), findsNothing);
    expect(find.text('b.test'), findsOneWidget);
    verifyNever(() => api.matchRule(any(), port: any(named: 'port')));

    expect(find.byType(SearchField), findsOneWidget);
    expect(find.textContaining('b.t'), findsNWidgets(2));
    await tester.tap(button);
    await tester.pumpAndSettle();
    verify(() => api.matchRule('b.t', port: 443)).called(1);
  });

  testWidgets('a desktop opens the page in full from Tools', (tester) async {
    navigationPort = navigation;
    addTearDown(() => navigationPort = null);
    await pumpLookup(tester, size: _desktop, page: const ToolsView());
    await tester.tap(find.text(currentAppLocalizations.lookup));
    await tester.pumpAndSettle();

    expect(find.byType(SideSheet), findsNothing);
    expect(tester.getSize(find.byType(LookupView)), _desktop);

    await tester.tap(find.byTooltip(currentAppLocalizations.back));
    await tester.pumpAndSettle();
    expect(find.byType(LookupView), findsNothing);
    expect(find.byType(ToolsView), findsOneWidget);
  });

  testWidgets('a result says where it goes, by which rule and to what', (
    tester,
  ) async {
    await pumpLookup(tester);
    await lookUp(tester, 'http://video.example.com/a');

    expect(find.text('Tokyo'), findsOneWidget);
    expect(find.text('video.example.com · TCP\u00A080'), findsOneWidget);
    expect(find.text('DomainSuffix,example.com'), findsOneWidget);
    expect(find.text('#12'), findsOneWidget);
    expect(find.text('Proxy'), findsOneWidget);
    expect(find.text('→ Auto'), findsOneWidget);
    expect(find.text('203.0.113.24'), findsOneWidget);
    expect(find.text('2001:db8::18'), findsOneWidget);
  });

  testWidgets('a rejected or direct connection is named as such', (
    tester,
  ) async {
    await pumpLookup(tester);
    when(() => api.matchRule('ads.test', port: 443)).thenAnswer(
      (_) async => const RuleMatch(
        mode: Mode.rule,
        rule: NamedRule(rule: 'RuleSet', payload: 'ads'),
        chains: ['REJECT-DROP'],
      ),
    );
    when(() => api.matchRule('home.test', port: 443)).thenAnswer(
      (_) async => const RuleMatch(mode: Mode.rule, chains: ['DIRECT']),
    );

    await lookUp(tester, 'ads.test');
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.text('REJECT-DROP'), findsOneWidget);

    await lookUp(tester, 'home.test');
    expect(find.text('Direct'), findsOneWidget);
    expect(find.text('No rule matched'), findsOneWidget);
  });

  testWidgets('the rules and DNS fail apart', (tester) async {
    await pumpLookup(tester);
    when(() => api.matchRule('a.test', port: 443)).thenAnswer(
      (_) async => throw const CoreMethodException(
        code: 'internal',
        message: 'no answer',
      ),
    );
    await lookUp(tester, 'a.test');
    expect(find.text('Rule lookup failed'), findsOneWidget);
    expect(find.text('no answer'), findsOneWidget);
    expect(find.text('203.0.113.24'), findsOneWidget);

    when(
      () => api.queryDns('b.test', type: any(named: 'type')),
    ).thenAnswer((_) async => const DnsLookup(rcode: 'NXDOMAIN'));
    await lookUp(tester, 'b.test');
    expect(find.text('Tokyo'), findsOneWidget);
    expect(find.text('No such domain'), findsOneWidget);

    when(() => api.queryDns('c.test', type: 'AAAA')).thenAnswer(
      (_) async => throw const CoreMethodException(
        code: 'timeout',
        message: 'dns exchange timed out',
      ),
    );
    await lookUp(tester, 'c.test');
    expect(find.text('203.0.113.24'), findsOneWidget);
    expect(find.text('Query timed out'), findsNothing);

    when(
      () => api.queryDns('c.test', type: 'A'),
    ).thenAnswer((_) async => const DnsLookup());
    await lookUp(tester, 'c.test');
    expect(find.text('Query timed out'), findsOneWidget);
  });

  testWidgets('an address is not asked of DNS', (tester) async {
    await pumpLookup(tester);
    await lookUp(tester, '192.0.2.1');

    expect(find.text('Tokyo'), findsOneWidget);
    expect(find.text('DNS'), findsNothing);
    verifyNever(() => api.queryDns(any(), type: any(named: 'type')));
  });

  testWidgets('an answer to an earlier lookup changes nothing', (tester) async {
    await pumpLookup(tester);
    final first = Completer<RuleMatch>();
    when(
      () => api.matchRule('first.test', port: 443),
    ).thenAnswer((_) => first.future);
    await tester.enterText(field, 'first.test');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Looking up'), findsOneWidget);

    await lookUp(tester, 'second.test');
    first.complete(_routeBy('first.test'));
    await tester.pumpAndSettle();
    expect(find.text('DomainSuffix,first.test'), findsNothing);
    expect(find.text('second.test · TCP\u00A0443'), findsOneWidget);
  });

  testWidgets('an answer after the page is left or cleared is dropped', (
    tester,
  ) async {
    await pumpLookup(tester, requests: ['a.test']);
    final late = Completer<RuleMatch>();
    when(
      () => api.matchRule(any(), port: any(named: 'port')),
    ).thenAnswer((_) => late.future);
    await tester.enterText(field, 'b.test');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('a.test'), findsOneWidget);
    await tester.tap(find.text('a.test'));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.pumpWidget(const SizedBox());
    late.complete(_routeBy('example.com'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('clearing the field goes back to the recent requests', (
    tester,
  ) async {
    await pumpLookup(tester, requests: ['a.test']);
    await lookUp(tester, 'video.example.com');
    expect(find.text('a.test'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('a.test'), findsOneWidget);
    expect(find.text('Tokyo'), findsNothing);
  });

  testWidgets('text that matches no recent request says so', (tester) async {
    await pumpLookup(tester, requests: ['a.test']);
    await tester.enterText(field, 'b');
    await tester.pumpAndSettle();
    expect(find.text('a.test'), findsNothing);
    expect(find.text(currentAppLocalizations.lookupNoRecent), findsOneWidget);

    await tester.enterText(field, 'a');
    await tester.pumpAndSettle();
    expect(find.text('a.test'), findsOneWidget);
    expect(find.text(currentAppLocalizations.lookupNoRecent), findsNothing);
  });

  testWidgets('edited text lists the recent requests, and the answer comes '
      'back with the text it was for', (tester) async {
    await pumpLookup(tester, requests: ['a.test']);
    await lookUp(tester, 'video.example.com');
    expect(find.text('Tokyo'), findsOneWidget);

    await tester.enterText(field, 'a.t');
    await tester.pumpAndSettle();
    expect(find.text('a.test'), findsOneWidget);
    expect(find.text('Tokyo'), findsNothing);

    await tester.enterText(field, 'video.example.com');
    await tester.pumpAndSettle();
    expect(find.text('Tokyo'), findsOneWidget);
    expect(find.text('a.test'), findsNothing);
    verify(() => api.matchRule(any(), port: any(named: 'port'))).called(1);
  });

  testWidgets('clearing the field after a lookup focuses it', (tester) async {
    await pumpLookup(tester);
    await lookUp(tester, 'video.example.com');
    bool focused() => tester.widget<EditableText>(field).focusNode.hasFocus;
    expect(focused(), isFalse);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(focused(), isTrue);
  });

  testWidgets('what names no host is refused without asking', (tester) async {
    await pumpLookup(tester);
    await lookUp(tester, 'not a domain');

    expect(find.text('Cannot look this up'), findsOneWidget);
    verifyNever(() => api.matchRule(any(), port: any(named: 'port')));
  });

  testWidgets('without a Core the page says so and asks nothing', (
    tester,
  ) async {
    await pumpLookup(tester, requests: ['a.test'], running: false);
    expect(find.text('Core is not running'), findsOneWidget);
    expect(find.text('a.test'), findsNothing);

    await lookUp(tester, 'a.test');
    verifyNever(() => api.matchRule(any(), port: any(named: 'port')));
  });

  testWidgets('where the app cannot paste only the hint is left', (
    tester,
  ) async {
    await pumpLookup(tester, canPaste: false);
    expect(find.text(currentAppLocalizations.lookupIdleTip), findsOneWidget);
    expect(find.text('Paste and look up'), findsNothing);
  });

  testWidgets('with no requests yet the clipboard is looked up', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': 'https://shop.example.org/cart'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpLookup(tester);
    await tester.tap(find.text('Paste and look up'));
    await tester.pumpAndSettle();
    verify(() => api.matchRule('shop.example.org', port: 443)).called(1);
  });

  testWidgets('rules only a connection can decide open as a list', (
    tester,
  ) async {
    await pumpLookup(tester);
    when(() => api.matchRule(any(), port: any(named: 'port'))).thenAnswer(
      (_) async => const RuleMatch(
        mode: Mode.rule,
        chains: ['DIRECT'],
        unknown: [
          NamedRule(
            rule: 'ProcessName',
            payload: 'curl',
            index: 3,
            needs: [RuleNeed.process],
          ),
          NamedRule(
            rule: 'SrcIPCIDR',
            payload: '192.0.2.0/24',
            index: 4,
            needs: [RuleNeed.source],
          ),
        ],
      ),
    );
    await lookUp(tester, 'a.test');
    expect(find.text('Depends on the app, the source device'), findsOneWidget);
    await tester.tap(find.text('2 rules may match first'));
    await tester.pumpAndSettle();
    expect(find.text('ProcessName,curl'), findsOneWidget);
    expect(find.text('#4'), findsOneWidget);
  });

  for (final (name, size) in [('phone', _phone), ('desktop', _desktop)]) {
    testWidgets('the $name keeps the field in place while the list scrolls', (
      tester,
    ) async {
      await pumpLookup(
        tester,
        size: size,
        requests: [for (var i = 0; i < 30; i++) 'host$i.test'],
      );
      expect(
        tester.widget<EditableText>(field).focusNode.hasFocus,
        size == _desktop,
      );
      final top = tester.getTopLeft(field);
      await tester.drag(find.text('host28.test'), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('host29.test').hitTestable(), findsNothing);
      expect(tester.getTopLeft(field), top);
      expect(field.hitTestable(), findsOneWidget);
    });
  }
}
