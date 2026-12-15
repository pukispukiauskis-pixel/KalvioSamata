import 'package:flutter/material.dart';

import '../screens/settings_screen.dart';

class AppSettingsButton extends StatelessWidget {
  const AppSettingsButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: () {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (context) => const SettingsScreen(),
          ),
        );
      },
      tooltip: 'Nustatymai',
      icon: const Icon(Icons.settings_outlined),
    );
  }
}
