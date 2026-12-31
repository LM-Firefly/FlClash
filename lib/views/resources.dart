import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/host/run.dart';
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

  /// Of an update that ended, whose rows wait to show what it brought.
  final _reading = <String>{};
  var _isSeen = true;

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
      if (ended.isEmpty) {
        return;
      }
      setState(
        () => _readFiles((key, _) {
          final isStale = ended.contains(key);
          if (isStale) {
            _reading.add(key);
          }
          return isStale;
        }),
      );
    });
    _refreshResources();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isSeen = TickerMode.valuesOf(context).enabled;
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
      setState(() {
        _fileInfos[key] = fileInfo;
        _reading.remove(key);
      });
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
    if (failures != null && failures.isNotEmpty) {
      dialogs.showFailureCount(failures);
    }
  }

  /// A failure shows in the row, and in a banner once the page is out of sight.
  Future<void> _update(
    String key,
    String label,
    Future<void> Function() ask,
  ) async {
    final action = ref.read(resourcesActionProvider.notifier);
    final failures = await globalState.safeRun(
      () => action.failuresOf(key, label, ask),
      title: label,
      silence: false,
    );
    if (!mounted || !_isSeen) {
      dialogs.showFailures(failures ?? []);
    }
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
                        _GeoResourceItem(
                          geoResource,
                          fileInfos: _fileInfos,
                          reading: _reading,
                        ),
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
                    reading: _reading,
                    key: ValueKey(provider.id),
                  ),
                ),
                generateSliverSection(
                  title: appLocalizations.script,
                  items: scripts,
                  itemBuilder: (script) => _ScriptItem(
                    script,
                    fileInfos: _fileInfos,
                    reading: _reading,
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

class _ResourceItem extends ConsumerStatefulWidget {
  final String updatingKey;
  final String title;
  final String? url;
  final String? chip;
  final DateTime? lastUpdateTime;

  /// Why there is no file, whose download the row offers in place of [chip].
  final String? missing;
  final bool pending;
  final bool isUpdating;
  final Future<void> Function() onSync;
  final VoidCallback? onEdit;

  const _ResourceItem({
    required this.updatingKey,
    required this.title,
    required this.url,
    required this.chip,
    required this.lastUpdateTime,
    this.missing,
    this.pending = false,
    required this.isUpdating,
    required this.onSync,
    this.onEdit,
  });

  @override
  ConsumerState<_ResourceItem> createState() => _ResourceItemState();
}

class _ResourceItemState extends ConsumerState<_ResourceItem> {
  /// An update that ends at once would only flash.
  static const _leastUpdating = Duration(milliseconds: 600);

  Timer? _least;

  bool get _isUpdating => widget.isUpdating || _least != null;

  @override
  void initState() {
    super.initState();
    if (widget.isUpdating) {
      _holdUpdating();
    }
  }

  @override
  void didUpdateWidget(_ResourceItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isUpdating && !oldWidget.isUpdating) {
      _holdUpdating();
    }
  }

  void _holdUpdating() {
    _least?.cancel();
    _least = Timer(_leastUpdating, () => setState(() => _least = null));
  }

  @override
  void dispose() {
    _least?.cancel();
    super.dispose();
  }

  void _sync() {
    setState(_holdUpdating);
    final page = context.findAncestorStateOfType<_ResourcesViewState>();
    page?._update(widget.updatingKey, widget.title, widget.onSync);
  }

  Future<void> _showFailure(UpdateFailure failure) async {
    final appLocalizations = context.appLocalizations;
    final retries = await dialogs.showMessage(
      title: widget.title,
      message: TextSpan(
        text: userFacingErrorMessage(
          resourceError(failure.error),
          appLocalizations,
        ),
      ),
      confirmText: appLocalizations.retry,
    );
    if (retries == true && mounted) {
      _sync();
    }
  }

  List<PopupMenuItem> _menuItems() {
    final appLocalizations = context.appLocalizations;
    final url = widget.url;
    return [
      if (!_isUpdating)
        PopupMenuItem(
          glyph: AppGlyphs.sync,
          label: appLocalizations.sync,
          onPressed: _sync,
        ),
      if (widget.onEdit != null)
        PopupMenuItem(
          glyph: AppGlyphs.edit,
          label: appLocalizations.edit,
          onPressed: widget.onEdit,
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

  Widget _switched(AlignmentDirectional alignment, Widget child) {
    return AnimatedSwitcher(
      duration: context.motionDuration(midDuration),
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: alignment,
        children: [...previousChildren, ?currentChild],
      ),
      child: child,
    );
  }

  Widget _buildTrailing({required bool failed}) {
    final appLocalizations = context.appLocalizations;
    final chip = widget.chip;
    final colorScheme = context.colorScheme;
    // The row ends where the button does, so nothing moves as it comes and goes.
    final inset = EdgeInsetsDirectional.only(
      end: IconButton.edgeInsetOf(context),
    );
    return _switched(
      AlignmentDirectional.centerEnd,
      _isUpdating
          ? Padding(
              key: const ValueKey('updating'),
              padding: inset,
              child: const ActivityIndicator(size: 24),
            )
          : failed || widget.missing != null
          ? IconButton(
              key: ValueKey(failed ? 'retry' : 'download'),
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
          : Padding(
              key: const ValueKey('chip'),
              padding: inset,
              child: TonalChip(
                label: chip,
                color: context.raisedSurfaceLevel.colorOf(colorScheme),
                foregroundColor: colorScheme.onSurfaceVariant,
              ),
            ),
    );
  }

  Widget _buildSubtitle({required bool failed}) {
    final appLocalizations = context.appLocalizations;
    final style = context.listCaptionStyle;
    final lastUpdateTime = widget.lastUpdateTime;
    final (key, text) = _isUpdating
        ? ('updating', appLocalizations.mitmModuleUpdating)
        : failed
        ? ('failed', appLocalizations.updateFailedTap)
        : ('at rest', widget.missing);
    return _switched(
      AlignmentDirectional.centerStart,
      DefaultTextStyle.merge(
        key: ValueKey(key),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        child: text == null && (lastUpdateTime != null || widget.pending)
            ? LastUpdateTimeText(lastUpdateDate: lastUpdateTime, style: style)
            : Text(
                text ?? appLocalizations.unknown,
                style: failed && !_isUpdating
                    ? style.copyWith(color: context.colorScheme.error)
                    : style,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final failure = ref.watch(
      updateFailuresProvider.select((failures) => failures[widget.updatingKey]),
    );
    final insets = context.listInsets;
    return ContextMenuRegion(
      menuItems: _menuItems(),
      child: DecorationListItem(
        onPressed: failure == null || _isUpdating
            ? widget.onEdit
            : () => _showFailure(failure),
        contentPadding: EdgeInsetsDirectional.only(
          start: insets.leading,
          end: insets.trailing - IconButton.edgeInsetOf(context),
        ),
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: _buildSubtitle(failed: failure != null),
        trailing: _buildTrailing(failed: failure != null),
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
  final Set<String> reading;

  const _GeoResourceItem(
    this.type, {
    required this.fileInfos,
    required this.reading,
  });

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final key = type.updatingKey;
    final isUpdating = ref.watch(isUpdatingProvider(key));
    final url = ref.watch(
      patchClashConfigProvider.select((state) => state.geoXUrl[type]),
    );
    final fileInfo = fileInfos[key];
    final pending = !fileInfos.containsKey(key);
    return _ResourceItem(
      updatingKey: key,
      title: type.name,
      url: url,
      chip: fileInfo?.size.traffic.show,
      lastUpdateTime: fileInfo?.lastModified,
      missing: fileInfo != null || pending
          ? null
          : type == GeoResource.ASN
          ? appLocalizations.asnNotDownloaded
          : appLocalizations.geoFileMissing,
      pending: pending,
      isUpdating: isUpdating || reading.contains(key),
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
      updatingKey: iconSet.updatingKey,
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
  final Set<String> reading;

  const _RuleProviderItem(
    this.provider, {
    required this.fileInfos,
    required this.reading,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = provider.updatingKey;
    final isUpdating = ref.watch(isUpdatingProvider(key));
    final fileInfo = fileInfos[key];
    return _ResourceItem(
      updatingKey: key,
      title: provider.label,
      url: provider.url,
      chip: fileInfo?.size.traffic.show,
      lastUpdateTime: fileInfo?.lastModified,
      pending: !fileInfos.containsKey(key),
      isUpdating: isUpdating || reading.contains(key),
      onSync: () => ref
          .read(resourcesActionProvider.notifier)
          .updateRuleProvider(provider),
    );
  }
}

class _ScriptItem extends ConsumerWidget {
  final Script script;
  final Map<String, FileInfo?> fileInfos;
  final Set<String> reading;

  const _ScriptItem(
    this.script, {
    required this.fileInfos,
    required this.reading,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = script.updatingKey;
    final isUpdating = ref.watch(isUpdatingProvider(key));
    return _ResourceItem(
      updatingKey: key,
      title: script.label,
      url: script.url,
      chip: fileInfos[key]?.size.traffic.show,
      lastUpdateTime: script.lastUpdateTime,
      isUpdating: isUpdating || reading.contains(key),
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
      updatingKey: module.updatingKey,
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
