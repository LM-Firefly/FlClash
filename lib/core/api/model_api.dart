import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

import 'core_api.dart';
import 'dto.dart';

extension ModelTools on CoreApi {
  Future<MitmCertificate?> getMitmCertificate() async {
    final certificate = await mitmCertificate();
    return certificate == null ? null : MitmCertificate.fromJson(certificate);
  }

  Future<MitmCheck> checkMitmRules(MitmRules rules) async =>
      mitmCheckOf(await validateMitm(rules.toJson()));

  /// [map] runs where the answer is decoded, as [CoreApi.readMitmModule]'s
  /// `read` does.
  Future<T> getMitmModuleRead<T>(
    String text, {
    Map<String, String> arguments = const {},
    Map<String, String> attachments = const {},
    String language = '',
    String systemVersion = '',
    required T Function(MitmModuleRead read, MitmCheck check) map,
  }) => readMitmModule(
    text,
    arguments: arguments,
    attachments: attachments,
    language: language,
    systemVersion: systemVersion,
    read: _moduleReader(map),
  );

  static T Function(JsonMap answer) _moduleReader<T>(
    T Function(MitmModuleRead read, MitmCheck check) map,
  ) =>
      (answer) => map(MitmModuleRead.fromJson(answer), mitmCheckOf(answer));

  static MitmCheck mitmCheckOf(Map<String, Object?> result) {
    Map<MitmList, Map<int, T>> byLine<T>(
      Object? lists,
      T? Function(Map item) valueOf,
    ) => {
      if (lists is Map)
        for (final list in MitmList.values)
          if (lists[list.key] case final List items)
            list: {
              for (final item in items)
                if (item case {'index': final num index})
                  index.toInt(): ?valueOf(item),
            },
    };
    return (
      issues: byLine(
        result['issues'],
        (item) => switch (item['message']) {
          final String message => message,
          _ => null,
        },
      ),
      views: byLine(result['views'], (item) => _lineView(item['view'])),
    );
  }

  /// Null for a kind of line this build does not know.
  static MitmLineView? _lineView(Object? json) {
    if (json is! Map) {
      return null;
    }
    try {
      return MitmLineView.fromJson(Map<String, Object?>.from(json));
    } on Object {
      return null;
    }
  }
}

extension ModelApi on CoreApi {
  Future<RuleTable> getRules() async => RuleTable.fromJson(await ruleList());

  Future<List<MitmModuleStatus>> getMitmModuleStatus() async {
    final status = await mitmModuleStatus();
    return [
      for (final module in status['modules'] as List? ?? const [])
        MitmModuleStatus.fromJson(Map<String, Object?>.from(module as Map)),
    ];
  }

  Future<MitmExchangeList> getMitmExchanges(int connectionId) async =>
      MitmExchangeList.fromJson(
        Map<String, Object?>.from(await mitmExchanges(connectionId) as Map),
      );

  /// Null once the Core no longer keeps the request.
  Future<MitmExchange?> getMitmExchange(int id) async {
    final exchange = await mitmExchange(id);
    return exchange is Map
        ? MitmExchange.fromJson(Map<String, Object?>.from(exchange))
        : null;
  }

  /// Null once the Core no longer keeps the request.
  Future<MitmBody?> getMitmBody(int id, {required bool response}) async {
    final body = await mitmBody(id, response: response);
    return body is Map
        ? MitmBody.fromJson(Map<String, Object?>.from(body))
        : null;
  }

  /// The Core holds the run to the script's own timeout, up to an hour.
  Future<MitmScriptOutput> runMitmModule(String name) async =>
      MitmScriptOutput.fromJson(
        Map<String, Object?>.from(
          await runMitmScript(name, guard: const Duration(hours: 1, minutes: 1))
              as Map,
        ),
      );
}
