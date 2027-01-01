import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'mitm_module_rules.dart';

String _stateOf(
  AppLocalizations appLocalizations,
  MitmModuleResourceStatus resource,
) => switch ((resource.state, resource.error)) {
  (MitmResourceState.ok, _) => appLocalizations.mitmResourceOk,
  (MitmResourceState.fetching, _) => appLocalizations.mitmResourceFetching,
  (MitmResourceState.missing, _) => appLocalizations.mitmResourceMissing,
  (_, MitmFetchFailure(reason: 'http', :final status?)) =>
    appLocalizations.mitmFetchHttp(status),
  (_, MitmFetchFailure(reason: 'dns')) => appLocalizations.mitmFetchDns,
  (_, MitmFetchFailure(reason: 'tls')) => appLocalizations.mitmFetchTls,
  (_, MitmFetchFailure(reason: 'timeout')) => appLocalizations.mitmFetchTimeout,
  (_, MitmFetchFailure(reason: 'connection')) =>
    appLocalizations.mitmFetchConnection,
  _ => appLocalizations.mitmFetchOther,
};

class _FileItem extends ConsumerWidget {
  const _FileItem(this.id, this.resource);

  final int id;
  final MitmModuleResourceStatus resource;

  Future<void> _retry(BuildContext context, WidgetRef ref) async {
    final appLocalizations = context.appLocalizations;
    final action = ref.read(mitmModulesActionProvider.notifier);
    final confirmed = await dialogs.showMessage(
      title: appLocalizations.mitmResources,
      message: TextSpan(
        text: [
          resource.url,
          _stateOf(appLocalizations, resource),
          if (resource.error case MitmFetchFailure(
            :final detail,
          ) when detail.isNotEmpty)
            detail,
        ].join('\n\n'),
      ),
      confirmText: appLocalizations.retry,
    );
    if (confirmed != true) return;
    await globalState.safeRun(
      () => action.fetchResources(id, url: resource.url),
      silence: false,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed = resource.state == MitmResourceState.failed;
    return ListItem(
      leading: GlyphIcon(
        failed ? AppGlyphs.cloudError : AppGlyphs.cloudDownload,
      ),
      title: Text(resource.url, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        _stateOf(context.appLocalizations, resource),
        style: failed ? TextStyle(color: context.colorScheme.error) : null,
      ),
      trailing: resource.state == MitmResourceState.fetching
          ? const ActivityIndicator(size: 24)
          : null,
      onTap: failed ? () => _retry(context, ref) : null,
    );
  }
}

/// The files whose last download failed, and one row that leads to them all.
Widget mitmModuleFilesSection(
  BuildContext context,
  WidgetRef ref,
  MitmModule module,
  List<MitmModuleResourceStatus> resources,
) {
  final appLocalizations = context.appLocalizations;
  final fetching = resources.any(
    (resource) => resource.state == MitmResourceState.fetching,
  );
  return generateSliverSection<MitmModuleResourceStatus?>(
    title: appLocalizations.mitmResources,
    actions: [
      IconButtonData(
        glyph: AppGlyphs.sync,
        tooltip: appLocalizations.mitmResourcesFetch,
        onPressed: () {
          final action = ref.read(mitmModulesActionProvider.notifier);
          globalState.safeRun(
            () => action.fetchResources(module.id),
            title: module.name,
            silence: false,
          );
        },
      ),
    ],
    items: [
      for (final resource in resources)
        if (resource.error != null) resource,
      null,
    ],
    itemBuilder: (resource) => resource != null
        ? _FileItem(module.id, resource)
        : ListItem.open(
            leading: const GlyphIcon(AppGlyphs.cloudDownload),
            title: Text(appLocalizations.mitmAllFiles),
            subtitle: fetching
                ? Text(appLocalizations.mitmResourceFetching)
                : null,
            trailing: MitmCountTrailing(resources.length),
            widget: _FilesView(id: module.id),
          ),
  );
}

class _FilesView extends ConsumerWidget {
  const _FilesView({required this.id});

  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resources =
        ref.watch(mitmModuleStatusProvider).value?['$id']?.resources ??
        const <MitmModuleResourceStatus>[];
    return Scaffold(
      title: context.appLocalizations.mitmResources,
      body: PrismListView(
        padding: context.listInsets.page().copyWith(
          top: context.contentTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        itemCount: resources.length,
        itemBuilder: (_, index) => ItemPositionProvider(
          position: ItemPosition.get(index, resources.length),
          child: _FileItem(id, resources[index]),
        ),
      ),
    );
  }
}
