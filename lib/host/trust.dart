import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/enum/enum.dart';

import 'app_host.dart';
import 'asking.dart';
import 'generated/host_api.dart';

final class HostTrustStore implements HostMitmTrustStore {
  const HostTrustStore();

  @override
  Future<MitmTrustCheck> check() async {
    final check = await host.client.send(HostApi.trustCheck());
    return MitmTrustCheck.byHost(
      switch (check.trust) {
        TrustState.notGenerated => MitmTrust.notGenerated,
        TrustState.notInstalled => MitmTrust.notInstalled,
        TrustState.untrusted => MitmTrust.untrusted,
        TrustState.ready => MitmTrust.ready,
      },
      missingStores: check.missingStores,
      untrustedStores: check.untrustedStores,
      certutilInstall: check.certutilInstall,
    );
  }

  @override
  Future<MitmInstallOutcome?> install() async =>
      switch (await sendAsking(HostApi.trustInstall())) {
        TrustInstalled.installed => MitmInstallOutcome.installed,
        null => null,
      };

  @override
  Future<MitmRemoveOutcome?> remove() async =>
      switch (await sendAsking(HostApi.trustRemove())) {
        TrustRemoval.removed => MitmRemoveOutcome.removed,
        TrustRemoval.failed => MitmRemoveOutcome.failed,
        null => null,
      };

  @override
  Future<bool> regenerate() async =>
      (await sendAsking(HostApi.trustRegenerate())).removed;
}
