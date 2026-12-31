import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' hide context;

typedef _RemoteResources = ({
  List<IconSet> iconSets,
  List<ClashProvider> ruleProviders,
  List<Script> scripts,
  List<MitmModule> modules,
  Object? error,
});

const _RemoteResources _noResources = (
  iconSets: <IconSet>[],
  ruleProviders: <ClashProvider>[],
  scripts: <Script>[],
  modules: <MitmModule>[],
  error: null,
);

class ResourcesView extends ConsumerStatefulWidget {
  const ResourcesView({super.key});

  @override
  ConsumerState<ResourcesView> createState() => _ResourcesViewState();
}

class _ResourcesViewState extends ConsumerState<ResourcesView> {
  _RemoteResources? _resources;
  var _loading = false;
  var _fileInfos = <String, FileInfo?>{};

  @override
  void initState() {
    super.initState();
    ref.listenManual(iconSetsProvider, (_, _) => _refreshResources());
    ref.listenManual(clashProvidersProvider, (_, _) => _refreshResources());
    ref.listenManual(scriptsProvider, (_, _) => _refreshResources());
    ref.listenManual(mitmModulesProvider, (_, _) => _refreshResources());
    // An update can rewrite a file and leave its row as it was.
    ref.listenManual(updatingKeysProvider, (previous, next) {
      final ended = previous?.difference(next) ?? const {};
      _readFiles((key, _) => ended.contains(key));
    });
    _refreshResources();
  }

  /// Not by their futures, which a failed read holds until its retries end.
  bool get _isRead => [
    ref.read(iconSetsProvider),
    ref.read(clashProvidersProvider),
    ref.read(scriptsProvider),
    ref.read(mitmModulesProvider),
  ].every((state) => state.hasValue || state.hasError);

  Future<void> _load() async {
    final resources = _readResources();
    if (resources.error case final error?) {
      commonPrint.log(
        'The resources were not read: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
    final fileInfos = await _loadFileInfos(
      resources,
    ).catchError((Object _) => const <String, FileInfo?>{});
    if (!mounted) {
      return;
    }
    setState(() {
      _resources = _readResources();
      _fileInfos = {...fileInfos, ..._fileInfos};
    });
    _readFiles((key, _) => !_fileInfos.containsKey(key));
  }

  void _readFiles(bool Function(String key, Object source) isStale) {
    final resources = _readResources();
    for (final type in GeoResource.values) {
      if (isStale(type.updatingKey, type)) {
        _readFile(type.updatingKey, _geoFileInfo(type));
      }
    }
    for (final provider in resources.ruleProviders) {
      if (isStale(provider.updatingKey, provider)) {
        _readFile(provider.updatingKey, provider.fileInfo);
      }
    }
    for (final script in resources.scripts) {
      if (isStale(script.updatingKey, script)) {
        _readFile(script.updatingKey, script.fileInfo);
      }
    }
  }

  Future<void> _readFile(String key, Future<FileInfo?> reading) async {
    final fileInfo = await reading.catchError((Object _) => null);
    if (mounted) {
      setState(() => _fileInfos[key] = fileInfo);
    }
  }

  _RemoteResources _readResources() => (
    iconSets: [
      for (final iconSet in ref.read(iconSetsProvider).value ?? <IconSet>[])
        if (iconSet.isRemote) iconSet,
    ],
    ruleProviders: [
      for (final provider
          in ref.read(clashProvidersProvider).value ?? <ClashProvider>[])
        if (provider.isRemote) provider,
    ],
    scripts: [
      for (final script in ref.read(scriptsProvider).value ?? <Script>[])
        if (script.url != null) script,
    ],
    modules: [
      for (final module
          in ref.read(mitmModulesProvider).value ?? <MitmModule>[])
        if (module.isRemote) module,
    ],
    error:
        ref.read(iconSetsProvider).error ??
        ref.read(clashProvidersProvider).error ??
        ref.read(scriptsProvider).error ??
        ref.read(mitmModulesProvider).error,
  );

  void _refreshResources() {
    if (_resources case final previous?) {
      setState(() => _resources = _readResources());
      final known = <Object>{
        ...GeoResource.values,
        ...previous.ruleProviders,
        ...previous.scripts,
      };
      _readFiles((_, source) => !known.contains(source));
    } else if (!_loading && _isRead) {
      _loading = true;
      unawaited(_load());
    }
  }

  Future<void> _updateAll() async {
    final failures = await globalState.safeRun(
      ref.read(resourcesActionProvider.notifier).updateAll,
    );
    dialogs.showFailures(failures ?? []);
  }

  Future<void> _updateInterval() async {
    final appLocalizations = context.appLocalizations;
    final updateInterval = ref.read(patchClashConfigProvider).geoUpdateInterval;
    final value = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: appLocalizations.resourceUpdateInterval,
        value: updateInterval.toString(),
        suffixText: appLocalizations.hours,
        keyboardType: TextInputType.number,
        inputFormatters: TextInputLimits.digitsOnly(
          TextInputLimits.geoUpdateInterval,
        ),
        validator: (value) {
          if (value == null || value.isEmpty) {
            return appLocalizations.emptyTip(
              appLocalizations.resourceUpdateInterval,
            );
          }
          final interval = int.tryParse(value);
          if (interval == null) {
            return appLocalizations.numberTip(
              appLocalizations.resourceUpdateInterval,
            );
          }
          if (interval <= 0) {
            return appLocalizations.resourceUpdateIntervalTip;
          }
          return null;
        },
      ),
    );
    final interval = int.tryParse(value ?? '');
    if (interval == null || interval <= 0 || !mounted) {
      return;
    }
    ref
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(geoUpdateInterval: interval));
  }

  void _updateAutoUpdate(bool value) {
    ref
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(geoAutoUpdate: value));
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final autoUpdate = ref.watch(
      patchClashConfigProvider.select((state) => state.geoAutoUpdate),
    );
    final updateInterval = ref.watch(
      patchClashConfigProvider.select((state) => state.geoUpdateInterval),
    );
    final resources = _resources;
    final (:iconSets, :ruleProviders, :scripts, :modules, :error) =
        resources ?? _noResources;
    final resourceKeys = [
      for (final geoResource in GeoResource.values) geoResource.updatingKey,
      for (final iconSet in iconSets) iconSet.updatingKey,
      for (final provider in ruleProviders) provider.updatingKey,
      for (final script in scripts) script.updatingKey,
      for (final module in modules) module.updatingKey,
    ];
    final isUpdating = ref.watch(
      updatingKeysProvider.select((keys) => resourceKeys.any(keys.contains)),
    );

    return Scaffold(
      title: appLocalizations.resources,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.sync,
          tooltip: appLocalizations.update,
          isLoading: isUpdating,
          onPressed: _updateAll,
        ),
      ],
      body: NullStatusSwitcher(
        isLoading: resources == null,
        child: CustomScrollView(
          key: resourcesStoreKey,
          slivers: [
            SliverSections(
              bottom: 16,
              slivers: [
                if (error != null)
                  SliverToBoxAdapter(
                    child: ErrorBanner(
                      message: userFacingErrorMessage(error, appLocalizations),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: generateSection(
                    items: [
                      ListItem.toggle(
                        title: Text(appLocalizations.autoUpdate),
                        value: autoUpdate,
                        onChanged: _updateAutoUpdate,
                      ),
                      if (autoUpdate)
                        ListItem(
                          title: Text(appLocalizations.resourceUpdateInterval),
                          subtitle: Text(
                            '$updateInterval ${appLocalizations.hours}',
                          ),
                          onTap: _updateInterval,
                        ),
                    ],
                  ),
                ),
                SliverToBoxAdapter(
                  child: generateSection(
                    title: appLocalizations.geoResources,
                    items: [
                      for (final geoResource in GeoResource.values)
                        _GeoResourceItem(geoResource, fileInfos: _fileInfos),
                    ],
                  ),
                ),
                generateSliverSection(
                  title: appLocalizations.iconSets,
                  items: iconSets,
                  itemBuilder: (iconSet) =>
                      _IconSetItem(iconSet, key: ValueKey(iconSet.id)),
                ),
                generateSliverSection(
                  title: appLocalizations.ruleProviders,
                  items: ruleProviders,
                  itemBuilder: (provider) => _RuleProviderItem(
                    provider,
                    fileInfos: _fileInfos,
                    key: ValueKey(provider.id),
                  ),
                ),
                generateSliverSection(
                  title: appLocalizations.script,
                  items: scripts,
                  itemBuilder: (script) => _ScriptItem(
                    script,
                    fileInfos: _fileInfos,
                    key: ValueKey(script.id),
                  ),
                ),
                generateSliverSection(
                  title: appLocalizations.mitmModules,
                  items: modules,
                  itemBuilder: (module) =>
                      _ModuleItem(module, key: ValueKey(module.id)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ResourceItem extends StatelessWidget {
  final String title;
  final String? url;
  final String? chip;
  final DateTime? lastUpdateTime;

  /// Shown in place of when the resource was updated.
  final String? note;
  final bool failed;

  /// Offers the download at the end of the row, in place of [chip].
  final bool missing;
  final bool pending;
  final bool isUpdating;
  final Future<void> Function() onSync;
  final VoidCallback? onEdit;

  const _ResourceItem({
    required this.title,
    required this.url,
    required this.chip,
    required this.lastUpdateTime,
    this.note,
    this.failed = false,
    this.missing = false,
    this.pending = false,
    required this.isUpdating,
    required this.onSync,
    this.onEdit,
  });

  void _sync() {
    globalState.safeRun<void>(onSync, title: title, silence: false);
  }

  List<PopupMenuItem> _menuItems(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final url = this.url;
    return [
      if (!isUpdating)
        PopupMenuItem(
          glyph: AppGlyphs.sync,
          label: appLocalizations.sync,
          onPressed: _sync,
        ),
      if (onEdit != null)
        PopupMenuItem(
          glyph: AppGlyphs.edit,
          label: appLocalizations.edit,
          onPressed: onEdit,
        ),
      if (url != null)
        PopupMenuItem(
          glyph: AppGlyphs.copy,
          label: appLocalizations.copyLink,
          onPressed: () {
            dialogs.copy(url);
          },
        ),
    ];
  }

  bool get _offersSync => !isUpdating && (missing || failed);

  Widget _buildTrailing(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final chip = this.chip;
    final colorScheme = context.colorScheme;
    return AnimatedSwitcher(
      duration: context.motionDuration(commonDuration),
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: AlignmentDirectional.centerEnd,
        children: [...previousChildren, ?currentChild],
      ),
      child: isUpdating
          ? const ActivityIndicator(key: ValueKey('updating'), size: 24)
          : _offersSync
          ? IconButton(
              key: const ValueKey('sync'),
              tooltip: failed
                  ? appLocalizations.retry
                  : appLocalizations.download,
              icon: GlyphIcon(
                failed ? AppGlyphs.refresh : AppGlyphs.cloudDownload,
                color: colorScheme.primary,
              ),
              onPressed: _sync,
            )
          : chip == null
          ? const SizedBox.shrink()
          : TonalChip(
              key: const ValueKey('chip'),
              label: chip,
              color: context.raisedSurfaceLevel.colorOf(colorScheme),
              foregroundColor: colorScheme.onSurfaceVariant,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final subtitleStyle = context.listCaptionStyle;
    final insets = context.listInsets;
    final note = this.note;
    return ContextMenuRegion(
      menuItems: _menuItems(context),
      child: DecorationListItem(
        onPressed: onEdit,
        contentPadding: _offersSync
            ? EdgeInsetsDirectional.only(
                start: insets.leading,
                end: insets.trailing - IconButton.edgeInsetOf(context),
              )
            : null,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: note != null
            ? Text(
                note,
                style: failed
                    ? subtitleStyle.copyWith(color: context.colorScheme.error)
                    : subtitleStyle,
              )
            : lastUpdateTime != null || pending
            ? LastUpdateTimeText(
                lastUpdateDate: lastUpdateTime,
                style: subtitleStyle,
              )
            : Text(context.appLocalizations.unknown, style: subtitleStyle),
        trailing: _buildTrailing(context),
      ),
    );
  }
}

String _geoFileName(GeoResource type) => switch (type) {
  GeoResource.MMDB => MMDB,
  GeoResource.ASN => ASN,
  GeoResource.GEOSITE => GEOSITE,
};

Future<FileInfo?> _geoFileInfo(GeoResource type) async {
  final homePath = await appPath.homeDirPath;
  return File(join(homePath, _geoFileName(type))).getFileInfo();
}

typedef _FileInfoQuery = ({
  String homeDir,
  String providersDir,
  String scriptsDir,
  List<ClashProvider> providers,
  List<int> scriptIds,
});

/// Rule set file names are md5 hashes, so paths are built off the UI isolate
/// along with one stat per file.
Future<Map<String, FileInfo?>> _loadFileInfos(
  _RemoteResources resources,
) async {
  final query = (
    homeDir: await appPath.homeDirPath,
    providersDir: await appPath.ruleProviderCacheDirPath,
    scriptsDir: await appPath.scriptsDirPath,
    providers: resources.ruleProviders,
    scriptIds: [for (final script in resources.scripts) script.id],
  );
  final fileInfos = await _readFileInfosInIsolate(query);
  return Map.fromIterables([
    for (final type in GeoResource.values) type.updatingKey,
    for (final provider in resources.ruleProviders) provider.updatingKey,
    for (final script in resources.scripts) script.updatingKey,
  ], fileInfos);
}

Future<List<FileInfo?>> _readFileInfosInIsolate(_FileInfoQuery query) {
  return Isolate.run(() => _readFileInfos(query));
}

List<FileInfo?> _readFileInfos(_FileInfoQuery query) {
  FileInfo? read(String path) {
    try {
      return File(path).getFileInfoSync();
    } on FileSystemException {
      return null;
    }
  }

  return [
    for (final type in GeoResource.values)
      read(join(query.homeDir, _geoFileName(type))),
    for (final provider in query.providers)
      read(join(query.providersDir, provider.fileName)),
    for (final id in query.scriptIds)
      read(AppPath.scriptPathIn(query.scriptsDir, id.toString())),
  ];
}

class _GeoResourceItem extends ConsumerWidget {
  final GeoResource type;
  final Map<String, FileInfo?> fileInfos;

  const _GeoResourceItem(this.type, {required this.fileInfos});

  Future<void> _updateUrl(
    BuildContext context,
    WidgetRef ref,
    String url,
  ) async {
    final newUrl = await dialogs.showCommonDialog<String>(
      child: UpdateGeoUrlFormDialog(
        title: type.name,
        url: url,
        defaultValue: defaultGeoXUrl[type],
      ),
    );
    if (newUrl != null && newUrl != url && context.mounted) {
      ref
          .read(geoResourceActionProvider.notifier)
          .updateGeoResourceUrl(type, newUrl);
    }
  }

  String? _note(
    AppLocalizations appLocalizations, {
    required bool missing,
    required bool isUpdating,
    required String? failure,
  }) {
    if (failure != null) {
      return missing
          ? appLocalizations.downloadFailedReason(failure)
          : appLocalizations.updateFailedReason(failure);
    }
    if (!missing) {
      return null;
    }
    if (isUpdating) {
      return appLocalizations.mitmResourceFetching;
    }
    return switch (type) {
      GeoResource.ASN => appLocalizations.asnNotDownloaded,
      GeoResource.MMDB ||
      GeoResource.GEOSITE => appLocalizations.geoFileMissing,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUpdating = ref.watch(isUpdatingProvider(type.updatingKey));
    final failure = ref.watch(
      geoFailuresProvider.select((failures) => failures[type]),
    );
    final url = ref.watch(
      patchClashConfigProvider.select((state) => state.geoXUrl[type]),
    );
    final fileInfo = fileInfos[type.updatingKey];
    final pending = !fileInfos.containsKey(type.updatingKey);
    final missing = fileInfo == null && !pending;
    return _ResourceItem(
      title: type.name,
      url: url,
      chip: fileInfo?.size.traffic.show,
      lastUpdateTime: fileInfo?.lastModified,
      note: _note(
        context.appLocalizations,
        missing: missing,
        isUpdating: isUpdating,
        failure: failure,
      ),
      failed: failure != null,
      missing: missing,
      pending: pending,
      isUpdating: isUpdating,
      onSync: () =>
          ref.read(geoResourceActionProvider.notifier).updateGeoResource(type),
      onEdit: url == null ? null : () => _updateUrl(context, ref, url),
    );
  }
}

class _IconSetItem extends ConsumerWidget {
  final IconSet iconSet;

  const _IconSetItem(this.iconSet, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _ResourceItem(
      title: iconSet.name,
      url: iconSet.url,
      chip: iconSet.icons.length.compact,
      lastUpdateTime: iconSet.lastUpdateTime,
      isUpdating: ref.watch(isUpdatingProvider(iconSet.updatingKey)),
      onSync: () => ref.read(iconSetsActionProvider.notifier).sync(iconSet),
    );
  }
}

class _RuleProviderItem extends ConsumerWidget {
  final ClashProvider provider;
  final Map<String, FileInfo?> fileInfos;

  const _RuleProviderItem(this.provider, {required this.fileInfos, super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUpdating = ref.watch(isUpdatingProvider(provider.updatingKey));
    final fileInfo = fileInfos[provider.updatingKey];
    return _ResourceItem(
      title: provider.label,
      url: provider.url,
      chip: fileInfo?.size.traffic.show,
      lastUpdateTime: fileInfo?.lastModified,
      pending: !fileInfos.containsKey(provider.updatingKey),
      isUpdating: isUpdating,
      onSync: () => ref
          .read(resourcesActionProvider.notifier)
          .updateRuleProvider(provider),
    );
  }
}

class _ScriptItem extends ConsumerWidget {
  final Script script;
  final Map<String, FileInfo?> fileInfos;

  const _ScriptItem(this.script, {required this.fileInfos, super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUpdating = ref.watch(isUpdatingProvider(script.updatingKey));
    return _ResourceItem(
      title: script.label,
      url: script.url,
      chip: fileInfos[script.updatingKey]?.size.traffic.show,
      lastUpdateTime: script.lastUpdateTime,
      isUpdating: isUpdating,
      onSync: () =>
          ref.read(scriptsActionProvider.notifier).updateScript(script),
    );
  }
}

class _ModuleItem extends ConsumerWidget {
  final MitmModule module;

  const _ModuleItem(this.module, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _ResourceItem(
      title: module.name,
      url: module.url,
      chip: null,
      lastUpdateTime: module.lastUpdateTime,
      isUpdating: ref.watch(isUpdatingProvider(module.updatingKey)),
      onSync: () async {
        final updated = await ref
            .read(mitmModulesActionProvider.notifier)
            .updateModule(module);
        if (context.mounted) {
          await offerMitmModule(ref, updated);
        }
      },
    );
  }
}

class UpdateGeoUrlFormDialog extends StatelessWidget {
  final String title;
  final String url;
  final String? defaultValue;

  const UpdateGeoUrlFormDialog({
    super.key,
    required this.title,
    required this.url,
    this.defaultValue,
  });

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return InputDialog(
      autovalidateMode: AutovalidateMode.onUserInteraction,
      title: title,
      value: url,
      resetValue: defaultValue,
      keyboardType: TextInputType.url,
      inputFormatters: TextInputLimits.limit(TextInputLimits.url),
      validator: (value) {
        if (value == null || value.isEmpty) {
          return appLocalizations.emptyTip('').trim();
        }
        if (!value.isUrl) {
          return appLocalizations.urlTip('').trim();
        }
        return null;
      },
    );
  }
}
