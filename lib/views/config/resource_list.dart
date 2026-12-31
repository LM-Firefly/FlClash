import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ResourceListPage<T> extends ConsumerWidget {
  final String title;
  final LoadingTag loadingTag;
  final AsyncValue<List<T>> state;
  final NullStatus nullStatus;
  final String? createLabel;
  final VoidCallback? onCreate;
  final VoidCallback onImportUrl;
  final VoidCallback onImportFile;
  final Widget Function(List<T> items, int index) itemBuilder;
  final ReorderCallback onReorder;

  const ResourceListPage({
    super.key,
    required this.title,
    required this.loadingTag,
    required this.state,
    required this.nullStatus,
    this.createLabel,
    this.onCreate,
    required this.onImportUrl,
    required this.onImportFile,
    required this.itemBuilder,
    required this.onReorder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final items = state.value ?? const [];
    return Scaffold(
      title: title,
      canSort: items.length > 1,
      isLoading: ref.watch(loadingProvider(loadingTag)),
      actions: [
        PopupAnchor(
          targetBuilder: (open) => IconButton(
            tooltip: appLocalizations.add,
            onPressed: open,
            icon: const GlyphIcon(AppGlyphs.addCircle),
          ),
          popupBuilder: (_) => PopupMenu(
            items: [
              if (onCreate != null)
                PopupMenuItem(
                  glyph: AppGlyphs.compose,
                  label: createLabel ?? appLocalizations.startFromScratch,
                  onPressed: onCreate,
                ),
              PopupMenuItem(
                glyph: AppGlyphs.cloudDownload,
                label: appLocalizations.importUrl,
                onPressed: onImportUrl,
              ),
              PopupMenuItem(
                glyph: AppGlyphs.importFile,
                label: appLocalizations.importFile,
                onPressed: onImportFile,
              ),
            ],
          ),
        ),
      ],
      body: NullStatusSwitcher(
        isLoading: state.isUnread,
        isEmpty: items.isEmpty,
        nullStatus: state.failureStatus(context) ?? nullStatus,
        child: PrismReorderableListView(
          padding: context.listInsets.page(
            top: context.contentTopPadding,
            bottom: 16 + context.bottomInset,
          ),
          itemCount: items.length,
          itemBuilder: (_, index) => itemBuilder(items, index),
          proxyDecorator: (_, index, animation) =>
              commonProxyDecorator(itemBuilder(items, index), index, animation),
          onReorderItem: onReorder,
        ),
      ),
    );
  }
}
