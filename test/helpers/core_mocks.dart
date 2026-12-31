import 'dart:async';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/service.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/misc.dart' show Override;

final class DecodedProxiesReset extends ProxiesReset {
  @override
  final ProxyGroupsDto groups;

  const DecodedProxiesReset(this.groups);
}

class MockCoreApi extends Mock implements CoreApi {}

class MockCoreBackend extends Mock implements CoreBackend {}

CoreHosting get androidHosting => AndroidServiceHosting(Service());

typedef CoreMocks = ({
  MockCoreBackend backend,
  MockCoreApi api,
  CoreController controller,
});

/// The model-level helpers of [ModelApi] call [MockCoreApi], so stub the
/// underlying call.
CoreMocks coreMocks() {
  registerFallbackValue(ProviderKind.proxy);
  final backend = MockCoreBackend();
  final api = MockCoreApi();
  when(() => backend.api).thenReturn(api);
  when(() => backend.hosting).thenReturn(const ChildProcessHosting());
  return (backend: backend, api: api, controller: CoreController(backend));
}

void stubSilentFeeds(MockCoreApi api) {
  registerFallbackValue(LogLevel.info);
  when(() => api.watchDns()).thenAnswer((_) => const Stream.empty());
  when(
    () => api.watchEvents(delays: any(named: 'delays')),
  ).thenAnswer((_) => const Stream.empty());
  when(
    () => api.watchConnections(maxBatchMs: any(named: 'maxBatchMs')),
  ).thenAnswer((_) => const Stream.empty());
  when(() => api.watchProxies()).thenAnswer((_) => const Stream.empty());
  when(
    () => api.watchLogs(level: any(named: 'level')),
  ).thenAnswer((_) => const Stream.empty());
  when(
    () => api.watchTraffic(
      intervalMs: any(named: 'intervalMs'),
      onlyProxy: any(named: 'onlyProxy'),
    ),
  ).thenAnswer((_) => const Stream.empty());
}

/// [controller] as a Core that runs a config.
List<Override> runningCore(CoreController controller) => [
  coreHandlerProvider.overrideWithValue(controller),
  coreHasConfigProvider.overrideWithValue(true),
];

/// As far as the pages see: the groups are listed, by a Core that runs a config.
List<Override> get listedByCore => [
  groupsKnownProvider.overrideWithValue(true),
  coreHasConfigProvider.overrideWithValue(true),
];
