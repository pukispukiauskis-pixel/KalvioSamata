import 'package:flutter/material.dart';

import 'screens/di_foto_screen.dart';
import 'screens/dizainas_screen.dart';
import 'screens/metalai_screen.dart';
import 'screens/samata_screen.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const KalvioSamataApp());
}

class KalvioSamataApp extends StatelessWidget {
  const KalvioSamataApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kalvio Sąmata',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark,
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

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
