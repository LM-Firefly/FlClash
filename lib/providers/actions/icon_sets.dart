part of '../action.dart';

@Riverpod(keepAlive: true)
class IconSetsAction extends _$IconSetsAction {
  @override
  void build() {}

  Future<void> importUrl(String url, {String name = ''}) =>
      _add(IconSet(id: snowflake.id, name: name, url: url), url.urlFileName);

  Future<void> importContent(String fileName, List<int> content) =>
      withStagedFile(
        content,
        (file) => _add(
          IconSet(id: snowflake.id, name: ''),
          fileName,
          file: file,
        ),
      );

  Future<void> _add(IconSet iconSet, String fileName, {String? file}) {
    final stem = fileName.fileStem.trim();
    return _landed(
      host.client.addIconSet(
        iconSet,
        fallback: stem.isEmpty ? currentAppLocalizations.iconSets : stem,
        file: file,
      ),
    );
  }

  Future<void> sync(IconSet iconSet) =>
      _landed(host.client.updateResource(ResourceIconSet(id: iconSet.id)));

  Future<void> edit(IconSet iconSet, String name, {String? url}) async {
    final renamed = name.isEmpty || name == iconSet.name ? null : name;
    if (url != null) {
      await _landed(
        host.client.moveResource(
          ResourceIconSet(id: iconSet.id),
          url,
          name: renamed,
        ),
      );
    } else if (renamed != null) {
      await host.client.edit(
        HostApi.iconSetsUpdate(
          id: iconSet.id,
          expect: {'url': iconSet.url},
          set: {'name': renamed},
        ),
      );
    }
  }
}
