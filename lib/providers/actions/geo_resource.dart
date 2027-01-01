part of '../action.dart';

@Riverpod(keepAlive: true)
class GeoResourceAction extends _$GeoResourceAction {
  /// Those the user asked for, whose rows look the same where nothing was new.
  final _asked = <GeoResource>{};

  @override
  void build() {
    ref.listen(coreStatusProvider, (_, next) {
      if (next != CoreStatus.connected) {
        forgetUpdates();
      }
    });
  }

  /// Completes once the Core has accepted the update, not once it finishes.
  /// Callers that need its end watch [isUpdatingProvider] for the key to clear.
  Future<void> updateGeoResource(GeoResource geoResource) async {
    final isFirst = _asked.add(geoResource);
    try {
      await host.client.updateResource(ResourceGeo(id: geoResource.name));
    } catch (_) {
      if (isFirst) {
        _asked.remove(geoResource);
      }
      rethrow;
    }
  }

  void handleCoreUpdate(String geoType, ResourcePhase phase) {
    if (phase == ResourcePhase.updating) {
      return;
    }
    final geoResource = GeoResource.fromJson(geoType.toLowerCase());
    if (_asked.remove(geoResource) && phase == ResourcePhase.unchanged) {
      dialogs.showBanner(currentAppLocalizations.geoSkipped(geoResource.name));
    }
  }

  void forgetUpdates() => _asked.clear();

  void updateGeoResourceUrl(GeoResource geoResource, String newUrl) {
    if (!newUrl.isUrl) {
      throw ArgumentError.value(newUrl, 'newUrl', 'Not a valid URL');
    }
    ref.read(patchClashConfigProvider.notifier).update((state) {
      return state.copyWith(geoXUrl: {...state.geoXUrl, geoResource: newUrl});
    });
  }
}
