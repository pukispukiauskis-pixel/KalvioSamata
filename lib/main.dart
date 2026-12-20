import 'dart:async';

import 'package:flutter/material.dart';

import 'screens/di_dizaineris_screen.dart';
import 'screens/di_foto_screen.dart';
import 'screens/dizainas_screen.dart';
import 'screens/irankiai_screen.dart';
import 'screens/metalai_screen.dart';
import 'screens/samata_screen.dart';
import 'screens/settings_screen.dart';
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
import 'utils/responsive.dart';
import 'widgets/app_version_badge.dart';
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
    final isDesktop = isDesktopLayout(context);

    if (isDesktop) {
      return Scaffold(
        body: Row(
          children: [
            _DesktopSidebar(
              selectedIndex: _selectedIndex,
              onSelectIndex: (index) {
                setState(() {
                  _selectedIndex = index;
                });
              },
              onOpenTools: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => const IrankiaiScreen(),
                  ),
                );
              },
              onOpenSettings: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => const SettingsScreen(),
                  ),
                );
              },
            ),
            Expanded(
              child: IndexedStack(
                index: _selectedIndex,
                children: _screens,
              ),
            ),
          ],
        ),
      );
    }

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

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.selectedIndex,
    required this.onSelectIndex,
    required this.onOpenTools,
    required this.onOpenSettings,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelectIndex;
  final VoidCallback onOpenTools;
  final VoidCallback onOpenSettings;

  static const List<({String label, IconData icon, IconData selectedIcon})>
      _navItems = [
    (
      label: 'Sąmata',
      icon: Icons.calculate_outlined,
      selectedIcon: Icons.calculate_rounded,
    ),
    (
      label: 'Metalai',
      icon: Icons.hardware_outlined,
      selectedIcon: Icons.hardware_rounded,
    ),
    (
      label: 'DI Foto',
      icon: Icons.photo_camera_outlined,
      selectedIcon: Icons.photo_camera_rounded,
    ),
    (
      label: 'DI Dizaineris',
      icon: Icons.auto_awesome_outlined,
      selectedIcon: Icons.auto_awesome_rounded,
    ),
    (
      label: 'Dizainas',
      icon: Icons.grid_on_outlined,
      selectedIcon: Icons.grid_on_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('desktop_sidebar'),
      width: 244,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          right: BorderSide(color: AppColors.border, width: 1),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Brand header
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: AppColors.accentSoft,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: AppColors.accent.withValues(alpha: 0.45),
                        ),
                      ),
                      child: const Icon(
                        Icons.handyman_rounded,
                        color: AppColors.accent,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Kalvio Sąmata',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: AppColors.textPrimary,
                              letterSpacing: -0.3,
                            ),
                          ),
                          Text(
                            'Dirbtuvių studija',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const Divider(color: AppColors.border, height: 1),
              const SizedBox(height: 14),

              // Main navigation links
              for (int i = 0; i < _navItems.length; i++) ...[
                _SidebarNavTile(
                  icon: selectedIndex == i
                      ? _navItems[i].selectedIcon
                      : _navItems[i].icon,
                  label: _navItems[i].label,
                  selected: selectedIndex == i,
                  onTap: () => onSelectIndex(i),
                ),
                const SizedBox(height: 4),
              ],

              const Spacer(),
              const Divider(color: AppColors.border, height: 1),
              const SizedBox(height: 10),

              // Bottom pinned utility actions: Įrankiai & Nustatymai
              _SidebarNavTile(
                icon: Icons.construction_rounded,
                label: 'Įrankiai',
                selected: false,
                onTap: onOpenTools,
              ),
              const SizedBox(height: 4),
              _SidebarNavTile(
                icon: Icons.settings_outlined,
                label: 'Nustatymai',
                selected: false,
                onTap: onOpenSettings,
              ),
              const SizedBox(height: 10),

              // Cloud Sync status indicator pill (click opens Settings)
              ValueListenableBuilder<CloudSyncState>(
                valueListenable: SupabaseSyncService.instance.stateNotifier,
                builder: (context, syncState, _) {
                  final color = switch (syncState.status) {
                    CloudSyncStatus.synced => const Color(0xFF4ADE80),
                    CloudSyncStatus.syncing => AppColors.accent,
                    CloudSyncStatus.offline => const Color(0xFF94A3B8),
                    CloudSyncStatus.error => const Color(0xFFF87171),
                    CloudSyncStatus.signedOut => AppColors.textSecondary,
                  };
                  final label = syncState.isSignedIn
                      ? syncState.status.label
                      : '○ Debesis neįjungtas';

                  return Tooltip(
                    message: syncState.isSignedIn
                        ? (syncState.userEmail ?? 'Sinchronizacija')
                        : 'Prisijungti prie debesies Nustatymuose',
                    child: DesktopHoverSurface(
                      borderRadius: 12,
                      baseColor: AppColors.surfaceElevated,
                      hoverColor: const Color(0xFF27303C),
                      baseBorderColor: color.withValues(alpha: 0.35),
                      hoverBorderColor: color,
                      onTap: onOpenSettings,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              syncState.isSignedIn
                                  ? Icons.cloud_done_outlined
                                  : Icons.cloud_off_outlined,
                              size: 16,
                              color: color,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: color,
                                    ),
                                  ),
                                  if (syncState.isSignedIn &&
                                      (syncState.userEmail ?? '').isNotEmpty)
                                    Text(
                                      syncState.userEmail!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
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
                },
              ),
              const SizedBox(height: 8),
              const Align(
                alignment: Alignment.centerLeft,
                child: AppVersionBadge(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarNavTile extends StatefulWidget {
  const _SidebarNavTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SidebarNavTile> createState() => _SidebarNavTileState();
}

class _SidebarNavTileState extends State<_SidebarNavTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.selected
        ? AppColors.accentSoft
        : (_hovered ? AppColors.surfaceElevated : Colors.transparent);
    final fg = widget.selected
        ? AppColors.accent
        : (_hovered ? AppColors.textPrimary : AppColors.textSecondary);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: widget.selected
                ? AppColors.accent.withValues(alpha: 0.55)
                : Colors.transparent,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  Icon(widget.icon, size: 20, color: fg),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight:
                            widget.selected ? FontWeight.w800 : FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
