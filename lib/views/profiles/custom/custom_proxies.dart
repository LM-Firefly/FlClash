import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/custom_proxy_names.dart';
import 'package:fl_clash/models/models.dart' hide FileInfo;
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'custom_proxy_edit.dart';
import 'custom_proxy_share_links.dart';

class CustomProxiesView extends ConsumerStatefulWidget {
  const CustomProxiesView({super.key});

  @override
  ConsumerState createState() => _CustomProxiesViewState();
}

class _CustomProxiesViewState extends ConsumerState<CustomProxiesView> {
  late final SetupAction _setupAction;
  List<CustomProxy>? _opened;
  List<CustomProxy>? _latest;

  @override
  void initState() {
    super.initState();
    _setupAction = ref.read(setupActionProvider.notifier);
    ref.listenManual(customProxiesProvider, (_, next) {
      final proxies = next.value;
      if (proxies == null) {
        return;
      }
      _opened ??= proxies;
      _latest = proxies;
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    if (!customProxiesEquality.equals(_applied(_opened), _applied(_latest))) {
      _setupAction.applyProfileLater();
    }
    super.dispose();
  }

  static List<CustomProxy> _applied(List<CustomProxy>? proxies) => [
    for (final proxy in proxies ?? const <CustomProxy>[])
      proxy.copyWith(emptyOptions: const {}),
  ];

  void _handleReorder(int oldIndex, int newIndex) {
    ref.read(customProxiesProvider.notifier).order(oldIndex, newIndex);
  }

  Future<void> _handleQuickEdit() async {
    final previous = ref.read(customProxiesProvider).value;
    if (previous == null) {
      return;
    }
    final appLocalizations = context.appLocalizations;
    final core = ref.read(coreHandlerProvider);
    final List<String> links;
    try {
      links = await core.encodeShareLinks([
        for (final proxy in previous) proxy.definition,
      ]);
    } catch (error) {
      await dialogs.showAlert(
        message: TextSpan(
          text: userFacingErrorMessage(error, appLocalizations),
        ),
      );
      return;
    }
    if (!mounted) {
      return;
    }
    final notifier = ref.read(customProxiesProvider.notifier);
    return showQuickEdit(
      context,
      title: appLocalizations.proxies,
      content: ShareLinkEdit.textOf(links),
      schema: EditorSchema.shareLinks,
      invalidMessage: appLocalizations.shareLinksInvalid,
      apply: (content) async {
        final edit = ShareLinkEdit.read(
          content,
          previous: previous,
          links: links,
        );
        final decoded = await decodeCustomProxyShareLinks(core, edit.pending);
        final dropped = edit.droppedLinks;
        final linked = dropped.isEmpty
            ? const <List<Map<String, dynamic>>>[]
            : await core.decodeShareLinks(dropped.values.toList());
        final proxies = edit.apply(
          decoded,
          groupNames: await ref.read(customGroupNamesProvider.future),
          linked: {
            for (final (index, id) in dropped.keys.indexed)
              if (linked[index] case [final definition]) id: definition,
          },
        );
        if (!await _confirmReplaced(previous, proxies)) {
          throw const QuickEditCancelled();
        }
        notifier.setAll(proxies);
      },
    );
  }

  /// A line whose name changed is a new proxy: what custom profiles name the
  /// old one by is left missing, so the edit says which go and which come.
  Future<bool> _confirmReplaced(
    List<CustomProxy> previous,
    List<CustomProxy> next,
  ) async {
    final kept = {for (final proxy in next) proxy.id};
    final removed = [
      for (final proxy in previous)
        if (!kept.contains(proxy.id)) proxy.name,
    ];
    if (removed.isEmpty) {
      return true;
    }
    final appLocalizations = currentAppLocalizations;
    final res = await dialogs.showMessage(
      title: appLocalizations.tip,
      message: TextSpan(
        text: appLocalizations.proxiesRemovedTip(removed.join(', ')),
      ),
      destructive: true,
    );
    return res == true;
  }

  void _handleAddOrUpdate({CustomProxy? proxy}) {
    showNestedFormSheet<CustomProxy>(
      context: context,
      profileId: null,
      overrides: [
        customProxyProvider.overrideWithBuild(
          (_, _) =>
              proxy ??
              const CustomProxy(id: -1, definition: {'name': '', 'type': 'ss'}),
        ),
      ],
      currentOf: (ref) => ref.read(customProxyProvider),
      formBuilder: (_) => const EditCustomProxyView(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final deleteTip = appLocalizations.deleteMultipTip(
      appLocalizations.proxies,
    );
    return ListEditorPage<CustomProxy, int>(
      title: appLocalizations.proxies,
      itemsOf: (ref) => ref.watch(customProxiesProvider).value,
      idOf: (proxy) => proxy.id,
      searchFieldsOf: (proxy) => proxy.searchFields,
      itemBuilder: (_, _, proxy, _, isEditing, isSelected, onToggleSelected) =>
          _NodeItem(
            proxy: proxy,
            isEditing: isEditing,
            isSelected: isSelected,
            onSelected: onToggleSelected,
            onPressed: () => _handleAddOrUpdate(proxy: proxy),
          ),
      onReorder: _handleReorder,
      onAdd: _handleAddOrUpdate,
      onQuickEdit: _handleQuickEdit,
      onDelete: (ids) => ref.read(customProxiesProvider.notifier).delAll(ids),
      deleteMessageOf: (ids) => customProxyDeleteMessage(ref, ids, deleteTip),
      emptyLabel: appLocalizations.nullTip(appLocalizations.proxies),
      emptyIllustration: NullStatusIllustration.proxies,
      emptyAction: TonalButton(
        size: TonalButtonSize.bar,
        glyph: AppGlyphs.addCircle,
        label: appLocalizations.add,
        onPressed: _handleAddOrUpdate,
      ),
    );
  }
}

class _NodeItem extends ConsumerWidget {
  final CustomProxy proxy;
  final bool isEditing;
  final bool isSelected;
  final VoidCallback onSelected;
  final VoidCallback onPressed;

  const _NodeItem({
    required this.proxy,
    required this.isEditing,
    required this.isSelected,
    required this.onSelected,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final issues = ref
        .watch(
          customProxyListIssuesProvider.select(
            (state) => SelectValue(state[proxy.id] ?? const <CustomIssue>[]),
          ),
        )
        .value;
    return DecorationListItem(
      invalid: issues.isNotEmpty,
      isSelected: isSelected,
      contentPadding: EdgeInsetsDirectional.only(
        start: context.listInsets.leading,
        end: context.listInsets.trailing - Checkbox.edgeInset,
      ),
      onPressed: isEditing ? onSelected : onPressed,
      title: EmojiText(
        proxy.name.isEmpty ? '-' : proxy.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(proxy.type, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (issues.isNotEmpty) CustomIssueButton(issues: issues),
          Checkbox(
            value: isSelected,
            isCircle: true,
            onChanged: (_) => onSelected(),
          ),
        ],
      ),
    );
  }
}
