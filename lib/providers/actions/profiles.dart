part of '../action.dart';

@Riverpod(keepAlive: true)
class ProfilesAction extends _$ProfilesAction {
  CoreController get _core => ref.read(coreHandlerProvider);

  @override
  void build() {
    final loading = loadingProvider(LoadingTag.profilesRefresh);
    ref.listen(
      updatingKeysProvider.select((keys) => keys.contains(allProfilesKey)),
      (_, isUpdating) {
        final refresh = ref.read(loading.notifier);
        isUpdating ? refresh.start() : unawaited(refresh.stop());
      },
    );
  }

  Future<void> deleteProfile(int id) =>
      ref.read(profilesProvider.notifier).del(id);

  Future<String?> validateConfigWithData(List<int> data) =>
      withStagedFile(data, (file) => _refusalOf(host.client.checkConfig(file)));

  Future<void> renameProfile(int id, String label) =>
      ref.read(profilesProvider.notifier).rename(id, label);

  Future<void> _saveFile(Profile profile, Uint8List bytes) {
    final profiles = ref.read(profilesProvider.notifier);
    return withStagedFile(bytes, (file) async {
      final making = host.client.makeConfig(file, profile.ageSecretKey);
      if (await _refusalOf(making) case final issue?) {
        throw MessageException(issue);
      }
      await profiles.save(
        profile.copyWith(lastUpdateDate: DateTime.now()),
        file: file,
      );
    });
  }

  Future<List<Profile>> providerUsers(Profile profile) async {
    if (profile.type == ProfileType.custom) {
      return const [];
    }
    final users = await ref
        .read(clashProvidersActionProvider.notifier)
        .profilesReferencing(ProviderKind.proxy, profile.realLabel);
    return [
      for (final user in users)
        if (user.id != profile.id) user,
    ];
  }

  Future<List<Profile>> proxyUsers(Set<String> names) async {
    final users = await host.client.proxyUsers(names);
    return [
      for (final profile in ref.read(profilesProvider))
        if (users.contains(profile.id)) profile,
    ];
  }

  /// Completes once the entries and groups show what the host made of it.
  Future<void> saveProxyProvider(
    int profileId, {
    String? from,
    required String name,
    required String source,
    required ProxyProviderOptions options,
  }) => ref
      .read(proxyGroupsProvider(profileId).notifier)
      .confirmed(
        HostApi.proxyProvidersSave(
          profile: profileId,
          from: from,
          name: name,
          source: source,
          options: providerOptionsRow(options),
        ),
      );

  Future<void> deleteProxyProvider(int profileId, String name) => ref
      .read(proxyGroupsProvider(profileId).notifier)
      .confirmed(HostApi.proxyProvidersDelete(profile: profileId, name: name));

  /// Also asked for by a hotkey, whose failures come as a notice.
  Future<void> updateProfiles() async =>
      showUpdateFailures(await host.client.updateSubscriptions());

  void showUpdateFailures(List<UpdateFailure> failures) => dialogs.showFailures(
    _failuresOf(failures, {
      for (final profile in ref.read(profilesProvider))
        profile.updatingKey: profile.realLabel,
    }),
  );

  Future<void> saveProfile(Profile profile) =>
      ref.read(profilesProvider.notifier).save(profile);

  Future<void> saveContent(Profile profile, Uint8List bytes) =>
      _saveFile(profile, bytes);

  /// [ifMissing] leaves a profile alone that has its config by now.
  Future<void> updateProfile(Profile profile, {bool ifMissing = false}) async {
    if (ifMissing && await (await profile.file).exists()) return;
    await _landed(host.client.updateResource(ResourceProfile(id: profile.id)));
  }

  Future<void> addProfileFormFile() async {
    final file = await globalState.safeRun(picker.pickFileBytes);
    if (file == null) return;
    globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    ref.read(currentPageLabelProvider.notifier).toProfiles();
    await globalState.loadingRun(
      tag: LoadingTag.profiles,
      () => _withAgeSecretKey(
        Profile.normal(label: file.name),
        (profile) => _saveFile(profile, file.bytes),
      ),
      title: currentAppLocalizations.addProfile,
    );
  }

  Future<int> addCustomProfile(String label) async {
    final profile = Profile.custom(label: label);
    await saveProfile(profile);
    return profile.id;
  }

  /// Null while a list that may hold an edit is not read.
  bool? isUntouched(Profile created) {
    final id = created.id;
    final profile = ref.read(profilesProvider).getProfile(id);
    if (profile == null ||
        profile.label != created.label ||
        profile.overrides != const ProfileOverrides()) {
      return false;
    }
    final lists = [
      ref.read(proxyGroupsProvider(id)).value,
      ref.read(profileRulesProvider(id)).value,
    ];
    if (lists.any((list) => list != null && list.isNotEmpty)) {
      return false;
    }
    return lists.contains(null) ? null : true;
  }

  /// The lists, once read, include the edits still being written.
  Future<void> deleteUntouched(Profile created) async {
    final groups = ref.listen(
      proxyGroupsProvider(created.id).future,
      (_, _) {},
    );
    final rules = ref.listen(
      profileRulesProvider(created.id).future,
      (_, _) {},
    );
    try {
      await (groups.read(), rules.read()).wait;
      if (isUntouched(created) ?? false) {
        await deleteProfile(created.id);
      }
    } catch (error) {
      commonPrint.log(
        'A new profile was kept, as it was not read: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    } finally {
      groups.close();
      rules.close();
    }
  }

  void touchProfile(int id) {
    final profile = ref.read(profilesProvider).getProfile(id);
    if (profile == null) return;
    ref
        .read(profilesProvider.notifier)
        .put(profile.copyWith(lastUpdateDate: DateTime.now()));
  }

  Future<CustomProfileImport> readCustomImport(
    int profileId,
    Uint8List bytes,
  ) async {
    final profiles = ref.read(profilesProvider);
    final (ruleProviders, proxies, groupNames) = await (
      host.client.ruleSets(),
      host.client.customProxies(),
      host.client.proxyGroupNames(except: profileId),
    ).wait;
    final CustomImportApp app = (
      capabilities: ref.read(coreCapabilitiesStateProvider),
      ruleBaseTargets: ref.read(ruleBaseTargetsProvider),
      providerNames: ref.read(appProviderNamesProvider(.proxy)),
      profileLabels: {
        for (final profile in profiles) ...[profile.label, profile.realLabel],
      },
      profileSources: {
        for (final profile in profiles)
          if (profile.type == ProfileType.url)
            (url: profile.url, ageSecretKey: profile.ageSecretKey):
                profile.realLabel,
      },
      ruleProviderLabels: {
        for (final provider in ruleProviders) provider.label,
      },
      ruleProviderSources: {
        for (final provider in ruleProviders)
          if (provider.isRemote)
            (url: provider.url, ageSecretKey: ''): provider.label,
      },
      proxies: [for (final proxy in proxies) proxy.definition],
      groupNames: groupNames,
    );
    final l = currentAppLocalizations;
    try {
      final config = await compute(readCustomProfileImport, (
        bytes: bytes,
        app: app,
      ));
      if (!config.bringsRouting && !config.bringsSettings) {
        final skipped = config.skipped;
        throw MessageException(
          skipped.isEmpty ? l.importConfigInvalid : skippedImportText(skipped),
        );
      }
      return config;
    } on CustomImportException catch (error) {
      final item = error.item;
      throw MessageException(switch (error.issue) {
        CustomImportIssue.unreadable => l.importConfigInvalid,
        CustomImportIssue.ruleType => l.failedItem(item, l.ruleTextInvalid),
        CustomImportIssue.ruleOption => l.failedItem(
          item,
          l.ruleOptionUnsupported(error.detail),
        ),
        CustomImportIssue.ruleSet => l.failedItem(item, l.cannotImport),
        CustomImportIssue.entry => l.failedItem(item, error.detail),
        CustomImportIssue.proxy => l.invalidProxy(item),
        CustomImportIssue.provider => l.invalidProxyProvider(item),
      });
    }
  }

  /// [config] replaces what [profileId] holds. A provider with a URL shows
  /// before it downloads; once all have loaded, answers with what was left out.
  Future<List<String>> importCustomProfile(
    int profileId,
    CustomProfileImport config,
  ) async {
    final proxyProviders = [
      for (final (:label, :url, :ageSecretKey, :content)
          in config.proxyProviders)
        (
          profile: Profile.normal(
            label: label,
            url: url,
          ).copyWith(ageSecretKey: ageSecretKey),
          content: content,
        ),
    ];
    final ruleProviders = [
      for (final (:label, :url, ageSecretKey: _, :content)
          in config.ruleProviders)
        (
          ruleSet: ClashProvider.create(label: label, url: url),
          content: content,
        ),
    ];
    final resources = ref.read(resourcesActionProvider.notifier);
    final ruleSets = ref.read(clashProvidersActionProvider.notifier);
    final profiles = ref.read(profilesProvider.notifier);
    // The inline ones are made first, so that one the Core refuses, or that
    // cannot be written, leaves the profile as it was.
    final undo = <void Function()>[];
    final List<String> unfollowed;
    try {
      for (final (:profile, :content) in proxyProviders) {
        if (profile.url.isNotEmpty) continue;
        await _makeImported(
          profile.realLabel,
          () => _saveFile(profile, utf8.encode(content)),
        );
        undo.add(() => profiles.del(profile.id));
      }
      for (final (:ruleSet, :content) in ruleProviders) {
        if (ruleSet.isRemote) continue;
        await _makeImported(
          ruleSet.label,
          () => ruleSets.add(ruleSet, content: utf8.encode(content)),
        );
        undo.add(
          () => ref.read(clashProvidersProvider.notifier).del(ruleSet.id),
        );
      }
      final proxies = [
        for (final definition in config.proxies)
          CustomProxy.fromDefinition(definition),
      ];
      final ids = <String, int>{};
      for (final proxy in [...await host.client.customProxies(), ...proxies]) {
        ids.putIfAbsent(proxy.name, () => proxy.id);
      }
      final bringsRouting = config.bringsRouting;
      unfollowed = await profiles.import(
        profileId,
        overrides: importedOverridesRow(
          config.overrides.copyWith(
            profileProxies: [
              for (final name in config.profileProxies) ?ids[name],
            ],
          ),
          bringsRouting: bringsRouting,
        ),
        outboundNames: config.outboundNames,
        ruleSetNames: config.ruleSetNames,
        groups: bringsRouting
            ? [
                for (final group in config.proxyGroups)
                  group.copyWith(id: snowflake.id),
              ]
            : null,
        rules: bringsRouting
            ? [for (final rule in config.rules) rule.copyWith(id: snowflake.id)]
            : null,
        subscriptions: [
          for (final (:profile, content: _) in proxyProviders)
            if (profile.url.isNotEmpty) profile,
        ],
        ruleSets: [
          for (final (:ruleSet, content: _) in ruleProviders)
            if (ruleSet.isRemote) ruleSet,
        ],
        proxies: proxies,
      );
    } catch (_) {
      for (final remove in undo) {
        remove();
      }
      rethrow;
    }
    await globalState.batchRun(
      [
        for (final (:profile, content: _) in proxyProviders)
          if (profile.url.isNotEmpty)
            (
              label: profile.realLabel,
              load: () => updateProfile(profile, ifMissing: true),
            ),
        for (final (:ruleSet, content: _) in ruleProviders)
          if (ruleSet.isRemote)
            (
              label: ruleSet.label,
              load: () => resources.updateRuleProvider(ruleSet),
            ),
      ],
      (item) => item.load(),
      labelOf: (item) => item.label,
      concurrency: maxConcurrentImports,
      tag: null,
    );
    return [...unfollowed, ...config.skipped];
  }

  Future<void> _makeImported(String label, Future<void> Function() work) async {
    try {
      await work();
    } catch (error) {
      throw MessageException(
        currentAppLocalizations.failedItem(label, compactError(error)),
      );
    }
  }

  void _showProfiles() {
    if (globalState.navigatorKey.currentState?.canPop() ?? false) {
      globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    ref.read(currentPageLabelProvider.notifier).value = PageLabel.profiles;
  }

  Future<void> addProfileFromLink(
    String link, {
    String? label,
    String ageSecretKey = '',
  }) async {
    _showProfiles();
    final systemAction = ref.read(systemActionProvider.notifier);
    if (!await systemAction.allowsLocalNetwork([link])) return;
    await globalState.loadingRun(
      tag: LoadingTag.profiles,
      () => link.isShareLink
          ? _fromShareLinks(Profile.normal(label: label), [link])
          : _withAgeSecretKey(
              Profile.normal(
                label: label,
                url: link,
              ).copyWith(ageSecretKey: ageSecretKey),
              _download,
            ),
      title: currentAppLocalizations.addProfile,
    );
  }

  /// Ids are taken up front so the list keeps the order of [links]; the share
  /// links among them make up one profile, in the place of the first.
  Future<void> addProfilesFromLinks(List<String> links) async {
    _showProfiles();
    final localAllowed = await ref
        .read(systemActionProvider.notifier)
        .allowsLocalNetwork(links);
    final shareLinks = [
      for (final link in links)
        if (link.isShareLink) link,
    ];
    await globalState.batchRun(
      [
        for (final link in links)
          if (!link.isShareLink)
            (profile: Profile.normal(url: link), shareLinks: const <String>[])
          else if (link == shareLinks.first)
            (profile: Profile.normal(), shareLinks: shareLinks),
      ],
      (item) async {
        if (!localAllowed && item.profile.url.isLocalNetworkUrl) return;
        await (item.shareLinks.isEmpty
            ? _download(item.profile)
            : _fromShareLinks(item.profile, item.shareLinks));
      },
      concurrency: maxConcurrentImports,
      tag: LoadingTag.profiles,
    );
  }

  Future<void> _download(Profile profile) async {
    await _untilCoreSettles();
    await _landed(host.client.addSubscription(profile));
  }

  /// A link may be what opened the app, whose Core is then still to connect.
  Future<void> _untilCoreSettles() async {
    final settled = Completer<void>();
    final status = ref.listen(coreStatusProvider, (_, next) {
      if (next != CoreStatus.connecting && !settled.isCompleted) {
        settled.complete();
      }
    }, fireImmediately: true);
    await settled.future;
    status.close();
  }

  Future<void> _withAgeSecretKey(
    Profile profile,
    Future<void> Function(Profile profile) save,
  ) async {
    String? refusalOf(Object error) {
      if (!_refusesAgeKey(error)) return null;
      commonPrint.log(compactError(error), logLevel: LogLevel.warning);
      return userFacingErrorMessage(error, currentAppLocalizations);
    }

    try {
      return await save(profile);
    } catch (error) {
      final refusal = refusalOf(error);
      if (refusal == null && error is! AgeSecretKeyRequiredException) rethrow;
      final saved = await dialogs.showAgeSecretKeyInput(
        value: profile.ageSecretKey,
        refusal: refusal,
        save: (key) => save(profile.copyWith(ageSecretKey: key)),
        refusalOf: refusalOf,
      );
      if (saved == null) rethrow;
      return saved();
    }
  }

  Future<void> _fromShareLinks(Profile profile, List<String> links) async {
    final appLocalizations = currentAppLocalizations;
    final decoded = await _core.decodeShareLinks(links);
    final taken = {...reservedCustomProxyNames};
    final proxies = <Map<String, dynamic>>[];
    for (final (index, definitions) in decoded.indexed) {
      if (definitions.isEmpty) {
        throw MessageException(
          links.length == 1
              ? appLocalizations.shareLinksInvalid
              : appLocalizations.shareLinkUnreadable(links[index]),
        );
      }
      for (final definition in definitions) {
        final name = freeProxyName(linkProxyName(definition), taken);
        proxies.add({...definition, 'name': name});
      }
    }
    final first = proxies.first['name'] as String;
    final label = proxies.length == 1
        ? first
        : appLocalizations.proxiesProfileLabel(first, proxies.length);
    final config = await encodeYamlTask({'proxies': proxies});
    return _saveFile(
      profile.copyWith(label: profile.label.takeFirstValid([label])),
      utf8.encode(config),
    );
  }

  Future<void> addProfileFormQrCode() async {
    final url = await globalState.safeRun(picker.pickerConfigQRCode);
    if (url == null) return;
    unawaited(addProfileFromLink(url));
  }
}
