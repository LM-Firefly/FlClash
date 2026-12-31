import 'dart:convert';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:riverpod/riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';

final _start = DateTime.utc(2026, 10, 29);

MitmExchangeList _list({required bool closed, required bool pending}) =>
    MitmExchangeList(
      capturing: true,
      closed: closed,
      exchanges: [
        MitmExchangeSummary(
          id: 1,
          start: _start,
          pending: pending,
          method: 'GET',
          url: 'https://a.test/',
        ),
      ],
    );

void main() {
  testWidgets('requests are fetched again until the connection settles', (
    tester,
  ) async {
    final answers = [
      _list(closed: false, pending: false),
      _list(closed: true, pending: true),
      _list(closed: true, pending: false),
    ];
    var calls = 0;
    final mocks = coreMocks();
    when(() => mocks.api.mitmExchanges(1)).thenAnswer(
      (_) async => jsonDecode(
        jsonEncode(answers[(calls++).clamp(0, answers.length - 1)]),
      ),
    );
    final container = ProviderContainer(
      overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
    );
    addTearDown(container.dispose);
    container.listen(mitmExchangesProvider(1), (_, _) {});

    for (var second = 0; second < 12; second++) {
      await tester.pump(const Duration(seconds: 1));
    }

    expect(calls, answers.length);
    expect(container.read(mitmExchangesProvider(1)).value, answers.last);
  });

  testWidgets('nothing is fetched while the app is out of sight, and at once '
      'as it comes back', (tester) async {
    var lists = 0;
    var singles = 0;
    final list = _list(closed: false, pending: true);
    final mocks = coreMocks();
    when(() => mocks.api.mitmExchanges(1)).thenAnswer((_) async {
      lists++;
      return jsonDecode(jsonEncode(list));
    });
    when(() => mocks.api.mitmExchange(1)).thenAnswer((_) async {
      singles++;
      return jsonDecode(
        jsonEncode(MitmExchange(id: 1, start: _start, pending: true)),
      );
    });
    final container = ProviderContainer(
      overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
    );
    addTearDown(container.dispose);
    container.listen(mitmExchangesProvider(1), (_, _) {});
    container.listen(mitmExchangeProvider(1), (_, _) {});
    await tester.pump(const Duration(seconds: 1));
    expect((lists, singles), (1, 1));

    final visible = container.read(appVisibleProvider.notifier);
    visible.shown = false;
    for (var second = 0; second < 10; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect((lists, singles), (1, 1));

    visible.shown = true;
    await tester.pump(Duration.zero);
    expect((lists, singles), (2, 2));
    await tester.pump(const Duration(seconds: 1));
    expect((lists, singles), (2, 2));
    await tester.pump(const Duration(seconds: 1));
    expect((lists, singles), (3, 3));
  });
}
