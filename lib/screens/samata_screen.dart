import 'package:flutter/material.dart';

import '../models/estimate.dart';
import '../services/estimate_storage.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/app_settings_button.dart';
import '../widgets/app_tools_button.dart';
import '../widgets/app_version_badge.dart';
import '../widgets/pdf_proposal_prep_sheet.dart';
import 'pjovimo_ziniarastis_screen.dart';
import 'samata_editor_screen.dart';

class SamataScreen extends StatefulWidget {
  const SamataScreen({super.key});

  @override
  State<SamataScreen> createState() => _SamataScreenState();
}

class _SamataScreenState extends State<SamataScreen> {
  final EstimateStorage _storage = EstimateStorage();
  List<Estimate> _estimates = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    EstimateStorage.changes.addListener(_loadEstimates);
    _loadEstimates();
  }

  @override
  void dispose() {
    EstimateStorage.changes.removeListener(_loadEstimates);
    super.dispose();
  }

  Future<void> _loadEstimates() async {
    final loaded = await _storage.loadEstimates();
    if (!mounted) {
      return;
    }
    setState(() {
      _estimates = loaded;
      _isLoading = false;
    });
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
    if (!mounted) {
      return;
    }
    setState(() {
      _estimates = updated;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Sąmata ištrinta.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kalvio Sąmata'),
        actions: const [
          AppToolsButton(),
          AppSettingsButton(),
          AppVersionBadge(),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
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
                          icon: const Icon(Icons.content_cut_rounded, size: 18),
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
                            side: const BorderSide(color: Color(0xFF38BDF8)),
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
              for (int i = 0; i < _estimates.length; i++) ...[
                _EstimateCard(
                  estimate: _estimates[i],
                  onTap: () => _openEditor(estimate: _estimates[i]),
                  onCuttingPlan: () => _openCuttingPlan(estimate: _estimates[i]),
                  onPdfProposal: () => _openPdfProposal(estimate: _estimates[i]),
                  onDelete: () => _confirmDelete(_estimates[i]),
                ),
                if (i < _estimates.length - 1) const SizedBox(height: 12),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _EstimateCard extends StatelessWidget {
  const _EstimateCard({
    required this.estimate,
    required this.onTap,
    required this.onCuttingPlan,
    required this.onPdfProposal,
    required this.onDelete,
  });

  final Estimate estimate;
  final VoidCallback onTap;
  final VoidCallback onCuttingPlan;
  final VoidCallback onPdfProposal;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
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
                        Text(
                          estimate.title,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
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
                            if (estimate.galvanizingEnabled) ...[
                              const SizedBox(width: 10),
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
                            ],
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
                      if (value == 'edit') {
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
            ],
          ),
        ),
      ),
    );
  }
}
