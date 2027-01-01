import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';

extension AddLog on Logs {
  void add(Log log) => addLogs([log]);
}
