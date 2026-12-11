import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/core/api/channels/ffi_channel.dart';
import 'package:fl_clash/core/api/channels/method_channel_channel.dart';
import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _options = VpnOptions(
  enable: false,
  port: 7890,
  ipv6: false,
  dnsHijacking: false,
  accessControlProps: AccessControlProps(),
  allowBypass: false,
  systemProxy: false,
  bypassDomain: [],
);

class _RecordingStopListener with ServiceListener {
  var stops = 0;
  final revisions = <int>[];
  final failures = <ServiceStartFailure?>[];

  @override
  void onServiceStopped(int revision, [ServiceStartFailure? failure]) {
    stops++;
    revisions.add(revision);
    failures.add(failure);
  }
}

class _UsageListener with ServiceListener {
  var kept = 0;

  @override
  void onUsageKept() => kept++;
}

class _ThrowingListener with ServiceListener {
  var called = false;

  @override
  void onServiceStopped(int revision, [ServiceStartFailure? failure]) {
    called = true;
    throw StateError('listener boom');
  }
}

class _MutatingListener with ServiceListener {
  final ServiceListener target;

  _MutatingListener(this.target);

  @override
  void onServiceStopped(int revision, [ServiceStartFailure? failure]) {
    Service().removeListener(target);
  }
}

class _ReportedLibrary implements ConcordLibrary {
  @override
  bool initialize() => true;

  @override
  int open(SendPort port) => 1;

  @override
  bool send(int session, Uint8List frame) => true;

  @override
  void close(int session) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channelName = '$packageName/service';
  const channel = MethodChannel(channelName);
  const coreChannel = MethodChannel('$packageName/core');
  const codec = StandardMethodCodec();

  late List<MethodCall> calls;

  void mockChannel(
    Future<Object?>? Function(MethodCall call) handler, {
    MethodChannel target = channel,
  }) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(target, (call) async {
          calls.add(call);
          return handler(call);
        });
  }

  void mockCoreChannel(Future<Object?>? Function(MethodCall call) handler) =>
      mockChannel(handler, target: coreChannel);

  Future<void> emitFromPlatform(Uint8List frame) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channelName,
          codec.encodeMethodCall(MethodCall('event', frame)),
          null,
        );
  }

  setUpAll(() {
    Service.framesFactory = (core, {onSession}) =>
        MethodChannelFrameChannel(core);
  });

  setUp(() {
    calls = <MethodCall>[];
  });

  tearDown(() {
    for (final target in [channel, coreChannel]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(target, null);
    }
  });

  test('is a singleton so the platform handler is installed once', () {
    expect(Service(), same(Service()));
  });

  group('lifecycle commands', () {
    test(
      'a run answers with the options the service actually runs on',
      () async {
        final actual = _options.copyWith(port: 7891);
        final startedAt = DateTime(2026, 1, 1, 10);
        mockChannel(
          (call) async => call.method == 'start'
              ? json.encode({
                  'options': actual,
                  'startedAt': startedAt.millisecondsSinceEpoch,
                })
              : null,
        );

        expect(await Service().send(const StartService(_options)), (
          options: actual,
          startedAt: startedAt,
        ));
        expect(await Service().send(const StopService()), isNull);
        expect(calls.map((call) => call.method), ['start', 'stop']);
      },
    );

    test('a run command carries the options it establishes', () async {
      mockChannel((_) async => null);

      await Service().send(const RestartService(_options));
      await Service().send(const StopService());

      final run = calls.first.arguments as Map;
      expect(
        VpnOptions.fromJson(json.decode(run['options'] as String)),
        _options,
      );
      expect((calls.last.arguments as Map).containsKey('options'), isFalse);
    });

    test('an absent run result means the run did not start', () async {
      mockChannel((_) async => null);

      expect(await Service().send(const StartService(_options)), isNull);
    });

    test('an absent shutdown result is treated as success', () async {
      mockChannel((_) async => null);

      expect(
        await Service().shutdown(),
        isTrue,
        reason:
            'shutdown defaults the opposite way from start/stop: a service '
            'that cannot answer is already gone',
      );
    });

    test('init and syncState fall back to an empty payload', () async {
      mockChannel((_) async => null);

      expect(await Service().init(), isEmpty);
      expect(
        await Service().syncState(
          const SharedState(
            setupParams: SetupParams(
              selectedMap: {},
              options: CoreOptions(testUrl: ''),
            ),
            stopTip: 'stopTip',
            startTip: 'startTip',
            currentProfileName: 'profile',
            stopText: 'stop',
            onlyStatisticsProxy: false,
          ),
        ),
        isEmpty,
      );
    });

    List<(String, Object?)> sent() => [
      for (final call in calls) (call.method, call.arguments),
    ];

    test('a recording switch is sent only once the one before is '
        'answered', () async {
      final opened = Completer<void>();
      mockChannel((call) async {
        if (call.arguments == true) {
          await opened.future;
        }
        return null;
      });

      final on = Service().setUsageRecording(true);
      final off = Service().setUsageRecording(false);
      await pumpEventQueue();

      expect(sent(), [('setUsageRecording', true)]);

      opened.complete();
      await on;
      await off;
      expect(sent(), [
        ('setUsageRecording', true),
        ('setUsageRecording', false),
      ]);
    });

    test('a switch the service could not carry out still lets the next '
        'one through', () async {
      mockChannel((call) async {
        if (call.arguments == true) {
          throw PlatformException(code: 'USAGE_SPOOL');
        }
        return null;
      });

      final on = Service().setUsageRecording(true);
      final off = Service().setUsageRecording(false);

      await expectLater(on, throwsA(isA<PlatformException>()));
      await off;
      expect(sent(), [
        ('setUsageRecording', true),
        ('setUsageRecording', false),
      ]);
    });

    test('the kept usage is listed, read and dropped by name', () async {
      mockChannel((call) async {
        return switch (call.method) {
          'listUsage' => ['1.json'],
          'readUsage' => '{"id":1}',
          _ => null,
        };
      });

      final files = await Service().listUsage();
      final batch = await Service().readUsage(files.single);
      await Service().dropUsage(files.single);
      await Service().clearUsage();

      expect(batch, '{"id":1}');
      expect(calls.map((call) => call.method), [
        'listUsage',
        'readUsage',
        'dropUsage',
        'clearUsage',
      ]);
      expect(calls[1].arguments, '1.json');
      expect(calls[2].arguments, '1.json');
    });

    test('a service with nothing kept lists nothing', () async {
      mockChannel((_) async => null);

      expect(await Service().listUsage(), isEmpty);
    });

    test('syncState sends the encoded shared state', () async {
      mockChannel((_) async => 'ok');
      const state = SharedState(
        setupParams: SetupParams(
          selectedMap: {},
          options: CoreOptions(testUrl: ''),
        ),
        stopTip: 'stopTip',
        startTip: 'startTip',
        currentProfileName: 'profile',
        stopText: 'stop',
        onlyStatisticsProxy: true,
      );

      expect(await Service().syncState(state), 'ok');

      final sent = json.decode(calls.single.arguments as String);
      expect(sent['currentProfileName'], 'profile');
      expect(sent['onlyStatisticsProxy'], isTrue);
    });
  });

  group('stop reports', () {
    late _RecordingStopListener listener;

    Future<void> reportStopped(Object? revision, {String? failure}) async {
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channelName,
            codec.encodeMethodCall(
              MethodCall('stopped', {'revision': revision, 'failure': failure}),
            ),
            null,
          );
    }

    int lastRevision() => (calls.last.arguments as Map)['revision'] as int;

    setUp(() {
      mockChannel((_) async => null);
      listener = _RecordingStopListener();
      Service().addListener(listener);
    });

    tearDown(() => Service().removeListener(listener));

    test('every command carries a revision newer than the last', () async {
      await Service().send(const StartService(_options));
      final first = lastRevision();
      await Service().send(const StopService());

      expect(lastRevision(), greaterThan(first));
    });

    test(
      'a report for the newest command reaches the listeners with its number',
      () async {
        await Service().send(const StartService(_options));

        await reportStopped(lastRevision());

        expect(listener.revisions, [lastRevision()]);
      },
    );

    test('a start the service gave up names why', () async {
      await Service().send(const StartService(_options));

      await reportStopped(lastRevision(), failure: 'vpn_permission');

      expect(listener.failures, [ServiceStartFailure.vpnPermission]);
    });

    test(
      'a restart carries a newer revision and its report is heard',
      () async {
        await Service().send(const StartService(_options));
        final first = lastRevision();
        await Service().send(const RestartService(_options));

        expect(calls.last.method, 'restart');
        expect(lastRevision(), greaterThan(first));

        await reportStopped(lastRevision());

        expect(listener.stops, 1);
      },
    );

    test(
      'a report older than the newest command is passed on with its number',
      () async {
        await Service().send(const StartService(_options));
        final stale = lastRevision();
        await Service().send(const StopService());

        await reportStopped(stale);

        expect(listener.revisions, [stale]);
      },
    );

    test('a report without a number is dropped', () async {
      await Service().send(const StartService(_options));

      await reportStopped(null);

      expect(listener.stops, 0);
    });

    test('a throwing listener does not starve the next one', () async {
      final throwing = _ThrowingListener();
      Service().removeListener(listener);
      Service().addListener(throwing);
      Service().addListener(listener);
      addTearDown(() => Service().removeListener(throwing));
      await Service().send(const StartService(_options));

      await reportStopped(lastRevision());

      expect(listener.stops, 1);
    });
  });

  group('getRunTime', () {
    test('maps a millisecond stamp to a DateTime', () async {
      final stamp = DateTime.utc(2026, 8, 16).millisecondsSinceEpoch;
      mockChannel((_) async => stamp);

      expect(
        await Service().getRunTime(),
        DateTime.fromMillisecondsSinceEpoch(stamp),
      );
    });

    test('treats zero and a missing stamp as not running', () async {
      mockChannel((_) async => 0);
      expect(await Service().getRunTime(), isNull);

      mockChannel((_) async => null);
      expect(await Service().getRunTime(), isNull);
    });
  });

  group('frames', () {
    test('an event call hands its bytes to the frame channel', () async {
      final received = <Uint8List>[];
      final subscription = Service().frames.frames.listen(received.add);
      addTearDown(subscription.cancel);

      await emitFromPlatform(Uint8List.fromList([1, 2, 3]));
      await emitFromPlatform(Uint8List.fromList([4]));
      await pumpEventQueue();

      expect(received, [
        [1, 2, 3],
        [4],
      ]);
    });

    test('a frame sent to the Core reaches the core channel as send', () async {
      mockCoreChannel((_) async => null);

      Service().frames.send(Uint8List.fromList([9, 8, 7]));
      await pumpEventQueue();

      expect(calls.single.method, 'send');
      expect(calls.single.arguments, Uint8List.fromList([9, 8, 7]));
    });

    test('a frame given as a plain list is sent as bytes', () async {
      mockCoreChannel((_) async => null);

      Service().frames.send([5, 6]);
      await pumpEventQueue();

      expect(calls.single.arguments, isA<Uint8List>());
      expect(calls.single.arguments, [5, 6]);
    });

    test('a failed send ends the connection', () async {
      mockCoreChannel((_) async => throw PlatformException(code: 'gone'));
      final frames = Service().frames..connect();
      addTearDown(frames.disconnect);
      final events = <ChannelEvent>[];
      final subscription = frames.events.listen(events.add);
      addTearDown(subscription.cancel);

      frames.send([1]);
      await pumpEventQueue();

      expect(events.single, isA<ChannelDisconnected>());
      expect(frames.generation, isNull);
    });
  });

  group('ffi frames', () {
    late _ReportedLibrary library;

    setUp(() {
      library = _ReportedLibrary();
      Service.resetInstance();
      Service.framesFactory = (core, {onSession}) =>
          FfiFrameChannel(library: () => library, onSession: onSession);
    });

    tearDown(() async {
      await Service().frames.close();
      Service.resetInstance();
      Service.framesFactory = (core, {onSession}) =>
          MethodChannelFrameChannel(core);
    });

    test('init tells the platform the frames do not use its channel', () async {
      mockChannel((_) async => '');

      await Service().init();

      expect(calls.single.method, 'init');
      expect(calls.single.arguments, 'ffi');
    });

    test('the platform learns the session that opens and ends', () async {
      mockChannel((_) async => null);
      final frames = Service().frames;

      frames.connect();
      frames.disconnect();
      await pumpEventQueue();

      expect(calls.map((call) => call.method), ['session', 'session']);
      expect(calls.map((call) => call.arguments), [1, 0]);
    });

    test('a platform without the report does not break the session', () async {
      mockChannel((_) async => throw MissingPluginException());
      final frames = Service().frames..connect();
      await pumpEventQueue();

      expect(frames.generation, isNotNull);
    });
  });

  test('a batch the platform says it kept reaches the listeners', () async {
    final listener = _UsageListener();
    Service().addListener(listener);
    addTearDown(() => Service().removeListener(listener));

    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channelName,
          codec.encodeMethodCall(const MethodCall('usageKept')),
          null,
        );

    expect(listener.kept, 1);
  });

  group('listeners', () {
    test('a stop report reaches every listener', () async {
      mockChannel((_) async => null);
      final first = _RecordingStopListener();
      final second = _RecordingStopListener();
      Service().addListener(first);
      Service().addListener(second);
      addTearDown(() {
        Service().removeListener(first);
        Service().removeListener(second);
      });
      await Service().send(const StartService(_options));

      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channelName,
            codec.encodeMethodCall(
              MethodCall('stopped', {
                'revision': (calls.last.arguments as Map)['revision'],
              }),
            ),
            null,
          );

      expect([first.stops, second.stops], [1, 1]);
    });

    test('mutating listeners during dispatch does not throw', () async {
      mockChannel((_) async => null);
      final second = _RecordingStopListener();
      final mutating = _MutatingListener(second);
      Service().addListener(mutating);
      Service().addListener(second);
      addTearDown(() {
        Service().removeListener(mutating);
        Service().removeListener(second);
      });
      await Service().send(const StartService(_options));

      await expectLater(
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channelName,
              codec.encodeMethodCall(
                MethodCall('stopped', {
                  'revision': (calls.last.arguments as Map)['revision'],
                }),
              ),
              null,
            ),
        completes,
      );
    });

    test('a removed listener stops receiving reports', () async {
      mockChannel((_) async => null);
      final listener = _RecordingStopListener();
      Service().addListener(listener);
      expect(Service().hasListeners, isTrue);
      Service().removeListener(listener);
      expect(Service().hasListeners, isFalse);
      await Service().send(const StartService(_options));

      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channelName,
            codec.encodeMethodCall(
              MethodCall('stopped', {
                'revision': (calls.last.arguments as Map)['revision'],
              }),
            ),
            null,
          );

      expect(listener.stops, 0);
    });
  });

  group('platform handler', () {
    test('an unknown platform method is reported as unimplemented', () async {
      final unknown = await TestDefaultBinaryMessengerBinding
          .instance
          .defaultBinaryMessenger
          .handlePlatformMessage(
            channelName,
            codec.encodeMethodCall(const MethodCall('nope')),
            null,
          );
      final known = await TestDefaultBinaryMessengerBinding
          .instance
          .defaultBinaryMessenger
          .handlePlatformMessage(
            channelName,
            codec.encodeMethodCall(MethodCall('event', Uint8List(0))),
            null,
          );

      expect(
        unknown,
        isNull,
        reason:
            'the handler throws MissingPluginException, which a method channel '
            'answers with a null reply rather than an error envelope',
      );
      expect(known, isNotNull);
    });
  });
}
