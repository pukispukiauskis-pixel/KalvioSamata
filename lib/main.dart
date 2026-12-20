import 'dart:async';

import 'package:flutter/material.dart';

import 'screens/di_dizaineris_screen.dart';
import 'screens/di_foto_screen.dart';
import 'screens/dizainas_screen.dart';
import 'screens/metalai_screen.dart';
import 'screens/samata_screen.dart';
import 'services/app_update_service.dart';
import 'services/design_2d_handoff.dart';
import 'services/di_foto_handoff.dart';
import 'services/hardware_kits_store.dart';
import 'services/metals_store.dart';
import 'services/offcuts_store.dart';
import 'services/project_tracking_store.dart';
import 'services/settings_service.dart';
import 'services/supabase_sync_service.dart';
import 'theme/app_theme.dart';
import 'widgets/update_dialog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseSyncService.instance.initialize();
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

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  static const int _diFotoTabIndex = 2;
  static const int _dizainasTabIndex = 4;

  int _selectedIndex = 0;

  static const List<Widget> _screens = [
    SamataScreen(),
    MetalaiScreen(),
    DiFotoScreen(),
    DiDizainerisScreen(),
    DizainasScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    DiFotoHandoff.onRequestSwitchToDiFoto = _switchToDiFoto;
    Design2DHandoff.onRequestSwitchToDizainas = _switchToDizainas;
    _initVersionAndUpdates();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (DiFotoHandoff.onRequestSwitchToDiFoto == _switchToDiFoto) {
      DiFotoHandoff.onRequestSwitchToDiFoto = null;
    }
    if (Design2DHandoff.onRequestSwitchToDizainas == _switchToDizainas) {
      Design2DHandoff.onRequestSwitchToDizainas = null;
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        SupabaseSyncService.instance.isSignedIn) {
      unawaited(SupabaseSyncService.instance.syncNow());
    }
  }

  void _switchToDiFoto() {
    if (!mounted) {
      return;
    }
    setState(() {
      _selectedIndex = _diFotoTabIndex;
    });
  }

  void _switchToDizainas() {
    if (!mounted) {
      return;
    }
    setState(() {
      _selectedIndex = _dizainasTabIndex;
    });
  }

  Future<void> _initVersionAndUpdates() async {
    await Future.wait([
      MetalsStore.instance.ensureLoaded(),
      OffcutsStore.instance.ensureLoaded(),
      HardwareKitsStore.instance.ensureLoaded(),
      ProjectTrackingStore.instance.ensureLoaded(),
      SettingsService.loadAllSettings(),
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
              icon: Icon(Icons.auto_awesome_outlined),
              selectedIcon: Icon(Icons.auto_awesome_rounded),
              label: 'DI Dizaineris',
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
