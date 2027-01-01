import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/landing.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/landings.dart';

const _home = LinkedProxy(proxy: 1, name: 'Home');

LinkedProxy _named(String name) => LinkedProxy(name: name);

void main() {
  setUpAll(() => loadAppLocalizations(const Locale('en')));

  LandingRules rules([List<LandingLink> links = const []]) => LandingRules(
    listedChoices(
      ['G'],
      ['a', 'b', 'c', 'unfit'],
      dialers: {'c': 'a'},
      unfit: {'unfit'},
    ),
    links,
    currentAppLocalizations,
  );

  test('each pair that cannot go together says why', () {
    final l = currentAppLocalizations;
    final linked = rules([
      (kind: LinkKind.group, key: 'G', to: _home),
      (kind: LinkKind.exit, key: 'b', to: _named('a')),
    ]);

    expect(
      linked.ofGroup('G', null, hasFront: false),
      l.landingPairedWith('Home'),
    );
    expect(linked.ofGroup('H', null, hasFront: true), l.landingNotWithProxy);
    expect(linked.ofFront(_home, null, hasGroups: true), l.landingNotWithGroup);
    expect(linked.ofFront(_home, _home, hasGroups: false), l.landingNotLocal);
    expect(
      linked.ofFront(_home, _named('b'), hasGroups: false),
      l.landingHasFront,
    );
    expect(
      linked.ofExit(_named('b'), _home, hasGroups: false),
      l.landingPairedWith('a'),
    );
    expect(
      linked.ofExit(_named('unfit'), null, hasGroups: false),
      l.landingCannotFollow,
    );
    expect(linked.ofExit(_home, _home, hasGroups: false), l.landingNotLocal);
    expect(
      linked.ofExit(_named('a'), _named('a'), hasGroups: false),
      l.landingNotSelf,
    );
    expect(
      linked.ofExit(_named('a'), _named('b'), hasGroups: false),
      l.landingLoop,
    );
  });

  test('a front of the profile that comes back to the exit is a loop, and one '
      "of the app's own never is", () {
    final l = currentAppLocalizations;

    expect(
      rules().ofFront(_named('c'), _named('a'), hasGroups: false),
      l.landingLoop,
    );
    expect(
      rules().ofExit(_named('a'), _named('c'), hasGroups: false),
      l.landingLoop,
    );
    expect(rules().ofFront(_home, _named('a'), hasGroups: false), isNull);
    expect(rules().ofFront(_named('b'), _named('a'), hasGroups: false), isNull);
  });

  test(
    'an exit that comes with a front of its own says what becomes of it',
    () {
      final l = currentAppLocalizations;
      final linked = rules([(kind: LinkKind.exit, key: 'b', to: _named('a'))]);

      expect(
        linked.noteOf(_named('b'), hasGroups: true),
        l.landingIgnoresFront,
      );
      expect(
        linked.noteOf(_named('c'), hasGroups: false),
        l.landingOwnFront('a'),
      );
      expect(linked.noteOf(_named('a'), hasGroups: true), isNull);
    },
  );

  test('a proxy of the profile takes one local exit, and is then no exit of a '
      'group', () {
    final l = currentAppLocalizations;
    final linked = rules([
      (kind: LinkKind.front, key: 'a', to: _home),
      (kind: LinkKind.group, key: 'G', to: _named('b')),
    ]);

    expect(
      linked.ofFront(_named('a'), _home, hasGroups: false),
      l.landingPairedWith('Home'),
    );
    expect(
      linked.ofExit(_home, _named('b'), hasGroups: false),
      l.landingPairedWith('G'),
    );
    expect(linked.ofExit(_home, _named('c'), hasGroups: false), isNull);
    expect(
      linked.ofExit(_named('a'), null, hasGroups: true),
      l.landingPairedWith('Home'),
    );
    expect(
      linked.ofGroup('H', _named('a'), hasFront: false),
      l.landingPairedWith('Home'),
    );
    expect(linked.ofGroup('H', _home, hasFront: false), isNull);
  });
}
