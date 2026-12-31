import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTemporaryAppPaths();

  late TestState state;
  late ProviderContainer container;

  setUp(() async {
    state = await useTestHost();
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  List<Object?> asked(String method) => [
    for (final (name, params) in state.calls)
      if (name == method) (params! as Map)['profile'],
  ];

  test('the extend page reads the outbounds of the profile file', () async {
    final profile = Profile.normal(label: 'p');
    await state.putProfiles([profile]);
    state.run.answers['run.outbounds'] = (_) => {
      'proxies': [
        {'name': 'a', 'type': 'ss'},
      ],
      'proxyGroups': [
        {'name': 'g', 'type': 'select'},
      ],
    };
    final preview = sourcePreviewProvider(profile.id);
    container.listen(preview, (_, _) {});
    final read = (await container.read(preview.future))!;

    expect(
      {
        for (final proxy in read.proxies) proxy.name: proxy.type,
        for (final group in read.proxyGroups) group.name: group.type,
      },
      {'a': 'ss', 'g': 'select'},
    );
    expect(asked('run.outbounds'), [profile.id]);
  });

  test('the upstreams of a profile are the host\'s, asked again once it '
      'is updated', () async {
    final profile = Profile.normal(label: 'p');
    await state.putProfiles([profile]);
    state.run.answers['run.dial_targets'] = (_) => {
      'proxies': [
        {'name': 'X', 'type': 'direct'},
      ],
      'proxyGroups': [
        {'name': 'G', 'type': 'select'},
      ],
    };
    final targets = tailnetTargetsProvider(profile.id);
    container.listen(targets, (_, _) {});
    final names = await container.read(targets.future);
    expect(names.groups, {'G': 'select'});
    expect(names.nodes, {'X': 'direct'});

    await state.putProfiles([profile.copyWith(lastUpdateDate: DateTime(2026))]);
    await pumpEventQueue();
    await container.read(targets.future);
    expect(asked('run.dial_targets'), [profile.id, profile.id]);
  });
}
