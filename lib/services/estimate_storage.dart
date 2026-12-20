import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/estimate.dart';
import 'supabase_sync_service.dart';

class EstimateStorage {
  static const String _storageKey = 'kalvio_samata_estimates_v1';

  /// Broadcasts whenever estimates are added, updated, or deleted from any screen.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  Future<List<Estimate>> loadEstimates() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) {
      return [];
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return [];
      }
      final estimates = decoded
          .whereType<Map<String, dynamic>>()
          .map(Estimate.fromJson)
          .toList();
      estimates.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return estimates;
    } catch (_) {
      return [];
    }
  }

  Future<void> saveEstimates(List<Estimate> estimates) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(estimates.map((e) => e.toJson()).toList());
    await prefs.setString(_storageKey, encoded);
  }

  Future<List<Estimate>> upsertEstimate(Estimate estimate) async {
    final current = await loadEstimates();
    final index = current.indexWhere((e) => e.id == estimate.id);
    if (index >= 0) {
      current[index] = estimate;
    } else {
      current.insert(0, estimate);
    }
    current.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    await saveEstimates(current);
    changes.value++;
    unawaited(SupabaseSyncService.instance.clearEstimateDeleted(estimate.id));
    SupabaseSyncService.instance.notifyLocalChange();
    return current;
  }

  Future<List<Estimate>> deleteEstimate(String id) async {
    final current = await loadEstimates();
    current.removeWhere((e) => e.id == id);
    await saveEstimates(current);
    changes.value++;
    unawaited(SupabaseSyncService.instance.recordEstimateDeleted(id));
    return current;
  }

  /// Applies merged estimates pulled from Supabase without re-triggering push.
  Future<void> applySyncedEstimates(List<Estimate> merged) async {
    await saveEstimates(merged);
    changes.value++;
  }
}
