import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../models/estimate.dart';
import '../models/project_tracking.dart';
import 'estimate_storage.dart';
import 'hardware_kits_store.dart';
import 'metals_store.dart';
import 'offcuts_store.dart';
import 'project_media_service.dart';
import 'project_tracking_store.dart';
import 'settings_service.dart';
import 'windows_oauth_server.dart';

enum CloudSyncStatus {
  signedOut,
  synced,
  syncing,
  offline,
  error;

  String get label => switch (this) {
        CloudSyncStatus.signedOut => 'Neprisijungęs',
        CloudSyncStatus.synced => '● Sinchronizuota',
        CloudSyncStatus.syncing => '↻ Sinchronizuojama...',
        CloudSyncStatus.offline => '○ Be interneto',
        CloudSyncStatus.error => '○ Sinchronizavimo klaida',
      };
}

class CloudSyncState {
  const CloudSyncState({
    this.isSignedIn = false,
    this.userId,
    this.userEmail,
    this.status = CloudSyncStatus.signedOut,
    this.lastSyncedAt,
    this.lastError,
  });

  final bool isSignedIn;
  final String? userId;
  final String? userEmail;
  final CloudSyncStatus status;
  final DateTime? lastSyncedAt;
  final String? lastError;

  CloudSyncState copyWith({
    bool? isSignedIn,
    String? userId,
    String? userEmail,
    CloudSyncStatus? status,
    DateTime? lastSyncedAt,
    String? lastError,
    bool clearError = false,
  }) {
    return CloudSyncState(
      isSignedIn: isSignedIn ?? this.isSignedIn,
      userId: userId ?? this.userId,
      userEmail: userEmail ?? this.userEmail,
      status: status ?? this.status,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

class CloudEstimateRow {
  const CloudEstimateRow({
    required this.id,
    required this.payload,
    required this.updatedAt,
    this.deleted = false,
  });

  final String id;
  final Map<String, dynamic> payload;
  final DateTime updatedAt;
  final bool deleted;
}

class CloudTrackingRow {
  const CloudTrackingRow({
    required this.estimateId,
    required this.payload,
    required this.updatedAt,
    this.deleted = false,
  });

  final String estimateId;
  final Map<String, dynamic> payload;
  final DateTime updatedAt;
  final bool deleted;
}

class CloudWorkspaceDoc {
  const CloudWorkspaceDoc({
    required this.docKey,
    required this.payload,
    required this.updatedAt,
  });

  final String docKey;
  final Map<String, dynamic> payload;
  final DateTime updatedAt;
}

/// Abstract backend so unit/widget tests can exercise the full offline-first
/// two-way merge engine without live network calls.
abstract class CloudSyncBackend {
  String? get currentUserId;
  String? get currentUserEmail;

  Future<void> signInWithGoogle();
  Future<void> signOut();

  Future<List<CloudEstimateRow>> fetchEstimates(String userId);
  Future<void> upsertEstimates(String userId, List<CloudEstimateRow> rows);

  Future<List<CloudTrackingRow>> fetchTracking(String userId);
  Future<void> upsertTracking(String userId, List<CloudTrackingRow> rows);

  Future<List<CloudWorkspaceDoc>> fetchWorkspaceDocs(String userId);
  Future<void> upsertWorkspaceDocs(String userId, List<CloudWorkspaceDoc> docs);

  void startRealtime(String userId, VoidCallback onRemoteChange);
  void stopRealtime();
}

class _SupabaseCloudBackend implements CloudSyncBackend {
  _SupabaseCloudBackend(this._client);

  final SupabaseClient _client;
  RealtimeChannel? _channel;
  WindowsOAuthCallbackServer? _activeWindowsOAuthServer;

  @override
  String? get currentUserId => _client.auth.currentUser?.id;

  @override
  String? get currentUserEmail => _client.auth.currentUser?.email;

  @override
  Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      await _client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: SupabaseConfig.webRedirectUrl,
        authScreenLaunchMode: LaunchMode.platformDefault,
      );
      return;
    }

    if (Platform.isWindows) {
      await _signInWithGoogleWindows();
      return;
    }

    await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: SupabaseConfig.mobileRedirectUrl,
      authScreenLaunchMode: LaunchMode.externalApplication,
    );
  }

  Future<void> _signInWithGoogleWindows() async {
    await _activeWindowsOAuthServer?.close();
    final server = await WindowsOAuthCallbackServer.bind(
      port: SupabaseConfig.windowsOAuthPort,
    );
    _activeWindowsOAuthServer = server;

    try {
      final callbackFuture = server.waitForCallback();
      final launched = await _client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: server.redirectUrl,
        authScreenLaunchMode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw StateError('Nepavyko atidaryti naršyklės Google prisijungimui.');
      }

      final callbackUri = await callbackFuture;
      final code = callbackUri.queryParameters['code'];
      if (code != null && code.isNotEmpty) {
        await _client.auth.exchangeCodeForSession(code);
      } else {
        await _client.auth.getSessionFromUrl(callbackUri);
      }
    } finally {
      await server.close();
      if (identical(_activeWindowsOAuthServer, server)) {
        _activeWindowsOAuthServer = null;
      }
    }
  }

  @override
  Future<void> signOut() async {
    stopRealtime();
    await _client.auth.signOut();
  }

  @override
  Future<List<CloudEstimateRow>> fetchEstimates(String userId) async {
    final rows = await _client
        .from('user_estimates')
        .select('id, payload, updated_at, deleted')
        .eq('user_id', userId);
    final result = <CloudEstimateRow>[];
    for (final raw in rows) {
      final id = (raw['id'] as String?) ?? '';
      if (id.isEmpty) {
        continue;
      }
      final payload = (raw['payload'] is Map<String, dynamic>)
          ? raw['payload'] as Map<String, dynamic>
          : <String, dynamic>{};
      final updatedAt =
          DateTime.tryParse((raw['updated_at'] as String?) ?? '')?.toUtc() ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      final deleted = (raw['deleted'] as bool?) ?? false;
      result.add(
        CloudEstimateRow(
          id: id,
          payload: payload,
          updatedAt: updatedAt,
          deleted: deleted,
        ),
      );
    }
    return result;
  }

  @override
  Future<void> upsertEstimates(
    String userId,
    List<CloudEstimateRow> rows,
  ) async {
    if (rows.isEmpty) {
      return;
    }
    final data = [
      for (final r in rows)
        {
          'user_id': userId,
          'id': r.id,
          'payload': r.payload,
          'updated_at': r.updatedAt.toUtc().toIso8601String(),
          'deleted': r.deleted,
        },
    ];
    await _client.from('user_estimates').upsert(data, onConflict: 'user_id,id');
  }

  @override
  Future<List<CloudTrackingRow>> fetchTracking(String userId) async {
    final rows = await _client
        .from('user_project_tracking')
        .select('estimate_id, payload, updated_at, deleted')
        .eq('user_id', userId);
    final result = <CloudTrackingRow>[];
    for (final raw in rows) {
      final estId = (raw['estimate_id'] as String?) ?? '';
      if (estId.isEmpty) {
        continue;
      }
      final payload = (raw['payload'] is Map<String, dynamic>)
          ? raw['payload'] as Map<String, dynamic>
          : <String, dynamic>{};
      final updatedAt =
          DateTime.tryParse((raw['updated_at'] as String?) ?? '')?.toUtc() ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      final deleted = (raw['deleted'] as bool?) ?? false;
      result.add(
        CloudTrackingRow(
          estimateId: estId,
          payload: payload,
          updatedAt: updatedAt,
          deleted: deleted,
        ),
      );
    }
    return result;
  }

  @override
  Future<void> upsertTracking(
    String userId,
    List<CloudTrackingRow> rows,
  ) async {
    if (rows.isEmpty) {
      return;
    }
    final data = [
      for (final r in rows)
        {
          'user_id': userId,
          'estimate_id': r.estimateId,
          'payload': r.payload,
          'updated_at': r.updatedAt.toUtc().toIso8601String(),
          'deleted': r.deleted,
        },
    ];
    await _client
        .from('user_project_tracking')
        .upsert(data, onConflict: 'user_id,estimate_id');
  }

  @override
  Future<List<CloudWorkspaceDoc>> fetchWorkspaceDocs(String userId) async {
    final rows = await _client
        .from('user_workspace_state')
        .select('doc_key, payload, updated_at')
        .eq('user_id', userId);
    final result = <CloudWorkspaceDoc>[];
    for (final raw in rows) {
      final key = (raw['doc_key'] as String?) ?? '';
      if (key.isEmpty) {
        continue;
      }
      final payload = (raw['payload'] is Map<String, dynamic>)
          ? raw['payload'] as Map<String, dynamic>
          : <String, dynamic>{};
      final updatedAt =
          DateTime.tryParse((raw['updated_at'] as String?) ?? '')?.toUtc() ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      result.add(
        CloudWorkspaceDoc(
          docKey: key,
          payload: payload,
          updatedAt: updatedAt,
        ),
      );
    }
    return result;
  }

  @override
  Future<void> upsertWorkspaceDocs(
    String userId,
    List<CloudWorkspaceDoc> docs,
  ) async {
    if (docs.isEmpty) {
      return;
    }
    final data = [
      for (final d in docs)
        {
          'user_id': userId,
          'doc_key': d.docKey,
          'payload': d.payload,
          'updated_at': d.updatedAt.toUtc().toIso8601String(),
        },
    ];
    await _client
        .from('user_workspace_state')
        .upsert(data, onConflict: 'user_id,doc_key');
  }

  @override
  void startRealtime(String userId, VoidCallback onRemoteChange) {
    stopRealtime();
    try {
      final filter = PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'user_id',
        value: userId,
      );
      _channel = _client
          .channel('kalvio_samata_sync_$userId')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'user_estimates',
            filter: filter,
            callback: (_) => onRemoteChange(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'user_project_tracking',
            filter: filter,
            callback: (_) => onRemoteChange(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'user_workspace_state',
            filter: filter,
            callback: (_) => onRemoteChange(),
          )
          .subscribe();
    } catch (_) {
      // Realtime is best-effort; manual & lifecycle sync remain active.
    }
  }

  @override
  void stopRealtime() {
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      try {
        _client.removeChannel(ch);
      } catch (_) {
        // Ignore cleanup errors
      }
    }
  }
}

/// Offline-first two-way Supabase cloud synchronization manager.
///
/// - App works 100% locally without signing in.
/// - On first Google sign-in, all existing local data is preserved and uploaded.
/// - Conflicts are resolved per-record / per-document using `updated_at` (newest wins).
class SupabaseSyncService {
  SupabaseSyncService._();

  static final SupabaseSyncService instance = SupabaseSyncService._();

  static const String docKeyMetals = 'metals_catalog';
  static const String docKeySettings = 'settings';
  static const String docKeyOffcuts = 'offcuts_warehouse';
  static const String docKeyHardwareKits = 'hardware_kits';

  static const String _docTsPrefix = 'kalvio_samata_sync_doc_ts_v1_';
  static const String _deletedEstimatesKey =
      'kalvio_samata_deleted_estimates_v1';
  static const String _deletedTrackingKey =
      'kalvio_samata_deleted_tracking_v1';

  final ValueNotifier<CloudSyncState> stateNotifier =
      ValueNotifier<CloudSyncState>(const CloudSyncState());

  CloudSyncBackend? _backend;
  StreamSubscription<AuthState>? _authSub;
  Timer? _debounceTimer;
  Timer? _realtimeDebounceTimer;
  bool _initialized = false;
  bool _isSyncing = false;
  bool _syncQueuedAfterCurrent = false;
  bool _isApplyingRemote = false;

  bool get isApplyingRemote => _isApplyingRemote;
  bool get isSignedIn => stateNotifier.value.isSignedIn;

  /// Initializes Supabase SDK cleanly (never throws offline or in headless tests).
  Future<void> initialize() async {
    if (_initialized || !SupabaseConfig.isConfigured) {
      return;
    }
    _initialized = true;
    try {
      await Supabase.initialize(
        url: SupabaseConfig.url,
        anonKey: SupabaseConfig.anonKey,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
        ),
      );
      final client = Supabase.instance.client;
      _backend = _SupabaseCloudBackend(client);

      _refreshAuthStateFromBackend();

      _authSub?.cancel();
      _authSub = client.auth.onAuthStateChange.listen((authState) {
        final event = authState.event;
        final sessionUser = authState.session?.user;
        _refreshAuthStateFromBackend(
          overrideUserId: sessionUser?.id,
          overrideUserEmail: sessionUser?.email,
        );
        if (event == AuthChangeEvent.signedIn ||
            event == AuthChangeEvent.initialSession ||
            event == AuthChangeEvent.tokenRefreshed) {
          final uid = sessionUser?.id ?? _backend?.currentUserId;
          if (uid != null && uid.isNotEmpty) {
            _backend?.startRealtime(uid, _onRealtimeRemoteEvent);
            unawaited(syncNow());
          }
        } else if (event == AuthChangeEvent.signedOut) {
          _backend?.stopRealtime();
        }
      });

      final existingUid = _backend?.currentUserId;
      if (existingUid != null && existingUid.isNotEmpty) {
        _backend?.startRealtime(existingUid, _onRealtimeRemoteEvent);
        unawaited(syncNow());
      }
    } catch (_) {
      // App remains 100% functional offline even if Supabase init fails.
    }
  }

  /// Injects a mock backend for unit & widget tests.
  @visibleForTesting
  void setBackendForTest(CloudSyncBackend? backend) {
    _debounceTimer?.cancel();
    _realtimeDebounceTimer?.cancel();
    _backend?.stopRealtime();
    _backend = backend;
    _initialized = backend != null;
    _isSyncing = false;
    _syncQueuedAfterCurrent = false;
    _isApplyingRemote = false;
    _refreshAuthStateFromBackend();
  }

  @visibleForTesting
  void resetForTest() {
    setBackendForTest(null);
    stateNotifier.value = const CloudSyncState();
  }

  void _refreshAuthStateFromBackend({
    String? overrideUserId,
    String? overrideUserEmail,
  }) {
    final uid = overrideUserId ?? _backend?.currentUserId;
    final email = overrideUserEmail ?? _backend?.currentUserEmail;
    if (uid != null && uid.isNotEmpty) {
      final prev = stateNotifier.value;
      stateNotifier.value = prev.copyWith(
        isSignedIn: true,
        userId: uid,
        userEmail: email ?? prev.userEmail ?? '',
        status: prev.status == CloudSyncStatus.signedOut
            ? CloudSyncStatus.synced
            : prev.status,
      );
    } else {
      stateNotifier.value = const CloudSyncState(
        isSignedIn: false,
        status: CloudSyncStatus.signedOut,
      );
    }
  }

  /// Called when the app returns to foreground (e.g. after Android external
  /// browser OAuth callback `kalviosamata://login-callback`).
  Future<void> onAppResumed() async {
    final wasSignedIn = isSignedIn;
    _refreshAuthStateFromBackend();
    final uid = _backend?.currentUserId;
    if (uid != null && uid.isNotEmpty) {
      if (!wasSignedIn) {
        _backend?.startRealtime(uid, _onRealtimeRemoteEvent);
      }
      await syncNow();
    }
  }

  void _onRealtimeRemoteEvent() {
    if (!isSignedIn) {
      return;
    }
    _realtimeDebounceTimer?.cancel();
    _realtimeDebounceTimer = Timer(const Duration(milliseconds: 500), () {
      unawaited(syncNow());
    });
  }

  /// Starts Google OAuth flow via Supabase Auth.
  Future<void> signInWithGoogle() async {
    if (_backend == null) {
      await initialize();
    }
    final backend = _backend;
    if (backend == null) {
      stateNotifier.value = stateNotifier.value.copyWith(
        status: CloudSyncStatus.offline,
        lastError: 'Nepavyko prisijungti prie Supabase. Patikrinkite interneto ryšį.',
      );
      return;
    }
    try {
      await backend.signInWithGoogle();
      _refreshAuthStateFromBackend();
      if (backend.currentUserId != null && backend.currentUserId!.isNotEmpty) {
        backend.startRealtime(backend.currentUserId!, _onRealtimeRemoteEvent);
        await syncNow();
      }
    } catch (error) {
      stateNotifier.value = stateNotifier.value.copyWith(
        status: _isOfflineError(error)
            ? CloudSyncStatus.offline
            : CloudSyncStatus.error,
        lastError: 'Prisijungti su Google nepavyko: $error',
      );
    }
  }

  Future<void> signOut() async {
    _debounceTimer?.cancel();
    _realtimeDebounceTimer?.cancel();
    try {
      await _backend?.signOut();
    } catch (_) {
      // Always reset local auth indicator on sign out
    }
    stateNotifier.value = const CloudSyncState(
      isSignedIn: false,
      status: CloudSyncStatus.signedOut,
    );
  }

  /// Called by local stores whenever a local mutation finishes.
  void notifyLocalChange() {
    if (_isApplyingRemote || !isSignedIn) {
      return;
    }
    scheduleSync();
  }

  /// Records a local document `updated_at` timestamp and schedules background push.
  Future<void> recordLocalDocUpdated(String docKey, [DateTime? at]) async {
    if (_isApplyingRemote) {
      return;
    }
    final ts = (at ?? DateTime.now()).toUtc();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_docTsPrefix$docKey', ts.toIso8601String());
    notifyLocalChange();
  }

  Future<DateTime?> _getLocalDocUpdatedAt(
    SharedPreferences prefs,
    String docKey,
  ) async {
    final raw = prefs.getString('$_docTsPrefix$docKey');
    if (raw == null || raw.isEmpty) {
      return null;
    }
    return DateTime.tryParse(raw)?.toUtc();
  }

  Future<void> _setLocalDocUpdatedAt(
    SharedPreferences prefs,
    String docKey,
    DateTime at,
  ) async {
    await prefs.setString('$_docTsPrefix$docKey', at.toUtc().toIso8601String());
  }

  /// Records deletion tombstones so deleting a project on one device deletes it on others.
  Future<void> recordEstimateDeleted(String estimateId, [DateTime? at]) async {
    if (_isApplyingRemote || estimateId.isEmpty) {
      return;
    }
    await _setTombstone(_deletedEstimatesKey, estimateId, at ?? DateTime.now());
    notifyLocalChange();
  }

  Future<void> clearEstimateDeleted(String estimateId) async {
    if (_isApplyingRemote || estimateId.isEmpty) {
      return;
    }
    await _removeTombstone(_deletedEstimatesKey, estimateId);
  }

  Future<void> recordTrackingDeleted(String estimateId, [DateTime? at]) async {
    if (_isApplyingRemote || estimateId.isEmpty) {
      return;
    }
    await _setTombstone(_deletedTrackingKey, estimateId, at ?? DateTime.now());
    notifyLocalChange();
  }

  Future<void> clearTrackingDeleted(String estimateId) async {
    if (_isApplyingRemote || estimateId.isEmpty) {
      return;
    }
    await _removeTombstone(_deletedTrackingKey, estimateId);
  }

  Future<Map<String, DateTime>> _loadTombstones(
    SharedPreferences prefs,
    String prefKey,
  ) async {
    final raw = prefs.getString(prefKey);
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return {};
      }
      final map = <String, DateTime>{};
      for (final entry in decoded.entries) {
        final dt = DateTime.tryParse(entry.value.toString())?.toUtc();
        if (dt != null) {
          map[entry.key] = dt;
        }
      }
      return map;
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveTombstones(
    SharedPreferences prefs,
    String prefKey,
    Map<String, DateTime> map,
  ) async {
    final encoded = jsonEncode({
      for (final entry in map.entries)
        entry.key: entry.value.toUtc().toIso8601String(),
    });
    await prefs.setString(prefKey, encoded);
  }

  Future<void> _setTombstone(String prefKey, String id, DateTime at) async {
    final prefs = await SharedPreferences.getInstance();
    final map = await _loadTombstones(prefs, prefKey);
    map[id] = at.toUtc();
    await _saveTombstones(prefs, prefKey, map);
  }

  Future<void> _removeTombstone(String prefKey, String id) async {
    final prefs = await SharedPreferences.getInstance();
    final map = await _loadTombstones(prefs, prefKey);
    if (map.remove(id) != null) {
      await _saveTombstones(prefs, prefKey, map);
    }
  }

  void scheduleSync() {
    if (!isSignedIn) {
      return;
    }
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 700), () {
      unawaited(syncNow());
    });
  }

  /// Full two-way offline-first synchronization across:
  /// 1) Saved estimates (`user_estimates`)
  /// 2) Planas vs. Faktas tracking & active timer (`user_project_tracking`)
  /// 3) Metals catalog/prices, Settings, Offcuts warehouse, Hardware kits (`user_workspace_state`)
  Future<bool> syncNow() async {
    final backend = _backend;
    final userId = backend?.currentUserId;
    if (backend == null || userId == null || userId.isEmpty) {
      return false;
    }

    if (_isSyncing) {
      _syncQueuedAfterCurrent = true;
      return false;
    }

    _isSyncing = true;
    stateNotifier.value = stateNotifier.value.copyWith(
      isSignedIn: true,
      userId: userId,
      userEmail: backend.currentUserEmail ?? stateNotifier.value.userEmail,
      status: CloudSyncStatus.syncing,
      clearError: true,
    );

    try {
      final prefs = await SharedPreferences.getInstance();
      await _syncEstimates(backend, userId, prefs);
      await _syncProjectTracking(backend, userId, prefs);
      await _syncWorkspaceDocs(backend, userId, prefs);

      stateNotifier.value = stateNotifier.value.copyWith(
        isSignedIn: true,
        userId: userId,
        userEmail: backend.currentUserEmail ?? stateNotifier.value.userEmail,
        status: CloudSyncStatus.synced,
        lastSyncedAt: DateTime.now(),
        clearError: true,
      );
      return true;
    } catch (error) {
      final offline = _isOfflineError(error);
      stateNotifier.value = stateNotifier.value.copyWith(
        status: offline ? CloudSyncStatus.offline : CloudSyncStatus.error,
        lastError: offline
            ? 'Nėra interneto ryšio – pakeitimai saugomi telefone ir bus sinchronizuoti atsiradus ryšiui.'
            : _friendlySyncError(error),
      );
      return false;
    } finally {
      _isSyncing = false;
      if (_syncQueuedAfterCurrent) {
        _syncQueuedAfterCurrent = false;
        scheduleSync();
      }
    }
  }

  Future<void> _syncEstimates(
    CloudSyncBackend backend,
    String userId,
    SharedPreferences prefs,
  ) async {
    final storage = EstimateStorage();
    final rawLocalList = await storage.loadEstimates();
    final localMap = <String, Estimate>{};
    bool localChanged = false;

    // Backfill Base64 JPEG payloads for existing local estimates that have
    // local photo/blueprint files so syncing from phone uploads them to cloud.
    for (final e in rawLocalList) {
      if (e.id.isEmpty) {
        continue;
      }
      var enriched = e;
      bool backfilled = false;
      if ((enriched.imageBase64 == null || enriched.imageBase64!.isEmpty) &&
          enriched.aiVisualizationPath != null &&
          enriched.aiVisualizationPath!.isNotEmpty) {
        final encoded = await ProjectMediaService.encodeImagePathToBase64Jpeg(
          enriched.aiVisualizationPath,
        );
        if (encoded != null && encoded.isNotEmpty) {
          enriched = enriched.copyWith(imageBase64: encoded);
          backfilled = true;
        }
      }
      if ((enriched.blueprintBase64 == null ||
              enriched.blueprintBase64!.isEmpty) &&
          enriched.blueprintImagePath != null &&
          enriched.blueprintImagePath!.isNotEmpty) {
        final encoded = await ProjectMediaService.encodeImagePathToBase64Jpeg(
          enriched.blueprintImagePath,
        );
        if (encoded != null && encoded.isNotEmpty) {
          enriched = enriched.copyWith(blueprintBase64: encoded);
          backfilled = true;
        }
      }
      if (backfilled) {
        final nowUtc = DateTime.now().toUtc();
        final bumped = nowUtc.isAfter(enriched.updatedAt.toUtc())
            ? nowUtc
            : enriched.updatedAt.toUtc().add(const Duration(seconds: 1));
        enriched = enriched.copyWith(updatedAt: bumped);
        localChanged = true;
      }
      localMap[enriched.id] = enriched;
    }

    final localTombstones = await _loadTombstones(prefs, _deletedEstimatesKey);

    final remoteList = await backend.fetchEstimates(userId);
    final remoteMap = <String, CloudEstimateRow>{
      for (final r in remoteList) r.id: r,
    };

    final allIds = <String>{
      ...localMap.keys,
      ...localTombstones.keys,
      ...remoteMap.keys,
    };

    final mergedLocal = <String, Estimate>{};
    final toPush = <CloudEstimateRow>[];

    for (final id in allIds) {
      final localEst = localMap[id];
      final localDel = localTombstones[id];
      final remote = remoteMap[id];

      final DateTime? localTime = localEst != null
          ? localEst.updatedAt.toUtc()
          : localDel;
      final bool localIsDeleted = localEst == null && localDel != null;

      if (remote == null) {
        // Exists only locally (including first-time sign-in): preserve & upload!
        if (localEst != null) {
          mergedLocal[id] = localEst;
          toPush.add(
            CloudEstimateRow(
              id: id,
              payload: localEst.toJson(),
              updatedAt: localEst.updatedAt.toUtc(),
              deleted: false,
            ),
          );
        } else if (localDel != null) {
          toPush.add(
            CloudEstimateRow(
              id: id,
              payload: const {},
              updatedAt: localDel,
              deleted: true,
            ),
          );
        }
        continue;
      }

      if (localTime == null) {
        // Exists only in cloud
        if (!remote.deleted && remote.payload.isNotEmpty) {
          mergedLocal[id] = Estimate.fromJson(remote.payload);
          localChanged = true;
        }
        continue;
      }

      final remoteTime = remote.updatedAt.toUtc();
      if (remoteTime.isAfter(localTime)) {
        // Cloud is strictly newer -> pull
        if (remote.deleted) {
          localTombstones[id] = remoteTime;
          if (localEst != null) {
            localChanged = true;
          }
        } else if (remote.payload.isNotEmpty) {
          var parsed = Estimate.fromJson(remote.payload);
          // Preserve device-local media paths & Base64 images if remote payload lacks them
          if (localEst != null) {
            final preservedImgB64 = parsed.imageBase64 ?? localEst.imageBase64;
            final preservedBpB64 =
                parsed.blueprintBase64 ?? localEst.blueprintBase64;
            final remoteMissingMedia =
                (parsed.imageBase64 == null && preservedImgB64 != null) ||
                    (parsed.blueprintBase64 == null && preservedBpB64 != null);
            parsed = parsed.copyWith(
              aiVisualizationPath:
                  localEst.aiVisualizationPath ?? parsed.aiVisualizationPath,
              blueprintImagePath:
                  localEst.blueprintImagePath ?? parsed.blueprintImagePath,
              imageBase64: preservedImgB64,
              blueprintBase64: preservedBpB64,
            );
            if (remoteMissingMedia) {
              toPush.add(
                CloudEstimateRow(
                  id: id,
                  payload: parsed.toJson(),
                  updatedAt: remoteTime.add(const Duration(seconds: 1)),
                  deleted: false,
                ),
              );
            }
          }
          mergedLocal[id] = parsed;
          localTombstones.remove(id);
          localChanged = true;
        }
      } else if (localTime.isAfter(remoteTime)) {
        // Local is strictly newer -> push
        if (localIsDeleted) {
          toPush.add(
            CloudEstimateRow(
              id: id,
              payload: const {},
              updatedAt: localTime,
              deleted: true,
            ),
          );
        } else if (localEst != null) {
          mergedLocal[id] = localEst;
          toPush.add(
            CloudEstimateRow(
              id: id,
              payload: localEst.toJson(),
              updatedAt: localTime,
              deleted: false,
            ),
          );
        }
      } else {
        // Equal timestamp -> keep current non-deleted state, but sync missing Base64 media
        if (!localIsDeleted && !remote.deleted && localEst != null) {
          final remoteImgB64 = remote.payload['imageBase64'] as String?;
          final remoteBpB64 = remote.payload['blueprintBase64'] as String?;
          final hasRemoteImg =
              remoteImgB64 != null && remoteImgB64.isNotEmpty;
          final hasRemoteBp = remoteBpB64 != null && remoteBpB64.isNotEmpty;
          final hasLocalImg = localEst.imageBase64 != null &&
              localEst.imageBase64!.isNotEmpty;
          final hasLocalBp = localEst.blueprintBase64 != null &&
              localEst.blueprintBase64!.isNotEmpty;

          var reconciled = localEst;
          if (!hasLocalImg && hasRemoteImg) {
            reconciled = reconciled.copyWith(imageBase64: remoteImgB64);
            localChanged = true;
          }
          if (!hasLocalBp && hasRemoteBp) {
            reconciled = reconciled.copyWith(blueprintBase64: remoteBpB64);
            localChanged = true;
          }
          mergedLocal[id] = reconciled;

          if ((hasLocalImg && !hasRemoteImg) || (hasLocalBp && !hasRemoteBp)) {
            toPush.add(
              CloudEstimateRow(
                id: id,
                payload: reconciled.toJson(),
                updatedAt: localTime.add(const Duration(seconds: 1)),
                deleted: false,
              ),
            );
          }
        }
      }
    }

    if (toPush.isNotEmpty) {
      await backend.upsertEstimates(userId, toPush);
    }

    if (localChanged) {
      _isApplyingRemote = true;
      try {
        await _saveTombstones(prefs, _deletedEstimatesKey, localTombstones);
        final sorted = mergedLocal.values.toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        await storage.applySyncedEstimates(sorted);
      } finally {
        _isApplyingRemote = false;
      }
    }
  }

  Future<void> _syncProjectTracking(
    CloudSyncBackend backend,
    String userId,
    SharedPreferences prefs,
  ) async {
    final store = ProjectTrackingStore.instance;
    await store.ensureLoaded();
    final localMap = store.exportAllRecords();
    final localTombstones = await _loadTombstones(prefs, _deletedTrackingKey);

    final remoteList = await backend.fetchTracking(userId);
    final remoteMap = <String, CloudTrackingRow>{
      for (final r in remoteList) r.estimateId: r,
    };

    final allIds = <String>{
      ...localMap.keys,
      ...localTombstones.keys,
      ...remoteMap.keys,
    };

    final mergedLocal = <String, ProjectTracking>{};
    final toPush = <CloudTrackingRow>[];
    bool localChanged = false;

    for (final estId in allIds) {
      final localRec = localMap[estId];
      final localDel = localTombstones[estId];
      final remote = remoteMap[estId];

      final DateTime? localTime = localRec != null
          ? (localRec.updatedAt ??
                  localRec.timerStartedAt ??
                  localRec.completedAt ??
                  DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true))
              .toUtc()
          : localDel;
      final bool localIsDeleted = localRec == null && localDel != null;

      if (remote == null) {
        if (localRec != null) {
          final ts = localTime ?? DateTime.now().toUtc();
          mergedLocal[estId] = localRec;
          toPush.add(
            CloudTrackingRow(
              estimateId: estId,
              payload: localRec.toJson(),
              updatedAt: ts,
              deleted: false,
            ),
          );
        } else if (localDel != null) {
          toPush.add(
            CloudTrackingRow(
              estimateId: estId,
              payload: const {},
              updatedAt: localDel,
              deleted: true,
            ),
          );
        }
        continue;
      }

      if (localTime == null) {
        if (!remote.deleted && remote.payload.isNotEmpty) {
          mergedLocal[estId] = ProjectTracking.fromJson(remote.payload);
          localChanged = true;
        }
        continue;
      }

      final remoteTime = remote.updatedAt.toUtc();
      if (remoteTime.isAfter(localTime)) {
        if (remote.deleted) {
          localTombstones[estId] = remoteTime;
          if (localRec != null) {
            localChanged = true;
          }
        } else if (remote.payload.isNotEmpty) {
          mergedLocal[estId] = ProjectTracking.fromJson(remote.payload);
          localTombstones.remove(estId);
          localChanged = true;
        }
      } else if (localTime.isAfter(remoteTime)) {
        if (localIsDeleted) {
          toPush.add(
            CloudTrackingRow(
              estimateId: estId,
              payload: const {},
              updatedAt: localTime,
              deleted: true,
            ),
          );
        } else if (localRec != null) {
          mergedLocal[estId] = localRec;
          toPush.add(
            CloudTrackingRow(
              estimateId: estId,
              payload: localRec.toJson(),
              updatedAt: localTime,
              deleted: false,
            ),
          );
        }
      } else {
        if (!localIsDeleted && !remote.deleted && localRec != null) {
          mergedLocal[estId] = localRec;
        }
      }
    }

    if (toPush.isNotEmpty) {
      await backend.upsertTracking(userId, toPush);
    }

    if (localChanged) {
      _isApplyingRemote = true;
      try {
        await _saveTombstones(prefs, _deletedTrackingKey, localTombstones);
        await store.applySyncedRecords(mergedLocal);
      } finally {
        _isApplyingRemote = false;
      }
    }
  }

  Future<void> _syncWorkspaceDocs(
    CloudSyncBackend backend,
    String userId,
    SharedPreferences prefs,
  ) async {
    await Future.wait([
      MetalsStore.instance.ensureLoaded(),
      OffcutsStore.instance.ensureLoaded(),
      HardwareKitsStore.instance.ensureLoaded(),
      SettingsService.loadAllSettings(),
    ]);

    final remoteList = await backend.fetchWorkspaceDocs(userId);
    final remoteMap = <String, CloudWorkspaceDoc>{
      for (final d in remoteList) d.docKey: d,
    };

    final localPayloads = <String, Map<String, dynamic>>{
      docKeyMetals: MetalsStore.instance.exportForSync(),
      docKeySettings: SettingsService.exportForSync(),
      docKeyOffcuts: OffcutsStore.instance.exportForSync(),
      docKeyHardwareKits: HardwareKitsStore.instance.exportForSync(),
    };

    final toPush = <CloudWorkspaceDoc>[];

    for (final entry in localPayloads.entries) {
      final key = entry.key;
      final localPayload = entry.value;
      final localTs = await _getLocalDocUpdatedAt(prefs, key);
      final remote = remoteMap[key];

      if (remote == null) {
        // Cloud has no copy yet -> upload local data safely (never lose local edits!)
        final pushTs = localTs ?? DateTime.now().toUtc();
        toPush.add(
          CloudWorkspaceDoc(
            docKey: key,
            payload: localPayload,
            updatedAt: pushTs,
          ),
        );
        if (localTs == null) {
          await _setLocalDocUpdatedAt(prefs, key, pushTs);
        }
        continue;
      }

      final remoteTs = remote.updatedAt.toUtc();
      if (localTs == null || remoteTs.isAfter(localTs)) {
        // Remote is newer (or this device hasn't customized it yet) -> apply remote
        _isApplyingRemote = true;
        try {
          switch (key) {
            case docKeyMetals:
              await MetalsStore.instance.applyFromSync(remote.payload);
            case docKeySettings:
              await SettingsService.applyFromSync(remote.payload);
            case docKeyOffcuts:
              await OffcutsStore.instance.applyFromSync(remote.payload);
            case docKeyHardwareKits:
              await HardwareKitsStore.instance.applyFromSync(remote.payload);
          }
          await _setLocalDocUpdatedAt(prefs, key, remoteTs);
        } finally {
          _isApplyingRemote = false;
        }
      } else if (localTs.isAfter(remoteTs)) {
        // Local is strictly newer -> upload
        toPush.add(
          CloudWorkspaceDoc(
            docKey: key,
            payload: localPayload,
            updatedAt: localTs,
          ),
        );
      }
    }

    if (toPush.isNotEmpty) {
      await backend.upsertWorkspaceDocs(userId, toPush);
    }
  }

  static bool _isOfflineError(Object error) {
    if (error is SocketException || error is TimeoutException) {
      return true;
    }
    final msg = error.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network is unreachable') ||
        msg.contains('connection refused') ||
        msg.contains('clientexception') ||
        msg.contains('xmlhttprequest') ||
        msg.contains('failed to fetch') ||
        msg.contains('timed out');
  }

  static String _friendlySyncError(Object error) {
    final raw = error.toString();
    final lower = raw.toLowerCase();
    if (lower.contains('relation') && lower.contains('does not exist') ||
        lower.contains('pgrst205') ||
        lower.contains('could not find the table')) {
      return 'Supabase lentelės dar nesukurtos. Paleiskite SQL skriptą Supabase SQL Editor.';
    }
    return raw.length > 180 ? '${raw.substring(0, 180)}…' : raw;
  }
}
