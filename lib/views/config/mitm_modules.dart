import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_module_file.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'mitm_module_actions.dart';
import 'mitm_module_url_form.dart';
import 'mitm_module_detail.dart';
import 'resource_list.dart';

export 'mitm_module_detail.dart' show MitmModuleView;

class MitmModulesItem extends ConsumerWidget {
  const MitmModulesItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final count = ref.watch(
      mitmModulesProvider.select((state) => state.value?.length ?? 0),
    );
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.puzzle),
      title: Text(appLocalizations.mitmModules),
      subtitle: Text(
        count == 0 ? appLocalizations.none : appLocalizations.itemsCount(count),
      ),
      widget: const MitmModulesView(),
    );
  }
}

class MitmModulesView extends ConsumerWidget {
  const MitmModulesView({super.key});

  Future<void> _importFromUrl(BuildContext context, WidgetRef ref) async {
    final appLocalizations = context.appLocalizations;
    final added = <MitmModule>[];
    await showMitmModuleUrlForm(
      context,
      title: appLocalizations.importUrl,
      accepts: (url) => mitmModuleUrls(url).isNotEmpty,
      save: (input, userAgent) => addMitmModules(
        ref,
        mitmModuleUrls(input),
        userAgent: userAgent,
        added: added,
      ),
    );
    for (final module in added) {
      if (context.mounted) {
        await offerMitmModule(ref, module);
      }
    }
  }

  Future<void> _importFromFile(BuildContext context, WidgetRef ref) async {
    final appLocalizations = context.appLocalizations;
    final action = ref.read(mitmModulesActionProvider.notifier);
    final file = await globalState.safeRun(picker.pickerFile);
    if (file == null) {
      return;
    }
    final added = await globalState.loadingRun(
      () async => action.addFromFile(await file.readAsBytes(), file.name),
      title: appLocalizations.importFile,
      tag: LoadingTag.mitm,
    );
    if (context.mounted) {
      await offerMitmModule(ref, added);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    return ResourceListPage(
      title: appLocalizations.mitmModules,
      loadingTag: LoadingTag.mitm,
      state: ref.watch(mitmModulesProvider),
      nullStatus: NullStatus(
        illustration: NullStatusIllustration.scripts,
        label: appLocalizations.nullTip(appLocalizations.mitmModule),
      ),
      createLabel: appLocalizations.mitmNewModule,
      onCreate: () => openMitmModuleEditor(context, ref),
      onImportUrl: () => _importFromUrl(context, ref),
      onImportFile: () => _importFromFile(context, ref),
      itemBuilder: (modules, index) => _MitmModuleRow(
        key: ValueKey(modules[index].id),
        module: modules[index],
        index: index,
        total: modules.length,
      ),
      onReorder: ref.read(mitmModulesProvider.notifier).order,
    );
  }
}

class _MitmModuleRow extends ConsumerWidget {
  const _MitmModuleRow({
    super.key,
    required this.module,
    required this.index,
    required this.total,
  });

  final MitmModule module;
  final int index;
  final int total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final isUpdating = ref.watch(isUpdatingProvider(module.updatingKey));
    final unread =
        module.enabled && !isUpdating && ref.watch(mitmModulesReadableProvider)
        ? mitmUnreadReason(ref, module)
        : null;
    return SortableItem(
      index: index,
      child: ContextMenuRegion(
        menuItems: mitmModuleMenuItems(
          context,
          ref,
          module,
          isUpdating: isUpdating,
        ),
        child: ItemPositionProvider(
          position: ItemPosition.get(index, total),
          child: DecorationListItem(
            leading: MarkWell(
              src: module.shownIcon,
              name: module.name,
              size: 40,
              covers: true,
            ),
            title: Text(
              module.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              unread ??
                  (module.description.isNotEmpty
                      ? module.description
                      : module.isRemote
                      ? appLocalizations.remote
                      : appLocalizations.local),
              maxLines: unread == null ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: context.listCaptionStyle.copyWith(
                color: unread == null ? null : context.colorScheme.error,
              ),
            ),
            contentPadding: EdgeInsetsDirectional.only(
              start: context.listInsets.leading,
              end: context.listInsets.trailing - Switch.edgeInset,
            ),
            trailing: isUpdating
                ? const Padding(
                    padding: EdgeInsetsDirectional.only(end: Switch.edgeInset),
                    child: ActivityIndicator(size: 24),
                  )
                : Switch(
                    value: module.enabled,
                    onChanged: (value) =>
                        setMitmModuleEnabled(ref, module, value),
                  ),
            onPressed: () =>
                BaseNavigator.push(context, MitmModuleView(id: module.id)),
          ),
        ),
      ),
    );
  }
}
