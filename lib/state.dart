import 'dart:async';

import 'package:fl_clash/core/error_message.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'common/common.dart';
import 'enum/enum.dart';
import 'models/models.dart';

class GlobalState {
  static GlobalState? _instance;
  GlobalKey<NavigatorState> get navigatorKey => rootNavigatorKey;
  late String appEnv;
  late PackageInfo packageInfo;
  late Measure measure;
  late ProviderContainer container;

  bool get isPre => appEnv != 'stable';

  bool get canCrashCore => canCrashCoreFor(isDebug: kDebugMode, appEnv: appEnv);

  @visibleForTesting
  static bool canCrashCoreFor({required bool isDebug, required String appEnv}) {
    return isDebug || appEnv == 'dev';
  }

  bool isAttach = false;

  GlobalState._internal();

  factory GlobalState() {
    _instance ??= GlobalState._internal();
    return _instance!;
  }

  /// One that is lost cannot be told of, which would be a line itself.
  void addLog(LogLevel level, String line) {
    final entry = {
      'level': level.name,
      'time': DateTime.now().millisecondsSinceEpoch,
      'text': line,
    };
    unawaited(host.client.tell('records.log', entry).catchError((_) {}));
  }

  Future<T?> loadingRun<T>(
    FutureOr<T> Function() futureFunction, {
    String? title,
    required LoadingTag? tag,
    bool silence = false,
  }) async {
    return keepOpenDuring(
      () => globalState.safeRun(
        futureFunction,
        silence: silence,
        title: title,
        onStart: () {
          if (tag != null) {
            container.read(loadingProvider(tag).notifier).start();
          }
        },
        onEnd: () {
          if (tag != null) {
            container.read(loadingProvider(tag).notifier).stop();
          }
        },
      ),
    );
  }

  /// Concurrent [loadingRun]s would let the first to finish clear [tag].
  Future<void> batchRun<T>(
    List<T> items,
    Future<void> Function(T item) task, {
    required int concurrency,
    required LoadingTag? tag,
    String Function(T item)? labelOf,
  }) async {
    final pool = TaskPool(concurrency);
    final failures = List<UpdatingMessage?>.filled(items.length, null);
    await loadingRun(
      () => Future.wait([
        for (final (index, item) in items.indexed)
          pool.run(() async {
            try {
              await task(item);
            } catch (e) {
              final label = labelOf?.call(item) ?? '#${index + 1}';
              final message = userFacingErrorMessage(
                e,
                currentAppLocalizations,
              );
              commonPrint.log(
                '$label ===> ${compactError(e)}',
                logLevel: LogLevel.warning,
              );
              failures[index] = UpdatingMessage(label: label, message: message);
            }
          }),
      ]),
      tag: tag,
    );
    dialogs.showFailures(failures.nonNulls.toList());
  }

  Future<T?> safeRun<T>(
    FutureOr<T> Function() futureFunction, {
    String? title,
    VoidCallback? onStart,
    VoidCallback? onEnd,
    bool silence = true,
  }) async {
    try {
      onStart?.call();
      return await futureFunction();
    } catch (e, s) {
      commonPrint.log(
        title == null
            ? '${compactError(e)}, $s'
            : '$title ===> ${compactError(e)}, $s',
        logLevel: LogLevel.warning,
      );
      final message = userFacingErrorMessage(e, currentAppLocalizations);
      if (silence) {
        dialogs.showBanner(message, level: BannerLevel.error);
      } else {
        unawaited(
          dialogs.showAlert(
            title: title ?? currentAppLocalizations.tip,
            message: TextSpan(text: message),
          ),
        );
      }
      return null;
    } finally {
      onEnd?.call();
    }
  }
}

final globalState = GlobalState();
