import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/design_config.dart';
import '../models/ornament.dart';
import '../models/placed_metal.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import 'ornament_painter.dart';

enum SelectedTemplatePart {
  frame,
  verticalBar,
  cantileverRail,
}

/// Shared world (meters) <-> canvas (pixels) projection used by both
/// [DesignCanvasPainter] and interactive hit-testing in [DizainasScreen].
class DesignCanvasTransform {
  const DesignCanvasTransform({
    required this.scale,
    required this.originX,
    required this.baseY,
  });

  final double scale;
  final double originX;
  final double baseY;

  static const double padLeft = 56.0;
  static const double padRight = 32.0;
  static const double padTop = 44.0;
  static const double padBottom = 56.0;

  factory DesignCanvasTransform.fromSize(Size size, DesignConfig config) {
    final availW = math.max(40.0, size.width - padLeft - padRight);
    final availH = math.max(40.0, size.height - padTop - padBottom);

    final totalW = math.max(config.totalStructureWidthMeters, 0.5);
    final refH = math.max(
      config.heightMeters + config.maxArchHeadroomMeters,
      0.5,
    );

    final scale = math.min(availW / totalW, availH / refH);
    final drawW = totalW * scale;
    final drawH = refH * scale;

    final originX = padLeft + (availW - drawW) / 2.0;
    final baseY = padTop + (availH + drawH) / 2.0;

    return DesignCanvasTransform(
      scale: scale,
      originX: originX,
      baseY: baseY,
    );
  }

  Offset toCanvas(double xMeters, double yMeters) {
    return Offset(originX + xMeters * scale, baseY - yMeters * scale);
  }

  Offset toWorld(Offset canvasPoint) {
    return Offset(
      (canvasPoint.dx - originX) / scale,
      (baseY - canvasPoint.dy) / scale,
    );
  }
}

class DesignCanvasPainter extends CustomPainter {
  const DesignCanvasPainter({
    required this.config,
    required this.summary,
    this.placedMetals = const [],
    this.selectedMetalId,
    this.ornaments = const [],
    this.selectedOrnamentId,
    this.selectedTemplatePart,
    this.selectedBarIndex,
    this.isDraggingArch = false,
    this.isSnappedAxis = false,
  });

  final DesignConfig config;
  final DesignSummary summary;
  final List<PlacedMetal> placedMetals;
  final String? selectedMetalId;
  final List<PlacedOrnament> ornaments;
  final String? selectedOrnamentId;
  final SelectedTemplatePart? selectedTemplatePart;
  final int? selectedBarIndex;
  final bool isDraggingArch;
  final bool isSnappedAxis;

  static const double _minorGridPx = 22.0;
  static const int _majorGridStep = 5;
  static const double rotateHandleOffsetPx = 28.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) {
      return;
    }

    _drawGrid(canvas, size);

    final transform = DesignCanvasTransform.fromSize(size, config);

    // Draw template structure only when NOT on blank sheet
    if (!config.template.isBlankSheet) {
      _drawSilhouetteFill(canvas, transform);
      _drawVerticalBars(canvas, transform);
      _drawFrames(canvas, transform);

      if (config.template.hasTwoLeaves) {
        _drawCenterSplitLine(canvas, transform);
      }

      _drawDimensions(canvas, transform);

      if (config.topShape != TopShape.straight) {
        _drawArchHandle(canvas, transform);
      }
    }

    // Draw placed custom metals from Metalai catalog
    _drawPlacedMetals(canvas, size, transform);

    // Draw placed vector ornaments
    _drawOrnaments(canvas, transform);

    // Draw selection overlay for selected ornament
    if (selectedOrnamentId != null) {
      for (final ornament in ornaments) {
        if (ornament.id == selectedOrnamentId) {
          _drawOrnamentSelectionOverlay(canvas, transform, ornament);
          break;
        }
      }
    }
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

  void _drawPlacedMetals(
    Canvas canvas,
    Size size,
    DesignCanvasTransform transform,
  ) {
    final strokeW = (0.040 * transform.scale).clamp(3.6, 7.2);

    for (final metal in placedMetals) {
      final isSelected = metal.id == selectedMetalId;
      final p1 = transform.toCanvas(metal.x1Meters, metal.y1Meters);
      final p2 = transform.toCanvas(metal.x2Meters, metal.y2Meters);

      // Subtle axis alignment guide when actively snapped horizontally or vertically
      if (isSelected && isSnappedAxis) {
        final guidePaint = Paint()
          ..color = const Color(0x5538BDF8)
          ..strokeWidth = 1.1;
        if ((p1.dy - p2.dy).abs() < 1.5) {
          canvas.drawLine(Offset(0, p1.dy), Offset(size.width, p1.dy), guidePaint);
        } else if ((p1.dx - p2.dx).abs() < 1.5) {
          canvas.drawLine(Offset(p1.dx, 0), Offset(p1.dx, size.height), guidePaint);
        }
      }

      if (isSelected) {
        canvas.drawLine(
          p1,
          p2,
          Paint()
            ..color = const Color(0x4DF59E0B)
            ..strokeWidth = strokeW + 6.0
            ..strokeCap = StrokeCap.round,
        );
      }

      // Metallic outer bar
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = isSelected ? AppColors.accent : const Color(0xFF94A3B8)
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.butt,
      );

      // Inner steel sheen line
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = isSelected ? const Color(0xFFFFF3C4) : const Color(0xFFE2E8F0)
          ..strokeWidth = math.max(1.2, strokeW * 0.34)
          ..strokeCap = StrokeCap.butt,
      );

      // Endpoint drag handles + live length label for selected placed metal
      if (isSelected) {
        for (final pt in [p1, p2]) {
          canvas.drawCircle(
            pt,
            13.0,
            Paint()..color = const Color(0x3DF59E0B),
          );
          canvas.drawCircle(
            pt,
            8.2,
            Paint()..color = AppColors.accent,
          );
          canvas.drawCircle(
            pt,
            8.2,
            Paint()
              ..color = const Color(0xFF111317)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0,
          );
        }

        // Offset length pill cleanly away from the bar
        final mid = Offset((p1.dx + p2.dx) / 2.0, (p1.dy + p2.dy) / 2.0);
        final dx = p2.dx - p1.dx;
        final dy = p2.dy - p1.dy;
        final lenPx = math.sqrt(dx * dx + dy * dy);
        final nx = lenPx > 1 ? -dy / lenPx : 0.0;
        final ny = lenPx > 1 ? dx / lenPx : -1.0;
        final labelCenter = Offset(mid.dx + nx * 18.0, mid.dy + ny * 18.0);
        final snapSuffix = isSnappedAxis
            ? ((p1.dy - p2.dy).abs() < 1.5 ? ' · 0°' : ' · 90°')
            : '';
        _drawLabel(
          canvas,
          '${formatDecimal(metal.lengthMeters)} m$snapSuffix',
          labelCenter,
        );
      }
    }
  }

  void _drawSilhouetteFill(Canvas canvas, DesignCanvasTransform transform) {
    final fillPaint = Paint()
      ..color = const Color(0x14CBD5E1)
      ..style = PaintingStyle.fill;

    if (config.template.hasTwoLeaves) {
      final halfGap = DesignConfig.doubleGateCenterGapMeters / 2.0;
      _fillSpan(
        canvas,
        transform,
        0.0,
        config.widthMeters / 2.0 - halfGap,
        fillPaint,
      );
      _fillSpan(
        canvas,
        transform,
        config.widthMeters / 2.0 + halfGap,
        config.widthMeters,
        fillPaint,
      );
    } else if (config.template.isSlidingGate) {
      _fillSpan(canvas, transform, 0.0, config.widthMeters, fillPaint);
      final tailPath = Path();
      final p0 = transform.toCanvas(config.widthMeters, 0.0);
      final p1 = transform.toCanvas(
        config.widthMeters,
        config.topHeightAt(config.widthMeters),
      );
      final p2 = transform.toCanvas(config.totalStructureWidthMeters, 0.0);
      tailPath
        ..moveTo(p0.dx, p0.dy)
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..close();
      canvas.drawPath(
        tailPath,
        Paint()
          ..color = const Color(0x0ECBD5E1)
          ..style = PaintingStyle.fill,
      );
    } else {
      _fillSpan(canvas, transform, 0.0, config.widthMeters, fillPaint);
    }
  }

  void _fillSpan(
    Canvas canvas,
    DesignCanvasTransform transform,
    double startX,
    double endX,
    Paint paint,
  ) {
    if (endX <= startX) {
      return;
    }
    canvas.drawPath(_buildLeafPath(transform, startX, endX), paint);
  }

  Path _buildLeafPath(
    DesignCanvasTransform transform,
    double startX,
    double endX,
  ) {
    const int samples = 40;
    final path = Path();
    final bl = transform.toCanvas(startX, 0.0);
    path.moveTo(bl.dx, bl.dy);

    for (int i = 0; i <= samples; i++) {
      final x = startX + (endX - startX) * (i / samples);
      final pt = transform.toCanvas(x, config.topHeightAt(x));
      path.lineTo(pt.dx, pt.dy);
    }

    final br = transform.toCanvas(endX, 0.0);
    path.lineTo(br.dx, br.dy);
    path.close();
    return path;
  }

  void _drawVerticalBars(Canvas canvas, DesignCanvasTransform transform) {
    final barStroke = (0.014 * transform.scale).clamp(1.4, 3.4);
    final normalPaint = Paint()
      ..color = const Color(0xFFD1D9E6)
      ..strokeWidth = barStroke
      ..strokeCap = StrokeCap.butt;

    final highlightGlow = Paint()
      ..color = const Color(0x55F59E0B)
      ..strokeWidth = barStroke + 5.0
      ..strokeCap = StrokeCap.round;

    final highlightPaint = Paint()
      ..color = AppColors.accent
      ..strokeWidth = math.max(2.4, barStroke + 1.0)
      ..strokeCap = StrokeCap.butt;

    final barSelected = selectedTemplatePart == SelectedTemplatePart.verticalBar;

    for (int i = 0; i < summary.verticalBars.length; i++) {
      final bar = summary.verticalBars[i];
      final p1 = transform.toCanvas(bar.xMeters, bar.bottomY);
      final p2 = transform.toCanvas(bar.xMeters, bar.topY);
      final isThisSelected = barSelected && selectedBarIndex == i;
      if (isThisSelected) {
        canvas.drawLine(p1, p2, highlightGlow);
        canvas.drawLine(p1, p2, highlightPaint);
      } else {
        canvas.drawLine(p1, p2, normalPaint);
      }
    }
  }

  void _drawFrames(Canvas canvas, DesignCanvasTransform transform) {
    final frameStroke = (0.042 * transform.scale).clamp(3.0, 6.8);
    final frameSelected = selectedTemplatePart == SelectedTemplatePart.frame;
    final railSelected =
        selectedTemplatePart == SelectedTemplatePart.cantileverRail;

    final outerFramePaint = Paint()
      ..color = frameSelected ? AppColors.accent : const Color(0xFF94A3B8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = frameSelected ? frameStroke + 1.0 : frameStroke
      ..strokeJoin = StrokeJoin.miter;

    final innerHighlightPaint = Paint()
      ..color =
          frameSelected ? const Color(0xFFFFF3C4) : const Color(0xFFE2E8F0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, frameStroke * 0.34)
      ..strokeJoin = StrokeJoin.miter;

    void drawLeaf(double startX, double endX) {
      if (endX <= startX) {
        return;
      }
      final path = _buildLeafPath(transform, startX, endX);
      if (frameSelected) {
        canvas.drawPath(
          path,
          Paint()
            ..color = const Color(0x44F59E0B)
            ..style = PaintingStyle.stroke
            ..strokeWidth = frameStroke + 6.0,
        );
      }
      canvas.drawPath(path, outerFramePaint);
      canvas.drawPath(path, innerHighlightPaint);
    }

    if (config.template.hasTwoLeaves) {
      final halfGap = DesignConfig.doubleGateCenterGapMeters / 2.0;
      drawLeaf(0.0, config.widthMeters / 2.0 - halfGap);
      drawLeaf(config.widthMeters / 2.0 + halfGap, config.widthMeters);
    } else if (config.template.isSlidingGate) {
      drawLeaf(0.0, config.widthMeters);

      final w = config.widthMeters;
      final totalW = config.totalStructureWidthMeters;
      final rightH = config.topHeightAt(w);

      final tailTop = transform.toCanvas(w, rightH);
      final tailEnd = transform.toCanvas(totalW, 0.0);
      final tailMidX = w + config.tailLengthMeters * 0.5;
      final tailMidTop = transform.toCanvas(tailMidX, rightH * 0.5);
      final tailMidBot = transform.toCanvas(tailMidX, 0.0);

      canvas.drawLine(tailTop, tailEnd, outerFramePaint);
      canvas.drawLine(tailTop, tailEnd, innerHighlightPaint);
      canvas.drawLine(tailMidBot, tailMidTop, outerFramePaint);
      canvas.drawLine(tailMidBot, tailMidTop, innerHighlightPaint);

      final railStroke = (0.075 * transform.scale).clamp(5.2, 10.5);
      final railStart = transform.toCanvas(0.0, 0.0);
      final railEnd = transform.toCanvas(totalW, 0.0);

      if (railSelected) {
        canvas.drawLine(
          railStart,
          railEnd,
          Paint()
            ..color = const Color(0x55F59E0B)
            ..strokeWidth = railStroke + 6.0
            ..strokeCap = StrokeCap.square,
        );
      }
      canvas.drawLine(
        railStart,
        railEnd,
        Paint()
          ..color = railSelected ? AppColors.accent : const Color(0xFF64748B)
          ..strokeWidth = railStroke
          ..strokeCap = StrokeCap.square,
      );
      canvas.drawLine(
        railStart,
        railEnd,
        Paint()
          ..color = railSelected ? const Color(0xFFFFF3C4) : AppColors.accent
          ..strokeWidth = math.max(1.8, railStroke * 0.28)
          ..strokeCap = StrokeCap.square,
      );

      final roller1 =
          transform.toCanvas(w + config.tailLengthMeters * 0.22, -0.045);
      final roller2 =
          transform.toCanvas(w + config.tailLengthMeters * 0.80, -0.045);
      final rollerPaint = Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.fill;
      final rollerRadius = (0.032 * transform.scale).clamp(2.6, 5.0);
      canvas.drawCircle(roller1, rollerRadius, rollerPaint);
      canvas.drawCircle(roller2, rollerRadius, rollerPaint);
    } else {
      drawLeaf(0.0, config.widthMeters);
    }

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
        final pt = transform.toCanvas(x, config.topHeightAt(x));
        if (i == 0) {
          railPath.moveTo(pt.dx, pt.dy);
        } else {
          railPath.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(railPath, railPaint);
    }
  }

  void _drawCenterSplitLine(Canvas canvas, DesignCanvasTransform transform) {
    final cx = config.widthMeters / 2.0;
    final top = transform.toCanvas(cx, config.topHeightAt(cx) + 0.08);
    final bottom = transform.toCanvas(cx, -0.06);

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

  void _drawOrnaments(Canvas canvas, DesignCanvasTransform transform) {
    final metalStroke = (0.016 * transform.scale).clamp(1.8, 3.6);

    for (final ornament in ornaments) {
      final isSelected = ornament.id == selectedOrnamentId;
      final center = transform.toCanvas(
        ornament.centerXMeters,
        ornament.centerYMeters,
      );
      final wPx = ornament.widthMeters * transform.scale;
      final hPx = ornament.heightMeters * transform.scale;

      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(ornament.rotationRadians);

      final path = buildOrnamentPath(
        ornament.type,
        wPx,
        hPx,
        flippedX: ornament.flippedX,
      );

      final paint = Paint()
        ..color = isSelected ? AppColors.accent : const Color(0xFFF1F5F9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = metalStroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      canvas.drawPath(path, paint);
      canvas.restore();
    }
  }

  void _drawOrnamentSelectionOverlay(
    Canvas canvas,
    DesignCanvasTransform transform,
    PlacedOrnament ornament,
  ) {
    final center = transform.toCanvas(
      ornament.centerXMeters,
      ornament.centerYMeters,
    );
    final hw = (ornament.widthMeters * transform.scale) / 2.0;
    final hh = (ornament.heightMeters * transform.scale) / 2.0;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(ornament.rotationRadians);

    final boxRect = Rect.fromLTRB(-hw, -hh, hw, hh);
    canvas.drawRect(
      boxRect,
      Paint()
        ..color = const Color(0xCCF59E0B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    final topMid = Offset(0, -hh);
    final rotCenter = Offset(0, -hh - rotateHandleOffsetPx);
    canvas.drawLine(
      topMid,
      rotCenter,
      Paint()
        ..color = AppColors.accent
        ..strokeWidth = 1.5,
    );
    canvas.drawCircle(rotCenter, 9.0, Paint()..color = AppColors.accent);
    canvas.drawCircle(
      rotCenter,
      9.0,
      Paint()
        ..color = const Color(0xFF111317)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
    canvas.drawArc(
      Rect.fromCircle(center: rotCenter, radius: 4.3),
      -math.pi * 0.75,
      math.pi * 1.45,
      false,
      Paint()
        ..color = const Color(0xFF111317)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );

    final handleFill = Paint()..color = AppColors.accent;
    final handleBorder = Paint()
      ..color = const Color(0xFF111317)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;

    for (final pt in [
      Offset(-hw, -hh),
      Offset(hw, -hh),
      Offset(hw, hh),
      Offset(-hw, hh),
    ]) {
      canvas.drawCircle(pt, 6.0, handleFill);
      canvas.drawCircle(pt, 6.0, handleBorder);
    }

    for (final pt in [
      Offset(0, -hh),
      Offset(hw, 0),
      Offset(0, hh),
      Offset(-hw, 0),
    ]) {
      final rect = Rect.fromCenter(center: pt, width: 10.0, height: 10.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()..color = const Color(0xFFF3F4F6),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        handleBorder,
      );
    }

    canvas.restore();
  }

  void _drawArchHandle(Canvas canvas, DesignCanvasTransform transform) {
    final cx = config.widthMeters / 2.0;
    final cy = summary.centerHeightMeters;
    final pt = transform.toCanvas(cx, cy);

    canvas.drawCircle(
      pt,
      isDraggingArch ? 16.0 : 13.0,
      Paint()..color = const Color(0x4DF59E0B),
    );
    canvas.drawCircle(pt, 9.5, Paint()..color = AppColors.accent);
    canvas.drawCircle(
      pt,
      9.5,
      Paint()
        ..color = const Color(0xFF111317)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    final iconPaint = Paint()
      ..color = const Color(0xFF111317)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(pt.dx, pt.dy - 4.2),
      Offset(pt.dx, pt.dy + 4.2),
      iconPaint,
    );
    canvas.drawLine(
      Offset(pt.dx - 2.6, pt.dy - 1.8),
      Offset(pt.dx, pt.dy - 4.2),
      iconPaint,
    );
    canvas.drawLine(
      Offset(pt.dx + 2.6, pt.dy - 1.8),
      Offset(pt.dx, pt.dy - 4.2),
      iconPaint,
    );
    canvas.drawLine(
      Offset(pt.dx - 2.6, pt.dy + 1.8),
      Offset(pt.dx, pt.dy + 4.2),
      iconPaint,
    );
    canvas.drawLine(
      Offset(pt.dx + 2.6, pt.dy + 1.8),
      Offset(pt.dx, pt.dy + 4.2),
      iconPaint,
    );

    final deltaCm =
        ((summary.centerHeightMeters - summary.edgeHeightMeters) * 100).round();
    final sign = deltaCm >= 0 ? '+' : '';
    _drawLabel(
      canvas,
      '$sign$deltaCm cm (${formatDecimal(summary.centerHeightMeters)} m)',
      Offset(pt.dx, pt.dy - 21),
    );
  }

  void _drawDimensions(Canvas canvas, DesignCanvasTransform transform) {
    final dimLinePaint = Paint()
      ..color = AppColors.accent
      ..strokeWidth = 1.2;

    final extLinePaint = Paint()
      ..color = const Color(0x80F59E0B)
      ..strokeWidth = 0.9;

    final leftBottom = transform.toCanvas(0.0, 0.0);
    final openRightBottom = transform.toCanvas(config.widthMeters, 0.0);
    final dimY = leftBottom.dy + 26.0;

    if (config.template.isSlidingGate) {
      final tailEndBottom = transform.toCanvas(
        config.totalStructureWidthMeters,
        0.0,
      );

      canvas.drawLine(
        Offset(leftBottom.dx, leftBottom.dy + 6),
        Offset(leftBottom.dx, dimY + 5),
        extLinePaint,
      );
      canvas.drawLine(
        Offset(openRightBottom.dx, openRightBottom.dy + 6),
        Offset(openRightBottom.dx, dimY + 5),
        extLinePaint,
      );
      canvas.drawLine(
        Offset(tailEndBottom.dx, tailEndBottom.dy + 6),
        Offset(tailEndBottom.dx, dimY + 5),
        extLinePaint,
      );

      _drawArrowLine(
        canvas,
        Offset(leftBottom.dx, dimY),
        Offset(openRightBottom.dx, dimY),
        dimLinePaint,
      );
      _drawArrowLine(
        canvas,
        Offset(openRightBottom.dx, dimY),
        Offset(tailEndBottom.dx, dimY),
        dimLinePaint,
      );

      _drawLabel(
        canvas,
        '${formatDecimal(config.widthMeters)} m',
        Offset((leftBottom.dx + openRightBottom.dx) / 2.0, dimY + 13),
      );
      _drawLabel(
        canvas,
        '+${formatDecimal(config.tailLengthMeters)} m',
        Offset((openRightBottom.dx + tailEndBottom.dx) / 2.0, dimY + 13),
      );
    } else {
      canvas.drawLine(
        Offset(leftBottom.dx, leftBottom.dy + 5),
        Offset(leftBottom.dx, dimY + 5),
        extLinePaint,
      );
      canvas.drawLine(
        Offset(openRightBottom.dx, openRightBottom.dy + 5),
        Offset(openRightBottom.dx, dimY + 5),
        extLinePaint,
      );
      _drawArrowLine(
        canvas,
        Offset(leftBottom.dx, dimY),
        Offset(openRightBottom.dx, dimY),
        dimLinePaint,
      );

      final widthLabel = config.template.hasTwoLeaves
          ? '${formatDecimal(config.widthMeters)} m (${formatDecimal(config.widthMeters / 2)} + ${formatDecimal(config.widthMeters / 2)})'
          : '${formatDecimal(config.widthMeters)} m';
      _drawLabel(
        canvas,
        widthLabel,
        Offset((leftBottom.dx + openRightBottom.dx) / 2.0, dimY + 13),
      );
    }

    final leftHeight = summary.edgeHeightMeters;
    final leftTop = transform.toCanvas(0.0, leftHeight);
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
          fontSize: 11.0,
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
          fontSize: 11.0,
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
    return true;
  }
}
