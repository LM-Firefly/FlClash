import 'dart:math' as math;

import 'package:fl_clash/enum/enum.dart';

import 'generated/host_api.dart';

export 'generated/host_api.dart'
    show
        IpInfo,
        IpQuality,
        IpQualityCheck,
        IpQualityCheckState,
        IpQualityCheckStateAsking,
        IpQualityCheckStateFailed,
        IpQualityCheckStateFound,
        IpQualityFailure,
        IpQualitySource,
        IpQualitySourceStatus,
        IpSourceReport,
        IpType;

extension IpQualityCheckExt on IpQualityCheck {
  bool get isLoading => state is IpQualityCheckStateAsking;

  /// Null unless the last time failed.
  List<IpQualityFailure>? get failures => switch (state) {
    IpQualityCheckStateFailed(:final failures) => failures,
    _ => null,
  };
}

typedef IpFlagTally = ({int hits, int reporters});

typedef IpDeduction = ({IpFlag? flag, int points});

extension IpQualityExt on IpQuality {
  IpFlagTally tallyOf(IpFlag flag) {
    final answers = [
      for (final report in reports)
        switch (flag) {
          IpFlag.vpn => report.vpn,
          IpFlag.proxy => report.proxy,
          IpFlag.tor => report.tor,
          IpFlag.abuser => report.abuser,
        },
    ].nonNulls;
    return (
      hits: answers.where((hit) => hit).length,
      reporters: answers.length,
    );
  }

  List<IpDeduction> get deductions {
    final typePoints = switch (type) {
      IpType.residential || IpType.mobile => 0,
      IpType.business => 10,
      IpType.hosting => 25,
    };
    return [
      if (typePoints > 0) (flag: null, points: typePoints),
      for (final flag in IpFlag.values)
        if (tallyOf(flag) case (:final hits, :final reporters) when hits > 0)
          (
            flag: flag,
            points: switch (flag) {
              IpFlag.vpn => (15 * hits / reporters).round(),
              IpFlag.proxy => (20 * hits / reporters).round(),
              IpFlag.tor => 70,
              IpFlag.abuser => 55,
            },
          ),
    ];
  }

  /// 100 is cleanest. Null unless some source reports VPN, proxy and Tor, as
  /// an address nobody checked would otherwise score as a clean one.
  int? get score {
    final checked = reports.any(
      (report) =>
          report.vpn != null && report.proxy != null && report.tor != null,
    );
    if (!checked) {
      return null;
    }
    return math.max(
      0,
      deductions.fold(100, (score, deduction) => score - deduction.points),
    );
  }

  IpQualityLevel? get level => switch (score) {
    null => null,
    >= ipScoreGood => IpQualityLevel.good,
    >= ipScoreNormal => IpQualityLevel.normal,
    _ => IpQualityLevel.risky,
  };
}

const ipScoreGood = 80;
const ipScoreNormal = 50;
