import 'dart:async';

import 'package:bridge/bridge.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/config.dart' show ThemeProps;
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';

String startupErrorText(Object error) => switch (error) {
  HostFailure(fault: final fault?, :final reason) => '${fault.name}: $reason',
  HostFailure(:final reason) => reason,
  _ => '$error',
};

class InitErrorApp extends StatelessWidget {
  final Object error;
  final StackTrace stack;

  /// Null unless the settings are damaged, which is asked about first.
  final bool? resetKeepsProfiles;
  final AsyncCallback onResetSettings;
  final AsyncCallback onClearData;
  final AsyncCallback onExit;

  const InitErrorApp({
    super.key,
    required this.error,
    required this.stack,
    required this.resetKeepsProfiles,
    required this.onResetSettings,
    required this.onClearData,
    required this.onExit,
  });

  @override
  Widget build(BuildContext context) {
    return _EarlyApp(
      home: InitErrorScreen(
        error: error,
        stack: stack,
        resetKeepsProfiles: resetKeepsProfiles,
        onResetSettings: onResetSettings,
        onClearData: onClearData,
        onExit: onExit,
      ),
    );
  }
}

/// Before there are settings to look like.
class _EarlyApp extends StatelessWidget {
  final Widget home;

  const _EarlyApp({required this.home});

  ThemeData _theme(Brightness brightness) {
    return ThemeData(
      colorScheme: seededColorScheme(
        seedColor: const Color(defaultPrimaryColor),
        brightness: brightness,
        style: const ThemeProps().colorStyle,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PrismApp(
      debugShowCheckedModeBanner: false,
      title: appName,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      localizationsDelegates: const [
        appLocalizationsDelegate,
        AppUiLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );
  }
}

/// While the host copies the data of an installed FlClash.
class CopyingApp extends StatelessWidget {
  final VoidCallback onExit;

  const CopyingApp({super.key, required this.onExit});

  @override
  Widget build(BuildContext context) => _EarlyApp(
    home: Builder(
      builder: (context) => Surface(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 20,
                    children: [
                      const ActivityIndicator.page(),
                      Text(
                        context.appLocalizations.portableCopying,
                        textAlign: TextAlign.center,
                        style: AppTextStyle.subheadline.of(context),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _ErrorActionBar(
              maxWidth: double.infinity,
              children: [
                ElasticButton(
                  child: FilledButton(
                    onPressed: onExit,
                    child: Text(context.appLocalizations.exit),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class InitErrorScreen extends StatefulWidget {
  final Object error;
  final StackTrace stack;
  final bool? resetKeepsProfiles;
  final AsyncCallback onResetSettings;
  final AsyncCallback onClearData;
  final AsyncCallback onExit;

  const InitErrorScreen({
    super.key,
    required this.error,
    required this.stack,
    required this.resetKeepsProfiles,
    required this.onResetSettings,
    required this.onClearData,
    required this.onExit,
  });

  @override
  State<InitErrorScreen> createState() => _InitErrorScreenState();
}

class _InitErrorScreenState extends State<InitErrorScreen> {
  static const _maxContentWidth = 720.0;

  final _notice = ValueNotifier<({String text, bool visible})?>(null);
  Timer? _noticeTimer;
  bool _isExiting = false;

  @override
  void initState() {
    super.initState();
    if (widget.resetKeepsProfiles case final keepsProfiles?) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_askToReset(keepsProfiles)),
      );
    }
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _notice.dispose();
    super.dispose();
  }

  void _showNotice(String text) {
    _noticeTimer?.cancel();
    _notice.value = (text: text, visible: true);
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      _notice.value = (text: text, visible: false);
    });
  }

  Future<void> _copyDetails() async {
    final text =
        '=== ERROR ===\n${startupErrorText(widget.error)}\n\n'
        '=== STACK TRACE ===\n${widget.stack}';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }
    _showNotice(context.appLocalizations.copySuccess);
  }

  Future<void> _askToReset(bool keepsProfiles) async {
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.showMessage(
      context: context,
      dismissible: false,
      message: TextSpan(
        text: keepsProfiles
            ? appLocalizations.settingsDamaged
            : appLocalizations.settingsDamagedWithProfiles,
      ),
    );
    if (!mounted) {
      return;
    }
    await _exitAfter(() async {
      if (confirmed == true) {
        await widget.onResetSettings();
      }
    }, failed: appLocalizations.resetSettingsFailed);
  }

  Future<void> _clearData() async {
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.showMessage(
      context: context,
      title: appLocalizations.clearData,
      message: TextSpan(text: appLocalizations.clearDataAndExitTip),
    );
    if (confirmed == true && mounted) {
      await _exitAfter(
        widget.onClearData,
        failed: appLocalizations.clearDataFailed,
      );
    }
  }

  Future<void> _exitAfter(
    AsyncCallback run, {
    required String Function(Object detail) failed,
  }) async {
    setState(() {
      _isExiting = true;
    });
    try {
      await run();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isExiting = false;
      });
      _showNotice(failed('$error'));
      return;
    }
    await widget.onExit();
  }

  Future<void> _exit() async {
    setState(() {
      _isExiting = true;
    });
    await widget.onExit();
  }

  /// The data is another app's, not there yet, or fine on a disk that takes
  /// nothing more, or clearing it takes the originals not put back with it. An
  /// app signed without its group reaches none.
  bool get _mayClearData => switch (widget.error) {
    HostFailure(fault: _?) => false,
    CoreMethodException(details: {'target': 'disk'}) => false,
    CoreMethodException(code: 'not_put_back') => false,
    NoSharedDirectoryException() => false,
    _ => true,
  };

  Widget _clearDataButton() {
    return ElasticButton(
      child: TextButton.icon(
        onPressed: _isExiting ? null : _clearData,
        style: ButtonStyle.from(foregroundColor: context.colorScheme.error),
        icon: const GlyphIcon(AppGlyphs.broom, size: 18),
        label: Text(context.appLocalizations.clearData),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return Surface(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 32, 16, 24),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: _maxContentWidth,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              DecoratedBox(
                                decoration: ShapeDecoration(
                                  color: colorScheme.errorContainer,
                                  shape: AppShape.full,
                                ),
                                child: SizedBox.square(
                                  dimension: 56,
                                  child: Center(
                                    child: GlyphIcon(
                                      AppGlyphs.warning,
                                      size: 28,
                                      color: colorScheme.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              Text(
                                appLocalizations.initFailed,
                                style: AppTextStyle.title2.of(
                                  context,
                                  emphasized: true,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _tip(widget.error, appLocalizations),
                                style: AppTextStyle.subheadline
                                    .of(context)
                                    .copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                      height: 1.6,
                                    ),
                              ),
                              const SizedBox(height: 28),
                              _ErrorSection(
                                label: appLocalizations.errorDetails,
                                text: startupErrorText(widget.error),
                                backgroundColor: colorScheme.errorContainer,
                                style: AppTextStyle.subheadline
                                    .of(context, emphasized: true)
                                    .copyWith(
                                      color: colorScheme.onErrorContainer,
                                    ),
                              ),
                              const SizedBox(height: 20),
                              _ErrorSection(
                                label: appLocalizations.stackTrace,
                                text: widget.stack.toString(),
                                backgroundColor: context.raisedSurfaceLevel
                                    .colorOf(colorScheme),
                                style: AppTextStyle.footnote
                                    .of(context)
                                    .copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                      fontFamily: 'monospace',
                                      height: 1.5,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 16,
                    child: _Notice(notice: _notice),
                  ),
                ],
              ),
            ),
            _ErrorActionBar(
              maxWidth: _maxContentWidth,
              children: [
                if (_mayClearData) _clearDataButton(),
                ElasticButton(
                  child: OutlinedButton.icon(
                    onPressed: _copyDetails,
                    icon: const GlyphIcon(AppGlyphs.copy, size: 18),
                    label: Text(appLocalizations.copy),
                  ),
                ),
                ElasticButton(
                  child: FilledButton(
                    onPressed: _isExiting ? null : _exit,
                    child: Text(appLocalizations.exit),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _tip(Object error, AppLocalizations l10n) => switch (error) {
  HostFailure(fault: final fault?) => switch (fault) {
    HostFault.notWritable => l10n.portableNotWritable,
    HostFault.inUse => l10n.portableInUse,
    HostFault.notCopied => l10n.portableNotCopied,
    HostFault.notItsApp => l10n.initFailedTip,
  },
  CoreMethodException(details: {'target': 'disk'}, :final message) =>
    l10n.storageFailed(message),
  CoreMethodException(details: {'target': 'erase'}, :final message) =>
    l10n.settingsNotCleared(message),
  CoreMethodException(code: 'not_put_back', :final message) =>
    l10n.filesNotPutBack(message),
  NoSharedDirectoryException() => l10n.noSharedDirectory,
  _ => l10n.initFailedTip,
};

class _Notice extends StatelessWidget {
  const _Notice({required this.notice});

  final ValueListenable<({String text, bool visible})?> notice;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return ValueListenableBuilder(
      valueListenable: notice,
      builder: (context, value, _) {
        if (value == null) {
          return const SizedBox.shrink();
        }
        return IgnorePointer(
          child: AnimatedOpacity(
            opacity: value.visible ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: Semantics(
              liveRegion: value.visible,
              child: Center(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: colorScheme.inverseSurface,
                    shape: AppShape.lg,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Text(
                      value.text,
                      style: AppTextStyle.subheadline
                          .of(context)
                          .copyWith(color: colorScheme.onInverseSurface),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ErrorSection extends StatelessWidget {
  final String label;
  final String text;
  final Color backgroundColor;
  final TextStyle? style;

  const _ErrorSection({
    required this.label,
    required this.text,
    required this.backgroundColor,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: AppTextStyle.subheadline.of(context, emphasized: true),
        ),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: ShapeDecoration(
            color: backgroundColor,
            shape: AppShape.xl,
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SelectableText(text, style: style),
          ),
        ),
      ],
    );
  }
}

class _ErrorActionBar extends StatelessWidget {
  final double maxWidth;
  final List<Widget> children;

  const _ErrorActionBar({required this.maxWidth, required this.children});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: SurfaceLevel.page.colorOf(context.colorScheme),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                overflowSpacing: 8,
                overflowAlignment: OverflowBarAlignment.end,
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
