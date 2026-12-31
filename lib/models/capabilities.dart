import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart';

/// What the running Core can do.
@immutable
class CoreCapabilities {
  const CoreCapabilities({
    required this.implementation,
    required this.version,
    required this.proxyTypes,
    required this.transports,
    required this.ruleTypes,
    required this.ssPlugins,
    required this.congestionControllers,
  }) : restricted = true;

  const CoreCapabilities.everything()
    : implementation = '',
      version = '',
      proxyTypes = const {},
      transports = const {},
      ruleTypes = const {},
      ssPlugins = const {},
      congestionControllers = const {},
      restricted = false;

  final String implementation;
  final String version;
  final Set<String> proxyTypes;
  final Set<String> transports;
  final Set<String> ruleTypes;
  final Set<String> ssPlugins;
  final Set<String> congestionControllers;

  /// False until a Core has said what it supports.
  final bool restricted;

  bool supportsProxyType(String type) =>
      !restricted || proxyTypes.contains(type);

  bool supportsNetwork(String network) =>
      !restricted || network == 'tcp' || transports.contains(network);

  bool supportsSsPlugin(String plugin) =>
      !restricted || ssPlugins.contains(plugin);

  bool supportsTunCongestionController(String name) =>
      !restricted || congestionControllers.contains(name);

  List<String> supportedChoices(ProxyField field, List<String> choices) {
    if (!restricted) {
      return choices;
    }
    return switch (field) {
      ProxyField.network => choices.where(supportsNetwork).toList(),
      ProxyField.plugin => choices.where(supportsSsPlugin).toList(),
      _ => choices,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is CoreCapabilities &&
      other.restricted == restricted &&
      other.implementation == implementation &&
      other.version == version &&
      setEquals(other.proxyTypes, proxyTypes) &&
      setEquals(other.transports, transports) &&
      setEquals(other.ruleTypes, ruleTypes) &&
      setEquals(other.ssPlugins, ssPlugins) &&
      setEquals(other.congestionControllers, congestionControllers);

  @override
  int get hashCode => Object.hash(
    restricted,
    implementation,
    version,
    Object.hashAllUnordered(proxyTypes),
    Object.hashAllUnordered(transports),
    Object.hashAllUnordered(ruleTypes),
    Object.hashAllUnordered(ssPlugins),
    Object.hashAllUnordered(congestionControllers),
  );
}
