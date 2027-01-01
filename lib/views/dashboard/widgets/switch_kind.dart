import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/mitm.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:fl_clash/views/connection/http_capture.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef SwitchState = ({bool value, String status});

extension DashboardSwitchKindView on DashboardSwitchKind {
  Glyph get glyph => switch (this) {
    DashboardSwitchKind.vpn => AppGlyphs.vpn,
    DashboardSwitchKind.systemProxy => AppGlyphs.shuffle,
    DashboardSwitchKind.tun => AppGlyphs.tun,
    DashboardSwitchKind.tailscale => AppGlyphs.computer,
    DashboardSwitchKind.httpsDecryption => AppGlyphs.lockOpen,
    DashboardSwitchKind.httpCapture => AppGlyphs.exchanges,
    DashboardSwitchKind.trafficStatistics => AppGlyphs.dataUsage,
  };

  String label(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return switch (this) {
      DashboardSwitchKind.vpn => 'VPN',
      DashboardSwitchKind.systemProxy => appLocalizations.systemProxy,
      DashboardSwitchKind.tun => appLocalizations.tun,
      DashboardSwitchKind.tailscale => appLocalizations.tailscale,
      DashboardSwitchKind.httpsDecryption => appLocalizations.httpsDecryption,
      DashboardSwitchKind.httpCapture => appLocalizations.httpCapture,
      DashboardSwitchKind.trafficStatistics => appLocalizations.trafficUsage,
    };
  }

  SwitchState watch(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    SwitchState state(bool value, String Function() on) =>
        (value: value, status: value ? on() : appLocalizations.disabled);
    switch (this) {
      case DashboardSwitchKind.vpn:
        return state(
          ref.watch(vpnSettingProvider.select((s) => s.enable)),
          () => appLocalizations.enabled,
        );
      case DashboardSwitchKind.systemProxy:
        return state(
          ref.watch(networkSettingProvider.select((s) => s.systemProxy)),
          () => appLocalizations.portValue(
            ref.watch(patchClashConfigProvider.select((s) => s.mixedPort)),
          ),
        );
      case DashboardSwitchKind.tun:
        return state(
          ref.watch(patchClashConfigProvider.select((s) => s.tun.enable)),
          () => appLocalizations.enabled,
        );
      case DashboardSwitchKind.tailscale:
        final phase = ref.watch(tailnetPhaseProvider);
        return state(phase != TailnetPhase.off, () => phase.label);
      case DashboardSwitchKind.httpsDecryption:
        return state(
          ref.watch(patchClashConfigProvider.select((s) => s.mitm.enable)),
          () => watchNeedsCertificate(ref)
              ? appLocalizations.mitmCertificateUntrusted
              : appLocalizations.enabled,
        );
      case DashboardSwitchKind.httpCapture:
        final status = watchCaptureStatus(ref);
        return state(
          status != CaptureStatus.off,
          () => switch (status) {
            CaptureStatus.off => appLocalizations.disabled,
            CaptureStatus.notRunning => appLocalizations.captureNotReady,
            CaptureStatus.needsCertificate =>
              appLocalizations.mitmCertificateUntrusted,
            CaptureStatus.needsHost => appLocalizations.captureNoHost,
            CaptureStatus.recording => appLocalizations.captureRecording,
          },
        );
      case DashboardSwitchKind.trafficStatistics:
        return state(
          ref.watch(appSettingProvider.select((s) => s.trafficStatistics)),
          () => appLocalizations.enabled,
        );
    }
  }

  void change(WidgetRef ref, bool value) {
    switch (this) {
      case DashboardSwitchKind.vpn:
        ref
            .read(vpnSettingProvider.notifier)
            .update((state) => state.copyWith(enable: value));
      case DashboardSwitchKind.systemProxy:
        ref
            .read(networkSettingProvider.notifier)
            .update((state) => state.copyWith(systemProxy: value));
      case DashboardSwitchKind.tun:
        ref.read(systemActionProvider.notifier).setTun(value);
      case DashboardSwitchKind.tailscale:
        setTailscaleEnabled(ref, value);
      case DashboardSwitchKind.httpsDecryption:
        setMitmEnabled(ref, value);
      case DashboardSwitchKind.httpCapture:
        value
            ? turnOnHttpCapture(ref.context, ref)
            : turnOffHttpCapture(ref.context, ref);
      case DashboardSwitchKind.trafficStatistics:
        ref
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(trafficStatistics: value));
    }
  }
}
