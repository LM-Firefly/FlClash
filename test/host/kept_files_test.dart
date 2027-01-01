import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../core/api/fake_channel.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';

void main() {
  testWidgets('any command says which files were not put back', (tester) async {
    const size = Size(1000, 800);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final channel = FakeFrameChannel();
    host = AppHost(channel, version: 'test');
    addTearDown(() => host = null);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).update((_) => size);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: HostScaffold(body: SizedBox.shrink())),
      ),
    );

    final failed = expectLater(
      host.client.tell('scripts.delete', {'id': 1}),
      throwsA(isA<CoreMethodException>()),
    );
    await tester.pump();
    channel.answer(
      channel.lastCall('host.hello')['id'],
      json.decode(
        File('services/host/tests/wire/hello.json').readAsStringSync(),
      ),
    );
    await tester.pump();
    const message = 'disk full\nNot put back:\n/data/a ← /data/temp/replaced/a';
    channel.fail(channel.lastCall('scripts.delete')['id'], {
      'code': -32017,
      'message': message,
      'data': {'kind': 'rejected', 'reason': 'not_put_back'},
    });
    await tester.pumpAndSettle();
    await failed;

    final shown = find.text(currentAppLocalizations.filesNotPutBack(message));
    expect(shown, findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(shown, findsOneWidget);
    await tester.tap(find.text(currentAppLocalizations.confirm));
    await tester.pumpAndSettle();
    expect(shown, findsNothing);
  });
}
