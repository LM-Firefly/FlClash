import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/banner.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app.dart';
import 'config.dart';
import 'core.dart';
import 'state.dart';

part 'generated/tailnet.g.dart';

@riverpod
bool tailnetEnabled(Ref ref) {
  return ref.watch(tailscaleSettingProvider.select((state) => state.enable));
}

/// The outbounds the Core adds for the joined networks.
@riverpod
List<String> meshOutbounds(Ref ref) {
  return [if (ref.watch(tailnetEnabledProvider)) tailscaleOutbound];
}

@riverpod
List<String> ruleBaseTargets(Ref ref) {
  return [...RuleTarget.baseTargetNames, ...ref.watch(meshOutboundsProvider)];
}

@Riverpod(keepAlive: true)
Future<String> tailnetDefaultHostname(Ref ref) async {
  return defaultTailscaleHostname(await readDeviceNames());
}

@riverpod
Stream<MeshStatus?> tailnetStatus(Ref ref) {
  final watching =
      ref.watch(tailnetEnabledProvider) &&
      ref.watch(isStartProvider) &&
      ref.watch(coreStatusProvider) == CoreStatus.connected;
  if (!watching) {
    return Stream.value(null);
  }
  return ref.read(coreHandlerProvider).api.watchTailnet();
}

@visibleForTesting
Future<bool> Function(Uri url) openSignInPage = launchUrl;

// The Core's own limit on a login request, `loginTimeout` in Concord's
// crates/tsnet/go/login.go.
const _linkTimeout = Duration(seconds: 30);

/// Whether the user asked to sign in and the link has not arrived yet.
@Riverpod(keepAlive: true)
class TailnetSignIn extends _$TailnetSignIn {
  @override
  bool build() => false;

  Future<void> signIn() async {
    if (state) {
      return;
    }
    state = true;
    final String url;
    try {
      url = await _requestLink();
    } catch (error) {
      if (!_loginIsOver(error)) {
        dialogs.showBanner(
          userFacingErrorMessage(error, currentAppLocalizations),
          level: BannerLevel.error,
        );
      }
      return;
    } finally {
      state = false;
    }
    // The control server chooses the link, so only a web page opens unasked.
    if (url.startsWith(RegExp('https?://'))) {
      await openSignInPage(Uri.parse(url));
    } else if (url.isNotEmpty) {
      await dialogs.openUrl(url);
    }
  }

  // The status can still ask for a login the Core has just finished, and the
  // Core then refuses a request for another.
  bool _loginIsOver(Object error) =>
      error is CoreMethodException &&
      error.kind == 'unavailable' &&
      ref.read(tailnetStatusProvider).value?.login is MeshLoginIdle;

  // A refused auth key can report the request as failed and the link still
  // follows, so a failure alone does not end the wait.
  Future<String> _requestLink() async {
    final api = ref.read(coreHandlerProvider).api;
    await api.loginTailnet();
    final settled = await api
        .watchTailnet()
        .where(
          (status) =>
              status.state != MeshState.needsLogin ||
              status.login is MeshLoginReady,
        )
        .timeout(_linkTimeout, onTimeout: (sink) => sink.close())
        .take(1)
        .toList();
    return settled.firstOrNull?.loginUrl ?? '';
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
  return switch (ref.watch(tailnetStatusProvider).value?.state) {
    null || MeshState.starting || MeshState.stopped => TailnetPhase.connecting,
    MeshState.needsLogin => TailnetPhase.needsLogin,
    MeshState.needsApproval => TailnetPhase.needsApproval,
    MeshState.running => TailnetPhase.connected,
    MeshState.failed => TailnetPhase.failed,
  };
}
