import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/mitm_module_link.dart';
import 'package:fl_clash/views/config/mitm_modules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host.dart';
import '../helpers/test_app.dart';

const _url = 'https://example.com/new.sgmodule';
const _other = 'https://example.com/other.sgmodule';

final _stored = MitmModule(
  id: 1,
  name: 'Sample',
  url: 'https://example.com/sample.sgmodule',
  lastUpdateTime: DateTime(2026),
);

void main() {
  late MitmModuleLinks links;

  Future<List<String?>> urls() async => [
    for (final module in await host.client.mitmModules()) module.url,
  ];

  Future<void> pump(WidgetTester tester, {Future<void>? download}) async {
    const size = Size(1000, 2000);
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await widgetStore.putModules([_stored]);
    widgetStore.run.answers['resources.add'] = (params) async {
      await download;
      final row = params['row']! as JsonMap;
      await widgetStore.putModules([
        _stored,
        _stored.copyWith(id: row['id']! as int, url: row['url']! as String),
      ]);
      return null;
    };
    final container = ProviderContainer(
      overrides: [mitmModuleStatusProvider.overrideWith((ref) async => {})],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).update((_) => size);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Consumer(
            builder: (_, ref, _) {
              links = MitmModuleLinks(ref);
              return const Text('Home');
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder asked(String url) => find.textContaining(
    currentAppLocalizations.addModuleFromUrlTip(url),
    findRichText: true,
  );

  Future<void> open(WidgetTester tester, String url) async {
    unawaited(links.install(url));
    await tester.pumpAndSettle();
  }

  Future<void> answer(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  hostWidgets('a module link adds nothing when it is turned down', (
    tester,
  ) async {
    await pump(tester);

    await open(tester, _url);
    expect(asked(_url), findsWidgets);
    await answer(tester, currentAppLocalizations.cancel);
    await tester.pumpAndSettle();

    expect(await urls(), [_stored.url]);
    expect(find.byType(MitmModulesView), findsNothing);
  });

  hostWidgets('a module link adds its module over the page that is open', (
    tester,
  ) async {
    await pump(tester);

    unawaited(
      globalState.navigatorKey.currentState!.push(
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => const Text('Edits')),
      ),
    );
    await tester.pumpAndSettle();
    await open(tester, _url);
    await answer(tester, currentAppLocalizations.confirm);
    await tester.pumpAndSettle();

    expect(await urls(), [_stored.url, _url]);
    expect(find.byType(MitmModulesView), findsOneWidget);
    globalState.navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Edits'), findsOneWidget);
  });

  hostWidgets('a module that is there already is named, not added', (
    tester,
  ) async {
    await pump(tester);
    final l10n = currentAppLocalizations;

    unawaited(links.install(_stored.url!));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(asked(_stored.url!), findsNothing);
    expect(find.text(l10n.existsTip(l10n.mitmModule)), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(await urls(), [_stored.url]);
  });

  hostWidgets('links that come while one is asked about are dropped', (
    tester,
  ) async {
    await pump(tester);

    await open(tester, _url);
    await open(tester, _url);
    await open(tester, _other);
    await answer(tester, currentAppLocalizations.cancel);
    await tester.pumpAndSettle();

    expect(asked(_url), findsNothing);
    expect(asked(_other), findsNothing);
    await open(tester, _other);
    expect(asked(_other), findsWidgets);
  });

  hostWidgets('an address being downloaded is not asked about again', (
    tester,
  ) async {
    final download = Completer<void>();
    await pump(tester, download: download.future);

    await open(tester, _url);
    await answer(tester, currentAppLocalizations.confirm);
    unawaited(links.install(_url));
    await tester.pump(const Duration(seconds: 1));
    expect(asked(_url), findsNothing);

    download.complete();
    await tester.pumpAndSettle();
    expect(await urls(), [_stored.url, _url]);
  });
}
