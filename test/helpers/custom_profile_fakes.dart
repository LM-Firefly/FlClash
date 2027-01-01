import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import 'test_database_providers.dart';

class RecordingCustomProxies extends CustomProxies {
  RecordingCustomProxies([this.initial = const []]);

  final List<CustomProxy> initial;
  final saved = <CustomProxy>[];
  final deleted = <Set<int>>[];

  @override
  Stream<List<CustomProxy>> build() => Stream.value(initial);

  @override
  Future<void> put(CustomProxy proxy) async {
    saved.add(proxy);
    final index = value.indexWhere((item) => item.id == proxy.id);
    if (index == -1) {
      value = [...value, proxy];
    } else {
      value = [...value]..[index] = proxy;
    }
  }

  @override
  void delAll(Iterable<int> ids) {
    final set = ids.toSet();
    deleted.add(set);
    value = [
      for (final proxy in value)
        if (!set.contains(proxy.id)) proxy,
    ];
  }
}

class RecordingSetupAction extends SetupAction {
  var applies = 0;

  @override
  void applyProfileLater() => applies++;
}

class EmptyClashProviders extends ClashProviders {
  @override
  Stream<List<ClashProvider>> build() => Stream.value(const []);
}

class FixedCustomProxies extends CustomProxies {
  FixedCustomProxies(this.proxies);

  final List<CustomProxy> proxies;

  @override
  Stream<List<CustomProxy>> build() => Stream.value(proxies);
}

class EmptyProxyGroups extends ProxyGroups {
  @override
  Stream<List<ProxyGroup>> build(int profileId) => Stream.value(const []);
}

class EmptyProxyDialers extends ProxyDialers {
  @override
  Stream<Map<int, String>> build(int profileId) => Stream.value(const {});
}

final noOverrideNames = customOverrideNamesProvider.overrideWith(
  (_, _) async =>
      (dns: const <String>[], ruleSets: const <String>[], ntp: null),
);

/// What a custom profile is checked against, without its groups and proxies.
List<Override> emptyCustomSources() => [
  clashProvidersProvider.overrideWith(EmptyClashProviders.new),
  profileRulesProvider.overrideWith2((_) => TestProfileRules()),
  proxyDialersProvider.overrideWith2((_) => EmptyProxyDialers()),
  noOverrideNames,
];

class PendingProfileData extends Notifier<CustomProfileData?> {
  @override
  CustomProfileData? build() => null;

  void load(CustomProfileData data) => state = data;
}

final pendingProfileDataProvider =
    NotifierProvider<PendingProfileData, CustomProfileData?>(
      PendingProfileData.new,
    );
