import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/custom/member_host.dart';
import 'package:fl_clash/views/profiles/custom/member_picker.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/custom_profile_fakes.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  Future<ProviderContainer> pumpPicker(WidgetTester tester) async {
    setTestView(tester, const Size(1400, 1000));
    final profile = Profile.custom(label: 'mine').copyWith(id: 1);
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        clashProvidersProvider.overrideWith(EmptyClashProviders.new),
        customProxiesProvider.overrideWith(
          () => FixedCustomProxies([
            for (var i = 0; i < 320; i++)
              CustomProxy(id: i + 1, definition: {'name': 'N$i', 'type': 'ss'}),
          ]),
        ),
        proxyGroupsProvider.overrideWith2((_) => EmptyProxyGroups()),
        proxyDialersProvider.overrideWith2((_) => EmptyProxyDialers()),
        currentProfileIdProvider.overrideWithBuild((_, _) => 1),
        proxyGroupProvider.overrideWithBuild(
          (_, _) => const ProxyGroup(
            id: 100,
            profileId: 1,
            name: 'Group',
            type: GroupType.Selector,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1400, 1000));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          child: SheetProvider(
            type: SheetType.bottomSheet,
            child: ProfileIdProvider(
              profileId: 1,
              child: MemberPicker(GroupMembersHost()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('a category counts what it holds until some of it is picked, '
      'and stays open over a search', (tester) async {
    await pumpPicker(tester);
    final l = currentAppLocalizations;
    expect(find.text('320'), findsOneWidget);

    await tester.tap(find.text(l.localProxies));
    await tester.pumpAndSettle();
    expect(
      find.byType(DecorationListItem, skipOffstage: false).evaluate().length,
      lessThan(60),
    );
    await tester.tap(find.text('N0'));
    await tester.tap(find.text('N1'));
    await tester.pumpAndSettle();
    expect(find.text(l.selectedCount(2)), findsOneWidget);
    expect(find.text('320'), findsNothing);

    await tester.enterText(find.byType(EditableText), 'N31');
    await tester.pumpAndSettle();
    expect(find.text('N1'), findsNothing);
    await tester.tap(find.byTooltip(l.clearSearch));
    await tester.pumpAndSettle();
    expect(find.text('N1'), findsOneWidget);
    expect(find.text('REJECT'), findsNothing);
  });

  testWidgets('TAILSCALE is offered only with an exit node or once picked', (
    tester,
  ) async {
    final container = await pumpPicker(tester);
    final group = container.listen(proxyGroupProvider, (_, _) {});
    Future<void> useExit(String exitNode) async {
      container.read(tailscaleSettingProvider.notifier).value = Tailscale(
        enable: true,
        exitNode: exitNode,
      );
      await tester.pumpAndSettle();
    }

    final tailscale = find.text(tailscaleOutbound);
    await useExit('');
    await tester.tap(find.text(currentAppLocalizations.basicStrategy));
    await tester.pumpAndSettle();
    expect(find.text('REJECT'), findsOneWidget);
    expect(tailscale, findsNothing);

    await useExit('100.64.0.2');
    await tester.tap(tailscale);
    await useExit('');
    expect(tailscale, findsOneWidget);
    expect(group.read().proxies, [tailscaleOutbound]);

    await tester.tap(tailscale);
    await tester.pumpAndSettle();
    expect(tailscale, findsNothing);
  });
}
