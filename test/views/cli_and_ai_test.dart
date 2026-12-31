import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/usage.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/cli_and_ai.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/local_network.dart';
import '../helpers/phone.dart';
import '../helpers/test_app.dart';

const _on = Mcp(enable: true, token: 'example');
const _onLan = Mcp(enable: true, allowLan: true, token: 'example');
const _tailnet = MeshStatus(
  state: MeshState.running,
  own: MeshPeer(
    id: 'n',
    name: 'phone',
    addrs: ['fd7a:115c:a1e0::7', '100.64.0.7'],
  ),
);
const _noCalls = McpCalls(callers: [], today: [], strangers: []);

void main() {
  late ProviderContainer container;
  late List<String> events;
  late int asked;

  setUp(runAsPhone);

  Future<void> pump(
    WidgetTester tester, {
    Mcp mcp = _on,
    String? ip = '192.0.2.7',
    McpFault? fault,
    bool granted = true,
    TailnetPhase phase = TailnetPhase.connected,
    AsyncValue<McpCalls> calls = const AsyncData(_noCalls),
  }) async {
    tester.view
      ..physicalSize = const Size(400, 1200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    events = [];
    asked = 0;
    container = ProviderContainer(
      overrides: [
        mcpSettingProvider.overrideWithBuild((_, _) => mcp),
        mcpFaultStateProvider.overrideWithBuild((_, _) => fault),
        appSettingProvider.overrideWithBuild((_, _) => const AppSettingProps()),
        localIpProvider.overrideWithBuild((_, _) => ip),
        tailnetPhaseProvider.overrideWithValue(phase),
        tailnetStatusProvider.overrideWith((_) => Stream.value(_tailnet)),
        mcpCallsProvider.overrideWith(
          (_) => asked++ == 0
              ? switch (calls) {
                  AsyncData(:final value) => Stream.value(value),
                  AsyncError(:final error) => Stream.error(error),
                  _ => Stream.fromFuture(Completer<McpCalls>().future),
                }
              : Stream.fromFuture(Completer<McpCalls>().future),
        ),
        systemActionProvider.overrideWith(
          () => LocalNetworkSystemAction(events, granted: granted),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(400, 1200);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: HostScaffold(body: CliAndAiView())),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> watchClipboard(WidgetTester tester) {
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    return copied;
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> reach(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> resume(WidgetTester tester) async {
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  testWidgets(
    'where an extension answers, the page says that the VPN is needed',
    (tester) async {
      await pump(tester, mcp: const Mcp());
      final l = currentAppLocalizations;
      expect(find.textContaining(l.mcpNeedsVpn), findsNothing);
      system.hostKind = HostKind.tunnelExtension;
      await pump(tester, mcp: const Mcp());
      expect(find.textContaining(l.mcpNeedsVpn), findsOneWidget);
    },
  );

  Finder fault(Pattern reason) => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        (widget.properties.tooltip?.contains(reason) ?? false),
  );

  testWidgets('off, neither the token nor a way in is offered', (tester) async {
    await pump(tester, mcp: const Mcp());
    final l = currentAppLocalizations;
    expect(find.text('9191'), findsOneWidget);
    expect(find.text(l.trustedSource), findsOneWidget);
    for (final text in [l.token, l.mcpConnect]) {
      expect(find.text(text), findsNothing, reason: text);
    }

    await tester.tap(find.text('MCP').first);
    await tester.pumpAndSettle();
    expect(container.read(mcpSettingProvider).enable, isTrue);
    for (final text in [l.token, l.mcpConnect]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('the network is let in once the system agrees', (tester) async {
    await pump(tester);
    final l = currentAppLocalizations;
    expect(find.text(l.mcpLocalNote), findsOneWidget);
    expect(events, isEmpty);
    await tap(tester, l.mcpAllowLan);
    expect(events, ['ask']);
    expect(container.read(mcpSettingProvider).allowLan, isTrue);
    expect(find.text(l.mcpLanNote), findsOneWidget);
  });

  testWidgets('a refusal leaves the network out and says why', (tester) async {
    await pump(tester, granted: false);
    final l = currentAppLocalizations;
    await tap(tester, l.mcpAllowLan);
    expect(find.text(l.mcpLanRefused), findsOneWidget);
    await tap(tester, l.settings);
    expect(events, ['ask', 'settings']);
    expect(container.read(mcpSettingProvider).allowLan, isFalse);
    expect(fault(l.mcpPermissionDenied), findsNothing);
  });

  testWidgets(
    'the calls are read again as their page opens over the last ones',
    (tester) async {
      McpCaller caller(String client, int calls, int failures) => McpCaller(
        client: client,
        ip: '192.0.2.8',
        tool: 'status',
        calls: calls,
        failures: failures,
      );
      await pump(
        tester,
        calls: AsyncData(
          McpCalls(
            callers: [caller('one', 1200, 0), caller('two', 34, 1)],
            today: const [],
            strangers: const [McpStranger(ip: '192.0.2.9', calls: 5)],
          ),
        ),
      );
      final l = currentAppLocalizations;
      expect(find.text('1,234'), findsOneWidget);
      expect(asked, 1);
      await tap(tester, l.mcpCalls);
      expect(asked, 2);
      expect(find.text(l.mcpSucceeded(99)), findsOneWidget);
      for (final text in ['one', 'two', '1,200', 'status', '5']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
    },
  );

  for (final strangers in const [
    <McpStranger>[],
    [McpStranger(ip: '192.0.2.9', calls: 5)],
  ]) {
    final refused = strangers.length;
    testWidgets('without a call the count is zero, $refused refused', (
      tester,
    ) async {
      await pump(
        tester,
        calls: AsyncData(
          McpCalls(callers: const [], today: const [], strangers: strangers),
        ),
      );
      final l = currentAppLocalizations;
      expect(find.text('0'), findsOneWidget);
      await tap(tester, l.mcpCalls);
      for (final text in [l.mcpCallsTotal, l.mcpNoCallsToday]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      for (final text in [l.mcpClients, l.mcpTopTools]) {
        expect(find.text(text), findsNothing, reason: text);
      }
      expect(find.textContaining('%'), findsNothing);
      for (final text in [l.mcpWrongToken, '5']) {
        expect(find.text(text), findsNWidgets(refused), reason: text);
      }
    });
  }

  testWidgets('no count stands for one that is not known', (tester) async {
    await pump(tester, calls: const AsyncLoading());
    expect(find.text(currentAppLocalizations.mcpCalls), findsOneWidget);
    expect(find.text('0'), findsNothing);
  });

  testWidgets('why the calls cannot be read is told', (tester) async {
    await pump(
      tester,
      calls: const AsyncError(FormatException('spoiled'), StackTrace.empty),
    );
    final l = currentAppLocalizations;
    expect(find.text('0'), findsNothing);
    await tap(tester, l.mcpCalls);
    expect(find.text(l.readFailed), findsOneWidget);
    expect(find.textContaining('spoiled'), findsOneWidget);
  });

  testWidgets('one switch lets it edit', (tester) async {
    await pump(tester);
    expect(container.read(mcpSettingProvider).allowEditing, isFalse);
    await tap(tester, currentAppLocalizations.trustedSource);
    expect(container.read(mcpSettingProvider).allowEditing, isTrue);
  });

  testWidgets('commands name the token and never hold it', (tester) async {
    final copied = watchClipboard(tester);
    final l = currentAppLocalizations;
    for (final (client, command) in [
      (
        'Claude Code',
        'claude mcp add --transport http --scope user flc-android '
            '"http://192.0.2.7:9191/mcp" '
            "--header 'Authorization: Bearer \${FLC_ANDROID_TOKEN}'",
      ),
      (
        'Codex',
        'codex mcp add flc-android --url "http://192.0.2.7:9191/mcp" '
            '--bearer-token-env-var FLC_ANDROID_TOKEN',
      ),
    ]) {
      await pump(tester, mcp: _onLan);
      await tap(tester, l.mcpConnect);
      await tester.tap(find.text(client).first);
      await tester.pumpAndSettle();
      await reach(tester, find.textContaining('read -rs'));
      expect(
        copied.removeLast(),
        "printf 'Token: '; read -rs T; echo; "
        r'F=~/.${SHELL##*/}rc; touch "$F" && chmod go= "$F" && '
        r'''printf "\nexport FLC_ANDROID_TOKEN='%s'\n" "$T" >> "$F"; '''
        'unset T F',
      );
      await reach(tester, find.text(command));
      expect(copied.removeLast(), command);
      await reach(tester, find.text(l.copyToken));
      expect(copied.removeLast(), 'example');
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('only the addresses that work are offered', (tester) async {
    const both = Mcp(
      enable: true,
      allowLan: true,
      allowTailscale: true,
      token: 'example',
    );
    for (final (ip, granted, phase, place, url) in const [
      ('192.0.2.7', true, TailnetPhase.connected, 'Tailscale', '100.64.0.7'),
      ('192.0.2.7', true, TailnetPhase.needsLogin, 'LAN', '192.0.2.7'),
      ('2001:db8::1', true, TailnetPhase.off, 'LAN', '[2001:db8::1]'),
      ('192.0.2.7', false, TailnetPhase.off, null, '127.0.0.1'),
      (null, true, TailnetPhase.off, null, '127.0.0.1'),
    ]) {
      await pump(tester, mcp: both, ip: ip, granted: granted, phase: phase);
      final l = currentAppLocalizations;
      await tap(tester, l.mcpConnect);
      final name = switch (place) {
        null => l.tailnetThisDevice,
        'LAN' => l.mcpLan,
        _ => place,
      };
      expect(find.text(name), findsWidgets, reason: url);
      await tap(tester, l.other);
      expect(find.text('http://$url:9191/mcp'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('the token is shown and replaced only when asked', (
    tester,
  ) async {
    await pump(tester);
    final l = currentAppLocalizations;
    expect(find.text('example'), findsNothing);
    await tap(tester, l.token);
    await tap(tester, l.show);
    expect(find.text('example'), findsOneWidget);

    await tap(tester, l.token);
    await tap(tester, l.regenerateToken);
    await tap(tester, l.cancel);
    expect(container.read(mcpSettingProvider).token, 'example');
    await tap(tester, l.token);
    await tap(tester, l.regenerateToken);
    await tester.tap(find.text(l.regenerateToken).last);
    await tester.pumpAndSettle();
    expect(container.read(mcpSettingProvider).token, isEmpty);
  });

  testWidgets('what keeps clients away is told beside its switch', (
    tester,
  ) async {
    const tailnet = Mcp(enable: true, allowTailscale: true, token: 'example');
    final l = currentAppLocalizations;
    for (final (mcp, reason, ip, taken, phase) in [
      (_on, l.portTaken(9191), '192.0.2.7', McpFault.portTaken, null),
      (_on, l.portNotOpened(9191), '192.0.2.7', McpFault.other, null),
      (_onLan, l.mcpNoLanAddress, null, null, null),
      (tailnet, l.mcpTailscaleOff, null, null, TailnetPhase.off),
      (tailnet, l.mcpTailscaleNeedsLogin, null, null, TailnetPhase.needsLogin),
      (
        tailnet,
        l.mcpTailscaleNeedsApproval,
        null,
        null,
        TailnetPhase.needsApproval,
      ),
      (tailnet, l.mcpTailscaleFailed, null, null, TailnetPhase.failed),
    ]) {
      Future<void> show(Mcp mcp) => pump(
        tester,
        mcp: mcp,
        ip: ip,
        fault: taken,
        phase: phase ?? TailnetPhase.connected,
      );
      await show(mcp);
      expect(
        tester.getSemantics(fault(reason)),
        isSemantics(tooltip: reason, isButton: true),
      );
      final button = tester.getRect(fault(reason));
      final (told, inset) = taken == null
          ? (find.byType(Switch).at(phase == null ? 1 : 2), Switch.edgeInset)
          : (find.text('9191'), 0.0);
      final gap = tester.getRect(told).left + inset - button.right;
      final icon = find.descendant(
        of: fault(reason),
        matching: find.byType(GlyphIcon),
      );
      expect(tester.getSize(icon), const Size.square(commonCardIconSize));
      expect(tester.getRect(icon).right, button.right);
      const inkInset =
          listLeadingGlyphInkInset * commonCardIconSize / Glyph.size;
      expect(gap + inkInset, moreOrLessEquals(12));
      expect(button.width, greaterThanOrEqualTo(48));
      expect(tester.getRect(told).left, greaterThan(button.right));

      await tester.tapAt(button.centerLeft + const Offset(1, 0));
      await tester.pumpAndSettle();
      expect(find.text(reason), findsOneWidget);
      await tap(tester, l.confirm);
      expect(container.read(mcpSettingProvider), mcp);

      await show(mcp.copyWith(enable: false));
      expect(fault(reason), findsNothing);
    }
    for (final phase in [TailnetPhase.idle, TailnetPhase.connecting]) {
      await pump(tester, mcp: tailnet, phase: phase);
      expect(fault(RegExp('Tailscale.*,')), findsNothing, reason: phase.name);
    }
  });

  testWidgets('a permission taken back is asked for again only by the user', (
    tester,
  ) async {
    await pump(tester, mcp: _onLan, granted: false);
    final l = currentAppLocalizations;
    await resume(tester);
    expect(events, ['ask']);

    await tester.tap(fault(l.mcpPermissionDenied));
    await tester.pumpAndSettle();
    await tap(tester, l.settings);
    await resume(tester);
    await resume(tester);
    expect(events, ['ask', 'settings', 'ask']);
    expect(container.read(mcpSettingProvider).allowLan, isTrue);
  });
}
