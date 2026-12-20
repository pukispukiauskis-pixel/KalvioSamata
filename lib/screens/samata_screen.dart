import 'dart:async';

import 'package:flutter/material.dart';

import '../models/estimate.dart';
import '../models/project_tracking.dart';
import '../services/estimate_storage.dart';
import '../services/project_tracking_store.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/responsive.dart';
import '../widgets/app_settings_button.dart';
import '../widgets/app_tools_button.dart';
import '../widgets/app_version_badge.dart';
import '../widgets/pdf_proposal_prep_sheet.dart';
import 'pjovimo_ziniarastis_screen.dart';
import 'planas_vs_faktas_screen.dart';
import 'samata_editor_screen.dart';

class SamataScreen extends StatefulWidget {
  const SamataScreen({super.key});

  @override
  State<SamataScreen> createState() => _SamataScreenState();
}

class _SamataScreenState extends State<SamataScreen> {
  final EstimateStorage _storage = EstimateStorage();
  final ProjectTrackingStore _trackingStore = ProjectTrackingStore.instance;
  List<Estimate> _estimates = [];
  bool _isLoading = true;
  Timer? _activeBannerTicker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    EstimateStorage.changes.addListener(_loadEstimates);
    _trackingStore.changes.addListener(_onTrackingChanged);
    _loadEstimates();
  }

  @override
  void dispose() {
    _activeBannerTicker?.cancel();
    EstimateStorage.changes.removeListener(_loadEstimates);
    _trackingStore.changes.removeListener(_onTrackingChanged);
    super.dispose();
  }

  void _onTrackingChanged() {
    if (!mounted) {
      return;
    }
    setState(() {
      _now = DateTime.now();
    });
    _syncActiveBannerTicker();
  }

  void _syncActiveBannerTicker() {
    final active = _trackingStore.findActiveProject(_estimates);
    if (active != null && active.tracking.isTimerRunning) {
      _activeBannerTicker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) {
          return;
        }
        setState(() {
          _now = DateTime.now();
        });
      });
    } else {
      _activeBannerTicker?.cancel();
      _activeBannerTicker = null;
    }
  }

  Future<void> _loadEstimates() async {
    await _trackingStore.ensureLoaded();
    final loaded = await _storage.loadEstimates();
    if (!mounted) {
      return;
    }
    setState(() {
      _estimates = loaded;
      _isLoading = false;
      _now = DateTime.now();
    });
    _syncActiveBannerTicker();
  }

  Future<void> _openPlanasVsFaktas(Estimate estimate) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => PlanasVsFaktasScreen(estimate: estimate),
      ),
    );
    await _loadEstimates();
  }

  Future<void> _toggleActiveProjectTimer(ProjectTracking tracking) async {
    final now = DateTime.now();
    final updated = tracking.isTimerRunning
        ? tracking.pauseTimer(now)
        : tracking.startTimer(now);
    await _trackingStore.upsert(updated);
  }

  Future<void> _openEditor({Estimate? estimate}) async {
    final result = await Navigator.of(context).push<SamataEditorResult>(
      MaterialPageRoute(
        builder: (context) => SamataEditorScreen(initialEstimate: estimate),
      ),
    );

    if (result == null) {
      return;
    }

    await _loadEstimates();
    if (!mounted) {
      return;
    }

    final message = result == SamataEditorResult.deleted
        ? 'Sąmata ištrinta.'
        : 'Sąmata išsaugota.';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openCuttingPlan({Estimate? estimate}) async {
    final target = estimate ??
        (_estimates.isNotEmpty
            ? _estimates.first
            : Estimate(
                id: '',
                title: 'Rankinis pjovimo žiniaraštis',
                createdAt: DateTime.now(),
                updatedAt: DateTime.now(),
                metals: const [],
              ));

    await Navigator.of(context).push<Estimate>(
      MaterialPageRoute(
        builder: (context) => PjovimoZiniarastisScreen(
          estimate: target,
          persistChanges: target.id.isNotEmpty,
        ),
      ),
    );
    await _loadEstimates();
  }

  Future<void> _openPdfProposal({Estimate? estimate}) async {
    final target = estimate ??
        (_estimates.isNotEmpty
            ? _estimates.first
            : Estimate(
                id: '',
                title: 'Kalvystės gaminys',
                createdAt: DateTime.now(),
                updatedAt: DateTime.now(),
                metals: const [],
              ));
    await showPdfProposalPrepSheet(context: context, estimate: target);
  }

  Future<void> _confirmDelete(Estimate estimate) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Ištrinti sąmatą?'),
        content: Text(
          'Ar tikrai norite ištrinti sąmatą „${estimate.title}“?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Atšaukti'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Ištrinti'),
          ),
        ],
      ),
    );

    if (confirmed != true) {
      return;
    }

    final updated = await _storage.deleteEstimate(estimate.id);
    await _trackingStore.deleteForEstimate(estimate.id);
    if (!mounted) {
      return;
    }
    setState(() {
      _estimates = updated;
    });
    _syncActiveBannerTicker();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Sąmata ištrinta.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeProject = _trackingStore.findActiveProject(_estimates);
    final desktop = isDesktopLayout(context);
    final screenW = MediaQuery.sizeOf(context).width;
    final gridColumns = !desktop ? 1 : (screenW >= 1340 ? 3 : 2);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kalvio Sąmata'),
        actions: [
          if (!desktop) const AppToolsButton(),
          if (!desktop) const AppSettingsButton(),
          if (!desktop) const AppVersionBadge(),
        ],
      ),
      body: SafeArea(
        child: DesktopCenteredBody(
          maxWidth: 1400,
          child: ListView(
            padding: EdgeInsets.all(desktop ? 24 : 20),
            children: [
              if (activeProject != null) ...[
                _ActiveProjectQuickBar(
                  estimate: activeProject.estimate,
                  tracking: activeProject.tracking,
                  now: _now,
                  onTapOpen: () => _openPlanasVsFaktas(activeProject.estimate),
                  onToggleTimer: () =>
                      _toggleActiveProjectTimer(activeProject.tracking),
                ),
                const SizedBox(height: 14),
              ],
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.accentSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.calculate_rounded,
                            color: AppColors.accent,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Sąmatos skaičiuoklė',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _estimates.isEmpty
                                    ? 'Skaičiuokite metalą, cinkavimą ir darbus'
                                    : 'Išsaugotų sąmatų: ${_estimates.length}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (desktop)
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton(
                              onPressed: () => _openEditor(),
                              child: const Text('+ Nauja sąmata'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _openCuttingPlan(),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.accent,
                                side: const BorderSide(color: AppColors.accent),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 16,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: const Icon(
                                Icons.content_cut_rounded,
                                size: 18,
                              ),
                              label: const Text(
                                'Pjovimo žiniaraštis',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => _openPdfProposal(),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF0D2B4E),
                                foregroundColor: const Color(0xFFF0F9FF),
                                side: const BorderSide(
                                  color: Color(0xFF38BDF8),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 16,
                                ),
                              ),
                              icon: const Icon(
                                Icons.picture_as_pdf_rounded,
                                size: 18,
                                color: Color(0xFF7DD3FC),
                              ),
                              label: const Text(
                                'PDF pasiūlymas klientui',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    else ...[
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () => _openEditor(),
                          child: const Text('+ Nauja sąmata'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _openCuttingPlan(),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.accent,
                                side: const BorderSide(color: AppColors.accent),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 13,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: const Icon(
                                Icons.content_cut_rounded,
                                size: 18,
                              ),
                              label: const Text(
                                'Pjovimo žiniaraštis',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => _openPdfProposal(),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF0D2B4E),
                                foregroundColor: const Color(0xFFF0F9FF),
                                side: const BorderSide(
                                  color: Color(0xFF38BDF8),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 13,
                                ),
                              ),
                              icon: const Icon(
                                Icons.picture_as_pdf_rounded,
                                size: 18,
                                color: Color(0xFF7DD3FC),
                              ),
                              label: const Text(
                                'PDF pasiūlymas klientui',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(
                    child: CircularProgressIndicator(color: AppColors.accent),
                  ),
                )
              else if (_estimates.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 36,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.receipt_long_outlined,
                        size: 44,
                        color: AppColors.textSecondary,
                      ),
                      SizedBox(height: 14),
                      Text(
                        'Kol kas nėra išsaugotų sąmatų',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Spauskite „+ Nauja sąmata“, kad sukurtumėte ir išsaugotumėte pirmąją sąmatą.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Išsaugotos sąmatos',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                ...buildResponsiveCardRows(
                  columns: gridColumns,
                  horizontalGap: 14,
                  verticalGap: 14,
                  items: [
                    for (final est in _estimates)
                      _EstimateCard(
                        estimate: est,
                        tracking: _trackingStore.getForEstimate(est.id),
                        now: _now,
                        onTap: () => _openEditor(estimate: est),
                        onPlanVsFact: () => _openPlanasVsFaktas(est),
                        onCuttingPlan: () => _openCuttingPlan(estimate: est),
                        onPdfProposal: () => _openPdfProposal(estimate: est),
                        onDelete: () => _confirmDelete(est),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ActiveProjectQuickBar extends StatelessWidget {
  const _ActiveProjectQuickBar({
    required this.estimate,
    required this.tracking,
    required this.now,
    required this.onTapOpen,
    required this.onToggleTimer,
  });

  final Estimate estimate;
  final ProjectTracking tracking;
  final DateTime now;
  final VoidCallback onTapOpen;
  final VoidCallback onToggleTimer;

  @override
  Widget build(BuildContext context) {
    final running = tracking.isTimerRunning;
    final totalSeconds = tracking.liveProductionSeconds(now) +
        tracking.liveInstallationSeconds(now);
    final timeLabel = running
        ? formatDurationHms(tracking.runningSeconds(now))
        : formatHoursShort(totalSeconds);

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: running ? AppColors.accent : AppColors.accentSoft,
          width: running ? 1.5 : 1.2,
        ),
      ),
      child: InkWell(
        onTap: onTapOpen,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: running
                      ? const Color(0xFF4ADE80)
                      : AppColors.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      estimate.title.isNotEmpty
                          ? estimate.title
                          : 'Vykdomas projektas',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      running
                          ? 'Vykdomas · ${tracking.activeBucket.label} · $timeLabel'
                          : '● Vykdomas · Iš viso: $timeLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                key: const Key('active_bar_timer_toggle'),
                onPressed: onToggleTimer,
                tooltip: running ? 'Pristabdyti laikmatį' : 'Pradėti laikmatį',
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: const Color(0xFF111317),
                  minimumSize: const Size(38, 38),
                  padding: EdgeInsets.zero,
                ),
                icon: Icon(
                  running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EstimateCard extends StatelessWidget {
  const _EstimateCard({
    required this.estimate,
    required this.tracking,
    required this.now,
    required this.onTap,
    required this.onPlanVsFact,
    required this.onCuttingPlan,
    required this.onPdfProposal,
    required this.onDelete,
  });

  final Estimate estimate;
  final ProjectTracking? tracking;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback onPlanVsFact;
  final VoidCallback onCuttingPlan;
  final VoidCallback onPdfProposal;
  final VoidCallback onDelete;

  Color _badgeColor(EarningsTier tier) => switch (tier) {
        EarningsTier.good => const Color(0xFF4ADE80),
        EarningsTier.warning => AppColors.accent,
        EarningsTier.bad => const Color(0xFFF87171),
        EarningsTier.unknown => AppColors.textSecondary,
      };

  @override
  Widget build(BuildContext context) {
    final rec = tracking;
    final isCompleted = rec?.status == ProjectStatus.completed;
    final isInProgress = rec != null &&
        (rec.status == ProjectStatus.inProgress || rec.isTimerRunning);
    final completedRate = isCompleted ? rec?.realHourlyRateEur(now) : null;
    final completedTier = isCompleted && rec != null
        ? rec.tier(now)
        : EarningsTier.unknown;

    return DesktopHoverSurface(
      borderRadius: 16,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              estimate.title,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            if (completedRate != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: _badgeColor(completedTier)
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: _badgeColor(completedTier)
                                        .withValues(alpha: 0.6),
                                  ),
                                ),
                                child: Text(
                                  '${formatDecimal(completedRate)} €/val.',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: _badgeColor(completedTier),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.calendar_today_outlined,
                                  size: 13,
                                  color: AppColors.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  formatDate(estimate.updatedAt),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                            if (estimate.galvanizingEnabled)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.accentSoft,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  'Cinkuota',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.accent,
                                  ),
                                ),
                              ),
                            if (isInProgress)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.accentSoft,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  '● Vykdomas',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.accent,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    color: AppColors.surfaceElevated,
                    icon: const Icon(
                      Icons.more_vert_rounded,
                      color: AppColors.textSecondary,
                    ),
                    onSelected: (value) {
                      if (value == 'plan_vs_fact') {
                        onPlanVsFact();
                      } else if (value == 'edit') {
                        onTap();
                      } else if (value == 'cutting') {
                        onCuttingPlan();
                      } else if (value == 'pdf') {
                        onPdfProposal();
                      } else if (value == 'delete') {
                        onDelete();
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: 'plan_vs_fact',
                        child: Row(
                          children: [
                            Icon(
                              Icons.trending_up_rounded,
                              size: 18,
                              color: AppColors.accent,
                            ),
                            SizedBox(width: 10),
                            Text('Planas vs. Faktas'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'pdf',
                        child: Row(
                          children: [
                            Icon(
                              Icons.picture_as_pdf_rounded,
                              size: 18,
                              color: Color(0xFF38BDF8),
                            ),
                            SizedBox(width: 10),
                            Text('PDF pasiūlymas klientui'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'cutting',
                        child: Row(
                          children: [
                            Icon(
                              Icons.content_cut_rounded,
                              size: 18,
                              color: AppColors.accent,
                            ),
                            SizedBox(width: 10),
                            Text('Pjovimo žiniaraštis'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(Icons.edit_outlined, size: 18),
                            SizedBox(width: 10),
                            Text('Redaguoti'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: Color(0xFFF87171),
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Ištrinti',
                              style: TextStyle(color: Color(0xFFF87171)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Bendras svoris',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${formatDecimal(estimate.totalWeightKg)} kg',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.accentSoft),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Galutinė kaina',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${formatDecimal(estimate.finalTotalEur)} €',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onPlanVsFact,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.accent,
                    backgroundColor: AppColors.surfaceElevated,
                    side: BorderSide(
                      color: isInProgress
                          ? AppColors.accent
                          : AppColors.border,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.trending_up_rounded, size: 17),
                  label: const Text(
                    'Planas vs. Faktas',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
      ),
    );
  }
}
