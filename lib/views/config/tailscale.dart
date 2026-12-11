import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tailscale_devices.dart';

void _updateTailscale(WidgetRef ref, Tailscale Function(Tailscale) update) {
  ref.read(tailscaleSettingProvider.notifier).update(update);
}

ConfigToggleItem _tailscaleToggle({
  required ConfigLabel title,
  required bool Function(Tailscale state) select,
  required Tailscale Function(Tailscale state, bool value) update,
}) {
  return ConfigToggleItem(
    title: title,
    selector: tailscaleSettingProvider.select(select),
    onChanged: (ref, value) =>
        _updateTailscale(ref, (state) => update(state, value)),
  );
}

ConfigTextItem _tailscaleText({
  required ConfigLabel title,
  required String Function(Tailscale state) select,
  required Tailscale Function(Tailscale state, String value) update,
  required ConfigValidator validator,
  TextInputType? keyboardType,
  String? emptyText,
}) {
  return ConfigTextItem(
    title: title,
    selector: tailscaleSettingProvider.select(select),
    onChanged: (ref, value) =>
        _updateTailscale(ref, (state) => update(state, value)),
    allowEmpty: true,
    normalize: (value) => value.trim(),
    keyboardType: keyboardType,
    validator: validator,
    emptyText: emptyText,
  );
}

/// The Core refuses the whole config for any other scheme.
String? validateControlUrl(String? value, AppLocalizations appLocalizations) {
  final uri = Uri.tryParse(value ?? '');
  return uri != null &&
          (uri.isScheme('http') || uri.isScheme('https')) &&
          uri.host.isNotEmpty
      ? null
      : appLocalizations.urlTip(appLocalizations.controlServer);
}

/// The Core asks a running node to move its exit first, so the setting it
/// re-applies afterwards matches the node it already has.
Future<void> _selectExitNode(WidgetRef ref, String exitNode) async {
  if (ref.read(tailnetPhaseProvider) == TailnetPhase.connected) {
    try {
      await ref.read(coreHandlerProvider).api.setExitNode(exitNode);
    } catch (error) {
      dialogs.showBanner(compactError(error), level: BannerLevel.error);
      return;
    }
  }
  if (!ref.context.mounted) {
    return;
  }
  _updateTailscale(ref, (state) => state.copyWith(exitNode: exitNode));
}

class TailscaleEntry extends ConsumerWidget {
  const TailscaleEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(tailnetPhaseProvider);
    return ListItem.open(
      title: Text(context.appLocalizations.tailscale),
      subtitle: Text(phase.label),
      leading: const GlyphIcon(AppGlyphs.computer),
      widget: const TailscaleView(),
    );
  }
}

class TailscaleView extends ConsumerWidget {
  const TailscaleView({super.key, this.isAndroid});

  final bool? isAndroid;

  List<Widget> _statusItems(
    BuildContext context,
    WidgetRef ref,
    TailnetPhase phase,
    MeshStatus? status,
  ) {
    final appLocalizations = context.appLocalizations;
    final error = status?.error ?? '';
    final name = status?.name ?? '';
    final address = status?.own?.addrs.firstOrNull;
    final loginUrl = status?.loginUrl ?? '';
    final loginError = status?.loginError ?? '';
    final signingIn = ref.watch(tailnetSignInProvider);
    return [
      ListItem(
        title: Text(appLocalizations.status),
        subtitle: Text(
          phase == TailnetPhase.failed && error.isNotEmpty
              ? error
              : phase.label,
        ),
      ),
      if (name.isNotEmpty)
        ListItem(title: Text(appLocalizations.network), subtitle: Text(name)),
      if (address != null)
        ListItem(
          title: Text(appLocalizations.localAddress),
          subtitle: Text(address),
          trailing: const GlyphIcon(AppGlyphs.copy),
          onTap: () => unawaited(dialogs.copy(address)),
        ),
      if (phase == TailnetPhase.needsLogin) ...[
        ListItem(
          title: Text(appLocalizations.signIn),
          subtitle: loginError.isNotEmpty
              ? Text(loginError)
              : signingIn
              ? Text(appLocalizations.tailnetSignInPending)
              : null,
          trailing: signingIn
              ? const ActivityIndicator(size: 20)
              : const GlyphIcon(AppGlyphs.openExternal),
          onTap: signingIn
              ? null
              : () => unawaited(
                  ref.read(tailnetSignInProvider.notifier).signIn(),
                ),
        ),
        if (loginUrl.isNotEmpty)
          ListItem(
            title: Text(appLocalizations.copyLink),
            trailing: const GlyphIcon(AppGlyphs.copy),
            onTap: () => unawaited(dialogs.copy(loginUrl)),
          ),
      ],
    ];
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final appLocalizations = context.appLocalizations;
    final api = ref.read(coreHandlerProvider).api;
    final setting = ref.read(tailscaleSettingProvider);
    // An ephemeral node forgets at its next start which key the Core set aside.
    final retiresAuthKey = setting.authKey.isNotEmpty && !setting.ephemeral;
    final confirmed = await dialogs.showMessage(
      title: appLocalizations.signOut,
      message: TextSpan(
        text: [
          appLocalizations.signOutTailscaleTip,
          if (retiresAuthKey) appLocalizations.signOutAuthKeyTip,
        ].join('\n\n'),
      ),
      confirmText: appLocalizations.signOut,
      destructive: true,
    );
    if (confirmed != true) {
      return;
    }
    try {
      await api.logoutTailnet();
    } catch (error) {
      dialogs.showBanner(compactError(error), level: BannerLevel.error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final isAndroid = this.isAndroid ?? system.isAndroid;
    final enabled = ref.watch(tailnetEnabledProvider);
    final phase = ref.watch(tailnetPhaseProvider);
    final status = ref.watch(tailnetStatusProvider).value;
    final tunOn = isAndroid
        ? ref.watch(vpnSettingProvider.select((state) => state.enable))
        : ref.watch(
            patchClashConfigProvider.select((state) => state.tun.enable),
          );
    final acceptRoutes = ref.watch(
      tailscaleSettingProvider.select((state) => state.acceptRoutes),
    );
    final bypassPrivate = ref.watch(
      networkSettingProvider.select((state) => state.bypassPrivateRoute),
    );
    final signedIn =
        phase == TailnetPhase.connected || phase == TailnetPhase.needsApproval;
    final defaultName = ref.watch(tailnetDefaultHostnameProvider).value ?? '';
    return Scaffold(
      title: appLocalizations.tailscale,
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        children: [
          generateSection(
            footer: tunOn ? null : appLocalizations.meshTunOffNote,
            items: [
              _tailscaleToggle(
                title: (l) => l.enableTailscale,
                select: (state) => state.enable,
                update: (state, value) => state.copyWith(enable: value),
              ),
              if (enabled) ..._statusItems(context, ref, phase, status),
            ],
          ),
          generateSection(
            footer: [
              appLocalizations.meshExitNodeNote,
              if (acceptRoutes && bypassPrivate)
                appLocalizations.meshSubnetBypassNote,
            ].join('\n'),
            items: [
              const _ExitNodeItem(),
              _tailscaleToggle(
                title: (l) => l.acceptSubnetRoutes,
                select: (state) => state.acceptRoutes,
                update: (state, value) => state.copyWith(acceptRoutes: value),
              ),
              if (status != null && phase == TailnetPhase.connected)
                ListItem.open(
                  title: Text(appLocalizations.meshDevices),
                  subtitle: Text(
                    appLocalizations.onlineOfTotal(
                      status.onlineCount,
                      status.peers.length,
                    ),
                  ),
                  widget: const TailnetDevicesView(),
                ),
            ],
          ),
          generateSection(
            last: !signedIn,
            items: [
              _tailscaleText(
                title: (l) => l.deviceName,
                select: (state) => state.hostname,
                update: (state, value) => state.copyWith(hostname: value),
                validator: validateHost,
                emptyText: defaultName.isEmpty
                    ? appLocalizations.optional
                    : appLocalizations.optionalUsesNamed(defaultName),
              ),
              _tailscaleText(
                title: (l) => l.controlServer,
                select: (state) => state.controlUrl,
                update: (state, value) => state.copyWith(controlUrl: value),
                validator: validateControlUrl,
                keyboardType: TextInputType.url,
                emptyText: appLocalizations.optionalUsesOfficialControl,
              ),
              const _AuthKeyItem(),
              ListItem.open(
                title: Text(appLocalizations.advancedOptions),
                widget: const _TailscaleAdvancedView(),
              ),
            ],
          ),
          if (signedIn)
            generateSection(
              last: true,
              items: [
                ListItem(
                  title: Text(
                    appLocalizations.signOut,
                    style: TextStyle(color: context.colorScheme.error),
                  ),
                  onTap: () => unawaited(_signOut(context, ref)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ExitNodeItem extends ConsumerWidget {
  const _ExitNodeItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final saved = ref.watch(
      tailscaleSettingProvider.select((state) => state.exitNode),
    );
    final peers = ref.watch(tailnetStatusProvider).value?.peers ?? const [];
    final names = {
      for (final peer in peers)
        if (peer.exitOption) ?peer.addrs.firstOrNull: peer.name,
    };
    final current = names.containsKey(saved)
        ? saved
        : peers
                  .where((peer) => peer.name == saved)
                  .firstOrNull
                  ?.addrs
                  .firstOrNull ??
              saved;
    return ListItem<String>.options(
      title: Text(appLocalizations.exitNode),
      options: [
        '',
        ...names.keys,
        if (current.isNotEmpty && !names.containsKey(current)) current,
      ],
      value: current,
      textBuilder: (value) =>
          value.isEmpty ? appLocalizations.none : names[value] ?? value,
      onChanged: (value) => unawaited(_selectExitNode(ref, value)),
    );
  }
}

class _AuthKeyItem extends ConsumerWidget {
  const _AuthKeyItem();

  Future<void> _edit(BuildContext context, WidgetRef ref, String value) async {
    final result = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: context.appLocalizations.authKey,
        value: value,
        hintText: context.appLocalizations.optional,
        obscureText: true,
      ),
    );
    if (result == null || !ref.context.mounted) {
      return;
    }
    _updateTailscale(ref, (state) => state.copyWith(authKey: result.trim()));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authKey = ref.watch(
      tailscaleSettingProvider.select((state) => state.authKey),
    );
    return ListItem(
      title: Text(context.appLocalizations.authKey),
      subtitle: Text(
        authKey.isEmpty ? context.appLocalizations.authKeyEmptyTip : '••••••••',
      ),
      onTap: () => unawaited(_edit(context, ref, authKey)),
    );
  }
}

class _TailscaleAdvancedView extends ConsumerWidget {
  const _TailscaleAdvancedView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    return BaseScaffold(
      title: appLocalizations.advancedOptions,
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        children: [
          generateSection(
            last: true,
            items: [
              _tailscaleToggle(
                title: (l) => l.ephemeralDevice,
                select: (state) => state.ephemeral,
                update: (state, value) => state.copyWith(ephemeral: value),
              ),
              _tailscaleToggle(
                title: (l) => l.exitNodeLanAccess,
                select: (state) => state.exitNodeAllowLanAccess,
                update: (state, value) =>
                    state.copyWith(exitNodeAllowLanAccess: value),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
