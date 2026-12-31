import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'capture_control.dart';
import 'capture_hosts.dart';
import 'capture_stats.dart';
import 'http_capture.dart';

/// The overview where no pane stands beside the list.
class CaptureOverviewSheet extends ConsumerWidget {
  const CaptureOverviewSheet({
    super.key,
    required this.http,
    required this.filter,
    required this.onHostPicked,
  });

  final HttpSegmentController http;
  final ValueListenable<HostFilter> filter;
  final VoidCallback onHostPicked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    return Scaffold(
      title: l.captureOverview,
      iconActions: [
        if (!system.isIOS)
          IconButtonData(
            glyph: AppGlyphs.settings,
            tooltip: l.httpCaptureLimit,
            onPressed: null,
            menuItems: () => captureLimitItems(ref, l),
          ),
      ],
      body: CaptureOverview(
        http: http,
        filter: filter,
        density: DashboardDensity.mobile,
        onHostPicked: onHostPicked,
      ),
    );
  }
}

class CaptureOverview extends ConsumerWidget {
  const CaptureOverview({
    super.key,
    required this.http,
    required this.filter,
    this.density = DashboardDensity.compact,
    this.onHostPicked,
  });

  final HttpSegmentController http;
  final ValueListenable<HostFilter> filter;
  final DashboardDensity density;
  final VoidCallback? onHostPicked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!isPageActiveOf(context) || !ref.watch(appVisibleProvider)) {
      return const SizedBox.expand();
    }
    return DashboardDensityScope(
      density: density,
      scale: MediaQuery.textScalerOf(context).scale(14) / 14,
      child: ValueListenableBuilder(
        valueListenable: filter,
        builder: (_, filter, _) =>
            _Overview(http: http, filter: filter, onHostPicked: onHostPicked),
      ),
    );
  }
}

class _Overview extends ConsumerStatefulWidget {
  const _Overview({
    required this.http,
    required this.filter,
    required this.onHostPicked,
  });
  final HttpSegmentController http;
  final HostFilter filter;
  final VoidCallback? onHostPicked;

  @override
  ConsumerState<_Overview> createState() => _OverviewState();
}

class _OverviewState extends ConsumerState<_Overview>
    with
        RouteMotionHoldMixin,
        WidgetsBindingObserver,
        ActivePollingMixin<_Overview> {
  RecentConnections? _recent;
  CaptureQuality? _dns;

  late final _live = LiveContent(
    hold: updateWhenRouteSettled,
    rests: () => false,
    show: () => setState(() {}),
  );

  @override
  Duration get pollInterval => const Duration(seconds: 1);

  @override
  Future<void> poll(PollGuard isCurrent) => widget.http.poll();

  @override
  void dispose() {
    _live.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(requestsProvider, (_, _) {
      _recent = null;
      _live.changed();
    });
    ref.listen(dnsQueriesProvider, (_, _) {
      _dns = null;
      _live.changed();
    });
    ref.listen(requestCountProvider, (_, _) => _live.changed());
    final log = ref.read(requestsProvider);
    final recent = _recent ??= RecentConnections(log);
    final dns = _dns ??= dnsQuality(ref.read(dnsQueriesProvider));
    final count = ref.read(requestCountProvider);
    final dnsCount = ref.read(dnsQueryCountProvider);
    final connected = ref.watch(coreStatusProvider) == CoreStatus.connected;
    final enabled = ref.watch(
      patchClashConfigProvider.select((state) => state.mitm.capturesHttp),
    );
    final controller = widget.http;
    final feed = controller.feed;
    final scale = DashboardDensityScope.scaleOf(context);
    final mobile = !DashboardDensityScope.of(context).isDesktop;
    final available = connected || count > 0 || log.length > 0;
    final active = log.activeCount;
    final failures = log.failedCount;
    return ListenableBuilder(
      listenable: feed,
      builder: (context, _) => MemoBuilder(
        inputs: [
          feed.items,
          feed.capturing,
          enabled,
          recent,
          dns,
          count,
          dnsCount,
          available,
          connected,
          widget.filter,
          scale,
        ],
        builder: (context) {
          final captured = enabled && feed.capturing == true;
          final http = captured ? httpQuality(feed.items) : null;
          final summary = _Summary(
            control: const CaptureControl(),
            available: available,
            connected: connected,
            count: count,
            active: active,
            failures: failures,
            http: http,
            dns: dns,
            dnsCount: dnsCount,
            rewritten: controller.filters.countOf(HttpRequestStatus.rewritten),
          );
          final routing = _Routing(recent, http, dns, available);
          const gap = 12.0;
          if (mobile) {
            return CaptureHosts(
              filter: widget.filter,
              recent: recent,
              onPicked: widget.onHostPicked,
              top: Padding(
                padding: const EdgeInsets.only(bottom: gap),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: gap,
                  children: [
                    summary,
                    SizedBox(
                      height: 36 + 146 * scale,
                      child: const _Throughput(),
                    ),
                    SizedBox(height: 36 + 174 * scale, child: routing),
                  ],
                ),
              ),
            );
          }
          final summaryHeight =
              dashboardCardPadding(DashboardDensity.compact).vertical +
              gap +
              CaptureControl.desktopHeightAt(scale) +
              _Summary.metricsHeight * scale;
          final qualityHeight = 32 + 166 * scale;
          final topHeight = summaryHeight + qualityHeight + 2 * gap;
          return CaptureHosts(
            filter: widget.filter,
            recent: recent,
            topHeight: topHeight,
            top: SizedBox(
              height: topHeight,
              child: Column(
                spacing: gap,
                children: [
                  SizedBox(height: summaryHeight, child: summary),
                  SizedBox(
                    height: qualityHeight,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: gap,
                      children: [
                        const Expanded(child: _Throughput()),
                        Expanded(child: routing),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.control,
    required this.active,
    required this.failures,
    required this.available,
    required this.connected,
    required this.count,
    required this.http,
    required this.dns,
    required this.dnsCount,
    required this.rewritten,
  });

  /// The height of a row of metrics at a text scale of 1.
  static const metricsHeight = 90.0;

  final Widget control;
  final int active, failures, count, dnsCount, rewritten;
  final bool available, connected;
  final CaptureQuality? http;
  final CaptureQuality dns;
  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final http = this.http;
    final captured = http != null;
    final metrics = [
      _Metric(
        l.captureLive,
        available ? dashboardCount(active) : '—',
        l.trafficTotal(available ? dashboardCount(count) : '—'),
      ),
      _Metric(
        l.httpRequests,
        http == null ? '—' : dashboardCount(http.count),
        '${l.httpRewritten} ${captured ? dashboardCount(rewritten) : '—'}',
      ),
      _Metric(
        l.dnsQueries,
        connected || dnsCount > 0 ? dashboardCount(dnsCount) : '—',
        '${l.cache} ${_percent(dns.fraction)}',
      ),
      _Metric(
        l.captureFailures,
        available ? dashboardCount(failures) : '—',
        l.captureRetained,
        error: failures > 0,
      ),
    ];
    final desktop = DashboardDensityScope.of(context).isDesktop;
    final rows = desktop
        ? [metrics]
        : [metrics.sublist(0, 2), metrics.sublist(2)];
    return DashboardCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          control,
          Column(
            spacing: 8,
            children: [
              for (final row in rows)
                SizedBox(
                  height:
                      metricsHeight * DashboardDensityScope.scaleOf(context),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: desktop ? 10 : 8,
                    children: row,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

String _percent(double? fraction) =>
    fraction == null ? '—' : '${(fraction * 100).toStringAsFixed(1)}%';

class _Metric extends StatelessWidget {
  const _Metric(
    this.label,
    this.value,
    this.detail, {
    this.error = false,
    this.small = false,
    this.tooltip,
  });

  final String label;
  final String value;
  final String detail;
  final bool error;
  final bool small;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final style = DashboardText.label(context);
    final mobile = !DashboardDensityScope.of(context).isDesktop;
    return Expanded(
      child: DashboardBlock(
        radius: mobile
            ? DashboardCorner.mobileBlock
            : small
            ? AppCorner.md
            : DashboardCorner.block,
        padding: EdgeInsets.symmetric(
          horizontal: mobile
              ? 14
              : small
              ? 10
              : 12,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Tooltip(
              message: tooltip ?? '',
              child: DashboardFitText(label, style: style),
            ),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: DashboardText.figure(
                    context,
                    small ? AppTextStyle.title3 : AppTextStyle.title1,
                    color: error ? context.colorScheme.error : null,
                  ),
                ),
              ),
            ),
            DashboardFitText(detail, style: style),
          ],
        ),
      ),
    );
  }
}

class _Throughput extends LiveConsumerWidget {
  const _Throughput();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final samples = ref.watch(trafficsProvider);
    final total = ref.watch(totalTrafficProvider.select((t) => t.down));
    final list = samples.list;
    final latest = list.lastOrNull;
    final peak = list.fold<num>(0, (peak, t) => math.max(peak, t.down));
    final scale = list
        .fold<num>(math.max(8192, peak), (max, t) => math.max(max, t.up))
        .toDouble();
    final l = context.appLocalizations;
    final style = DashboardText.label(context);
    final colors = DashboardColors.of(context);
    final speed = latest?.down.traffic;
    return DashboardCard(
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (latest != null)
            Positioned(
              left: -3,
              right: -3,
              bottom: -3,
              height: 72 * DashboardDensityScope.scaleOf(context),
              child: Stack(
                children: [
                  for (final down in [true, false])
                    LineChart(
                      values: [
                        for (final t in list) (down ? t.down : t.up).toDouble(),
                      ],
                      revision: samples.revision,
                      capacity: samples.maxLength,
                      minScale: scale,
                      color: down
                          ? context.colorScheme.primary
                          : colors.series2,
                    ),
                ],
              ),
            ),
          Padding(
            padding: dashboardCardPadding(DashboardDensityScope.of(context)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                DashboardCardHeader(
                  glyph: AppGlyphs.arrowDown,
                  title: l.captureThroughput,
                  scalesDown: true,
                  trailing: [
                    if (latest != null)
                      Text(
                        l.trafficPeak('${dashboardTraffic(peak)}/s'),
                        style: style,
                      ),
                  ],
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(
                      text: speed?.value ?? '—',
                      style: DashboardText.figure(
                        context,
                        AppTextStyle.largeTitle,
                      ),
                      children: [
                        if (speed != null)
                          TextSpan(
                            text: ' ${speed.unit}/s',
                            style: DashboardText.unit(context),
                          ),
                      ],
                    ),
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    spacing: 5,
                    children: [
                      GlyphIcon(
                        AppGlyphs.arrowDown,
                        size: 13,
                        color: context.colorScheme.primary,
                      ),
                      Text(
                        l.trafficTotal(
                          latest == null ? '—' : dashboardTraffic(total),
                        ),
                        style: style,
                      ),
                      const SizedBox(width: 4),
                      GlyphIcon(
                        AppGlyphs.arrowUp,
                        size: 13,
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                      Text(
                        latest == null
                            ? '—'
                            : '${dashboardTraffic(latest.up)}/s',
                        style: style,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Routing extends StatelessWidget {
  const _Routing(this.recent, this.http, this.dns, this.available);
  final bool available;

  final RecentConnections recent;
  final CaptureQuality? http;
  final CaptureQuality dns;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final colors = DashboardColors.of(context);
    final style = DashboardText.label(context);
    final groups = [
      (l.other, recent.other, context.colorScheme.primary),
      (l.direct, recent.direct, colors.series2),
      (l.captureBlocked, recent.blocked, colors.thumb),
    ];
    String mean(int? ms) => ms == null ? '—' : httpMillisText(ms);
    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: [
          DashboardCardHeader(
            glyph: AppGlyphs.connections,
            title: l.captureQuality,
            scalesDown: true,
            trailing: [
              Text(
                available ? l.captureRecent(recent.count) : l.noData,
                style: style,
              ),
            ],
          ),
          SizedBox(
            height: 9,
            child: Row(
              spacing: 3,
              children: [
                for (final (_, count, color) in groups)
                  if (count > 0)
                    Expanded(
                      flex: count,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: color,
                          shape: AppShape.full,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
              ],
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              spacing: 14,
              children: [
                for (final (label, count, color) in groups)
                  Row(
                    spacing: 4,
                    children: [
                      DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: AppShape.circle,
                          color: color,
                        ),
                        child: const SizedBox.square(dimension: 7),
                      ),
                      Text(
                        available ? '$label $count' : '$label —',
                        style: style,
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                _Metric(
                  l.captureHttpMean,
                  mean(http?.meanMs),
                  '${l.captureSuccessRate} ${_percent(http?.fraction)}',
                  small: true,
                  tooltip: http == null
                      ? null
                      : l.captureSamples(math.min(captureWindow, http!.count)),
                ),
                _Metric(
                  l.captureDnsMean,
                  mean(dns.meanMs),
                  '${l.captureHitRate} ${_percent(dns.fraction)}',
                  small: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
