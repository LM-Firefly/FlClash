import 'dart:async';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/core_mocks.dart';
import '../helpers/shown_run.dart';
import '../helpers/test_profiles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<StreamController<ProxyUpdate>> watches;
  late ProviderContainer container;
  late ProxiesAction action;

  setUp(() {
    final mocks = coreMocks();
    watches = [];
    when(() => mocks.api.watchProxies()).thenAnswer((_) {
      final watch = StreamController<ProxyUpdate>.broadcast();
      addTearDown(watch.close);
      watches.add(watch);
      return watch.stream;
    });
    container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        profilesProvider.overrideWith(TestProfiles.new),
        currentProfileIdProvider.overrideWithBuild((_, _) => null),
        runStateProvider.overrideWith(ShownRun.new),
      ],
    );
    addTearDown(container.dispose);
    action = container.read(proxiesActionProvider.notifier);
  });

  void list(String group) => watches.last.add(
    DecodedProxiesReset(
      ProxyGroupsDto(
        order: [group],
        groups: [
          GroupInfo(
            name: group,
            type: 'Selector',
            all: const ['HK-01'],
            testUrl: '',
            hidden: false,
            icon: '',
          ),
        ],
        nodes: const [NodeInfo(name: 'HK-01', type: 'ss')],
      ),
    ),
  );

  List<String> shown() => [
    for (final group in container.read(groupsProvider)) group.name,
  ];

  test('a config that cannot be made empties the list, which opens again '
      'by itself after an edit', () async {
    action.openGroupsFeed();
    list('Old');
    await action.groupsListed();
    watches.last.addError(StateError('refused'));
    await pumpEventQueue();
    expect(shown(), isEmpty);
    expect(container.read(groupsFailureProvider), isStateError);
    expect(watches, hasLength(1));

    await action.updateGroups();
    expect(shown(), isEmpty, reason: 'what was listed is of no use');

    container.shownRun.show({'config_edits': 1});
    expect(watches, hasLength(2));
    watches.last.addError(StateError('refused'));
    await pumpEventQueue();
    expect(watches, hasLength(2), reason: 'nothing changed since');

    container.shownRun.show({'config_edits': 2});
    list('New');
    await action.groupsListed();
    expect(shown(), ['New']);
    expect(container.read(groupsFailureProvider), isNull);

    container.shownRun.show({'config_edits': 3});
    expect(watches, hasLength(3), reason: 'the stream tells that itself');
  });

  test('a watch of a running Core that fails ends the reload with what was '
      'listed', () async {
    container.shownRun.showCore(CoreStatus.connected, {
      'applied': {'state': 'unknown'},
    });
    action.openGroupsFeed();
    list('Old');
    await action.groupsListed();
    final reloading = action.reloadGroups();
    await pumpEventQueue();
    expect(watches, hasLength(2));
    watches.last.addError(StateError('refused'));
    await reloading;

    expect(shown(), ['Old']);
  });
}
