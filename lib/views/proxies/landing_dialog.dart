import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'landing_path.dart';

/// Opens the path that starts at a group or, where [isGroup] is off, ends at
/// a proxy. [testUrl] is what the card it opens from tests with.
void showLandingDialog(String name, {required bool isGroup, String? testUrl}) =>
    unawaited(
      dialogs.showCommonDialog<void>(
        keepsOpen: false,
        child: LandingDialog(name, isGroup: isGroup, testUrl: testUrl),
      ),
    );

class LandingDialog extends ConsumerWidget {
  const LandingDialog(
    this.name, {
    super.key,
    required this.isGroup,
    this.testUrl,
  });

  final String name;
  final bool isGroup;
  final String? testUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final (:hops, :picks, :status, :canTest, :withoutUdp, cutAt: _) = ref.watch(
      proxyPathProvider(name, isGroup: isGroup),
    );
    final groupUrl = ref.watch(
      groupsProvider.select((groups) => groups.getGroup(name)?.testUrl),
    );
    final testUrl = ref
        .watch(realSelectedProxyStateProvider(name))
        .testUrl
        .takeFirstValid([this.testUrl, groupUrl]);
    int? delayOf(PathHop hop, Map<String, String> picks) {
      final tests = hop.tests;
      if (tests == null) return null;
      final delay = ref.watch(
        delayProvider(proxyName: tests, testUrl: testUrl),
      );
      if (picks.isEmpty) return delay;
      final tested = ref.watch(
        delayPicksProvider(proxyName: tests, testUrl: testUrl),
      );
      return picks.entries.every((it) => tested?[it.key] == it.value)
          ? delay
          : null;
    }

    final delays = [
      for (final (index, hop) in hops.indexed) delayOf(hop, picks[index]),
    ];
    final pending = [
      for (final hop in hops)
        if (hop.tests case final tests?)
          ref.watch(
                delayTestPhaseProvider(proxyName: tests, testUrl: testUrl),
              ) !=
              null
        else
          false,
    ];
    final isRunning = ref.watch(isStartProvider);
    final isGlobal = ref.watch(
      patchClashConfigProvider.select((state) => state.mode == Mode.global),
    );
    final note = [
      if (status == PathStatus.cut) l.landingRefused,
      if (status == PathStatus.unread) l.readFailed,
      if (!isRunning) l.notRunning,
      if (isGroup && isGlobal) l.landingGlobalMode,
      for (final name in withoutUdp) l.landingNoUdp(name),
    ].firstOrNull;
    return AlertDialog(
      title: name,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.close),
        ),
        TextButton(
          onPressed: !isRunning || !canTest || pending.contains(true)
              ? null
              : () => unawaited(
                  ref.read(proxiesActionProvider.notifier).delayTest([
                    for (final hop in hops)
                      Proxy(name: hop.tests!, type: hop.type),
                  ], testUrl),
                ),
          child: Text(l.landingTest),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LandingPath(
            hops: hops,
            delays: delays,
            pending: pending,
            isRunning: isRunning,
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(
                left: LandingPath.textStart,
                top: 4,
              ),
              child: Text(
                note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.listCaptionStyle,
              ),
            ),
        ],
      ),
    );
  }
}
