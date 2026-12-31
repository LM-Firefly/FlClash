// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../usage.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The host that cannot tell which app a connection is of has none to rank.

@ProviderFor(usageDimensions)
final usageDimensionsProvider = UsageDimensionsProvider._();

/// The host that cannot tell which app a connection is of has none to rank.

final class UsageDimensionsProvider
    extends
        $FunctionalProvider<
          List<UsageDimension>,
          List<UsageDimension>,
          List<UsageDimension>
        >
    with $Provider<List<UsageDimension>> {
  /// The host that cannot tell which app a connection is of has none to rank.
  UsageDimensionsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'usageDimensionsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$usageDimensionsHash();

  @$internal
  @override
  $ProviderElement<List<UsageDimension>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<UsageDimension> create(Ref ref) {
    return usageDimensions(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<UsageDimension> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<UsageDimension>>(value),
    );
  }
}

String _$usageDimensionsHash() => r'fe9f2c365092849e91fe73e51f9b1394056d8b21';

/// Only Android records an app by package name, which has a label to show.

@ProviderFor(appLabel)
final appLabelProvider = AppLabelFamily._();

/// Only Android records an app by package name, which has a label to show.

final class AppLabelProvider
    extends $FunctionalProvider<AsyncValue<String?>, String?, FutureOr<String?>>
    with $FutureModifier<String?>, $FutureProvider<String?> {
  /// Only Android records an app by package name, which has a label to show.
  AppLabelProvider._({
    required AppLabelFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'appLabelProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$appLabelHash();

  @override
  String toString() {
    return r'appLabelProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String?> create(Ref ref) {
    final argument = this.argument as String;
    return appLabel(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is AppLabelProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$appLabelHash() => r'1dccdbaed80131fb48498461da064a9e51ec37e9';

/// Only Android records an app by package name, which has a label to show.

final class AppLabelFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<String?>, String> {
  AppLabelFamily._()
    : super(
        retry: null,
        name: r'appLabelProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Only Android records an app by package name, which has a label to show.

  AppLabelProvider call(String name) =>
      AppLabelProvider._(argument: name, from: this);

  @override
  String toString() => r'appLabelProvider';
}

/// One sum for each bar of [range].

@ProviderFor(usageBars)
final usageBarsProvider = UsageBarsFamily._();

/// One sum for each bar of [range].

final class UsageBarsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<UsageSum>>,
          List<UsageSum>,
          Stream<List<UsageSum>>
        >
    with $FutureModifier<List<UsageSum>>, $StreamProvider<List<UsageSum>> {
  /// One sum for each bar of [range].
  UsageBarsProvider._({
    required UsageBarsFamily super.from,
    required UsageRange super.argument,
  }) : super(
         retry: null,
         name: r'usageBarsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$usageBarsHash();

  @override
  String toString() {
    return r'usageBarsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<List<UsageSum>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<List<UsageSum>> create(Ref ref) {
    final argument = this.argument as UsageRange;
    return usageBars(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is UsageBarsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$usageBarsHash() => r'6b6fba5c84a0b21573336e91b75fa7a3fb40e9e0';

/// One sum for each bar of [range].

final class UsageBarsFamily extends $Family
    with $FunctionalFamilyOverride<Stream<List<UsageSum>>, UsageRange> {
  UsageBarsFamily._()
    : super(
        retry: null,
        name: r'usageBarsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// One sum for each bar of [range].

  UsageBarsProvider call(UsageRange range) =>
      UsageBarsProvider._(argument: range, from: this);

  @override
  String toString() => r'usageBarsProvider';
}

@ProviderFor(usageTop)
final usageTopProvider = UsageTopFamily._();

final class UsageTopProvider
    extends
        $FunctionalProvider<AsyncValue<UsageTop>, UsageTop, Stream<UsageTop>>
    with $FutureModifier<UsageTop>, $StreamProvider<UsageTop> {
  UsageTopProvider._({
    required UsageTopFamily super.from,
    required (UsageDimension, int, int) super.argument,
  }) : super(
         retry: null,
         name: r'usageTopProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$usageTopHash();

  @override
  String toString() {
    return r'usageTopProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $StreamProviderElement<UsageTop> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<UsageTop> create(Ref ref) {
    final argument = this.argument as (UsageDimension, int, int);
    return usageTop(ref, argument.$1, argument.$2, argument.$3);
  }

  @override
  bool operator ==(Object other) {
    return other is UsageTopProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$usageTopHash() => r'3214a538e41694623539c2ed03cad4bf35df28ce';

final class UsageTopFamily extends $Family
    with
        $FunctionalFamilyOverride<
          Stream<UsageTop>,
          (UsageDimension, int, int)
        > {
  UsageTopFamily._()
    : super(
        retry: null,
        name: r'usageTopProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  UsageTopProvider call(UsageDimension dimension, int from, int to) =>
      UsageTopProvider._(argument: (dimension, from, to), from: this);

  @override
  String toString() => r'usageTopProvider';
}

/// How many names each ranking of [from] to [to] has.

@ProviderFor(usageCounts)
final usageCountsProvider = UsageCountsFamily._();

/// How many names each ranking of [from] to [to] has.

final class UsageCountsProvider
    extends
        $FunctionalProvider<
          AsyncValue<Map<UsageDimension, int>>,
          Map<UsageDimension, int>,
          Stream<Map<UsageDimension, int>>
        >
    with
        $FutureModifier<Map<UsageDimension, int>>,
        $StreamProvider<Map<UsageDimension, int>> {
  /// How many names each ranking of [from] to [to] has.
  UsageCountsProvider._({
    required UsageCountsFamily super.from,
    required (int, int) super.argument,
  }) : super(
         retry: null,
         name: r'usageCountsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$usageCountsHash();

  @override
  String toString() {
    return r'usageCountsProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $StreamProviderElement<Map<UsageDimension, int>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<Map<UsageDimension, int>> create(Ref ref) {
    final argument = this.argument as (int, int);
    return usageCounts(ref, argument.$1, argument.$2);
  }

  @override
  bool operator ==(Object other) {
    return other is UsageCountsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$usageCountsHash() => r'77e200391a6573faca7c8e4fda456c5ca1151921';

/// How many names each ranking of [from] to [to] has.

final class UsageCountsFamily extends $Family
    with
        $FunctionalFamilyOverride<
          Stream<Map<UsageDimension, int>>,
          (int, int)
        > {
  UsageCountsFamily._()
    : super(
        retry: null,
        name: r'usageCountsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// How many names each ranking of [from] to [to] has.

  UsageCountsProvider call(int from, int to) =>
      UsageCountsProvider._(argument: (from, to), from: this);

  @override
  String toString() => r'usageCountsProvider';
}

/// The numbers and rankings are of [from] to [to], one day of [range] or all
/// of it; the bars are always the whole range, which a day's has none of.

@ProviderFor(usageDetail)
final usageDetailProvider = UsageDetailFamily._();

/// The numbers and rankings are of [from] to [to], one day of [range] or all
/// of it; the bars are always the whole range, which a day's has none of.

final class UsageDetailProvider
    extends
        $FunctionalProvider<
          AsyncValue<UsageDetail>,
          UsageDetail,
          Stream<UsageDetail>
        >
    with $FutureModifier<UsageDetail>, $StreamProvider<UsageDetail> {
  /// The numbers and rankings are of [from] to [to], one day of [range] or all
  /// of it; the bars are always the whole range, which a day's has none of.
  UsageDetailProvider._({
    required UsageDetailFamily super.from,
    required (UsageDimension, String, UsageRange, int, int) super.argument,
  }) : super(
         retry: null,
         name: r'usageDetailProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$usageDetailHash();

  @override
  String toString() {
    return r'usageDetailProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $StreamProviderElement<UsageDetail> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<UsageDetail> create(Ref ref) {
    final argument =
        this.argument as (UsageDimension, String, UsageRange, int, int);
    return usageDetail(
      ref,
      argument.$1,
      argument.$2,
      argument.$3,
      argument.$4,
      argument.$5,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is UsageDetailProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$usageDetailHash() => r'486522e71214b74243de986a59e5827450aae375';

/// The numbers and rankings are of [from] to [to], one day of [range] or all
/// of it; the bars are always the whole range, which a day's has none of.

final class UsageDetailFamily extends $Family
    with
        $FunctionalFamilyOverride<
          Stream<UsageDetail>,
          (UsageDimension, String, UsageRange, int, int)
        > {
  UsageDetailFamily._()
    : super(
        retry: null,
        name: r'usageDetailProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The numbers and rankings are of [from] to [to], one day of [range] or all
  /// of it; the bars are always the whole range, which a day's has none of.

  UsageDetailProvider call(
    UsageDimension dimension,
    String name,
    UsageRange range,
    int from,
    int to,
  ) => UsageDetailProvider._(
    argument: (dimension, name, range, from, to),
    from: this,
  );

  @override
  String toString() => r'usageDetailProvider';
}

@ProviderFor(usageTotal)
final usageTotalProvider = UsageTotalFamily._();

final class UsageTotalProvider
    extends
        $FunctionalProvider<AsyncValue<UsageSum>, UsageSum, Stream<UsageSum>>
    with $FutureModifier<UsageSum>, $StreamProvider<UsageSum> {
  UsageTotalProvider._({
    required UsageTotalFamily super.from,
    required (int, int) super.argument,
  }) : super(
         retry: null,
         name: r'usageTotalProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$usageTotalHash();

  @override
  String toString() {
    return r'usageTotalProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $StreamProviderElement<UsageSum> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<UsageSum> create(Ref ref) {
    final argument = this.argument as (int, int);
    return usageTotal(ref, argument.$1, argument.$2);
  }

  @override
  bool operator ==(Object other) {
    return other is UsageTotalProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$usageTotalHash() => r'baf2001994e314979f84e2aa7e9de1c073aeed3c';

final class UsageTotalFamily extends $Family
    with $FunctionalFamilyOverride<Stream<UsageSum>, (int, int)> {
  UsageTotalFamily._()
    : super(
        retry: null,
        name: r'usageTotalProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  UsageTotalProvider call(int from, int to) =>
      UsageTotalProvider._(argument: (from, to), from: this);

  @override
  String toString() => r'usageTotalProvider';
}

/// Domains are searched in the database, which keeps their many names off the
/// UI isolate; apps and nodes are few, and are searched by how they are shown.
/// A failed read stands as an error until the next stored batch reads again.

@ProviderFor(usageNames)
final usageNamesProvider = UsageNamesFamily._();

/// Domains are searched in the database, which keeps their many names off the
/// UI isolate; apps and nodes are few, and are searched by how they are shown.
/// A failed read stands as an error until the next stored batch reads again.

final class UsageNamesProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<UsageRank>>,
          List<UsageRank>,
          Stream<List<UsageRank>>
        >
    with $FutureModifier<List<UsageRank>>, $StreamProvider<List<UsageRank>> {
  /// Domains are searched in the database, which keeps their many names off the
  /// UI isolate; apps and nodes are few, and are searched by how they are shown.
  /// A failed read stands as an error until the next stored batch reads again.
  UsageNamesProvider._({
    required UsageNamesFamily super.from,
    required (
      UsageDimension,
      int,
      int,
      String, {
      UsageOrder order,
      bool ascending,
    })
    super.argument,
  }) : super(
         retry: _noRetry,
         name: r'usageNamesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$usageNamesHash();

  @override
  String toString() {
    return r'usageNamesProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $StreamProviderElement<List<UsageRank>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<List<UsageRank>> create(Ref ref) {
    final argument =
        this.argument
            as (
              UsageDimension,
              int,
              int,
              String, {
              UsageOrder order,
              bool ascending,
            });
    return usageNames(
      ref,
      argument.$1,
      argument.$2,
      argument.$3,
      argument.$4,
      order: argument.order,
      ascending: argument.ascending,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is UsageNamesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$usageNamesHash() => r'ccdd7bf9225514c9974d2ef54ba795e0211312b9';

/// Domains are searched in the database, which keeps their many names off the
/// UI isolate; apps and nodes are few, and are searched by how they are shown.
/// A failed read stands as an error until the next stored batch reads again.

final class UsageNamesFamily extends $Family
    with
        $FunctionalFamilyOverride<
          Stream<List<UsageRank>>,
          (UsageDimension, int, int, String, {UsageOrder order, bool ascending})
        > {
  UsageNamesFamily._()
    : super(
        retry: _noRetry,
        name: r'usageNamesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Domains are searched in the database, which keeps their many names off the
  /// UI isolate; apps and nodes are few, and are searched by how they are shown.
  /// A failed read stands as an error until the next stored batch reads again.

  UsageNamesProvider call(
    UsageDimension dimension,
    int from,
    int to,
    String query, {
    UsageOrder order = UsageOrder.total,
    bool ascending = false,
  }) => UsageNamesProvider._(
    argument: (dimension, from, to, query, order: order, ascending: ascending),
    from: this,
  );

  @override
  String toString() => r'usageNamesProvider';
}

@ProviderFor(usageAll)
final usageAllProvider = UsageAllFamily._();

final class UsageAllProvider
    extends
        $FunctionalProvider<
          AsyncValue<UsageAll>,
          AsyncValue<UsageAll>,
          AsyncValue<UsageAll>
        >
    with $Provider<AsyncValue<UsageAll>> {
  UsageAllProvider._({
    required UsageAllFamily super.from,
    required (
      UsageDimension,
      int,
      int,
      String, {
      UsageOrder order,
      bool ascending,
    })
    super.argument,
  }) : super(
         retry: null,
         name: r'usageAllProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$usageAllHash();

  @override
  String toString() {
    return r'usageAllProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $ProviderElement<AsyncValue<UsageAll>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  AsyncValue<UsageAll> create(Ref ref) {
    final argument =
        this.argument
            as (
              UsageDimension,
              int,
              int,
              String, {
              UsageOrder order,
              bool ascending,
            });
    return usageAll(
      ref,
      argument.$1,
      argument.$2,
      argument.$3,
      argument.$4,
      order: argument.order,
      ascending: argument.ascending,
    );
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AsyncValue<UsageAll> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AsyncValue<UsageAll>>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is UsageAllProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$usageAllHash() => r'30526881f44d503320b2c04227934e28e4689573';

final class UsageAllFamily extends $Family
    with
        $FunctionalFamilyOverride<
          AsyncValue<UsageAll>,
          (UsageDimension, int, int, String, {UsageOrder order, bool ascending})
        > {
  UsageAllFamily._()
    : super(
        retry: null,
        name: r'usageAllProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  UsageAllProvider call(
    UsageDimension dimension,
    int from,
    int to,
    String query, {
    UsageOrder order = UsageOrder.total,
    bool ascending = false,
  }) => UsageAllProvider._(
    argument: (dimension, from, to, query, order: order, ascending: ascending),
    from: this,
  );

  @override
  String toString() => r'usageAllProvider';
}

/// The seven days up to [today].

@ProviderFor(usageRecent)
final usageRecentProvider = UsageRecentFamily._();

/// The seven days up to [today].

final class UsageRecentProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<UsageSum>>,
          List<UsageSum>,
          Stream<List<UsageSum>>
        >
    with $FutureModifier<List<UsageSum>>, $StreamProvider<List<UsageSum>> {
  /// The seven days up to [today].
  UsageRecentProvider._({
    required UsageRecentFamily super.from,
    required DateTime super.argument,
  }) : super(
         retry: null,
         name: r'usageRecentProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$usageRecentHash();

  @override
  String toString() {
    return r'usageRecentProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<List<UsageSum>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<List<UsageSum>> create(Ref ref) {
    final argument = this.argument as DateTime;
    return usageRecent(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is UsageRecentProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$usageRecentHash() => r'd9520f2b337525cea86bc546b29738d610880377';

/// The seven days up to [today].

final class UsageRecentFamily extends $Family
    with $FunctionalFamilyOverride<Stream<List<UsageSum>>, DateTime> {
  UsageRecentFamily._()
    : super(
        retry: null,
        name: r'usageRecentProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The seven days up to [today].

  UsageRecentProvider call(DateTime today) =>
      UsageRecentProvider._(argument: today, from: this);

  @override
  String toString() => r'usageRecentProvider';
}

@ProviderFor(mcpCalls)
final mcpCallsProvider = McpCallsProvider._();

final class McpCallsProvider
    extends
        $FunctionalProvider<AsyncValue<McpCalls>, McpCalls, Stream<McpCalls>>
    with $FutureModifier<McpCalls>, $StreamProvider<McpCalls> {
  McpCallsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mcpCallsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mcpCallsHash();

  @$internal
  @override
  $StreamProviderElement<McpCalls> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<McpCalls> create(Ref ref) {
    return mcpCalls(ref);
  }
}

String _$mcpCallsHash() => r'3ac1b6d30ba891a58fdac3ca2c100a35e09234e5';

@ProviderFor(usageRecorded)
final usageRecordedProvider = UsageRecordedProvider._();

final class UsageRecordedProvider
    extends $FunctionalProvider<AsyncValue<bool>, bool, Stream<bool>>
    with $FutureModifier<bool>, $StreamProvider<bool> {
  UsageRecordedProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'usageRecordedProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$usageRecordedHash();

  @$internal
  @override
  $StreamProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<bool> create(Ref ref) {
    return usageRecorded(ref);
  }
}

String _$usageRecordedHash() => r'3b27aceedff155c49e7541b18ce830ef8ea6cfc2';
