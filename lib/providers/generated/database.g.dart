// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../database.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(customGroupNames)
final customGroupNamesProvider = CustomGroupNamesProvider._();

final class CustomGroupNamesProvider
    extends
        $FunctionalProvider<
          AsyncValue<Set<String>>,
          Set<String>,
          Stream<Set<String>>
        >
    with $FutureModifier<Set<String>>, $StreamProvider<Set<String>> {
  CustomGroupNamesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'customGroupNamesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$customGroupNamesHash();

  @$internal
  @override
  $StreamProviderElement<Set<String>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<Set<String>> create(Ref ref) {
    return customGroupNames(ref);
  }
}

String _$customGroupNamesHash() => r'8c0bc8c96a0c9f15eaad6bb9d58f5e013a5150b8';

@ProviderFor(Profiles)
final profilesProvider = ProfilesProvider._();

final class ProfilesProvider
    extends $NotifierProvider<Profiles, List<Profile>> {
  ProfilesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'profilesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$profilesHash();

  @$internal
  @override
  Profiles create() => Profiles();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<Profile> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<Profile>>(value),
    );
  }
}

String _$profilesHash() => r'550692fa9d29bfd039257b6afaadb8752187e1ff';

abstract class _$Profiles extends $Notifier<List<Profile>> {
  List<Profile> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<Profile>, List<Profile>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<Profile>, List<Profile>>,
              List<Profile>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(Scripts)
final scriptsProvider = ScriptsProvider._();

final class ScriptsProvider
    extends $StreamNotifierProvider<Scripts, List<Script>> {
  ScriptsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'scriptsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$scriptsHash();

  @$internal
  @override
  Scripts create() => Scripts();
}

String _$scriptsHash() => r'0d9c955e296d829f7382873d351e17f0d4916ab3';

abstract class _$Scripts extends $StreamNotifier<List<Script>> {
  Stream<List<Script>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<List<Script>>, List<Script>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<Script>>, List<Script>>,
              AsyncValue<List<Script>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Whether a module is on, as last found until the modules are read.

@ProviderFor(shownHasModule)
final shownHasModuleProvider = ShownHasModuleProvider._();

/// Whether a module is on, as last found until the modules are read.

final class ShownHasModuleProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// Whether a module is on, as last found until the modules are read.
  ShownHasModuleProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'shownHasModuleProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$shownHasModuleHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return shownHasModule(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$shownHasModuleHash() => r'4b7d5ba9feae164a589934b41d143a7ce88b43fa';

@ProviderFor(MitmModules)
final mitmModulesProvider = MitmModulesProvider._();

final class MitmModulesProvider
    extends $StreamNotifierProvider<MitmModules, List<MitmModule>> {
  MitmModulesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mitmModulesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mitmModulesHash();

  @$internal
  @override
  MitmModules create() => MitmModules();
}

String _$mitmModulesHash() => r'4d2b995b3128369e2a0b1ba85eef85847fc354c5';

abstract class _$MitmModules extends $StreamNotifier<List<MitmModule>> {
  Stream<List<MitmModule>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<MitmModule>>, List<MitmModule>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<MitmModule>>, List<MitmModule>>,
              AsyncValue<List<MitmModule>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(ClashProviders)
final clashProvidersProvider = ClashProvidersProvider._();

final class ClashProvidersProvider
    extends $StreamNotifierProvider<ClashProviders, List<ClashProvider>> {
  ClashProvidersProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'clashProvidersProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$clashProvidersHash();

  @$internal
  @override
  ClashProviders create() => ClashProviders();
}

String _$clashProvidersHash() => r'40e75db4d427b52207f3469d510bcfac1f5a9edf';

abstract class _$ClashProviders extends $StreamNotifier<List<ClashProvider>> {
  Stream<List<ClashProvider>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<ClashProvider>>, List<ClashProvider>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<ClashProvider>>, List<ClashProvider>>,
              AsyncValue<List<ClashProvider>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(IconSets)
final iconSetsProvider = IconSetsProvider._();

final class IconSetsProvider
    extends $StreamNotifierProvider<IconSets, List<IconSet>> {
  IconSetsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'iconSetsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$iconSetsHash();

  @$internal
  @override
  IconSets create() => IconSets();
}

String _$iconSetsHash() => r'c31f41fcb6f78200504b213a873b3a82bdb75260';

abstract class _$IconSets extends $StreamNotifier<List<IconSet>> {
  Stream<List<IconSet>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<List<IconSet>>, List<IconSet>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<IconSet>>, List<IconSet>>,
              AsyncValue<List<IconSet>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(GlobalRules)
final globalRulesProvider = GlobalRulesProvider._();

final class GlobalRulesProvider
    extends $StreamNotifierProvider<GlobalRules, List<Rule>> {
  GlobalRulesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'globalRulesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$globalRulesHash();

  @$internal
  @override
  GlobalRules create() => GlobalRules();
}

String _$globalRulesHash() => r'5f159748b85bba5b6e2255233a8893edbbee423f';

abstract class _$GlobalRules extends $StreamNotifier<List<Rule>> {
  Stream<List<Rule>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<List<Rule>>, List<Rule>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<Rule>>, List<Rule>>,
              AsyncValue<List<Rule>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(profileGroupsCount)
final profileGroupsCountProvider = ProfileGroupsCountFamily._();

final class ProfileGroupsCountProvider
    extends $FunctionalProvider<AsyncValue<int>, int, Stream<int>>
    with $FutureModifier<int>, $StreamProvider<int> {
  ProfileGroupsCountProvider._({
    required ProfileGroupsCountFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'profileGroupsCountProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$profileGroupsCountHash();

  @override
  String toString() {
    return r'profileGroupsCountProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<int> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<int> create(Ref ref) {
    final argument = this.argument as int;
    return profileGroupsCount(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ProfileGroupsCountProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$profileGroupsCountHash() =>
    r'9a5b5969aca2872230f17ae7f9f9165fef0f5c83';

final class ProfileGroupsCountFamily extends $Family
    with $FunctionalFamilyOverride<Stream<int>, int> {
  ProfileGroupsCountFamily._()
    : super(
        retry: null,
        name: r'profileGroupsCountProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  ProfileGroupsCountProvider call(int profileId) =>
      ProfileGroupsCountProvider._(argument: profileId, from: this);

  @override
  String toString() => r'profileGroupsCountProvider';
}

/// What the standard extension adds to a profile, or a custom profile's rules.

@ProviderFor(ProfileRules)
final profileRulesProvider = ProfileRulesFamily._();

/// What the standard extension adds to a profile, or a custom profile's rules.
final class ProfileRulesProvider
    extends $StreamNotifierProvider<ProfileRules, List<Rule>> {
  /// What the standard extension adds to a profile, or a custom profile's rules.
  ProfileRulesProvider._({
    required ProfileRulesFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'profileRulesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$profileRulesHash();

  @override
  String toString() {
    return r'profileRulesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  ProfileRules create() => ProfileRules();

  @override
  bool operator ==(Object other) {
    return other is ProfileRulesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$profileRulesHash() => r'a8ab0ca16e22b2e8916cba6fdc91d697496eb598';

/// What the standard extension adds to a profile, or a custom profile's rules.

final class ProfileRulesFamily extends $Family
    with
        $ClassFamilyOverride<
          ProfileRules,
          AsyncValue<List<Rule>>,
          List<Rule>,
          Stream<List<Rule>>,
          int
        > {
  ProfileRulesFamily._()
    : super(
        retry: null,
        name: r'profileRulesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// What the standard extension adds to a profile, or a custom profile's rules.

  ProfileRulesProvider call(int profileId) =>
      ProfileRulesProvider._(argument: profileId, from: this);

  @override
  String toString() => r'profileRulesProvider';
}

/// What the standard extension adds to a profile, or a custom profile's rules.

abstract class _$ProfileRules extends $StreamNotifier<List<Rule>> {
  late final _$args = ref.$arg as int;
  int get profileId => _$args;

  Stream<List<Rule>> build(int profileId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<List<Rule>>, List<Rule>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<Rule>>, List<Rule>>,
              AsyncValue<List<Rule>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

@ProviderFor(ProxyGroups)
final proxyGroupsProvider = ProxyGroupsFamily._();

final class ProxyGroupsProvider
    extends $StreamNotifierProvider<ProxyGroups, List<ProxyGroup>> {
  ProxyGroupsProvider._({
    required ProxyGroupsFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'proxyGroupsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$proxyGroupsHash();

  @override
  String toString() {
    return r'proxyGroupsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  ProxyGroups create() => ProxyGroups();

  @override
  bool operator ==(Object other) {
    return other is ProxyGroupsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$proxyGroupsHash() => r'e237f8b5722a117f01b1a06ac92075d7bdcf6f0d';

final class ProxyGroupsFamily extends $Family
    with
        $ClassFamilyOverride<
          ProxyGroups,
          AsyncValue<List<ProxyGroup>>,
          List<ProxyGroup>,
          Stream<List<ProxyGroup>>,
          int
        > {
  ProxyGroupsFamily._()
    : super(
        retry: null,
        name: r'proxyGroupsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  ProxyGroupsProvider call(int profileId) =>
      ProxyGroupsProvider._(argument: profileId, from: this);

  @override
  String toString() => r'proxyGroupsProvider';
}

abstract class _$ProxyGroups extends $StreamNotifier<List<ProxyGroup>> {
  late final _$args = ref.$arg as int;
  int get profileId => _$args;

  Stream<List<ProxyGroup>> build(int profileId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<ProxyGroup>>, List<ProxyGroup>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<ProxyGroup>>, List<ProxyGroup>>,
              AsyncValue<List<ProxyGroup>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

@ProviderFor(CustomProxies)
final customProxiesProvider = CustomProxiesProvider._();

final class CustomProxiesProvider
    extends $StreamNotifierProvider<CustomProxies, List<CustomProxy>> {
  CustomProxiesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'customProxiesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$customProxiesHash();

  @$internal
  @override
  CustomProxies create() => CustomProxies();
}

String _$customProxiesHash() => r'27330fae676ff567f59d96548984bba73775924d';

abstract class _$CustomProxies extends $StreamNotifier<List<CustomProxy>> {
  Stream<List<CustomProxy>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<CustomProxy>>, List<CustomProxy>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<CustomProxy>>, List<CustomProxy>>,
              AsyncValue<List<CustomProxy>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(ProxyDialers)
final proxyDialersProvider = ProxyDialersFamily._();

final class ProxyDialersProvider
    extends $StreamNotifierProvider<ProxyDialers, Map<int, String>> {
  ProxyDialersProvider._({
    required ProxyDialersFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'proxyDialersProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$proxyDialersHash();

  @override
  String toString() {
    return r'proxyDialersProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  ProxyDialers create() => ProxyDialers();

  @override
  bool operator ==(Object other) {
    return other is ProxyDialersProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$proxyDialersHash() => r'77028065ecb29a1a3a6e8ae9a7c1946acad1aeb8';

final class ProxyDialersFamily extends $Family
    with
        $ClassFamilyOverride<
          ProxyDialers,
          AsyncValue<Map<int, String>>,
          Map<int, String>,
          Stream<Map<int, String>>,
          int
        > {
  ProxyDialersFamily._()
    : super(
        retry: null,
        name: r'proxyDialersProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  ProxyDialersProvider call(int profileId) =>
      ProxyDialersProvider._(argument: profileId, from: this);

  @override
  String toString() => r'proxyDialersProvider';
}

abstract class _$ProxyDialers extends $StreamNotifier<Map<int, String>> {
  late final _$args = ref.$arg as int;
  int get profileId => _$args;

  Stream<Map<int, String>> build(int profileId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<Map<int, String>>, Map<int, String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<Map<int, String>>, Map<int, String>>,
              AsyncValue<Map<int, String>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

@ProviderFor(ProfileDisabledRuleIds)
final profileDisabledRuleIdsProvider = ProfileDisabledRuleIdsFamily._();

final class ProfileDisabledRuleIdsProvider
    extends $StreamNotifierProvider<ProfileDisabledRuleIds, List<int>> {
  ProfileDisabledRuleIdsProvider._({
    required ProfileDisabledRuleIdsFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'profileDisabledRuleIdsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$profileDisabledRuleIdsHash();

  @override
  String toString() {
    return r'profileDisabledRuleIdsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  ProfileDisabledRuleIds create() => ProfileDisabledRuleIds();

  @override
  bool operator ==(Object other) {
    return other is ProfileDisabledRuleIdsProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$profileDisabledRuleIdsHash() =>
    r'395a1bca21277ad0cc1591130d4524195d41646c';

final class ProfileDisabledRuleIdsFamily extends $Family
    with
        $ClassFamilyOverride<
          ProfileDisabledRuleIds,
          AsyncValue<List<int>>,
          List<int>,
          Stream<List<int>>,
          int
        > {
  ProfileDisabledRuleIdsFamily._()
    : super(
        retry: null,
        name: r'profileDisabledRuleIdsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  ProfileDisabledRuleIdsProvider call(int profileId) =>
      ProfileDisabledRuleIdsProvider._(argument: profileId, from: this);

  @override
  String toString() => r'profileDisabledRuleIdsProvider';
}

abstract class _$ProfileDisabledRuleIds extends $StreamNotifier<List<int>> {
  late final _$args = ref.$arg as int;
  int get profileId => _$args;

  Stream<List<int>> build(int profileId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<List<int>>, List<int>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<int>>, List<int>>,
              AsyncValue<List<int>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
