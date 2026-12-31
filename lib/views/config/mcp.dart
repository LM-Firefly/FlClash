part of 'cli_and_ai.dart';

TextStyle _mono(BuildContext context) =>
    context.listSubtitleStyle.toJetBrainsMono;

void _editMcp(WidgetRef ref, Mcp Function(Mcp state) edit) =>
    ref.read(mcpSettingProvider.notifier).update(edit);

class _FaultIcon extends StatelessWidget {
  const _FaultIcon(this.reason, {this.onOpenSettings, this.edgeInset = 0});

  final String reason;

  /// What the control after it leaves blank on its own.
  final double edgeInset;

  /// Where the user can put it right.
  final VoidCallback? onOpenSettings;

  static const _visibleGap = 12.0;

  Future<void> _explain(BuildContext context) async {
    final message = TextSpan(text: reason);
    final onOpenSettings = this.onOpenSettings;
    if (onOpenSettings == null) {
      return dialogs.showAlert(message: message);
    }
    final isAgreed = await dialogs.showMessage(
      message: message,
      confirmText: context.appLocalizations.settings,
    );
    if (isAgreed == true) {
      onOpenSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = IconTheme.of(context).size ?? Glyph.size;
    final side = size + 2 * IconButton.edgeInsetOf(context, glyphSize: size);
    final inkInset = listLeadingGlyphInkInset * size / Glyph.size;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        end: _visibleGap - inkInset - edgeInset,
      ),
      child: IconButton(
        tooltip: reason,
        icon: GlyphIcon(AppGlyphs.error, color: context.colorScheme.warning),
        style: ButtonStyle(
          padding: EdgeInsetsDirectional.only(start: side - size),
          minimumSize: Size.square(side),
          tapTargetSize: TapTargetSize.shrinkWrap,
        ),
        onPressed: () => unawaited(_explain(context)),
      ),
    );
  }
}

class _FaultToggle extends StatelessWidget {
  const _FaultToggle({
    required this.title,
    required this.value,
    required this.onChanged,
    required this.fault,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;
  final _FaultIcon? fault;

  @override
  Widget build(BuildContext context) {
    final insets = context.listInsets;
    final fault = this.fault;
    if (fault == null) {
      return ListItem.toggle(
        title: Text(title),
        value: value,
        onChanged: onChanged,
      );
    }
    return ListItem(
      title: Text(title),
      padding: EdgeInsetsDirectional.only(
        start: insets.leading,
        end: insets.trailing - Switch.edgeInset,
      ),
      onTap: () => onChanged(!value),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          fault,
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _McpSection extends ConsumerWidget {
  const _McpSection({
    required this.isDenied,
    required this.onEnabled,
    required this.onLanAllowed,
    required this.onOpenSettings,
  });

  final bool isDenied;
  final ValueChanged<bool> onEnabled;
  final ValueChanged<bool> onLanAllowed;
  final VoidCallback onOpenSettings;

  _FaultIcon? _fault(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    if (isDenied) {
      return _FaultIcon(
        l.mcpPermissionDenied,
        edgeInset: Switch.edgeInset,
        onOpenSettings: onOpenSettings,
      );
    }
    final ip = ref.watch(localIpProvider);
    if (ip != null && ip.isNotEmpty) {
      return null;
    }
    return _FaultIcon(
      system.isDesktop ? l.mcpNoLanAddressHere : l.mcpNoLanAddress,
      edgeInset: Switch.edgeInset,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final mcp = ref.watch(mcpSettingProvider);
    return generateSection(
      title: l.connection,
      footer: [
        if (system.hasTunnelExtension) l.mcpNeedsVpn,
        if (mcp.allowLan)
          l.mcpLanNote
        else if (!mcp.allowTailscale)
          l.mcpLocalNote,
        if (system.isDesktop) l.mcpKeepsOn,
      ].join('\n'),
      items: [
        ListItem.toggle(
          title: const Text('MCP'),
          value: mcp.enable,
          onChanged: onEnabled,
        ),
        _FaultToggle(
          title: l.mcpAllowLan,
          value: mcp.allowLan,
          onChanged: onLanAllowed,
          fault: mcp.enable && mcp.allowLan ? _fault(context, ref) : null,
        ),
        if (mcp.enable) const _TokenItem(),
        const _McpPortItem(),
      ],
    );
  }
}

class _TokenItem extends ConsumerStatefulWidget {
  const _TokenItem();

  @override
  ConsumerState<_TokenItem> createState() => _TokenItemState();
}

class _TokenItemState extends ConsumerState<_TokenItem> {
  bool _isShown = false;

  Future<void> _regenerate() async {
    final l = context.appLocalizations;
    final isAgreed = await dialogs.showMessage(
      context: context,
      title: l.regenerateToken,
      message: TextSpan(text: l.regenerateTokenTip),
      confirmText: l.regenerateToken,
      destructive: true,
    );
    if (isAgreed == true && mounted) {
      // The host makes one where there is none.
      _editMcp(ref, (state) => state.copyWith(token: ''));
    }
  }

  PopupMenu _menu(String token) {
    final l = context.appLocalizations;
    return PopupMenu(
      items: [
        PopupMenuItem(
          glyph: AppGlyphs.copy,
          label: l.copy,
          onPressed: () => unawaited(dialogs.copy(token)),
        ),
        PopupMenuItem(
          glyph: _isShown ? AppGlyphs.eyeOff : AppGlyphs.eye,
          label: _isShown ? l.hide : l.show,
          onPressed: () => setState(() => _isShown = !_isShown),
        ),
        PopupMenuItem(
          glyph: AppGlyphs.refresh,
          label: l.regenerateToken,
          danger: true,
          onPressed: () => unawaited(_regenerate()),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final token = ref.watch(mcpSettingProvider.select((state) => state.token));
    PopupOpen? openMenu;
    return ListItem(
      title: Text(context.appLocalizations.token),
      subtitle: _isShown ? Text(token, style: _mono(context)) : null,
      onTap: () => openMenu?.call(),
      trailing: PopupAnchor(
        bare: true,
        targetBuilder: (open) {
          openMenu = open;
          return Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              if (!_isShown)
                ExcludeSemantics(
                  child: Text('••••••••', style: context.listValueStyle),
                ),
              GlyphIcon(
                AppGlyphs.picker,
                size: 18,
                color: context.colorScheme.onSurfaceVariant,
              ),
            ],
          );
        },
        popupBuilder: (_) => _menu(token),
      ),
    );
  }
}

class _McpPortItem extends ConsumerWidget {
  const _McpPortItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final port = ref.watch(mcpSettingProvider.select((state) => state.port));
    final isOn = ref.watch(mcpSettingProvider.select((state) => state.enable));
    final fault = isOn ? ref.watch(mcpFaultStateProvider) : null;
    return ListItem.input(
      title: Text(l.port),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (fault != null)
            _FaultIcon(switch (fault) {
              McpFault.portTaken => l.portTaken(port),
              McpFault.other => l.portNotOpened(port),
            }),
          Text('$port', style: context.listValueStyle),
        ],
      ),
      dialogTitle: l.port,
      value: '$port',
      maxLength: TextInputLimits.port,
      keyboardType: TextInputType.number,
      resetValue: '$defaultMcpPort',
      validator: (text) =>
          numberError(l, text, label: l.port, min: minMcpPort, max: maxMcpPort),
      onChanged: (text) {
        final input = int.tryParse(text?.trim() ?? '');
        if (input != null && context.mounted) {
          _editMcp(ref, (state) => state.copyWith(port: input));
        }
      },
    );
  }
}

class _McpTailscaleSection extends ConsumerWidget {
  const _McpTailscaleSection();

  String? _fault(BuildContext context, TailnetPhase phase) {
    final l = context.appLocalizations;
    return switch (phase) {
      TailnetPhase.off => l.mcpTailscaleOff,
      TailnetPhase.needsLogin => l.mcpTailscaleNeedsLogin,
      TailnetPhase.needsApproval => l.mcpTailscaleNeedsApproval,
      TailnetPhase.failed => l.mcpTailscaleFailed,
      TailnetPhase.idle ||
      TailnetPhase.connecting ||
      TailnetPhase.suspended ||
      TailnetPhase.connected => null,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (isOn, isAllowed) = ref.watch(
      mcpSettingProvider.select(
        (state) => (state.enable, state.allowTailscale),
      ),
    );
    final fault = isOn && isAllowed
        ? _fault(context, ref.watch(tailnetPhaseProvider))
        : null;
    return generateSection(
      title: 'Tailscale',
      items: [
        _FaultToggle(
          title: context.appLocalizations.mcpAllowTailscale,
          value: isAllowed,
          onChanged: (value) =>
              _editMcp(ref, (state) => state.copyWith(allowTailscale: value)),
          fault: fault == null
              ? null
              : _FaultIcon(fault, edgeInset: Switch.edgeInset),
        ),
      ],
    );
  }
}

class _McpTrustSection extends ConsumerWidget {
  const _McpTrustSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    return generateSection(
      title: l.privacy,
      footer: system.hasTunnelExtension ? l.mcpNoteTunnel : l.mcpNote,
      items: [
        ListItem.toggle(
          title: Text(l.trustedSource),
          subtitle: Text(l.trustedSourceDesc),
          value: ref.watch(
            mcpSettingProvider.select((state) => state.allowEditing),
          ),
          onChanged: (value) =>
              _editMcp(ref, (state) => state.copyWith(allowEditing: value)),
        ),
      ],
    );
  }
}

class _McpMoreSection extends ConsumerWidget {
  const _McpMoreSection({required this.isDenied});

  final bool isDenied;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOn = ref.watch(mcpSettingProvider.select((state) => state.enable));
    return generateSection(
      items: [
        if (isOn)
          ListItem(
            title: Text(context.appLocalizations.mcpConnect),
            trailing: const GlyphIcon(AppGlyphs.chevronForward),
            onTap: () => unawaited(
              showNestedSheet<void>(
                context,
                builder: (_) => _McpConnectView(isDenied: isDenied),
              ),
            ),
          ),
        const McpCallsEntry(),
      ],
    );
  }
}
