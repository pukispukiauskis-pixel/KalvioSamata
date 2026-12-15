import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../theme/app_theme.dart';
import '../widgets/app_version_badge.dart';

enum _CropHandle {
  none,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
  left,
  right,
  top,
  bottom,
  move,
}

class BlueprintCropScreen extends StatefulWidget {
  const BlueprintCropScreen({
    super.key,
    required this.imageBytes,
    required this.widthMm,
    required this.heightMm,
  });

  final Uint8List imageBytes;
  final int widthMm;
  final int heightMm;

  @override
  State<BlueprintCropScreen> createState() => _BlueprintCropScreenState();
}

class _BlueprintCropScreenState extends State<BlueprintCropScreen> {
  double _imageAspect = 4 / 3;
  Rect _cropNorm = const Rect.fromLTRB(0.06, 0.08, 0.94, 0.92);

  _CropHandle _activeHandle = _CropHandle.none;
  Offset? _lastPointerPos;

  static const double _minSpan = 0.14;

  @override
  void initState() {
    super.initState();
    final decoded = img.decodeImage(widget.imageBytes);
    if (decoded != null && decoded.height > 0) {
      _imageAspect = decoded.width / decoded.height;
    }
  }

  Rect _computeImageRect(Size boxSize) {
    const pad = 16.0;
    final availW = math.max(60.0, boxSize.width - pad * 2);
    final availH = math.max(60.0, boxSize.height - pad * 2);

    double drawW = availW;
    double drawH = drawW / _imageAspect;
    if (drawH > availH) {
      drawH = availH;
      drawW = drawH * _imageAspect;
    }

    final left = (boxSize.width - drawW) / 2.0;
    final top = (boxSize.height - drawH) / 2.0;
    return Rect.fromLTWH(left, top, drawW, drawH);
  }

  Rect _cropPixelRect(Rect imgRect) {
    return Rect.fromLTRB(
      imgRect.left + _cropNorm.left * imgRect.width,
      imgRect.top + _cropNorm.top * imgRect.height,
      imgRect.left + _cropNorm.right * imgRect.width,
      imgRect.top + _cropNorm.bottom * imgRect.height,
    );
  }

  _CropHandle _hitTestHandle(Offset pos, Rect cropPx) {
    const cornerR = 28.0;
    const edgeTol = 20.0;

    if ((pos - cropPx.topLeft).distance <= cornerR) {
      return _CropHandle.topLeft;
    }
    if ((pos - cropPx.topRight).distance <= cornerR) {
      return _CropHandle.topRight;
    }
    if ((pos - cropPx.bottomLeft).distance <= cornerR) {
      return _CropHandle.bottomLeft;
    }
    if ((pos - cropPx.bottomRight).distance <= cornerR) {
      return _CropHandle.bottomRight;
    }

    if ((pos.dx - cropPx.left).abs() <= edgeTol &&
        pos.dy >= cropPx.top &&
        pos.dy <= cropPx.bottom) {
      return _CropHandle.left;
    }
    if ((pos.dx - cropPx.right).abs() <= edgeTol &&
        pos.dy >= cropPx.top &&
        pos.dy <= cropPx.bottom) {
      return _CropHandle.right;
    }
    if ((pos.dy - cropPx.top).abs() <= edgeTol &&
        pos.dx >= cropPx.left &&
        pos.dx <= cropPx.right) {
      return _CropHandle.top;
    }
    if ((pos.dy - cropPx.bottom).abs() <= edgeTol &&
        pos.dx >= cropPx.left &&
        pos.dx <= cropPx.right) {
      return _CropHandle.bottom;
    }

    if (cropPx.contains(pos)) {
      return _CropHandle.move;
    }
    return _CropHandle.none;
  }

  void _onPanStart(DragStartDetails details, Size boxSize) {
    final imgRect = _computeImageRect(boxSize);
    final cropPx = _cropPixelRect(imgRect);
    _activeHandle = _hitTestHandle(details.localPosition, cropPx);
    _lastPointerPos = details.localPosition;
  }

  void _onPanUpdate(DragUpdateDetails details, Size boxSize) {
    if (_activeHandle == _CropHandle.none || _lastPointerPos == null) {
      return;
    }
    final imgRect = _computeImageRect(boxSize);
    final delta = details.localPosition - _lastPointerPos!;
    _lastPointerPos = details.localPosition;

    final du = delta.dx / imgRect.width;
    final dv = delta.dy / imgRect.height;

    double l = _cropNorm.left;
    double t = _cropNorm.top;
    double r = _cropNorm.right;
    double b = _cropNorm.bottom;

    switch (_activeHandle) {
      case _CropHandle.topLeft:
        l = (l + du).clamp(0.0, r - _minSpan);
        t = (t + dv).clamp(0.0, b - _minSpan);
      case _CropHandle.topRight:
        r = (r + du).clamp(l + _minSpan, 1.0);
        t = (t + dv).clamp(0.0, b - _minSpan);
      case _CropHandle.bottomLeft:
        l = (l + du).clamp(0.0, r - _minSpan);
        b = (b + dv).clamp(t + _minSpan, 1.0);
      case _CropHandle.bottomRight:
        r = (r + du).clamp(l + _minSpan, 1.0);
        b = (b + dv).clamp(t + _minSpan, 1.0);
      case _CropHandle.left:
        l = (l + du).clamp(0.0, r - _minSpan);
      case _CropHandle.right:
        r = (r + du).clamp(l + _minSpan, 1.0);
      case _CropHandle.top:
        t = (t + dv).clamp(0.0, b - _minSpan);
      case _CropHandle.bottom:
        b = (b + dv).clamp(t + _minSpan, 1.0);
      case _CropHandle.move:
        final w = r - l;
        final h = b - t;
        l = (l + du).clamp(0.0, 1.0 - w);
        t = (t + dv).clamp(0.0, 1.0 - h);
        r = l + w;
        b = t + h;
      case _CropHandle.none:
        break;
    }

    setState(() {
      _cropNorm = Rect.fromLTRB(l, t, r, b);
    });
  }

  void _onPanEnd(DragEndDetails details) {
    _activeHandle = _CropHandle.none;
    _lastPointerPos = null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Apkirpti iki vartų rėmo'),
        actions: const [
          AppVersionBadge(),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.crop_rounded,
                      color: AppColors.accent,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Patempkite kampus tiksliai iki vartų / gaminio rėmo kraštų (be stulpų), kad ${widget.widthMm} × ${widget.heightMm} mm mastelis būtų tikslus.',
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final boxSize = Size(
                    constraints.maxWidth,
                    constraints.maxHeight,
                  );
                  final imgRect = _computeImageRect(boxSize);
                  final cropPx = _cropPixelRect(imgRect);

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (d) => _onPanStart(d, boxSize),
                    onPanUpdate: (d) => _onPanUpdate(d, boxSize),
                    onPanEnd: _onPanEnd,
                    child: Stack(
                      children: [
                        Positioned.fromRect(
                          rect: imgRect,
                          child: Image.memory(
                            widget.imageBytes,
                            fit: BoxFit.fill,
                          ),
                        ),
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _CropOverlayPainter(
                              imgRect: imgRect,
                              cropPx: cropPx,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _cropNorm = const Rect.fromLTRB(0.0, 0.0, 1.0, 1.0);
                      });
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'Visas kadras',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => Navigator.of(context).pop(_cropNorm),
                      icon: const Icon(Icons.architecture_rounded, size: 19),
                      label: const Text('Kurti Blueprint (0 €)'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  const _CropOverlayPainter({
    required this.imgRect,
    required this.cropPx,
  });

  final Rect imgRect;
  final Rect cropPx;

  @override
  void paint(Canvas canvas, Size size) {
    // Dim outside area using even-odd path
    final scrimPath = Path()
      ..addRect(imgRect)
      ..addRect(cropPx)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      scrimPath,
      Paint()..color = const Color(0xA6080B10),
    );

    // Subtle rule-of-thirds alignment grid inside crop box
    final gridPaint = Paint()
      ..color = const Color(0x557DD3FC)
      ..strokeWidth = 0.8;
    for (int i = 1; i <= 2; i++) {
      final gx = cropPx.left + cropPx.width * (i / 3.0);
      final gy = cropPx.top + cropPx.height * (i / 3.0);
      canvas.drawLine(Offset(gx, cropPx.top), Offset(gx, cropPx.bottom), gridPaint);
      canvas.drawLine(Offset(cropPx.left, gy), Offset(cropPx.right, gy), gridPaint);
    }

    // Crisp crop border
    canvas.drawRect(
      cropPx,
      Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Prominent corner grab brackets & handles
    final handleFill = Paint()..color = AppColors.accent;
    final handleStroke = Paint()
      ..color = const Color(0xFF111317)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    for (final pt in [
      cropPx.topLeft,
      cropPx.topRight,
      cropPx.bottomLeft,
      cropPx.bottomRight,
    ]) {
      canvas.drawCircle(pt, 9.5, handleFill);
      canvas.drawCircle(pt, 9.5, handleStroke);
    }
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) {
    return oldDelegate.cropPx != cropPx || oldDelegate.imgRect != imgRect;
  }
}
