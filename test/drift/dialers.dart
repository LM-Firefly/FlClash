part of 'database.dart';

@DataClassName('RawProxyDialer')
class ProxyDialers extends Table {
  @override
  String get tableName => 'proxy_dialers';

  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();

  IntColumn get proxyId =>
      integer().references(CustomProxies, #id, onDelete: KeyAction.cascade)();

  TextColumn get target => text()();

  @override
  Set<Column> get primaryKey => {profileId, proxyId};
}

@DriftAccessor(tables: [ProxyDialers])
class ProxyDialersDao extends DatabaseAccessor<Database>
    with _$ProxyDialersDaoMixin {
  ProxyDialersDao(super.attachedDatabase);

  Selectable<RawProxyDialer> query(int profileId) {
    return proxyDialers.readable(
      (row) => row,
      where: (t) => t.profileId.equals(profileId),
    );
  }

  Future<void> set(int profileId, int proxyId, String? target) async {
    if (target == null) {
      await proxyDialers.remove(
        (t) => t.profileId.equals(profileId) & t.proxyId.equals(proxyId),
      );
      return;
    }
    await proxyDialers.put(
      RawProxyDialer(
        profileId: profileId,
        proxyId: proxyId,
        target: target,
      ).toCompanion(false),
    );
  }

  void setProfileDialersWithBatch(
    int profileId,
    Batch batch,
    Map<int, String> dialers,
  ) {
    proxyDialers.setAll(
      batch,
      [
        for (final MapEntry(:key, :value) in dialers.entries)
          RawProxyDialer(
            profileId: profileId,
            proxyId: key,
            target: value,
          ).toCompanion(false),
      ],
      deleteFilter: (t) => t.profileId.equals(profileId),
      preDelete: true,
    );
  }

  Future<void> renameTarget(
    int profileId, {
    required String oldName,
    required String newName,
  }) {
    final stmt = proxyDialers.update();
    stmt.where((t) => t.profileId.equals(profileId) & t.target.equals(oldName));
    return stmt.write(ProxyDialersCompanion(target: Value(newName)));
  }

  void setAllWithBatch(Batch batch, Iterable<RawProxyDialer> items) {
    proxyDialers.setAll(
      batch,
      items.map((item) => item.toCompanion(false)),
      deleteFilter: (_) => const Constant(true),
      preDelete: true,
    );
  }

  void putAllWithBatch(Batch batch, Iterable<RawProxyDialer> items) {
    batch.insertAllOnConflictUpdate(
      proxyDialers,
      items.map((item) => item.toCompanion(false)),
    );
  }
}
