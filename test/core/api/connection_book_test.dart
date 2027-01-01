import 'package:fl_clash/core/api/connection_book.dart';
import 'package:fl_clash/core/api/core_api.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

TrackerInfo _info(
  int id, {
  int upload = 0,
  int download = 0,
  Map<String, Object?> more = const {},
}) => trackerOf({
  'id': id,
  'start': 1000 + id,
  'network': 'tcp',
  'sourceIp': '10.0.0.1',
  'sourcePort': 5000 + id,
  'destinationPort': 443,
  'host': 'a$id.test',
  'inboundType': 'mixed',
  'chains': ['DIRECT'],
  'providerChains': <String>[],
  'rule': 'Match',
  'rulePayload': '',
  'upload': upload,
  'download': download,
  ...more,
});

void main() {
  test('a snapshot opens every connection and a resync repeats none', () {
    final book = ConnectionBook();
    final first = book.apply(
      ConnectionsReset(ConnectionSnapshot([_info(1), _info(2)])),
    );
    expect(first.opened.map((tracker) => tracker.id), [1, 2]);
    final again = book.apply(
      ConnectionsReset(ConnectionSnapshot([_info(2, upload: 5), _info(3)])),
    );
    expect(again.opened.map((tracker) => tracker.id), [3]);
    expect(book.read().trackers.map((tracker) => tracker.id), [2, 3]);
    expect(book.read().trackers.first.upload, 5);
    expect(again.counters, {2: (upload: 5, download: 0)});
    expect(again.closed, [1]);
  });

  test('a resync keeps each connection whose totals have not moved', () {
    final book = ConnectionBook();
    book.apply(ConnectionsReset(ConnectionSnapshot([_info(1), _info(2)])));
    final before = book.read().trackers;

    book.apply(
      ConnectionsReset(ConnectionSnapshot([_info(1), _info(2, upload: 5)])),
    );

    expect(book.read().trackers.first, same(before.first));
    expect(book.read().trackers.last, isNot(same(before.last)));
  });

  test(
    'a connection opened and closed in one batch still reaches the history',
    () {
      final book = ConnectionBook();
      final change = book.apply(
        ConnectionsChanged(
          ConnectionDelta(
            opened: [_info(7)],
            closed: const [7],
            counters: const [
              ConnectionCounter(id: 7, upload: 10, download: 20),
            ],
          ),
        ),
      );
      expect(change.opened.map((tracker) => tracker.id), [7]);
      expect(change.counters[7], (upload: 10, download: 20));
      expect(change.closed, [7]);
      expect(book.count, 0);
    },
  );

  test('counters update an open connection and a close removes it and '
      'reports it', () {
    final book = ConnectionBook()
      ..apply(ConnectionsReset(ConnectionSnapshot([_info(1), _info(2)])));
    final change = book.apply(
      const ConnectionsChanged(
        ConnectionDelta(
          counters: [ConnectionCounter(id: 1, upload: 3, download: 4)],
          closed: [2],
        ),
      ),
    );
    expect(change.closed, [2]);
    expect(book.read().trackers.map((tracker) => tracker.id), [1]);
    expect(book.read().trackers.single.download, 4);
  });

  test('what is counted before a connection is told of is its total then', () {
    final book = ConnectionBook();
    ConnectionUpdate counted(int id, {List<int> closed = const []}) =>
        ConnectionsChanged(
          ConnectionDelta(
            counters: [ConnectionCounter(id: id, upload: 5, download: 6)],
            closed: closed,
          ),
        );
    expect(book.countersOf(counted(1)), isEmpty);
    expect(book.countersOf(counted(2, closed: [2])), isEmpty);
    final change = book.apply(
      ConnectionsChanged(ConnectionDelta(opened: [_info(1), _info(2)])),
    );
    expect(change.opened.map((tracker) => (tracker.upload, tracker.download)), [
      (5, 6),
      (0, 0),
    ]);
  });

  test('what the counting watch gives of one as it opens counts too', () {
    ConnectionUpdate opened(int id, {int download = 0}) => ConnectionsChanged(
      ConnectionDelta(opened: [_info(id, download: download)]),
    );
    final book = ConnectionBook()..apply(opened(1));
    expect(book.countersOf(opened(1, download: 6)), {
      1: (upload: 0, download: 6),
    });
    expect(book.countersOf(opened(2, download: 6)), isEmpty);
    expect(book.countersOf(opened(3)), isEmpty);
    final change = book.apply(
      ConnectionsChanged(
        ConnectionDelta(opened: [_info(2), _info(3, download: 7)]),
      ),
    );
    expect(change.opened.map((tracker) => tracker.download), [6, 7]);
  });

  test('a list from before the last count does not take the count back', () {
    final book = ConnectionBook()
      ..apply(
        ConnectionsReset(
          ConnectionSnapshot([_info(1, upload: 5), _info(2, upload: 5)]),
        ),
      );
    book.replace([
      _info(1),
      _info(2, more: {'start': 1}),
      _info(3),
    ]);
    expect(book.read().trackers.map((tracker) => tracker.upload), [5, 0, 0]);
  });

  test('reads each connection with the hash of its details as it opened', () {
    final book = ConnectionBook()
      ..apply(ConnectionsReset(ConnectionSnapshot([_info(1), _info(2)])));
    final first = trackerDetailHash(book.read().trackers.first);
    book
      ..apply(
        const ConnectionsChanged(
          ConnectionDelta(
            counters: [ConnectionCounter(id: 1, upload: 3, download: 4)],
            closed: [2],
          ),
        ),
      )
      ..apply(
        ConnectionsReset(ConnectionSnapshot([_info(1, upload: 9), _info(3)])),
      );

    final read = book.read();
    expect(read.trackers.map((tracker) => tracker.id), [1, 3]);
    expect(read.details, [first, trackerDetailHash(read.trackers.last)]);
  });

  test('an opened connection names the rule that decided it by position', () {
    final book = ConnectionBook();
    final change = book.apply(
      ConnectionsReset(
        ConnectionSnapshot([
          _info(1, more: {'ruleIndex': 4}),
          _info(2),
        ]),
      ),
    );
    expect(change.opened.map((tracker) => tracker.ruleIndex), [4, null]);
  });

  test('an opened connection carries when each step of setting it up '
      'happened', () {
    final book = ConnectionBook();
    final change = book.apply(
      ConnectionsChanged(
        ConnectionDelta(
          opened: [
            _info(
              1,
              more: {
                'timing': {
                  'accepted': 1000,
                  'dnsStart': 10,
                  'dnsEnd': 2010,
                  'routed': 2100,
                  'dialStart': 2200,
                  'connected': 9200,
                  'dialEnd': 15200,
                },
              },
            ),
            _info(2),
          ],
        ),
      ),
    );
    final timing = change.opened.first.timing!;
    expect(timing.accepted, DateTime.fromMillisecondsSinceEpoch(1000));
    expect(
      [timing.dnsStart, timing.dnsEnd, timing.routed, timing.dialStart],
      [10, 2010, 2100, 2200],
    );
    expect([timing.connected, timing.tls, timing.dialEnd], [9200, null, 15200]);
    expect(change.opened.last.timing, isNull);
  });

  test('a decryption result is read, also from a Core that sends a flag', () {
    ConnectionDecryption? of(Map<String, Object?> more) =>
        _info(1, more: more).metadata.decryption;
    ConnectionDecryption result(
      DecryptionOutcome outcome, [
      UndecryptedReason? reason,
    ]) => ConnectionDecryption(outcome: outcome, reason: reason);

    expect(of({}), isNull);
    expect(of({'mitm': true}), result(DecryptionOutcome.decrypted));
    for (final (code, reason) in [
      ('server_first', UndecryptedReason.serverFirst),
      ('unlisted', UndecryptedReason.unlisted),
      ('added_later', UndecryptedReason.other),
    ]) {
      expect(
        of({
          'decryption': {'outcome': 'relayed', 'reason': code},
        }),
        result(DecryptionOutcome.relayed, reason),
      );
    }
    final end = {'reason': 'finished', 'endedAt': 1000};
    expect(connectionEndOf(end).noRequest, isFalse);
    expect(connectionEndOf({...end, 'noRequest': true}).noRequest, isTrue);
  });
}
