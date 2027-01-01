import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/manager/run_notices.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final JsonMap told =
      json.decode(File('services/host/tests/wire/run.json').readAsStringSync())
          as JsonMap;

  test('what runs is read as the host tells it', () {
    final run = RunStatus.fromJson(told['run']! as JsonMap);
    expect(run.core, CoreStatus.connected);
    expect(run.session, 2);
    expect(
      run.stoppedBy,
      const RunFailure(code: 'timeout', message: 'no answer', policyError: 577),
    );
    expect((run.running, run.ready, run.stale), (true, true, true));
    expect(run.startedAt, DateTime.fromMillisecondsSinceEpoch(7000));
    expect(
      run.applied,
      const AppliedProfile(
        id: 1,
        summary: AppliedSummary(groups: 3, proxies: 4, rules: 5, mitm: true),
      ),
    );
    expect(run.warnings.single.message, 'unused');
    expect(run.skippedRules, const [
      SkippedRule(
        rule: 'RULE-SET,ads,REJECT',
        lacking: Lacking.ruleSet,
        name: 'ads',
      ),
    ]);
    expect(run.unloadedRuleSets, ['ads']);
    expect(run.faults.single.reason, FaultReason.addressInUse);
    expect(
      (run.tun, run.proxy, run.proxyIsOurs),
      (
        const TakeoverFailed(why: RunFailure(code: 'not_authorized')),
        const TakeoverOn(),
        true,
      ),
    );
  });

  test('a report of the network is read as the host numbers it', () {
    final sample =
        json.decode(
              File('services/host/tests/wire/network.json').readAsStringSync(),
            )
            as JsonMap;
    expect(
      networkTopic.decode(sample['topic']),
      const NetworkReport(number: 1, wifi: true, vpn: false),
    );
  });

  test('each notice says what went wrong', () {
    loadAppLocalizations(const Locale('en'));
    final l10n = currentAppLocalizations;
    final notices = noticesTopic.decode(told['notices']);
    expect(notices.map(runNoticeMessage), [
      startsWith(l10n.coreStoppedWithReason('')),
      contains('no such proxy'),
      isNull,
      l10n.tunAuthorizationFailed,
      l10n.helperCorruptTip,
    ]);
    expect(notices[2].port, 7890);
  });

  test('a system proxy that could not be changed is told with its reason', () {
    final l10n = currentAppLocalizations;
    for (final (code, message) in [
      (null, l10n.systemProxyFailed('busy')),
      ('proxy_needs_admin', l10n.systemProxyNeedsAdmin),
    ]) {
      final notice = RunNotice.fromJson({
        'id': 1,
        'kind': 'proxy_failed',
        'text': '',
        'detail': {'code': code, 'message': 'busy'},
      });
      expect(runNoticeMessage(notice), message);
    }
  });
}
