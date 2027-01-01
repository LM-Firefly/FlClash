part of '../action.dart';

/// False when what changed meanwhile won over it.
Future<bool> _landed(Future<void> asked) async {
  try {
    await asked;
    return true;
  } on CoreMethodException catch (error) {
    if (error.details case {'state': 'superseded'}) return false;
    throw resourceError(error);
  }
}

/// Why the host does not take what a file holds, or null.
Future<String?> _refusalOf(Future<void> asked) async {
  try {
    await asked;
    return null;
  } on CoreMethodException catch (error) {
    if (error.kind != 'rejected' || _refusesAgeKey(error)) {
      throw resourceError(error);
    }
    return error.message;
  }
}

bool _refusesAgeKey(Object error) =>
    error is CoreMethodException &&
    const {'age_key_invalid', 'age_undecryptable'}.contains(error.code);

Exception resourceError(CoreMethodException error) => switch (error.details) {
  {'path': 'age_secret_key'} => const AgeSecretKeyRequiredException(),
  {'path': 'module'} => MessageException(
    currentAppLocalizations.mitmModuleInvalid,
  ),
  {'path': 'icon_set'} => MessageException(
    currentAppLocalizations.invalidIconSet,
  ),
  {'target': 'core'} => MessageException(
    currentAppLocalizations.coreUnavailableTip,
  ),
  {'kind': 'timeout'} => MessageException(
    currentAppLocalizations.networkTimeoutError,
  ),
  {'kind': 'unavailable' || 'payload_too_large'} => MessageException(
    currentAppLocalizations.networkRequestFailed(error.message),
  ),
  _ => error,
};

UpdatingMessage _failureOf(String label, Object error) => UpdatingMessage(
  label: label,
  message: userFacingErrorMessage(error, currentAppLocalizations),
);

List<UpdatingMessage> _failuresOf(
  List<UpdateFailure> failures,
  Map<String, String> labels,
) => [
  for (final failure in failures)
    _failureOf(
      labels[failure.item] ?? failure.item,
      resourceError(failure.error),
    ),
];

@Riverpod(keepAlive: true)
class ResourcesAction extends _$ResourcesAction {
  @override
  void build() {}

  Future<void> updateRuleProvider(ClashProvider provider) =>
      _landed(host.client.updateResource(ResourceRuleSet(id: provider.id)));

  Future<List<UpdatingMessage>> updateAll() async {
    final failures = await host.client.updateResources();
    return _failuresOf(failures, {
      for (final geo in GeoResource.values) geo.updatingKey: geo.name,
      for (final ruleSet in await host.client.ruleSets())
        ruleSet.updatingKey: ruleSet.label,
      for (final script in await host.client.scripts())
        script.updatingKey: script.label,
      for (final module in await host.client.mitmModules())
        module.updatingKey: module.name,
      for (final iconSet in await host.client.iconSets())
        iconSet.updatingKey: iconSet.name,
    });
  }

  /// Throws only what no row shows.
  Future<List<UpdatingMessage>> failuresOf(
    String key,
    String label,
    Future<void> Function() ask,
  ) async {
    try {
      await ask();
    } catch (_) {
      if (!ref.read(updateFailuresProvider).containsKey(key)) {
        rethrow;
      }
    }
    await _ended(key);
    final failure = ref.read(updateFailuresProvider)[key];
    return _failuresOf([?failure], {key: label});
  }

  Future<void> _ended(String key) async {
    final ended = Completer<void>();
    final updating = ref.listen(updatingKeysProvider, (_, next) {
      if (!ended.isCompleted && !next.contains(key)) {
        ended.complete();
      }
    }, fireImmediately: true);
    try {
      await ended.future;
    } finally {
      updating.close();
    }
  }
}
