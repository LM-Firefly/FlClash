import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/host/state_rows.dart';
import 'package:fl_clash/models/models.dart' hide Rule;
import 'package:fl_clash/providers/database.dart' hide Scripts;

import 'state_commands.dart';

const _file = 'temp/given';

void main() => testStateCommands({
  'proxy-add': (container) {
    const added = CustomProxy(
      id: 53,
      definition: {'name': 'US', 'type': 'socks5'},
      emptyOptions: {ProxyField.username},
    );
    container.read(customProxiesProvider.notifier).put(added);
    return null;
  },
  'proxy-rename': (container) {
    container
        .read(customProxiesProvider.notifier)
        .put(hk.copyWith(definition: {'name': 'HK 1', 'type': 'direct'}));
    return null;
  },
  'proxy-rename-to-group': (container) {
    container
        .read(customProxiesProvider.notifier)
        .put(hk.copyWith(definition: {'name': 'Proxy', 'type': 'direct'}));
    return null;
  },
  'proxy-move': (container) {
    container.read(customProxiesProvider.notifier).order(1, 0);
    return null;
  },
  'proxy-delete': (container) {
    container.read(customProxiesProvider.notifier).delAll([51]);
    return null;
  },
  'proxy-replace': (container) {
    final next = [
      const CustomProxy(id: 55, definition: {'name': 'TW', 'type': 'direct'}),
      hk.copyWith(definition: {'name': 'HK', 'type': 'http'}),
    ];
    container.read(customProxiesProvider.notifier).setAll(next);
    return null;
  },
  'dialer-set': (container) {
    container.read(proxyDialersProvider(2).notifier)
      ..set(51, null)
      ..set(52, 'Media');
    return null;
  },
  'script-add': (container) {
    final added = localScript.copyWith(id: 9, label: 'New');
    return host.client.send(HostApi.scriptsCreate(row: scriptRow(added)));
  },
  'script-edit': (container) {
    final next = remoteScript.copyWith(
      label: 'Renamed',
      url: 'https://scripts.example/b.js',
      lastUpdateTime: DateTime.now(),
    );
    return host.client.edit(
      HostApi.scriptsUpdate(
        id: next.id,
        expect: {'url': remoteScript.url},
        set: rowChanges(scriptRow(remoteScript), scriptRow(next)).set,
      ),
    );
  },
  'script-reorder': (container) {
    container.read(scriptsProvider.notifier).order(1, 0);
    return null;
  },
  'script-delete': (container) {
    return container.read(profilesProvider.notifier).delScript(7);
  },
  'rule-set-add': (container) {
    const added = ClashProvider(id: 63, label: 'new', url: 'https://a.example');
    container.read(clashProvidersProvider.notifier).put(added);
    return null;
  },
  'rule-set-edit': (container) {
    container
        .read(clashProvidersProvider.notifier)
        .put(
          ads.copyWith(
            url: 'https://rules.example/ads.txt',
            behavior: RuleProviderBehavior.ipcidr,
            format: RuleProviderFormat.text,
          ),
        );
    return null;
  },
  'rule-set-rename': (container) {
    container
        .read(clashProvidersProvider.notifier)
        .put(ads.copyWith(label: 'no ads'));
    return null;
  },
  'rule-set-reorder': (container) {
    container.read(clashProvidersProvider.notifier).order(1, 0);
    return null;
  },
  'rule-set-delete': (container) {
    container.read(clashProvidersProvider.notifier).del(61);
    return null;
  },
  'module-add-first': (container) {
    final added = localModule.copyWith(id: 73, name: 'New');
    unawaited(
      container.read(mitmModulesProvider.notifier).addFirst(added, file: _file),
    );
    return null;
  },
  'module-refresh': (container) {
    unawaited(
      container
          .read(mitmModulesProvider.notifier)
          .reread(
            localModule.copyWith(
              name: 'Named',
              description: 'What it does',
              system: 'ios',
              enabled: false,
              asksConsent: true,
            ),
            previous: localModule,
          ),
    );
    return null;
  },
  'module-agree': (container) {
    unawaited(
      container
          .read(mitmModulesProvider.notifier)
          .change(
            remoteModule.copyWith(enabled: true, accepted: true),
            previous: remoteModule,
          ),
    );
    return null;
  },
  'module-reorder': (container) {
    container.read(mitmModulesProvider.notifier).order(0, 1);
    return null;
  },
  'icon-set-edit': (container) {
    const icon = IconSetIcon(name: 'jp', url: 'https://icons.example/jp');
    final next = icons.first.copyWith(
      name: 'Two',
      icons: [icon],
      lastUpdateTime: DateTime.now(),
    );
    final before = iconSetRow(icons.first);
    return host.client.edit(
      HostApi.iconSetsUpdate(
        id: next.id,
        expect: {
          'url': next.url,
          'icons': before['icons'],
          'last_update_time': before['last_update_time'],
        },
        set: rowChanges(before, iconSetRow(next)).set,
      ),
    );
  },
  'icon-set-reorder': (container) {
    container.read(iconSetsProvider.notifier).order(1, 0);
    return null;
  },
  'icon-set-delete': (container) {
    container.read(iconSetsProvider.notifier).del(81);
    return null;
  },
  'icon-forget': (container) {
    unawaited(host.client.send(HostApi.iconsForget(url: usedIcon)));
    return null;
  },
});
