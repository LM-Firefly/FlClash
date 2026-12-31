import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/host/host_client.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/host/state_rows.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import '../core/api/fake_channel.dart';
import '../database/state_commands.dart' show seededDatabase;
import '../drift/database.dart';

List<JsonMap> _sample(String name) =>
    (json.decode(File('services/host/tests/$name.json').readAsStringSync())
            as List)
        .cast();

void main() {
  late Database database;

  setUp(() async {
    final raw = sqlite3.openInMemory();
    database = await seededDatabase(raw);
    addTearDown(() async {
      await database.close();
      raw.close();
    });
  });

  test('each query reads what the database gives now', () async {
    final unasked = _sample('queries');
    final channel = FakeFrameChannel();
    final client = HostClient(channel, clientVersion: '1.0.0');
    addTearDown(client.close);
    channel.sentListener = (message) {
      final {'id': id, 'method': method} = message;
      if (method == 'host.hello') {
        final hello = File('services/host/tests/wire/hello.json');
        return channel.answer(id, json.decode(hello.readAsStringSync()));
      }
      final asked = json.encode([method, message['params']]);
      final index = unasked.indexWhere(
        (query) => json.encode([query['method'], query['params']]) == asked,
      );
      if (index < 0) {
        return channel.fail(id, {'code': -32601, 'message': asked});
      }
      channel.answer(id, unasked.removeAt(index)['answer']);
    };

    final rules = database.rulesDao;
    final groups = database.proxyGroupsDao;
    final dialers = database.proxyDialersDao;

    expect(await client.scripts(), await database.scriptsDao.query().get());
    expect(
      await client.ruleSets(),
      await database.clashProvidersDao.query().get(),
    );
    expect(
      await client.mitmModules(),
      await database.mitmModulesDao.query().get(),
    );
    expect(await client.iconSets(), await database.iconSetsDao.query().get());
    expect(
      await client.customProxies(),
      await database.customProxiesDao.query().get(),
    );
    expect(await client.proxyGroups(2), await groups.query(2).get());
    expect(
      await client.proxyGroupsCount(2),
      await groups.profileGroupsCount(2).getSingle(),
    );
    for (final except in [3, null]) {
      expect(
        await client.proxyGroupNames(except: except),
        (await groups.names(except: except).get()).toSet(),
      );
    }
    expect(
      await client.proxyProviderUsers('Local'),
      await groups.profileIdsUsing('Local'),
    );
    expect(await client.globalRules(), await rules.queryGlobalRules().get());
    expect(
      await client.profileRules(3),
      await rules.queryProfileRules(3).get(),
    );
    expect(await client.addedRules(2), await rules.queryAddedRules(2).get());
    expect(
      await client.disabledRuleIds(2),
      await rules.queryDisabledRuleIds(2).get(),
    );
    for (final name in ['ads', 'lan']) {
      expect(
        await client.ruleSetUsers(name),
        await rules.profileIdsUsingRuleProvider(name),
      );
    }
    expect(await client.proxyUsers({'HK'}), [2, 3]);
    final names = await client.overrideNames(const ProfileOverrides());
    expect([...names.ruleSets, ...names.dns, names.ntp], [null]);
    expect(await client.dialers(2), {
      for (final dialer in await dialers.query(2).get())
        dialer.proxyId: dialer.target,
    });
    for (final text in ['example', 'nothing']) {
      expect(await client.usedIcons(text), [
        for (final record in await database.iconRecordsDao.query(text))
          record.url,
      ]);
    }
    expect(unasked, isEmpty);
  });

  test('a profile is read as the database reads it', () async {
    final before =
        json.decode(File('services/host/tests/seed.json').readAsStringSync())
            as JsonMap;
    final profiles = await database.profilesDao.query().get();
    expect(rowsOf(before['profiles'], profileOf), unorderedEquals(profiles));
  });

  test('overrides newer than this build only lose what it cannot read', () {
    final row = {
      'id': 1,
      'type': 'file',
      'label': 'x',
      'url': '',
      'auto_update_duration_millis': 0,
      'unfold_set': <String>[],
      'overrides': {
        'ntp': {'port': 'later', 'server': 'time.example'},
      },
    };
    expect(
      profileOf(row).overrides,
      ProfileOverrides.safeFromJson(row['overrides']! as JsonMap),
    );
    expect(profileOf(row).overrides.ntp.server, 'time.example');
  });
}
