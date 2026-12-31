import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/mitm_modules.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/svg.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host.dart';
import '../helpers/module_reads.dart';
import '../helpers/page_menu.dart';
import '../helpers/test_app.dart';

const _svg =
    '<svg viewBox="0 0 8 8">'
    '<rect width="8" height="8"/></svg>';

const _iconUrl = 'https://icons.example/sample.svg';

final _remote = MitmModule(
  id: 1,
  name: 'Sample',
  description: 'Rewrites samples',
  url: 'https://example.com/sample.sgmodule',
  icon: _iconUrl,
  lastUpdateTime: DateTime(2026, 10, 24),
  order: 0,
);

final _local = MitmModule(
  id: 2,
  name: 'Mine',
  icon: '',
  lastUpdateTime: DateTime(2026, 10, 24),
  order: 1,
);

class _Deleting extends MitmModulesAction {
  _Deleting(this.delete);

  final Future<void> Function() delete;

  @override
  Future<void> deleteModule(MitmModule module) async {
    await delete();
    await super.deleteModule(module);
  }
}

void main() {
  late ProviderContainer container;
  late List<String> fetched;

  setUp(() {
    fetched = [];
    readRemoteIcon = (src) {
      fetched.add(src);
      return Stream.value(utf8.encode(_svg));
    };
  });
  tearDown(() => readRemoteIcon = null);

  Future<void> pump(
    WidgetTester tester, {
    required List<MitmModule> modules,
    Widget child = const MitmModulesView(),
    MitmModulesAction Function()? action,
    Map<int, MitmModuleDetails?> contents = const {},
    Map<String, MitmModuleStatus> statuses = const {},
  }) async {
    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await widgetStore.putModules(modules);
    container = ProviderContainer(
      overrides: [
        if (action != null) mitmModulesActionProvider.overrideWith(action),
        mitmModuleStatusProvider.overrideWith((_) async => statuses),
        for (final module in modules)
          mitmModuleContentProvider(module.id).overrideWithBuild(
            (_, _) async => contents.containsKey(module.id)
                ? contents[module.id]
                : moduleDetails('', moduleRead()),
          ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(600, 1600));
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: child),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> openDelete(WidgetTester tester) async {
    await tester.tap(find.text('Sample'));
    await tester.pumpAndSettle();
    await openPageMenu(tester);
    await tester.tap(find.text(currentAppLocalizations.delete));
    await tester.pumpAndSettle();
    await tester.tap(find.text(currentAppLocalizations.delete).last);
  }

  hostWidgets('a row says what its module does, or where it is from, or why '
      'it does not apply', (tester) async {
    final l10n = currentAppLocalizations;
    await pump(
      tester,
      modules: [
        _remote,
        _remote.copyWith(
          id: 3,
          name: 'Plain',
          description: '',
          url: 'https://example.com/plain.sgmodule',
        ),
        _local,
        _remote.copyWith(
          id: 4,
          name: 'Gone',
          url: 'https://example.com/gone.sgmodule',
        ),
        _remote.copyWith(
          id: 5,
          name: 'Off',
          description: 'Is off',
          enabled: false,
          url: 'https://example.com/off.sgmodule',
        ),
      ],
      contents: {4: null, 5: null},
    );

    expect(find.text('Rewrites samples'), findsOne);
    expect(find.text(l10n.remote), findsOne);
    expect(find.text(l10n.local), findsOne);
    expect(find.text(l10n.mitmModuleFileMissing), findsOne);
    expect(find.text('Is off'), findsOne);

    container.read(updatingKeysProvider.notifier).start(_remote.updatingKey);
    await tester.pump();
    expect(find.byType(ActivityIndicator), findsOne);
  });

  hostWidgets('a mark keeps its size whatever it can show', (tester) async {
    await pump(
      tester,
      modules: [
        _remote,
        _local,
        _remote.copyWith(
          id: 3,
          name: 'Broken',
          icon: 'https://icons.example/broken.png',
          url: 'https://example.com/broken.sgmodule',
        ),
      ],
    );

    final marks = find.byType(MarkWell);
    expect(marks, findsNWidgets(3));
    for (final mark in marks.evaluate()) {
      expect(mark.size, const Size.square(40));
    }
    expect(find.descendant(of: marks, matching: find.text('M')), findsOne);
  });

  hostWidgets('the image of a module fills its mark on the list and its page', (
    tester,
  ) async {
    Size imageSize() => tester.getSize(find.byType(SvgPicture).last);

    await pump(tester, modules: [_remote]);
    expect(imageSize(), tester.getSize(find.byType(MarkWell)));

    await tester.tap(find.text('Sample'));
    await tester.pumpAndSettle();
    expect(imageSize(), tester.getSize(find.byType(MarkWell).last));
    expect(imageSize(), const Size.square(72));
  });

  hostWidgets('no icon is fetched for a module until the user agrees to it', (
    tester,
  ) async {
    final asking = _remote.copyWith(
      enabled: false,
      scripts: 1,
      icon: 'https://icons.example/asking.svg',
    );
    await pump(
      tester,
      modules: [asking],
      contents: {
        1: moduleDetails('', moduleRead(declaredScripts: const [1])),
      },
    );
    expect(find.text('S'), findsOne);

    await tester.tap(find.text('Sample'));
    await tester.pumpAndSettle();
    expect(find.text('S'), findsOne);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text(currentAppLocalizations.cancel));
    await tester.pumpAndSettle();
    expect((await host.client.mitmModules()).single.accepted, isFalse);
    expect(find.text('S'), findsOne);
    expect(fetched, isEmpty);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text(currentAppLocalizations.turnOn));
    await tester.pumpAndSettle();
    expect(fetched, contains(asking.icon));
    expect(find.text('S'), findsNothing);
  });

  hostWidgets('a module that awaits consent shows the image in its text', (
    tester,
  ) async {
    final image =
        'data:image/svg+xml;base64,${base64Encode(utf8.encode(_svg))}';
    await pump(
      tester,
      modules: [_remote.copyWith(enabled: false, scripts: 1, icon: image)],
    );

    expect(find.text('S'), findsNothing);
    expect(fetched, isEmpty);
  });

  for (final (module, offered, missing) in [
    (
      _remote,
      () => [
        currentAppLocalizations.preview,
        currentAppLocalizations.update,
        currentAppLocalizations.mitmEditModuleUrl,
      ],
      () => [currentAppLocalizations.edit],
    ),
    (
      _local,
      () => [currentAppLocalizations.edit],
      () => [
        currentAppLocalizations.preview,
        currentAppLocalizations.update,
        currentAppLocalizations.mitmEditModuleUrl,
      ],
    ),
  ]) {
    hostWidgets('the page of ${module.name} offers what its kind takes', (
      tester,
    ) async {
      await pump(
        tester,
        modules: [module],
        child: MitmModuleView(id: module.id),
      );
      await openPageMenu(tester);

      for (final label in [...offered(), currentAppLocalizations.delete]) {
        expect(find.text(label), findsOne, reason: label);
      }
      for (final label in missing()) {
        expect(find.text(label), findsNothing, reason: label);
      }
    });
  }

  hostWidgets('the page names the failed files and leads to them all', (
    tester,
  ) async {
    final l10n = currentAppLocalizations;
    await pump(
      tester,
      modules: [_remote],
      child: MitmModuleView(id: _remote.id),
      statuses: {
        '${_remote.id}': MitmModuleStatus.fromJson(const {
          'name': '1',
          'inForce': true,
          'resources': [
            {'url': 'https://example.com/ads.js', 'state': 'ok'},
            {
              'url': 'https://example.com/daily.js',
              'state': 'failed',
              'error': {'reason': 'http', 'status': 404, 'detail': ''},
            },
            {'url': 'https://example.com/more.js', 'state': 'missing'},
          ],
        }),
      },
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.mitmFetchHttp(404)), findsOne);
    expect(find.text(l10n.mitmResourceOk), findsNothing);

    await tester.tap(find.text(l10n.mitmAllFiles));
    await tester.pumpAndSettle();
    expect(find.text(l10n.mitmFetchHttp(404)), findsOne);
    expect(find.text(l10n.mitmResourceOk), findsOne);
    expect(find.text(l10n.mitmResourceMissing), findsOne);
  });

  JsonMap argument(
    String name,
    String type, {
    String value = '',
    String? desc,
  }) => {
    'name': name,
    'kind': {
      'type': type,
      if (type == 'select') 'options': [value],
    },
    'number': false,
    'default': value,
    'line': 1,
    'desc': ?desc,
  };

  Future<void> pumpArguments(
    WidgetTester tester,
    List<JsonMap> arguments, {
    JsonMap meta = const {},
  }) => pump(
    tester,
    modules: [_remote],
    child: MitmModuleView(id: _remote.id),
    contents: {
      _remote.id: moduleDetails(
        '',
        moduleRead(meta: meta, arguments: arguments),
      ),
    },
  );

  Finder rowOf(String argument) =>
      find.ancestor(of: find.text(argument), matching: find.byType(ListRow));

  bool isCut(WidgetTester tester, Finder text) => tester
      .renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText)),
      )
      .didExceedMaxLines;

  hostWidgets('an argument is described in its own row, and the footer '
      'describes the module alone', (tester) async {
    await pumpArguments(
      tester,
      [
        argument('Switch', 'switch', value: 'true', desc: ' One.\nTwo. \n'),
        argument('Select', 'select', value: 'A', desc: 'Picks one'),
        argument('Input', 'input', value: 'B', desc: 'Takes any'),
        argument('Blank', 'input', desc: ' \n '),
        argument('Bare', 'input'),
      ],
      meta: const {'argumentsDesc': 'About them all'},
    );

    for (final (name, description) in [
      ('Switch', 'One.\nTwo.'),
      ('Select', 'Picks one'),
      ('Input', 'Takes any'),
    ]) {
      expect(
        find.descendant(of: rowOf(name), matching: find.text(description)),
        findsOne,
        reason: name,
      );
    }
    expect(find.textContaining('Picks one'), findsOne);
    expect(find.text('About them all'), findsOne);
    expect(tester.getSize(rowOf('Blank')), tester.getSize(rowOf('Bare')));
  });

  hostWidgets("a text argument's value ends its row on one line and leaves "
      'room for its name', (tester) async {
    final long = 'https://example.com/${'path/' * 40}';
    final name = 'A long name ' * 8;
    await pumpArguments(tester, [
      argument(name, 'input', value: long),
      argument('Short', 'input', value: 'CN'),
    ]);

    final row = tester.getRect(rowOf(name));
    final value = tester.getRect(find.text(long));
    final title = tester.getRect(find.text(name));
    expect(value.left, greaterThan(title.right));
    expect(value.height, tester.getSize(find.text('CN')).height);
    expect(title.width, greaterThan(row.width / 3));
    expect(value.right, tester.getRect(find.text('CN')).right);
  });

  hostWidgets('a long description is cut only in the row of a text argument, '
      'whose dialog has it whole', (tester) async {
    String long(String name) => '$name does this. ' * 40;
    await pumpArguments(tester, [
      argument('Switch', 'switch', value: 'true', desc: long('Switch')),
      argument('Select', 'select', value: 'A', desc: long('Select')),
      argument('Input', 'input', desc: long('Input')),
    ]);

    Finder description(String name) => find.text(long(name).trim());
    expect(isCut(tester, description('Switch')), isFalse);
    expect(isCut(tester, description('Select')), isFalse);
    expect(isCut(tester, description('Input')), isTrue);

    await tester.tap(find.text('Input'));
    await tester.pumpAndSettle();
    final whole = find.descendant(
      of: find.byType(InputDialog),
      matching: description('Input'),
    );
    expect(isCut(tester, whole), isFalse);
  });

  hostWidgets('the bar takes the name in as the page scrolls past where it '
      'turns out to end', (tester) async {
    await pumpArguments(tester, [
      for (var i = 0; i < 48; i++)
        argument('Argument $i', 'switch', desc: i < 8 ? 'Does. ' * 60 : null),
    ]);
    tester.view.physicalSize = const Size(400, 850);
    await tester.pumpAndSettle();
    final title = find.ancestor(
      of: find.text(_remote.name),
      matching: find.byType(AnimatedOpacity),
    );
    expect(tester.widget<AnimatedOpacity>(title).opacity, 0);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -9000));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tester.widget<AnimatedOpacity>(title).opacity, 1);
  });

  hostWidgets('a module deleted from its page goes once the page has closed', (
    tester,
  ) async {
    var pageShown = true;
    await pump(
      tester,
      modules: [_remote, _local],
      action: () => _Deleting(() async {
        pageShown = find.byType(MitmModuleView).evaluate().isNotEmpty;
      }),
    );

    await openDelete(tester);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(pageShown, isFalse);
    expect(find.byType(MitmModulesView), findsOne);
    expect(find.text('Sample'), findsNothing);
    expect(await host.client.mitmModules(), hasLength(1));
  });

  hostWidgets('a delete that fails says so and keeps the module', (
    tester,
  ) async {
    await pump(
      tester,
      modules: [_remote],
      action: () =>
          _Deleting(() async => throw const MessageException('disk full')),
    );

    await openDelete(tester);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    expect(find.text('disk full'), findsOne);
    expect(find.text('Sample'), findsOne);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });
}
