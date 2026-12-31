import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/profiles/custom/pickers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where a server is used, which decides what it can be.
@immutable
class DnsServerScope {
  const DnsServerScope({
    this.profileId,
    this.followsRules = false,
    this.ipOnly = false,
    this.inPolicy = false,
    this.used = const [],
  });

  /// The custom profile whose groups and proxies a server can go through.
  final int? profileId;

  /// Whether one with no exit goes by the rules, null if subscriptions say.
  final bool? followsRules;

  final bool ipOnly;

  /// Whether it is one of several in a text that separators split.
  final bool inPolicy;

  /// The servers already in use, offered when one is added.
  final List<String> used;

  static const _unset = '';

  String exitOf(DnsServer server) =>
      server.exit ??
      switch (followsRules) {
        true => dnsByRules,
        false => dnsDirect,
        null => _unset,
      };

  DnsServer withExit(DnsServer server, String exit) {
    if (exit == exitOf(server)) return server;
    final isImplied =
        exit == _unset || exit == dnsDirect && followsRules == false;
    return server.copyWith(exit: () => isImplied ? null : exit);
  }

  bool _holds(String text) =>
      !inPolicy || dnsServersOf(text).firstOrNull == text;

  String _textOf(DnsServer server) =>
      _holds(server.text) ? server.text : server.encoded;

  bool knows(WidgetRef ref, String exit) {
    final id = profileId;
    return id == null ||
        exit == dnsByRules ||
        ref.watch(
          customProfileDataProvider(
            id,
          ).select((data) => data?.isRuleTarget(exit) ?? true),
        );
  }
}

extension on DnsServer {
  String label(AppLocalizations l) => isSystem ? l.systemDns : host;
}

extension on AppLocalizations {
  String dnsExit(String exit) => switch (exit) {
    dnsDirect => direct,
    dnsByRules => dnsFollowRules,
    DnsServerScope._unset => notSpecified,
    _ => exit,
  };
}

String dnsServerLabel(AppLocalizations l, String server) =>
    DnsServer.parse(server).label(l);

String dnsServersLabel(AppLocalizations l, List<String> servers) =>
    switch (servers) {
      [] => l.none,
      [final only] => dnsServerLabel(l, only),
      [final first, ...] => l.dnsServersCount(
        dnsServerLabel(l, first),
        servers.length,
      ),
    };

/// What a form that closes with a [T] holds so far.
class FormDraft<T> {
  FormDraft(this.value);

  T value;
}

Future<R?> showDraftForm<T, R>(
  BuildContext context, {
  required FormDraft<T> draft,
  required WidgetBuilder builder,
}) => showFormSheet<R>(
  context: context,
  props: nestedPagedSheetProps,
  builder: (_) =>
      NestedFormSheet<T>(currentOf: (_) => draft.value, formBuilder: builder),
);

/// Adds when [server] is null and edits it otherwise.
Future<String?> showDnsServerForm(
  BuildContext context, {
  required DnsServerScope scope,
  String? server,
  Set<String> taken = const {},
}) {
  final draft = FormDraft(DnsServer.parse(server ?? ''));
  return showDraftForm(
    context,
    draft: draft,
    builder: (_) => _DnsServerForm(
      draft: draft,
      scope: scope,
      isNew: server == null,
      taken: taken,
    ),
  );
}

class _DnsServerForm extends ConsumerStatefulWidget {
  const _DnsServerForm({
    required this.draft,
    required this.scope,
    required this.isNew,
    required this.taken,
  });

  final FormDraft<DnsServer> draft;
  final DnsServerScope scope;
  final bool isNew;
  final Set<String> taken;

  @override
  ConsumerState<_DnsServerForm> createState() => _DnsServerFormState();
}

class _DnsServerFormState extends ConsumerState<_DnsServerForm> {
  late final _address = TextEditingController(text: _server.address);
  late final _params = TextEditingController(text: _server.params.join('&'));
  late final _addressFocus = FocusNode()..addListener(_handOver);
  bool _attempted = false;

  DnsServer get _server => widget.draft.value;

  /// What follows a # is not read until the address is left.
  DnsServer get _shown => _addressFocus.hasFocus
      ? _server.copyWith(address: _server.address.split('#').first)
      : _server;

  @override
  void initState() {
    super.initState();
    NestedFormSheet.bindSave(context, _handleSave);
  }

  @override
  void dispose() {
    _addressFocus.dispose();
    _address.dispose();
    _params.dispose();
    super.dispose();
  }

  void _update(DnsServer server) {
    setState(() {
      widget.draft.value = server;
    });
  }

  void _show(DnsServer server) {
    final params = server.params.join('&');
    if (_address.text != server.address) _address.text = server.address;
    if (_params.text != params) _params.text = params;
    _update(server);
  }

  void _handOver() => _show(_server.withTyped(_server.address));

  void _handleUsed(String server) {
    _show(DnsServer.parse(server));
    _handleSave();
  }

  void _handleParams(String text) => _update(
    _server.copyWith(
      params: [
        for (final part in text.split('&'))
          if (part.trim() case final param when param.isNotEmpty) param,
      ],
    ),
  );

  String? _addressIssue(AppLocalizations l, DnsServer server) {
    if (!widget.isNew && _server.text == _server.source) return null;
    if (server.unknownOpening case final opening?) {
      return l.dnsOpeningUnknown(opening);
    }
    if (!_attempted) return null;
    if (server.address.trim().isEmpty) return l.emptyTip(l.address);
    if (!widget.scope._holds(server.encoded)) return l.dnsAddressInvalid;
    if (widget.scope.ipOnly && !server.isIp) return l.dnsServerIpOnly;
    return widget.taken.contains(server.text) ? l.existsTip(l.dnsServer) : null;
  }

  String? _paramsIssue(AppLocalizations l, DnsServer server) =>
      !_attempted ||
          !server.takesExit ||
          server.params.every((param) => param.indexOf('=') > 0)
      ? null
      : l.dnsParamsInvalid;

  void _handleSave() {
    final l = context.appLocalizations;
    _attempted = true;
    _addressFocus.unfocus();
    _handOver();
    if ((_addressIssue(l, _server) ?? _paramsIssue(l, _server)) != null) return;
    Navigator.of(context).pop(widget.scope._textOf(_server));
  }

  Future<void> _handleExit() async {
    _addressFocus.unfocus();
    _handOver();
    if (!_server.takesExit) return;
    final exit = await showNestedSheet<String>(
      context,
      builder: (_) => Consumer(
        builder: (context, ref, _) {
          final l = context.appLocalizations;
          return SelectionSheet<String>(
            title: l.outboundExit,
            foldsSections: true,
            sections: outboundSections(
              context,
              ref,
              widget.scope.profileId,
              basics: [
                if (widget.scope.followsRules == null) DnsServerScope._unset,
                dnsDirect,
                dnsByRules,
              ],
              groupLabel: l.proxyGroup,
              noteOf: (name) =>
                  DnsServer.canName(name) ? null : l.dnsExitUnusable,
            ),
            labelBuilder: l.dnsExit,
            titleBuilder: (exit, title) => DnsServer.canName(exit)
                ? title
                : Opacity(opacity: 0.38, child: title),
            selectedOf: (_) => widget.scope.exitOf(_server),
            onSelected: (exit) {
              if (DnsServer.canName(exit)) Navigator.of(context).pop(exit);
            },
          );
        },
      ),
    );
    if (exit != null && mounted) {
      _show(widget.scope.withExit(_server, exit));
    }
  }

  Widget _buildText({
    required String title,
    required TextEditingController controller,
    required ValueChanged<String> onChanged,
    required String hintText,
    required bool invalid,
    FocusNode? focusNode,
  }) => FormRow(
    title: title,
    invalid: invalid,
    trailing: FormRowTextField(
      controller: controller,
      focusNode: focusNode,
      hintText: hintText,
      keyboardType: TextInputType.url,
      autocorrect: false,
      inputFormatters: TextInputLimits.limit(TextInputLimits.dnsServer),
      onChanged: onChanged,
      onFieldSubmitted: (_) => _handleSave(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final server = _shown;
    final addressIssue = _addressIssue(l, server);
    final paramsIssue = _paramsIssue(l, server);
    final exit = widget.scope.exitOf(server);
    final isKnown = widget.scope.knows(ref, exit);
    final used = widget.isNew ? widget.scope.used : const <String>[];
    return FormPage(
      title: widget.isNew ? l.addDnsServer : l.editDnsServer,
      onSave: _handleSave,
      children: [
        generateSection(
          title: l.general,
          items: [
            _buildText(
              title: l.address,
              controller: _address,
              focusNode: _addressFocus,
              onChanged: (text) => _update(_server.copyWith(address: text)),
              hintText: '223.5.5.5',
              invalid: addressIssue != null,
            ),
            if (server.takesExit &&
                (!widget.scope.ipOnly || server.exit != null))
              PickerFormRow(
                title: l.outboundExit,
                value: l.dnsExit(exit),
                invalid: !isKnown,
                message: isKnown ? null : l.customIssueMissingProxies(exit),
                onPressed: _handleExit,
              ),
            if (server.takesExit)
              _buildText(
                title: l.additionalParameters,
                controller: _params,
                onChanged: _handleParams,
                hintText: 'ecs=1.2.3.0/24',
                invalid: paramsIssue != null,
              ),
          ],
          footer:
              [?addressIssue, ?paramsIssue].join('\n').value ??
              (server.isWhole
                  ? l.dnsServerWholeDesc
                  : widget.scope.ipOnly
                  ? null
                  : l.dnsAddressDesc),
        ),
        generateSection(
          title: l.usedDnsServers,
          items: [
            for (final server in used)
              if (!widget.scope.ipOnly || DnsServer.parse(server).isIp)
                DnsServerRow(
                  server: server,
                  scope: widget.scope,
                  onPressed: () => _handleUsed(server),
                ),
          ],
        ),
      ],
    );
  }
}

class DnsServerRow extends ConsumerWidget {
  const DnsServerRow({
    super.key,
    required this.server,
    required this.scope,
    required this.onPressed,
    this.onRemove,
  });

  final String server;
  final DnsServerScope scope;
  final VoidCallback onPressed;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final read = DnsServer.parse(server);
    final hasExit = read.takesExit;
    final exit = scope.exitOf(read);
    final isKnown = !hasExit || scope.knows(ref, exit);
    final onRemove = this.onRemove;
    return DecorationListItem(
      leading: onRemove == null
          ? null
          : EntryButton.remove(onPressed: onRemove),
      invalid: !isKnown,
      contentPadding: EdgeInsetsDirectional.symmetric(
        horizontal: context.listInsets.leading,
      ),
      title: ChipTitle(title: read.label(l), chip: read.protocol),
      trailing: hasExit && (!scope.ipOnly || read.exit != null)
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isKnown)
                  InfoMessageButton(message: l.customIssueMissingProxies(exit)),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: Text(
                    l.dnsExit(exit),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.listValueStyle,
                  ),
                ),
              ],
            )
          : null,
      onPressed: onPressed,
    );
  }
}

/// A row for each server and one that adds another.
List<Widget> dnsServerRows(
  BuildContext context, {
  required List<String> servers,
  required DnsServerScope scope,
  required ValueChanged<List<String>> onChanged,
}) {
  final l = context.appLocalizations;
  Future<void> edit(int index) async {
    final next = await showDnsServerForm(
      context,
      scope: scope,
      server: servers.elementAtOrNull(index),
    );
    if (next == null || !context.mounted) return;
    if (next == servers.elementAtOrNull(index)) return;
    onChanged([...servers.take(index), next, ...servers.skip(index + 1)]);
  }

  final seen = <String, int>{};
  return [
    for (final (index, server) in servers.indexed)
      DnsServerRow(
        key: ValueKey((
          server,
          seen.update(server, (count) => count + 1, ifAbsent: () => 0),
        )),
        server: server,
        scope: scope,
        onPressed: () => edit(index),
        onRemove: () => onChanged([...servers]..removeAt(index)),
      ),
    AddEntryRow(title: l.addDnsServer, onPressed: () => edit(servers.length)),
  ];
}
