import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/hardware_kit.dart';
import 'supabase_sync_service.dart';

class HardwareKitsStore extends ChangeNotifier {
  HardwareKitsStore._();

  static final HardwareKitsStore instance = HardwareKitsStore._();

  static const String _storageKey = 'kalvio_samata_hardware_kits_v1';

  static const List<HardwareKit> defaultKits = [
    HardwareKit(
      id: 'kit_double_gate',
      name: 'Dvivėrių vartų komplektas',
      items: [
        HardwareKitItem(
          id: 'dg_hinges',
          name: 'Reguliuojami vyriai',
          quantity: 4,
          unitLabel: 'vnt.',
          unitPriceEur: 9.0,
          weightPerUnitKg: 0.60,
        ),
        HardwareKitItem(
          id: 'dg_lock',
          name: 'Spyna su rankena ir cilindru',
          quantity: 1,
          unitLabel: 'kompl.',
          unitPriceEur: 48.0,
          weightPerUnitKg: 1.50,
        ),
        HardwareKitItem(
          id: 'dg_drop_bolt',
          name: 'Apatinis skląstis',
          quantity: 1,
          unitLabel: 'vnt.',
          unitPriceEur: 14.0,
          weightPerUnitKg: 0.80,
        ),
        HardwareKitItem(
          id: 'dg_center_stop',
          name: 'Centrinė atrama',
          quantity: 1,
          unitLabel: 'vnt.',
          unitPriceEur: 16.0,
          weightPerUnitKg: 0.90,
        ),
      ],
    ),
    HardwareKit(
      id: 'kit_wicket_gate',
      name: 'Vartelių komplektas',
      items: [
        HardwareKitItem(
          id: 'wg_hinges',
          name: 'Reguliuojami vyriai',
          quantity: 2,
          unitLabel: 'vnt.',
          unitPriceEur: 9.0,
          weightPerUnitKg: 0.60,
        ),
        HardwareKitItem(
          id: 'wg_lock',
          name: 'Spyna su rankena ir cilindru',
          quantity: 1,
          unitLabel: 'kompl.',
          unitPriceEur: 48.0,
          weightPerUnitKg: 1.50,
        ),
        HardwareKitItem(
          id: 'wg_strike',
          name: 'Atsakomoji spynos dalis',
          quantity: 1,
          unitLabel: 'vnt.',
          unitPriceEur: 12.0,
          weightPerUnitKg: 0.40,
        ),
      ],
    ),
    HardwareKit(
      id: 'kit_sliding_400',
      name: 'Stumdomų vartų komplektas (400 kg)',
      items: [
        HardwareKitItem(
          id: 'sg_rail_6m',
          name: 'Gembė 6 m',
          quantity: 1,
          unitLabel: 'vnt.',
          unitPriceEur: 85.0,
          weightPerUnitKg: 40.80,
        ),
        HardwareKitItem(
          id: 'sg_carriages',
          name: 'Vežimėliai',
          quantity: 2,
          unitLabel: 'vnt.',
          unitPriceEur: 45.0,
          weightPerUnitKg: 4.50,
        ),
        HardwareKitItem(
          id: 'sg_end_roller',
          name: 'Galinis ratukas',
          quantity: 1,
          unitLabel: 'vnt.',
          unitPriceEur: 18.0,
          weightPerUnitKg: 1.10,
        ),
        HardwareKitItem(
          id: 'sg_catchers',
          name: 'Apatinė ir viršutinė gaudyklės',
          quantity: 1,
          unitLabel: 'kompl.',
          unitPriceEur: 22.0,
          weightPerUnitKg: 1.20,
        ),
        HardwareKitItem(
          id: 'sg_top_guide',
          name: 'Viršutinis laikiklis su ratukais',
          quantity: 1,
          unitLabel: 'vnt.',
          unitPriceEur: 16.0,
          weightPerUnitKg: 0.80,
        ),
      ],
    ),
  ];

  List<HardwareKit> _kits = List<HardwareKit>.from(defaultKits);
  bool _loaded = false;
  Future<void>? _loadFuture;

  bool get isLoaded => _loaded;

  List<HardwareKit> get kits => List<HardwareKit>.unmodifiable(_kits);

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
        final parsed = decoded
            .whereType<Map<String, dynamic>>()
            .map(HardwareKit.fromJson)
            .where((kit) => kit.name.trim().isNotEmpty)
            .toList();
        if (parsed.isNotEmpty) {
          _kits = parsed;
        } else {
          _kits = List<HardwareKit>.from(defaultKits);
        }
      } catch (_) {
        _kits = List<HardwareKit>.from(defaultKits);
      }
    } else {
      _kits = List<HardwareKit>.from(defaultKits);
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _saveToPrefs({bool notifySync = true}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode(_kits.map((kit) => kit.toJson()).toList()),
    );
    if (notifySync) {
      unawaited(
        SupabaseSyncService.instance
            .recordLocalDocUpdated(SupabaseSyncService.docKeyHardwareKits),
      );
    }
  }

  Map<String, dynamic> exportForSync() {
    return {
      'kits': _kits.map((kit) => kit.toJson()).toList(),
    };
  }

  Future<void> applyFromSync(Map<String, dynamic> payload) async {
    final rawKits = payload['kits'] as List<dynamic>? ?? const [];
    final parsed = rawKits
        .whereType<Map<String, dynamic>>()
        .map(HardwareKit.fromJson)
        .where((kit) => kit.name.trim().isNotEmpty)
        .toList();
    if (parsed.isNotEmpty) {
      _kits = parsed;
    }
    _loaded = true;
    await _saveToPrefs(notifySync: false);
    notifyListeners();
  }

  Future<void> upsertKit(HardwareKit kit) async {
    await ensureLoaded();
    final idx = _kits.indexWhere((k) => k.id == kit.id);
    if (idx >= 0) {
      _kits[idx] = kit;
    } else {
      _kits.add(kit);
    }
    await _saveToPrefs();
    notifyListeners();
  }

  Future<void> deleteKit(String kitId) async {
    await ensureLoaded();
    _kits.removeWhere((k) => k.id == kitId);
    await _saveToPrefs();
    notifyListeners();
  }

  @visibleForTesting
  void resetForTest() {
    _kits = List<HardwareKit>.from(defaultKits);
    _loaded = false;
    _loadFuture = null;
  }
}
