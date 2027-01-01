import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'mitm_hosts.dart';
import 'mitm_module_actions.dart';
import 'mitm_module_lines.dart';

/// The lists of the rules section in the order it shows them; scripts have a
/// section of their own.
const _ruleLists = {
  MitmList.hostname: AppGlyphs.lockOpen,
  MitmList.skipVerifyHostname: AppGlyphs.certificate,
  MitmList.clientSourceAddress: AppGlyphs.devices,
  MitmList.urlRewrite: AppGlyphs.swap,
  MitmList.headerRewrite: AppGlyphs.sliders,
  MitmList.bodyRewrite: AppGlyphs.compose,
  MitmList.mapLocal: AppGlyphs.resourceBox,
  MitmList.requestBodyMock: AppGlyphs.upload,
};

const _maxScripts = 4;
const _shownScripts = 3;

class MitmCountTrailing extends StatelessWidget {
  const MitmCountTrailing(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        context.appLocalizations.itemsCount(count),
        style: context.listValueStyle,
      ),
      const GlyphIcon(AppGlyphs.chevronForward),
    ],
  );
}

class _ListRow extends StatelessWidget {
  const _ListRow({
    required this.glyph,
    required this.title,
    required this.count,
    required this.builder,
    this.invalid = 0,
  });

  final Glyph glyph;
  final String title;
  final int count;
  final int invalid;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => ListItem.open(
    leading: GlyphIcon(glyph),
    title: Text(title),
    subtitle: invalid == 0
        ? null
        : Text(
            context.appLocalizations.invalidCount(invalid),
            style: TextStyle(color: context.colorScheme.error),
          ),
    trailing: MitmCountTrailing(count),
    builder: builder,
  );
}

List<MitmShownLine> _shownLines(List<MitmModuleLine> lines) => [
  for (final line in lines)
    (text: line.text, issue: line.issue, view: line.view, rule: null),
];

extension MitmModuleSectionsExt on MitmModuleDetails {
  List<MitmModuleLine> linesOf(MitmList list) => lists[list] ?? const [];

  bool get hasRules =>
      read.rules.isNotEmpty ||
      _ruleLists.keys.any((list) => linesOf(list).isNotEmpty);
}

class MitmModuleRulesSection extends StatelessWidget {
  const MitmModuleRulesSection({
    super.key,
    required this.content,
    required this.refusedRules,
  });

  final MitmModuleDetails content;
  final List<MitmRefusedRule> refusedRules;

  Widget? _listRow(MitmList list, Glyph glyph) {
    if (list == MitmList.hostname) {
      final hosts = content.hostRows;
      final title = currentAppLocalizations.httpsDecryption;
      return hosts.isEmpty
          ? null
          : _ListRow(
              glyph: glyph,
              title: title,
              count: hosts.length,
              invalid: hosts.where((host) => host.issue != null).length,
              builder: (_) => MitmModuleHostsView(title: title, hosts: hosts),
            );
    }
    final lines = content.linesOf(list);
    return lines.isEmpty
        ? null
        : _ListRow(
            glyph: glyph,
            title: list.label,
            count: lines.length,
            invalid: lines.where((line) => line.issue != null).length,
            builder: (_) => MitmModuleLinesView(
              title: list.label,
              lines: _shownLines(lines),
            ),
          );
  }

  Widget _routingRow(AppLocalizations appLocalizations) {
    final refused = {for (final rule in refusedRules) rule.line: rule.detail};
    final read = content.read;
    return _ListRow(
      glyph: AppGlyphs.rules,
      title: appLocalizations.mitmRoutingRules,
      count: read.rules.length,
      invalid: read.rules.where((rule) => refused[rule.line] != null).length,
      builder: (_) => MitmModuleLinesView(
        title: appLocalizations.mitmRoutingRules,
        rules: true,
        ruleSets: {
          for (final set in read.ruleSets)
            set.name: {'url': ?set.url, 'path': ?set.file},
        },
        lines: [
          for (final rule in read.rules) mitmRuleLine(rule, refused[rule.line]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MemoBuilder(
    inputs: [
      content,
      for (final rule in refusedRules) ...[rule.line, rule.detail],
    ],
    builder: (context) {
      final appLocalizations = context.appLocalizations;
      final rules = content.read.rules;
      final notes = [
        if (content.linesOf(MitmList.clientSourceAddress).isNotEmpty)
          appLocalizations.mitmClientSourceTunTip,
        if (rules.isNotEmpty) appLocalizations.mitmModuleRulesDesc,
        if (rules.any(isMitmRequestRule)) appLocalizations.mitmRequestRulesDesc,
      ];
      return generateSection(
        title: appLocalizations.rules,
        items: [
          for (final MapEntry(key: list, value: glyph) in _ruleLists.entries)
            ?_listRow(list, glyph),
          if (rules.isNotEmpty) _routingRow(appLocalizations),
        ],
        footer: notes.isEmpty ? null : notes.join('\n'),
      );
    },
  );
}

/// The scripts by name, those with an issue first, and past [_maxScripts] a
/// row that leads to them all.
class MitmModuleScriptsSection extends ConsumerWidget {
  const MitmModuleScriptsSection({
    super.key,
    required this.content,
    required this.canRun,
  });

  final MitmModuleDetails content;
  final bool canRun;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MemoBuilder(
    inputs: [content, canRun],
    builder: (context) {
      final appLocalizations = context.appLocalizations;
      final lines = content.linesOf(MitmList.script);
      final failed = lines.where((line) => line.issue != null).toList();
      final shown = lines.length <= _maxScripts
          ? lines
          : failed
                .followedBy(lines.where((line) => line.issue == null))
                .take(_shownScripts);
      return generateSection(
        title: appLocalizations.script,
        items: [
          for (final line in shown) _ScriptItem(line: line, canRun: canRun),
          if (lines.length > _maxScripts)
            _ListRow(
              glyph: AppGlyphs.logs,
              title: appLocalizations.mitmAllScripts,
              count: lines.length,
              invalid: failed.length,
              builder: (_) => MitmModuleLinesView(
                title: appLocalizations.script,
                lines: _shownLines(lines),
                menuItemsOf: canRun
                    ? (line) => [?mitmRunScriptItem(ref, line.view)]
                    : null,
              ),
            ),
        ],
      );
    },
  );
}

class _ScriptItem extends ConsumerWidget {
  const _ScriptItem({required this.line, required this.canRun});

  final MitmModuleLine line;
  final bool canRun;

  String _kindLabel(AppLocalizations appLocalizations, String kind) =>
      switch (kind) {
        'httpRequest' => appLocalizations.request,
        'httpResponse' => appLocalizations.response,
        'cron' => appLocalizations.mitmScriptCron,
        'event' => appLocalizations.mitmScriptEvent,
        'rule' => appLocalizations.rule,
        'dns' => appLocalizations.mitmScriptDns,
        _ => appLocalizations.mitmScriptGeneric,
      };

  Widget _subtitle(BuildContext context, MitmScriptView? script) {
    if (line.issue case final issue?) {
      return Text(issue, style: TextStyle(color: context.colorScheme.error));
    }
    final code = context.listCaptionStyle.toJetBrainsMono;
    if (script == null) {
      return Text(
        line.text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: code,
      );
    }
    return Row(
      spacing: 8,
      children: [
        SurfaceScope(
          level: SurfaceLevel.card,
          child: RecordLabel(
            label: _kindLabel(context.appLocalizations, script.kind),
          ),
        ),
        Expanded(
          child: Text(
            script.pattern ?? script.cronexp ?? script.event ?? script.path,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: code,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = context.appLocalizations.script;
    final view = line.view;
    final script = view is MitmScriptView ? view : null;
    ref.watch(patchClashConfigProvider.select((config) => config.mitm.enable));
    return MitmTaskRunning(
      view: view,
      builder: (running) => ContextMenuRegion(
        menuItems: canRun ? [?mitmRunScriptItem(ref, view)] : null,
        child: ListItem(
          leading: const GlyphIcon(AppGlyphs.code),
          title: Text(
            script?.name ?? title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: _subtitle(context, script),
          trailing: running ? const ActivityIndicator(size: 24) : null,
          onTap: () => showMitmLine(
            title,
            line.text,
            line.issue,
            context.colorScheme.error,
          ),
        ),
      ),
    );
  }
}

String _skipReason(
  AppLocalizations appLocalizations,
  MitmModuleIgnoredLine skip,
) {
  final reason = switch (skip.reason) {
    'section' when skip.detail != null => appLocalizations.mitmSkipSection(
      skip.detail!,
    ),
    'section' => appLocalizations.mitmSkipNoSection,
    'appOnly' => appLocalizations.mitmSkipAppOnly,
    'proxies' => appLocalizations.mitmSkipProxies,
    'setting' => appLocalizations.mitmSkipSetting,
    'managedCa' => appLocalizations.mitmSkipManagedCa,
    'requirement' => appLocalizations.mitmSkipRequirement,
    'requirementUnreadable' => appLocalizations.mitmSkipRequirementUnreadable,
    'scriptType' => appLocalizations.mitmSkipScriptType,
    'event' => appLocalizations.mitmSkipEvent,
    'disabled' => appLocalizations.mitmSkipDisabled,
    'finalRule' => appLocalizations.mitmSkipFinalRule,
    'deviceRule' => appLocalizations.mitmSkipDeviceRule,
    'ruleType' => appLocalizations.mitmSkipRule,
    'policy' => appLocalizations.mitmSkipPolicy,
    'nestedRuleSet' => appLocalizations.mitmSkipNestedRuleSet,
    'reflect' => appLocalizations.mitmSkipReflect,
    'skipVerifyAll' => appLocalizations.mitmSkipSkipVerifyAll,
    'noAttachment' => appLocalizations.mitmSkipRelativeData,
    'condition' => appLocalizations.mitmSkipCondition,
    'runtimeValue' => appLocalizations.mitmSkipRuntimeValue,
    _ => appLocalizations.mitmSkipUnreadable,
  };
  return switch (skip.detail) {
    final detail? when skip.reason != 'section' => '$reason\n$detail',
    _ => reason,
  };
}

class MitmModuleIgnoredItem extends StatelessWidget {
  const MitmModuleIgnoredItem(this.ignored, {super.key});

  final List<MitmModuleIgnoredLine> ignored;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return _ListRow(
      glyph: AppGlyphs.eyeOff,
      title: appLocalizations.mitmIgnoredLines,
      count: ignored.length,
      builder: (_) => MitmModuleLinesView(
        title: appLocalizations.mitmIgnoredLines,
        notes: true,
        lines: [
          for (final skip in ignored)
            (
              text: skip.text,
              issue: _skipReason(appLocalizations, skip),
              view: null,
              rule: null,
            ),
        ],
      ),
    );
  }
}
