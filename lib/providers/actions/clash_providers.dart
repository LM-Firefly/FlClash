part of '../action.dart';

@Riverpod(keepAlive: true)
class ClashProvidersAction extends _$ClashProvidersAction {
  @override
  void build() {}

  Future<void> add(ClashProvider provider, {List<int>? content}) => _landed(
    content == null
        ? host.client.addRuleSet(provider)
        : withStagedFile(
            content,
            (file) => host.client.addRuleSet(provider, file: file),
          ),
  );

  Future<void> change(
    ClashProvider provider, {
    required ClashProvider previous,
    List<int>? content,
  }) async {
    final name = provider.label == previous.label ? null : provider.label;
    if (content != null) {
      await _landed(
        withStagedFile(
          content,
          (file) => host.client.rewriteRuleSet(provider.id, file, name: name),
        ),
      );
    } else if (provider.url != previous.url) {
      await _landed(
        host.client.moveResource(
          ResourceRuleSet(id: provider.id),
          provider.url,
          name: name,
        ),
      );
    } else {
      ref.read(clashProvidersProvider.notifier).put(provider);
    }
  }

  /// A subscription's set can share the name, so match by path.
  Future<ClashProvider?> remoteProviderOf(ExternalProvider external) async {
    final path = external.path;
    if (external.vehicleType != 'File' ||
        external.kind != ProviderKind.rule ||
        path == null) {
      return null;
    }
    for (final provider in await host.client.ruleSets()) {
      if (provider.isRemote && await provider.path == path) {
        return provider;
      }
    }
    return null;
  }

  void delProvider(ClashProvider provider) =>
      ref.read(clashProvidersProvider.notifier).del(provider.id);

  Future<List<Profile>> profilesUsing(ClashProvider provider) {
    return profilesReferencing(ProviderKind.rule, provider.label);
  }

  Future<List<Profile>> profilesReferencing(
    ProviderKind kind,
    String name,
  ) async {
    final ids = switch (kind) {
      ProviderKind.proxy => await host.client.proxyProviderUsers(name),
      ProviderKind.rule => await host.client.ruleSetUsers(name),
    };
    return [
      for (final profile in ref.read(profilesProvider))
        if (ids.contains(profile.id)) profile,
    ];
  }
}
