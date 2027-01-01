import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/tailnet.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/banner.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app.dart';
import 'config.dart';
import 'core.dart';
import 'run.dart';
import 'state.dart';

part 'generated/tailnet.g.dart';

@riverpod
bool tailnetEnabled(Ref ref) {
  return ref.watch(hostFeaturesProvider).contains(HostFeature.tailscale) &&
      ref.watch(tailscaleSettingProvider.select((state) => state.enable));
}

/// The outbounds the Core adds for the joined networks.
@riverpod
List<String> meshOutbounds(Ref ref) {
  return meshOutboundsOf(ref.watch(tailnetEnabledProvider));
}

/// What a list offers of [meshOutbounds]. Without an exit node they refuse
/// public traffic, so only one already [picked] stays.
@riverpod
List<String> offeredMeshOutbounds(Ref ref, {bool picked = false}) {
  final offered =
      picked ||
      ref.watch(
        tailscaleSettingProvider.select((state) => state.exitNode.isNotEmpty),
      );
  return offered ? ref.watch(meshOutboundsProvider) : const [];
}

@riverpod
List<String> ruleBaseTargets(Ref ref) {
  return [...RuleTarget.baseTargetNames, ...ref.watch(meshOutboundsProvider)];
}

@Riverpod(keepAlive: true)
Future<String> tailnetDefaultHostname(Ref ref) =>
    host.client.send(HostApi.tailnetDefaultHostname());

extension TailnetSnapshot on AsyncValue<MeshStatus?> {
  MeshStatus? get current => isLoading || hasError ? null : value;
}

extension TailnetNode on MeshStatus {
  (String, String?) get localNode => (name, own?.id);
}

extension TailnetConfig on Tailscale {
  (String, String, bool) get registration => (controlUrl, authKey, ephemeral);
  Tailscale get nodeSettings =>
      copyWith(inbound: const TailscaleInbound(), exitNode: '');
}

@riverpod
bool tailnetApplied(Ref ref) =>
    ref.watch(runStateProvider.select((run) => run.tailnetApplied));

@riverpod
Stream<MeshStatus?> tailnetStatus(Ref ref) {
  final settings = ref.watch(
    tailscaleSettingProvider.select((s) => s.nodeSettings),
  );
  if (!settings.enable ||
      !ref.watch(isStartProvider) ||
      ref.watch(coreStatusProvider) != CoreStatus.connected ||
      !ref.watch(tailnetAppliedProvider)) {
    return Stream.value(null);
  }
  return ref.watch(coreHandlerProvider).api.watchTailnet();
}

const _linkTimeout = Duration(seconds: 30);

@Riverpod(keepAlive: true)
class TailnetSignIn extends _$TailnetSignIn {
  /// What the login under way signs in with.
  @override
  MeshLoginBy? build() => null;

  Future<void> signIn([MeshLoginBy by = MeshLoginBy.link]) async {
    if (state != null ||
        ref.read(tailnetStatusProvider).current?.state !=
            MeshState.needsLogin) {
      return;
    }
    state = by;
    final ready = Completer<String?>();
    late final ProviderSubscription<AsyncValue<MeshStatus?>> watch;
    late final Timer timeout;
    void stop() {
      timeout.cancel();
      if (watch.closed) return;
      watch.close();
      if (!ready.isCompleted) ready.complete(null);
      if (ref.mounted) state = null;
    }

    watch = ref.listen(tailnetStatusProvider, (previous, next) {
      final status = next.current;
      if (status == null || status.state != MeshState.needsLogin) {
        stop();
      } else if (by == MeshLoginBy.authKey) {
        final error = status.loginError;
        if (error.isNotEmpty && previous?.current?.loginError != error) stop();
      } else if (!ready.isCompleted &&
          status.login is MeshLoginReady &&
          previous?.current?.loginUrl != status.loginUrl) {
        ready.complete(status.loginUrl);
      }
    });
    timeout = Timer(_linkTimeout, stop);
    final unregister = ref.onDispose(() {
      timeout.cancel();
      if (!ready.isCompleted) ready.complete(null);
    });
    try {
      await host.client.send(HostApi.tailnetLogin(by: by));
      final url = await ready.future;
      timeout.cancel();
      if (watch.closed ||
          url == null ||
          url.isEmpty ||
          watch.read().current?.loginUrl != url) {
        return;
      }
      if (!url.startsWith(RegExp('https?://'))) {
        final l = currentAppLocalizations;
        final confirmed = await dialogs.showMessage(
          message: TextSpan(text: url),
          title: l.externalLink,
          confirmText: l.go,
        );
        if (confirmed != true ||
            !ref.mounted ||
            watch.closed ||
            watch.read().current?.loginUrl != url) {
          return;
        }
      }
      await openWebPage(Uri.parse(url));
    } catch (error) {
      if (ref.mounted && !watch.closed) {
        dialogs.showBanner(
          userFacingErrorMessage(error, currentAppLocalizations),
          level: BannerLevel.error,
        );
      }
    } finally {
      unregister();
      stop();
    }
  }
}

@Riverpod(keepAlive: true)
class TailnetExit extends _$TailnetExit {
  @override
  String? build() => null;

  /// [seen] and [status] are what the user chose by, which the host judges.
  Future<void> select(Tailscale seen, MeshStatus status, MeshPeer? peer) async {
    if (state != null) return;
    state = peer == null ? '' : status.nameOf(peer);
    try {
      if (!await host.client.setTailnetExit(seen, status, peer)) {
        dialogs.showBanner(
          currentAppLocalizations.tailnetCheckExit,
          level: BannerLevel.warning,
        );
      }
    } catch (error) {
      dialogs.showBanner(
        userFacingErrorMessage(error, currentAppLocalizations),
        level: BannerLevel.error,
      );
    } finally {
      if (ref.mounted) state = null;
    }
  }
}

@riverpod
TailnetPhase tailnetPhase(Ref ref) {
  if (!ref.watch(tailnetEnabledProvider)) {
    return TailnetPhase.off;
  }
  if (!ref.watch(isStartProvider)) {
    return TailnetPhase.idle;
  }
  final status = ref.watch(tailnetStatusProvider);
  if (status.hasError) return TailnetPhase.failed;
  return switch (status.current?.state) {
    null || MeshState.starting || MeshState.stopped =>
      ref.watch(suspendProvider)
          ? TailnetPhase.suspended
          : TailnetPhase.connecting,
    MeshState.needsLogin => TailnetPhase.needsLogin,
    MeshState.needsApproval => TailnetPhase.needsApproval,
    MeshState.running => TailnetPhase.connected,
    MeshState.failed => TailnetPhase.failed,
  };
}

@riverpod
bool tailnetLive(Ref ref) {
  final phase = ref.watch(tailnetPhaseProvider);
  return phase != TailnetPhase.off &&
      phase != TailnetPhase.idle &&
      ref.watch(heldCoreStatusProvider) != CoreStatus.disconnected;
}
