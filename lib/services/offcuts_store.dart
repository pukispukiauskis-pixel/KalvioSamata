import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/offcut_item.dart';
import 'supabase_sync_service.dart';

class OffcutsStore extends ChangeNotifier {
  OffcutsStore._();

  static final OffcutsStore instance = OffcutsStore._();

  static const String _storageKey = 'kalvio_samata_offcuts_warehouse_v1';

  List<OffcutItem> _items = [];
  bool _loaded = false;
  Future<void>? _loadFuture;

  bool get isLoaded => _loaded;

  List<OffcutItem> get items => List<OffcutItem>.unmodifiable(_items);

  int get totalPieces => _items.fold<int>(0, (sum, item) => sum + item.quantity);

  double get totalMeters =>
      _items.fold<double>(0.0, (sum, item) => sum + item.totalLengthMeters);

  Future<void> ensureLoaded() {
    if (_loaded) {
      return Future<void>.value();
    }
    _loadFuture ??= _loadFromPrefs();
    return _loadFuture!;
  }

  Future<void> reload() async {
    _loaded = false;
    _loadFuture = null;
    await ensureLoaded();
  }

  Future<void> _loadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as List<dynamic>;
        _items = decoded
            .whereType<Map<String, dynamic>>()
            .map(OffcutItem.fromJson)
            .where((item) => item.lengthMeters > 0.01 && item.quantity > 0)
            .toList();
        _sortItems();
      } catch (_) {
        _items = [];
      }
    } else {
      _items = [];
    }
    _loaded = true;
    notifyListeners();
  }

  void _sortItems() {
    _items.sort((a, b) {
      final nameCmp =
          a.metalName.toLowerCase().compareTo(b.metalName.toLowerCase());
      if (nameCmp != 0) {
        return nameCmp;
      }
      return b.lengthMeters.compareTo(a.lengthMeters);
    });
  }

  Future<void> _saveToPrefs({bool notifySync = true}) async {
    _sortItems();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode(_items.map((item) => item.toJson()).toList()),
    );
    if (notifySync) {
      unawaited(
        SupabaseSyncService.instance
            .recordLocalDocUpdated(SupabaseSyncService.docKeyOffcuts),
      );
    }
  }

  Map<String, dynamic> exportForSync() {
    return {
      'items': _items.map((item) => item.toJson()).toList(),
    };
  }

  Future<void> applyFromSync(Map<String, dynamic> payload) async {
    final rawItems = payload['items'] as List<dynamic>? ?? const [];
    _items = rawItems
        .whereType<Map<String, dynamic>>()
        .map(OffcutItem.fromJson)
        .where((item) => item.lengthMeters > 0.01 && item.quantity > 0)
        .toList();
    _loaded = true;
    await _saveToPrefs(notifySync: false);
    notifyListeners();
  }

  /// Adds an offcut to the warehouse. If an offcut of the same metal and matching
  /// length (within 5 mm) already exists, merges by incrementing its quantity.
  Future<OffcutItem> addOffcut({
    required String metalId,
    required String metalName,
    required double lengthMeters,
    int quantity = 1,
  }) async {
    await ensureLoaded();
    final roundedLen = (lengthMeters.clamp(0.05, 24.0) * 1000).round() / 1000.0;
    final safeQty = quantity.clamp(1, 999);
    final cleanName = metalName.trim().isNotEmpty ? metalName.trim() : 'Metalas';

    final matchIndex = _items.indexWhere(
      (item) =>
          (item.metalId == metalId ||
              item.metalName.toLowerCase() == cleanName.toLowerCase()) &&
          (item.lengthMeters - roundedLen).abs() <= 0.005,
    );

    late final OffcutItem result;
    if (matchIndex >= 0) {
      final existing = _items[matchIndex];
      result = existing.copyWith(
        quantity: (existing.quantity + safeQty).clamp(1, 999),
      );
      _items[matchIndex] = result;
    } else {
      result = OffcutItem(
        id: 'offcut_${DateTime.now().microsecondsSinceEpoch}',
        metalId: metalId,
        metalName: cleanName,
        lengthMeters: roundedLen,
        quantity: safeQty,
        createdAt: DateTime.now(),
      );
      _items.add(result);
    }

    await _saveToPrefs();
    notifyListeners();
    return result;
  }

  Future<void> updateQuantity(String offcutId, int nextQuantity) async {
    await ensureLoaded();
    final index = _items.indexWhere((item) => item.id == offcutId);
    if (index < 0) {
      return;
    }
    if (nextQuantity <= 0) {
      _items.removeAt(index);
    } else {
      _items[index] = _items[index].copyWith(
        quantity: nextQuantity.clamp(1, 999),
      );
    }
    await _saveToPrefs();
    notifyListeners();
  }

  Future<void> decrementOrRemove(String offcutId, {int count = 1}) async {
    await ensureLoaded();
    final index = _items.indexWhere((item) => item.id == offcutId);
    if (index < 0) {
      return;
    }
    final nextQty = _items[index].quantity - count;
    if (nextQty <= 0) {
      _items.removeAt(index);
    } else {
      _items[index] = _items[index].copyWith(quantity: nextQty);
    }
    await _saveToPrefs();
    notifyListeners();
  }

  Future<void> removeOffcut(String offcutId) async {
    await ensureLoaded();
    _items.removeWhere((item) => item.id == offcutId);
    await _saveToPrefs();
    notifyListeners();
  }

  List<OffcutItem> matchingOffcuts({
    required String metalId,
    required String metalName,
  }) {
    final normName = metalName.trim().toLowerCase();
    return _items
        .where(
          (item) =>
              item.quantity > 0 &&
              (item.metalId == metalId ||
                  (normName.isNotEmpty &&
                      item.metalName.trim().toLowerCase() == normName)),
        )
        .toList();
  }

  @visibleForTesting
  void resetForTest() {
    _items = [];
    _loaded = false;
    _loadFuture = null;
  }
}
