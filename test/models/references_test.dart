import 'package:fl_clash/models/models.dart';
import 'package:test/test.dart';

void main() {
  test('a nested set and a provider rename only the rule sets named', () {
    final rule = Rule.parse('OR,((RULE-SET,a),(RULE-SET,ab)),DIRECT', id: 1);
    expect(rule.ruleSets, ['a', 'ab']);
    expect(
      rule.renamedRuleSets({'a': 'z'}).content,
      '((RULE-SET,z),(RULE-SET,ab))',
    );
  });
}
