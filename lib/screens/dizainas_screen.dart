import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/app_version_badge.dart';

class DizainasScreen extends StatefulWidget {
  const DizainasScreen({super.key});

  @override
  State<DizainasScreen> createState() => _DizainasScreenState();
}

class _DizainasScreenState extends State<DizainasScreen> {
  final TransformationController _transformationController =
      TransformationController();

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  void _resetView() {
    _transformationController.value = Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dizainas'),
        actions: [
          IconButton(
            onPressed: _resetView,
            tooltip: 'Centruoti drobę',
            icon: const Icon(Icons.center_focus_strong_outlined),
          ),
          const AppVersionBadge(),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF11151B),
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: InteractiveViewer(
                      transformationController: _transformationController,
                      minScale: 0.5,
                      maxScale: 4.0,
                      boundaryMargin: const EdgeInsets.all(400),
                      child: const CustomPaint(
                        painter: _BlueprintGridPainter(),
                        child: SizedBox.expand(),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 14,
                    top: 14,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xCC181C22),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.grid_4x4_rounded,
                              size: 16,
                              color: AppColors.accent,
                            ),
                            SizedBox(width: 8),
                            Text(
                              '2D drobė · Paruošta ornamentams',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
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

class _BlueprintGridPainter extends CustomPainter {
  const _BlueprintGridPainter();

  static const double _minorSpacing = 24;
  static const int _majorStep = 5;

  @override
  void paint(Canvas canvas, Size size) {
    final minorPaint = Paint()
      ..color = AppColors.gridMinor
      ..strokeWidth = 1;

    final majorPaint = Paint()
      ..color = AppColors.gridMajor
      ..strokeWidth = 1.2;

    final axisPaint = Paint()
      ..color = AppColors.gridAxis
      ..strokeWidth = 1.5;

    final cols = (size.width / _minorSpacing).ceil();
    for (int i = 0; i <= cols; i++) {
      final x = i * _minorSpacing;
      final paint = i % _majorStep == 0 ? majorPaint : minorPaint;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }

    final rows = (size.height / _minorSpacing).ceil();
    for (int j = 0; j <= rows; j++) {
      final y = j * _minorSpacing;
      final paint = j % _majorStep == 0 ? majorPaint : minorPaint;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }

    final centerX = (size.width / 2 / _minorSpacing).round() * _minorSpacing;
    final centerY = (size.height / 2 / _minorSpacing).round() * _minorSpacing;
    canvas.drawLine(Offset(centerX, 0), Offset(centerX, size.height), axisPaint);
    canvas.drawLine(Offset(0, centerY), Offset(size.width, centerY), axisPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
