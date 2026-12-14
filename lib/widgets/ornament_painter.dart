import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/ornament.dart';
import '../theme/app_theme.dart';

/// Builds a crisp vector [Path] for [type] directly in pixel space
/// centered at (0, 0) within [-widthPx/2, widthPx/2] x [-heightPx/2, heightPx/2].
///
/// Constructing geometry in final pixel coordinates avoids non-uniform
/// `canvas.scale` transforms, keeping the forged metal stroke thickness
/// completely constant regardless of width/height stretching.
Path buildOrnamentPath(
  OrnamentType type,
  double widthPx,
  double heightPx, {
  bool flippedX = false,
}) {
  final hw = widthPx / 2.0;
  final hh = heightPx / 2.0;
  final flip = flippedX ? -1.0 : 1.0;

  Offset p(double nx, double ny) => Offset(nx * flip * hw, ny * hh);

  void addCubic(
    Path path,
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    final c1 = p(x1, y1);
    final c2 = p(x2, y2);
    final e = p(x3, y3);
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, e.dx, e.dy);
  }

  final path = Path();

  switch (type) {
    case OrnamentType.cScroll:
      // Top spiral curl -> main C spine -> bottom spiral curl
      final start = p(0.32, -0.52);
      path.moveTo(start.dx, start.dy);
      addCubic(path, 0.50, -0.45, 0.72, -0.65, 0.56, -0.84);
      addCubic(path, 0.36, -1.02, -0.18, -0.96, -0.50, -0.64);
      addCubic(path, -0.88, -0.26, -0.88, 0.26, -0.50, 0.64);
      addCubic(path, -0.18, 0.96, 0.36, 1.02, 0.56, 0.84);
      addCubic(path, 0.72, 0.65, 0.50, 0.45, 0.32, 0.52);
      break;

    case OrnamentType.sScroll:
      // Graceful forged S-scroll with curled volutes at both ends
      final start = p(0.30, -0.62);
      path.moveTo(start.dx, start.dy);
      addCubic(path, 0.58, -0.52, 0.78, -0.78, 0.46, -0.94);
      addCubic(path, 0.08, -1.08, -0.56, -0.76, -0.34, -0.30);
      addCubic(path, -0.16, 0.06, 0.16, -0.06, 0.34, 0.30);
      addCubic(path, 0.56, 0.76, -0.08, 1.08, -0.46, 0.94);
      addCubic(path, -0.78, 0.78, -0.58, 0.52, -0.30, 0.62);
      break;

    case OrnamentType.doubleSWave:
      // Continuous double-S wave spanning horizontally with scrolled ends
      final start = p(-0.78, 0.34);
      path.moveTo(start.dx, start.dy);
      addCubic(path, -0.96, 0.52, -0.96, 0.05, -0.74, -0.28);
      addCubic(path, -0.48, -0.72, -0.18, -0.72, 0.0, 0.0);
      addCubic(path, 0.18, 0.72, 0.48, 0.72, 0.74, 0.28);
      addCubic(path, 0.96, -0.05, 0.96, -0.52, 0.78, -0.34);

      // Subtle inner decorative wave echo
      final start2 = p(-0.46, 0.58);
      path.moveTo(start2.dx, start2.dy);
      addCubic(path, -0.22, 0.74, -0.04, 0.40, 0.0, 0.0);
      addCubic(path, 0.04, -0.40, 0.22, -0.74, 0.46, -0.58);
      break;

    case OrnamentType.circleRing:
      path.addOval(Rect.fromCenter(center: Offset.zero, width: widthPx, height: heightPx));
      // Small forged weld collar line at bottom of ring
      final cLeft = p(-0.18, 0.92);
      final cRight = p(0.18, 0.92);
      path.moveTo(cLeft.dx, cLeft.dy);
      path.lineTo(cRight.dx, cRight.dy);
      break;

    case OrnamentType.rosette:
      // 4 symmetrical forged petals (top, right, bottom, left) + center boss
      void addPetal(double angleRad) {
        final cosA = math.cos(angleRad);
        final sinA = math.sin(angleRad);
        Offset rot(double lx, double ly) {
          final rx = lx * cosA - ly * sinA;
          final ry = lx * sinA + ly * cosA;
          return p(rx, ry);
        }

        final o = rot(0.0, -0.18);
        final c1 = rot(-0.42, -0.32);
        final c2 = rot(-0.42, -0.88);
        final tip = rot(0.0, -0.98);
        final c3 = rot(0.42, -0.88);
        final c4 = rot(0.42, -0.32);

        path.moveTo(o.dx, o.dy);
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, tip.dx, tip.dy);
        path.cubicTo(c3.dx, c3.dy, c4.dx, c4.dy, o.dx, o.dy);
      }

      for (int i = 0; i < 4; i++) {
        addPetal(i * math.pi / 2.0);
      }
      // Diagonal accent petals
      for (int i = 0; i < 4; i++) {
        final angle = (i * math.pi / 2.0) + math.pi / 4.0;
        final inner = p(math.cos(angle) * 0.22, math.sin(angle) * 0.22);
        final outer = p(math.cos(angle) * 0.62, math.sin(angle) * 0.62);
        path.moveTo(inner.dx, inner.dy);
        path.lineTo(outer.dx, outer.dy);
      }
      // Center boss circle
      path.addOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: widthPx * 0.24,
          height: heightPx * 0.24,
        ),
      );
      break;

    case OrnamentType.spearhead:
      // Pointed wrought-iron finial with flared base barbs & collar
      final tip = p(0.0, -0.98);
      path.moveTo(tip.dx, tip.dy);
      addCubic(path, 0.24, -0.58, 0.56, -0.20, 0.72, 0.12);
      addCubic(path, 0.42, 0.04, 0.26, 0.20, 0.18, 0.56);
      final baseR = p(0.18, 0.96);
      final baseL = p(-0.18, 0.96);
      path.lineTo(baseR.dx, baseR.dy);
      path.moveTo(baseL.dx, baseL.dy);
      final neckL = p(-0.18, 0.56);
      path.lineTo(neckL.dx, neckL.dy);
      addCubic(path, -0.26, 0.20, -0.42, 0.04, -0.72, 0.12);
      addCubic(path, -0.56, -0.20, -0.24, -0.58, 0.0, -0.98);

      // Center rib + base collar
      final ribTop = p(0.0, -0.68);
      final ribBot = p(0.0, 0.52);
      path.moveTo(ribTop.dx, ribTop.dy);
      path.lineTo(ribBot.dx, ribBot.dy);
      final colL = p(-0.34, 0.66);
      final colR = p(0.34, 0.66);
      path.moveTo(colL.dx, colL.dy);
      path.lineTo(colR.dx, colR.dy);
      break;

    case OrnamentType.basket:
      // Forged 4-bar twisted basket / pinecone
      final topCenter = p(0.0, -0.94);
      final botCenter = p(0.0, 0.94);

      // Outer left & right bowed bars
      path.moveTo(topCenter.dx, topCenter.dy);
      addCubic(path, -0.82, -0.52, -0.82, 0.52, 0.0, 0.94);
      path.moveTo(topCenter.dx, topCenter.dy);
      addCubic(path, 0.82, -0.52, 0.82, 0.52, 0.0, 0.94);

      // Inner twisted bars
      path.moveTo(topCenter.dx, topCenter.dy);
      addCubic(path, -0.44, -0.35, 0.44, 0.35, 0.0, 0.94);
      path.moveTo(topCenter.dx, topCenter.dy);
      addCubic(path, 0.44, -0.35, -0.44, 0.35, 0.0, 0.94);

      // Top & bottom forged collars
      final tL = p(-0.28, -0.82);
      final tR = p(0.28, -0.82);
      final bL = p(-0.28, 0.82);
      final bR = p(0.28, 0.82);
      path.moveTo(tL.dx, tL.dy);
      path.lineTo(tR.dx, tR.dy);
      path.moveTo(bL.dx, bL.dy);
      path.lineTo(bR.dx, bR.dy);
      path.moveTo(botCenter.dx, botCenter.dy);
      break;

    case OrnamentType.forgedLeaf:
      // Graceful curved forged leaf with stem & central vein
      final stem = p(-0.56, 0.94);
      path.moveTo(stem.dx, stem.dy);
      addCubic(path, -0.40, 0.62, -0.24, 0.42, -0.14, 0.32);

      // Upper edge to pointed tip
      addCubic(path, -0.68, 0.05, -0.62, -0.62, 0.52, -0.94);
      // Lower edge back to leaf base
      addCubic(path, 0.66, -0.18, 0.46, 0.48, -0.14, 0.32);

      // Central curved vein
      final veinStart = p(-0.14, 0.32);
      path.moveTo(veinStart.dx, veinStart.dy);
      addCubic(path, 0.02, -0.12, 0.22, -0.46, 0.42, -0.78);
      break;
  }

  return path;
}

class OrnamentPreviewPainter extends CustomPainter {
  const OrnamentPreviewPainter({
    required this.type,
    this.color = AppColors.accent,
  });

  final OrnamentType type;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * 0.74;
    final h = size.height * 0.74;
    canvas.save();
    canvas.translate(size.width / 2.0, size.height / 2.0);
    final path = buildOrnamentPath(type, w, h);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant OrnamentPreviewPainter oldDelegate) {
    return oldDelegate.type != type || oldDelegate.color != color;
  }
}
