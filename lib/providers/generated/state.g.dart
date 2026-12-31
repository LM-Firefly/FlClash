// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../state.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Whether the bar holds the requests page: while HTTP is captured, and once
/// a phone turns that off on the page itself, until the page is left.

@ProviderFor(RequestsInBar)
final requestsInBarProvider = RequestsInBarProvider._();

/// Whether the bar holds the requests page: while HTTP is captured, and once
/// a phone turns that off on the page itself, until the page is left.
final class RequestsInBarProvider
    extends $NotifierProvider<RequestsInBar, bool> {
  /// Whether the bar holds the requests page: while HTTP is captured, and once
  /// a phone turns that off on the page itself, until the page is left.
  RequestsInBarProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'requestsInBarProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$requestsInBarHash();

  @$internal
  @override
  RequestsInBar create() => RequestsInBar();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$requestsInBarHash() => r'893e7e9d77024ba76d582fb2898158ee246e0d19';

/// Whether the bar holds the requests page: while HTTP is captured, and once
/// a phone turns that off on the page itself, until the page is left.

abstract class _$RequestsInBar extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(navigationItemsState)
final navigationItemsStateProvider = NavigationItemsStateProvider._();

final class NavigationItemsStateProvider
    extends
        $FunctionalProvider<
          NavigationItemsState,
          NavigationItemsState,
          NavigationItemsState
        >
    with $Provider<NavigationItemsState> {
  NavigationItemsStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'navigationItemsStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$navigationItemsStateHash();

  @$internal
  @override
  $ProviderElement<NavigationItemsState> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  NavigationItemsState create(Ref ref) {
    return navigationItemsState(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NavigationItemsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NavigationItemsState>(value),
    );
  }
}

String _$navigationItemsStateHash() =>
    r'7bab7b696dddf8dfed1bfed2fd2be256d9b0c34b';

@ProviderFor(currentNavigationItemsState)
final currentNavigationItemsStateProvider =
    CurrentNavigationItemsStateProvider._();

final class CurrentNavigationItemsStateProvider
    extends
        $FunctionalProvider<
          NavigationItemsState,
          NavigationItemsState,
          NavigationItemsState
        >
    with $Provider<NavigationItemsState> {
  CurrentNavigationItemsStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'currentNavigationItemsStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$currentNavigationItemsStateHash();

  @$internal
  @override
  $ProviderElement<NavigationItemsState> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  NavigationItemsState create(Ref ref) {
    return currentNavigationItemsState(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NavigationItemsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NavigationItemsState>(value),
    );
  }
}

String _$currentNavigationItemsStateHash() =>
    r'06fbdc194f4527b945695fe3b72b16e0585fa440';

@ProviderFor(StackedDestinations)
final stackedDestinationsProvider = StackedDestinationsProvider._();

final class StackedDestinationsProvider
    extends $NotifierProvider<StackedDestinations, Set<PageLabel>> {
  StackedDestinationsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'stackedDestinationsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$stackedDestinationsHash();

  @$internal
  @override
  StackedDestinations create() => StackedDestinations();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<PageLabel> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<PageLabel>>(value),
    );
  }
}

String _$stackedDestinationsHash() =>
    r'6e6d613975e22dac2179a36d762d93fc2f03df83';

abstract class _$StackedDestinations extends $Notifier<Set<PageLabel>> {
  Set<PageLabel> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Set<PageLabel>, Set<PageLabel>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Set<PageLabel>, Set<PageLabel>>,
              Set<PageLabel>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(homePages)
final homePagesProvider = HomePagesProvider._();

final class HomePagesProvider
    extends
        $FunctionalProvider<
          NavigationItemsState,
          NavigationItemsState,
          NavigationItemsState
        >
    with $Provider<NavigationItemsState> {
  HomePagesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'homePagesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$homePagesHash();

  @$internal
  @override
  $ProviderElement<NavigationItemsState> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  NavigationItemsState create(Ref ref) {
    return homePages(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NavigationItemsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NavigationItemsState>(value),
    );
  }
}

String _$homePagesHash() => r'e52bff7934e05325f661bd9e3901e8fd34e76f2b';

@ProviderFor(shownPageLabel)
final shownPageLabelProvider = ShownPageLabelProvider._();

final class ShownPageLabelProvider
    extends $FunctionalProvider<PageLabel, PageLabel, PageLabel>
    with $Provider<PageLabel> {
  ShownPageLabelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'shownPageLabelProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$shownPageLabelHash();

  @$internal
  @override
  $ProviderElement<PageLabel> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  PageLabel create(Ref ref) {
    return shownPageLabel(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PageLabel value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PageLabel>(value),
    );
  }
}

String _$shownPageLabelHash() => r'bd61043ded138b459d2d8f79059958dc7ccba137';

@ProviderFor(navigationState)
final navigationStateProvider = NavigationStateProvider._();

final class NavigationStateProvider
    extends
        $FunctionalProvider<NavigationState, NavigationState, NavigationState>
    with $Provider<NavigationState> {
  NavigationStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'navigationStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$navigationStateHash();

  @$internal
  @override
  $ProviderElement<NavigationState> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  NavigationState create(Ref ref) {
    return navigationState(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NavigationState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NavigationState>(value),
    );
  }
}

String _$navigationStateHash() => r'9c9beae404c98419430f83922c5d9aa1dbe3a64a';

@ProviderFor(moreToolsSelectorState)
final moreToolsSelectorStateProvider = MoreToolsSelectorStateProvider._();

final class MoreToolsSelectorStateProvider
    extends
        $FunctionalProvider<
          MoreToolsSelectorState,
          MoreToolsSelectorState,
          MoreToolsSelectorState
        >
    with $Provider<MoreToolsSelectorState> {
  MoreToolsSelectorStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'moreToolsSelectorStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$moreToolsSelectorStateHash();

  @$internal
  @override
  $ProviderElement<MoreToolsSelectorState> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  MoreToolsSelectorState create(Ref ref) {
    return moreToolsSelectorState(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(MoreToolsSelectorState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<MoreToolsSelectorState>(value),
    );
  }
}

String _$moreToolsSelectorStateHash() =>
    r'c47987547d0e59da10ec4bbd9c8cf1416f8477f3';

@ProviderFor(overlayTopOffset)
final overlayTopOffsetProvider = OverlayTopOffsetProvider._();

final class OverlayTopOffsetProvider
    extends $FunctionalProvider<double, double, double>
    with $Provider<double> {
  OverlayTopOffsetProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'overlayTopOffsetProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$overlayTopOffsetHash();

  @$internal
  @override
  $ProviderElement<double> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  double create(Ref ref) {
    return overlayTopOffset(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(double value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<double>(value),
    );
  }
}

String _$overlayTopOffsetHash() => r'65469afec2a8ea45bddf916c8e61c7d6cbfc3c85';

@ProviderFor(getHotKeyAction)
final getHotKeyActionProvider = GetHotKeyActionFamily._();

final class GetHotKeyActionProvider
    extends $FunctionalProvider<HotKeyAction, HotKeyAction, HotKeyAction>
    with $Provider<HotKeyAction> {
  GetHotKeyActionProvider._({
    required GetHotKeyActionFamily super.from,
    required HotAction super.argument,
  }) : super(
         retry: null,
         name: r'getHotKeyActionProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$getHotKeyActionHash();

  @override
  String toString() {
    return r'getHotKeyActionProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<HotKeyAction> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  HotKeyAction create(Ref ref) {
    final argument = this.argument as HotAction;
    return getHotKeyAction(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(HotKeyAction value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<HotKeyAction>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is GetHotKeyActionProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$getHotKeyActionHash() => r'4dc74ea7ffb25624ce70c7c8214806f3ef022223';

final class GetHotKeyActionFamily extends $Family
    with $FunctionalFamilyOverride<HotKeyAction, HotAction> {
  GetHotKeyActionFamily._()
    : super(
        retry: null,
        name: r'getHotKeyActionProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  GetHotKeyActionProvider call(HotAction hotAction) =>
      GetHotKeyActionProvider._(argument: hotAction, from: this);

  @override
  String toString() => r'getHotKeyActionProvider';
}

/// Only for a platform whose Core is in a VPN extension. Null until the host has
/// made the options.

@ProviderFor(tunnelStanding)
final tunnelStandingProvider = TunnelStandingProvider._();

/// Only for a platform whose Core is in a VPN extension. Null until the host has
/// made the options.

final class TunnelStandingProvider
    extends
        $FunctionalProvider<
          AsyncValue<TunnelStanding?>,
          TunnelStanding?,
          FutureOr<TunnelStanding?>
        >
    with $FutureModifier<TunnelStanding?>, $FutureProvider<TunnelStanding?> {
  /// Only for a platform whose Core is in a VPN extension. Null until the host has
  /// made the options.
  TunnelStandingProvider._()
    : super(
        from: null,
        argument: null,
        retry: _noRetry,
        name: r'tunnelStandingProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tunnelStandingHash();

  @$internal
  @override
  $FutureProviderElement<TunnelStanding?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<TunnelStanding?> create(Ref ref) {
    return tunnelStanding(ref);
  }
}

String _$tunnelStandingHash() => r'f87e83f803596e6ed938c0b00367e63ab9014516';

@ProviderFor(AccessControlState)
final accessControlStateProvider = AccessControlStateProvider._();

final class AccessControlStateProvider
    extends $NotifierProvider<AccessControlState, AccessControlProps> {
  AccessControlStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'accessControlStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$accessControlStateHash();

  @$internal
  @override
  AccessControlState create() => AccessControlState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AccessControlProps value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AccessControlProps>(value),
    );
  }
}

String _$accessControlStateHash() =>
    r'96beb29f409df76020bdfb31fee8f263e1478a83';

abstract class _$AccessControlState extends $Notifier<AccessControlProps> {
  AccessControlProps build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AccessControlProps, AccessControlProps>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AccessControlProps, AccessControlProps>,
              AccessControlProps,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(suspend)
final suspendProvider = SuspendProvider._();

final class SuspendProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  SuspendProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'suspendProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$suspendHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return suspend(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$suspendHash() => r'ae43f694ef3d20c5b628eddf7226f11fa45ca73f';

/// Keeps a start on screen for [minimumStart] so a fast restart does not flash.

@ProviderFor(HeldCoreStatus)
final heldCoreStatusProvider = HeldCoreStatusProvider._();

/// Keeps a start on screen for [minimumStart] so a fast restart does not flash.
final class HeldCoreStatusProvider
    extends $NotifierProvider<HeldCoreStatus, CoreStatus> {
  /// Keeps a start on screen for [minimumStart] so a fast restart does not flash.
  HeldCoreStatusProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'heldCoreStatusProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$heldCoreStatusHash();

  @$internal
  @override
  HeldCoreStatus create() => HeldCoreStatus();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CoreStatus value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CoreStatus>(value),
    );
  }
}

String _$heldCoreStatusHash() => r'c456d81c1da0e7075c4d96d4ff0307ffd05a42a7';

/// Keeps a start on screen for [minimumStart] so a fast restart does not flash.

abstract class _$HeldCoreStatus extends $Notifier<CoreStatus> {
  CoreStatus build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<CoreStatus, CoreStatus>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<CoreStatus, CoreStatus>,
              CoreStatus,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(DynamicColor)
final dynamicColorProvider = DynamicColorProvider._();

final class DynamicColorProvider
    extends $NotifierProvider<DynamicColor, DynamicColorSeeds> {
  DynamicColorProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'dynamicColorProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$dynamicColorHash();

  @$internal
  @override
  DynamicColor create() => DynamicColor();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DynamicColorSeeds value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DynamicColorSeeds>(value),
    );
  }
}

String _$dynamicColorHash() => r'6706bed0ee92072cc5b2847d5504be55d3d51f10';

abstract class _$DynamicColor extends $Notifier<DynamicColorSeeds> {
  DynamicColorSeeds build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<DynamicColorSeeds, DynamicColorSeeds>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<DynamicColorSeeds, DynamicColorSeeds>,
              DynamicColorSeeds,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(genColorScheme)
final genColorSchemeProvider = GenColorSchemeFamily._();

final class GenColorSchemeProvider
    extends $FunctionalProvider<ColorScheme, ColorScheme, ColorScheme>
    with $Provider<ColorScheme> {
  GenColorSchemeProvider._({
    required GenColorSchemeFamily super.from,
    required (Brightness, {Color? color, bool ignoreConfig, bool? pureBlack})
    super.argument,
  }) : super(
         retry: null,
         name: r'genColorSchemeProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$genColorSchemeHash();

  @override
  String toString() {
    return r'genColorSchemeProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $ProviderElement<ColorScheme> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ColorScheme create(Ref ref) {
    final argument =
        this.argument
            as (Brightness, {Color? color, bool ignoreConfig, bool? pureBlack});
    return genColorScheme(
      ref,
      argument.$1,
      color: argument.color,
      ignoreConfig: argument.ignoreConfig,
      pureBlack: argument.pureBlack,
    );
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ColorScheme value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ColorScheme>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is GenColorSchemeProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$genColorSchemeHash() => r'c6838e224d41780617f7338c5e56173a7620cd87';

final class GenColorSchemeFamily extends $Family
    with
        $FunctionalFamilyOverride<
          ColorScheme,
          (Brightness, {Color? color, bool ignoreConfig, bool? pureBlack})
        > {
  GenColorSchemeFamily._()
    : super(
        retry: null,
        name: r'genColorSchemeProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  GenColorSchemeProvider call(
    Brightness brightness, {
    Color? color,
    bool ignoreConfig = false,
    bool? pureBlack,
  }) => GenColorSchemeProvider._(
    argument: (
      brightness,
      color: color,
      ignoreConfig: ignoreConfig,
      pureBlack: pureBlack,
    ),
    from: this,
  );

  @override
  String toString() => r'genColorSchemeProvider';
}

@ProviderFor(pageColors)
final pageColorsProvider = PageColorsProvider._();

final class PageColorsProvider
    extends
        $FunctionalProvider<
          ({int dark, int light}),
          ({int dark, int light}),
          ({int dark, int light})
        >
    with $Provider<({int dark, int light})> {
  PageColorsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pageColorsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pageColorsHash();

  @$internal
  @override
  $ProviderElement<({int dark, int light})> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ({int dark, int light}) create(Ref ref) {
    return pageColors(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(({int dark, int light}) value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<({int dark, int light})>(value),
    );
  }
}

String _$pageColorsHash() => r'0d4cd66e08b4bf6eae9e69152f02277332b55aa1';

@ProviderFor(windowBlurRequest)
final windowBlurRequestProvider = WindowBlurRequestProvider._();

final class WindowBlurRequestProvider
    extends
        $FunctionalProvider<
          WindowBlurRequest,
          WindowBlurRequest,
          WindowBlurRequest
        >
    with $Provider<WindowBlurRequest> {
  WindowBlurRequestProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'windowBlurRequestProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$windowBlurRequestHash();

  @$internal
  @override
  $ProviderElement<WindowBlurRequest> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  WindowBlurRequest create(Ref ref) {
    return windowBlurRequest(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WindowBlurRequest value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WindowBlurRequest>(value),
    );
  }
}

String _$windowBlurRequestHash() => r'90b7a731689db7fa39d979866c428843b1073cf8';

@ProviderFor(currentBrightness)
final currentBrightnessProvider = CurrentBrightnessProvider._();

final class CurrentBrightnessProvider
    extends $FunctionalProvider<Brightness, Brightness, Brightness>
    with $Provider<Brightness> {
  CurrentBrightnessProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'currentBrightnessProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$currentBrightnessHash();

  @$internal
  @override
  $ProviderElement<Brightness> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Brightness create(Ref ref) {
    return currentBrightness(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Brightness value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Brightness>(value),
    );
  }
}

String _$currentBrightnessHash() => r'ab56c47af4fcae773c8f9f81c91800c1e1890b70';

@ProviderFor(appProviderNames)
final appProviderNamesProvider = AppProviderNamesFamily._();

final class AppProviderNamesProvider
    extends $FunctionalProvider<Set<String>, Set<String>, Set<String>>
    with $Provider<Set<String>> {
  AppProviderNamesProvider._({
    required AppProviderNamesFamily super.from,
    required ProviderKind super.argument,
  }) : super(
         retry: null,
         name: r'appProviderNamesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$appProviderNamesHash();

  @override
  String toString() {
    return r'appProviderNamesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<Set<String>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Set<String> create(Ref ref) {
    final argument = this.argument as ProviderKind;
    return appProviderNames(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<String>>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AppProviderNamesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$appProviderNamesHash() => r'f4c925a4d3c8f0c613a1b84eaba4ad7e6a1b7a35';

final class AppProviderNamesFamily extends $Family
    with $FunctionalFamilyOverride<Set<String>, ProviderKind> {
  AppProviderNamesFamily._()
    : super(
        retry: null,
        name: r'appProviderNamesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  AppProviderNamesProvider call(ProviderKind kind) =>
      AppProviderNamesProvider._(argument: kind, from: this);

  @override
  String toString() => r'appProviderNamesProvider';
}

@ProviderFor(customProxyProviders)
final customProxyProvidersProvider = CustomProxyProvidersFamily._();

final class CustomProxyProvidersProvider
    extends
        $FunctionalProvider<
          List<ListedProxyProvider>,
          List<ListedProxyProvider>,
          List<ListedProxyProvider>
        >
    with $Provider<List<ListedProxyProvider>> {
  CustomProxyProvidersProvider._({
    required CustomProxyProvidersFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'customProxyProvidersProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$customProxyProvidersHash();

  @override
  String toString() {
    return r'customProxyProvidersProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<List<ListedProxyProvider>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<ListedProxyProvider> create(Ref ref) {
    final argument = this.argument as int;
    return customProxyProviders(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<ListedProxyProvider> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<ListedProxyProvider>>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CustomProxyProvidersProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$customProxyProvidersHash() =>
    r'f8e434741b88ed8c442df27e863e6e892756281c';

final class CustomProxyProvidersFamily extends $Family
    with $FunctionalFamilyOverride<List<ListedProxyProvider>, int> {
  CustomProxyProvidersFamily._()
    : super(
        retry: null,
        name: r'customProxyProvidersProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  CustomProxyProvidersProvider call(int profileId) =>
      CustomProxyProvidersProvider._(argument: profileId, from: this);

  @override
  String toString() => r'customProxyProvidersProvider';
}

/// Null until every source loads, so no check reads a loading one as empty.

@ProviderFor(customProfileData)
final customProfileDataProvider = CustomProfileDataFamily._();

/// Null until every source loads, so no check reads a loading one as empty.

final class CustomProfileDataProvider
    extends
        $FunctionalProvider<
          CustomProfileData?,
          CustomProfileData?,
          CustomProfileData?
        >
    with $Provider<CustomProfileData?> {
  /// Null until every source loads, so no check reads a loading one as empty.
  CustomProfileDataProvider._({
    required CustomProfileDataFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'customProfileDataProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$customProfileDataHash();

  @override
  String toString() {
    return r'customProfileDataProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<CustomProfileData?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  CustomProfileData? create(Ref ref) {
    final argument = this.argument as int;
    return customProfileData(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CustomProfileData? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CustomProfileData?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CustomProfileDataProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$customProfileDataHash() => r'5dbda377215cd6b19153b82f9e9f71967197aa56';

/// Null until every source loads, so no check reads a loading one as empty.

final class CustomProfileDataFamily extends $Family
    with $FunctionalFamilyOverride<CustomProfileData?, int> {
  CustomProfileDataFamily._()
    : super(
        retry: null,
        name: r'customProfileDataProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Null until every source loads, so no check reads a loading one as empty.

  CustomProfileDataProvider call(int profileId) =>
      CustomProfileDataProvider._(argument: profileId, from: this);

  @override
  String toString() => r'customProfileDataProvider';
}

@ProviderFor(customProfileTargetIsValid)
final customProfileTargetIsValidProvider = CustomProfileTargetIsValidFamily._();

final class CustomProfileTargetIsValidProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  CustomProfileTargetIsValidProvider._({
    required CustomProfileTargetIsValidFamily super.from,
    required (int, String?) super.argument,
  }) : super(
         retry: null,
         name: r'customProfileTargetIsValidProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$customProfileTargetIsValidHash();

  @override
  String toString() {
    return r'customProfileTargetIsValidProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    final argument = this.argument as (int, String?);
    return customProfileTargetIsValid(ref, argument.$1, argument.$2);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CustomProfileTargetIsValidProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$customProfileTargetIsValidHash() =>
    r'd8e115d5a4784e31ec0f5647fab385108b1b1abf';

final class CustomProfileTargetIsValidFamily extends $Family
    with $FunctionalFamilyOverride<bool, (int, String?)> {
  CustomProfileTargetIsValidFamily._()
    : super(
        retry: null,
        name: r'customProfileTargetIsValidProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  CustomProfileTargetIsValidProvider call(int profileId, String? target) =>
      CustomProfileTargetIsValidProvider._(
        argument: (profileId, target),
        from: this,
      );

  @override
  String toString() => r'customProfileTargetIsValidProvider';
}

@ProviderFor(customProfileProxyProviderIsValid)
final customProfileProxyProviderIsValidProvider =
    CustomProfileProxyProviderIsValidFamily._();

final class CustomProfileProxyProviderIsValidProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  CustomProfileProxyProviderIsValidProvider._({
    required CustomProfileProxyProviderIsValidFamily super.from,
    required (int, String?) super.argument,
  }) : super(
         retry: null,
         name: r'customProfileProxyProviderIsValidProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() =>
      _$customProfileProxyProviderIsValidHash();

  @override
  String toString() {
    return r'customProfileProxyProviderIsValidProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    final argument = this.argument as (int, String?);
    return customProfileProxyProviderIsValid(ref, argument.$1, argument.$2);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CustomProfileProxyProviderIsValidProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$customProfileProxyProviderIsValidHash() =>
    r'85354503656de3faa3ecddfc0e3fcdecc8062eeb';

final class CustomProfileProxyProviderIsValidFamily extends $Family
    with $FunctionalFamilyOverride<bool, (int, String?)> {
  CustomProfileProxyProviderIsValidFamily._()
    : super(
        retry: null,
        name: r'customProfileProxyProviderIsValidProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  CustomProfileProxyProviderIsValidProvider call(
    int profileId,
    String? providerName,
  ) => CustomProfileProxyProviderIsValidProvider._(
    argument: (profileId, providerName),
    from: this,
  );

  @override
  String toString() => r'customProfileProxyProviderIsValidProvider';
}

@ProviderFor(customProfileRuleProviderIsValid)
final customProfileRuleProviderIsValidProvider =
    CustomProfileRuleProviderIsValidFamily._();

final class CustomProfileRuleProviderIsValidProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  CustomProfileRuleProviderIsValidProvider._({
    required CustomProfileRuleProviderIsValidFamily super.from,
    required (int, String?) super.argument,
  }) : super(
         retry: null,
         name: r'customProfileRuleProviderIsValidProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$customProfileRuleProviderIsValidHash();

  @override
  String toString() {
    return r'customProfileRuleProviderIsValidProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    final argument = this.argument as (int, String?);
    return customProfileRuleProviderIsValid(ref, argument.$1, argument.$2);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CustomProfileRuleProviderIsValidProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$customProfileRuleProviderIsValidHash() =>
    r'723492065473a91be8349283a0517044e91928f4';

final class CustomProfileRuleProviderIsValidFamily extends $Family
    with $FunctionalFamilyOverride<bool, (int, String?)> {
  CustomProfileRuleProviderIsValidFamily._()
    : super(
        retry: null,
        name: r'customProfileRuleProviderIsValidProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  CustomProfileRuleProviderIsValidProvider call(
    int profileId,
    String? providerName,
  ) => CustomProfileRuleProviderIsValidProvider._(
    argument: (profileId, providerName),
    from: this,
  );

  @override
  String toString() => r'customProfileRuleProviderIsValidProvider';
}

/// Lives with the list, as a verdict can rest on a file such as an ssh key.

@ProviderFor(customProxyVerdicts)
final customProxyVerdictsProvider = CustomProxyVerdictsProvider._();

/// Lives with the list, as a verdict can rest on a file such as an ssh key.

final class CustomProxyVerdictsProvider
    extends
        $FunctionalProvider<
          Map<Map<String, dynamic>, String>,
          Map<Map<String, dynamic>, String>,
          Map<Map<String, dynamic>, String>
        >
    with $Provider<Map<Map<String, dynamic>, String>> {
  /// Lives with the list, as a verdict can rest on a file such as an ssh key.
  CustomProxyVerdictsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'customProxyVerdictsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$customProxyVerdictsHash();

  @$internal
  @override
  $ProviderElement<Map<Map<String, dynamic>, String>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Map<Map<String, dynamic>, String> create(Ref ref) {
    return customProxyVerdicts(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<Map<String, dynamic>, String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<Map<String, dynamic>, String>>(
        value,
      ),
    );
  }
}

String _$customProxyVerdictsHash() =>
    r'786c59c6c38427fb043ef4cba2889e54d4cbca58';

@ProviderFor(customProxyCoreErrors)
final customProxyCoreErrorsProvider = CustomProxyCoreErrorsProvider._();

final class CustomProxyCoreErrorsProvider
    extends
        $FunctionalProvider<
          AsyncValue<Map<int, String>>,
          Map<int, String>,
          FutureOr<Map<int, String>>
        >
    with $FutureModifier<Map<int, String>>, $FutureProvider<Map<int, String>> {
  CustomProxyCoreErrorsProvider._()
    : super(
        from: null,
        argument: null,
        retry: _noRetry,
        name: r'customProxyCoreErrorsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$customProxyCoreErrorsHash();

  @$internal
  @override
  $FutureProviderElement<Map<int, String>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<Map<int, String>> create(Ref ref) {
    return customProxyCoreErrors(ref);
  }
}

String _$customProxyCoreErrorsHash() =>
    r'70fdfb0aa37db78a313d7f2e8a0bccccfee87b34';

@ProviderFor(customProxyListIssues)
final customProxyListIssuesProvider = CustomProxyListIssuesProvider._();

final class CustomProxyListIssuesProvider
    extends
        $FunctionalProvider<
          Map<int, List<CustomIssue>>,
          Map<int, List<CustomIssue>>,
          Map<int, List<CustomIssue>>
        >
    with $Provider<Map<int, List<CustomIssue>>> {
  CustomProxyListIssuesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'customProxyListIssuesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$customProxyListIssuesHash();

  @$internal
  @override
  $ProviderElement<Map<int, List<CustomIssue>>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Map<int, List<CustomIssue>> create(Ref ref) {
    return customProxyListIssues(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<int, List<CustomIssue>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<int, List<CustomIssue>>>(value),
    );
  }
}

String _$customProxyListIssuesHash() =>
    r'6395fed58b3706e97243ec974bbb7d8a6ab5496f';

@ProviderFor(customOverrideNames)
final customOverrideNamesProvider = CustomOverrideNamesFamily._();

final class CustomOverrideNamesProvider
    extends
        $FunctionalProvider<
          AsyncValue<OverrideNames>,
          OverrideNames,
          FutureOr<OverrideNames>
        >
    with $FutureModifier<OverrideNames>, $FutureProvider<OverrideNames> {
  CustomOverrideNamesProvider._({
    required CustomOverrideNamesFamily super.from,
    required int super.argument,
  }) : super(
         retry: _noRetry,
         name: r'customOverrideNamesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$customOverrideNamesHash();

  @override
  String toString() {
    return r'customOverrideNamesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<OverrideNames> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<OverrideNames> create(Ref ref) {
    final argument = this.argument as int;
    return customOverrideNames(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is CustomOverrideNamesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$customOverrideNamesHash() =>
    r'4df7616677d4ffc13a20535a2b71eff24057f096';

final class CustomOverrideNamesFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<OverrideNames>, int> {
  CustomOverrideNamesFamily._()
    : super(
        retry: _noRetry,
        name: r'customOverrideNamesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  CustomOverrideNamesProvider call(int profileId) =>
      CustomOverrideNamesProvider._(argument: profileId, from: this);

  @override
  String toString() => r'customOverrideNamesProvider';
}

/// The app's own proxies the profile names, null until they load.

@ProviderFor(customNamedProxies)
final customNamedProxiesProvider = CustomNamedProxiesFamily._();

/// The app's own proxies the profile names, null until they load.

final class CustomNamedProxiesProvider
    extends
        $FunctionalProvider<
          List<CustomProxy>?,
          List<CustomProxy>?,
          List<CustomProxy>?
        >
    with $Provider<List<CustomProxy>?> {
  /// The app's own proxies the profile names, null until they load.
  CustomNamedProxiesProvider._({
    required CustomNamedProxiesFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'customNamedProxiesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$customNamedProxiesHash();

  @override
  String toString() {
    return r'customNamedProxiesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<List<CustomProxy>?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<CustomProxy>? create(Ref ref) {
    final argument = this.argument as int;
    return customNamedProxies(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<CustomProxy>? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<CustomProxy>?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CustomNamedProxiesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$customNamedProxiesHash() =>
    r'20bfd7047290c79cf5945e7259c651ca59e2519b';

/// The app's own proxies the profile names, null until they load.

final class CustomNamedProxiesFamily extends $Family
    with $FunctionalFamilyOverride<List<CustomProxy>?, int> {
  CustomNamedProxiesFamily._()
    : super(
        retry: null,
        name: r'customNamedProxiesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The app's own proxies the profile names, null until they load.

  CustomNamedProxiesProvider call(int profileId) =>
      CustomNamedProxiesProvider._(argument: profileId, from: this);

  @override
  String toString() => r'customNamedProxiesProvider';
}

/// The added proxy providers, and the rule providers the rules name.

@ProviderFor(customReferencedProviders)
final customReferencedProvidersProvider = CustomReferencedProvidersFamily._();

/// The added proxy providers, and the rule providers the rules name.

final class CustomReferencedProvidersProvider
    extends
        $FunctionalProvider<
          ReferencedProviders,
          ReferencedProviders,
          ReferencedProviders
        >
    with $Provider<ReferencedProviders> {
  /// The added proxy providers, and the rule providers the rules name.
  CustomReferencedProvidersProvider._({
    required CustomReferencedProvidersFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'customReferencedProvidersProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$customReferencedProvidersHash();

  @override
  String toString() {
    return r'customReferencedProvidersProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<ReferencedProviders> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ReferencedProviders create(Ref ref) {
    final argument = this.argument as int;
    return customReferencedProviders(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ReferencedProviders value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ReferencedProviders>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CustomReferencedProvidersProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$customReferencedProvidersHash() =>
    r'e046670a644d6b157386438234b94af3af885e21';

/// The added proxy providers, and the rule providers the rules name.

final class CustomReferencedProvidersFamily extends $Family
    with $FunctionalFamilyOverride<ReferencedProviders, int> {
  CustomReferencedProvidersFamily._()
    : super(
        retry: null,
        name: r'customReferencedProvidersProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The added proxy providers, and the rule providers the rules name.

  CustomReferencedProvidersProvider call(int profileId) =>
      CustomReferencedProvidersProvider._(argument: profileId, from: this);

  @override
  String toString() => r'customReferencedProvidersProvider';
}

/// Keeps the last result while a large profile is checked in an isolate.

@ProviderFor(CustomProfileIssuesState)
final customProfileIssuesProvider = CustomProfileIssuesStateFamily._();

/// Keeps the last result while a large profile is checked in an isolate.
final class CustomProfileIssuesStateProvider
    extends $NotifierProvider<CustomProfileIssuesState, CustomProfileIssues> {
  /// Keeps the last result while a large profile is checked in an isolate.
  CustomProfileIssuesStateProvider._({
    required CustomProfileIssuesStateFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'customProfileIssuesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$customProfileIssuesStateHash();

  @override
  String toString() {
    return r'customProfileIssuesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  CustomProfileIssuesState create() => CustomProfileIssuesState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CustomProfileIssues value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CustomProfileIssues>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CustomProfileIssuesStateProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$customProfileIssuesStateHash() =>
    r'b28beefc0ea7d41edf82296243e188c2119ef0bd';

/// Keeps the last result while a large profile is checked in an isolate.

final class CustomProfileIssuesStateFamily extends $Family
    with
        $ClassFamilyOverride<
          CustomProfileIssuesState,
          CustomProfileIssues,
          CustomProfileIssues,
          CustomProfileIssues,
          int
        > {
  CustomProfileIssuesStateFamily._()
    : super(
        retry: null,
        name: r'customProfileIssuesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Keeps the last result while a large profile is checked in an isolate.

  CustomProfileIssuesStateProvider call(int profileId) =>
      CustomProfileIssuesStateProvider._(argument: profileId, from: this);

  @override
  String toString() => r'customProfileIssuesProvider';
}

/// Keeps the last result while a large profile is checked in an isolate.

abstract class _$CustomProfileIssuesState
    extends $Notifier<CustomProfileIssues> {
  late final _$args = ref.$arg as int;
  int get profileId => _$args;

  CustomProfileIssues build(int profileId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<CustomProfileIssues, CustomProfileIssues>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<CustomProfileIssues, CustomProfileIssues>,
              CustomProfileIssues,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

@ProviderFor(ProxyGroupProvider)
final proxyGroupProvider = ProxyGroupProviderProvider._();

final class ProxyGroupProviderProvider
    extends $NotifierProvider<ProxyGroupProvider, ProxyGroup> {
  ProxyGroupProviderProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'proxyGroupProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$proxyGroupProviderHash();

  @$internal
  @override
  ProxyGroupProvider create() => ProxyGroupProvider();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ProxyGroup value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ProxyGroup>(value),
    );
  }
}

String _$proxyGroupProviderHash() =>
    r'26169a4a0ce5bbe3f0a51f7e79326ce29ec8c5bb';

abstract class _$ProxyGroupProvider extends $Notifier<ProxyGroup> {
  ProxyGroup build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ProxyGroup, ProxyGroup>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ProxyGroup, ProxyGroup>,
              ProxyGroup,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(CustomProxyProvider)
final customProxyProvider = CustomProxyProviderProvider._();

final class CustomProxyProviderProvider
    extends $NotifierProvider<CustomProxyProvider, CustomProxy> {
  CustomProxyProviderProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'customProxyProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$customProxyProviderHash();

  @$internal
  @override
  CustomProxyProvider create() => CustomProxyProvider();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CustomProxy value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CustomProxy>(value),
    );
  }
}

String _$customProxyProviderHash() =>
    r'1c6023c816671f343956d5d23423dfcb921e1eab';

abstract class _$CustomProxyProvider extends $Notifier<CustomProxy> {
  CustomProxy build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<CustomProxy, CustomProxy>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<CustomProxy, CustomProxy>,
              CustomProxy,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(ProxyProviderOptionsProvider)
final proxyProviderOptionsProvider = ProxyProviderOptionsProviderProvider._();

final class ProxyProviderOptionsProviderProvider
    extends
        $NotifierProvider<ProxyProviderOptionsProvider, ProxyProviderOptions> {
  ProxyProviderOptionsProviderProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'proxyProviderOptionsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$proxyProviderOptionsProviderHash();

  @$internal
  @override
  ProxyProviderOptionsProvider create() => ProxyProviderOptionsProvider();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ProxyProviderOptions value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ProxyProviderOptions>(value),
    );
  }
}

String _$proxyProviderOptionsProviderHash() =>
    r'24b5e2be43820d83cc0b99c2bf0f468cdc9906a5';

abstract class _$ProxyProviderOptionsProvider
    extends $Notifier<ProxyProviderOptions> {
  ProxyProviderOptions build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ProxyProviderOptions, ProxyProviderOptions>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ProxyProviderOptions, ProxyProviderOptions>,
              ProxyProviderOptions,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(ProxyProviderNameProvider)
final proxyProviderNameProvider = ProxyProviderNameProviderProvider._();

final class ProxyProviderNameProviderProvider
    extends $NotifierProvider<ProxyProviderNameProvider, String> {
  ProxyProviderNameProviderProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'proxyProviderNameProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$proxyProviderNameProviderHash();

  @$internal
  @override
  ProxyProviderNameProvider create() => ProxyProviderNameProvider();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String>(value),
    );
  }
}

String _$proxyProviderNameProviderHash() =>
    r'38a223b7de89695ff7604051d94b12457919fcf9';

abstract class _$ProxyProviderNameProvider extends $Notifier<String> {
  String build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String, String>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String, String>,
              String,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(RuleProvider)
final ruleProvider = RuleProviderProvider._();

final class RuleProviderProvider extends $NotifierProvider<RuleProvider, Rule> {
  RuleProviderProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ruleProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ruleProviderHash();

  @$internal
  @override
  RuleProvider create() => RuleProvider();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Rule value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Rule>(value),
    );
  }
}

String _$ruleProviderHash() => r'e5917672a4a22745719f3b6b6726fb1135f6a19e';

abstract class _$RuleProvider extends $Notifier<Rule> {
  Rule build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Rule, Rule>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Rule, Rule>,
              Rule,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(currentGroupsState)
final currentGroupsStateProvider = CurrentGroupsStateProvider._();

final class CurrentGroupsStateProvider
    extends $FunctionalProvider<GroupsState, GroupsState, GroupsState>
    with $Provider<GroupsState> {
  CurrentGroupsStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'currentGroupsStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$currentGroupsStateHash();

  @$internal
  @override
  $ProviderElement<GroupsState> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  GroupsState create(Ref ref) {
    return currentGroupsState(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GroupsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GroupsState>(value),
    );
  }
}

String _$currentGroupsStateHash() =>
    r'313f0d738e828ceb25657c9b8c7605a908b49032';

/// Any listing has at least GLOBAL, so none at all have not been listed yet.

@ProviderFor(groupsKnown)
final groupsKnownProvider = GroupsKnownProvider._();

/// Any listing has at least GLOBAL, so none at all have not been listed yet.

final class GroupsKnownProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// Any listing has at least GLOBAL, so none at all have not been listed yet.
  GroupsKnownProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'groupsKnownProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$groupsKnownHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return groupsKnown(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$groupsKnownHash() => r'd159a59e7b9c3afd149496e9915a1c3854ee5d2d';

/// Whether a Core can test nodes and take what is uploaded.

@ProviderFor(coreHasConfig)
final coreHasConfigProvider = CoreHasConfigProvider._();

/// Whether a Core can test nodes and take what is uploaded.

final class CoreHasConfigProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// Whether a Core can test nodes and take what is uploaded.
  CoreHasConfigProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'coreHasConfigProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$coreHasConfigHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return coreHasConfig(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$coreHasConfigHash() => r'5d90e0e39630e31e380eb735bb43180c9863072b';

/// Watching the delay map instead would drop nodes one probe at a time, and
/// reading it on any other rebuild would drop them whenever something
/// unrelated changed mid-test.

@ProviderFor(delaysAtLastTestBatch)
final delaysAtLastTestBatchProvider = DelaysAtLastTestBatchProvider._();

/// Watching the delay map instead would drop nodes one probe at a time, and
/// reading it on any other rebuild would drop them whenever something
/// unrelated changed mid-test.

final class DelaysAtLastTestBatchProvider
    extends $FunctionalProvider<DelayMap, DelayMap, DelayMap>
    with $Provider<DelayMap> {
  /// Watching the delay map instead would drop nodes one probe at a time, and
  /// reading it on any other rebuild would drop them whenever something
  /// unrelated changed mid-test.
  DelaysAtLastTestBatchProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'delaysAtLastTestBatchProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$delaysAtLastTestBatchHash();

  @$internal
  @override
  $ProviderElement<DelayMap> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  DelayMap create(Ref ref) {
    return delaysAtLastTestBatch(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DelayMap value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DelayMap>(value),
    );
  }
}

String _$delaysAtLastTestBatchHash() =>
    r'830e4b670d6a0ffa5ea8edc112a1d591a5adfaec';

@ProviderFor(visibleGroupsState)
final visibleGroupsStateProvider = VisibleGroupsStateProvider._();

final class VisibleGroupsStateProvider
    extends $FunctionalProvider<GroupsState, GroupsState, GroupsState>
    with $Provider<GroupsState> {
  VisibleGroupsStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'visibleGroupsStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$visibleGroupsStateHash();

  @$internal
  @override
  $ProviderElement<GroupsState> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  GroupsState create(Ref ref) {
    return visibleGroupsState(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GroupsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GroupsState>(value),
    );
  }
}

String _$visibleGroupsStateHash() =>
    r'b9f560285e114ebb98625daeb3fe418926e2e9c2';

/// Searches before hiding, so a group whose matches all timed out keeps them,
/// and with them its delay test, instead of dropping out of the results.

@ProviderFor(filterGroupsState)
final filterGroupsStateProvider = FilterGroupsStateFamily._();

/// Searches before hiding, so a group whose matches all timed out keeps them,
/// and with them its delay test, instead of dropping out of the results.

final class FilterGroupsStateProvider
    extends $FunctionalProvider<GroupsState, GroupsState, GroupsState>
    with $Provider<GroupsState> {
  /// Searches before hiding, so a group whose matches all timed out keeps them,
  /// and with them its delay test, instead of dropping out of the results.
  FilterGroupsStateProvider._({
    required FilterGroupsStateFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'filterGroupsStateProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$filterGroupsStateHash();

  @override
  String toString() {
    return r'filterGroupsStateProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<GroupsState> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  GroupsState create(Ref ref) {
    final argument = this.argument as String;
    return filterGroupsState(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GroupsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GroupsState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is FilterGroupsStateProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$filterGroupsStateHash() => r'4d0ac420eafef761777765729c572f5510dd2dee';

/// Searches before hiding, so a group whose matches all timed out keeps them,
/// and with them its delay test, instead of dropping out of the results.

final class FilterGroupsStateFamily extends $Family
    with $FunctionalFamilyOverride<GroupsState, String> {
  FilterGroupsStateFamily._()
    : super(
        retry: null,
        name: r'filterGroupsStateProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Searches before hiding, so a group whose matches all timed out keeps them,
  /// and with them its delay test, instead of dropping out of the results.

  FilterGroupsStateProvider call(String query) =>
      FilterGroupsStateProvider._(argument: query, from: this);

  @override
  String toString() => r'filterGroupsStateProvider';
}

@ProviderFor(proxiesListState)
final proxiesListStateProvider = ProxiesListStateProvider._();

final class ProxiesListStateProvider
    extends
        $FunctionalProvider<
          ProxiesListState,
          ProxiesListState,
          ProxiesListState
        >
    with $Provider<ProxiesListState> {
  ProxiesListStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'proxiesListStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$proxiesListStateHash();

  @$internal
  @override
  $ProviderElement<ProxiesListState> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ProxiesListState create(Ref ref) {
    return proxiesListState(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ProxiesListState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ProxiesListState>(value),
    );
  }
}

String _$proxiesListStateHash() => r'212d21f79e9c149076e13d1d19ccd83ccb4b471b';

@ProviderFor(proxiesTabState)
final proxiesTabStateProvider = ProxiesTabStateProvider._();

final class ProxiesTabStateProvider
    extends
        $FunctionalProvider<ProxiesTabState, ProxiesTabState, ProxiesTabState>
    with $Provider<ProxiesTabState> {
  ProxiesTabStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'proxiesTabStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$proxiesTabStateHash();

  @$internal
  @override
  $ProviderElement<ProxiesTabState> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ProxiesTabState create(Ref ref) {
    return proxiesTabState(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ProxiesTabState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ProxiesTabState>(value),
    );
  }
}

String _$proxiesTabStateHash() => r'e4eccd77c3848489c8ec620f4e515cec7cdd5a31';

@ProviderFor(isStart)
final isStartProvider = IsStartProvider._();

final class IsStartProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  IsStartProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'isStartProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$isStartHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return isStart(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$isStartHash() => r'b44aec61a8950a5248a1ad596fa10bc0fd7c8739';

/// [isStart], but as soon as a start or a stop is asked of the system.

@ProviderFor(isStartShown)
final isStartShownProvider = IsStartShownProvider._();

/// [isStart], but as soon as a start or a stop is asked of the system.

final class IsStartShownProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// [isStart], but as soon as a start or a stop is asked of the system.
  IsStartShownProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'isStartShownProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$isStartShownHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return isStartShown(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$isStartShownHash() => r'53bd62279f6a052e6f97dfa8f3e830052a0e8ac7';

@ProviderFor(isStarting)
final isStartingProvider = IsStartingProvider._();

final class IsStartingProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  IsStartingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'isStartingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$isStartingHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return isStarting(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$isStartingHash() => r'71a148e9665d922dac569be00106148491c95ec2';

@ProviderFor(runPaused)
final runPausedProvider = RunPausedProvider._();

final class RunPausedProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  RunPausedProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'runPausedProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$runPausedHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return runPaused(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$runPausedHash() => r'9dcb292cc6e850434481ece9c3fac766599cf52f';

/// Started and not paused.

@ProviderFor(runActive)
final runActiveProvider = RunActiveProvider._();

/// Started and not paused.

final class RunActiveProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// Started and not paused.
  RunActiveProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'runActiveProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$runActiveHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return runActive(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$runActiveHash() => r'76f2fc75b7fe06f5e3cbea5068fe6e4b279a7df0';

@ProviderFor(currentGroupDelayTesting)
final currentGroupDelayTestingProvider = CurrentGroupDelayTestingProvider._();

final class CurrentGroupDelayTestingProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  CurrentGroupDelayTestingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'currentGroupDelayTestingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$currentGroupDelayTestingHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return currentGroupDelayTesting(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$currentGroupDelayTestingHash() =>
    r'8f2f9ca9519cb8351df93c79c649bf4c61ce3602';

@ProviderFor(realTestUrl)
final realTestUrlProvider = RealTestUrlFamily._();

final class RealTestUrlProvider
    extends $FunctionalProvider<String, String, String>
    with $Provider<String> {
  RealTestUrlProvider._({
    required RealTestUrlFamily super.from,
    required String? super.argument,
  }) : super(
         retry: null,
         name: r'realTestUrlProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$realTestUrlHash();

  @override
  String toString() {
    return r'realTestUrlProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<String> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  String create(Ref ref) {
    final argument = this.argument as String?;
    return realTestUrl(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is RealTestUrlProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$realTestUrlHash() => r'1e133ef3e72c2b04bc23f0fe9d33db0af94c9086';

final class RealTestUrlFamily extends $Family
    with $FunctionalFamilyOverride<String, String?> {
  RealTestUrlFamily._()
    : super(
        retry: null,
        name: r'realTestUrlProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  RealTestUrlProvider call([String? testUrl]) =>
      RealTestUrlProvider._(argument: testUrl, from: this);

  @override
  String toString() => r'realTestUrlProvider';
}

@ProviderFor(delay)
final delayProvider = DelayFamily._();

final class DelayProvider extends $FunctionalProvider<int?, int?, int?>
    with $Provider<int?> {
  DelayProvider._({
    required DelayFamily super.from,
    required ({String proxyName, String? testUrl}) super.argument,
  }) : super(
         retry: null,
         name: r'delayProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$delayHash();

  @override
  String toString() {
    return r'delayProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $ProviderElement<int?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  int? create(Ref ref) {
    final argument = this.argument as ({String proxyName, String? testUrl});
    return delay(ref, proxyName: argument.proxyName, testUrl: argument.testUrl);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is DelayProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$delayHash() => r'b0140a044b6cadc10dcaf9fcf34bb23539456da2';

final class DelayFamily extends $Family
    with
        $FunctionalFamilyOverride<int?, ({String proxyName, String? testUrl})> {
  DelayFamily._()
    : super(
        retry: null,
        name: r'delayProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  DelayProvider call({required String proxyName, String? testUrl}) =>
      DelayProvider._(
        argument: (proxyName: proxyName, testUrl: testUrl),
        from: this,
      );

  @override
  String toString() => r'delayProvider';
}

/// The node [proxyName] leads to if it cannot be used, null for one that can.

@ProviderFor(unavailableNode)
final unavailableNodeProvider = UnavailableNodeFamily._();

/// The node [proxyName] leads to if it cannot be used, null for one that can.

final class UnavailableNodeProvider
    extends $FunctionalProvider<Proxy?, Proxy?, Proxy?>
    with $Provider<Proxy?> {
  /// The node [proxyName] leads to if it cannot be used, null for one that can.
  UnavailableNodeProvider._({
    required UnavailableNodeFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'unavailableNodeProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$unavailableNodeHash();

  @override
  String toString() {
    return r'unavailableNodeProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<Proxy?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Proxy? create(Ref ref) {
    final argument = this.argument as String;
    return unavailableNode(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Proxy? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Proxy?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is UnavailableNodeProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$unavailableNodeHash() => r'314567148adddae2c67f7975437745d87e0042d5';

/// The node [proxyName] leads to if it cannot be used, null for one that can.

final class UnavailableNodeFamily extends $Family
    with $FunctionalFamilyOverride<Proxy?, String> {
  UnavailableNodeFamily._()
    : super(
        retry: null,
        name: r'unavailableNodeProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The node [proxyName] leads to if it cannot be used, null for one that can.

  UnavailableNodeProvider call(String proxyName) =>
      UnavailableNodeProvider._(argument: proxyName, from: this);

  @override
  String toString() => r'unavailableNodeProvider';
}

@ProviderFor(delayTestPhase)
final delayTestPhaseProvider = DelayTestPhaseFamily._();

final class DelayTestPhaseProvider
    extends
        $FunctionalProvider<DelayTestPhase?, DelayTestPhase?, DelayTestPhase?>
    with $Provider<DelayTestPhase?> {
  DelayTestPhaseProvider._({
    required DelayTestPhaseFamily super.from,
    required ({String proxyName, String? testUrl}) super.argument,
  }) : super(
         retry: null,
         name: r'delayTestPhaseProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$delayTestPhaseHash();

  @override
  String toString() {
    return r'delayTestPhaseProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $ProviderElement<DelayTestPhase?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  DelayTestPhase? create(Ref ref) {
    final argument = this.argument as ({String proxyName, String? testUrl});
    return delayTestPhase(
      ref,
      proxyName: argument.proxyName,
      testUrl: argument.testUrl,
    );
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DelayTestPhase? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DelayTestPhase?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is DelayTestPhaseProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$delayTestPhaseHash() => r'ea1609ae6e19dfa23429444d34728ac7de5c54a8';

final class DelayTestPhaseFamily extends $Family
    with
        $FunctionalFamilyOverride<
          DelayTestPhase?,
          ({String proxyName, String? testUrl})
        > {
  DelayTestPhaseFamily._()
    : super(
        retry: null,
        name: r'delayTestPhaseProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  DelayTestPhaseProvider call({required String proxyName, String? testUrl}) =>
      DelayTestPhaseProvider._(
        argument: (proxyName: proxyName, testUrl: testUrl),
        from: this,
      );

  @override
  String toString() => r'delayTestPhaseProvider';
}

@ProviderFor(groupPicks)
final groupPicksProvider = GroupPicksProvider._();

final class GroupPicksProvider
    extends
        $FunctionalProvider<
          Map<String, String>,
          Map<String, String>,
          Map<String, String>
        >
    with $Provider<Map<String, String>> {
  GroupPicksProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'groupPicksProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$groupPicksHash();

  @$internal
  @override
  $ProviderElement<Map<String, String>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Map<String, String> create(Ref ref) {
    return groupPicks(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, String>>(value),
    );
  }
}

String _$groupPicksHash() => r'5193b2c6a0a8f1983f41f1573713709247489408';

/// The [groupPicks] that [delay] was measured with.

@ProviderFor(delayPicks)
final delayPicksProvider = DelayPicksFamily._();

/// The [groupPicks] that [delay] was measured with.

final class DelayPicksProvider
    extends
        $FunctionalProvider<
          Map<String, String>?,
          Map<String, String>?,
          Map<String, String>?
        >
    with $Provider<Map<String, String>?> {
  /// The [groupPicks] that [delay] was measured with.
  DelayPicksProvider._({
    required DelayPicksFamily super.from,
    required ({String proxyName, String? testUrl}) super.argument,
  }) : super(
         retry: null,
         name: r'delayPicksProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$delayPicksHash();

  @override
  String toString() {
    return r'delayPicksProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $ProviderElement<Map<String, String>?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Map<String, String>? create(Ref ref) {
    final argument = this.argument as ({String proxyName, String? testUrl});
    return delayPicks(
      ref,
      proxyName: argument.proxyName,
      testUrl: argument.testUrl,
    );
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, String>? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, String>?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is DelayPicksProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$delayPicksHash() => r'22db309812b2cb03d8177760c5d8934c36723967';

/// The [groupPicks] that [delay] was measured with.

final class DelayPicksFamily extends $Family
    with
        $FunctionalFamilyOverride<
          Map<String, String>?,
          ({String proxyName, String? testUrl})
        > {
  DelayPicksFamily._()
    : super(
        retry: null,
        name: r'delayPicksProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The [groupPicks] that [delay] was measured with.

  DelayPicksProvider call({required String proxyName, String? testUrl}) =>
      DelayPicksProvider._(
        argument: (proxyName: proxyName, testUrl: testUrl),
        from: this,
      );

  @override
  String toString() => r'delayPicksProvider';
}

@ProviderFor(selectedMap)
final selectedMapProvider = SelectedMapProvider._();

final class SelectedMapProvider
    extends
        $FunctionalProvider<
          Map<String, String>,
          Map<String, String>,
          Map<String, String>
        >
    with $Provider<Map<String, String>> {
  SelectedMapProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'selectedMapProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$selectedMapHash();

  @$internal
  @override
  $ProviderElement<Map<String, String>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Map<String, String> create(Ref ref) {
    return selectedMap(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, String>>(value),
    );
  }
}

String _$selectedMapHash() => r'd4438d8d87d0c7ec7d9c5d02f577cdba6ba2a785';

@ProviderFor(unfoldSet)
final unfoldSetProvider = UnfoldSetProvider._();

final class UnfoldSetProvider
    extends $FunctionalProvider<Set<String>, Set<String>, Set<String>>
    with $Provider<Set<String>> {
  UnfoldSetProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'unfoldSetProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$unfoldSetHash();

  @$internal
  @override
  $ProviderElement<Set<String>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Set<String> create(Ref ref) {
    return unfoldSet(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<String>>(value),
    );
  }
}

String _$unfoldSetHash() => r'59a5b417611533069462ddf31eca080ab2f74ac9';

@ProviderFor(realSelectedProxyState)
final realSelectedProxyStateProvider = RealSelectedProxyStateFamily._();

final class RealSelectedProxyStateProvider
    extends
        $FunctionalProvider<
          SelectedProxyState,
          SelectedProxyState,
          SelectedProxyState
        >
    with $Provider<SelectedProxyState> {
  RealSelectedProxyStateProvider._({
    required RealSelectedProxyStateFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'realSelectedProxyStateProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$realSelectedProxyStateHash();

  @override
  String toString() {
    return r'realSelectedProxyStateProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<SelectedProxyState> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  SelectedProxyState create(Ref ref) {
    final argument = this.argument as String;
    return realSelectedProxyState(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SelectedProxyState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SelectedProxyState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is RealSelectedProxyStateProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$realSelectedProxyStateHash() =>
    r'42fa131419f0a26e30c4f5269bf020893b7f828c';

final class RealSelectedProxyStateFamily extends $Family
    with $FunctionalFamilyOverride<SelectedProxyState, String> {
  RealSelectedProxyStateFamily._()
    : super(
        retry: null,
        name: r'realSelectedProxyStateProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  RealSelectedProxyStateProvider call(String proxyName) =>
      RealSelectedProxyStateProvider._(argument: proxyName, from: this);

  @override
  String toString() => r'realSelectedProxyStateProvider';
}

@ProviderFor(proxyName)
final proxyNameProvider = ProxyNameFamily._();

final class ProxyNameProvider
    extends $FunctionalProvider<String?, String?, String?>
    with $Provider<String?> {
  ProxyNameProvider._({
    required ProxyNameFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'proxyNameProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$proxyNameHash();

  @override
  String toString() {
    return r'proxyNameProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  String? create(Ref ref) {
    final argument = this.argument as String;
    return proxyName(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ProxyNameProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$proxyNameHash() => r'a34d43762ff87d7ccd504a7e9ab66a25396b529f';

final class ProxyNameFamily extends $Family
    with $FunctionalFamilyOverride<String?, String> {
  ProxyNameFamily._()
    : super(
        retry: null,
        name: r'proxyNameProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  ProxyNameProvider call(String groupName) =>
      ProxyNameProvider._(argument: groupName, from: this);

  @override
  String toString() => r'proxyNameProvider';
}

@ProviderFor(selectedProxyName)
final selectedProxyNameProvider = SelectedProxyNameFamily._();

final class SelectedProxyNameProvider
    extends $FunctionalProvider<String?, String?, String?>
    with $Provider<String?> {
  SelectedProxyNameProvider._({
    required SelectedProxyNameFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'selectedProxyNameProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$selectedProxyNameHash();

  @override
  String toString() {
    return r'selectedProxyNameProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  String? create(Ref ref) {
    final argument = this.argument as String;
    return selectedProxyName(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SelectedProxyNameProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$selectedProxyNameHash() => r'417c99385108d630b7cc8aaa3e94abd7011cbc58';

final class SelectedProxyNameFamily extends $Family
    with $FunctionalFamilyOverride<String?, String> {
  SelectedProxyNameFamily._()
    : super(
        retry: null,
        name: r'selectedProxyNameProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  SelectedProxyNameProvider call(String groupName) =>
      SelectedProxyNameProvider._(argument: groupName, from: this);

  @override
  String toString() => r'selectedProxyNameProvider';
}

@ProviderFor(needUpdateGroups)
final needUpdateGroupsProvider = NeedUpdateGroupsProvider._();

final class NeedUpdateGroupsProvider
    extends
        $FunctionalProvider<
          ({bool isProxies, int sortNum, ProxiesSortType sortType}),
          ({bool isProxies, int sortNum, ProxiesSortType sortType}),
          ({bool isProxies, int sortNum, ProxiesSortType sortType})
        >
    with $Provider<({bool isProxies, int sortNum, ProxiesSortType sortType})> {
  NeedUpdateGroupsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'needUpdateGroupsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$needUpdateGroupsHash();

  @$internal
  @override
  $ProviderElement<({bool isProxies, int sortNum, ProxiesSortType sortType})>
  $createElement($ProviderPointer pointer) => $ProviderElement(pointer);

  @override
  ({bool isProxies, int sortNum, ProxiesSortType sortType}) create(Ref ref) {
    return needUpdateGroups(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(
    ({bool isProxies, int sortNum, ProxiesSortType sortType}) value,
  ) {
    return $ProviderOverride(
      origin: this,
      providerOverride:
          $SyncValueProvider<
            ({bool isProxies, int sortNum, ProxiesSortType sortType})
          >(value),
    );
  }
}

String _$needUpdateGroupsHash() => r'90b7cb35c96bda157cf436e32f251e58721ef757';

@ProviderFor(currentProfile)
final currentProfileProvider = CurrentProfileProvider._();

final class CurrentProfileProvider
    extends $FunctionalProvider<Profile?, Profile?, Profile?>
    with $Provider<Profile?> {
  CurrentProfileProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'currentProfileProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$currentProfileHash();

  @$internal
  @override
  $ProviderElement<Profile?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Profile? create(Ref ref) {
    return currentProfile(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Profile? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Profile?>(value),
    );
  }
}

String _$currentProfileHash() => r'55f3cb9570a0aa6b9e0b83a36693b69d52e753ab';

@ProviderFor(profile)
final profileProvider = ProfileFamily._();

final class ProfileProvider
    extends $FunctionalProvider<Profile?, Profile?, Profile?>
    with $Provider<Profile?> {
  ProfileProvider._({
    required ProfileFamily super.from,
    required int? super.argument,
  }) : super(
         retry: null,
         name: r'profileProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$profileHash();

  @override
  String toString() {
    return r'profileProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<Profile?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Profile? create(Ref ref) {
    final argument = this.argument as int?;
    return profile(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Profile? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Profile?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ProfileProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$profileHash() => r'8de429dc0844c6b6155032ad3c9546231e08cead';

final class ProfileFamily extends $Family
    with $FunctionalFamilyOverride<Profile?, int?> {
  ProfileFamily._()
    : super(
        retry: null,
        name: r'profileProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  ProfileProvider call(int? profileId) =>
      ProfileProvider._(argument: profileId, from: this);

  @override
  String toString() => r'profileProvider';
}

/// Null for a custom profile, whose groups are the app's own.

@ProviderFor(sourcePreview)
final sourcePreviewProvider = SourcePreviewFamily._();

/// Null for a custom profile, whose groups are the app's own.

final class SourcePreviewProvider
    extends
        $FunctionalProvider<
          AsyncValue<ProfilePreview?>,
          ProfilePreview?,
          FutureOr<ProfilePreview?>
        >
    with $FutureModifier<ProfilePreview?>, $FutureProvider<ProfilePreview?> {
  /// Null for a custom profile, whose groups are the app's own.
  SourcePreviewProvider._({
    required SourcePreviewFamily super.from,
    required int super.argument,
  }) : super(
         retry: _noRetry,
         name: r'sourcePreviewProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$sourcePreviewHash();

  @override
  String toString() {
    return r'sourcePreviewProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<ProfilePreview?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<ProfilePreview?> create(Ref ref) {
    final argument = this.argument as int;
    return sourcePreview(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is SourcePreviewProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$sourcePreviewHash() => r'bdcbd70705dacd091fc228f79fa0f49c7c597f4d';

/// Null for a custom profile, whose groups are the app's own.

final class SourcePreviewFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<ProfilePreview?>, int> {
  SourcePreviewFamily._()
    : super(
        retry: _noRetry,
        name: r'sourcePreviewProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Null for a custom profile, whose groups are the app's own.

  SourcePreviewProvider call(int profileId) =>
      SourcePreviewProvider._(argument: profileId, from: this);

  @override
  String toString() => r'sourcePreviewProvider';
}

@ProviderFor(tailnetTargets)
final tailnetTargetsProvider = TailnetTargetsFamily._();

final class TailnetTargetsProvider
    extends
        $FunctionalProvider<
          AsyncValue<TailnetProxies>,
          TailnetProxies,
          FutureOr<TailnetProxies>
        >
    with $FutureModifier<TailnetProxies>, $FutureProvider<TailnetProxies> {
  TailnetTargetsProvider._({
    required TailnetTargetsFamily super.from,
    required int super.argument,
  }) : super(
         retry: _noRetry,
         name: r'tailnetTargetsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$tailnetTargetsHash();

  @override
  String toString() {
    return r'tailnetTargetsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<TailnetProxies> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<TailnetProxies> create(Ref ref) {
    final argument = this.argument as int;
    return tailnetTargets(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is TailnetTargetsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$tailnetTargetsHash() => r'a4bd58acbcefb97a3791b3ecc039ab0def3368ec';

final class TailnetTargetsFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<TailnetProxies>, int> {
  TailnetTargetsFamily._()
    : super(
        retry: _noRetry,
        name: r'tailnetTargetsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  TailnetTargetsProvider call(int id) =>
      TailnetTargetsProvider._(argument: id, from: this);

  @override
  String toString() => r'tailnetTargetsProvider';
}

@ProviderFor(profileMatchTarget)
final profileMatchTargetProvider = ProfileMatchTargetFamily._();

final class ProfileMatchTargetProvider
    extends $FunctionalProvider<AsyncValue<String?>, String?, FutureOr<String?>>
    with $FutureModifier<String?>, $FutureProvider<String?> {
  ProfileMatchTargetProvider._({
    required ProfileMatchTargetFamily super.from,
    required int super.argument,
  }) : super(
         retry: _noRetry,
         name: r'profileMatchTargetProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$profileMatchTargetHash();

  @override
  String toString() {
    return r'profileMatchTargetProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String?> create(Ref ref) {
    final argument = this.argument as int;
    return profileMatchTarget(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ProfileMatchTargetProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$profileMatchTargetHash() =>
    r'172aaf17c6ee075c2bc930e7272a1d3fc077588b';

final class ProfileMatchTargetFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<String?>, int> {
  ProfileMatchTargetFamily._()
    : super(
        retry: _noRetry,
        name: r'profileMatchTargetProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  ProfileMatchTargetProvider call(int profileId) =>
      ProfileMatchTargetProvider._(argument: profileId, from: this);

  @override
  String toString() => r'profileMatchTargetProvider';
}

/// What the user set over the profile: a custom profile's own settings, with
/// the keys of the app's TUN overrides and not their values, or the app's
/// overrides for any other profile. DNS that is off in a custom profile counts
/// as not set.

@ProviderFor(profileOverrides)
final profileOverridesProvider = ProfileOverridesFamily._();

/// What the user set over the profile: a custom profile's own settings, with
/// the keys of the app's TUN overrides and not their values, or the app's
/// overrides for any other profile. DNS that is off in a custom profile counts
/// as not set.

final class ProfileOverridesProvider
    extends
        $FunctionalProvider<
          ProfileOverrides,
          ProfileOverrides,
          ProfileOverrides
        >
    with $Provider<ProfileOverrides> {
  /// What the user set over the profile: a custom profile's own settings, with
  /// the keys of the app's TUN overrides and not their values, or the app's
  /// overrides for any other profile. DNS that is off in a custom profile counts
  /// as not set.
  ProfileOverridesProvider._({
    required ProfileOverridesFamily super.from,
    required int? super.argument,
  }) : super(
         retry: null,
         name: r'profileOverridesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$profileOverridesHash();

  @override
  String toString() {
    return r'profileOverridesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<ProfileOverrides> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ProfileOverrides create(Ref ref) {
    final argument = this.argument as int?;
    return profileOverrides(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ProfileOverrides value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ProfileOverrides>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ProfileOverridesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$profileOverridesHash() => r'2716e40bef6dc760680489d517187299475aa9f8';

/// What the user set over the profile: a custom profile's own settings, with
/// the keys of the app's TUN overrides and not their values, or the app's
/// overrides for any other profile. DNS that is off in a custom profile counts
/// as not set.

final class ProfileOverridesFamily extends $Family
    with $FunctionalFamilyOverride<ProfileOverrides, int?> {
  ProfileOverridesFamily._()
    : super(
        retry: null,
        name: r'profileOverridesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// What the user set over the profile: a custom profile's own settings, with
  /// the keys of the app's TUN overrides and not their values, or the app's
  /// overrides for any other profile. DNS that is off in a custom profile counts
  /// as not set.

  ProfileOverridesProvider call(int? profileId) =>
      ProfileOverridesProvider._(argument: profileId, from: this);

  @override
  String toString() => r'profileOverridesProvider';
}

/// Subscription profiles double as proxy providers for custom profiles.

@ProviderFor(profileProviders)
final profileProvidersProvider = ProfileProvidersProvider._();

/// Subscription profiles double as proxy providers for custom profiles.

final class ProfileProvidersProvider
    extends
        $FunctionalProvider<
          Map<String, Profile>,
          Map<String, Profile>,
          Map<String, Profile>
        >
    with $Provider<Map<String, Profile>> {
  /// Subscription profiles double as proxy providers for custom profiles.
  ProfileProvidersProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'profileProvidersProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$profileProvidersHash();

  @$internal
  @override
  $ProviderElement<Map<String, Profile>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Map<String, Profile> create(Ref ref) {
    return profileProviders(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, Profile> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, Profile>>(value),
    );
  }
}

String _$profileProvidersHash() => r'11354a04772bad6ae9a12564b26b3911c4ebe5bb';

@ProviderFor(landings)
final landingsProvider = LandingsFamily._();

final class LandingsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<Landing>>,
          List<Landing>,
          FutureOr<List<Landing>>
        >
    with $FutureModifier<List<Landing>>, $FutureProvider<List<Landing>> {
  LandingsProvider._({
    required LandingsFamily super.from,
    required int super.argument,
  }) : super(
         retry: _noRetry,
         name: r'landingsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$landingsHash();

  @override
  String toString() {
    return r'landingsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<Landing>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<Landing>> create(Ref ref) {
    final argument = this.argument as int;
    return landings(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is LandingsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$landingsHash() => r'cf8aa8e60c3871631c77a2bcf746bacf49444c10';

final class LandingsFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<Landing>>, int> {
  LandingsFamily._()
    : super(
        retry: _noRetry,
        name: r'landingsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  LandingsProvider call(int profileId) =>
      LandingsProvider._(argument: profileId, from: this);

  @override
  String toString() => r'landingsProvider';
}

@ProviderFor(landingChoices)
final landingChoicesProvider = LandingChoicesFamily._();

final class LandingChoicesProvider
    extends
        $FunctionalProvider<
          AsyncValue<LandingChoices>,
          LandingChoices,
          FutureOr<LandingChoices>
        >
    with $FutureModifier<LandingChoices>, $FutureProvider<LandingChoices> {
  LandingChoicesProvider._({
    required LandingChoicesFamily super.from,
    required int super.argument,
  }) : super(
         retry: _noRetry,
         name: r'landingChoicesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$landingChoicesHash();

  @override
  String toString() {
    return r'landingChoicesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<LandingChoices> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<LandingChoices> create(Ref ref) {
    final argument = this.argument as int;
    return landingChoices(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is LandingChoicesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$landingChoicesHash() => r'defe8383458b95a84b0379ee707bc18fd50f0582';

final class LandingChoicesFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<LandingChoices>, int> {
  LandingChoicesFamily._()
    : super(
        retry: _noRetry,
        name: r'landingChoicesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  LandingChoicesProvider call(int profileId) =>
      LandingChoicesProvider._(argument: profileId, from: this);

  @override
  String toString() => r'landingChoicesProvider';
}

@ProviderFor(listedProxies)
final listedProxiesProvider = ListedProxiesProvider._();

final class ListedProxiesProvider
    extends
        $FunctionalProvider<
          Map<String, Proxy>,
          Map<String, Proxy>,
          Map<String, Proxy>
        >
    with $Provider<Map<String, Proxy>> {
  ListedProxiesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'listedProxiesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$listedProxiesHash();

  @$internal
  @override
  $ProviderElement<Map<String, Proxy>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Map<String, Proxy> create(Ref ref) {
    return listedProxies(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, Proxy> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, Proxy>>(value),
    );
  }
}

String _$listedProxiesHash() => r'be8bf4e06ea3a276cdf7c715779f0ea5b63b74c2';

/// Null for what has no link of its own, even where its path runs through one.

@ProviderFor(ownPathStatus)
final ownPathStatusProvider = OwnPathStatusFamily._();

/// Null for what has no link of its own, even where its path runs through one.

final class OwnPathStatusProvider
    extends $FunctionalProvider<PathStatus?, PathStatus?, PathStatus?>
    with $Provider<PathStatus?> {
  /// Null for what has no link of its own, even where its path runs through one.
  OwnPathStatusProvider._({
    required OwnPathStatusFamily super.from,
    required (String, {bool isGroup}) super.argument,
  }) : super(
         retry: null,
         name: r'ownPathStatusProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$ownPathStatusHash();

  @override
  String toString() {
    return r'ownPathStatusProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $ProviderElement<PathStatus?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  PathStatus? create(Ref ref) {
    final argument = this.argument as (String, {bool isGroup});
    return ownPathStatus(ref, argument.$1, isGroup: argument.isGroup);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PathStatus? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PathStatus?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is OwnPathStatusProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$ownPathStatusHash() => r'dca47bbfac785d973169fcb3366732bfb56dcece';

/// Null for what has no link of its own, even where its path runs through one.

final class OwnPathStatusFamily extends $Family
    with $FunctionalFamilyOverride<PathStatus?, (String, {bool isGroup})> {
  OwnPathStatusFamily._()
    : super(
        retry: null,
        name: r'ownPathStatusProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Null for what has no link of its own, even where its path runs through one.

  OwnPathStatusProvider call(String name, {required bool isGroup}) =>
      OwnPathStatusProvider._(argument: (name, isGroup: isGroup), from: this);

  @override
  String toString() => r'ownPathStatusProvider';
}

@ProviderFor(hasGroupPath)
final hasGroupPathProvider = HasGroupPathProvider._();

final class HasGroupPathProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  HasGroupPathProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'hasGroupPathProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$hasGroupPathHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return hasGroupPath(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$hasGroupPathHash() => r'2966405ef1667172459582004330912ed6060694';

/// The path that starts at a group or ends at a proxy, nearest hop first.

@ProviderFor(proxyPath)
final proxyPathProvider = ProxyPathFamily._();

/// The path that starts at a group or ends at a proxy, nearest hop first.

final class ProxyPathProvider
    extends $FunctionalProvider<ProxyPath, ProxyPath, ProxyPath>
    with $Provider<ProxyPath> {
  /// The path that starts at a group or ends at a proxy, nearest hop first.
  ProxyPathProvider._({
    required ProxyPathFamily super.from,
    required (String, {bool isGroup}) super.argument,
  }) : super(
         retry: null,
         name: r'proxyPathProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$proxyPathHash();

  @override
  String toString() {
    return r'proxyPathProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $ProviderElement<ProxyPath> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ProxyPath create(Ref ref) {
    final argument = this.argument as (String, {bool isGroup});
    return proxyPath(ref, argument.$1, isGroup: argument.isGroup);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ProxyPath value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ProxyPath>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ProxyPathProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$proxyPathHash() => r'1d8a309528e374f0a21382c04234177b74b165b3';

/// The path that starts at a group or ends at a proxy, nearest hop first.

final class ProxyPathFamily extends $Family
    with $FunctionalFamilyOverride<ProxyPath, (String, {bool isGroup})> {
  ProxyPathFamily._()
    : super(
        retry: null,
        name: r'proxyPathProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The path that starts at a group or ends at a proxy, nearest hop first.

  ProxyPathProvider call(String name, {required bool isGroup}) =>
      ProxyPathProvider._(argument: (name, isGroup: isGroup), from: this);

  @override
  String toString() => r'proxyPathProvider';
}
