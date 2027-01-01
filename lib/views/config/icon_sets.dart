import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/profiles/custom/icon.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'resource_list.dart';

class IconSetsView extends ConsumerStatefulWidget {
  const IconSetsView({super.key});

  @override
  ConsumerState<IconSetsView> createState() => _IconSetsViewState();
}

class _IconSetsViewState extends ConsumerState<IconSetsView> {
  late final _iconSetsAction = ref.read(iconSetsActionProvider.notifier);

  Future<void> _run(Future<void> Function() task, {String? title}) {
    return globalState.loadingRun(task, title: title, tag: LoadingTag.iconSets);
  }

  Future<void> _handleImportFromUrl() async {
    final res = await showNamedUrlForm(
      context,
      title: context.appLocalizations.importUrl,
    );
    if (res == null || !mounted) {
      return;
    }
    final systemAction = ref.read(systemActionProvider.notifier);
    if (!await systemAction.allowsLocalNetwork([res.url]) || !mounted) {
      return;
    }
    await _run(() => _iconSetsAction.importUrl(res.url, name: res.label));
  }

  Future<void> _handleImportFromFile() async {
    final file = await globalState.safeRun(picker.pickFileBytes);
    if (file == null || !mounted) {
      return;
    }
    await _run(() => _iconSetsAction.importContent(file.name, file.bytes));
  }

  Future<void> _handleEditOptions(IconSet iconSet) async {
    final appLocalizations = context.appLocalizations;
    if (!iconSet.isRemote) {
      final name = await dialogs.showCommonDialog<String>(
        child: InputDialog(
          title: appLocalizations.options,
          value: iconSet.name,
          labelText: appLocalizations.name,
          inputFormatters: TextInputLimits.limit(TextInputLimits.name),
          validator: (value) => value?.trim().isNotEmpty == true
              ? null
              : appLocalizations.emptyTip(appLocalizations.name),
        ),
      );
      if (name != null && mounted) {
        await _run(() => _iconSetsAction.edit(iconSet, name.trim()));
      }
      return;
    }
    final res = await showNamedUrlForm(
      context,
      title: appLocalizations.options,
      label: iconSet.name,
      url: iconSet.url,
    );
    if (res == null || !mounted) {
      return;
    }
    final url = res.url == iconSet.url ? null : res.url;
    final systemAction = ref.read(systemActionProvider.notifier);
    if (!await systemAction.allowsLocalNetwork([?url]) || !mounted) {
      return;
    }
    await _run(
      () => _iconSetsAction.edit(iconSet, res.label, url: url),
      title: res.label.isEmpty ? iconSet.name : res.label,
    );
  }

  Future<void> _handleDelete(IconSet iconSet) async {
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.confirmDelete(
      appLocalizations.deleteTip(iconSet.name),
    );
    if (confirmed && mounted) {
      ref.read(iconSetsProvider.notifier).del(iconSet.id);
    }
  }

  void _handlePreview(IconSet iconSet) {
    unawaited(BaseNavigator.push(context, _IconSetPreviewView(iconSet.id)));
  }

  List<PopupMenuItem> _buildMenuItems(IconSet iconSet) {
    final appLocalizations = context.appLocalizations;
    return [
      if (iconSet.isRemote)
        PopupMenuItem(
          glyph: AppGlyphs.sync,
          label: appLocalizations.sync,
          onPressed: () {
            _run(() => _iconSetsAction.sync(iconSet), title: iconSet.name);
          },
        ),
      PopupMenuItem(
        glyph: AppGlyphs.settings,
        label: appLocalizations.options,
        onPressed: () {
          _handleEditOptions(iconSet);
        },
      ),
      PopupMenuItem(
        danger: true,
        glyph: AppGlyphs.delete,
        label: appLocalizations.delete,
        onPressed: () {
          _handleDelete(iconSet);
        },
      ),
    ];
  }

  Widget _buildItem(List<IconSet> iconSets, int index) {
    final appLocalizations = context.appLocalizations;
    final iconSet = iconSets[index];
    return SortableItem(
      key: ValueKey(iconSet.id),
      index: index,
      child: ContextMenuRegion(
        menuItems: _buildMenuItems(iconSet),
        child: ItemPositionProvider(
          position: ItemPosition.get(index, iconSets.length),
          child: DecorationListItem(
            contentPadding: EdgeInsetsDirectional.only(
              start: context.listInsets.leading,
            ),
            leading: SizedBox.square(
              dimension: 32,
              child: IconTheme.merge(
                data: const IconThemeData(size: 32),
                child: CommonTargetIcon(src: iconSet.cover),
              ),
            ),
            title: ChipTitle(
              title: iconSet.name,
              chip: iconSet.icons.length.compact,
            ),
            subtitle: Text(
              iconSet.isRemote
                  ? appLocalizations.remote
                  : appLocalizations.local,
              style: context.listCaptionStyle,
            ),
            trailing: const DisclosureIndicator(),
            onPressed: () {
              _handlePreview(iconSet);
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return ResourceListPage(
      title: appLocalizations.iconSets,
      loadingTag: LoadingTag.iconSets,
      state: ref.watch(iconSetsProvider),
      nullStatus: NullStatus(
        illustration: NullStatusIllustration.icons,
        label: appLocalizations.nullTip(appLocalizations.iconSets),
      ),
      onImportUrl: _handleImportFromUrl,
      onImportFile: _handleImportFromFile,
      itemBuilder: _buildItem,
      onReorder: ref.read(iconSetsProvider.notifier).order,
    );
  }
}

class _IconSetPreviewView extends ConsumerStatefulWidget {
  const _IconSetPreviewView(this.iconSetId);

  final int iconSetId;

  @override
  ConsumerState<_IconSetPreviewView> createState() =>
      _IconSetPreviewViewState();
}

class _IconSetPreviewViewState extends ConsumerState<_IconSetPreviewView> {
  var _query = SearchQuery('');

  @override
  Widget build(BuildContext context) {
    final iconSet = ref.watch(
      iconSetsProvider.select(
        (state) => state.value
            ?.where((item) => item.id == widget.iconSetId)
            .firstOrNull,
      ),
    );
    final icons = (iconSet?.icons ?? const <IconSetIcon>[])
        .whereMatches(_query, (icon) => [icon.label])
        .toList();
    return Scaffold(
      title: iconSet?.name ?? context.appLocalizations.iconSets,
      searchState: AppBarSearchState(
        onSearch: (query) {
          setState(() {
            _query = SearchQuery(query);
          });
        },
      ),
      body: NullStatusSwitcher(
        isEmpty: icons.isEmpty,
        isSearching: _query.isNotEmpty,
        nullStatus: NullStatus(
          label: context.appLocalizations.nullTip(
            context.appLocalizations.icon,
          ),
          illustration: NullStatusIllustration.icons,
        ),
        child: Builder(
          builder: (context) => IconGridScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: SizedBox(height: context.contentTopPadding),
              ),
              SliverIconGrid(icons: icons),
              SliverToBoxAdapter(
                child: SizedBox(height: 20 + context.bottomInset),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
