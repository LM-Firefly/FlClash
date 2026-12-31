import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/host/ip_quality.dart';
import 'package:fl_clash/host/probes.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'current_outbound_exit.dart';
import 'status_metrics.dart';

/// The address the proxied traffic leaves by.
class ExitStatusContent extends ConsumerStatefulWidget {
  const ExitStatusContent({
    super.key,
    required this.header,
    required this.running,
  });

  final Widget header;
  final bool running;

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
    if (ip != null && ref.read(ipQualityProvider(ip)).failures != null) {
      ref.read(ipQualityProvider(ip).notifier).refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = ref.watch(
      outboundIpProbeProvider.select((exits) => exits[routedOutbound]),
    );
    final ipInfo = entry?.found;
    final state = entry?.state;
    final failed = state == ProbeState.failed && ipInfo == null;
    final awaitingExit = ipInfo == null && !failed;
    final check = ipInfo == null
        ? null
        : ref.watch(ipQualityProvider(ipInfo.ip));
    final quality = check?.quality;
    final qualityLoading = check != null && quality == null && check.isLoading;
    final countryCode = ipInfo?.countryCode ?? '';
    return _ExitColumn(
      header: widget.header,
      running: widget.running,
      info: ipInfo,
      flag: countryCode.isNotEmpty
          ? CountryFlag(countryCode)
          : awaitingExit
          ? const AwaitedFlag()
          : const UnknownFlag(),
      failed: failed,
      loading: awaitingExit || qualityLoading,
      checking: state == ProbeState.asking || qualityLoading,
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
  });

  final Widget header;
  final bool running;

  @override
  Widget build(BuildContext context) {
    return _ExitColumn(
      header: header,
      running: running,
      info: _previewExit,
      flag: const UnknownFlag(),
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
    required this.info,
    required this.flag,
    required this.failed,
    required this.loading,
    required this.checking,
    required this.quality,
    required this.onRefresh,
  });

  final Widget header;
  final bool running;
  final IpInfo? info;
  final ExitFlag flag;
  final bool failed;
  final bool loading;
  final bool checking;
  final IpQuality? quality;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final density = DashboardDensityScope.of(context);
    final metrics = statusMetricsOf(density);
    return StatusColumn(
      header: header,
      hero: OutboundExitRow(
        info: info,
        flag: flag,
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
      footer: _Cells(
        quality: quality,
        loading: loading,
        active: running,
        gap: metrics.cellGap,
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
    final organization = switch (quality) {
      IpQuality(organization: final name?) when name.isNotEmpty => name,
      IpQuality(asn: final asn?) => 'AS$asn',
      _ => null,
    };
    return Row(
      spacing: gap,
      children: [
        StatusCell(
          label: appLocalizations.runTime,
          value: active ? const _RunTimeValue() : const _Placeholder(),
        ),
        Flexible(
          child: StatusCell(
            label: appLocalizations.ipOrganization,
            value: Semantics(
              label: organization ?? (loading ? null : _Placeholder.text),
              excludeSemantics: true,
              child: FadeBox(
                alignment: AlignmentDirectional.centerStart,
                child: organization != null
                    ? _CellText(organization, key: ValueKey(organization))
                    : loading
                    ? SkeletonText(width: 96, style: _cellStyle(context))
                    : const _Placeholder(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

TextStyle _cellStyle(BuildContext context) =>
    StatusCell.valueStyle(context).toTabular;

class _CellText extends StatelessWidget {
  const _CellText(this.text, {super.key});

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

  static const text = '—';

  @override
  Widget build(BuildContext context) {
    return Text(text, maxLines: 1, style: _cellStyle(context));
  }
}

class _RunTimeValue extends LiveConsumerWidget {
  const _RunTimeValue();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runTime = ref.watch(runTimeProvider);
    return runTime == null
        ? const _Placeholder()
        : _CellText(getTimeText(runTime));
  }
}
