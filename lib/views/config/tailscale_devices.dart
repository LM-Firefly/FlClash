import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _pingTimeout = Duration(seconds: 5);

const _dotSize = 8.0;

DateTime _time(int millis) => DateTime.fromMillisecondsSinceEpoch(millis);

class TailnetDevicesView extends ConsumerWidget {
  const TailnetDevicesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final status = ref.watch(tailnetStatusProvider).value;
    final peers = [...?status?.peers]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final online = [
      for (final peer in peers)
        if (peer.online) peer,
    ];
    final offline = [
      for (final peer in peers)
        if (!peer.online) peer,
    ];
    Widget row(MeshPeer peer) => _PeerItem(
      peer: peer,
      isExit: peer.id == status?.exitNode,
      key: ValueKey(peer.id),
    );
    final margin = context.listInsets.page();
    return BaseScaffold(
      title: appLocalizations.meshDevices,
      body: peers.isEmpty
          ? NullStatus(
              illustration: NullStatusIllustration.connections,
              label: appLocalizations.nullTip(appLocalizations.meshDevices),
            )
          : CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: margin.copyWith(
                    top: context.sectionsTopPadding,
                    bottom: 16 + context.bottomInset,
                  ),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      generateSliverSection(
                        title: appLocalizations.onlineDevices(online.length),
                        items: online,
                        itemBuilder: row,
                      ),
                      generateSliverSection(
                        title: appLocalizations.offlineDevices(offline.length),
                        items: offline,
                        itemBuilder: row,
                        last: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _PeerItem extends StatelessWidget {
  const _PeerItem({required this.peer, required this.isExit, super.key});

  final MeshPeer peer;
  final bool isExit;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final address = peer.addrs.firstOrNull;
    return ListItem(
      leading: SizedBox.square(
        dimension: _dotSize,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: peer.online ? colorScheme.success : colorScheme.outline,
            shape: AppShape.circle,
          ),
        ),
      ),
      title: Text(peer.name),
      subtitle: address == null ? null : Text(address),
      trailing: isExit ? Text(context.appLocalizations.exitNode) : null,
      onTap: () => unawaited(
        showNestedSheet<void>(context, builder: (_) => _PeerSheet(peer: peer)),
      ),
    );
  }
}

class _PeerSheet extends ConsumerWidget {
  const _PeerSheet({required this.peer});

  final MeshPeer peer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final peer =
        ref
            .watch(tailnetStatusProvider)
            .value
            ?.peers
            .where((item) => item.id == this.peer.id)
            .firstOrNull ??
        this.peer;
    final dnsName = peer.dnsName.endsWith('.')
        ? peer.dnsName.substring(0, peer.dnsName.length - 1)
        : peer.dnsName;
    final address = peer.addrs.firstOrNull;
    return DetailSheet(
      title: peer.name,
      child: Builder(
        builder: (context) => ListView(
          padding: context.listInsets.page().copyWith(
            top: context.contentTopPadding,
            bottom: 16 + context.bottomInset,
          ),
          children: [
            generateSection(
              atTop: true,
              last: !peer.online || address == null,
              items: [
                for (final item in peer.addrs)
                  DetailRow.text(
                    title: appLocalizations.address,
                    value: item,
                    copyable: true,
                  ),
                if (dnsName.isNotEmpty)
                  DetailRow.stacked(
                    title: appLocalizations.domain,
                    value: dnsName,
                    copyable: true,
                  ),
                if (peer.os.isNotEmpty)
                  DetailRow.text(
                    title: appLocalizations.system,
                    value: peer.os,
                  ),
                if (peer.routes.isNotEmpty)
                  DetailRow.stacked(
                    title: appLocalizations.subnetRoutes,
                    value: peer.routes.join('\n'),
                    copyable: true,
                  ),
                if (!peer.online && peer.lastSeen > 0)
                  DetailRow.text(
                    title: appLocalizations.status,
                    value: appLocalizations.lastSeenAt(
                      _time(peer.lastSeen).show,
                    ),
                  ),
                if (peer.keyExpiry > 0)
                  DetailRow.text(
                    title: appLocalizations.keyExpiry,
                    value: _time(peer.keyExpiry).show,
                  ),
              ],
            ),
            if (peer.online && address != null)
              generateSection(last: true, items: [_PingItem(address)]),
          ],
        ),
      ),
    );
  }
}

class _PingItem extends ConsumerStatefulWidget {
  const _PingItem(this.address);

  final String address;

  @override
  ConsumerState<_PingItem> createState() => _PingItemState();
}

class _PingItemState extends ConsumerState<_PingItem> {
  var _pinging = false;
  MeshPingResult? _result;
  String? _error;

  Future<void> _ping() async {
    if (_pinging) {
      return;
    }
    setState(() => _pinging = true);
    MeshPingResult? result;
    String? error;
    try {
      result = await ref
          .read(coreHandlerProvider)
          .api
          .pingPeer(widget.address, timeout: _pingTimeout);
    } catch (e) {
      error = compactError(e);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _pinging = false;
      _result = result;
      _error = error;
    });
  }

  String? get _label {
    final result = _result;
    if (result == null) {
      return _error;
    }
    final appLocalizations = context.appLocalizations;
    final path = switch (result.path) {
      MeshPath.direct => appLocalizations.direct,
      MeshPath.relay => appLocalizations.pingRelayed(result.via),
      MeshPath.peer => appLocalizations.pingViaPeer(result.via),
    };
    return '$path ${result.latency.inMilliseconds} ms';
  }

  @override
  Widget build(BuildContext context) {
    final label = _label;
    return ListItem(
      title: Text(context.appLocalizations.ping),
      subtitle: label == null ? null : Text(label),
      trailing: _pinging
          ? const ActivityIndicator(size: 20)
          : const GlyphIcon(AppGlyphs.radar),
      onTap: () => unawaited(_ping()),
    );
  }
}
