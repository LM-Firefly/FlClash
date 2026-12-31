import 'dart:io';

import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/trust.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';
import '../helpers/trust_sample.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const store = HostTrustStore();
  final sample = readTrustSample();
  late FakeRun run;

  setUp(() async {
    final root = Directory.systemTemp.createTempSync('host_trust');
    addTearDown(() => root.deleteSync(recursive: true));
    await useAppPaths(root);
    run = (await useTestHost()).run;
    final port = windowPort;
    windowPort = null;
    addTearDown(() => windowPort = port);
  });

  test('a check is read as the host tells it', () async {
    final told = sample['check']! as Map<String, Object?>;
    run.answers['trust.check'] = (_) => told;

    final check = await store.check();
    expect(check.trust, MitmTrust.untrusted);
    expect(check.missingStores, ['Chrome']);
    expect(check.untrustedStores, ['Firefox (one)']);
    expect(check.certutilInstall, 'sudo pacman -S nss');
    expect(check.fingerprint, isNull, reason: 'the host records it');

    final names = sample['trust']! as List;
    final read = <MitmTrust>[];
    for (final name in names) {
      run.answers['trust.check'] = (_) => {...told, 'trust': name};
      read.add((await store.check()).trust);
    }
    expect(read, unorderedEquals(MitmTrust.values));
  });

  test('a change is read as the host tells it', () async {
    run.answers['trust.install'] = (_) => sample['install'];
    expect(await store.install(), MitmInstallOutcome.installed);
    run.answers['trust.install'] = (_) => null;
    expect(await store.install(), isNull);

    final outcomes = <MitmRemoveOutcome?>[];
    for (final outcome in sample['remove']! as List) {
      run.answers['trust.remove'] = (_) => outcome;
      outcomes.add(await store.remove());
    }
    expect(outcomes, [MitmRemoveOutcome.removed, MitmRemoveOutcome.failed]);

    run.answers['trust.regenerate'] = (_) => {'removed': false};
    expect(await store.regenerate(), isFalse);
  });
}
