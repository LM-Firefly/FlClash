import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

part 'on_demand_network.dart';

class OnDemandView extends ConsumerStatefulWidget {
  const OnDemandView({super.key, this.isAndroid, this.isMacOS, this.isWindows});

  final bool? isAndroid;
  final bool? isMacOS;
  final bool? isWindows;

  @override
  ConsumerState createState() => _OnDemandViewState();
}

class _OnDemandViewState extends ConsumerState<OnDemandView> {
  bool get _isAndroid => widget.isAndroid ?? system.isAndroid;

  bool get _isMacOS => widget.isMacOS ?? system.isMacOS;

  bool get _isWindows => widget.isWindows ?? system.isWindows;

  bool get _needsLocationPermission => _isAndroid || _isMacOS || _isWindows;

  void _handlePermanentlyDeniedLocationPermission() {
    if (_isMacOS) {
      final appLocalizations = context.appLocalizations;
      dialogs.showAlert(
        title: appLocalizations.locationPermissionRequired,
        message: TextSpan(
          style: AppTextStyle.subheadline.of(context),
          text: appLocalizations.locationPermissionGuide(appName),
        ),
      );
    } else if (_isAndroid) {
      unawaited(ref.read(systemActionProvider.notifier).openAppSettings());
    } else if (_isWindows) {
      unawaited(_promptLocationSettings());
    }
  }

  Future<void> _promptLocationSettings() async {
    final appLocalizations = context.appLocalizations;
    final systemAction = ref.read(systemActionProvider.notifier);
    final needGo = await dialogs.showMessage(
      title: appLocalizations.locationPermissionRequired,
      message: TextSpan(text: appLocalizations.locationPermissionDeniedMessage),
      confirmText: appLocalizations.go,
    );
    if (needGo != true) {
      return;
    }
    if (_isWindows) {
      unawaited(launchUrl(Uri.parse('ms-settings:privacy-location')));
    } else {
      unawaited(systemAction.openAppSettings());
    }
  }

  Future<void> _handleRequestLocationPermission() async {
    final permission = ref.read(locationPermissionsProvider);
    if (permission == WifiSsidPermission.granted) {
      return;
    }
    if (permission == WifiSsidPermission.permanentlyDenied) {
      _handlePermanentlyDeniedLocationPermission();
      return;
    }
    final WifiSsidPermission? res;
    try {
      res = await ref.read(locationPermissionsProvider.notifier).request();
    } on PlatformException catch (e) {
      commonPrint.log('requestPermission error $e', logLevel: LogLevel.warning);
      return;
    }
    if (res == null || !mounted) {
      return;
    }
    switch (res) {
      case WifiSsidPermission.granted:
        return;
      case WifiSsidPermission.permanentlyDenied:
        _handlePermanentlyDeniedLocationPermission();
        return;
      case WifiSsidPermission.denied:
        await _promptLocationSettings();
    }
  }

  void _handleRequestIgnoreBatteryOptimization() {
    if (ref.read(batteryOptimizationIgnoredProvider).value == true) {
      return;
    }
    unawaited(ref.read(batteryOptimizationIgnoredProvider.notifier).request());
  }

  void _update(OnDemand Function(OnDemand state) change) =>
      ref.read(onDemandSettingProvider.notifier).update(change);

  void _handleAdd() {
    final onDemand = ref.read(onDemandSettingProvider);
    final ssid = ref.read(runStateProvider).network?.ssid;
    unawaited(
      dialogs.showCommonDialog<void>(
        child: _AddWifiDialog(
          ssid: ssid == null || onDemand.named(ssid) != null ? '' : ssid,
          taken: {for (final network in onDemand.networks) network.ssid},
          onAdd: (ssid) => _update(
            (state) => state.setNamed(
              ssid,
              state.wifi == OnDemandAction.run
                  ? OnDemandAction.pause
                  : OnDemandAction.run,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAction({
    required String title,
    required OnDemandAction action,
    required OnDemand Function(OnDemand state, OnDemandAction action) change,
    VoidCallback? onRemove,
  }) {
    final appLocalizations = context.appLocalizations;
    return ListItem<OnDemandAction>.options(
      title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
      options: OnDemandAction.values,
      value: action,
      textBuilder: (action) => _actionLabel(context, action),
      onChanged: (action) => _update((state) => change(state, action)),
      actions: [
        if (onRemove != null)
          PopupMenuItem(
            label: appLocalizations.remove,
            danger: true,
            section: const PopupMenuSection(),
            onPressed: onRemove,
          ),
      ],
    );
  }

  Widget _buildSwitch(bool enable) {
    final appLocalizations = context.appLocalizations;
    final asksForBattery =
        enable &&
        _isAndroid &&
        ref.watch(batteryOptimizationIgnoredProvider).value == false;
    return generateSection(
      items: [
        ListItem.toggle(
          title: Text(appLocalizations.onDemand),
          value: enable,
          onChanged: (value) =>
              _update((state) => state.copyWith(enable: value)),
        ),
        if (asksForBattery)
          ListItem(
            title: Text(appLocalizations.ignoreBatteryOptimization),
            trailing: const GlyphIcon(AppGlyphs.chevronForward),
            onTap: _handleRequestIgnoreBatteryOptimization,
          ),
      ],
      footer: appLocalizations.onDemandDesc,
    );
  }

  Widget _buildWifi(OnDemand onDemand) {
    final appLocalizations = context.appLocalizations;
    final networks = onDemand.networks;
    final lacksPermission =
        onDemand.enable &&
        _needsLocationPermission &&
        networks.isNotEmpty &&
        ref.watch(
          locationPermissionsProvider.select(
            (state) => state != null && state != WifiSsidPermission.granted,
          ),
        );
    return generateSection(
      title: 'Wi-Fi',
      items: [
        if (lacksPermission)
          ListItem(
            title: _PermissionPrompt(
              always: _isAndroid,
              onPressed: _handleRequestLocationPermission,
            ),
          ),
        for (final network in networks)
          _buildAction(
            title: network.ssid,
            action: network.action,
            change: (state, action) => state.setNamed(network.ssid, action),
            onRemove: () => _update((state) => state.removeNamed(network.ssid)),
          ),
        _buildAction(
          title: networks.isEmpty
              ? appLocalizations.allWifi
              : appLocalizations.otherWifi,
          action: onDemand.wifi,
          change: (state, action) => state.copyWith(wifi: action),
        ),
        ListItem(
          title: Text(appLocalizations.addWifi),
          trailing: GlyphIcon(
            AppGlyphs.add,
            color: context.colorScheme.primary,
          ),
          onTap: _handleAdd,
        ),
      ],
    );
  }

  Widget _buildKinds(OnDemand onDemand) {
    final appLocalizations = context.appLocalizations;
    return generateSection(
      items: [
        if (system.isMobile)
          _buildAction(
            title: appLocalizations.cellularNetwork,
            action: onDemand.cellular,
            change: (state, action) => state.copyWith(cellular: action),
          ),
        if (!system.isMobile || system.isTV)
          _buildAction(
            title: appLocalizations.wiredNetwork,
            action: onDemand.ethernet,
            change: (state, action) => state.copyWith(ethernet: action),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final onDemand = ref.watch(onDemandSettingProvider);
    return Scaffold(
      title: context.appLocalizations.onDemand,
      body: SectionsView(
        children: [
          _buildSwitch(onDemand.enable),
          const _CurrentNetworkCard(),
          _buildWifi(onDemand),
          _buildKinds(onDemand),
        ],
      ),
    );
  }
}
