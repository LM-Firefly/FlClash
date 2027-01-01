import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/dialog.dart';
import 'package:fl_clash/core/api/core_client.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/errors.dart';

typedef HostCall<T> = ({String method, JsonMap params, Decoder<T> decode});

typedef HostStream<S, E> = ({
  String method,
  Decoder<S> snapshot,
  Decoder<E> event,
});

final class HostHello implements SessionHello {
  final int client;
  @override
  final int maxMessage;

  HostHello.fromJson(JsonMap json)
    : client = json['client'] as int,
      maxMessage = (json['limits'] as JsonMap)['maxMessage'] as int;
}

final class HostUpdate {
  final int rev;
  final JsonMap topics;

  const HostUpdate(this.rev, this.topics);

  factory HostUpdate.fromJson(JsonMap json) =>
      HostUpdate(json['rev'] as int, json['topics'] as JsonMap);
}

final class HostClient extends RpcClient<HostHello> {
  HostClient(super._channel, {required super.clientVersion})
    : super(hello: 'host.hello', readHello: HostHello.fromJson);

  /// Never sent again: a lost answer leaves its outcome to the next update.
  Future<({int rev, T result})> command<T>(
    String method, {
    Object? params,
    required Decoder<T> decode,
    Duration? timeout,
  }) async {
    try {
      return await call(
        method,
        params: params,
        decode: (answer) {
          final body = answer as JsonMap;
          return (rev: body['rev'] as int, result: decode(body['result']));
        },
        timeout: timeout,
      );
    } on CoreMethodException catch (e) {
      if (e.code == 'not_put_back') {
        dialogs.showKept(currentAppLocalizations.filesNotPutBack(e.message));
      }
      rethrow;
    }
  }

  Future<T> ask<T>(
    String method,
    JsonMap params,
    Decoder<T> decode, {
    Duration? timeout,
  }) async {
    final (rev: _, :result) = await command(
      method,
      params: params,
      decode: decode,
      timeout: timeout,
    );
    return result;
  }

  Future<T> send<T>(HostCall<T> call, {Duration? timeout}) =>
      ask(call.method, call.params, call.decode, timeout: timeout);

  Stream<WatchFrame<S, E>> open<S, E>(HostStream<S, E> stream) => watch(
    stream.method,
    decodeSnapshot: stream.snapshot,
    decodeEvent: stream.event,
  );

  Future<void> tell(String method, [JsonMap params = const {}]) =>
      ask<void>(method, params, (_) {});

  /// False when the row is gone or no longer what `expect` says.
  Future<bool> edit(HostCall<Object?> call) async => await send(call) as bool;

  /// None is sent while the listener is paused; it then gets the last value.
  Stream<HostUpdate> updates() => watch<HostUpdate, HostUpdate>(
    'state.watch',
    decodeSnapshot: (snapshot) => HostUpdate.fromJson(snapshot as JsonMap),
    decodeEvent: HostUpdate.fromJson,
    credit: 1,
  ).expand((frame) => [?frame.snapshot, ...frame.events]);
}
