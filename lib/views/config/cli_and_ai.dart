import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/asking.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/host/host_client.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'mcp_calls.dart';

part 'cli.dart';
part 'mcp.dart';
part 'mcp_connect.dart';

String get _title => system.isDesktop ? 'CLI & AI' : 'MCP';

class CliAndAiEntry extends StatelessWidget {
  const CliAndAiEntry({super.key});

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: GlyphIcon(
        system.isDesktop ? AppGlyphs.terminal : AppGlyphs.sparkle,
      ),
      title: Text(_title),
      widget: const CliAndAiView(),
    );
  }
}

class CliAndAiView extends ConsumerStatefulWidget {
  const CliAndAiView({super.key});

  @override
  ConsumerState<CliAndAiView> createState() => _CliAndAiViewState();
}

class _CliAndAiViewState extends ConsumerState<CliAndAiView> {
  late final AppLifecycleListener _lifecycle;
  bool _isAsking = false;
  bool _isDenied = false;
  bool _isInSettings = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _leaveSettings);
    unawaited(_check());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<bool> _ask({String? refusal}) async {
    _isAsking = true;
    try {
      final action = ref.read(systemActionProvider.notifier);
      final isGranted = await (refusal == null
          ? action.requestLocalNetworkPermission()
          : action.ensureLocalNetworkPermission(refusal: refusal));
      if (mounted) {
        setState(() => _isDenied = !isGranted);
      }
      return isGranted;
    } finally {
      _isAsking = false;
    }
  }

  /// The system has no way to look without asking.
  Future<void> _check() async {
    final mcp = ref.read(mcpSettingProvider);
    if (!_isAsking && mcp.enable && mcp.allowLan) {
      await _ask();
    }
  }

  void _openSettings() {
    _isInSettings = true;
    unawaited(ref.read(systemActionProvider.notifier).openAppSettings());
  }

  /// A resume by itself asks nothing, as the system's own prompt causes one.
  void _leaveSettings() {
    if (_isInSettings) {
      _isInSettings = false;
      unawaited(_check());
    }
  }

  void _enable(bool value) {
    _editMcp(ref, (state) => state.copyWith(enable: value));
    unawaited(_check());
  }

  Future<void> _allowLan(bool value) async {
    if (value) {
      final refusal = context.appLocalizations.mcpLanRefused;
      if (_isAsking || !await _ask(refusal: refusal) || !mounted) {
        return;
      }
    }
    _editMcp(ref, (state) => state.copyWith(allowLan: value));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      title: _title,
      body: SectionsView(
        bottom: context.listInsets.margin,
        children: [
          if (system.isDesktop) const _CliSection(),
          _McpSection(
            isDenied: _isDenied,
            onEnabled: _enable,
            onLanAllowed: (value) => unawaited(_allowLan(value)),
            onOpenSettings: _openSettings,
          ),
          const _McpTailscaleSection(),
          const _McpTrustSection(),
          _McpMoreSection(isDenied: _isDenied),
        ],
      ),
    );
  }
}
