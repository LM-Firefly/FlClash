import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/views/profiles/custom/pickers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dns_server_form.dart';
import 'override.dart';

class DnsPolicyField extends ValueOverrideField<Dns, ServerPolicy> {
  const DnsPolicyField(super.select, super.update, {required this.description});

  final ConfigLabel description;

  @override
  Widget build(
    OverrideModel<Dns> model, {
    required ConfigLabel title,
    required Widget leading,
  }) => Consumer(
    builder: (context, ref, _) {
      final l = context.appLocalizations;
      final count = ref.watch(model.selectModel(select)).servers.length;
      return ListItem.open(
        leading: leading,
        title: Text(title(l)),
        subtitle: Text(count == 0 ? l.none : l.itemsCount(count)),
        widget: _DnsPolicyPage(field: this, model: model, title: title),
      );
    },
  );
}

class _DnsPolicyPage extends ConsumerWidget {
  const _DnsPolicyPage({
    required this.field,
    required this.model,
    required this.title,
  });

  final DnsPolicyField field;
  final OverrideModel<Dns> model;
  final ConfigLabel title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    return Scaffold(
      title: title(l),
      body: CustomScrollView(
        slivers: [
          SliverSections(
            bottom: 16,
            slivers: [
              DnsPolicySliver(
                policy: ref.watch(model.selectModel(field.select)),
                scope: DnsServerScope(
                  profileId: switch (model) {
                    ProfileOverrideTarget(:final profileId) => profileId,
                    _ => null,
                  },
                  inPolicy: true,
                ),
                footer: field.description(l),
                onChanged: (policy) =>
                    model.modelWriter(field.update)(ref, policy),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The domains of a policy in the order they are matched, and a row to add one.
class DnsPolicySliver extends StatelessWidget {
  const DnsPolicySliver({
    super.key,
    this.title,
    required this.policy,
    required this.scope,
    this.footer,
    required this.onChanged,
  });

  final String? title;
  final ServerPolicy policy;
  final DnsServerScope scope;
  final String? footer;
  final ValueChanged<ServerPolicy> onChanged;

  Future<void> _handleEdit(BuildContext context, [_Entry? entry]) =>
      editDnsPolicy(
        context,
        policy: policy,
        scope: scope,
        onChanged: onChanged,
        entry: entry,
      );

  void _handleReorder(int from, int to) => onChanged(
    ServerPolicy(
      Map.fromEntries(policy.servers.entries.toList().copyAndReorder(from, to)),
    ),
  );

  Widget _buildRow(BuildContext context, _Entry entry, int index, int count) {
    final MapEntry(:key, :value) = entry;
    final matcher = dnsMatcherOf(key);
    return ReorderDragStartListener(
      key: ValueKey(key),
      index: index,
      child: ItemPositionProvider(
        position: ItemPosition.get(index, count + 1),
        child: DecorationListItem(
          title: ChipTitle(title: matcher.content, chip: matcher.type.value),
          subtitle: Text(
            dnsServersLabel(context.appLocalizations, dnsServersOf(value)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onPressed: () => _handleEdit(context, entry),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final entries = policy.servers.entries.toList();
    final footer = this.footer;
    Widget rowAt(int index) =>
        _buildRow(context, entries[index], index, entries.length);
    return SliverMainAxisGroup(
      slivers: [
        if (title case final title?)
          SliverToBoxAdapter(child: ListHeader(title: title)),
        SliverPrismReorderableList(
          itemCount: entries.length,
          itemBuilder: (_, index) => rowAt(index),
          proxyDecorator: (_, index, animation) =>
              commonProxyDecorator(rowAt(index), index, animation),
          onReorderItem: _handleReorder,
        ),
        SliverToBoxAdapter(
          child: ItemPositionProvider(
            position: ItemPosition.get(entries.length, entries.length + 1),
            child: AddEntryRow(
              title: l.addDomain,
              onPressed: () => _handleEdit(context),
            ),
          ),
        ),
        if (footer != null) SliverToBoxAdapter(child: ListFooter(text: footer)),
      ],
    );
  }
}

typedef _Entry = MapEntry<String, String>;

typedef _Draft = ({DnsMatcher matcher, List<String> servers});

/// Adds when [entry] is null and edits or deletes it otherwise.
Future<void> editDnsPolicy(
  BuildContext context, {
  required ServerPolicy policy,
  required DnsServerScope scope,
  required ValueChanged<ServerPolicy> onChanged,
  MapEntry<String, String>? entry,
}) async {
  final draft = FormDraft<_Draft>((
    matcher: dnsMatcherOf(entry?.key ?? '+.'),
    servers: dnsServersOf(entry?.value ?? ''),
  ));
  final edited = await showDraftForm<_Draft, ({_Entry? entry})>(
    context,
    draft: draft,
    builder: (_) => _DnsPolicyForm(
      draft: draft,
      scope: scope,
      taken: policy.servers.keys.toSet()..remove(entry?.key),
      entry: entry,
    ),
  );
  if (edited == null || !context.mounted) return;
  final next = ServerPolicy({
    for (final MapEntry(:key, :value) in policy.servers.entries)
      if (key != entry?.key)
        key: value
      else if (edited.entry case final entry?)
        entry.key: entry.value,
    if (entry == null) edited.entry!.key: edited.entry!.value,
  });
  if (next != policy) onChanged(next);
}

class _DnsPolicyForm extends ConsumerStatefulWidget {
  const _DnsPolicyForm({
    required this.draft,
    required this.scope,
    required this.taken,
    required this.entry,
  });

  final FormDraft<_Draft> draft;
  final DnsServerScope scope;
  final Set<String> taken;
  final _Entry? entry;

  @override
  ConsumerState<_DnsPolicyForm> createState() => _DnsPolicyFormState();
}

class _DnsPolicyFormState extends ConsumerState<_DnsPolicyForm> {
  late final _content = TextEditingController(text: _matcher.content);
  bool _attempted = false;

  DnsMatcher get _matcher => widget.draft.value.matcher;

  List<String> get _servers => widget.draft.value.servers;

  @override
  void initState() {
    super.initState();
    NestedFormSheet.bindSave(context, _handleSave);
  }

  @override
  void dispose() {
    _content.dispose();
    super.dispose();
  }

  void _update({DnsMatcher? matcher, List<String>? servers}) {
    setState(() {
      widget.draft.value = (
        matcher: matcher ?? _matcher,
        servers: servers ?? _servers,
      );
    });
  }

  String? get _key {
    final entry = widget.entry;
    return entry != null && dnsMatcherOf(entry.key) == _matcher
        ? entry.key
        : typedDnsMatcherKey(_matcher);
  }

  /// What was not changed keeps the text it had.
  _Entry _editedAt(String key) {
    final entry = widget.entry;
    return MapEntry(
      key,
      entry != null &&
              const ListEquality<String>().equals(
                dnsServersOf(entry.value),
                _servers,
              )
          ? entry.value
          : _servers.join(', '),
    );
  }

  String? _matcherIssue(AppLocalizations l) => switch (_key) {
    null => l.emptyTip(l.content),
    final key
        when key != widget.entry?.key &&
            widget.taken.map(dnsKeyIdentity).contains(dnsKeyIdentity(key)) =>
      l.existsTip(l.content),
    _ => null,
  };

  void _handleSave() {
    final key = _key;
    if (key == null ||
        _matcherIssue(context.appLocalizations) != null ||
        _servers.isEmpty) {
      setState(() {
        _attempted = true;
      });
      return;
    }
    Navigator.of(context).pop((entry: _editedAt(key)));
  }

  Future<void> _handleDelete() async {
    final l = context.appLocalizations;
    final confirmed = await dialogs.confirmDelete(l.deleteTip(l.domain));
    if (confirmed && mounted) {
      Navigator.of(context).pop((entry: null as _Entry?));
    }
  }

  void _handleType(RuleAction type) {
    final isRuleSet = type == RuleAction.RULE_SET;
    if (isRuleSet != (_matcher.type == RuleAction.RULE_SET)) _content.clear();
    _update(matcher: (type: type, content: _content.text));
  }

  Widget _buildContent(AppLocalizations l, {required bool invalid}) {
    final (:type, :content) = _matcher;
    if (type == RuleAction.RULE_SET) {
      return RuleSetRow(
        profileId: widget.scope.profileId!,
        name: content.value,
        missing: invalid,
        onPicked: (name) => _update(matcher: (type: type, content: name)),
      );
    }
    return FormRow(
      title: l.content,
      invalid: invalid,
      trailing: FormRowTextField(
        controller: _content,
        hintText: type == RuleAction.GEOSITE ? 'cn' : 'example.com',
        keyboardType: TextInputType.url,
        autocorrect: false,
        inputFormatters: TextInputLimits.limit(TextInputLimits.domain),
        onChanged: (text) => _update(matcher: (type: type, content: text)),
        onFieldSubmitted: (_) => _handleSave(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final issue = _attempted ? _matcherIssue(l) : null;
    return FormPage(
      title: widget.entry == null ? l.addDomain : l.editDomain,
      onSave: _handleSave,
      error:
          issue ??
          (_attempted && _servers.isEmpty ? l.emptyTip(l.dnsServer) : null),
      children: [
        generateSection(
          title: l.general,
          items: [
            RuleTypeRow(
              title: l.contentKind,
              type: _matcher.type,
              typesOf: dnsMatcherTypes.keys.toList,
              onPicked: _handleType,
            ),
            _buildContent(l, invalid: issue != null),
          ],
        ),
        generateAnimatedSection(
          title: l.dnsServer,
          items: dnsServerRows(
            context,
            servers: _servers,
            scope: widget.scope,
            onChanged: (servers) => _update(servers: servers),
          ),
        ),
        generateSection(
          title: l.action,
          items: [
            if (widget.entry != null)
              FormRow(
                title: l.delete,
                titleStyle: TextStyle(color: context.colorScheme.error),
                onPressed: _handleDelete,
              ),
          ],
        ),
      ],
    );
  }
}
