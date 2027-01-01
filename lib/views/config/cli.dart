part of 'cli_and_ai.dart';

/// Where `~/.local/bin` is not in PATH.
const _shellLine = r'export PATH="$HOME/.local/bin:$PATH"';

class _CliSection extends StatefulWidget {
  const _CliSection();

  @override
  State<_CliSection> createState() => _CliSectionState();
}

class _CliSectionState extends State<_CliSection> {
  CliInstall? _found;
  bool _isChanging = false;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  Future<void> _check() async {
    final found = await globalState.safeRun(
      () => host.client.send(HostApi.cliCheck()),
    );
    if (mounted && found != null) {
      setState(() => _found = found);
    }
  }

  Future<void> _change(String title, HostCall<CliInstall> call) async {
    setState(() => _isChanging = true);
    final before = _found?.state;
    final found = await globalState.loadingRun(
      () => sendAsking(call),
      title: title,
      tag: null,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _isChanging = false;
      _found = found ?? _found;
    });
    if (before == CliState.absent && found?.state == CliState.installed) {
      final note = system.isWindows
          ? context.appLocalizations.cliReopenTerminal
          : null;
      if (note != null || found!.unlisted) {
        await _tell(note, needsPath: found!.unlisted);
      }
    }
  }

  Future<bool> _tell(
    String? text, {
    bool needsPath = false,
    String? action,
    bool destructive = false,
  }) async {
    final isAgreed = await dialogs.showCommonDialog<bool>(
      context: context,
      keepsOpen: false,
      child: _CliDialog(
        text: text,
        needsPath: needsPath,
        action: action,
        destructive: destructive,
      ),
    );
    return isAgreed == true && mounted;
  }

  Future<void> _open(CliInstall found) async {
    final l = context.appLocalizations;
    switch (found.state) {
      case CliState.absent:
        if (await _tell(l.cliInstallTip(found.path), action: l.install)) {
          await _change(l.install, HostApi.cliInstall());
        }
      case CliState.installed:
        final isAgreed = await _tell(
          l.cliRemoveTip(found.path),
          needsPath: found.unlisted,
          action: l.remove,
          destructive: true,
        );
        if (isAgreed) {
          await _change(l.remove, HostApi.cliRemove());
        }
      case CliState.packaged:
        await _tell(l.cliPackaged(found.path));
      case CliState.taken:
        await _tell(l.cliNameTaken(found.path));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final found = _found;
    return generateSection(
      items: [
        ListItem(
          title: const Text('CLI'),
          trailing: found == null
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Text(switch (found.state) {
                      CliState.absent || CliState.taken => l.notInstalled,
                      CliState.packaged || CliState.installed => l.installed,
                    }, style: context.listValueStyle),
                    const GlyphIcon(AppGlyphs.chevronForward),
                  ],
                ),
          onTap: found == null || _isChanging
              ? null
              : () => unawaited(_open(found)),
        ),
      ],
    );
  }
}

class _CliDialog extends StatelessWidget {
  const _CliDialog({
    required this.text,
    required this.needsPath,
    required this.action,
    required this.destructive,
  });

  final String? text;

  /// Whether to give the line that puts `flc` into PATH.
  final bool needsPath;

  /// What the user may agree to. Without one there is nothing to decide.
  final String? action;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return AlertDialog(
      title: 'CLI',
      destructive: destructive,
      actions: [
        if (action != null)
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(action != null),
          child: Text(action ?? l.confirm),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          if (text case final text?) Text(text),
          if (needsPath) ...[
            Text(l.cliAddToPath),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: SelectableText(_shellLine, style: _mono(context)),
                ),
                IconButton(
                  tooltip: l.copy,
                  icon: const GlyphIcon(AppGlyphs.copy),
                  onPressed: () => unawaited(dialogs.copy(_shellLine)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
