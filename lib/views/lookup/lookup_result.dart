import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/connection/dns_query_detail.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'lookup_run.dart';

/// The answers of [run] in the order a connection goes through them.
List<Widget> lookupSections(BuildContext context, LookupRun run) {
  final appLocalizations = context.appLocalizations;
  return [
    ...switch (run.route) {
      AsyncData(:final value) => [
        const ListSectionGap(),
        _Conclusion(run: run, route: value),
        _buildRoute(context, value),
        if (value.unknown.isNotEmpty) _UnknownEntry(value.unknown),
      ],
      AsyncError(:final error) => [
        generateSection(
          title: appLocalizations.rule,
          items: [
            _Failure(
              title: appLocalizations.lookupRuleFailed,
              detail: userFacingErrorMessage(error, appLocalizations),
            ),
          ],
        ),
      ],
      _ when run.slow => [
        generateSection(
          title: appLocalizations.rule,
          items: const [_PendingRow()],
        ),
      ],
      _ => const [],
    },
    if (!run.target.isAddress)
      if (_dnsRows(appLocalizations, run) case final rows when rows.isNotEmpty)
        generateSection(title: 'DNS', items: rows),
  ];
}

List<Widget> _dnsRows(AppLocalizations appLocalizations, LookupRun run) =>
    switch (run.addresses) {
      AsyncData(value: []) => [
        DecorationListItem(title: Text(appLocalizations.lookupNoAddress)),
      ],
      AsyncData(:final value) => [
        for (final address in value)
          DecorationListItem(
            title: Text(
              address,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle().toTabular,
            ),
            onPressed: () => dialogs.copy(address),
          ),
      ],
      AsyncError(error: DnsCodeException(:final rcode)) => [
        _Failure(
          title: dnsFailureText(appLocalizations, rcode: rcode),
          detail: rcode,
        ),
      ],
      AsyncError(:final error) => [
        _Failure(
          title: dnsFailureText(
            appLocalizations,
            timedOut: error is CoreMethodException && error.kind == 'timeout',
          ),
          detail: userFacingErrorMessage(error, appLocalizations),
        ),
      ],
      _ => [if (run.slow) const _PendingRow()],
    };

Widget _buildRoute(BuildContext context, RuleMatch route) {
  final appLocalizations = context.appLocalizations;
  final rule = route.rule;
  final groups = route.chains.skip(1).toList().reversed;
  return generateSection(
    items: [
      switch (route.mode) {
        Mode.rule => DetailRow.stacked(
          title: appLocalizations.rule,
          value: rule?.text ?? appLocalizations.lookupNoRule,
        ),
        Mode.global => DetailRow.text(
          title: appLocalizations.outboundMode,
          value: appLocalizations.connectionRuleGlobal,
        ),
        Mode.direct => DetailRow.text(
          title: appLocalizations.outboundMode,
          value: appLocalizations.actionDirectMode,
        ),
      },
      if (rule?.index case final index?)
        DetailRow.text(
          title: appLocalizations.lookupRulePosition,
          value: appLocalizations.connectionRuleIndex(index + 1),
        ),
      if (route.ip case final ip?)
        DetailRow.stacked(title: appLocalizations.lookupJudgedBy, value: ip),
      if (groups.isNotEmpty)
        DecorationListItem(
          title: Text(appLocalizations.proxyGroup),
          subtitle: _GroupPath(groups.toList()),
        ),
    ],
  );
}

class _PendingRow extends StatelessWidget {
  const _PendingRow();

  @override
  Widget build(BuildContext context) => DecorationListItem(
    title: Text(context.appLocalizations.lookupPending),
    trailing: const RepaintBoundary(child: ActivityIndicator(size: 20)),
  );
}

class _Failure extends StatelessWidget {
  const _Failure({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => DetailRow.stacked(
    leading: GlyphIcon(AppGlyphs.error, color: context.colorScheme.error),
    title: title,
    value: detail,
    copyable: true,
  );
}

/// Groups from the outermost in, each whole however long its name is.
class _GroupPath extends StatelessWidget {
  const _GroupPath(this.names);

  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final steps = [
      for (final (index, name) in names.indexed)
        EmojiText(index == 0 ? name : '→ $name'),
    ];
    return names.length > 2
        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: steps)
        : Wrap(spacing: 4, children: steps);
  }
}

/// Where the connection goes, worded as a proxy card words its node.
class _Conclusion extends ConsumerWidget {
  const _Conclusion({required this.run, required this.route});

  final LookupRun run;
  final RuleMatch route;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final node = route.chains.firstOrNull ?? RuleTarget.DIRECT.value;
    final direct = node == RuleTarget.DIRECT.value;
    final rejected = RuleTarget.rejects(node);
    final (:type, :testUrl) = ref.watch(
      groupsProvider.select(
        (groups) => (
          type: groups
              .expand((group) => group.all)
              .where((proxy) => proxy.name == node)
              .firstOrNull
              ?.type,
          testUrl: groups
              .getGroup(route.chains.elementAtOrNull(1) ?? '')
              ?.testUrl,
        ),
      ),
    );
    final delay = direct || rejected
        ? null
        : ref.watch(delayProvider(proxyName: node, testUrl: testUrl));
    final detail = rejected
        ? node
        : direct
        ? null
        : type;
    final small = AppTextStyle.footnote.of(context);
    return Card(
      shape: AppShape.all(AppCorner.listGroup),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            EmojiText(
              direct
                  ? appLocalizations.direct
                  : rejected
                  ? appLocalizations.lookupRejected
                  : node,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.subheadline.of(context),
            ),
            if (detail != null || delay != null)
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Text(
                      detail ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small.copyWith(
                        color: context.colorScheme.onSurface.opacity80,
                      ),
                    ),
                  ),
                  if (delay != null)
                    Text(
                      delay > 0
                          ? '$delay ms'
                          : delayFailureText(delay, appLocalizations),
                      style: AppTextStyle.caption2
                          .of(context, emphasized: true)
                          .copyWith(
                            color: context.colorScheme.delayColor(delay),
                          ),
                    ),
                ],
              ),
            Text(
              '${run.target.host} · TCP\u00A0${run.target.port}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: small.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _needsText(AppLocalizations appLocalizations, Iterable<RuleNeed> needs) {
  final names = needs.toSet().map(
    (need) => switch (need) {
      RuleNeed.process => appLocalizations.lookupNeedProcess,
      RuleNeed.source => appLocalizations.lookupNeedSource,
      RuleNeed.inbound => appLocalizations.lookupNeedInbound,
      RuleNeed.http => appLocalizations.lookupNeedHttp,
      RuleNeed.script => appLocalizations.lookupNeedScript,
    },
  );
  return appLocalizations.lookupUnknownNeeds(
    names.join(appLocalizations.lookupNeedSeparator),
  );
}

class _UnknownEntry extends StatelessWidget {
  const _UnknownEntry(this.rules);

  final List<NamedRule> rules;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return generateSection(
      items: [
        DecorationListItem(
          contentPadding: ListItem.chevronPaddingOf(context),
          title: Text(appLocalizations.lookupUnknown(rules.length)),
          subtitle: Text(
            _needsText(appLocalizations, rules.expand((rule) => rule.needs)),
          ),
          trailing: const GlyphIcon(AppGlyphs.chevronForward),
          onPressed: () => showNestedSheet<void>(
            context,
            builder: (_) => _UnknownRulesSheet(rules),
          ),
        ),
      ],
    );
  }
}

class _UnknownRulesSheet extends StatefulWidget {
  const _UnknownRulesSheet(this.rules);

  final List<NamedRule> rules;

  @override
  State<_UnknownRulesSheet> createState() => _UnknownRulesSheetState();
}

class _UnknownRulesSheetState extends State<_UnknownRulesSheet> {
  late final ScrollController _controller;

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildRule(BuildContext context, NamedRule rule) {
    final appLocalizations = context.appLocalizations;
    return DecorationListItem(
      title: Text(rule.text, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: RecordLabelLine(
        underTitle: true,
        text: _needsText(appLocalizations, rule.needs),
        labels: [
          if (rule.index case final index?)
            RecordLabel(label: appLocalizations.connectionRuleIndex(index + 1)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return Scaffold(
      title: appLocalizations.lookupUnknownRules,
      body: Builder(
        builder: (context) => CustomScrollView(
          controller: _controller,
          slivers: [
            SliverSections(
              bottom: 16,
              slivers: [
                generateSliverSection(
                  footer: appLocalizations.lookupUnknownTip,
                  last: true,
                  items: widget.rules,
                  itemBuilder: (rule) => _buildRule(context, rule),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
