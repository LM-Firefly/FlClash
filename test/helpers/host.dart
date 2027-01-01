import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/host/state_rows.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/models/usage_period.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;
import 'package:sqlite3/sqlite3.dart' show Database, sqlite3;

import '../plugins/code_forge/support.dart' show nativeLibraryPath;

final class _Link extends Opaque {}

typedef _Bytes = Pointer<Uint8>;

/// `plugins/bridge/rust/src/blocking.rs`, which a release build leaves out.
final class _Native {
  final Pointer<_Link> Function(_Bytes, int) open;
  final void Function(Pointer<_Link>, _Bytes, int) send;
  final _Bytes Function(Pointer<_Link>, Pointer<Size>) next;
  final void Function(_Bytes, int) free;
  final void Function(Pointer<_Link>) close;

  _Native(DynamicLibrary library)
    : open = library
          .lookupFunction<
            Pointer<_Link> Function(_Bytes, Size),
            Pointer<_Link> Function(_Bytes, int)
          >('blocking_host_open'),
      send = library
          .lookupFunction<
            Void Function(Pointer<_Link>, _Bytes, Size),
            void Function(Pointer<_Link>, _Bytes, int)
          >('blocking_host_send'),
      next = library
          .lookupFunction<
            _Bytes Function(Pointer<_Link>, Pointer<Size>),
            _Bytes Function(Pointer<_Link>, Pointer<Size>)
          >('blocking_host_next'),
      free = library
          .lookupFunction<
            Void Function(_Bytes, Size),
            void Function(_Bytes, int)
          >('blocking_host_free'),
      close = library
          .lookupFunction<
            Void Function(Pointer<_Link>),
            void Function(Pointer<_Link>)
          >('blocking_host_close');
}

final _native = _Native(DynamicLibrary.open(nativeLibraryPath));

/// The real host, waited for inside [send] and answering in a microtask, so it
/// works while a widget test holds the clock.
final class TestHostChannel implements FrameChannel {
  static const _barrier = 'barrier';

  final _frames = StreamController<Uint8List>.broadcast();
  final List<(String, Object?)> calls = [];
  final FakeRun _run;
  Pointer<_Link> _link;

  TestHostChannel(
    Directory home,
    JsonMap former,
    this._run, {
    required bool hasEngine,
  }) : _link = _withBytes(
         utf8.encode(json.encode([home.path, json.encode(former), hasEngine])),
         _native.open,
       );

  static T _withBytes<T>(List<int> bytes, T Function(_Bytes, int) use) {
    final buffer = malloc<Uint8>(bytes.length);
    try {
      buffer.asTypedList(bytes.length).setAll(0, bytes);
      return use(buffer, bytes.length);
    } finally {
      malloc.free(buffer);
    }
  }

  @override
  Stream<Uint8List> get frames => _frames.stream;

  @override
  void send(List<int> frame) {
    if (_link == nullptr) {
      throw StateError('closed');
    }
    final message = json.decode(utf8.decode(frame)) as Map;
    final id = message['id'];
    if (id != null) {
      final method = message['method'] as String;
      calls.add((method, message['params']));
      if (_run._answers(method)) {
        unawaited(_run._answer(message).then(_deliver));
        return;
      }
      if (method == 'state.watch') {
        _run._watches.add(id);
      }
    }
    _write(frame);
    if (id != null) {
      _readUntil(id);
    }
    // The second is sent once whatever the first overtook has been written.
    for (var round = 0; round < 2; round++) {
      _write(
        utf8.encode(
          json.encode({
            'jsonrpc': '2.0',
            'id': _barrier,
            'method': 'host.hello',
            'params': {
              'protocol': {'min': 1, 'max': 1},
              'client': {'name': 'barrier', 'version': ''},
            },
          }),
        ),
      );
      _readUntil(_barrier);
    }
  }

  void _write(List<int> frame) =>
      _withBytes(frame, (bytes, length) => _native.send(_link, bytes, length));

  void _readUntil(Object id) {
    final length = malloc<Size>();
    try {
      while (true) {
        final bytes = _native.next(_link, length);
        if (bytes == nullptr) {
          throw StateError('The host has ended');
        }
        final frame = Uint8List.fromList(bytes.asTypedList(length.value));
        _native.free(bytes, length.value);
        final message = json.decode(utf8.decode(frame)) as JsonMap;
        final answered = message['id'];
        if (answered != _barrier) {
          final added = _run._addTo(message);
          scheduleMicrotask(
            () => added ? _deliver(message) : _deliverFrame(frame),
          );
        }
        if (answered == id) {
          return;
        }
      }
    } finally {
      malloc.free(length);
    }
  }

  void _deliver(JsonMap message) =>
      _deliverFrame(utf8.encode(json.encode(message)));

  void _deliverFrame(Uint8List frame) {
    if (!_frames.isClosed) {
      _frames.add(frame);
    }
  }

  void stopListening() => unawaited(_frames.close());

  @override
  Future<void> close() async {
    if (_link != nullptr) {
      _native.close(_link);
      _link = nullptr;
    }
    await _frames.close();
  }
}

/// The topic `run` with no Core.
const JsonMap idleRun = {
  'core': 'disconnected',
  'session': 0,
  'stopped_by': null,
  'running': false,
  'pending_run': null,
  'ready': false,
  'stale': false,
  'started_at': null,
  'suspended': false,
  'network': null,
  'resumed': false,
  'can_resume': false,
  'requests': 'direct',
  'system_proxy': null,
  'applying': false,
  'applied': {'state': 'nothing'},
  'applies': 0,
  'config_edits': 0,
  'ignored_inbounds': 0,
  'skipped_rules': <Object?>[],
  'warnings': <Object?>[],
  'unloaded_rule_sets': <Object?>[],
  'faults': <Object?>[],
  'tun': {'state': 'off'},
  'proxy': {'state': 'off'},
  'proxy_is_ours': false,
  'tailnet_applied': false,
  'unapplied': false,
};

/// The topic `web_dav` before an account was listed.
const JsonMap idleWebDav = {
  'files': null,
  'is_listing': false,
  'fault': null,
  'upload': null,
  'restore': null,
  'is_uploaded': false,
};

/// What `records.watch` opens with before there is anything.
const JsonMap noRecords = {
  'open': <Object?>[],
  'closed': <Object?>[],
  'queries': <Object?>[],
  'lines': <Object?>[],
  'connectionCount': 0,
  'queryCount': 0,
};

/// Stands in for the part of the host that runs a Core, which has none in a
/// test: shows what the test says in `run` and `notices`, and answers `run.*`,
/// `resources.*`, `probe.*` and `tailnet.*`, by default with null, and what else
/// is in [answers].
final class FakeRun {
  final Map<String, FutureOr<Object?> Function(JsonMap params)> answers = {};
  final Set<Object> _watches = {};
  final Map<int, int> _subs = {};
  void Function(JsonMap message)? _deliver;
  JsonMap _status = idleRun;
  final List<JsonMap> _notices = [];
  JsonMap? _password;

  /// What a host may make of the settings. The topic itself is null.
  static final JsonMap vpnOptions = const VpnOptions(
    enable: true,
    accessControlProps: AccessControlProps(),
    allowBypass: true,
    systemProxy: true,
    bypassDomain: [],
    tunnel: TunnelNetwork(
      addresses: ['198.18.0.1/30'],
      dns: ['198.18.0.2'],
      routes: ['0.0.0.0/0'],
      mtu: defaultTunMtu,
      hijackedDns: ['198.18.0.2'],
      congestionController: defaultCongestionController,
    ),
  ).toJson();

  static const JsonMap _idleUpdate = {
    'state': 'idle',
    'installable': true,
    'failure': null,
  };

  static const _delaySub = 1 << 40;
  static const _requestSub = _delaySub + 1;
  static const _recordingSub = _delaySub + 2;
  static const _recordSub = _delaySub + 3;

  /// Each that was asked for, which goes on until it is ended.
  final List<FakeDelayTest> delayTests = [];

  /// Ends each at once with what this answers.
  int? Function(FakeDelayTest test)? delayOf;

  bool _answers(String method) =>
      answers.containsKey(method) ||
      method.startsWith('run.') ||
      method.startsWith('resources.') ||
      method.startsWith('delays.') ||
      method.startsWith('hotkeys.') ||
      method.startsWith('records.') ||
      method.startsWith('autostart.') ||
      method.startsWith('probe.') ||
      method.startsWith('ui.') ||
      method.startsWith('tailnet.');

  /// Has a URL read as what [bodyOf] gives for it, and with null as missing.
  void serve(FutureOr<String?> Function(Uri url) bodyOf) {
    answers['resources.read'] = (params) async {
      final body = await bodyOf(Uri.parse(params['url']! as String));
      if (body == null) {
        throw refusedWith(404);
      }
      final home = Directory.systemTemp.createTempSync('read');
      addTearDown(() => home.deleteSync(recursive: true));
      final file = File(join(home.path, 'read'))..writeAsStringSync(body);
      return file.path;
    };
  }

  /// Changes the fields of `run` that are in [changes].
  void show(JsonMap changes) {
    final unknown = changes.keys.toSet().difference(_status.keys.toSet());
    expect(unknown, isEmpty, reason: 'not in the topic `run`');
    _status = {..._status, ...changes};
    _publish({'run': _status});
  }

  void notice(String kind, Object? detail) {
    _notices.add({'id': _notices.length + 1, 'kind': kind, 'detail': detail});
    _publish({'notices': _notices});
  }

  /// Stores a rule set it is asked for as given, without a download.
  void keepRuleSets() {
    Future<void> place(int id, Object? file, {String url = ''}) async {
      if (file == null) return;
      final given = File(join(await appPath.homeDirPath, '$file'));
      final path = await ClashProvider(id: id, label: '', url: url).path;
      await File(path).parent.create(recursive: true);
      await given.copy(path);
    }

    answers['resources.add'] = (params) async {
      final row = params['row']! as JsonMap;
      await host.client.tell('rule_sets.create', {'row': row});
      await place(row['id']! as int, params['file'], url: '${row['url']}');
      return null;
    };
    answers['resources.rewrite_rule_set'] = (params) async {
      final (id, name) = (params['id']! as int, params['name']);
      await place(id, params['file']);
      if (name != null) {
        await host.client.tell('rule_sets.update', {
          'id': id,
          'set': {'label': name},
        });
      }
      return null;
    };
  }

  void showUpdating(Set<String> keys) => _publish({
    'updating': [...keys],
  });

  void showUpdateFailures(Map<String, String> reasons) => _publish({
    'update_failures': [
      for (final MapEntry(:key, :value) in reasons.entries)
        {
          'item': key,
          'message': value,
          'data': {'kind': 'internal'},
        },
    ],
  });

  void showWebDav(JsonMap changes) => _publish({
    'web_dav': {...idleWebDav, ...changes},
  });

  void showVpnOptions(JsonMap options) => _publish({'vpn_options': options});

  void showOnDemand(JsonMap? judged) => _publish({'on_demand': judged});

  /// Null takes it back.
  void askPassword(PasswordRequest? request) {
    _password = request == null
        ? null
        : {'number': request.number, 'client': request.client};
    _publish({'password': _password});
  }

  Future<void> _testDelays(JsonMap params) async {
    final queued = params['queued']! as bool;
    final tests = <Future<void>>[];
    for (final batch in params['batches']! as List) {
      final {'url': url as String, 'proxies': names as List} = batch as JsonMap;
      showDelayTests({'state': 'queued', 'url': url, 'proxies': names});
      for (final name in names) {
        tests.add(_testDelay(FakeDelayTest(url, name as String, queued)));
      }
    }
    await Future.wait(tests);
    if (queued) {
      showDelayTests({'state': 'settled'});
    }
  }

  Future<void> _testDelay(FakeDelayTest test) async {
    final FakeDelayTest(:url, :name) = test;
    delayTests.add(test);
    showDelayTests({'state': 'running', 'url': url, 'proxy': name});
    final delay = switch (delayOf) {
      final delayOf? => delayOf(test),
      null => await test._delay.future,
    };
    showDelayTests({
      'state': 'done',
      'url': url,
      'proxy': name,
      'delay': delay,
    });
  }

  void showDelayTests(JsonMap change) => _send(_delaySub, change);

  void askWindow(String what) => _send(_requestSub, {'do': what});

  /// The topic `app_update`, with [changes] to one that does nothing.
  void showUpdate(JsonMap changes) => _publish({
    'app_update': {..._idleUpdate, ...changes},
  });

  void showAutostart(bool isOn) => _publish({'autostart': isOn});

  void showNetwork(JsonMap report) => _publish({'network': report});

  void refuseHotKeys(Map<HotAction, String> reasons) => _publish({
    'hotkeys': {
      for (final MapEntry(:key, :value) in reasons.entries) key.name: value,
    },
  });

  void _send(int sub, JsonMap event) => _deliver?.call({
    'jsonrpc': '2.0',
    'method': r'$/event',
    'params': {
      'sub': sub,
      'data': [event],
    },
  });

  void _publish(JsonMap topics) {
    for (final MapEntry(key: sub, value: rev) in _subs.entries) {
      _deliver?.call({
        'jsonrpc': '2.0',
        'method': r'$/event',
        'params': {
          'sub': sub,
          'data': [
            {'rev': rev, 'topics': topics},
          ],
        },
      });
    }
  }

  void _open(void Function(JsonMap message) deliver) {
    _watches.clear();
    _subs.clear();
    _deliver = (message) => scheduleMicrotask(() => deliver(message));
  }

  /// False when [message] is left as it was.
  bool _addTo(JsonMap message) {
    switch (message) {
      case {'id': final Object id, 'result': final JsonMap opened}
          when _watches.remove(id):
        final snapshot = opened['snapshot']! as JsonMap;
        _subs[opened['sub']! as int] = snapshot['rev']! as int;
        (snapshot['topics']! as JsonMap).addAll({
          'run': _status,
          'notices': _notices,
          'password': _password,
          'network': null,
          'on_demand': null,
          'vpn_options': null,
          'autostart': null,
          'mcp_fault': null,
          'hotkeys': const <String, Object?>{},
          'app_update': _idleUpdate,
          'probes': const {
            'services': <String, Object?>{},
            'outbounds': <String, Object?>{},
            'qualities': <String, Object?>{},
          },
        });
        (snapshot['topics']! as JsonMap).putIfAbsent(
          'web_dav',
          () => idleWebDav,
        );
        return true;
      case {
        'method': r'$/event',
        'params': {'sub': final int sub, 'data': final List<Object?> data},
      }:
        _subs[sub] = (data.last! as JsonMap)['rev']! as int;
    }
    return false;
  }

  Future<JsonMap> _answer(Map<Object?, Object?> message) async {
    final reply = {'jsonrpc': '2.0', 'id': message['id']};
    final params = message['params'] as JsonMap? ?? const {};
    final opened = switch (message['method']) {
      'delays.watch' => {'sub': _delaySub, 'snapshot': const <Object?>[]},
      'ui.watch' => {'sub': _requestSub},
      'records.watch' => {'sub': _recordSub, 'snapshot': noRecords},
      'hotkeys.recording' => {'sub': _recordingSub},
      _ => null,
    };
    if (opened != null) {
      return {...reply, 'result': opened};
    }
    try {
      if (message['method'] == 'delays.test') {
        await _testDelays(params);
      }
      final updatesAll = message['method'] == 'resources.update_profiles';
      if (updatesAll) {
        _publish({
          'updating': ['profiles'],
        });
      }
      final Object? result;
      try {
        result = await answers[message['method']]?.call(params);
      } finally {
        if (updatesAll) {
          _publish({'updating': const <Object?>[]});
        }
      }
      final rev = _subs.values.fold(0, max);
      return {
        ...reply,
        'result': {'rev': rev, 'result': result},
      };
    } on CoreMethodException catch (error) {
      return {
        ...reply,
        'error': {
          'code': -32000,
          'message': error.message,
          'data': error.details ?? {'kind': error.code},
        },
      };
    }
  }
}

/// A download the server refused, as the host tells it.
CoreMethodException refusedWith(int status) => CoreMethodException(
  code: 'request_bad_response',
  message: '$status Refused',
  details: {
    'kind': 'rejected',
    'reason': 'request_bad_response',
    'status': status,
  },
);

final class FakeDelayTest {
  final String url;
  final String name;
  final bool queued;
  final _delay = Completer<int?>();

  FakeDelayTest(this.url, this.name, this.queued);

  void end(int? delay) => _delay.complete(delay);
}

/// Opens the real host on an empty database in [appPath]'s directory for the
/// current test.
Future<TestState> useTestHost([JsonMap stored = const {}]) =>
    _useTestHost(stored);

/// One that also has the commands a backup is made and restored with.
Future<TestState> useBackupHost([JsonMap stored = const {}]) =>
    _useTestHost(stored, hasEngine: true);

Future<TestState> _useTestHost(JsonMap stored, {bool hasEngine = false}) async {
  final home = Directory(await appPath.homeDirPath)
    ..createSync(recursive: true);
  final state = TestState._(home, stored, hasEngine: hasEngine);
  await state.open();
  addTearDown(() async {
    await state.erase();
    host = null;
  });
  return state;
}

late TestState widgetStore;

/// [testWidgets] with the host opened under the fake clock, which never wakes
/// what waits for a future from `setUp`.
void hostWidgets(String description, WidgetTesterCallback body) =>
    testWidgets(description, (tester) async {
      final home = Directory.systemTemp.createTempSync('host_widgets');
      addTearDown(() => home.deleteSync(recursive: true));
      widgetStore = TestState._(home, const {});
      addTearDown(() => widgetStore.end());
      await widgetStore.open();
      await body(tester);
    });

final class UsageSample {
  const UsageSample({
    required this.slot,
    required this.app,
    required this.domain,
    required this.host,
    required this.node,
    required this.direct,
    required this.up,
    required this.down,
  });

  final DateTime slot;
  final String app;
  final String domain;
  final String host;
  final String node;
  final bool direct;
  final int up;
  final int down;
}

/// Puts rows in as they are, where a command would place or change them.
final class TestState {
  final Directory home;
  final JsonMap _former;
  final run = FakeRun();
  late TestHostChannel channel;
  Database? _raw;
  Database? _usage;
  int _usageWrites = 0;

  final bool hasEngine;

  TestState._(this.home, this._former, {this.hasEngine = false});

  /// Not opened yet, for a start that fails.
  TestState.on(this.home, [this._former = const {}]) : hasEngine = false;

  File get _file => File(join(home.path, 'database.sqlite'));

  Future<void> open() async {
    channel = TestHostChannel(home, _former, run, hasEngine: hasEngine);
    run._open(channel._deliver);
    host = AppHost(channel, version: 'test');
    await host.open();
    // Past what the start has the host do after it, as [sql] asks.
    await host.client.tell('settings.flush').onError((_, _) {});
  }

  File get _settings => File(join(home.path, 'shared_preferences.json'));

  /// No settings can be saved while it is.
  set isFull(bool isFull) {
    final inTheWay = Directory('${_settings.path}.tmp');
    isFull ? inTheWay.createSync() : inTheWay.deleteSync();
  }

  JsonMap get stored => {
    if (_settings.existsSync())
      for (final MapEntry(:key, :value)
          in (json.decode(_settings.readAsStringSync()) as JsonMap).entries)
        key.replaceFirst('flutter.', ''): value,
  };

  JsonMap get storedConfig =>
      json.decode(stored['config']! as String) as JsonMap;

  /// As another client, which has only what the host tells it.
  Future<void> reopen() async {
    await host.close();
    await open();
  }

  /// A host lives as long as the process, and one per directory, until erased.
  Future<void> erase() async {
    _raw?.close();
    _raw = null;
    _usage?.close();
    _usage = null;
    try {
      await host.erase();
    } on CoreMethodException {
      // The test has erased it.
    }
    await host.close();
  }

  /// [erase] from outside the clock the host was opened under.
  void end() {
    channel.stopListening();
    channel.send(
      utf8.encode(
        json.encode({'jsonrpc': '2.0', 'id': 'end', 'method': 'state.erase'}),
      ),
    );
    unawaited(channel.close());
    host = null;
  }

  List<(String, Object?)> get calls => channel.calls;

  /// What each call of [method] was given.
  List<Object?> given(String method) => [
    for (final (called, params) in calls)
      if (called == method) params,
  ];

  /// Past the host, for what it would refuse. It must be at rest meanwhile.
  /// Two SQLites in one process do not see each other's locks, so closing this
  /// one would take the log away from under the host.
  void sql(String statement, [List<Object?> params = const []]) =>
      (_raw ??= sqlite3.open(_file.path)).execute(statement, params);

  /// Past the host as in [sql], which stores only what a Core counted.
  Future<void> putUsage(Iterable<UsageSample> samples) async {
    await host.client.usageRecorded();
    final raw = _usage ??= sqlite3.open(join(home.path, 'usage.sqlite'));
    void add(String table, List<Object?> key, UsageSample sample) =>
        raw.execute(
          'INSERT INTO $table VALUES (${'?, ' * key.length}?, ?) '
          'ON CONFLICT DO UPDATE '
          'SET up = up + excluded.up, down = down + excluded.down',
          [...key, sample.up, sample.down],
        );
    for (final sample in samples) {
      final slot = sample.slot.toLocal();
      final day = usageDay(slot);
      final direct = sample.direct ? 1 : 0;
      add('usage_hours', [day, slot.hour, direct], sample);
      add('usage_records', [
        day,
        sample.app,
        sample.domain,
        sample.host,
        sample.direct ? 'DIRECT' : sample.node,
        direct,
      ], sample);
    }
    final writes = ++_usageWrites;
    final shown = host.cache.of(usageTopic);
    final told = Completer<void>();
    void check() {
      if (shown.value == writes) told.complete();
    }

    shown.addListener(check);
    run._publish({'usage': writes});
    await told.future;
    shown.removeListener(check);
  }

  Future<void> _merge(String table, Iterable<JsonMap> rows) {
    final (:method, :params, decode: _) = HostApi.stateRestore(
      from: 'temp/none',
      source: RestoreSourceRows(value: {table: rows.toList()}),
    );
    return host.client.tell(method, params);
  }

  Future<void> putProfiles(Iterable<Profile> profiles) =>
      _merge('profiles', profiles.map(profileRow));

  Future<void> putScripts(Iterable<Script> scripts) =>
      _merge('scripts', scripts.map(scriptRow));

  Future<void> putRuleSets(Iterable<ClashProvider> sets) => _merge(
    'clash_providers',
    sets.map((set) => {...ruleSetRow(set), 'kind': 'rule'}),
  );

  Future<void> putIconSets(Iterable<IconSet> sets) =>
      _merge('icon_sets', sets.map(iconSetRow));

  Future<void> putModules(Iterable<MitmModule> modules) => _merge(
    'mitm_modules',
    modules.map(
      (module) => {
        ...mitmModuleRow(module),
        ...mitmModuleConsent(module),
        'order': module.order,
      },
    ),
  );

  Future<void> _append(
    String table,
    Iterable<int> listed,
    Iterable<JsonMap> rows, [
    int? profileId,
  ]) => host.client.tell('$table.insert', {
    'profile': ?profileId,
    'runs': [
      {'after': listed.lastOrNull, 'rows': rows.toList()},
    ],
  });

  Future<void> putRules(Iterable<Rule> rules, {int? profileId}) async {
    final listed = await (profileId == null
        ? host.client.globalRules()
        : host.client.profileRules(profileId));
    await _append(
      'rules',
      listed.map((rule) => rule.id),
      rules.map(ruleRow),
      profileId,
    );
  }

  Future<void> putGroups(int profileId, Iterable<ProxyGroup> groups) async {
    final listed = await host.client.proxyGroups(profileId);
    await _append(
      'groups',
      listed.map((group) => group.id),
      groups.map(proxyGroupRow),
      profileId,
    );
  }

  Future<void> putProxies(Iterable<CustomProxy> proxies) async {
    final listed = await host.client.customProxies();
    await _append(
      'proxies',
      listed.map((proxy) => proxy.id),
      proxies.map(customProxyRow),
    );
  }

  Future<void> putDialer(int profileId, int proxyId, String target) =>
      host.client.tell('dialers.set', {
        'profile': profileId,
        'proxy': proxyId,
        'target': target,
      });

  List<Profile> get profiles => host.cache.of(profilesTopic).value!;
}
