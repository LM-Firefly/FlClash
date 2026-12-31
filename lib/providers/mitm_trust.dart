import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app.dart';
import 'mitm.dart';
import 'remembered.dart';

part 'generated/mitm_trust.g.dart';

const _key = 'mitm_trust';

void rememberMitmTrust(Ref ref, MitmCertificate? ca, MitmTrust trust) => ref
    .read(rememberedProvider.notifier)
    .keep(_key, {'ca': ca?.fingerprint, 'trust': trust.name});

@riverpod
({String? ca, MitmTrust trust})? lastMitmTrust(Ref ref) {
  if (ref.watch(lastFoundProvider(_key)) case {
    'ca': final String? ca,
    'trust': final String name,
  }) {
    final trust = MitmTrust.values.asNameMap()[name];
    return trust == null ? null : (ca: ca, trust: trust);
  }
  return null;
}

/// For pages to show, never to act on: the last result until this run has one,
/// unless it was of another CA. Starts no check before the Core is connected:
/// one that fails then keeps its error.
@riverpod
AsyncValue<MitmTrustCheck> shownMitmTrust(Ref ref) {
  final isConnected = ref.watch(
    coreStatusProvider.select((status) => status == CoreStatus.connected),
  );
  final state = isConnected || ref.watch(mitmTrustStateProvider.exists)
      ? ref.watch(mitmTrustStateProvider).unwrapPrevious()
      : const AsyncLoading<MitmTrustCheck>();
  final last = ref.watch(lastMitmTrustProvider);
  if (last == null || !state.isLoading) {
    return state;
  }
  final ca = isConnected || ref.watch(mitmCaProvider.exists)
      ? ref.watch(mitmCaProvider)
      : const AsyncLoading<MitmCertificate?>();
  return !ca.hasValue || ca.value?.fingerprint == last.ca
      ? AsyncData(MitmTrustCheck.byHost(last.trust))
      : state;
}
