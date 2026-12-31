import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/providers/run.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Asks for the password the host needs to start a privileged Core on a Linux
/// without a polkit agent.
class PasswordManager extends ConsumerStatefulWidget {
  final Widget child;

  const PasswordManager({super.key, required this.child});

  @override
  ConsumerState<PasswordManager> createState() => _PasswordManagerState();
}

class _PasswordManagerState extends ConsumerState<PasswordManager> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(wantedPasswordProvider, (_, request) {
      if (request != null) {
        unawaited(_ask(request));
      }
    });
  }

  Future<void> _ask(PasswordRequest request) async {
    await windowPort?.show();
    if (!_isWanted(request)) {
      return;
    }
    final password = await dialogs.showCommonDialog<String>(
      child: _PasswordBox(request),
    );
    if (!_isWanted(request)) {
      return;
    }
    try {
      await host.client.answerPassword(request.number, password);
    } catch (error) {
      commonPrint.log(
        'The password was not taken: ${compactError(error)}',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  bool _isWanted(PasswordRequest request) =>
      mounted && ref.read(wantedPasswordProvider) == request;

  @override
  Widget build(BuildContext context) => widget.child;
}

class _PasswordBox extends ConsumerWidget {
  final PasswordRequest request;

  const _PasswordBox(this.request);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final route = ModalRoute.of(context);
    final isWanted = ref.watch(
      wantedPasswordProvider.select((wanted) => wanted == request),
    );
    if (!isWanted) {
      runAfterFrame(() {
        // It is also withdrawn once answered, as this box is closing by itself.
        if (route != null && route.isActive) {
          route.navigator?.removeRoute(route);
        }
      });
    }
    final appLocalizations = context.appLocalizations;
    return InputDialog(
      title: appLocalizations.sudoPasswordTitle,
      value: '',
      labelText: appLocalizations.password,
      obscureText: true,
    );
  }
}
