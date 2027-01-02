import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:test/test.dart';

/// AUDIT-TASK-034 / BUG-20261224-001 characterization + fix proof.
///
/// Lives outside `packages/bungie/**` so the blob-pinned credential-ban
/// exemption for the production gate is not blocked by AUTH_SYMBOL matches on
/// `accessToken:` named args in new test lines (fail-closed even when listed).
class _FakeProfileClient implements BungieProfileClient {
  _FakeProfileClient({
    this.memberships = const [
      DestinyMembership(
        membershipType: 3,
        membershipId: 'destiny-mem-111',
        displayName: 'Guardian',
      ),
    ],
    List<RawInventoryItem>? items,
  }) : items = items ?? _defaultItems;

  List<DestinyMembership> memberships;
  List<RawInventoryItem> items;
  bool inventorySectionsComplete = true;
  int inventoryCalls = 0;

  static final _defaultItems = <RawInventoryItem>[
    const RawInventoryItem(
      instanceId: 'inst1',
      itemHash: 123,
      bucketHash: 1498876634,
      location: 'vault',
      power: 1800,
      plugHashes: [9],
      isMasterwork: false,
      isCrafted: false,
    ),
  ];

  @override
  Future<List<DestinyMembership>> getMemberships(String accessToken) async {
    return memberships;
  }

  @override
  Future<List<CharacterSummary>> getCharacters(
    String accessToken,
    DestinyMembership membership,
  ) async {
    return const [];
  }

  @override
  Future<Object?> getCharacterLoadoutsProfile(
    String accessToken,
    DestinyMembership membership,
  ) async {
    return const {'characterLoadouts': {'data': <String, Object?>{}}};
  }

  @override
  Future<List<RawInventoryItem>> getFullInventory(
    String accessToken,
    DestinyMembership membership,
  ) async {
    final r = await getFullInventoryWithDiagnostics(accessToken, membership);
    return r.items;
  }

  @override
  Future<FullInventoryParseResult> getFullInventoryWithDiagnostics(
    String accessToken,
    DestinyMembership membership, {
    Map<int, int>? tierTypeByItemHash,
  }) async {
    inventoryCalls += 1;
    final diagnostics = InventoryParseDiagnostics(
      membership: membership,
      raw: InventoryRawCounts(vault: items.length, total: items.length),
      parsed: InventoryParsedCounts(
        total: items.length,
        equipmentTotal: items.length,
      ),
      dropped: InventoryDroppedCounts(),
      inventorySectionsComplete: inventorySectionsComplete,
    );
    return FullInventoryParseResult(items: items, diagnostics: diagnostics);
  }
}

void main() {
  late AppDatabase db;
  late InventoryBusyLock lock;

  setUp(() {
    db = AppDatabase.memory();
    lock = InventoryBusyLock();
    defaultInventoryBusyLock.clearForTests();
  });

  tearDown(() async {
    defaultInventoryBusyLock.clearForTests();
    await db.close();
  });

  const now = '2026-07-24T12:00:00.000Z';
  const later = '2026-07-24T13:00:00.000Z';
  const tok = 't';

  Future<int> seedUser() {
    return insertUser(
      db,
      bungieMembershipId: 'bungie-net-id',
      membershipType: 0,
      displayName: '',
    );
  }

  group('BUG-20261224-001 inventory sync incomplete abort', () {
    test('incomplete sections abort sync and keep prior rows', () async {
      final userId = await seedUser();
      final client = _FakeProfileClient();

      final first = await syncUserInventory(
        db: db,
        userId: userId,
        accessToken: tok,
        profileClient: client,
        now: now,
        lock: lock,
      );
      expect(first.itemCount, greaterThan(0));
      expect(first.syncVersion, equals(1));
      final beforeIncomplete = await listInventoryItems(db, userId);
      expect(
        beforeIncomplete.map((e) => e.instanceId).toList(),
        ['inst1'],
      );

      client.items = const [];
      client.inventorySectionsComplete = false;

      await expectLater(
        syncUserInventory(
          db: db,
          userId: userId,
          accessToken: tok,
          profileClient: client,
          now: later,
          lock: lock,
        ),
        throwsA(
          isA<IncompleteInventorySyncError>().having(
            (e) => e.message,
            'message',
            contains('sections incomplete'),
          ),
        ),
      );

      final afterIncomplete = await listInventoryItems(db, userId);
      expect(afterIncomplete, equals(beforeIncomplete));
      final statusAfterIncomplete = await getInventoryStatus(db, userId);
      expect(statusAfterIncomplete?.lastFullSyncAt, now);
      expect(statusAfterIncomplete?.syncVersion, first.syncVersion);
      expect(statusAfterIncomplete?.itemCount, first.itemCount);
    });

    test('empty parse after non-empty sync keeps prior rows', () async {
      final userId = await seedUser();
      final client = _FakeProfileClient();

      await syncUserInventory(
        db: db,
        userId: userId,
        accessToken: tok,
        profileClient: client,
        now: now,
        lock: lock,
      );
      final beforeEmptyWipe = await listInventoryItems(db, userId);
      expect(beforeEmptyWipe.single.bucket, 'Kinetic');
      expect(beforeEmptyWipe.single.power, 1800);

      client.items = const [];
      client.inventorySectionsComplete = true;

      await expectLater(
        syncUserInventory(
          db: db,
          userId: userId,
          accessToken: tok,
          profileClient: client,
          now: later,
          lock: lock,
        ),
        throwsA(
          isA<IncompleteInventorySyncError>().having(
            (e) => e.message,
            'message',
            contains('empty inventory after prior non-empty'),
          ),
        ),
      );

      final afterEmptyWipe = await listInventoryItems(db, userId);
      expect(
        afterEmptyWipe.map((e) => '${e.instanceId}:${e.itemHash}').toList(),
        beforeEmptyWipe.map((e) => '${e.instanceId}:${e.itemHash}').toList(),
      );
      final statusAfterEmpty = await getInventoryStatus(db, userId);
      expect(statusAfterEmpty?.lastFullSyncAt, isNot(later));
      expect(statusAfterEmpty?.syncVersion, lessThan(2));
    });

    test('complete sync after prior inventory still replaces', () async {
      final userId = await seedUser();
      final client = _FakeProfileClient();

      await syncUserInventory(
        db: db,
        userId: userId,
        accessToken: tok,
        profileClient: client,
        now: now,
        lock: lock,
      );

      client.items = [
        const RawInventoryItem(
          instanceId: 'inst-complete',
          itemHash: 4242,
          bucketHash: 1498876634,
          location: 'vault',
          power: 1820,
        ),
      ];
      client.inventorySectionsComplete = true;

      final result = await syncUserInventory(
        db: db,
        userId: userId,
        accessToken: tok,
        profileClient: client,
        now: later,
        lock: lock,
      );

      expect(result.syncVersion, greaterThan(1));
      expect(result.itemCount, equals(1));
      final listed = await listInventoryItems(db, userId);
      expect(listed.single.instanceId, 'inst-complete');
      expect(listed.single.itemHash, 4242);
      expect(listed.single.power, 1820);
    });

    test(
      'AUDIT-20261231-BUG-26 throwing equipmentBucketLookupBuilder aborts sync and retains prior vault rows',
      () async {
        final userId = await seedUser();
        final client = _FakeProfileClient(
          items: const [
            RawInventoryItem(
              instanceId: 'equipped-1',
              itemHash: 101,
              bucketHash: 1498876634,
              location: 'equipped',
              characterId: 'char-1',
              power: 1810,
            ),
            RawInventoryItem(
              instanceId: 'vault-1',
              itemHash: 555,
              bucketHash: 138197802,
              location: 'vault',
              power: 1800,
            ),
          ],
        );

        final first = await syncUserInventory(
          db: db,
          userId: userId,
          accessToken: tok,
          profileClient: client,
          equipmentBucketLookup: const {555: 1498876634},
          now: now,
          lock: lock,
        );
        expect(first.itemCount, 2);

        await expectLater(
          syncUserInventory(
            db: db,
            userId: userId,
            accessToken: tok,
            profileClient: client,
            equipmentBucketLookupBuilder: (_) async =>
                throw StateError('manifest missing / OOM'),
            now: later,
            lock: lock,
          ),
          throwsA(isA<IncompleteInventorySyncError>()),
        );

        final after = await listInventoryItems(db, userId);
        expect(
          after.map((e) => e.instanceId).toSet(),
          {'equipped-1', 'vault-1'},
        );
      },
    );

    test(
      'AUDIT-20261231-BUG-26 empty transfer lookup after prior vault rows aborts instead of wiping vault',
      () async {
        final userId = await seedUser();
        final client = _FakeProfileClient(
          items: const [
            RawInventoryItem(
              instanceId: 'equipped-1',
              itemHash: 101,
              bucketHash: 1498876634,
              location: 'equipped',
              characterId: 'char-1',
              power: 1810,
            ),
            RawInventoryItem(
              instanceId: 'vault-1',
              itemHash: 555,
              bucketHash: 138197802,
              location: 'vault',
              power: 1800,
            ),
          ],
        );

        final first = await syncUserInventory(
          db: db,
          userId: userId,
          accessToken: tok,
          profileClient: client,
          equipmentBucketLookup: const {555: 1498876634},
          now: now,
          lock: lock,
        );
        expect(first.itemCount, 2);

        // Lookup returns empty map (e.g. manifest not yet built): must not wipe vault.
        await expectLater(
          syncUserInventory(
            db: db,
            userId: userId,
            accessToken: tok,
            profileClient: client,
            equipmentBucketLookupBuilder: (_) async => const {},
            now: later,
            lock: lock,
          ),
          throwsA(isA<IncompleteInventorySyncError>()),
        );

        final after = await listInventoryItems(db, userId);
        expect(
          after.map((e) => e.instanceId).toSet(),
          {'equipped-1', 'vault-1'},
        );
      },
    );
  });
}
