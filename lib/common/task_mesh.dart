part of 'task.dart';

typedef TailnetProxies = ({
  Map<String, String> groups,
  Map<String, String> nodes,
});

extension TailnetTargets on TailnetProxies {
  bool contains(String name) =>
      groups.containsKey(name) || nodes.containsKey(name);
}
