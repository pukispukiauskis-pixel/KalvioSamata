import 'package:flutter/material.dart';

import 'screens/di_foto_screen.dart';
import 'screens/dizainas_screen.dart';
import 'screens/metalai_screen.dart';
import 'screens/samata_screen.dart';
import 'services/app_update_service.dart';
import 'services/metals_store.dart';
import 'services/settings_service.dart';
import 'theme/app_theme.dart';
import 'widgets/update_dialog.dart';

void main() {
  runApp(const KalvioSamataApp());
}

class KalvioSamataApp extends StatelessWidget {
  const KalvioSamataApp({
    super.key,
    this.enableAutoUpdateCheck = true,
  });

  final bool enableAutoUpdateCheck;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kalvio Sąmata',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark,
      home: HomeShell(enableAutoUpdateCheck: enableAutoUpdateCheck),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    this.enableAutoUpdateCheck = true,
  });

  final bool enableAutoUpdateCheck;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  static const List<Widget> _screens = [
    SamataScreen(),
    MetalaiScreen(),
    DiFotoScreen(),
    DizainasScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _initVersionAndUpdates();
  }

  Future<void> _initVersionAndUpdates() async {
    await Future.wait([
      MetalsStore.instance.ensureLoaded(),
      SettingsService.loadGeminiApiKey(),
      AppUpdateService.loadCurrentVersion(),
    ]);
    if (!widget.enableAutoUpdateCheck || !mounted) {
      return;
    }

    final update = await AppUpdateService.checkForUpdate();
    if (update != null && mounted) {
      await showUpdateDialog(context, update);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(
            top: BorderSide(color: AppColors.border, width: 1),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _selectedIndex,
          onDestinationSelected: (index) {
            setState(() {
              _selectedIndex = index;
            });
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.calculate_outlined),
              selectedIcon: Icon(Icons.calculate_rounded),
              label: 'Sąmata',
            ),
            NavigationDestination(
              icon: Icon(Icons.hardware_outlined),
              selectedIcon: Icon(Icons.hardware_rounded),
              label: 'Metalai',
            ),
            NavigationDestination(
              icon: Icon(Icons.photo_camera_outlined),
              selectedIcon: Icon(Icons.photo_camera_rounded),
              label: 'DI Foto',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_on_outlined),
              selectedIcon: Icon(Icons.grid_on_rounded),
              label: 'Dizainas',
            ),
          ],
        ),
      ),
    );
  }
}
