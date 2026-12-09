import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/ip_quality/labels.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'current_outbound_exit.dart';
import 'status_metrics.dart';

const _builtinOutbounds = {'DIRECT', 'REJECT', 'REJECT-DROP', 'PASS'};

bool isBuiltinOutbound(String name) => _builtinOutbounds.contains(name);

/// The address the proxied traffic leaves by.
class ExitStatusContent extends ConsumerStatefulWidget {
  const ExitStatusContent({
    super.key,
    required this.header,
    required this.running,
    required this.suspended,
  });

  final Widget header;
  final bool running;
  final bool suspended;

  @override
  ConsumerState<ExitStatusContent> createState() => _ExitStatusContentState();
}

class _ExitStatusContentState extends ConsumerState<ExitStatusContent> {
  late final OutboundIpProbe _probe;

  @override
  void initState() {
    super.initState();
    _probe = ref.read(outboundIpProbeProvider.notifier)..watch(routedOutbound);
  }

  @override
  void dispose() {
    _probe.unwatch(routedOutbound);
    super.dispose();
  }

  void _refresh(String? ip) {
    _probe.refresh(const [routedOutbound]);
    if (ip != null && ref.read(ipQualityProvider(ip)).hasError) {
      ref.invalidate(ipQualityProvider(ip));
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = ref.watch(
      outboundIpProbeProvider.select((state) => state.entryOf(routedOutbound)),
    );
    final ipInfo = entry.value;
    final phase = entry.phase;
    final failed = phase == ProbePhase.failed && ipInfo == null;
    final qualityState = ipInfo == null
        ? null
        : ref.watch(ipQualityProvider(ipInfo.ip));
    final quality = qualityState?.value;
    final qualityLoading =
        qualityState != null && quality == null && qualityState.isLoading;
    return _ExitColumn(
      header: widget.header,
      running: widget.running,
      suspended: widget.suspended,
      info: ipInfo,
      failed: failed,
      loading: ipInfo == null ? !failed : qualityLoading,
      checking: phase == ProbePhase.probing || qualityLoading,
      quality: quality,
      onRefresh: () => _refresh(ipInfo?.ip),
    );
  }
}

// An address reserved for documentation, so it is nobody's.
const _previewExit = IpInfo(ip: '203.0.113.1', countryCode: '');

/// [ExitStatusContent] with an example address, for a preview that must look
/// nothing up.
class ExitStatusPreview extends StatelessWidget {
  const ExitStatusPreview({
    super.key,
    required this.header,
    required this.running,
    required this.suspended,
  });

  final Widget header;
  final bool running;
  final bool suspended;

  @override
  Widget build(BuildContext context) {
    return _ExitColumn(
      header: header,
      running: running,
      suspended: suspended,
      info: _previewExit,
      failed: false,
      loading: false,
      checking: false,
      quality: null,
      onRefresh: () {},
    );
  }
}

class _ExitColumn extends StatelessWidget {
  const _ExitColumn({
    required this.header,
    required this.running,
    required this.suspended,
    required this.info,
    required this.failed,
    required this.loading,
    required this.checking,
    required this.quality,
    required this.onRefresh,
  });

  final Widget header;
  final bool running;
  final bool suspended;
  final IpInfo? info;
  final bool failed;
  final bool loading;
  final bool checking;
  final IpQuality? quality;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final density = DashboardDensityScope.of(context);
    final metrics = statusMetricsOf(density);
    return Padding(
      padding: metrics.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          SizedBox(height: metrics.heroTop),
          OutboundExitRow(
            info: info,
            failed: failed,
            loading: loading,
            checking: checking,
            onRefresh: onRefresh,
            quality: quality,
            active: running,
            badgeSize: metrics.badgeSize,
            ipStyle: metrics.ip,
            large: !density.isDesktop,
          ),
          if (density.isDesktop) const Spacer() else const SizedBox(height: 16),
          _Cells(
            quality: quality,
            loading: loading,
            active: running && !suspended,
            gap: metrics.cellGap,
          ),
        ],
      ),
    );
  }
}

class _Cells extends StatelessWidget {
  const _Cells({
    required this.quality,
    required this.loading,
    required this.active,
    required this.gap,
  });

  final IpQuality? quality;
  final bool loading;
  final bool active;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return Row(
      spacing: gap,
      children: [
        _Cell(
          label: appLocalizations.runTime,
          value: active ? const _RunTimeValue() : const _Placeholder(),
        ),
        Flexible(
          child: _Cell(
            label: appLocalizations.ipScore,
            value: switch ((quality?.score, quality?.level)) {
              (final score?, final level?) => _ScoreValue(
                score: score,
                level: level,
              ),
              _ when loading => SkeletonText(
                width: 72,
                style: _cellStyle(context),
              ),
              _ => const _Placeholder(),
            },
          ),
        ),
      ],
    );
  }
}

class _ScoreValue extends StatelessWidget {
  const _ScoreValue({required this.score, required this.level});

  final int score;
  final IpQualityLevel level;

  @override
  Widget build(BuildContext context) {
    final fill = level.fill(context);
    final lit = IpQualityLevel.values.length - level.index;
    return Semantics(
      label: '$score ${level.label(context)}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Text('$score', maxLines: 1, style: _cellStyle(context)),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 3,
            children: [
              for (var bar = 0; bar < IpQualityLevel.values.length; bar++)
                SizedBox(
                  width: 14,
                  height: 6,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: bar < lit ? fill : fill.withValues(alpha: 0.22),
                      shape: AppShape.full,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.label, required this.value});

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DashboardText.label(context),
        ),
        const SizedBox(height: 2),
        value,
      ],
    );
  }
}

TextStyle _cellStyle(BuildContext context) =>
    AppTextStyle.subheadline.of(context, emphasized: true).toTabular;

class _CellText extends StatelessWidget {
  const _CellText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _cellStyle(context),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) {
    return Text('—', maxLines: 1, style: _cellStyle(context));
  }
}

class _RunTimeValue extends ConsumerWidget {
  const _RunTimeValue();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _CellText(getTimeText(ref.watch(runTimeProvider)));
  }
}
