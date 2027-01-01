import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/fake_tunnel.dart';
import '../helpers/module_reads.dart';
import '../helpers/test_database_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTemporaryAppPaths();

  test('a failed read is tried again with no run up', () async {
    final module = MitmModule(
      id: 1,
      name: 'm',
      url: 'https://m.test',
      lastUpdateTime: DateTime(2026),
    );
    final directory = Directory(await appPath.mitmModulesDirPath)
      ..createSync(recursive: true);
    File(p.join(directory.path, module.fileName)).writeAsStringSync('plain');
    final mocks = coreMocks();
    when(
      () => mocks.backend.hosting,
    ).thenReturn(TunnelHosting(FakeTunnelHost()));
    var reads = 0;
    stubModuleReads(mocks.api, (_, _) {
      if (++reads == 1) throw StateError('busy');
      return moduleRead();
    });
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        mitmModulesProvider.overrideWith(() => TestMitmModules([module])),
      ],
    );
    addTearDown(container.dispose);
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    container.listen(mitmModulesProvider, (_, _) {});
    await container.read(mitmModulesProvider.future);

    final read = Completer<void>();
    container.listen(
      mitmModuleContentProvider(module.id),
      (_, next) {
        if (next.value != null && !read.isCompleted) {
          read.complete();
        }
      },
      onError: (_, _) {},
      fireImmediately: true,
    );
    await read.future.timeout(const Duration(seconds: 5));

    expect(reads, 2);
  });
}
