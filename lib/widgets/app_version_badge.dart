import 'package:flutter/material.dart';

import '../services/app_update_service.dart';
import '../theme/app_theme.dart';
import 'update_dialog.dart';

class AppVersionBadge extends StatelessWidget {
  const AppVersionBadge({super.key});

  Future<void> _onTap(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final update = await AppUpdateService.checkForUpdate();
    if (!context.mounted) {
      return;
    }

    if (update != null) {
      await showUpdateDialog(context, update);
    } else {
      final version = AppUpdateService.currentVersionNotifier.value;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            version.isEmpty
                ? 'Naudojate naujausią programėlės versiją.'
                : 'Naudojate naujausią versiją ($version).',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppUpdateService.currentVersionNotifier,
      builder: (context, version, _) {
        if (version.isEmpty) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(right: 14),
          child: Center(
            child: InkWell(
              onTap: () => _onTap(context),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  version,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accent,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
