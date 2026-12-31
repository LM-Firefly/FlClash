part of '../action.dart';

enum UpdateCheckOutcome {
  settled,

  /// The person asked while an update was downloading or downloaded.
  downloading,
}

@Riverpod(keepAlive: true)
class UpdateAction extends _$UpdateAction {
  /// Whether the person asked for the check under way; null without one.
  bool? _askedByUser;
  bool _isAsking = false;

  @protected
  PermissionsApi? get permissions => systemPermissions;

  @override
  void build() {}

  AppUpdateState get _state => ref.read(appUpdateStateProvider);

  /// Checks, or has a question about an update open.
  bool get isBusy => _askedByUser != null || _isAsking;

  /// Shows what becomes of updates, of one from before this app started too.
  void follow() {
    ref.listen(appUpdatesProvider.select((update) => update.failure), (
      previous,
      failure,
    ) {
      if (previous == null && failure != null) {
        unawaited(_showFailure(failure));
      }
    }, fireImmediately: true);
    ref.listen(appUpdateStateProvider, (previous, state) {
      if (state is AppUpdateStateReady && previous is! AppUpdateStateReady) {
        dialogs.showBanner(
          currentAppLocalizations.updateReadyTip,
          level: BannerLevel.success,
          onTap: () => unawaited(install()),
        );
      }
    });
  }

  /// The only way in: whatever is already going on answers it, so there is
  /// never a second request, prompt or download.
  Future<UpdateCheckOutcome> checkUpdate({bool user = false}) async {
    if (isBusy) {
      if (_askedByUser == false) {
        _askedByUser = user;
      }
      return UpdateCheckOutcome.settled;
    }
    if (_state case AppUpdateStateDownloading() || AppUpdateStateReady()) {
      return user ? UpdateCheckOutcome.downloading : UpdateCheckOutcome.settled;
    }
    if (!ref.read(hostFeaturesProvider).contains(HostFeature.selfUpdate) ||
        !user && !ref.read(appSettingProvider).autoCheckUpdate) {
      return UpdateCheckOutcome.settled;
    }
    final found = await _check(
      user: user,
      installed: installedReleaseVersion(
        globalState.packageInfo.version,
      ).toString(),
      title: currentAppLocalizations.checkUpdate,
    );
    switch (found) {
      case (UpdateFoundRelease(:final tag, :final notes), :final user):
        await _prompt(tag, notes, user: user);
      case (UpdateFoundNothing(), user: true):
        unawaited(
          dialogs.showAlert(
            title: currentAppLocalizations.checkUpdate,
            message: TextSpan(text: currentAppLocalizations.checkUpdateError),
          ),
        );
      case (UpdateFoundDownloaded(), user: true):
        return UpdateCheckOutcome.downloading;
      case _:
    }
    return UpdateCheckOutcome.settled;
  }

  /// Null where it failed, which a person who asked is told under [title].
  /// They may ask while it runs, so `user` is only known at its end.
  Future<(UpdateFound, {bool user})?> _check({
    required bool user,
    required String title,
    String? installed,
  }) async {
    _askedByUser = user;
    try {
      final found = await host.client.checkUpdate(installed: installed);
      return (found, user: _askedByUser!);
    } catch (error) {
      commonPrint.log(
        'The update check failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      if (_askedByUser!) {
        unawaited(
          dialogs.showAlert(
            title: title,
            message: TextSpan(
              text: userFacingErrorMessage(error, currentAppLocalizations),
            ),
          ),
        );
      }
      return null;
    } finally {
      _askedByUser = null;
    }
  }

  Future<void> _prompt(String tag, String? notes, {required bool user}) async {
    final installable = ref.read(appUpdatesProvider).installable;
    final accepted = await _hold(
      () => _ask(
        title: currentAppLocalizations.discoverNewVersion,
        message: _releaseSpan(
          globalState.navigatorKey.currentContext!,
          tag,
          notes,
        ),
        confirmText: installable
            ? currentAppLocalizations.update
            : currentAppLocalizations.goDownload,
        cancelText: user ? null : currentAppLocalizations.noLongerRemind,
      ),
    );
    if (accepted == true) {
      if (installable) {
        unawaited(_download(tag));
      } else {
        unawaited(openReleasePage(tag));
      }
    } else if (!user && accepted == false) {
      ref
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(autoCheckUpdate: false));
    }
  }

  Future<T> _hold<T>(Future<T> Function() ask) async {
    _isAsking = true;
    try {
      return await ask();
    } finally {
      _isAsking = false;
    }
  }

  /// Downloads the latest release for this build even when it is not newer.
  Future<void> testDownload() async {
    if (isBusy || _state is! AppUpdateStateIdle) return;
    final found = await _check(
      user: true,
      title: currentAppLocalizations.updateDownloadTest,
    );
    if (found case (UpdateFoundRelease(:final tag, notes: _), user: _)) {
      unawaited(_download(tag));
    }
  }

  TextSpan _releaseSpan(BuildContext context, String tagName, String? body) {
    final version = parseReleaseChangelog(body);
    return TextSpan(
      text: '$tagName \n',
      style: AppTextStyle.title2.of(context),
      children: version == null
          ? [
              TextSpan(text: '\n', style: AppTextStyle.subheadline.of(context)),
              for (final submit in parseReleaseBody(body))
                TextSpan(
                  text: '- $submit \n',
                  style: AppTextStyle.subheadline.of(context),
                ),
            ]
          : _changelogSpans(context, version),
    );
  }

  List<TextSpan> _changelogSpans(
    BuildContext context,
    ChangelogVersion version,
  ) {
    return [
      for (final group in version.visibleGroups) ...[
        TextSpan(
          text:
              '\n${changelogGroupTitle(currentAppLocalizations, group.type)}\n',
          style: AppTextStyle.subheadline
              .of(context, emphasized: true)
              .copyWith(
                color: group.type == ChangelogType.breaking
                    ? context.colorScheme.error
                    : context.colorScheme.primary,
              ),
        ),
        for (final entry in group.entries)
          TextSpan(
            text: '• ${entry.text}\n',
            style: AppTextStyle.subheadline.of(context),
          ),
      ],
    ];
  }

  Future<void> _download(String tag) async {
    dialogs.showBanner(currentAppLocalizations.updateDownloadStarted);
    try {
      await host.client.downloadUpdate(tag);
    } catch (error) {
      commonPrint.log(
        'The update download did not start: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      await _showUpdateFailure(tag, switch (error) {
        CoreMethodException(kind: 'conflict') =>
          currentAppLocalizations.updateDownloadFailed,
        _ => userFacingErrorMessage(error, currentAppLocalizations),
      });
    }
  }

  void cancelDownload() => unawaited(_quietly(host.client.cancelUpdate()));

  Future<void> discard() => _quietly(host.client.dismissUpdate());

  /// What it did shows in the state, so where it did nothing that stays.
  Future<void> _quietly(Future<void> asked) async {
    try {
      await asked;
    } catch (error) {
      commonPrint.log(
        'The update did not change: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<void> install() async {
    final ready = _state;
    if (_isAsking || ready is! AppUpdateStateReady) return;
    final UpdateInstall installed;
    try {
      // The installer's question would open behind this window.
      await windowPort?.yieldForeground();
      installed = await host.client.installUpdate(
        pid: system.isDesktop ? pid : null,
      );
    } catch (error) {
      _logInstallFailure(error);
      // Another call is at it, or the update is gone.
      if (error case CoreMethodException(kind: 'conflict')) return;
      return _showInstallFailure(ready.tag);
    }
    switch (installed) {
      case UpdateInstall.started:
        await ref.read(systemActionProvider.notifier).handleExit();
      case UpdateInstall.needsPermission:
        await _askForPermission(ready.tag);
      case UpdateInstall.notStarted:
        await _showInstallFailure(ready.tag);
      case UpdateInstall.stopped || UpdateInstall.settled:
    }
  }

  Future<void> _askForPermission(String tag) async {
    if (_isAsking) return;
    try {
      final open = await _hold(
        () => _ask(
          title: currentAppLocalizations.updateInstallPermissionRequired,
          message: TextSpan(
            text: currentAppLocalizations.updateInstallPermissionDesc,
          ),
          confirmText: currentAppLocalizations.openSettings,
        ),
      );
      if (open != true) return;
      if (await permissions!.openInstallSettings()) return;
    } catch (error) {
      _logInstallFailure(error);
    }
    await _showInstallFailure(tag);
  }

  void _logInstallFailure(Object error) {
    commonPrint.log(
      'Update install failed: ${compactError(error)}',
      logLevel: LogLevel.warning,
    );
  }

  Future<void> _showFailure(AppUpdateFailure failure) async {
    final AppUpdateFailure(:tag, :error) = failure;
    if (error.code == 'update_file_missing') {
      unawaited(openReleasePage(tag));
      dialogs.showBanner(currentAppLocalizations.updateFileMissing);
    } else {
      await _showUpdateFailure(
        tag,
        userFacingErrorMessage(error, currentAppLocalizations),
      );
    }
    // Another download cleared it, and would be dropped itself.
    if (ref.read(appUpdatesProvider).failure != null) {
      await discard();
    }
  }

  Future<void> _showInstallFailure(String tag) =>
      _showUpdateFailure(tag, currentAppLocalizations.updateInstallFailed);

  Future<void> _showUpdateFailure(String tag, String message) async {
    final res = await _ask(
      title: currentAppLocalizations.updateFailed,
      message: TextSpan(text: message),
      confirmText: currentAppLocalizations.goDownload,
    );
    if (res == true) {
      unawaited(openReleasePage(tag));
    }
  }

  /// On a remote, opens on confirm: cancel on an automatic check stops checks.
  Future<bool?> _ask({
    required String title,
    required InlineSpan message,
    required String confirmText,
    String? cancelText,
  }) {
    return dialogs.showMessage(
      title: title,
      message: message,
      confirmText: confirmText,
      cancelText: cancelText,
      autofocusConfirm: true,
    );
  }
}
