/// Usage batches taken from the Core where it runs, kept as files until the
/// host stores and deletes them.
abstract interface class UsageSpool {
  Future<String> usageDirectory();

  /// Returns once what the Core had is kept.
  Future<void> collectUsage();

  /// Oldest first. A listed batch never changes again.
  Future<List<String>> listUsage();
}
