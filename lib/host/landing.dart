import 'package:collection/collection.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/models/custom_profile_issues.dart';

import 'generated/host_api.dart';

/// [key] is what [to] is linked to, the exit only for [LinkKind.exit].
typedef LandingLink = ({LinkKind kind, String key, LinkedProxy to});

extension LandingLinkExt on LandingLink {
  bool get isGroup => kind == LinkKind.group;

  String get front => kind == LinkKind.exit ? to.name : key;

  String get exit => kind == LinkKind.exit ? key : to.name;

  Landing? madeOf(List<Landing>? landings) => landings?.firstWhereOrNull(
    (item) =>
        item.kind == kind &&
        (kind == LinkKind.exit ? item.exit : item.front) == key,
  );
}

List<LandingLink> linksOf(ProfileOverrides overrides) => [
  for (final (kind, links) in [
    (LinkKind.group, overrides.landingProxies),
    (LinkKind.front, overrides.proxyExits),
    (LinkKind.exit, overrides.dialerProxies),
  ])
    for (final MapEntry(:key, :value) in links.entries)
      (kind: kind, key: key, to: value),
];

extension LandingFaultExt on LandingFault {
  String textOf(String name, AppLocalizations appLocalizations) =>
      switch (this) {
        LandingFault.deleted => appLocalizations.landingDeleted,
        LandingFault.gone => appLocalizations.landingGone,
        LandingFault.unreadable => appLocalizations.invalidProxy(name),
        LandingFault.cannotFollow => appLocalizations.landingCannotFollow,
        LandingFault.rulesStuck => appLocalizations.landingRuleStuck,
        LandingFault.loops => appLocalizations.landingLoop,
      };
}

extension LandingExt on Landing {
  bool get isCut => frontFault != null || exitFault != null;
}

/// Why two cannot go together, with the link being edited left out of [links].
class LandingRules {
  LandingRules(LandingChoices choices, List<LandingLink> links, this._l)
    : landed = _byKey(links, LinkKind.group),
      dialed = _byKey(links, LinkKind.exit),
      replaced = _byKey(links, LinkKind.front),
      _exitOf = {
        for (final link in links)
          if (link.isGroup && link.to.proxy == null) link.to.name: link.key,
      },
      ownFronts = {
        for (final proxy in choices.proxies) proxy.name: ?proxy.dialerProxy,
      },
      _unfit = {
        ...choices.unfit,
        for (final proxy in choices.proxies)
          if (proxy.isUnfit) proxy.name,
      } {
    final dialers = {...ownFronts, ...dialed};
    for (final link in links) {
      // One of the app's own dials through nothing, so nothing leads back.
      if (link.kind == LinkKind.exit && link.to.proxy != null) {
        dialers.remove(link.key);
      }
    }
    _reachedFrom = dialsReachedFrom(
      [
        for (final group in choices.proxyGroups)
          ProxyGroup(
            id: 0,
            name: group.name,
            type: GroupType.Selector,
            proxies: group.proxies,
            includeAllProxies: group.takesEveryProxy,
          ),
      ],
      dialers: dialers,
      named: {for (final proxy in choices.proxies) proxy.name},
    );
  }

  static Map<String, String> _byKey(List<LandingLink> links, LinkKind kind) => {
    for (final link in links)
      if (link.kind == kind) link.key: link.to.name,
  };

  final AppLocalizations _l;
  final Map<String, String> landed;
  final Map<String, String> dialed;
  final Map<String, String> replaced;

  final Map<String, String> _exitOf;
  final Map<String, String> ownFronts;

  /// The app's own by id, the profile's by name.
  final Set<Object> _unfit;
  late final bool Function(String proxy) Function(String target) _reachedFrom;
  final _reached = <String, bool Function(String proxy)>{};

  String? _pair(LinkedProxy front, LinkedProxy exit) {
    if (front.proxy != null) {
      return null;
    }
    if (front.name == exit.name) {
      return _l.landingNotSelf;
    }
    final reached = _reached[front.name] ??= _reachedFrom(front.name);
    return reached(exit.name) ? _l.landingLoop : null;
  }

  String? _pairedWith(String? name) =>
      name == null ? null : _l.landingPairedWith(name);

  /// Why one of the app's own cannot take the place of [front].
  String? _place(LinkedProxy front) => front.proxy != null
      ? _l.landingNotLocal
      : _pairedWith(replaced[front.name] ?? _exitOf[front.name]);

  String? _ofGroups(LinkedProxy? exit) => exit == null || exit.proxy != null
      ? null
      : _pairedWith(replaced[exit.name]);

  String? ofGroup(String group, LinkedProxy? exit, {required bool hasFront}) =>
      hasFront
      ? _l.landingNotWithProxy
      : _pairedWith(landed[group]) ?? _ofGroups(exit);

  String? ofFront(
    LinkedProxy front,
    LinkedProxy? exit, {
    required bool hasGroups,
  }) => hasGroups
      ? _l.landingNotWithGroup
      : exit == null
      ? null
      : exit.proxy != null
      ? _place(front)
      : dialed.containsKey(exit.name)
      ? _l.landingHasFront
      : _pair(front, exit);

  String? ofExit(
    LinkedProxy exit,
    LinkedProxy? front, {
    required bool hasGroups,
  }) => _unfit.contains(exit.proxy ?? exit.name)
      ? _l.landingCannotFollow
      : hasGroups
      ? _ofGroups(exit)
      : front == null
      ? null
      : exit.proxy != null
      ? _place(front)
      : _pairedWith(dialed[exit.name]) ?? _pair(front, exit);

  /// What is worth knowing of an exit that can be picked.
  String? noteOf(LinkedProxy exit, {required bool hasGroups}) =>
      exit.proxy != null
      ? null
      : hasGroups && dialed.containsKey(exit.name)
      ? _l.landingIgnoresFront
      : switch (ownFronts[exit.name]) {
          null => null,
          final own => _l.landingOwnFront(own),
        };
}
