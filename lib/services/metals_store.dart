import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/metals_catalog.dart';
import '../models/metal_item.dart';
import 'supabase_sync_service.dart';

class MetalsStore extends ChangeNotifier {
  MetalsStore._();

  static final MetalsStore instance = MetalsStore._();

  static const String _metalsKey = 'kalvio_samata_metals_v1';
  static const String _basePriceKey = 'kalvio_samata_base_price_per_kg_v1';
  static const String _deletedDefaultsKey =
      'kalvio_samata_deleted_default_metal_ids_v1';

  List<MetalItem> _items = List<MetalItem>.from(MetalsCatalog.defaultItems);
  double _basePricePerKg = MetalsCatalog.defaultBasePricePerKg;
  Set<String> _deletedDefaultIds = {};
  bool _isLoaded = false;

  List<MetalItem> get items => List<MetalItem>.unmodifiable(_items);
  double get basePricePerKg => _basePricePerKg;
  bool get isLoaded => _isLoaded;

  double unitPriceOf(MetalItem item) =>
      item.effectiveUnitPrice(_basePricePerKg);

  double pricePerKgOf(MetalItem item) =>
      item.effectivePricePerKg(_basePricePerKg);

  MetalItem? findById(String id) {
    for (final item in _items) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }

  Future<void> ensureLoaded() async {
    if (_isLoaded) {
      return;
    }
    await reload();
  }

  Future<void> reload() async {
    final prefs = await SharedPreferences.getInstance();

    final savedBasePrice = prefs.getDouble(_basePriceKey);
    if (savedBasePrice != null && savedBasePrice >= 0) {
      _basePricePerKg = savedBasePrice;
    } else {
      _basePricePerKg = MetalsCatalog.defaultBasePricePerKg;
    }

    final savedDeleted = prefs.getStringList(_deletedDefaultsKey);
    _deletedDefaultIds = savedDeleted != null ? savedDeleted.toSet() : {};

    final rawMetals = prefs.getString(_metalsKey);
    if (rawMetals == null || rawMetals.isEmpty) {
      _items = List<MetalItem>.from(MetalsCatalog.defaultItems);
      _isLoaded = true;
      await _persist(prefs);
      notifyListeners();
      return;
    }

    try {
      final decoded = jsonDecode(rawMetals);
      if (decoded is! List) {
        _items = List<MetalItem>.from(MetalsCatalog.defaultItems);
        _isLoaded = true;
        await _persist(prefs);
        notifyListeners();
        return;
      }

      final loaded = decoded
          .whereType<Map<String, dynamic>>()
          .map(MetalItem.fromJson)
          .where((item) => item.id.isNotEmpty && item.name.isNotEmpty)
          .toList();

      // Gently merge any missing default items without overwriting user edits
      // or resurrecting explicitly deleted default items.
      final existingIds = loaded.map((item) => item.id).toSet();
      bool mergedAny = false;
      for (final defaultItem in MetalsCatalog.defaultItems) {
        if (!existingIds.contains(defaultItem.id) &&
            !_deletedDefaultIds.contains(defaultItem.id)) {
          loaded.add(defaultItem);
          mergedAny = true;
        }
      }

      _items = loaded;
      _isLoaded = true;
      if (mergedAny) {
        await _persist(prefs);
      }
      notifyListeners();
    } catch (_) {
      _items = List<MetalItem>.from(MetalsCatalog.defaultItems);
      _isLoaded = true;
      await _persist(prefs);
      notifyListeners();
    }
  }

  Future<void> setBasePricePerKg(double value) async {
    final sanitized = value < 0 ? 0.0 : value;
    _basePricePerKg = sanitized;
    _isLoaded = true;
    final prefs = await SharedPreferences.getInstance();
    await _persist(prefs);
    notifyListeners();
    unawaited(
      SupabaseSyncService.instance
          .recordLocalDocUpdated(SupabaseSyncService.docKeyMetals),
    );
  }

  Future<void> upsertMetal(MetalItem item) async {
    await ensureLoaded();
    final index = _items.indexWhere((existing) => existing.id == item.id);
    if (index >= 0) {
      _items[index] = item;
    } else {
      _items.insert(0, item);
    }
    _deletedDefaultIds.remove(item.id);
    final prefs = await SharedPreferences.getInstance();
    await _persist(prefs);
    notifyListeners();
    unawaited(
      SupabaseSyncService.instance
          .recordLocalDocUpdated(SupabaseSyncService.docKeyMetals),
    );
  }

  Future<void> deleteMetal(String id) async {
    await ensureLoaded();
    _items.removeWhere((item) => item.id == id);
    if (MetalsCatalog.defaultIds.contains(id)) {
      _deletedDefaultIds.add(id);
    }
    final prefs = await SharedPreferences.getInstance();
    await _persist(prefs);
    notifyListeners();
    unawaited(
      SupabaseSyncService.instance
          .recordLocalDocUpdated(SupabaseSyncService.docKeyMetals),
    );
  }

  Map<String, dynamic> exportForSync() {
    return {
      'basePricePerKg': _basePricePerKg,
      'items': _items.map((item) => item.toJson()).toList(),
      'deletedDefaultIds': _deletedDefaultIds.toList(),
    };
  }

  Future<void> applyFromSync(Map<String, dynamic> payload) async {
    final rawBase = (payload['basePricePerKg'] as num?)?.toDouble();
    if (rawBase != null && rawBase >= 0) {
      _basePricePerKg = rawBase;
    }
    final rawDeleted = payload['deletedDefaultIds'] as List<dynamic>?;
    if (rawDeleted != null) {
      _deletedDefaultIds = rawDeleted.map((e) => e.toString()).toSet();
    }
    final rawItems = payload['items'] as List<dynamic>?;
    if (rawItems != null) {
      final parsed = rawItems
          .whereType<Map<String, dynamic>>()
          .map(MetalItem.fromJson)
          .where((item) => item.id.isNotEmpty && item.name.isNotEmpty)
          .toList();
      if (parsed.isNotEmpty) {
        _items = parsed;
      }
    }
    _isLoaded = true;
    final prefs = await SharedPreferences.getInstance();
    await _persist(prefs);
    notifyListeners();
  }

  Future<void> _persist(SharedPreferences prefs) async {
    await prefs.setDouble(_basePriceKey, _basePricePerKg);
    await prefs.setString(
      _metalsKey,
      jsonEncode(_items.map((item) => item.toJson()).toList()),
    );
    await prefs.setStringList(
      _deletedDefaultsKey,
      _deletedDefaultIds.toList(),
    );
  }

  @visibleForTesting
  void resetForTest() {
    _items = List<MetalItem>.from(MetalsCatalog.defaultItems);
    _basePricePerKg = MetalsCatalog.defaultBasePricePerKg;
    _deletedDefaultIds = {};
    _isLoaded = false;
  }
}
