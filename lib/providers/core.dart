import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/hosted_core.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/core.g.dart';

@Riverpod(keepAlive: true)
CoreController coreHandler(Ref ref) => CoreController(HostedCore());

@Riverpod(keepAlive: true)
CoreHosting coreHosting(Ref ref) => ref.watch(coreHandlerProvider).hosting;

@Riverpod(keepAlive: true)
bool separateCore(Ref ref) => ref.watch(coreHostingProvider).separateProcess;

/// Kept apart from the state it feeds: the Core's stream moves it, and the
/// pages that show connections read it on their own cadence.
@Riverpod(keepAlive: true)
ConnectionBook connectionBook(Ref ref) => ConnectionBook();

@Riverpod(keepAlive: true)
ProxyWorker proxyWorker(Ref ref) {
  final worker = ProxyWorker();
  ref.onDispose(worker.close);
  return worker;
}
