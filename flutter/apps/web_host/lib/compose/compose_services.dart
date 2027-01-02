/// Shared compose services for the Jaspr web host (DART-046).
library;

import 'package:destiny2_app/destiny2_app.dart'
    show LibraryUserIdResolver, kLocalLibraryMembershipId;
import 'package:destiny2_db/destiny2_db.dart';

import '../auth/web_oauth_session.dart';
import '../builds/builds_controller.dart';
import '../sets/sets_controller.dart';
import '../settings/inventory_sync_controller.dart';
import '../synergies/synergies_controller.dart';

/// Resolves the canonical library user id for web_host (matching windows_host
/// and [OwnedCatalogBridge]): synced/signed-in Bungie membership user first,
/// falling back to [kLocalLibraryMembershipId] when signed out.
Future<int> resolveWebLibraryUserId({
  required AppDatabase db,
  WebOAuthSession? session,
  InventorySyncController? inventorySync,
}) async {
  final fromSync = inventorySync?.localUserId;
  if (fromSync != null) return fromSync;

  final tokens = session?.tokens;
  if (session != null &&
      session.isSignedIn &&
      tokens != null &&
      tokens.bungieMembershipId.isNotEmpty) {
    final user = await ensureUser(
      db,
      bungieMembershipId: tokens.bungieMembershipId,
      membershipType: 0,
      displayName: '',
    );
    return user.id;
  }

  final local = await ensureUser(
    db,
    bungieMembershipId: kLocalLibraryMembershipId,
    membershipType: 0,
    displayName: 'Local library',
  );
  return local.id;
}

/// Writer-tab library + compose controllers (builds / sets / synergies).
///
/// Construct only when [AppDatabase] is available (single-tab writer).
class ComposeServices {
  ComposeServices({
    required AppDatabase db,
    LibraryUserIdResolver? userIdResolver,
    WebOAuthSession? session,
    InventorySyncController? inventorySync,
  }) : this._withResolver(
          db: db,
          resolver: userIdResolver ??
              ((session != null || inventorySync != null)
                  ? () => resolveWebLibraryUserId(
                        db: db,
                        session: session,
                        inventorySync: inventorySync,
                      )
                  : null),
        );

  ComposeServices._withResolver({
    required this.db,
    LibraryUserIdResolver? resolver,
  })  : builds = BuildsController(db: db, userIdResolver: resolver),
        sets = SetsController(db: db, userIdResolver: resolver),
        synergies = SynergiesController(db: db, userIdResolver: resolver);

  final AppDatabase db;
  final BuildsController builds;
  final SetsController sets;
  final SynergiesController synergies;

  /// Dispose controllers if they grow resources later.
  void dispose() {
    // ChangeNotifier has no dispose requirement in jaspr base; reserved.
  }
}