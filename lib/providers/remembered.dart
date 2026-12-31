import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/generated/host_api.dart' show HostApi;
import 'package:fl_clash/host/run.dart' show rememberedTopic;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'config.dart';

part 'generated/remembered.g.dart';

/// The JSON of what the app last found, by key, for pages to open with.
@Riverpod(keepAlive: true)
class Remembered extends _$Remembered {
  @override
  Map<String, String> build() => followTopic(
    ref,
    rememberedTopic,
    usual: const {},
    show: (found) => state = found,
  );

  void keep(String key, Object? found) {
    final value = json.encode(found);
    if (state[key] == value || !hasHost) {
      return;
    }
    unawaited(
      host.cache
          .change(
            host.cache.of(rememberedTopic),
            (held) => {...held, key: value},
            HostApi.rememberedPut(key: key, value: value),
          )
          .then<void>(
            (_) {},
            onError: (Object error) => commonPrint.log(
              'The last $key was not kept: ${compactError(error)}',
              logLevel: LogLevel.warning,
            ),
          ),
    );
  }
}

/// Null too where what is held cannot be read.
@riverpod
Object? lastFound(Ref ref, String key) {
  final held = ref.watch(rememberedProvider.select((found) => found[key]));
  try {
    return held == null ? null : json.decode(held);
  } on FormatException {
    return null;
  }
}
