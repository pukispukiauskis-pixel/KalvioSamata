import 'package:flutter/material.dart';

import '../screens/irankiai_screen.dart';
import '../theme/app_theme.dart';

class AppToolsButton extends StatelessWidget {
  const AppToolsButton({
    super.key,
    this.compact = false,
  });

  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return IconButton(
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (context) => const IrankiaiScreen(),
            ),
          );
        },
        tooltip: 'Įrankiai',
        icon: const Icon(
          Icons.straighten_rounded,
          color: AppColors.accent,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: Center(
        child: InkWell(
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) => const IrankiaiScreen(),
              ),
            );
          },
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.accent.withAlpha(110)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.straighten_rounded,
                  size: 15,
                  color: AppColors.accent,
                ),
                SizedBox(width: 4),
                Text(
                  'Įrankiai',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.accent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
