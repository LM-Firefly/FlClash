import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/views/profiles/custom/member_picker.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/custom_providers_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final home = Directory.systemTemp.createTempSync('custom_providers');
    addTearDown(() => home.deleteSync(recursive: true));
    await useAppPaths(home);
  });

  testWidgets('lists the providers its groups and rules name', (tester) async {
    await pumpProvidersView(
      tester,
      groups: const [
        ProxyGroup(
          id: 1,
          name: 'g',
          type: GroupType.Selector,
          use: ['sub', 'gone'],
        ),
      ],
      rules: [
        Rule.parse('RULE-SET,cn,DIRECT', id: 2),
        Rule.parse('RULE-SET,missing,DIRECT', id: 3),
      ],
    );
    final l = currentAppLocalizations;

    for (final name in ['sub', 'gone', 'cn', 'missing']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text(l.proxies), findsOneWidget);
    expect(find.text(l.rules), findsOneWidget);
    expect(find.byType(LastUpdateTimeText), findsOneWidget);
    expect(find.text('https://example.com/sub'), findsNothing);
    expect(find.byType(InfoMessageButton), findsNWidgets(2));
  });

  testWidgets('builds only the providers in view', (tester) async {
    await pumpProvidersView(
      tester,
      rules: [
        for (var i = 0; i < 60; i++)
          Rule.parse('RULE-SET,set-$i,DIRECT', id: i + 1),
      ],
    );

    expect(find.text('set-0'), findsOneWidget);
    expect(find.text('set-59', skipOffstage: false), findsNothing);
  });

  testWidgets('a rule set scrolled back to shows when its file changed at '
      'once', (tester) async {
    final cached = await tester.runAsync(() async {
      return File(await cnRuleProvider.path).create(recursive: true);
    });
    addTearDown(() => cached?.deleteSync());
    await pumpProvidersView(
      tester,
      rules: [
        Rule.parse('RULE-SET,cn,DIRECT', id: 1),
        for (var i = 1; i < 60; i++)
          Rule.parse('RULE-SET,set-$i,DIRECT', id: i + 1),
      ],
    );
    for (var step = 0; step < 5; step++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.byType(LastUpdateTimeText), findsOneWidget);
    final scrollable = find.byType(Scrollable).first;

    await tester.drag(scrollable, const Offset(0, -3000));
    await tester.pump();
    expect(find.text('cn'), findsNothing);
    await tester.drag(scrollable, const Offset(0, 3000));
    await tester.pump();

    expect(find.text('cn'), findsOneWidget);
    expect(find.byType(LastUpdateTimeText), findsOneWidget);
  });

  testWidgets('marks no provider missing until the profile data loads', (
    tester,
  ) async {
    await pumpProvidersView(
      tester,
      groups: const [
        ProxyGroup(id: 1, name: 'g', type: GroupType.Selector, use: ['sub']),
      ],
      rules: [Rule.parse('RULE-SET,missing,DIRECT', id: 2)],
      loaded: false,
    );

    expect(find.text('sub'), findsOneWidget);
    expect(find.text('missing'), findsOneWidget);
    expect(find.byType(InfoMessageButton), findsNothing);
  });

  testWidgets('a provider sets only the options added in its sheet', (
    tester,
  ) async {
    await pumpProvidersView(
      tester,
      groups: const [
        ProxyGroup(id: 1, name: 'g', type: GroupType.Selector, use: ['sub']),
      ],
    );
    final l = currentAppLocalizations;

    await tester.tap(find.text('sub'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.byTooltip(l.quickEdit), findsNothing);

    await tester.tap(find.text(l.addSettingEntry));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.testInterval));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '600');
    await tester.tap(find.widgetWithText(TextButton, l.save));
    await tester.pumpAndSettle();

    expect(
      providersOverrides().proxyProviders['sub'],
      const ProxyProviderOptions(
        source: 'sub',
        healthCheck: ProviderHealthCheck(interval: 600),
      ),
    );
  });

  testWidgets('an override starts at the value it is added to set', (
    tester,
  ) async {
    await pumpProvidersView(
      tester,
      groups: const [
        ProxyGroup(id: 1, name: 'g', type: GroupType.Selector, use: ['sub']),
      ],
    );
    final l = currentAppLocalizations;

    await tester.tap(find.text('sub'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.addSettingEntry));
    await tester.pumpAndSettle();
    for (final option in ['UDP', l.ipVersion]) {
      await tester.ensureVisible(find.text(option));
      await tester.pump();
      await tester.tap(find.text(option));
      await tester.pumpAndSettle();
    }
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, l.save));
    await tester.pumpAndSettle();

    expect(
      providersOverrides().proxyProviders['sub'],
      const ProxyProviderOptions(
        source: 'sub',
        proxyOverride: ProviderOverride(udp: true, ipVersion: IpVersion.dual),
      ),
    );
  });

  testWidgets('text options left empty stay after reopening', (tester) async {
    await pumpProvidersView(
      tester,
      groups: const [
        ProxyGroup(id: 1, name: 'g', type: GroupType.Selector, use: ['sub']),
      ],
    );
    final l = currentAppLocalizations;
    final titles = [l.expectedStatus, l.additionalPrefix, l.additionalSuffix];

    await tester.tap(find.text('sub'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.addSettingEntry));
    await tester.pumpAndSettle();
    for (final title in titles) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }
    await tester.pageBack();
    await tester.pumpAndSettle();
    for (final (title, partOfName) in [
      (l.expectedStatus, false),
      (l.additionalPrefix, true),
      (l.additionalSuffix, true),
    ]) {
      final input = tester.widget<EditableText>(
        find.descendant(
          of: find.widgetWithText(FormRow, title),
          matching: find.byType(EditableText),
        ),
      );
      expect(input.autocorrect, partOfName, reason: title);
      expect(input.enableIMEPersonalizedLearning, partOfName, reason: title);
    }
    await tester.tap(find.widgetWithText(TextButton, l.save));
    await tester.pumpAndSettle();

    expect(
      providersOverrides().proxyProviders['sub'],
      const ProxyProviderOptions(
        source: 'sub',
        healthCheck: ProviderHealthCheck(expectedStatus: ''),
        proxyOverride: ProviderOverride(
          additionalPrefix: '',
          additionalSuffix: '',
        ),
      ),
    );

    await tester.tap(find.text('sub'));
    await tester.pumpAndSettle();
    for (final title in titles) {
      expect(
        find.widgetWithText(FormRow, title),
        findsOneWidget,
        reason: title,
      );
    }
  });

  testWidgets('options emptied after holding a value are dropped', (
    tester,
  ) async {
    await pumpProvidersView(
      tester,
      groups: const [
        ProxyGroup(id: 1, name: 'g', type: GroupType.Selector, use: ['sub']),
      ],
      overrides: const ProfileOverrides(
        proxyProviders: {
          'sub': ProxyProviderOptions(
            healthCheck: ProviderHealthCheck(
              url: 'https://cp.example',
              interval: 300,
              expectedStatus: '',
            ),
          ),
        },
      ),
    );
    final l = currentAppLocalizations;
    Finder fieldIn(String title) => find.descendant(
      of: find.widgetWithText(FormRow, title),
      matching: find.byType(TextFormField),
    );

    await tester.tap(find.text('sub'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldIn(l.testUrl), '');
    await tester.enterText(fieldIn(l.testInterval), '');
    await tester.tap(find.widgetWithText(TextButton, l.save));
    await tester.pumpAndSettle();

    expect(
      providersOverrides().proxyProviders['sub'],
      const ProxyProviderOptions(
        source: 'sub',
        healthCheck: ProviderHealthCheck(expectedStatus: ''),
      ),
    );
  });

  testWidgets('filters are picked from the presets as member rows', (
    tester,
  ) async {
    final hongKong = defaultFilters.first;
    await pumpProvidersView(
      tester,
      groups: const [
        ProxyGroup(id: 1, name: 'g', type: GroupType.Selector, use: ['sub']),
      ],
      overrides: const ProfileOverrides(
        proxyProviders: {'sub': ProxyProviderOptions(excludeFilter: 'x')},
      ),
    );
    final l = currentAppLocalizations;
    final picker = find.byType(MemberPicker<ProxyProviderOptions>);

    await tester.tap(find.text('sub'));
    await tester.pumpAndSettle();
    expect(find.text('x'), findsOneWidget);
    await tester.tap(find.text(l.addFilters));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: picker, matching: find.text(l.filters)),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: picker, matching: find.text(hongKong.label)),
    );
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(hongKong.label), findsOneWidget);

    final excluded = find.ancestor(
      of: find.text('x'),
      matching: find.byType(DecorationListItem),
    );
    await tester.tap(
      find.descendant(of: excluded, matching: find.byTooltip(l.remove)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, l.save));
    await tester.pumpAndSettle();

    expect(
      providersOverrides().proxyProviders['sub'],
      ProxyProviderOptions(source: 'sub', filter: hongKong.regex),
    );
  });

  testWidgets('a rule set is listed without opening its options', (
    tester,
  ) async {
    await pumpProvidersView(
      tester,
      rules: [Rule.parse('RULE-SET,cn,DIRECT', id: 2)],
    );

    await tester.tap(find.text('cn'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets('an empty page says it has no providers', (tester) async {
    await pumpProvidersView(tester);

    final l = currentAppLocalizations;
    expect(find.text(l.nullTip(l.providers)), findsOneWidget);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TonalButton, l.add));
    await tester.pumpAndSettle();
    expect(find.text(l.selectProfile), findsOneWidget);
  });
}
