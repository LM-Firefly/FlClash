part of 'cli_and_ai.dart';

enum _Client { claude, codex, other }

enum _Computer {
  mac('macOS'),
  linux('Linux'),
  windows('Windows');

  const _Computer(this.label);

  final String label;
}

enum _Place { tailscale, lan, device }

typedef _Address = ({_Place place, String ip});

_Computer get _thisComputer => system.isWindows
    ? _Computer.windows
    : system.isLinux
    ? _Computer.linux
    : _Computer.mac;

String get _name => switch (system.hostKind) {
  HostKind.desktop => 'flc-${_thisComputer.name}',
  HostKind.tunnelExtension => system.isOhos ? 'flc-harmony' : 'flc-ios',
  HostKind.android => 'flc-android',
};

/// Those that work now, the one to offer first in front: an assistant is
/// mostly on a computer, which may be this one.
List<_Address> _addresses(WidgetRef ref, {required bool isDenied}) {
  final mcp = ref.watch(mcpSettingProvider);
  final lan = ref.watch(localIpProvider);
  final isJoined = ref.watch(tailnetPhaseProvider) == TailnetPhase.connected;
  final own = ref.watch(tailnetStatusProvider).current?.own;
  final tailnet = own?.addrs.where((ip) => !ip.contains(':')).firstOrNull;
  final addresses = <_Address>[
    if (mcp.allowTailscale && isJoined && tailnet != null)
      (place: _Place.tailscale, ip: tailnet),
    if (mcp.allowLan && !isDenied && lan != null && lan.isNotEmpty)
      (place: _Place.lan, ip: lan),
    (place: _Place.device, ip: '127.0.0.1'),
  ];
  return system.isDesktop ? addresses.reversed.toList() : addresses;
}

class _CopyItem extends StatelessWidget {
  const _CopyItem({required this.title, this.subtitle, required this.text});

  /// A command, which is its own title.
  _CopyItem.command(BuildContext context, this.text)
    : title = Text(text, style: _mono(context)),
      subtitle = null;

  final Widget title;
  final Widget? subtitle;
  final String text;

  @override
  Widget build(BuildContext context) => ListItem(
    title: title,
    subtitle: subtitle,
    trailing: const GlyphIcon(AppGlyphs.copy),
    onTap: () => unawaited(dialogs.copy(text)),
  );
}

class _McpConnectView extends ConsumerStatefulWidget {
  const _McpConnectView({required this.isDenied});

  final bool isDenied;

  @override
  ConsumerState<_McpConnectView> createState() => _McpConnectViewState();
}

class _McpConnectViewState extends ConsumerState<_McpConnectView> {
  _Client _client = _Client.claude;
  _Computer _picked = _thisComputer;
  _Place? _place;

  String _labelOf(_Client client) => switch (client) {
    _Client.claude => 'Claude Code',
    _Client.codex => 'Codex',
    _Client.other => context.appLocalizations.other,
  };

  String _nameOf(_Place place) => switch (place) {
    _Place.tailscale => 'Tailscale',
    _Place.lan => context.appLocalizations.mcpLan,
    _Place.device => context.appLocalizations.tailnetThisDevice,
  };

  /// Neither the configuration of a client nor the history of a shell gets to hold the token.
  List<Widget> _steps(
    _Computer computer,
    String url,
    String variable,
    String token,
  ) {
    final l = context.appLocalizations;
    final client = _labelOf(_client);
    final isWindows = computer == _Computer.windows;
    return [
      generateSection(
        title: l.mcpSaveToken,
        footer: isWindows ? l.mcpSaveTokenNotePowerShell : l.mcpSaveTokenNote,
        items: [
          _CopyItem.command(
            context,
            isWindows
                ? "setx $variable ([Net.NetworkCredential]::new('', "
                      '(Read-Host Token -AsSecureString)).Password)'
                : "printf 'Token: '; read -rs T; echo; "
                      r'F=~/.${SHELL##*/}rc; touch "$F" && chmod go= "$F" && '
                      'printf "\\nexport $variable=\'%s\'\\n" "\$T" >> "\$F"; '
                      'unset T F',
          ),
          _CopyItem(title: Text(l.copyToken), text: token),
        ],
      ),
      generateSection(
        title: l.mcpAddTo(client),
        footer: isWindows
            ? l.mcpAddToNotePowerShell(client)
            : l.mcpAddToNote(client),
        items: [
          _CopyItem.command(
            context,
            _client == _Client.codex
                ? 'codex mcp add $_name --url "$url" '
                      '--bearer-token-env-var $variable'
                : 'claude mcp add --transport http --scope user $_name "$url" '
                      "--header 'Authorization: Bearer \${$variable}'",
          ),
        ],
      ),
    ];
  }

  Widget _fields(String url, String token) {
    final l = context.appLocalizations;
    return generateSection(
      title: l.mcpByHand,
      items: [
        _CopyItem(
          title: const Text('URL'),
          subtitle: Text(url, style: _mono(context)),
          text: url,
        ),
        ListItem(
          title: Text(l.contentKind),
          trailing: Text('Streamable HTTP', style: context.listValueStyle),
        ),
        _CopyItem(title: const Text('Bearer Token'), text: token),
      ],
    );
  }

  Widget _file(String url, String variable) {
    final l = context.appLocalizations;
    return generateSection(
      title: l.mcpConfigFile,
      footer: l.mcpConfigFileNote,
      items: [
        _CopyItem.command(
          context,
          '{\n  "mcpServers": {\n    "$_name": {\n      "type": "http",\n'
          '      "url": "$url",\n      "headers": {\n'
          '        "Authorization":\n          "Bearer \${$variable}"\n'
          '      }\n    }\n  }\n}',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final mcp = ref.watch(mcpSettingProvider);
    final addresses = _addresses(ref, isDenied: widget.isDenied);
    final address =
        addresses.where((address) => address.place == _place).firstOrNull ??
        addresses.first;
    final isHere = address.place == _Place.device;
    final ip = address.ip.contains(':') ? '[${address.ip}]' : address.ip;
    final url = 'http://$ip:${mcp.port}/mcp';
    final variable = '${_name.toUpperCase().replaceAll('-', '_')}_TOKEN';
    return Scaffold(
      title: l.mcpConnect,
      body: SectionsView(
        bottom: context.listInsets.margin,
        children: [
          SegmentedControl<_Client>(
            segments: [
              for (final client in _Client.values) (client, _labelOf(client)),
            ],
            value: _client,
            onChanged: (client) => setState(() => _client = client),
          ),
          generateSection(
            footer: !isHere
                ? null
                : system.isDesktop || mcp.allowLan || mcp.allowTailscale
                ? l.mcpLocalNote
                : l.mcpOpenUp,
            items: [
              if (addresses.length == 1)
                ListItem(
                  title: Text(l.address),
                  trailing: Text(
                    _nameOf(address.place),
                    style: context.listValueStyle,
                  ),
                )
              else
                ListItem<_Place>.options(
                  title: Text(l.address),
                  options: [for (final address in addresses) address.place],
                  value: address.place,
                  textBuilder: _nameOf,
                  onChanged: (place) => setState(() => _place = place),
                ),
              if (!isHere && _client != _Client.other)
                ListItem<_Computer>.options(
                  title: Text(l.mcpComputer),
                  options: _Computer.values,
                  value: _picked,
                  textBuilder: (computer) => computer.label,
                  onChanged: (computer) => setState(() => _picked = computer),
                ),
            ],
          ),
          if (isHere && !system.isDesktop)
            _fields(url, mcp.token)
          else if (_client == _Client.other) ...[
            _fields(url, mcp.token),
            _file(url, variable),
          ] else
            ..._steps(
              isHere ? _thisComputer : _picked,
              url,
              variable,
              mcp.token,
            ),
        ],
      ),
    );
  }
}
