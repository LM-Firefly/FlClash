import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/custom/members.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void showProxyProviderForm(
  BuildContext context, {
  required int profileId,
  String? from,
  required String name,
  required ProxyProviderOptions options,
}) {
  showNestedFormSheet<(String, ProxyProviderOptions)>(
    context: context,
    profileId: profileId,
    overrides: [
      proxyProviderNameProvider.overrideWithBuild((_, _) => name),
      proxyProviderOptionsProvider.overrideWithBuild((_, _) => options),
    ],
    currentOf: (ref) => (
      ref.read(proxyProviderNameProvider),
      ref.read(proxyProviderOptionsProvider),
    ),
    formBuilder: (_) => _ProxyProviderForm(profileId: profileId, from: from),
  );
}

/// Whether it asked and deleted.
Future<bool> askToDeleteProxyProvider(
  BuildContext context,
  WidgetRef ref,
  int profileId,
  String name,
) async {
  final l10n = context.appLocalizations;
  final actions = ref.read(profilesActionProvider.notifier);
  final confirmed = await dialogs.confirmDelete(
    l10n.confirmDeleteProxyProvider(name),
  );
  if (!confirmed) {
    return false;
  }
  final deleted = await globalState.safeRun(() async {
    await actions.deleteProxyProvider(profileId, name);
    return true;
  });
  return deleted == true;
}

/// What a provider leaves to the core until it is added, starting from the
/// core's own default; an override starts from the value it is added to set.
enum _ProviderOption {
  url,
  interval,
  timeout,
  lazy,
  expectedStatus,
  additionalPrefix,
  additionalSuffix,
  udp,
  skipCertVerify,
  ipVersion;

  String label(AppLocalizations l) => switch (this) {
    url => l.testUrl,
    interval => l.testInterval,
    timeout => l.timeout,
    lazy => l.testWhenUsed,
    expectedStatus => l.expectedStatus,
    additionalPrefix => l.additionalPrefix,
    additionalSuffix => l.additionalSuffix,
    udp => 'UDP',
    skipCertVerify => l.skipCertVerify,
    ipVersion => l.ipVersion,
  };

  String section(AppLocalizations l) => switch (this) {
    url || interval || timeout || lazy || expectedStatus => l.healthCheck,
    additionalPrefix || additionalSuffix => l.name,
    udp || skipCertVerify || ipVersion => l.connection,
  };

  bool isSetIn(ProxyProviderOptions options) => switch (this) {
    url => options.healthCheck.url != null,
    interval => options.healthCheck.interval != null,
    timeout => options.healthCheck.timeout != null,
    lazy => options.healthCheck.lazy != null,
    expectedStatus => options.healthCheck.expectedStatus != null,
    additionalPrefix => options.proxyOverride.additionalPrefix != null,
    additionalSuffix => options.proxyOverride.additionalSuffix != null,
    udp => options.proxyOverride.udp != null,
    skipCertVerify => options.proxyOverride.skipCertVerify != null,
    ipVersion => options.proxyOverride.ipVersion != null,
  };

  ProxyProviderOptions reset(ProxyProviderOptions options) => switch (this) {
    url => options.copyWith.healthCheck(url: defaultTestUrl),
    interval => options.copyWith.healthCheck(interval: 300),
    timeout => options.copyWith.healthCheck(timeout: 5000),
    lazy => options.copyWith.healthCheck(lazy: true),
    udp => options.copyWith.proxyOverride(udp: true),
    skipCertVerify => options.copyWith.proxyOverride(skipCertVerify: true),
    ipVersion => options.copyWith.proxyOverride(ipVersion: IpVersion.dual),
    expectedStatus => options.copyWith.healthCheck(expectedStatus: ''),
    additionalPrefix => options.copyWith.proxyOverride(additionalPrefix: ''),
    additionalSuffix => options.copyWith.proxyOverride(additionalSuffix: ''),
  };

  ProxyProviderOptions clear(ProxyProviderOptions options) => switch (this) {
    url => options.copyWith.healthCheck(url: null),
    interval => options.copyWith.healthCheck(interval: null),
    timeout => options.copyWith.healthCheck(timeout: null),
    lazy => options.copyWith.healthCheck(lazy: null),
    expectedStatus => options.copyWith.healthCheck(expectedStatus: null),
    additionalPrefix => options.copyWith.proxyOverride(additionalPrefix: null),
    additionalSuffix => options.copyWith.proxyOverride(additionalSuffix: null),
    udp => options.copyWith.proxyOverride(udp: null),
    skipCertVerify => options.copyWith.proxyOverride(skipCertVerify: null),
    ipVersion => options.copyWith.proxyOverride(ipVersion: null),
  };
}

class _ProxyProviderForm extends ConsumerStatefulWidget {
  final int profileId;

  /// Its name as stored, null for a new one.
  final String? from;

  const _ProxyProviderForm({required this.profileId, required this.from});

  @override
  ConsumerState<_ProxyProviderForm> createState() => _ProxyProviderFormState();
}

class _ProxyProviderFormState extends ConsumerState<_ProxyProviderForm> {
  late Set<_ProviderOption> _shown;

  /// While the host is asked the form takes no input. It stays set once saved, as
  /// the list it then finds its name in is its own.
  var _saving = false;

  @override
  void initState() {
    super.initState();
    final options = ref.read(proxyProviderOptionsProvider);
    _shown = {
      for (final option in _ProviderOption.values)
        if (option.isSetIn(options)) option,
    };
    NestedFormSheet.bindSave(context, _handleSave);
  }

  String? _nameProblem(
    String name,
    List<ListedProxyProvider> providers,
    List<ProxyGroup> groups,
  ) {
    final l10n = context.appLocalizations;
    if (name.isEmpty) {
      return l10n.customIssueEmptyName;
    }
    if (name == 'default') {
      return l10n.customIssueReservedName(name);
    }
    if (name == widget.from) {
      return null;
    }
    if (providers.any((provider) => provider.name == name)) {
      return l10n.existsTip(l10n.name);
    }
    return groups.any((group) => group.name == name)
        ? l10n.customIssueDuplicateName(name)
        : null;
  }

  Future<void> _handleSave() async {
    // A page over the form would still write to what is being saved.
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (_saving) {
      return;
    }
    final profileId = widget.profileId;
    final name = ref.read(proxyProviderNameProvider).trim();
    final problem = _nameProblem(
      name,
      ref.read(customProxyProvidersProvider(profileId)),
      ref.read(proxyGroupsProvider(profileId)).value ?? const [],
    );
    if (problem != null) {
      return;
    }
    setState(() {
      _saving = true;
    });
    final options = ref.read(proxyProviderOptionsProvider);
    final actions = ref.read(profilesActionProvider.notifier);
    final saved = await globalState.safeRun(() async {
      await actions.saveProxyProvider(
        profileId,
        from: widget.from,
        name: name,
        source: options.source!,
        options: options,
      );
      return true;
    }, silence: false);
    if (!mounted) {
      return;
    }
    if (saved == true) {
      context.safeNestedPop();
    } else {
      setState(() {
        _saving = false;
      });
    }
  }

  Future<void> _handleDelete(String name) async {
    if (_saving) {
      return;
    }
    setState(() {
      _saving = true;
    });
    final deleted = await askToDeleteProxyProvider(
      context,
      ref,
      widget.profileId,
      name,
    );
    if (!mounted) {
      return;
    }
    if (deleted) {
      context.safeNestedPop();
    } else {
      setState(() {
        _saving = false;
      });
    }
  }

  void _update(
    ProxyProviderOptions Function(ProxyProviderOptions options) update,
  ) {
    ref.read(proxyProviderOptionsProvider.notifier).update(update);
  }

  void _handleAddedOption(_ProviderOption option) {
    if (!mounted) {
      return;
    }
    _update(option.reset);
    setState(() {
      _shown = {..._shown, option};
    });
  }

  void _handleRemoveOption(_ProviderOption option) {
    _update(option.clear);
    setState(() {
      _shown = {..._shown}..remove(option);
    });
  }

  Widget _buildTextItem({
    required _ProviderOption option,
    required Widget leading,
    required String? value,
    required int maxLength,
    required ValueChanged<String?> onChanged,
  }) {
    final partOfName =
        option == _ProviderOption.additionalPrefix ||
        option == _ProviderOption.additionalSuffix;
    return FormRow(
      title: option.label(context.appLocalizations),
      leading: leading,
      trailing: FormRowTextField(
        initialValue: value,
        autocorrect: partOfName,
        enableIMEPersonalizedLearning: partOfName,
        inputFormatters: TextInputLimits.limit(maxLength),
        onChanged: (value) => onChanged(value.isEmpty ? null : value),
        hintText: context.appLocalizations.optional,
      ),
    );
  }

  Future<void> _showSources(List<String> sources) async {
    final value = await Navigator.of(context).push(
      PagedSheetRoute(
        builder: (context) => SelectionSheet<String>(
          title: context.appLocalizations.source,
          sections: [SelectionSection(items: sources)],
          labelBuilder: (item) => item,
          selectedOf: (ref) => ref.watch(
            proxyProviderOptionsProvider.select((options) => options.source),
          ),
          onSelected: (item) => Navigator.of(context).pop(item),
        ),
      ),
    );
    if (value == null) {
      return;
    }
    _update((options) => options.copyWith(source: value));
  }

  Future<void> _showIpVersionOptions() async {
    final value = await Navigator.of(context).push(
      PagedSheetRoute(
        builder: (context) => SelectionSheet<IpVersion>(
          title: context.appLocalizations.ipVersion,
          sections: const [SelectionSection(items: IpVersion.values)],
          labelBuilder: (item) => item.value,
          selectedOf: (ref) => ref.watch(
            proxyProviderOptionsProvider.select(
              (options) => options.proxyOverride.ipVersion ?? IpVersion.dual,
            ),
          ),
          onSelected: (item) => Navigator.of(context).pop(item),
        ),
      ),
    );
    if (value == null) {
      return;
    }
    _update((options) => options.copyWith.proxyOverride(ipVersion: value));
  }

  Widget _buildOption(
    _ProviderOption option,
    ProxyProviderOptions options,
    Widget leading,
  ) {
    final title = option.label(context.appLocalizations);
    final healthCheck = options.healthCheck;
    final proxyOverride = options.proxyOverride;
    return switch (option) {
      _ProviderOption.url => _buildTextItem(
        option: option,
        leading: leading,
        value: healthCheck.url,
        maxLength: TextInputLimits.url,
        onChanged: (value) =>
            _update((options) => options.copyWith.healthCheck(url: value)),
      ),
      _ProviderOption.interval => NumberFormRow(
        title: title,
        leading: leading,
        value: healthCheck.interval,
        suffix: 's',
        onChanged: (value) =>
            _update((options) => options.copyWith.healthCheck(interval: value)),
      ),
      _ProviderOption.timeout => NumberFormRow(
        title: title,
        leading: leading,
        value: healthCheck.timeout,
        suffix: 'ms',
        onChanged: (value) =>
            _update((options) => options.copyWith.healthCheck(timeout: value)),
      ),
      _ProviderOption.lazy => SwitchFormRow(
        title: title,
        leading: leading,
        value: healthCheck.lazy ?? true,
        onChanged: (value) =>
            _update((options) => options.copyWith.healthCheck(lazy: value)),
      ),
      _ProviderOption.expectedStatus => _buildTextItem(
        option: option,
        leading: leading,
        value: healthCheck.expectedStatus,
        maxLength: TextInputLimits.status,
        onChanged: (value) => _update(
          (options) => options.copyWith.healthCheck(expectedStatus: value),
        ),
      ),
      _ProviderOption.additionalPrefix => _buildTextItem(
        option: option,
        leading: leading,
        value: proxyOverride.additionalPrefix,
        maxLength: TextInputLimits.proxyName,
        onChanged: (value) => _update(
          (options) => options.copyWith.proxyOverride(additionalPrefix: value),
        ),
      ),
      _ProviderOption.additionalSuffix => _buildTextItem(
        option: option,
        leading: leading,
        value: proxyOverride.additionalSuffix,
        maxLength: TextInputLimits.proxyName,
        onChanged: (value) => _update(
          (options) => options.copyWith.proxyOverride(additionalSuffix: value),
        ),
      ),
      _ProviderOption.udp => SwitchFormRow(
        title: title,
        leading: leading,
        value: proxyOverride.udp ?? true,
        onChanged: (value) =>
            _update((options) => options.copyWith.proxyOverride(udp: value)),
      ),
      _ProviderOption.skipCertVerify => SwitchFormRow(
        title: title,
        leading: leading,
        value: proxyOverride.skipCertVerify ?? true,
        onChanged: (value) => _update(
          (options) => options.copyWith.proxyOverride(skipCertVerify: value),
        ),
      ),
      _ProviderOption.ipVersion => PickerFormRow(
        title: title,
        leading: leading,
        value: (proxyOverride.ipVersion ?? IpVersion.dual).value,
        onPressed: _showIpVersionOptions,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final profileId = widget.profileId;
    final from = widget.from;
    final options = ref.watch(proxyProviderOptionsProvider);
    final name = ref.watch(proxyProviderNameProvider);
    final sources = ref.watch(profileProvidersProvider);
    final providers = ref.watch(customProxyProvidersProvider(profileId));
    final groups =
        ref.watch(proxyGroupsProvider(profileId)).value ?? const <ProxyGroup>[];
    final problem = _saving
        ? null
        : _nameProblem(name.trim(), providers, groups);
    final source = options.source ?? '';
    final sourceGone = !sources.containsKey(source);
    return Scaffold(
      title: from == null
          ? appLocalizations.addProxyProvider
          : appLocalizations.editProxyProvider,
      confirmationAction: customSaveAction(context, onPressed: _handleSave),
      body: IgnorePointer(
        ignoring: _saving,
        child: ExcludeFocus(
          excluding: _saving,
          child: CustomScrollView(
            slivers: [
              SliverSections(
                banner: ErrorBanner(message: problem),
                padded: false,
                slivers: [
                  SliverPadding(
                    padding: context.listInsets.page(),
                    sliver: SliverList.list(
                      children: [
                        generateSection(
                          title: appLocalizations.general,
                          items: [
                            FormRow(
                              invalid: problem != null,
                              title: appLocalizations.name,
                              trailing: FormRowTextField(
                                initialValue: name,
                                keyboardType: TextInputType.name,
                                inputFormatters: TextInputLimits.policyName(
                                  TextInputLimits.name,
                                ),
                                onChanged: (value) =>
                                    ref
                                            .read(
                                              proxyProviderNameProvider
                                                  .notifier,
                                            )
                                            .value =
                                        value,
                                onFieldSubmitted: (_) => _handleSave(),
                              ),
                            ),
                            PickerFormRow(
                              title: appLocalizations.source,
                              value: source,
                              invalid: sourceGone,
                              message: sourceGone
                                  ? appLocalizations.providerSourceMissing
                                  : null,
                              onPressed: () =>
                                  _showSources(sources.keys.toList()),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  SliverPadding(
                    padding: context.listInsets.page(),
                    sliver: const ProxyProviderFiltersSliver(),
                  ),
                  SliverPadding(
                    padding: context.listInsets.page().copyWith(
                      bottom: 20 + context.bottomInset,
                    ),
                    sliver: SliverList.list(
                      children: [
                        OptionalRows(
                          options: _ProviderOption.values,
                          shown: _shown,
                          labelOf: (option) => option.label(appLocalizations),
                          sectionOf: (option) =>
                              option.section(appLocalizations),
                          rowBuilder: (option, leading) =>
                              _buildOption(option, options, leading),
                          onAdded: _handleAddedOption,
                          onRemoved: _handleRemoveOption,
                        ),
                        if (from != null)
                          generateSection(
                            title: appLocalizations.action,
                            items: [
                              FormRow(
                                title: appLocalizations.delete,
                                titleStyle: TextStyle(
                                  color: context.colorScheme.error,
                                ),
                                onPressed: () => _handleDelete(from),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
