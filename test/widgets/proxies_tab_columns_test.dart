import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/proxies/tab.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/core_mocks.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  // Cards stand 20 clear of either side, which leaves 745 and 755 of these.
  for (final (width, columns) in [(785.0, 3), (795.0, 4)]) {
    testWidgets('a page $width wide fits its cards in $columns columns', (
      tester,
    ) async {
      tester.view
        ..physicalSize = Size(width, 600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final group = Group(
        name: 'A',
        type: GroupType.Selector,
        now: 'Proxy 0',
        all: [
          for (var i = 0; i < 12; i++) Proxy(name: 'Proxy $i', type: 'Direct'),
        ],
      );
      final profile = Profile.normal().copyWith(currentGroupName: 'A');
      final container = ProviderContainer(
        overrides: [
          ...runningCore(coreMocks().controller),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          profilesProvider.overrideWith(() => TestProfiles([profile])),
          currentGroupsStateProvider.overrideWithValue(
            GroupsState(value: [group]),
          ),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      container.read(viewSizeProvider.notifier).value = Size(width, 600);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: const ProxiesTabView(),
            homeBuilder: (child) => HostScaffold(body: child),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
      expect(
        (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        columns,
      );
    });
  }
}
