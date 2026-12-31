import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/tailnet.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/tailnet_hero.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'live_status.dart';
import 'live_status_card.dart';

final class _TailnetLiveStatus extends LiveStatus {
  const _TailnetLiveStatus(this.phase, {this.status});

  final TailnetPhase phase;
  final MeshStatus? status;

  @override
  String? pillNumber(int count) => null;

  String _title(AppLocalizations appLocalizations) => switch (phase) {
    TailnetPhase.needsLogin => appLocalizations.tailnetSignInTitle,
    TailnetPhase.needsApproval => appLocalizations.tailnetApprovalTitle,
    TailnetPhase.connected => appLocalizations.tailnetConnectedTitle,
    TailnetPhase.failed => appLocalizations.tailnetFailedTitle,
    TailnetPhase.off ||
    TailnetPhase.idle ||
    TailnetPhase.suspended ||
    TailnetPhase.connecting => appLocalizations.tailnetConnectingTitle,
  };

  @override
  LiveStatusPill pillOf(BuildContext context) {
    final colorScheme = context.colorScheme;
    return (
      fill: colorScheme.primary,
      content: colorScheme.onPrimary,
      label: _title(context.appLocalizations),
      glyph: const GlyphIcon(AppGlyphs.computer, fill: 0),
    );
  }

  @override
  Widget pillBadgeOf(BuildContext context) => TailnetBadge(
    phase: phase,
    ring: SurfaceLevel.page.colorOf(context.colorScheme),
  );

  String _body(AppLocalizations appLocalizations) {
    final status = this.status;
    return switch (phase) {
      TailnetPhase.needsLogin => switch (status?.loginError) {
        final error? when error.isNotEmpty => error,
        _ => appLocalizations.tailnetSignInDesc,
      },
      TailnetPhase.needsApproval => appLocalizations.tailnetApprovalDesc,
      TailnetPhase.connected => [
        if (status != null && status.name.isNotEmpty) status.name,
        if (status?.exitPeer case final exit?)
          appLocalizations.exitNodeNamed(status!.nameOf(exit)),
      ].join('\n'),
      TailnetPhase.failed => status?.error ?? '',
      TailnetPhase.off ||
      TailnetPhase.idle ||
      TailnetPhase.suspended ||
      TailnetPhase.connecting => '',
    };
  }

  void _openPage(BuildContext context) {
    Navigator.of(context).pop();
    openTailnet(context);
  }

  LiveStatusAction? _action(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    return switch (phase) {
      TailnetPhase.needsLogin => (
        label: switch (ref.watch(tailnetSignInProvider)) {
          MeshLoginBy.link => appLocalizations.tailnetSignInPending,
          MeshLoginBy.authKey => appLocalizations.connecting,
          null => appLocalizations.signIn,
        },
        onPressed: () =>
            unawaited(ref.read(tailnetSignInProvider.notifier).signIn()),
        background: colorScheme.warningFill,
        foreground: colorScheme.onWarningFill,
      ),
      TailnetPhase.connecting ||
      TailnetPhase.needsApproval ||
      TailnetPhase.connected => (
        label: appLocalizations.view,
        onPressed: () => _openPage(context),
        background: scope.neutral,
        foreground: colorScheme.onSurface,
      ),
      TailnetPhase.failed => (
        label: appLocalizations.view,
        onPressed: () => _openPage(context),
        background: colorScheme.errorFill,
        foreground: colorScheme.onErrorFill,
      ),
      TailnetPhase.off || TailnetPhase.idle || TailnetPhase.suspended => null,
    };
  }

  @override
  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    return (
      hero: Semantics(
        button: true,
        label: context.appLocalizations.tailnetViewStatus,
        child: PressSurface(
          shape: AppShape.all(liveStatusHeroCorner),
          fill: Colors.transparent,
          onPressed: () => _openPage(context),
          child: TailnetHero(phase: phase, status: status, ring: scope.neutral),
        ),
      ),
      title: _title(context.appLocalizations),
      body: _body(context.appLocalizations),
      action: _action(context, ref, scope),
      ask: null,
    );
  }
}

List<LiveStatus> watchTailnetStatuses(WidgetRef ref) {
  if (!ref.watch(tailnetLiveProvider)) return const [];
  final phase = ref.watch(tailnetPhaseProvider);
  if (phase == TailnetPhase.suspended) return const [];
  return [
    _TailnetLiveStatus(phase, status: ref.watch(tailnetStatusProvider).current),
  ];
}
