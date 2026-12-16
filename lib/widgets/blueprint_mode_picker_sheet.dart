import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../screens/blueprint_1to1_screen.dart';
import '../screens/blueprint_crop_screen.dart';
import '../services/blueprint_1to1_service.dart';
import '../services/local_blueprint_processor.dart';
import '../services/metals_store.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';

enum BlueprintCreationMode {
  aiNanoBanana,
  localOffline,
}

Future<BlueprintCreationMode?> showBlueprintModePickerSheet(
  BuildContext context,
) {
  return showModalBottomSheet<BlueprintCreationMode>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Pasirinkite 1:1 2D CAD brėžinio būdą',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            _BlueprintModeOptionCard(
              icon: Icons.auto_awesome_rounded,
              iconColor: AppColors.accent,
              title: 'DI Blueprint (Gemini Nano Banana)',
              subtitle:
                  '1:1 atkartotas juodai baltas 2D CAD brėžinys baltame fone (ištrina foną ir ištiesina perspektyvą; reikalingas mokamas Google AI planas)',
              onTap: () => Navigator.of(context)
                  .pop(BlueprintCreationMode.aiNanoBanana),
            ),
            const SizedBox(height: 10),
            _BlueprintModeOptionCard(
              icon: Icons.bolt_rounded,
              iconColor: const Color(0xFF4ADE80),
              badge: '0 € · Offline',
              title: 'Nemokamas vietinis Blueprint (0 €)',
              subtitle:
                  '100 % tikslūs juodi kontūrai baltame fone — veikia akimirksniu telefone be DI limitų ir be interneto',
              highlighted: true,
              onTap: () => Navigator.of(context)
                  .pop(BlueprintCreationMode.localOffline),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Complete offline 0 € Local Blueprint flow:
/// 1) Interactive gate-frame crop screen for accurate 1:1 mm scale
/// 2) Instant on-device Sobel edge detection (#0D2B4E + white CAD lines)
/// 3) Opens shared 1:1 Blueprint screen with live "Kontūrų ryškumas" slider
///    and optional silent background AI hotspots if a free analysis key exists.
Future<void> openLocalOfflineBlueprintFlow({
  required BuildContext context,
  required Uint8List sourceImageBytes,
  required double widthMeters,
  required double heightMeters,
  required String title,
  String? linkedEstimateId,
}) async {
  final widthMm = (widthMeters * 1000).round();
  final heightMm = (heightMeters * 1000).round();

  final cropRect = await Navigator.of(context).push<Rect>(
    MaterialPageRoute(
      builder: (context) => BlueprintCropScreen(
        imageBytes: sourceImageBytes,
        widthMm: widthMm,
        heightMm: heightMm,
      ),
    ),
  );

  if (cropRect == null || !context.mounted) {
    return;
  }

  const initialSensitivity = 0.55;
  final buffer = LocalBlueprintProcessor.prepareBuffer(
    sourceImageBytes,
    cropRect: cropRect,
  );
  final initialBlueprintBytes = LocalBlueprintProcessor.renderFromBuffer(
    buffer,
    sensitivity: initialSensitivity,
  );

  final settings = await SettingsService.loadAllSettings();
  await MetalsStore.instance.ensureLoaded();
  if (!context.mounted) {
    return;
  }

  // Silently fetch interactive hotspots in background if a free analysis AI key is saved
  Future<List<BlueprintHotspot>>? bgHotspots;
  if (settings.activeAnalysisApiKey.isNotEmpty) {
    bgHotspots = Blueprint1To1Service.extractHotspotsInBackground(
      settings: settings,
      sourceJpeg: buffer.croppedJpegBytes,
      widthMeters: widthMeters,
      heightMeters: heightMeters,
      store: MetalsStore.instance,
    );
  }

  final result = Blueprint1To1Result(
    blueprintImageBytes: initialBlueprintBytes,
    originalPhotoBytes: buffer.croppedJpegBytes,
    widthMeters: widthMeters,
    heightMeters: heightMeters,
    title: title.trim().isNotEmpty ? title.trim() : 'Kalvystės gaminys',
    hotspots: Blueprint1To1Service.buildFallbackHotspots(
      widthMeters,
      heightMeters,
    ),
    linkedEstimateId: linkedEstimateId,
  );

  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (context) => Blueprint1To1Screen(
        result: result,
        localBuffer: buffer,
        initialSensitivity: initialSensitivity,
        backgroundHotspotsFuture: bgHotspots,
      ),
    ),
  );
}

class _BlueprintModeOptionCard extends StatelessWidget {
  const _BlueprintModeOptionCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
    this.highlighted = false,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? badge;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: highlighted ? const Color(0xFF152538) : AppColors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: highlighted ? const Color(0xFF38BDF8) : AppColors.border,
          width: highlighted ? 1.3 : 1.0,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0x1FFFFFFF),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: iconColor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (badge != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x264ADE80),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              badge!,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF4ADE80),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
