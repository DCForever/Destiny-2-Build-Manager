import 'dart:io' show Platform;

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'auth/browser_launcher.dart';
import 'auth/client_credential_store.dart';
import 'auth/loopback_callback_server.dart';
import 'auth/token_store.dart';
import 'auth/windows_oauth_session.dart';
import 'settings/equipment_bucket_lookup_provider.dart';
import 'settings/inventory_sync_controller.dart';
import 'settings/roll_tag_lookup_provider.dart';
import 'settings/weapon_socket_context_provider.dart';

/// Default Windows loopback redirect (must match Bungie Public app registration).
///
/// Production matrix (DART-058): HTTPS loopback — see [kProdWindowsRedirectUri].
const String kDefaultWindowsRedirectUri = kProdWindowsRedirectUri;


/// Owns host runtime resources for the Windows shell (DART-019/020/023/025).
///
/// Guarantees a **single** [AppDatabase] instance for the process lifetime of
/// this object. Call [dispose] on shutdown to close the SQLite connection.
/// Entity catalog reads use [OfflineCatalog] (file JSON only — no second DB).
/// OAuth tokens live in [oauthSession] / [TokenStore] — **not** SQLite.
/// Inventory sync UI state lives in [inventorySync] (DART-025).
class AppServices {
  AppServices({
    required this.storageRoot,
    required this.db,
    required this.manifestRefresh,
    required this.offlineCatalog,
    required this.oauthSession,
    required this.profileClient,
    required this.inventorySync,
    required this.writeClient,
  });

  final StorageRoot storageRoot;
  final AppDatabase db;
  final ManifestRefreshApi manifestRefresh;
  final OfflineCatalog offlineCatalog;
  final WindowsOAuthSession oauthSession;
  final BungieProfileClient profileClient;
  final InventorySyncController inventorySync;

  /// Bungie Platform write client for equip (DART-037/038). Public API key only.
  final BungieWriteClient writeClient;

  bool _closed = false;

  /// Whether [dispose] has already closed the database.
  bool get isClosed => _closed;

  /// Closes the single DB connection. Idempotent.
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    inventorySync.dispose();
    await db.close();
  }
}

/// Bootstrap for Flutter Windows host: StorageRoot → single DB → manifest API → OAuth → inventory sync.
class HostBootstrap {
  HostBootstrap._();

  /// Opens layout + one Drift connection + [ManifestRefreshApi] + [OfflineCatalog]
  /// + [WindowsOAuthSession] + [InventorySyncController].
  ///
  /// Overrides exist for tests:
  /// - [storageRoot]: skip path_provider
  /// - [database]: inject memory/temp DB (must still be the only host connection)
  /// - [manifestRefresh]: fake status API
  /// - [offlineCatalog]: pre-seeded or fake catalog
  /// - [resolveApplicationSupportPath]: alternate path_provider
  /// - [apiKey]: public Bungie API key only (never CLIENT_SECRET)
  /// - [clientId] / [redirectUri]: Public OAuth app (never CLIENT_SECRET)
  /// - [tokenStore] / [oauthClient] / [browserLauncher] / [waitForCallbackOverride]
  /// - [profileClient]: fake inventory profile client for tests
  /// - [inventorySync]: prebuilt controller (optional)
  /// - [writeClient]: equip write client (mock in tests; HTTP with public API key)
  static Future<AppServices> open({
    StorageRoot? storageRoot,
    AppDatabase? database,
    ManifestRefreshApi? manifestRefresh,
    OfflineCatalog? offlineCatalog,
    String? apiKey,
    String? clientId,
    String? redirectUri,
    TokenStore? tokenStore,
    ClientCredentialStore? credentialStore,
    BungieOAuthClient? oauthClient,
    BrowserLauncher? browserLauncher,
    LoopbackCallbackServer? loopbackServer,
    Future<LoopbackCallbackResult> Function()? waitForCallbackOverride,
    Future<String> Function()? resolveApplicationSupportPath,
    BungieProfileClient? profileClient,
    InventorySyncController? inventorySync,
    InventoryBusyLock? inventoryLock,
    BungieWriteClient? writeClient,
  }) async {
    final root = storageRoot ??
        StorageRoot.windowsAppSupport(
          await _resolveSupportPath(resolveApplicationSupportPath),
        );
    await root.ensureLayout();

    // File opens go through openAppDatabaseGuarded so a pre-vN snapshot is
    // taken before Drift upgrades, and a mid-migration failure restores it.
    final db = database ?? await openAppDatabaseGuarded(root.appDbPath);
    // Touch the connection so schema create + ensure* upgrades run once
    // (already touched inside openAppDatabaseGuarded for file opens).
    await db.customSelect('SELECT 1').get();

    final refresh = manifestRefresh ??
        WindowsManifestRefresh(
          storageRoot: root,
          apiKey: apiKey,
        );

    final catalog = offlineCatalog ?? OfflineCatalog(storageRoot: root);

    final resolvedClientId = clientId ?? '';
    final resolvedRedirect = (redirectUri == null || redirectUri.isEmpty)
        ? kDefaultWindowsRedirectUri
        : redirectUri;

    // Credential Locker only (fixed key). Legacy plaintext sidecar is
    // migrate-once into secure storage, then deleted — never rewritten.
    final store = tokenStore ??
        DualTokenStore(
          primary: SecureTokenStore(),
          secondary: FileTokenStore(baseDir: root.basePath),
        );
    final client = oauthClient ??
        BungieOAuthClient(
          clientId: resolvedClientId.isEmpty ? 'unconfigured' : resolvedClientId,
          redirectUri: resolvedRedirect,
        );

    // Confidential Credential Manager storage is Windows-only (plan b2).
    // Non-Windows (CI flutter_tester on Linux) stays Public — avoid hanging
    // flutter_secure_storage plugin calls when the plugin is absent.
    final resolvedCredentials = credentialStore ??
        (Platform.isWindows
            ? SecureClientCredentialStore()
            : MemoryClientCredentialStore());
    final session = WindowsOAuthSession(
      clientId: resolvedClientId,
      redirectUri: resolvedRedirect,
      tokenStore: store,
      credentialStore: resolvedCredentials,
      oauthClient: client,
      browserLauncher: browserLauncher,
      loopbackServer: loopbackServer,
      waitForCallbackOverride: waitForCallbackOverride,
    );
    await session.restore();

    // Public API key only. Empty → placeholder so bootstrap still works offline;
    // live profile calls fail until BUNGIE_API_KEY is configured (never CLIENT_SECRET).
    final resolvedProfile = profileClient ??
        HttpBungieProfileClient(
          http: BungieHttpClient(
            apiKey: (apiKey == null || apiKey.isEmpty) ? 'unconfigured' : apiKey,
          ),
        );

    // DART-050: production Settings/equip sync must resolve vault/postmaster.
    final WindowsManifestRefresh? windowsRefresh =
        refresh is WindowsManifestRefresh ? refresh : null;
    final lookupBuilder = createWindowsEquipmentBucketLookupBuilder(
      offlineCatalog: catalog,
      manifestService: windowsRefresh?.service,
    );
    // DART-051: roll tags need plug names + weapon frame meta when available.
    final rollTags = createWindowsRollTagEnrichment(
      offlineCatalog: catalog,
      manifestService: windowsRefresh?.service,
    );
    // DART-052: socket plugs need plug categories + perk socket indexes.
    final sockets = createWindowsWeaponSocketEnrichment(
      manifestService: windowsRefresh?.service,
    );

    final sync = inventorySync ??
        InventorySyncController(
          db: db,
          session: session,
          profileClient: resolvedProfile,
          lock: inventoryLock,
          equipmentBucketLookupBuilder: lookupBuilder,
          perkNameMapBuilder: rollTags.perkNameMapBuilder,
          perkIconMapBuilder: rollTags.perkIconMapBuilder,
          perkDescriptionMapBuilder: rollTags.perkDescriptionMapBuilder,
          plugEnhancedMapBuilder: rollTags.plugEnhancedMapBuilder,
          weaponRollMetaLookupBuilder: rollTags.weaponRollMetaLookupBuilder,
          weaponSocketContextBuilder: sockets.weaponSocketContextBuilder,
          catalogByHashBuilder: () async {
            final loaded = await catalog.loadBase();
            if (!loaded.ok) return const {};
            return {for (final item in loaded.items) item.hash: item};
          },
        );

    final resolvedWrite = writeClient ??
        HttpBungieWriteClient(
          http: BungieHttpClient(
            apiKey: (apiKey == null || apiKey.isEmpty) ? 'unconfigured' : apiKey,
          ),
        );

    return AppServices(
      storageRoot: root,
      db: db,
      manifestRefresh: refresh,
      offlineCatalog: catalog,
      oauthSession: session,
      profileClient: resolvedProfile,
      inventorySync: sync,
      writeClient: resolvedWrite,
    );
  }

  static Future<String> _resolveSupportPath(
    Future<String> Function()? resolveApplicationSupportPath,
  ) async {
    if (resolveApplicationSupportPath != null) {
      return resolveApplicationSupportPath();
    }
    final dir = await getApplicationSupportDirectory();
    return dir.path;
  }
}
