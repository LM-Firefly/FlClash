part of 'on_demand.dart';

String _actionLabel(BuildContext context, OnDemandAction action) =>
    switch (action) {
      OnDemandAction.run => context.appLocalizations.onDemandRun,
      OnDemandAction.pause => context.appLocalizations.onDemandPause,
    };

class _ActionButtons extends StatelessWidget {
  const _ActionButtons({required this.action, required this.onChanged});

  static const _height = 44.0;
  static const _inner = 10.0;

  final OnDemandAction action;
  final ValueChanged<OnDemandAction> onChanged;

  @override
  Widget build(BuildContext context) {
    final style = AppTextStyle.subheadline.of(context, emphasized: true);
    final background =
        InputDecorationTheme.of(context).fillColor ??
        context.raisedSurfaceLevel.colorOf(context.colorScheme);
    return ConnectedButtonGroup(
      children: [
        for (final item in OnDemandAction.values)
          Expanded(
            child: ConnectedButton(
              selected: item == action,
              first: item == OnDemandAction.values.first,
              last: item == OnDemandAction.values.last,
              outer: _height / 2,
              inner: _inner,
              background: background,
              semanticLabel: _actionLabel(context, item),
              onTap: () => onChanged(item),
              builder: (foreground) => ConstrainedBox(
                constraints: const BoxConstraints(minHeight: _height),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _inner),
                  child: Center(
                    heightFactor: 1,
                    child: Text(
                      _actionLabel(context, item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.copyWith(color: foreground),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CurrentNetworkCard extends ConsumerWidget {
  const _CurrentNetworkCard();

  static const _discSize = 48.0;
  static const _wideButtonsWidth = 240.0;

  void _set(WidgetRef ref, CurrentNetwork network, OnDemandAction action) {
    final resumed =
        ref.read(onDemandSettingProvider).enable &&
        ref.read(runStateProvider).resumed;
    ref
        .read(onDemandSettingProvider.notifier)
        .update((state) => state.setActionOn(network, action));
    if (resumed && action == OnDemandAction.pause) {
      final setup = ref.read(setupActionProvider.notifier);
      unawaited(globalState.safeRun(() => setup.resume(on: false)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final network = ref.watch(
      runStateProvider.select((state) => state.network),
    );
    final action = network == null
        ? null
        : ref.watch(
            onDemandSettingProvider.select((state) => state.actionOn(network)),
          );
    final started = ref.watch(isStartProvider);
    final enable = ref.watch(
      onDemandSettingProvider.select((state) => state.enable),
    );
    // An extension tells of the network only while it runs on demand.
    if (network == null && !(enable && started)) {
      return const SizedBox.shrink();
    }
    final paused = ref.watch(runPausedProvider);
    final running = ref.watch(runActiveProvider);
    final status = !started
        ? appLocalizations.notRunning
        : paused
        ? appLocalizations.suspended
        : ref.watch(runStateProvider.select((state) => state.resumed))
        ? appLocalizations.resumedOnce
        : appLocalizations.running;
    final disc = Builder(
      builder: (context) => Container(
        width: _discSize,
        height: _discSize,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: running
              ? colorScheme.primary
              : context.raisedSurfaceLevel.next.colorOf(colorScheme),
          shape: AppShape.circle,
        ),
        child: GlyphIcon(
          network?.glyph ?? AppGlyphs.wifiOff,
          fill: 1,
          color: running ? colorScheme.onPrimary : colorScheme.onSurfaceVariant,
        ),
      ),
    );
    final summary = Row(
      spacing: 14,
      children: [
        disc,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(
                network == null
                    ? appLocalizations.noNetwork
                    : network.labelOf(context) ?? appLocalizations.network,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.title3.of(context, emphasized: true),
              ),
              Text(
                status,
                style: AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
    final buttons = network == null || action == null
        ? null
        : Builder(
            builder: (_) => _ActionButtons(
              action: action,
              onChanged: (action) => _set(ref, network, action),
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ListSectionGap(),
        Card(
          shape: AppShape.all(AppCorner.listGroup),
          padding: const EdgeInsets.all(16),
          child: context.isMobileView
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [summary, ?buttons],
                )
              : Row(
                  spacing: 16,
                  children: [
                    Expanded(child: summary),
                    if (buttons != null)
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: _wideButtonsWidth,
                        ),
                        child: IntrinsicWidth(child: buttons),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _PermissionPrompt extends StatelessWidget {
  const _PermissionPrompt({required this.always, required this.onPressed});

  final bool always;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              GlyphIcon(AppGlyphs.warning, color: colorScheme.warning),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      appLocalizations.wifiNameUnknown,
                      style: AppTextStyle.headline.of(context),
                    ),
                    Text(
                      always
                          ? appLocalizations.wifiNameUnknownAlwaysDesc
                          : appLocalizations.wifiNameUnknownDesc,
                      style: AppTextStyle.subheadline
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ElasticButton(
            child: FilledButton(
              onPressed: onPressed,
              child: Text(appLocalizations.authorize),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddWifiDialog extends StatefulWidget {
  const _AddWifiDialog({
    required this.ssid,
    required this.taken,
    required this.onAdd,
  });

  final String ssid;
  final Set<String> taken;
  final ValueChanged<String> onAdd;

  @override
  State<_AddWifiDialog> createState() => _AddWifiDialogState();
}

class _AddWifiDialogState extends State<_AddWifiDialog> {
  static const _maxLength = 32;

  final _formKey = GlobalKey<FormState>();
  late final _ssid = TextEditingController(text: widget.ssid);

  @override
  void dispose() {
    _ssid.dispose();
    super.dispose();
  }

  String? _validate(String? value) {
    final appLocalizations = context.appLocalizations;
    if (value == null || value.isEmpty) {
      return appLocalizations.emptyTip(appLocalizations.wifiName);
    }
    return widget.taken.contains(value)
        ? appLocalizations.existsTip(appLocalizations.wifiName)
        : null;
  }

  void _submit() {
    if (_formKey.currentState?.validate() != true) {
      return;
    }
    widget.onAdd(_ssid.text);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return AlertDialog(
      title: appLocalizations.addWifi,
      hasFields: true,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(appLocalizations.cancel),
        ),
        TextButton(onPressed: _submit, child: Text(appLocalizations.add)),
      ],
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: TextFormField(
          controller: _ssid,
          autofocus: widget.ssid.isEmpty,
          autocorrect: false,
          textInputAction: TextInputAction.done,
          inputFormatters: [LengthLimitingTextInputFormatter(_maxLength)],
          decoration: InputDecoration(hintText: appLocalizations.wifiName),
          validator: _validate,
          onFieldSubmitted: (_) => _submit(),
        ),
      ),
    );
  }
}

extension _OnDemandIn on OnDemand {
  /// The setting [network] goes by, null when none can be told to be its own.
  OnDemandAction? actionOn(CurrentNetwork network) => switch (network.kind) {
    NetworkKind.wifi when network.ssid == null && networks.isNotEmpty => null,
    NetworkKind.wifi => named(network.ssid)?.action ?? wifi,
    NetworkKind.cellular => cellular,
    NetworkKind.ethernet => ethernet,
    NetworkKind.other => null,
  };

  OnDemand setActionOn(CurrentNetwork network, OnDemandAction action) =>
      switch (network.kind) {
        NetworkKind.wifi => switch (network.ssid) {
          final ssid? => setNamed(ssid, action),
          null => copyWith(wifi: action),
        },
        NetworkKind.cellular => copyWith(cellular: action),
        NetworkKind.ethernet => copyWith(ethernet: action),
        NetworkKind.other => this,
      };
}

extension CurrentNetworkView on CurrentNetwork {
  String? labelOf(BuildContext context) => switch (kind) {
    NetworkKind.wifi => ssid ?? 'Wi-Fi',
    NetworkKind.cellular => context.appLocalizations.cellularNetwork,
    NetworkKind.ethernet => context.appLocalizations.wiredNetwork,
    NetworkKind.other => null,
  };

  Glyph get glyph => switch (kind) {
    NetworkKind.wifi => AppGlyphs.wifi,
    NetworkKind.cellular => AppGlyphs.cellular,
    NetworkKind.ethernet => AppGlyphs.ethernet,
    NetworkKind.other => AppGlyphs.connections,
  };
}
