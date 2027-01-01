part of '../action.dart';

@Riverpod(keepAlive: true)
class MitmModulesAction extends _$MitmModulesAction {
  final _writes = SerialTaskScheduler();

  @override
  void build() {}

  Future<MitmModule> addFromUrl(String url, String userAgent) => _added(
    _new(
      url,
      url: url,
    ).copyWith(userAgent: userAgent.isEmpty ? null : userAgent),
  );

  Future<MitmModule> addFromFile(List<int> bytes, String fileName) =>
      withStagedFile(
        bytes,
        (file) => _added(_new(basenameWithoutExtension(fileName)), file: file),
      );

  Future<MitmModule> _added(MitmModule module, {String? file}) async {
    await _landed(host.client.addModule(module, file: file));
    return await storedMitmModule(module.id) ?? module;
  }

  MitmModule _new(String name, {String? url}) => MitmModule(
    id: snowflake.id,
    name: name,
    url: url,
    lastUpdateTime: DateTime.now(),
  );

  Future<MitmModule> create(String text) async {
    final module = _new(currentAppLocalizations.mitmModule);
    final content = await readMitmModule(ref, module, text);
    final added = await _writes.run(() async {
      if (!ref.mounted) return null;
      return withStagedFile(
        utf8.encode(text),
        (file) => ref
            .read(mitmModulesProvider.notifier)
            .addFirst(_describedBy(content, module), file: file),
      );
    });
    return added ?? module;
  }

  Future<MitmModule?> edit(MitmModule module, String text) async {
    final content = await readMitmModule(ref, module, text);
    return _writes.run(() async {
      final current = await _current(module);
      if (current == null) return null;
      return withStagedFile(
        utf8.encode(text),
        (file) => ref
            .read(mitmModulesProvider.notifier)
            .reread(
              _describedBy(content, current),
              previous: current,
              file: file,
            ),
      );
    });
  }

  /// False as well where no Core reads [text].
  Future<bool> isStashOverride(MitmModule module, String text) async {
    try {
      return (await readMitmModule(ref, module, text)).read.format == 'stash';
    } catch (_) {
      return false;
    }
  }

  Future<MitmModule?> updateModule(MitmModule module) =>
      _fetched(module, host.client.updateResource);

  Future<MitmModule?> changeUrl(
    MitmModule module,
    String url,
    String userAgent,
  ) => _fetched(
    module,
    (resource) => host.client.moveResource(resource, url, userAgent: userAgent),
  );

  /// Null when [module] was deleted, moved or edited during the download.
  Future<MitmModule?> _fetched(
    MitmModule module,
    Future<void> Function(Resource resource) fetch,
  ) async => await _landed(fetch(ResourceModule(id: module.id)))
      ? storedMitmModule(module.id)
      : null;

  Future<MitmModule?> _change(
    MitmModule module,
    MitmModule Function(MitmModule) change,
  ) => _writes.run(() async {
    final current = await _current(module);
    if (current == null) return null;
    final changed = change(current);
    if (changed != current) {
      await ref
          .read(mitmModulesProvider.notifier)
          .change(changed, previous: current);
    }
    return changed;
  });

  Future<MitmModule?> turnOnWithoutPrompt(MitmModule module) =>
      _change(module, (current) => current.copyWith(enabled: true));

  Future<bool> recordConsent(MitmModule module, {required bool agreed}) async {
    final saved = await _change(
      module,
      (current) => current.copyWith(enabled: agreed, accepted: agreed),
    );
    return saved != null;
  }

  Future<void> turnOff(MitmModule module) => _change(
    module,
    (current) =>
        current.copyWith(enabled: false, accepted: current.accepted ?? false),
  );

  Future<MitmModule?> setArguments(
    MitmModule module,
    Map<String, String> arguments,
  ) async {
    final text = await mitmModuleText(module);
    if (text == null) return null;
    final set = Map<String, String>.unmodifiable(arguments);
    final details = await readMitmModule(
      ref,
      module.copyWith(arguments: set),
      text,
    );
    return _writes.run(() async {
      final current = await _current(module);
      if (current == null) return null;
      final read = _asking(details, current.copyWith(arguments: set));
      return read == current
          ? current
          : ref
                .read(mitmModulesProvider.notifier)
                .reread(read, previous: current);
    });
  }

  Future<void> attach(MitmModule module, String fileName, List<int> bytes) =>
      _writes.run(() async {
        if (bytes.length > maxMitmResourceSize) {
          throw MessageException(
            currentAppLocalizations.mitmFileTooLarge(maxMitmResourceSize >> 20),
          );
        }
        final current = await _current(module);
        if (current == null) return;
        final name = mitmResourceName(fileName, bytes);
        await withStagedFile(
          bytes,
          (file) => ref
              .read(mitmModulesProvider.notifier)
              .attach(current, fileName, name: name, file: file),
        );
      });

  Future<void> fetchResources(int id, {String? url}) async {
    await host.client.refetchModule(id, url: url);
    if (ref.mounted) {
      ref.invalidate(mitmModuleStatusProvider);
    }
  }

  Future<void> detach(MitmModule module, String fileName) =>
      _writes.run(() async {
        final current = await _current(module);
        if (current == null) return;
        final resources = {...current.resources}..remove(fileName);
        await ref
            .read(mitmModulesProvider.notifier)
            .change(current.copyWith(resources: resources), previous: current);
      });

  Future<void> deleteModule(MitmModule module) => _writes.run(() async {
    if (await _current(module) == null) return;
    await ref.read(mitmModulesProvider.notifier).del(module.id);
  });

  Future<MitmModule?> _current(MitmModule module) async {
    final row = await storedMitmModule(module.id);
    return ref.mounted && row?.url == module.url ? row : null;
  }

  MitmModule _describedBy(MitmModuleDetails content, MitmModule module) =>
      _asking(content, module).copyWith(
        name: content.read.meta.name ?? module.name,
        description: content.read.meta.desc ?? '',
        system: content.read.meta.system,
        icon: content.read.meta.icon ?? '',
        resources: mitmAttachments(module),
        lastUpdateTime: DateTime.now(),
      );

  MitmModule _asking(MitmModuleDetails content, MitmModule module) =>
      module.copyWith(
        scripts: content.read.declaredScripts.length,
        asksConsent: content.read.asksConsent,
      );
}
