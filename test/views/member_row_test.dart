import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/custom/members.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/custom_profile_fakes.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  for (final style in ListStyle.values) {
    for (final scale in const [1.0, 1.5]) {
      testWidgets('a member stands as tall as its name, tag and padding, '
          '${style.name} at $scale', (tester) async {
        setTestView(tester, const Size(400, 900));
        final profile = Profile.custom(label: 'mine').copyWith(id: 1);
        final container = ProviderContainer(
          overrides: [
            themeSettingProvider.overrideWithBuild(
              (_, _) => ThemeProps(listStyle: style),
            ),
            profilesProvider.overrideWith(() => TestProfiles([profile])),
            clashProvidersProvider.overrideWith(EmptyClashProviders.new),
            customProxiesProvider.overrideWith(
              () => FixedCustomProxies(const []),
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
                proxies: ['DIRECT', 'REJECT'],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        globalState.container = container;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: TestApp(
              child: ProfileIdProvider(
                profileId: 1,
                child: Builder(
                  builder: (context) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(scale)),
                    child: const CustomScrollView(
                      slivers: [ProxyGroupMembersSliver()],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final row = find.widgetWithText(ListRow, 'DIRECT');
        double heightOf(Finder part) => tester
            .getSize(find.descendant(of: row, matching: part).first)
            .height;
        expect(
          tester.getSize(row).height,
          heightOf(find.text('DIRECT')) +
              heightOf(find.byType(TonalChip)) +
              2 * listTwoLineRowVerticalPadding,
        );
        final tag = find.descendant(of: row, matching: find.byType(TonalChip));
        final label = find.descendant(of: tag, matching: find.byType(Text));
        expect(
          tester.getSize(tag).width - tester.getSize(label).width,
          lessThan(20),
        );
      });
    }
  }
}
