part of '../action.dart';

/// With [freshAfter], it holds only for Cores launched after that revision.
final class TunGrant {
  final int? freshAfter;

  TunGrant._(this.freshAfter);
}

mixin _SetupTunAuthorization on _$SetupAction {
  CoreController get _core;
  Future<bool> _restartFor(TunGrant grant);

  TunGrant? _tunGrant;
  static final _unauthorizedHelper = Object();

  /// Claims a grant as it is published: by [restart], or by a fresh restart.
  Future<_Admission> _admit(CoreRestart? restart) async {
    Future<bool>? restarted;
    await requestAdmin(
      ref.read(patchClashConfigProvider).tun.enable,
      onGrant: (grant) {
        if (_admitsTun(_core.session)) {
          restart?._hold(grant);
        } else {
          restarted = _restartFor(grant);
        }
      },
    );
    if (restarted case final restarted?) {
      return _Refused(_FreshSessionNeeded(restarted));
    }
    final session = _core.session;
    if (session == null && _core.bindsSessions) {
      return const _Refused(_NoSession());
    }
    return _Admitted(session);
  }

  void _revokeTunGrant(TunGrant grant) {
    if (!identical(grant, _tunGrant)) {
      return;
    }
    _tunGrant = null;
    ref.read(authorizedTunEnableProvider.notifier).value =
        TunAuthorizationState.none;
  }

  bool _admitsTun(DesktopCoreSession? session) {
    final grant = _tunGrant;
    if (grant == null ||
        session == null ||
        ref.read(authorizedTunEnableProvider) !=
            TunAuthorizationState.authorized ||
        ref.read(tunDisabledThisRunProvider)) {
      return false;
    }
    final fresh = switch (grant.freshAfter) {
      null => true,
      final after => session.launchEpoch > after,
    };
    return fresh &&
        (!helperGrantsTun || session.owner == CoreProcessOwner.helper);
  }

  /// What the next launch needs the Helper for: the grant it is to use, or an
  /// installed Helper not yet asked this run. The session keeps the answer.
  Object? helperDemand() {
    if (!helperGrantsTun ||
        !_tunWanted(ref.read(patchClashConfigProvider).tun.enable)) {
      return null;
    }
    if (ref.read(authorizedTunEnableProvider) ==
        TunAuthorizationState.authorized) {
      return _tunGrant;
    }
    return helperInstalled ? _unauthorizedHelper : null;
  }

  @protected
  bool get helperGrantsTun => system.hasHelperService;

  @protected
  bool get helperInstalled => system.helperServiceInstalled;

  /// A launch that needed the Helper and ran without it fails the TUN
  /// authorization, unless what it needed it for has changed since.
  void _refuseUnprivilegedTun(DesktopCoreSession? session) {
    final demand = session?.helperDemand;
    if (demand == null ||
        session!.owner == CoreProcessOwner.helper ||
        !identical(demand, helperDemand())) {
      return;
    }
    _failTunAuthorization(currentAppLocalizations.tunAuthorizationFailed);
  }

  void _failTunAuthorization(String message) {
    _tunGrant = null;
    ref.read(authorizedTunEnableProvider.notifier).value =
        TunAuthorizationState.none;
    ref.read(tunDisabledThisRunProvider.notifier).value = true;
    dialogs.showBanner(message, level: BannerLevel.error);
  }

  @protected
  Future<AuthorizeCode> authorizeCore() {
    return corePrivilege.authorizeCore();
  }

  /// Android's TUN comes from VpnService or the root mode, never from the
  /// app's TUN setting, which a desktop backup can still carry there.
  @protected
  bool get tunNeedsAuthorization => system.isDesktop;

  bool _tunWanted(bool enableTun) =>
      enableTun &&
      tunNeedsAuthorization &&
      !ref.read(safeModeProvider) &&
      !ref.read(tunDisabledThisRunProvider);

  @visibleForTesting
  Future<TunGrant?> requestAdmin(
    bool enableTun, {
    void Function(TunGrant grant)? onGrant,
  }) async {
    if (!_tunWanted(enableTun) ||
        ref.read(authorizedTunEnableProvider) != TunAuthorizationState.none) {
      return null;
    }
    final authorizationNotifier = ref.read(
      authorizedTunEnableProvider.notifier,
    );
    authorizationNotifier.value = TunAuthorizationState.unauthorized;

    final AuthorizeCode code;
    try {
      code = await authorizeCore();
    } catch (_) {
      authorizationNotifier.value = TunAuthorizationState.none;
      rethrow;
    }

    switch (code) {
      case AuthorizeCode.success || AuthorizeCode.none:
        final grant = TunGrant._(
          code == AuthorizeCode.success ? _core.lifecycleRevision : null,
        );
        _tunGrant = grant;
        authorizationNotifier.value = TunAuthorizationState.authorized;
        onGrant?.call(grant);
        return grant;
      case AuthorizeCode.error || AuthorizeCode.insecureInstallDir:
        _failTunAuthorization(
          code == AuthorizeCode.insecureInstallDir
              ? currentAppLocalizations.helperInsecureDirTip
              : currentAppLocalizations.tunAuthorizationFailed,
        );
        return null;
    }
  }
}
