import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/design_config.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

class DesignCanvasPainter extends CustomPainter {
  const DesignCanvasPainter({
    required this.config,
    required this.summary,
  });

  final DesignConfig config;
  final DesignSummary summary;

  static const double _minorGridPx = 22.0;
  static const int _majorGridStep = 5;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) {
      return;
    }

    _drawGrid(canvas, size);

    // Reserve padding for CAD dimension arrows & labels
    const double padLeft = 58.0;
    const double padRight = 32.0;
    const double padTop = 34.0;
    const double padBottom = 52.0;

    final availW = math.max(40.0, size.width - padLeft - padRight);
    final availH = math.max(40.0, size.height - padTop - padBottom);

    final maxGeomH = math.max(config.heightMeters, 0.5);
    final maxGeomW = math.max(config.widthMeters, 0.5);

    final scale = math.min(availW / maxGeomW, availH / maxGeomH);
    final drawW = maxGeomW * scale;
    final drawH = maxGeomH * scale;

    final originX = padLeft + (availW - drawW) / 2.0;
    final baseY = padTop + (availH + drawH) / 2.0;

    Offset toCanvas(double xMeters, double yMeters) {
      return Offset(originX + xMeters * scale, baseY - yMeters * scale);
    }

    // 1. Subtle fill inside the gate/fence silhouette so it stands out from grid
    _drawSilhouetteFill(canvas, toCanvas);

    // 2. Vertical infill bars
    _drawVerticalBars(canvas, toCanvas, scale);

    // 3. Outer metallic frame (single span or two leaves)
    _drawFrames(canvas, toCanvas, scale);

    // 4. Center split indicator for double gate
    if (config.template.hasTwoLeaves) {
      _drawCenterSplitLine(canvas, toCanvas);
    }

    // 5. CAD Dimension lines and labels
    _drawDimensions(canvas, toCanvas, scale);
  }

  void _drawGrid(Canvas canvas, Size size) {
    final minorPaint = Paint()
      ..color = AppColors.gridMinor
      ..strokeWidth = 1.0;

    final majorPaint = Paint()
      ..color = AppColors.gridMajor
      ..strokeWidth = 1.1;

    final cols = (size.width / _minorGridPx).ceil();
    for (int i = 0; i <= cols; i++) {
      final x = i * _minorGridPx;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        i % _majorGridStep == 0 ? majorPaint : minorPaint,
      );
    }

    final rows = (size.height / _minorGridPx).ceil();
    for (int j = 0; j <= rows; j++) {
      final y = j * _minorGridPx;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        j % _majorGridStep == 0 ? majorPaint : minorPaint,
      );
    }
  }

  void _drawSilhouetteFill(
    Canvas canvas,
    Offset Function(double x, double y) toCanvas,
  ) {
    final fillPaint = Paint()
      ..color = const Color(0x14CBD5E1)
      ..style = PaintingStyle.fill;

    if (config.template.hasTwoLeaves) {
      final halfGap = DesignConfig.doubleGateCenterGapMeters / 2.0;
      _fillSpan(canvas, toCanvas, 0.0, config.widthMeters / 2.0 - halfGap, fillPaint);
      _fillSpan(
        canvas,
        toCanvas,
        config.widthMeters / 2.0 + halfGap,
        config.widthMeters,
        fillPaint,
      );
    } else {
      _fillSpan(canvas, toCanvas, 0.0, config.widthMeters, fillPaint);
    }
  }

  void _fillSpan(
    Canvas canvas,
    Offset Function(double x, double y) toCanvas,
    double startX,
    double endX,
    Paint paint,
  ) {
    if (endX <= startX) {
      return;
    }
    final path = _buildLeafPath(toCanvas, startX, endX);
    canvas.drawPath(path, paint);
  }

  Path _buildLeafPath(
    Offset Function(double x, double y) toCanvas,
    double startX,
    double endX,
  ) {
    const int samples = 36;
    final path = Path();
    final bl = toCanvas(startX, 0.0);
    path.moveTo(bl.dx, bl.dy);

    for (int i = 0; i <= samples; i++) {
      final x = startX + (endX - startX) * (i / samples);
      final p = toCanvas(x, config.topHeightAt(x));
      path.lineTo(p.dx, p.dy);
    }

    final br = toCanvas(endX, 0.0);
    path.lineTo(br.dx, br.dy);
    path.close();
    return path;
  }

  void _drawVerticalBars(
    Canvas canvas,
    Offset Function(double x, double y) toCanvas,
    double scale,
  ) {
    final barStroke = (0.014 * scale).clamp(1.4, 3.4);
    final barPaint = Paint()
      ..color = const Color(0xFFD1D9E6)
      ..strokeWidth = barStroke
      ..strokeCap = StrokeCap.butt;

    for (final bar in summary.verticalBars) {
      final p1 = toCanvas(bar.xMeters, bar.bottomY);
      final p2 = toCanvas(bar.xMeters, bar.topY);
      canvas.drawLine(p1, p2, barPaint);
    }
  }

  void _drawFrames(
    Canvas canvas,
    Offset Function(double x, double y) toCanvas,
    double scale,
  ) {
    final frameStroke = (0.042 * scale).clamp(3.0, 7.0);

    final outerFramePaint = Paint()
      ..color = const Color(0xFF94A3B8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = frameStroke
      ..strokeJoin = StrokeJoin.miter;

    final innerHighlightPaint = Paint()
      ..color = const Color(0xFFE2E8F0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, frameStroke * 0.35)
      ..strokeJoin = StrokeJoin.miter;

    void drawLeaf(double startX, double endX) {
      if (endX <= startX) {
        return;
      }
      final path = _buildLeafPath(toCanvas, startX, endX);
      canvas.drawPath(path, outerFramePaint);
      canvas.drawPath(path, innerHighlightPaint);
    }

    if (config.template.hasTwoLeaves) {
      final halfGap = DesignConfig.doubleGateCenterGapMeters / 2.0;
      drawLeaf(0.0, config.widthMeters / 2.0 - halfGap);
      drawLeaf(config.widthMeters / 2.0 + halfGap, config.widthMeters);
    } else {
      drawLeaf(0.0, config.widthMeters);
    }

    // Accent top handrail slightly for balcony railing
    if (config.template == DesignTemplate.balconyRailing) {
      final railPaint = Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, frameStroke * 0.45)
        ..strokeCap = StrokeCap.round;

      final railPath = Path();
      const samples = 36;
      for (int i = 0; i <= samples; i++) {
        final x = config.widthMeters * (i / samples);
        final p = toCanvas(x, config.topHeightAt(x));
        if (i == 0) {
          railPath.moveTo(p.dx, p.dy);
        } else {
          railPath.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(railPath, railPaint);
    }
  }

  void _drawCenterSplitLine(
    Canvas canvas,
    Offset Function(double x, double y) toCanvas,
  ) {
    final cx = config.widthMeters / 2.0;
    final top = toCanvas(cx, config.topHeightAt(cx) + 0.08);
    final bottom = toCanvas(cx, -0.06);

    final dashPaint = Paint()
      ..color = AppColors.accent
      ..strokeWidth = 1.4;

    const double dashLen = 6.0;
    const double gapLen = 4.0;
    double y = top.dy;
    while (y < bottom.dy) {
      final nextY = math.min(y + dashLen, bottom.dy);
      canvas.drawLine(Offset(top.dx, y), Offset(top.dx, nextY), dashPaint);
      y += dashLen + gapLen;
    }
  }

  void _drawDimensions(
    Canvas canvas,
    Offset Function(double x, double y) toCanvas,
    double scale,
  ) {
    final dimLinePaint = Paint()
      ..color = AppColors.accent
      ..strokeWidth = 1.2;

    final extLinePaint = Paint()
      ..color = const Color(0x80F59E0B)
      ..strokeWidth = 0.9;

    // Bottom width dimension
    final leftBottom = toCanvas(0.0, 0.0);
    final rightBottom = toCanvas(config.widthMeters, 0.0);
    final dimY = leftBottom.dy + 24.0;

    canvas.drawLine(
      Offset(leftBottom.dx, leftBottom.dy + 5),
      Offset(leftBottom.dx, dimY + 5),
      extLinePaint,
    );
    canvas.drawLine(
      Offset(rightBottom.dx, rightBottom.dy + 5),
      Offset(rightBottom.dx, dimY + 5),
      extLinePaint,
    );
    _drawArrowLine(
      canvas,
      Offset(leftBottom.dx, dimY),
      Offset(rightBottom.dx, dimY),
      dimLinePaint,
    );

    final widthLabel = config.template.hasTwoLeaves
        ? '${formatDecimal(config.widthMeters)} m (${formatDecimal(config.widthMeters / 2)} + ${formatDecimal(config.widthMeters / 2)})'
        : '${formatDecimal(config.widthMeters)} m';
    _drawLabel(
      canvas,
      widthLabel,
      Offset((leftBottom.dx + rightBottom.dx) / 2.0, dimY + 13),
    );

    // Left height dimension
    final leftHeight = summary.edgeHeightMeters;
    final leftTop = toCanvas(0.0, leftHeight);
    final dimX = leftBottom.dx - 24.0;

    canvas.drawLine(
      Offset(leftBottom.dx - 5, leftBottom.dy),
      Offset(dimX - 5, leftBottom.dy),
      extLinePaint,
    );
    canvas.drawLine(
      Offset(leftTop.dx - 5, leftTop.dy),
      Offset(dimX - 5, leftTop.dy),
      extLinePaint,
    );
    _drawArrowLine(
      canvas,
      Offset(dimX, leftBottom.dy),
      Offset(dimX, leftTop.dy),
      dimLinePaint,
    );

    _drawRotatedLabel(
      canvas,
      '${formatDecimal(leftHeight)} m',
      Offset(dimX - 14, (leftBottom.dy + leftTop.dy) / 2.0),
    );

    // If arched or concave, also label center height at the top center
    if ((summary.centerHeightMeters - summary.edgeHeightMeters).abs() > 0.01) {
      final centerTop = toCanvas(
        config.widthMeters / 2.0,
        summary.centerHeightMeters,
      );
      _drawLabel(
        canvas,
        'H vid.: ${formatDecimal(summary.centerHeightMeters)} m',
        Offset(centerTop.dx, centerTop.dy - 14),
      );
    }
  }

  void _drawArrowLine(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint,
  ) {
    canvas.drawLine(start, end, paint);
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length < 8) {
      return;
    }

    final ux = dx / length;
    final uy = dy / length;
    const double arrowSize = 6.0;
    const double arrowHalfW = 3.0;

    void drawHead(Offset tip, double dirX, double dirY) {
      final base = Offset(tip.dx - dirX * arrowSize, tip.dy - dirY * arrowSize);
      final perpX = -dirY * arrowHalfW;
      final perpY = dirX * arrowHalfW;
      final path = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(base.dx + perpX, base.dy + perpY)
        ..lineTo(base.dx - perpX, base.dy - perpY)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..color = paint.color
          ..style = PaintingStyle.fill,
      );
    }

    drawHead(end, ux, uy);
    drawHead(start, -ux, -uy);
  }

  void _drawLabel(Canvas canvas, String text, Offset center) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: AppColors.accent,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final rect = Rect.fromCenter(
      center: center,
      width: painter.width + 10,
      height: painter.height + 4,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(5)),
      Paint()..color = const Color(0xD90E131A),
    );
    painter.paint(
      canvas,
      Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
    );
  }

  void _drawRotatedLabel(Canvas canvas, String text, Offset center) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: AppColors.accent,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-math.pi / 2);
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: painter.width + 10,
      height: painter.height + 4,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(5)),
      Paint()..color = const Color(0xD90E131A),
    );
    painter.paint(
      canvas,
      Offset(-painter.width / 2, -painter.height / 2),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant DesignCanvasPainter oldDelegate) {
    return oldDelegate.config.template != config.template ||
        oldDelegate.config.widthMeters != config.widthMeters ||
        oldDelegate.config.heightMeters != config.heightMeters ||
        oldDelegate.config.barSpacingCm != config.barSpacingCm ||
        oldDelegate.config.topShape != config.topShape;
  }
}
