import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/connection/mitm_texts.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/usage.dart';
import 'package:fl_clash/providers/usage.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/usage/usage_summary.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _topTools = 10;

typedef _Sum = ({String name, int calls, int failures});

int _callsOf(Iterable<_Sum> sums) =>
    sums.fold(0, (calls, sum) => calls + sum.calls);

int _failuresOf(Iterable<_Sum> sums) =>
    sums.fold(0, (failures, sum) => failures + sum.failures);

/// One for each name, the most used first.
List<_Sum> _ranked(Iterable<_Sum> rows) {
  final sums = <String, _Sum>{};
  for (final row in rows) {
    sums.update(
      row.name,
      (sum) => (
        name: row.name,
        calls: sum.calls + row.calls,
        failures: sum.failures + row.failures,
      ),
      ifAbsent: () => row,
    );
  }
  return sums.values.toList()..sort((a, b) => b.calls.compareTo(a.calls));
}

_Sum _byClient(McpCaller row) =>
    (name: row.client, calls: row.calls, failures: row.failures);

_Sum _byTool(McpCaller row) =>
    (name: row.tool, calls: row.calls, failures: row.failures);

int _failuresIn(McpHour row) => row.ended == McpEnded.well ? 0 : row.calls;

_Sum _byToolToday(McpHour row) =>
    (name: row.tool, calls: row.calls, failures: _failuresIn(row));

List<String> _addressesOf(McpCalls calls, String client) => {
  for (final row in calls.callers)
    if (row.client == client && row.ip.isNotEmpty) row.ip,
}.toList();

Widget _value(BuildContext context, String text, {Color? color}) =>
    Text(text, style: context.listValueStyle.toTabular.copyWith(color: color));

Widget _opened(BuildContext context, String text, {Color? color}) => Row(
  mainAxisSize: MainAxisSize.min,
  spacing: 8,
  children: [
    _value(context, text, color: color),
    const GlyphIcon(AppGlyphs.chevronForward),
  ],
);

Widget _plain(BuildContext context, String title, String value) =>
    DecorationListItem(
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: _value(context, value),
    );

Widget _toolRow(BuildContext context, _Sum tool) => DecorationListItem(
  title: Text(tool.name, maxLines: 1, overflow: TextOverflow.ellipsis),
  subtitle: tool.failures == 0
      ? null
      : Text(
          context.appLocalizations.mcpFailed(tool.failures),
          style: TextStyle(color: context.colorScheme.error),
        ),
  trailing: _value(context, dashboardCount(tool.calls)),
);

void _open(BuildContext context, Widget page) =>
    showNestedSheet<void>(context, builder: (_) => page);

class McpCallsEntry extends ConsumerWidget {
  const McpCallsEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final callers = ref.watch(
      mcpCallsProvider.select((calls) => calls.value?.callers),
    );
    return ListItem(
      title: Text(context.appLocalizations.mcpCalls),
      trailing: _opened(
        context,
        callers == null ? '' : dashboardCount(_callsOf(callers.map(_byClient))),
      ),
      onTap: () {
        // The host tells of a call only once it is stored.
        ref.invalidate(mcpCallsProvider);
        _open(context, const McpCallsView());
      },
    );
  }
}

class _Page extends ConsumerWidget {
  const _Page({this.title, required this.children});

  final String? title;
  final List<Widget> Function(BuildContext context, McpCalls calls) children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final state = ref.watch(mcpCallsProvider);
    final calls = state.value;
    return Scaffold(
      title: title,
      titleWidget: title != null
          ? null
          : Semantics(label: l.mcpCalls, child: const SizedBox.shrink()),
      isLoading: state.isUnread,
      body: calls == null
          ? state.failureStatus(context) ?? const SizedBox.expand()
          : Builder(
              builder: (context) => ListView(
                padding: context.listInsets.page(
                  top: context.contentTopPadding,
                  bottom: 20 + context.bottomInset,
                ),
                children: children(context, calls),
              ),
            ),
    );
  }
}

class McpCallsView extends StatelessWidget {
  const McpCallsView({super.key});

  @override
  Widget build(BuildContext context) => _Page(children: _children);

  List<Widget> _children(BuildContext context, McpCalls calls) {
    final l = context.appLocalizations;
    final refused = calls.strangers.fold(0, (sum, row) => sum + row.calls);
    final wrongToken = [
      if (refused > 0)
        DecorationListItem(
          title: Text(l.mcpWrongToken),
          trailing: _opened(
            context,
            dashboardCount(refused),
            color: context.colorScheme.error,
          ),
          onPressed: () => _open(context, const _StrangersView()),
        ),
    ];
    final clients = _ranked(calls.callers.map(_byClient));
    final tools = _ranked(calls.callers.map(_byTool)).take(_topTools);
    return [
      _Total(sums: clients),
      const SizedBox(height: 24),
      generateGroup([_todayRow(context, calls), ...wrongToken]),
      if (clients.isNotEmpty) ...[
        ListHeader(title: l.mcpClients),
        generateGroup([
          for (final client in clients) _clientRow(context, calls, client),
        ]),
        ListHeader(title: l.mcpTopTools),
        generateGroup([
          for (final tool in tools)
            _plain(context, tool.name, dashboardCount(tool.calls)),
        ]),
      ],
    ];
  }

  Widget _todayRow(BuildContext context, McpCalls calls) {
    final l = context.appLocalizations;
    final sums = calls.today.map(_byToolToday);
    final count = dashboardCount(_callsOf(sums));
    final failures = _failuresOf(sums);
    if (calls.today.isEmpty) {
      return _plain(context, l.usageToday, l.mcpNoCallsToday);
    }
    return DecorationListItem(
      title: Text(l.usageToday),
      trailing: _opened(
        context,
        failures == 0
            ? l.mcpCallsToday(count)
            : l.mcpCallsTodayFailed(count, failures),
      ),
      onPressed: () => _open(context, const _TodayView()),
    );
  }

  Widget _clientRow(BuildContext context, McpCalls calls, _Sum client) {
    final l = context.appLocalizations;
    final name = client.name;
    final addresses = _addressesOf(calls, name);
    return DecorationListItem(
      title: Text(
        name.isEmpty ? l.unknown : name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: switch (addresses) {
        [] => null,
        [final address] => Text(
          address,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        _ => Text(l.mcpAddresses(addresses.length)),
      },
      trailing: _opened(context, dashboardCount(client.calls)),
      onPressed: () => _open(context, _ClientView(client: name)),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.sums});

  final List<_Sum> sums;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final calls = _callsOf(sums);
    // Rounded down, so that a failure never reads as 100%.
    final percent = calls == 0
        ? null
        : (calls - _failuresOf(sums)) * 100 ~/ calls;
    return Column(
      children: [
        Text(
          dashboardCount(calls),
          style: AppTextStyle.display
              .of(context, emphasized: true)
              .toJetBrainsMono,
        ),
        Text(
          l.mcpCallsTotal,
          style: AppTextStyle.subheadline
              .of(context)
              .copyWith(color: context.colorScheme.onSurfaceVariant),
        ),
        if (percent != null) ...[
          const SizedBox(height: 10),
          RecordLabel(
            label: l.mcpSucceeded(percent),
            tone: percent < 90 ? RecordTone.warning : RecordTone.success,
          ),
        ],
      ],
    );
  }
}

class _TodayView extends StatelessWidget {
  const _TodayView();

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return _Page(
      title: l.usageToday,
      children: (context, calls) {
        final today = calls.today;
        final millis = today.fold(0, (sum, row) => sum + row.millis);
        final count = _callsOf(today.map(_byToolToday));
        final longest = today.fold(
          0,
          (most, row) => math.max(most, row.longest),
        );
        final reasons = _ranked([
          for (final row in today)
            if (row.ended != McpEnded.well)
              (name: _reason(l, row.ended), calls: row.calls, failures: 0),
        ]);
        return [
          _Hours(today: today),
          const SizedBox(height: 12),
          generateGroup([
            _plain(
              context,
              l.mcpAverageTime,
              httpMillisText(millis ~/ math.max(1, count)),
            ),
            _plain(context, l.mcpLongestTime, httpMillisText(longest)),
          ]),
          if (reasons.isNotEmpty) ...[
            ListHeader(title: l.mcpFailures),
            generateGroup([
              for (final reason in reasons)
                _plain(context, reason.name, dashboardCount(reason.calls)),
            ]),
          ],
          ListHeader(title: l.mcpTools),
          generateGroup([
            for (final tool in _ranked(today.map(_byToolToday)))
              _toolRow(context, tool),
          ]),
        ];
      },
    );
  }

  String _reason(AppLocalizations l, McpEnded ended) => switch (ended) {
    McpEnded.off => l.mcpNotTrusted,
    McpEnded.arguments => l.mcpWrongArguments,
    McpEnded.refused => l.mcpNotAccepted,
    McpEnded.stale => l.mcpChangedMeanwhile,
    McpEnded.late => l.timeout,
    McpEnded.well || McpEnded.other => l.other,
  };
}

class _Hours extends StatelessWidget {
  const _Hours({required this.today});

  static const _height = 88.0;

  final List<McpHour> today;

  @override
  Widget build(BuildContext context) {
    final sums = List.filled(24, const UsageSum());
    for (final row in today) {
      final failures = _failuresIn(row);
      sums[row.hour] += UsageSum(
        proxyDown: row.calls - failures,
        directDown: failures,
      );
    }
    final peak = sums.fold(1, (most, sum) => math.max(most, sum.total));
    final label = AppTextStyle.caption2
        .of(context)
        .copyWith(color: context.colorScheme.onSurfaceVariant);
    return UsageCard(
      padding: LargeCardInsets.narrow,
      child: Column(
        spacing: 6,
        children: [
          SizedBox(
            height: _height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 3,
              children: [
                for (final sum in sums)
                  Expanded(
                    child: UsageBar(
                      sum: sum,
                      peak: peak,
                      height: _height,
                      maxWidth: 28,
                      proxy: context.colorScheme.primary,
                      direct: context.colorScheme.errorFill,
                      emptyHeight: 3,
                    ),
                  ),
              ],
            ),
          ),
          Row(
            children: [
              for (var hour = 0; hour < 24; hour += 6)
                Expanded(child: Text('$hour', style: label)),
            ],
          ),
        ],
      ),
    );
  }
}

class _ClientView extends StatelessWidget {
  const _ClientView({required this.client});

  final String client;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return _Page(
      title: l.mcpClient,
      children: (context, calls) => [
        DetailHeader(
          title: client.isEmpty ? l.unknown : client,
          subtitle: Text(_addressesOf(calls, client).join('\n'), maxLines: 20),
        ),
        const SizedBox(height: 16),
        generateGroup([
          for (final tool in _ranked(
            calls.callers.where((row) => row.client == client).map(_byTool),
          ))
            _toolRow(context, tool),
        ]),
      ],
    );
  }
}

class _StrangersView extends StatelessWidget {
  const _StrangersView();

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return _Page(
      title: l.mcpWrongToken,
      children: (context, calls) => [
        generateGroup([
          for (final row in calls.strangers)
            _plain(
              context,
              row.ip.isEmpty ? l.other : row.ip,
              dashboardCount(row.calls),
            ),
        ]),
        ListFooter(text: l.mcpWrongTokenNote),
      ],
    );
  }
}
