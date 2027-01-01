part of '../action.dart';

@Riverpod(keepAlive: true)
class ScriptsAction extends _$ScriptsAction {
  final _writes = SerialTaskScheduler();

  @override
  void build() {}

  Future<bool> save(String label, String text, {int? id, String? url}) =>
      _writes.run(() async {
        if (id == null) {
          final script = Script.create(label: label, url: url);
          await withStagedFile(
            utf8.encode(text),
            (file) => host.client.send(
              HostApi.scriptsCreate(row: scriptRow(script), file: file),
            ),
          );
          return true;
        }
        final script = await _stored(id);
        if (script == null || !ref.mounted) return false;
        final now = script.copyWith(lastUpdateTime: DateTime.now());
        Future<bool> put(String? file) => host.client.edit(
          HostApi.scriptsUpdate(
            id: id,
            expect: {'url': script.url},
            set: {
              'label': label,
              'last_update_time': scriptRow(now)['last_update_time'],
            },
            file: file,
          ),
        );
        // A file ends a download under way, even one with the same text.
        return await script.content == text
            ? put(null)
            : withStagedFile(utf8.encode(text), put);
      });

  Future<Script?> _stored(int id) async =>
      (await host.client.scripts()).firstWhereOrNull((item) => item.id == id);

  Future<void> deleteScript(int id) => _writes.run(() async {
    if (!ref.mounted) return;
    await ref.read(profilesProvider.notifier).delScript(id);
  });

  Future<void> updateScript(Script script) =>
      _landed(host.client.updateResource(ResourceScript(id: script.id)));

  /// False when [script] was deleted, moved or edited during the download.
  Future<bool> changeUrl(Script script, String url) =>
      _landed(host.client.moveResource(ResourceScript(id: script.id), url));
}
