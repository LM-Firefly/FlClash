import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/app_update.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/percent_ring.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'card.dart';
import 'live_status.dart';
import 'live_status_card.dart';

String _progressText(AppUpdateStateDownloading download) {
  final received = download.received.traffic.show;
  return switch (download.total) {
    final total? when total > 0 => '$received / ${total.traffic.show}',
    _ => received,
  };
}

double? _progressOf(AppUpdateStateDownloading download) =>
    switch (download.total) {
      final total? when total > 0 => download.received / total,
      _ => null,
    };

String? _percentOf(AppUpdateStateDownloading download) =>
    switch (download.total) {
      final total? when total > 0 => '${download.received * 100 ~/ total}%',
      _ => null,
    };

String _readyTip(AppLocalizations appLocalizations) => system.isDesktop
    ? '${appLocalizations.updateReadyTip}\n${appLocalizations.updateRestartTip}'
    : appLocalizations.updateReadyTip;

final class UpdateStatus extends LiveStatus {
  const UpdateStatus(this.tag, [this.download]);

  final String tag;

  /// Null once it is ready.
  final AppUpdateStateDownloading? download;

  @override
  bool get confirms => download != null;

  @override
  String get pillSizer => '100%';

  @override
  String? pillNumber(int count) => switch (download) {
    null => '100%',
    final download => _percentOf(download),
  };

  @override
  LiveStatusPill pillOf(BuildContext context) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    return switch (download) {
      null => (
        fill: colorScheme.successFill,
        content: colorScheme.onSuccessFill,
        label: appLocalizations.updateReady,
        glyph: const GlyphIcon(AppGlyphs.checkCircle, fill: 1),
      ),
      final download => (
        fill: null,
        content: null,
        label: appLocalizations.downloadingUpdate,
        glyph: switch (_progressOf(download)) {
          null => liveStatusSpinner,
          final value => _PillProgressRing(value: value),
        },
      ),
    };
  }

  @override
  LiveStatusLanding landingOf(BuildContext context, Color neutral) =>
      switch (download) {
        null => LiveStatusLanding(context.colorScheme.successContainer),
        final download => LiveStatusLanding(
          context.colorScheme.primaryContainer,
          ring: switch (_progressOf(download)) {
            null => null,
            final value => (
              value: value,
              text: _percentOf(download)!,
              color: context.colorScheme.primary,
              style: _numberStyleOf(context),
              scaler: MediaQuery.textScalerOf(context),
            ),
          },
        ),
      };

  @override
  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    final action = ref.read(updateActionProvider.notifier);
    return switch (download) {
      final download? => (
        hero: _DownloadHero(download: download),
        title: appLocalizations.downloadingUpdate,
        body: _progressText(download),
        action: (
          label: appLocalizations.cancel,
          onPressed: scope.ask,
          background: scope.neutral,
          foreground: colorScheme.onSurface,
        ),
        ask: (
          title: appLocalizations.stopUpdateDownloadTip,
          body: appLocalizations.stopUpdateDownloadDesc,
          label: appLocalizations.stopDownload,
          run: action.cancelDownload,
        ),
      ),
      null => (
        hero: _ReadyHero(
          tag: tag,
          onDiscard: () => unawaited(action.discard()),
        ),
        title: appLocalizations.updateReady,
        body: _readyTip(appLocalizations),
        action: (
          label: appLocalizations.installUpdate,
          onPressed: () {
            Navigator.of(context).pop();
            unawaited(action.install());
          },
          background: colorScheme.successFill,
          foreground: colorScheme.onSuccessFill,
        ),
        ask: null,
      ),
    };
  }
}

List<LiveStatus> watchUpdateStatuses(WidgetRef ref) {
  return switch (ref.watch(appUpdateStateProvider)) {
    final AppUpdateStateDownloading download => [
      UpdateStatus(download.tag, download),
    ],
    AppUpdateStateReady(:final tag) => [UpdateStatus(tag)],
    AppUpdateStateIdle() || AppUpdateStateChecking() => const [],
  };
}

final liveStatusSpinner = Builder(
  builder: (context) => ActivityIndicator(color: IconTheme.of(context).color),
);

class _PillProgressRing extends StatelessWidget {
  const _PillProgressRing({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color ?? context.colorScheme.onPrimary;
    return CustomPaint(
      painter: _RingPainter(value: value, color: color),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.value, required this.color});

  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * 0.14;
    final rect = (Offset.zero & size).deflate(stroke / 2 + 1);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.3);
    canvas.drawOval(rect, paint);
    if (value > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * value.clamp(0, 1),
        false,
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.value != value || oldDelegate.color != color;
}

TextStyle _numberStyleOf(BuildContext context) => AppTextStyle.title1
    .of(context, emphasized: true)
    .copyWith(
      color: context.colorScheme.onPrimaryContainer,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

class _DownloadHero extends StatelessWidget {
  const _DownloadHero({required this.download});

  final AppUpdateStateDownloading download;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final value = _progressOf(download);
    final awaited = LiveStatusArrival.maybeOf(context)?.awaited ?? false;
    const tabular = [FontFeature.tabularFigures()];
    return Center(
      child: SizedBox.square(
        dimension: 132,
        child: CustomPaint(
          painter: PercentRingPainter(
            value: value ?? 0,
            on: colorScheme.primary.withValues(alpha: awaited ? 0 : 1),
            off: colorScheme.primary.withValues(alpha: awaited ? 0 : 0.22),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _percentOf(download) ?? download.received.traffic.show,
                  style: _numberStyleOf(
                    context,
                  ).copyWith(color: awaited ? const Color(0x00000000) : null),
                ),
                Text(
                  download.tag,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(
                        color: colorScheme.onPrimaryContainer,
                        fontFeatures: tabular,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReadyHero extends StatelessWidget {
  const _ReadyHero({required this.tag, required this.onDiscard});

  final String tag;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Stack(
      children: [
        LiveStatusBadgeHero(
          color: colorScheme.successFill,
          glyph: AppGlyphs.check,
          glyphColor: colorScheme.onSuccessFill,
          chips: [
            LiveStatusHeroChip(
              installedVersionName(globalState.packageInfo.version),
              color: colorScheme.onSurfaceVariant,
            ),
            GlyphIcon(
              AppGlyphs.chevronForward,
              size: 16,
              color: colorScheme.onSuccessContainer,
            ),
            LiveStatusHeroChip(
              tag.replaceFirst(RegExp('^v'), ''),
              color: colorScheme.success,
              emphasized: true,
            ),
          ],
        ),
        PositionedDirectional(
          top: 8,
          end: 8,
          child: DashboardIconButton(
            glyph: AppGlyphs.close,
            tooltip: context.appLocalizations.cancel,
            onPressed: onDiscard,
          ),
        ),
      ],
    );
  }
}
