import 'dart:async';

import 'package:flutter/material.dart';

import '../models/estimate.dart';
import '../models/project_tracking.dart';
import '../services/cutting_optimizer.dart';
import '../services/project_tracking_store.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/responsive.dart';
import '../widgets/app_version_badge.dart';

class PlanasVsFaktasScreen extends StatefulWidget {
  const PlanasVsFaktasScreen({
    super.key,
    required this.estimate,
  });

  final Estimate estimate;

  @override
  State<PlanasVsFaktasScreen> createState() => _PlanasVsFaktasScreenState();
}

class _PlanasVsFaktasScreenState extends State<PlanasVsFaktasScreen> {
  final ProjectTrackingStore _store = ProjectTrackingStore.instance;

  late ProjectTracking _tracking;
  bool _isLoading = true;
  Timer? _ticker;
  DateTime _now = DateTime.now();

  late final TextEditingController _clientPriceController;
  late final TextEditingController _materialsCostController;
  late final TextEditingController _overheadRateController;
  late final TextEditingController _fuelExtraController;

  @override
  void initState() {
    super.initState();
    _clientPriceController = TextEditingController();
    _materialsCostController = TextEditingController();
    _overheadRateController = TextEditingController();
    _fuelExtraController = TextEditingController();
    _initTracking();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _clientPriceController.dispose();
    _materialsCostController.dispose();
    _overheadRateController.dispose();
    _fuelExtraController.dispose();
    super.dispose();
  }

  Future<void> _initTracking() async {
    await _store.ensureLoaded();
    final settings = await SettingsService.loadAllSettings();
    final record = _store.getOrCreateForEstimate(widget.estimate, settings);

    if (!mounted) {
      return;
    }

    _tracking = record;
    _clientPriceController.text = formatDecimal(record.clientPriceEur);
    _materialsCostController.text = formatDecimal(record.materialsCostEur);
    _overheadRateController.text = _formatOverheadInput(record);
    _fuelExtraController.text = record.fuelExtraCostEur > 0
        ? formatDecimal(record.fuelExtraCostEur)
        : '0';
    _now = DateTime.now();

    setState(() {
      _isLoading = false;
    });
    _syncTicker();
  }

  String _formatOverheadInput(ProjectTracking rec) {
    return rec.overheadMode == OverheadMode.percentOfMetal
        ? formatCompactNumber(rec.overheadPercent)
        : formatDecimal(rec.overheadPerHourEur);
  }

  void _syncTicker() {
    if (_tracking.isTimerRunning) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) {
          return;
        }
        setState(() {
          _now = DateTime.now();
        });
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  void _updateAndAutoSave(ProjectTracking next) {
    setState(() {
      _tracking = next;
      _now = DateTime.now();
    });
    _syncTicker();
    unawaited(_store.upsert(next));
  }

  void _toggleTimer() {
    final now = DateTime.now();
    final next = _tracking.isTimerRunning
        ? _tracking.pauseTimer(now)
        : _tracking.startTimer(now);
    _updateAndAutoSave(next);
  }

  void _addQuickHours(int hours) {
    final now = DateTime.now();
    _updateAndAutoSave(
      _tracking.addSeconds(_tracking.activeBucket, hours * 3600, now),
    );
  }

  void _adjustBucketHalfHour(TimeBucket bucket, int deltaHalfHours) {
    final now = DateTime.now();
    _updateAndAutoSave(
      _tracking.addSeconds(bucket, deltaHalfHours * 1800, now),
    );
  }

  void _selectBucket(TimeBucket bucket) {
    final now = DateTime.now();
    _updateAndAutoSave(_tracking.selectBucket(bucket, now));
  }

  Future<void> _editBucketHoursDialog(TimeBucket bucket) async {
    final now = DateTime.now();
    final currentHours = _tracking.liveSecondsFor(bucket, now) / 3600.0;
    final ctrl = TextEditingController(
      text: formatDecimal(currentHours, decimals: 1),
    );

    final entered = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(bucket.label),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Tikslus laikas (val.)',
            suffixText: 'val.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Atšaukti'),
          ),
          FilledButton(
            onPressed: () {
              final val = parseNonNegativeDouble(ctrl.text, fallback: -1);
              if (val < 0) {
                return;
              }
              Navigator.of(context).pop(val);
            },
            child: const Text('Išsaugoti'),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (entered == null || !mounted) {
      return;
    }

    final saveNow = DateTime.now();
    // If timer was running on this bucket, commit/pause first to avoid double counting.
    final base = (_tracking.isTimerRunning && _tracking.activeBucket == bucket)
        ? _tracking.pauseTimer(saveNow)
        : _tracking;
    final seconds = (entered * 3600).round();
    final nextStatus = base.status == ProjectStatus.completed
        ? ProjectStatus.completed
        : ProjectStatus.inProgress;
    final next = bucket == TimeBucket.production
        ? base.copyWith(
            productionSeconds: seconds,
            status: nextStatus,
            updatedAt: saveNow,
          )
        : base.copyWith(
            installationSeconds: seconds,
            status: nextStatus,
            updatedAt: saveNow,
          );
    _updateAndAutoSave(next);
  }

  void _toggleOverheadMode() {
    final nextMode = _tracking.overheadMode.toggled;
    final next = _tracking.copyWith(
      overheadMode: nextMode,
      updatedAt: DateTime.now(),
    );
    _overheadRateController.text = _formatOverheadInput(next);
    _updateAndAutoSave(next);
  }

  void _onClientPriceChanged(String raw) {
    final val = parseNonNegativeDouble(raw, fallback: 0.0);
    _updateAndAutoSave(
      _tracking.copyWith(clientPriceEur: val, updatedAt: DateTime.now()),
    );
  }

  void _onMaterialsCostChanged(String raw) {
    final val = parseNonNegativeDouble(raw, fallback: 0.0);
    _updateAndAutoSave(
      _tracking.copyWith(materialsCostEur: val, updatedAt: DateTime.now()),
    );
  }

  void _onOverheadRateChanged(String raw) {
    final val = parseNonNegativeDouble(raw, fallback: 0.0);
    if (_tracking.overheadMode == OverheadMode.percentOfMetal) {
      _updateAndAutoSave(
        _tracking.copyWith(
          overheadPercent: val.clamp(0.0, 100.0),
          updatedAt: DateTime.now(),
        ),
      );
    } else {
      _updateAndAutoSave(
        _tracking.copyWith(
          overheadPerHourEur: val.clamp(0.0, 500.0),
          updatedAt: DateTime.now(),
        ),
      );
    }
  }

  void _onFuelExtraChanged(String raw) {
    final val = parseNonNegativeDouble(raw, fallback: 0.0);
    _updateAndAutoSave(
      _tracking.copyWith(fuelExtraCostEur: val, updatedAt: DateTime.now()),
    );
  }

  Future<void> _completeProject() async {
    final now = DateTime.now();
    final completed = _tracking.complete(now);
    _updateAndAutoSave(completed);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Projektas užbaigtas ir rezultatas užfiksuotas istorijoje.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _reopenProject() {
    final now = DateTime.now();
    _updateAndAutoSave(
      _tracking.copyWith(
        status: ProjectStatus.inProgress,
        updatedAt: now,
      ),
    );
  }

  Color _tierColor(EarningsTier tier) => switch (tier) {
        EarningsTier.good => const Color(0xFF4ADE80),
        EarningsTier.warning => AppColors.accent,
        EarningsTier.bad => const Color(0xFFF87171),
        EarningsTier.unknown => AppColors.textSecondary,
      };

  Color _tierBorderColor(EarningsTier tier) => switch (tier) {
        EarningsTier.good => const Color(0xFF22C55E),
        EarningsTier.warning => AppColors.accent,
        EarningsTier.bad => const Color(0xFFEF4444),
        EarningsTier.unknown => AppColors.border,
      };

  Color _tierTintColor(EarningsTier tier) => switch (tier) {
        EarningsTier.good => const Color(0x1F22C55E),
        EarningsTier.warning => const Color(0x24F59E0B),
        EarningsTier.bad => const Color(0x24EF4444),
        EarningsTier.unknown => AppColors.surfaceElevated,
      };

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Planas vs. Faktas'),
          actions: const [AppVersionBadge()],
        ),
        body: const Center(
          child: CircularProgressIndicator(color: AppColors.accent),
        ),
      );
    }

    final t = _tracking;
    final now = _now;
    final dims = CuttingOptimizer.inferOpeningDimensions(widget.estimate);
    final dimsText = (dims.widthMeters != null && dims.heightMeters != null)
        ? '${formatCompactNumber(dims.widthMeters!)} × ${formatCompactNumber(dims.heightMeters!)} m'
        : null;

    final prodSec = t.liveProductionSeconds(now);
    final instSec = t.liveInstallationSeconds(now);
    final totalSec = prodSec + instSec;
    final totalHours = totalSec / 3600.0;
    final overheadEur = t.overheadCostEur(now);
    final netProfitEur = t.netProfitEur(now);
    final realRate = t.realHourlyRateEur(now);
    final tier = t.tier(now);
    final overrun = t.overrunHours(now);
    final suggestedAdd = t.suggestedLaborIncreaseEur(now);

    final int prodPct;
    final int instPct;
    if (totalSec > 0) {
      prodPct = ((prodSec / totalSec) * 100).round();
      instPct = 100 - prodPct;
    } else {
      prodPct = 0;
      instPct = 0;
    }

    final String statusChipText;
    if (realRate == null) {
      statusChipText = 'Įveskite laiką';
    } else if (tier == EarningsTier.good) {
      statusChipText = '✓ Tikslas pasiektas';
    } else if (t.plannedHours > 0 && overrun >= 0.05) {
      statusChipText =
          '⚠ Viršyta +${formatCompactNumber((overrun * 10).round() / 10.0)} val.';
    } else {
      statusChipText = '⚠ Žemiau tikslo';
    }

    final statusColor = switch (t.status) {
      ProjectStatus.inProgress => AppColors.accent,
      ProjectStatus.completed => const Color(0xFF4ADE80),
      ProjectStatus.notStarted => AppColors.textSecondary,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Planas vs. Faktas'),
        actions: const [AppVersionBadge()],
      ),
      body: SafeArea(
        child: DesktopCenteredBody(
          maxWidth: 900,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            // ---------------------------------------------------------------
            // 1. PROJEKTO KORTELĖ VIRŠUJE
            // ---------------------------------------------------------------
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          widget.estimate.title.isNotEmpty
                              ? widget.estimate.title
                              : 'Kalvystės projektas',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: statusColor.withValues(alpha: 0.6),
                          ),
                        ),
                        child: Text(
                          t.status.label,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: statusColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (dimsText != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Matmenys: $dimsText',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    'Tikslas: ${formatCompactNumber(t.targetHourlyRateEur)} €/val. · Laiko biudžetas: ${formatDecimal(t.plannedHours, decimals: 1)} val.',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // ---------------------------------------------------------------
            // 2. LAIKO APSKAITA
            // ---------------------------------------------------------------
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'LAIKO APSKAITA',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: AppColors.textSecondary,
                  ),
                ),
                Text(
                  t.isTimerRunning
                      ? 'Laikmatis veikia fone'
                      : 'Išsaugoma automatiškai',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: t.isTimerRunning
                        ? AppColors.accent
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Top control bar: ▶ Pradėti / ⏸ Pauzė (HH:MM:SS) + [+1 val.] [+4 val.] [+8 val.]
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: t.isTimerRunning ? AppColors.accent : AppColors.border,
                  width: t.isTimerRunning ? 1.4 : 1.0,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _toggleTimer,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: const Color(0xFF111317),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: Icon(
                            t.isTimerRunning
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 22,
                          ),
                          label: Text(
                            t.isTimerRunning
                                ? '⏸ Pauzė  ${formatDurationHms(t.runningSeconds(now))}'
                                : '▶ Pradėti',
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final hours in [1, 4, 8]) ...[
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _addQuickHours(hours),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.textPrimary,
                              backgroundColor: AppColors.surfaceElevated,
                              side: const BorderSide(color: AppColors.border),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            child: Text(
                              '+$hours val.',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        if (hours != 8) const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Exactly 2 equal-width time cards side by side
            Row(
              children: [
                Expanded(
                  child: _TimeBucketCard(
                    title: TimeBucket.production.label,
                    icon: Icons.construction_rounded,
                    seconds: prodSec,
                    isSelected: t.activeBucket == TimeBucket.production,
                    isRunningHere: t.isTimerRunning &&
                        t.activeBucket == TimeBucket.production,
                    accentColor: const Color(0xFF4ADE80),
                    onSelect: () => _selectBucket(TimeBucket.production),
                    onDecrement: () =>
                        _adjustBucketHalfHour(TimeBucket.production, -1),
                    onIncrement: () =>
                        _adjustBucketHalfHour(TimeBucket.production, 1),
                    onTapValue: () =>
                        _editBucketHoursDialog(TimeBucket.production),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _TimeBucketCard(
                    title: TimeBucket.installation.label,
                    icon: Icons.local_shipping_outlined,
                    seconds: instSec,
                    isSelected: t.activeBucket == TimeBucket.installation,
                    isRunningHere: t.isTimerRunning &&
                        t.activeBucket == TimeBucket.installation,
                    accentColor: AppColors.accent,
                    onSelect: () => _selectBucket(TimeBucket.installation),
                    onDecrement: () =>
                        _adjustBucketHalfHour(TimeBucket.installation, -1),
                    onIncrement: () =>
                        _adjustBucketHalfHour(TimeBucket.installation, 1),
                    onTapValue: () =>
                        _editBucketHoursDialog(TimeBucket.installation),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // ---------------------------------------------------------------
            // 3. PAJAMOS IR IŠLAIDOS (4 redaguojamos eilutės)
            // ---------------------------------------------------------------
            const Text(
              'PAJAMOS IR IŠLAIDOS',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  // Row 1: Kaina klientui (€)
                  _MoneyInputRow(
                    label: 'Kaina klientui',
                    subtitle: 'Iš sąmatos (galite koreguoti faktinę sumą)',
                    controller: _clientPriceController,
                    onChanged: _onClientPriceChanged,
                    highlightPositive: true,
                  ),
                  const Divider(color: AppColors.border, height: 20),

                  // Row 2: Metalas, furnitūra, dažymas (€)
                  _MoneyInputRow(
                    label: 'Metalas, furnitūra, dažymas',
                    subtitle: 'Medžiagos, cinkavimas, dažai ir furnitūra',
                    controller: _materialsCostController,
                    onChanged: _onMaterialsCostChanged,
                  ),
                  const Divider(color: AppColors.border, height: 20),

                  // Row 3: Dirbtuvių sąnaudos (swipe left/right OR tap to toggle % <-> €/val.)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragEnd: (details) {
                      final vx = details.primaryVelocity ?? 0.0;
                      if (vx.abs() >= 100.0) {
                        _toggleOverheadMode();
                      }
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Dirbtuvių sąnaudos',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    t.overheadMode ==
                                            OverheadMode.percentOfMetal
                                        ? 'Nuo gryno metalo (${formatDecimal(t.pureMetalCostEur)} €) · perbraukite režimui'
                                        : 'Pagal Gamybos val. (${formatDecimal(t.productionHours(now), decimals: 1)} val.) · perbraukite režimui',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${formatDecimal(overheadEur)} €',
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.accent,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            InkWell(
                              key: const Key('overhead_mode_toggle'),
                              onTap: _toggleOverheadMode,
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.accentSoft,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: AppColors.accent.withValues(
                                      alpha: 0.65,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.swap_horiz_rounded,
                                      size: 16,
                                      color: AppColors.accent,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      t.overheadMode ==
                                              OverheadMode.percentOfMetal
                                          ? '% nuo metalo'
                                          : '€/val. gamybos',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _overheadRateController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                textAlign: TextAlign.right,
                                onChanged: _onOverheadRateChanged,
                                decoration: InputDecoration(
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  suffixText: t.overheadMode.shortLabel,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(color: AppColors.border, height: 20),

                  // Row 4: Kuras ir papildomos išlaidos (€)
                  _MoneyInputRow(
                    label: 'Kuras ir papildomos išlaidos',
                    subtitle: 'Kelionė, tvirtinimo detalės ar nenumatytos išlaidos',
                    controller: _fuelExtraController,
                    onChanged: _onFuelExtraChanged,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // ---------------------------------------------------------------
            // 4. SUVESTINĖS KORTELĖ „TIKRASIS UŽDARBIS“
            // ---------------------------------------------------------------
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: _tierBorderColor(tier),
                  width: 1.6,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'TIKRASIS UŽDARBIS',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _tierTintColor(tier),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _tierBorderColor(tier).withValues(alpha: 0.6),
                          ),
                        ),
                        child: Text(
                          statusChipText,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: _tierColor(tier),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        flex: 6,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              realRate != null
                                  ? '${formatDecimal(realRate)} €/val.'
                                  : '— €/val.',
                              style: TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.5,
                                color: _tierColor(tier),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Grynasis pelnas: ${formatDecimal(netProfitEur, decimals: 0)} €',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'Planas: ${formatDecimal(t.plannedHours, decimals: 1)} val.',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            Text(
                              '(${formatDecimal(t.targetHourlyRateEur)} €/val.)',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Faktas: ${formatDecimal(totalHours, decimals: 1)} val.',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Two-color horizontal time distribution bar (Green = Production, Amber = Installation)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: SizedBox(
                      height: 10,
                      child: totalSec > 0
                          ? Row(
                              children: [
                                if (prodSec > 0)
                                  Expanded(
                                    flex: prodSec,
                                    child: Container(
                                      color: const Color(0xFF22C55E),
                                    ),
                                  ),
                                if (instSec > 0)
                                  Expanded(
                                    flex: instSec,
                                    child: Container(
                                      color: AppColors.accent,
                                    ),
                                  ),
                              ],
                            )
                          : Container(color: AppColors.surfaceElevated),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Gamyba $prodPct% · Montavimas $instPct%',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Text(
                        'Išlaidos: ${formatDecimal(t.totalExpensesEur(now), decimals: 0)} €',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Compact recommendation tip strip
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: _tierTintColor(tier),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _tierBorderColor(tier).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      realRate == null
                          ? '💡 Įjunkite laikmatį arba pridėkite valandas, kad matytumėte tikrąjį valandinį uždarbį.'
                          : (suggestedAdd > 0.5
                              ? '💡 Kitam panašiam gaminiui prie darbo kainos pridėk ~${suggestedAdd.round()} €'
                              : '✓ Kainodara tiksli – tikslinis ${formatCompactNumber(t.targetHourlyRateEur)} €/val. įkainis pasiektas!'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                        color: realRate == null
                            ? AppColors.textSecondary
                            : _tierColor(tier),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // ---------------------------------------------------------------
            // 5. APATINIS MYGTUKAS
            // ---------------------------------------------------------------
            if (t.status != ProjectStatus.completed)
              FilledButton.icon(
                onPressed: _completeProject,
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: const Text('Užbaigti projektą'),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x1A22C55E),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0x6622C55E)),
                    ),
                    child: const Text(
                      '✓ Projektas užbaigtas. Visi pakeitimai (papildomos valandos ar išlaidos) išsisaugo automatiškai.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF86EFAC),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _reopenProject,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.accent,
                      side: const BorderSide(color: AppColors.accent),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.replay_rounded, size: 18),
                    label: const Text(
                      'Grąžinti į vykdomus',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
          ],
          ),
        ),
      ),
    );
  }
}

class _TimeBucketCard extends StatelessWidget {
  const _TimeBucketCard({
    required this.title,
    required this.icon,
    required this.seconds,
    required this.isSelected,
    required this.isRunningHere,
    required this.accentColor,
    required this.onSelect,
    required this.onDecrement,
    required this.onIncrement,
    required this.onTapValue,
  });

  final String title;
  final IconData icon;
  final int seconds;
  final bool isSelected;
  final bool isRunningHere;
  final Color accentColor;
  final VoidCallback onSelect;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onTapValue;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isSelected ? AppColors.accent : AppColors.border,
          width: isSelected ? 1.6 : 1.0,
        ),
      ),
      child: InkWell(
        onTap: onSelect,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: accentColor),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                        height: 1.2,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: onTapValue,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatHoursShort(seconds),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: isSelected
                              ? AppColors.accent
                              : AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        isRunningHere
                            ? '● ${formatDurationHms(seconds)}'
                            : (isSelected ? 'Aktyvus laikmačiui' : 'Bakstelėkite pasirinkti'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: isRunningHere
                              ? AppColors.accent
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _StepIconButton(
                      icon: Icons.remove_rounded,
                      tooltip: 'Sumažinti 0,5 val.',
                      onTap: onDecrement,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _StepIconButton(
                      icon: Icons.add_rounded,
                      tooltip: 'Pridėti 0,5 val.',
                      onTap: onIncrement,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepIconButton extends StatelessWidget {
  const _StepIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColors.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: AppColors.border),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Icon(icon, size: 18, color: AppColors.textPrimary),
          ),
        ),
      ),
    );
  }
}

class _MoneyInputRow extends StatelessWidget {
  const _MoneyInputRow({
    required this.label,
    required this.subtitle,
    required this.controller,
    required this.onChanged,
    this.highlightPositive = false,
  });

  final String label;
  final String subtitle;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool highlightPositive;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          flex: 6,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: highlightPositive
                      ? const Color(0xFF4ADE80)
                      : AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 116,
          child: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textAlign: TextAlign.right,
            onChanged: onChanged,
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 10,
              ),
              suffixText: '€',
            ),
          ),
        ),
      ],
    );
  }
}
