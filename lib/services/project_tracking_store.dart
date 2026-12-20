import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/estimate.dart';
import '../models/metal_item.dart';
import '../models/project_tracking.dart';
import 'settings_service.dart';
import 'supabase_sync_service.dart';

/// Local-only persistence store for internal "Planas vs. Faktas" time & profit tracking.
/// Kept completely isolated from client PDF proposal generation.
class ProjectTrackingStore {
  ProjectTrackingStore._();

  static final ProjectTrackingStore instance = ProjectTrackingStore._();

  static const String _storageKey = 'kalvio_samata_project_tracking_v1';

  final ValueNotifier<int> changes = ValueNotifier<int>(0);
  final Map<String, ProjectTracking> _records = {};
  bool _loaded = false;

  void resetForTest() {
    _records.clear();
    _loaded = false;
  }

  Future<void> ensureLoaded() async {
    if (_loaded) {
      return;
    }
    await reload();
  }

  Future<void> reload() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    _records.clear();

    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          for (final entry in decoded.entries) {
            if (entry.value is Map<String, dynamic>) {
              final rec = ProjectTracking.fromJson(
                entry.value as Map<String, dynamic>,
              );
              if (rec.estimateId.isNotEmpty) {
                _records[rec.estimateId] = rec;
              }
            }
          }
        }
      } catch (_) {
        // Ignore corrupted JSON and start clean
      }
    }
    _loaded = true;
    changes.value++;
  }

  ProjectTracking? getForEstimate(String estimateId) {
    return _records[estimateId];
  }

  /// Pure raw metal cost (tubes, bars, strips, sheets — excluding piece-priced
  /// forged ornaments & hardware) used as the base for `% nuo gryno metalo`.
  static double computePureMetalCostEur(Estimate estimate) {
    final pure = estimate.metals
        .where((line) => line.metalUnit != MetalUnit.piece)
        .fold<double>(0.0, (sum, line) => sum + line.costEur);
    return pure > 0 ? pure : estimate.baseMetalCostEur;
  }

  /// Creates an initial [ProjectTracking] pre-filled from [estimate] and workshop [settings],
  /// or returns the already-saved tracking record for [estimate.id].
  ProjectTracking getOrCreateForEstimate(
    Estimate estimate,
    AiSettings settings,
  ) {
    final existing = _records[estimate.id];
    if (existing != null) {
      return existing;
    }

    final materialsAndCoatings = estimate.totalMetalCostEur +
        estimate.galvanizingCostEur +
        estimate.paintPrimerCost;
    final pureMetal = computePureMetalCostEur(estimate);
    final plannedLabor = estimate.laborCost > 0
        ? estimate.laborCost
        : estimate.clientManufacturingAndLaborCostEur;

    return ProjectTracking(
      estimateId: estimate.id,
      status: ProjectStatus.notStarted,
      clientPriceEur: estimate.finalTotalEur,
      materialsCostEur: materialsAndCoatings,
      pureMetalCostEur: pureMetal,
      overheadMode: settings.defaultOverheadMode,
      overheadPercent: settings.defaultOverheadPercent,
      overheadPerHourEur: settings.defaultOverheadPerHourEur,
      fuelExtraCostEur: 0.0,
      targetHourlyRateEur: settings.targetHourlyRateEur,
      plannedLaborCostEur: plannedLabor,
    );
  }

  Future<void> upsert(ProjectTracking tracking) async {
    await ensureLoaded();
    if (tracking.estimateId.isEmpty) {
      return;
    }
    final stamped = tracking.updatedAt != null
        ? tracking
        : tracking.copyWith(updatedAt: DateTime.now());
    _records[stamped.estimateId] = stamped;
    await _persist();
    changes.value++;
    unawaited(
      SupabaseSyncService.instance.clearTrackingDeleted(stamped.estimateId),
    );
    SupabaseSyncService.instance.notifyLocalChange();
  }

  Future<void> deleteForEstimate(String estimateId) async {
    await ensureLoaded();
    if (_records.remove(estimateId) != null) {
      await _persist();
      changes.value++;
      unawaited(SupabaseSyncService.instance.recordTrackingDeleted(estimateId));
    }
  }

  Map<String, ProjectTracking> exportAllRecords() =>
      Map<String, ProjectTracking>.from(_records);

  Future<void> applySyncedRecords(Map<String, ProjectTracking> merged) async {
    await ensureLoaded();
    _records
      ..clear()
      ..addAll(merged);
    await _persist();
    changes.value++;
  }

  /// Finds the primary active project for the quick top banner on Sąmata screen:
  /// prioritizes a project with an actively running timer, otherwise the most
  /// recently updated `inProgress` project.
  ({Estimate estimate, ProjectTracking tracking})? findActiveProject(
    List<Estimate> estimates,
  ) {
    ({Estimate estimate, ProjectTracking tracking})? runningMatch;
    ({Estimate estimate, ProjectTracking tracking})? inProgressMatch;

    for (final est in estimates) {
      final rec = _records[est.id];
      if (rec == null) {
        continue;
      }
      if (rec.isTimerRunning) {
        runningMatch ??= (estimate: est, tracking: rec);
      } else if (rec.status == ProjectStatus.inProgress) {
        if (inProgressMatch == null) {
          inProgressMatch = (estimate: est, tracking: rec);
        } else {
          final prevUpdated = inProgressMatch.tracking.updatedAt ??
              inProgressMatch.estimate.updatedAt;
          final currUpdated = rec.updatedAt ?? est.updatedAt;
          if (currUpdated.isAfter(prevUpdated)) {
            inProgressMatch = (estimate: est, tracking: rec);
          }
        }
      }
    }

    return runningMatch ?? inProgressMatch;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final map = <String, dynamic>{
      for (final entry in _records.entries) entry.key: entry.value.toJson(),
    };
    await prefs.setString(_storageKey, jsonEncode(map));
  }
}
