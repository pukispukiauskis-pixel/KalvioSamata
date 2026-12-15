import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/design_config.dart';
import '../models/ornament.dart';
import '../models/placed_metal.dart';
import '../services/design_2d_handoff.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import 'ornament_painter.dart';

enum SelectedTemplatePart {
  frame,
  verticalBar,
  cantileverRail,
  underArchStrip,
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
  static const double padTop = 46.0;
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
    this.activeTopControlPointId,
    this.isDraggingArch = false,
    this.isDraggingUnderArchStrip = false,
    this.isSnappedAxis = false,
    this.viewMode = DesignCanvasViewMode.workshop,
    this.tracingImage,
    this.showTracingImage = true,
    this.tracingOpacity = 0.42,
    this.stampDate,
  });

  static const Color blueprintBackground = Color(0xFF0D2B4E);
  static const Color workshopBackground = Color(0xFF0E131A);
  static const Color _blueprintCyan = Color(0xFF7DD3FC);
  static const Color _blueprintWhite = Color(0xFFF0F9FF);

  final DesignConfig config;
  final DesignSummary summary;
  final List<PlacedMetal> placedMetals;
  final String? selectedMetalId;
  final List<PlacedOrnament> ornaments;
  final String? selectedOrnamentId;
  final SelectedTemplatePart? selectedTemplatePart;
  final int? selectedBarIndex;
  final String? activeTopControlPointId;
  final bool isDraggingArch;
  final bool isDraggingUnderArchStrip;
  final bool isSnappedAxis;
  final DesignCanvasViewMode viewMode;
  final ui.Image? tracingImage;
  final bool showTracingImage;
  final double tracingOpacity;
  final DateTime? stampDate;

  bool get _isBlueprint => viewMode == DesignCanvasViewMode.blueprint;

  static const double _minorGridPx = 22.0;
  static const int _majorGridStep = 5;
  static const double rotateHandleOffsetPx = 28.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) {
      return;
    }

    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = _isBlueprint ? blueprintBackground : workshopBackground,
    );

    _drawGrid(canvas, size);

    final transform = DesignCanvasTransform.fromSize(size, config);

    if (tracingImage != null && showTracingImage) {
      _drawTracingOverlay(canvas, transform, tracingImage!);
    }

    if (!config.template.isBlankSheet) {
      _drawSilhouetteFill(canvas, transform);
      _drawVerticalBars(canvas, transform);

      if (config.hasUnderArchStrip) {
        _drawUnderArchStrip(canvas, transform);
      }

      _drawFrames(canvas, transform);

      if (config.template.hasTwoLeaves) {
        _drawCenterSplitLine(canvas, transform);
      }

      _drawDimensions(canvas, transform);
      _drawTopBendHandles(canvas, transform);
    }

    _drawPlacedMetals(canvas, size, transform);
    _drawOrnaments(canvas, transform);

    if (selectedOrnamentId != null) {
      for (final ornament in ornaments) {
        if (ornament.id == selectedOrnamentId) {
          _drawOrnamentSelectionOverlay(canvas, transform, ornament);
          break;
        }
      }
    }

    if (_isBlueprint) {
      _drawBlueprintTitleStamp(canvas, size);
    }
  }

  void _drawGrid(Canvas canvas, Size size) {
    final double minorStep = _isBlueprint ? 11.0 : _minorGridPx;
    final minorPaint = Paint()
      ..color = _isBlueprint ? const Color(0xFF153B66) : AppColors.gridMinor
      ..strokeWidth = _isBlueprint ? 0.7 : 1.0;

    final majorPaint = Paint()
      ..color = _isBlueprint ? const Color(0xFF215287) : AppColors.gridMajor
      ..strokeWidth = _isBlueprint ? 1.15 : 1.1;

    final cols = (size.width / minorStep).ceil();
    for (int i = 0; i <= cols; i++) {
      final x = i * minorStep;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        i % _majorGridStep == 0 ? majorPaint : minorPaint,
      );
    }

    final rows = (size.height / minorStep).ceil();
    for (int j = 0; j <= rows; j++) {
      final y = j * minorStep;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        j % _majorGridStep == 0 ? majorPaint : minorPaint,
      );
    }

    if (_isBlueprint) {
      // Crisp double engineering border frame around the blueprint sheet
      final outerRect = Rect.fromLTWH(5, 5, size.width - 10, size.height - 10);
      final innerRect = Rect.fromLTWH(9, 9, size.width - 18, size.height - 18);
      canvas.drawRect(
        outerRect,
        Paint()
          ..color = const Color(0x997DD3FC)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      canvas.drawRect(
        innerRect,
        Paint()
          ..color = const Color(0x4D7DD3FC)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
    }
  }

  void _drawTracingOverlay(
    Canvas canvas,
    DesignCanvasTransform transform,
    ui.Image image,
  ) {
    // Compute exact product bounding box in world coordinates so the tracing photo
    // aligns directly behind the frame, arch, bars, and ornaments.
    double peakH = config.heightMeters;
    if (!config.template.isBlankSheet) {
      for (int i = 0; i <= 24; i++) {
        final x = config.widthMeters * (i / 24.0);
        peakH = math.max(peakH, config.topHeightAt(x));
      }
    }

    final topLeft = transform.toCanvas(0.0, peakH);
    final bottomRight = transform.toCanvas(config.widthMeters, 0.0);
    final dstRect = Rect.fromLTRB(
      topLeft.dx,
      topLeft.dy,
      bottomRight.dx,
      bottomRight.dy,
    );
    final srcRect = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );

    final alpha = tracingOpacity.clamp(0.10, 0.80);
    canvas.drawImageRect(
      image,
      srcRect,
      dstRect,
      Paint()
        ..color = Color.fromRGBO(255, 255, 255, alpha)
        ..filterQuality = FilterQuality.medium,
    );

    // Subtle dashed frame showing exact photo bounds in Dirbtuvė mode
    canvas.drawRect(
      dstRect,
      Paint()
        ..color = const Color(0x40F59E0B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  void _drawUnderArchStrip(Canvas canvas, DesignCanvasTransform transform) {
    final isSelected =
        selectedTemplatePart == SelectedTemplatePart.underArchStrip;
    final stripStroke = (0.032 * transform.scale).clamp(2.8, 5.2);

    Path buildStripSpan(double startX, double endX) {
      const samples = 48;
      final path = Path();
      for (int i = 0; i <= samples; i++) {
        final x = startX + (endX - startX) * (i / samples);
        final pt = transform.toCanvas(x, config.underArchStripHeightAt(x));
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      return path;
    }

    final paths = <Path>[];
    if (config.template.hasTwoLeaves) {
      final halfGap = DesignConfig.doubleGateCenterGapMeters / 2.0;
      paths.add(
        buildStripSpan(
          DesignConfig.frameProfileThicknessMeters,
          config.widthMeters / 2.0 - halfGap - DesignConfig.frameProfileThicknessMeters,
        ),
      );
      paths.add(
        buildStripSpan(
          config.widthMeters / 2.0 + halfGap + DesignConfig.frameProfileThicknessMeters,
          config.widthMeters - DesignConfig.frameProfileThicknessMeters,
        ),
      );
    } else {
      paths.add(
        buildStripSpan(
          DesignConfig.frameProfileThicknessMeters,
          config.widthMeters - DesignConfig.frameProfileThicknessMeters,
        ),
      );
    }

    for (final path in paths) {
      if (isSelected) {
        canvas.drawPath(
          path,
          Paint()
            ..color = const Color(0x55F59E0B)
            ..style = PaintingStyle.stroke
            ..strokeWidth = stripStroke + 6.0
            ..strokeCap = StrokeCap.round,
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = isSelected
              ? AppColors.accent
              : (_isBlueprint ? _blueprintCyan : const Color(0xFFCBD5E1))
          ..style = PaintingStyle.stroke
          ..strokeWidth = stripStroke
          ..strokeCap = StrokeCap.butt,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = isSelected
              ? const Color(0xFFFFF3C4)
              : (_isBlueprint ? _blueprintWhite : const Color(0xFFF8FAFC))
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, stripStroke * 0.30)
          ..strokeCap = StrokeCap.butt,
      );
    }

    if (isSelected || isDraggingUnderArchStrip) {
      final midX = config.widthMeters / 2.0;
      final topPt = transform.toCanvas(midX, config.topHeightAt(midX));
      final stripPt =
          transform.toCanvas(midX, config.underArchStripHeightAt(midX));

      // Vertical gap indicator between top rail and parallel strip
      canvas.drawLine(
        topPt,
        stripPt,
        Paint()
          ..color = const Color(0xFF38BDF8)
          ..strokeWidth = 1.6,
      );
      final gapLabel = _isBlueprint
          ? '↕ ${(config.effectiveUnderArchOffsetMeters * 1000).round()} mm'
          : '↕ ${(config.effectiveUnderArchOffsetMeters * 100).round()} cm';
      _drawLabel(
        canvas,
        gapLabel,
        Offset(stripPt.dx, stripPt.dy + 16),
        accentColor: const Color(0xFF38BDF8),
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
      final ctrl = transform.toCanvas(
        metal.bezierControlWorld.dx,
        metal.bezierControlWorld.dy,
      );
      final curveMid = transform.toCanvas(
        metal.curveMidWorld.dx,
        metal.curveMidWorld.dy,
      );

      // Axis alignment guide when straight bar is snapped horizontally/vertically
      if (isSelected && isSnappedAxis && !metal.isBent) {
        final guidePaint = Paint()
          ..color = const Color(0x5538BDF8)
          ..strokeWidth = 1.1;
        if ((p1.dy - p2.dy).abs() < 1.5) {
          canvas.drawLine(
            Offset(0, p1.dy),
            Offset(size.width, p1.dy),
            guidePaint,
          );
        } else if ((p1.dx - p2.dx).abs() < 1.5) {
          canvas.drawLine(
            Offset(p1.dx, 0),
            Offset(p1.dx, size.height),
            guidePaint,
          );
        }
      }

      final barPath = Path()..moveTo(p1.dx, p1.dy);
      if (metal.isBent) {
        barPath.quadraticBezierTo(ctrl.dx, ctrl.dy, p2.dx, p2.dy);
      } else {
        barPath.lineTo(p2.dx, p2.dy);
      }

      if (isSelected) {
        canvas.drawPath(
          barPath,
          Paint()
            ..color = const Color(0x4DF59E0B)
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeW + 6.0
            ..strokeCap = StrokeCap.round,
        );
      }

      canvas.drawPath(
        barPath,
        Paint()
          ..color = isSelected
              ? AppColors.accent
              : (_isBlueprint ? _blueprintCyan : const Color(0xFF94A3B8))
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.butt,
      );

      canvas.drawPath(
        barPath,
        Paint()
          ..color = isSelected
              ? const Color(0xFFFFF3C4)
              : (_isBlueprint ? _blueprintWhite : const Color(0xFFE2E8F0))
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, strokeW * 0.34)
          ..strokeCap = StrokeCap.butt,
      );

      if (isSelected) {
        // Endpoint drag handles (amber circles)
        for (final pt in [p1, p2]) {
          canvas.drawCircle(
            pt,
            13.0,
            Paint()..color = const Color(0x3DF59E0B),
          );
          canvas.drawCircle(pt, 8.2, Paint()..color = AppColors.accent);
          canvas.drawCircle(
            pt,
            8.2,
            Paint()
              ..color = const Color(0xFF111317)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0,
          );
        }

        // Middle BEND handle (sky-cyan circle sitting directly ON the arc midpoint!)
        canvas.drawCircle(
          curveMid,
          12.0,
          Paint()..color = const Color(0x3838BDF8),
        );
        canvas.drawCircle(
          curveMid,
          7.6,
          Paint()..color = const Color(0xFF38BDF8),
        );
        canvas.drawCircle(
          curveMid,
          7.6,
          Paint()
            ..color = const Color(0xFF111317)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.9,
        );

        // True curved length label cleanly offset from curveMid
        final dx = p2.dx - p1.dx;
        final dy = p2.dy - p1.dy;
        final lenPx = math.sqrt(dx * dx + dy * dy);
        final nx = lenPx > 1 ? -dy / lenPx : 0.0;
        final ny = lenPx > 1 ? dx / lenPx : -1.0;
        final labelCenter =
            Offset(curveMid.dx + nx * 20.0, curveMid.dy + ny * 20.0);
        final suffix = metal.isBent
            ? ' (lankas)'
            : (isSnappedAxis
                ? ((p1.dy - p2.dy).abs() < 1.5 ? ' · 0°' : ' · 90°')
                : '');
        final lenText = _isBlueprint
            ? '${(metal.lengthMeters * 1000).round()} mm$suffix'
            : '${formatDecimal(metal.lengthMeters)} m$suffix';
        _drawLabel(
          canvas,
          lenText,
          labelCenter,
        );
      }
    }
  }

  void _drawSilhouetteFill(Canvas canvas, DesignCanvasTransform transform) {
    if (tracingImage != null && showTracingImage) {
      // Keep the tracing background clear and unobstructed when active
      return;
    }
    final fillPaint = Paint()
      ..color =
          _isBlueprint ? const Color(0x1438BDF8) : const Color(0x14CBD5E1)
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
    const int samples = 48;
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
      ..color = _isBlueprint ? const Color(0xFFBAE6FD) : const Color(0xFFD1D9E6)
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
      ..color = frameSelected
          ? AppColors.accent
          : (_isBlueprint ? _blueprintCyan : const Color(0xFF94A3B8))
      ..style = PaintingStyle.stroke
      ..strokeWidth = frameSelected ? frameStroke + 1.0 : frameStroke
      ..strokeJoin = StrokeJoin.miter;

    final innerHighlightPaint = Paint()
      ..color = frameSelected
          ? const Color(0xFFFFF3C4)
          : (_isBlueprint ? _blueprintWhite : const Color(0xFFE2E8F0))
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
      const samples = 48;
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
      ..color = _isBlueprint ? _blueprintCyan : AppColors.accent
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
        ..color = isSelected
            ? AppColors.accent
            : (_isBlueprint ? _blueprintWhite : const Color(0xFFF1F5F9))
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

  void _drawTopBendHandles(Canvas canvas, DesignCanvasTransform transform) {
    void drawHandleAt(Offset pt, double heightY, bool active) {
      canvas.drawCircle(
        pt,
        active ? 15.5 : 12.5,
        Paint()..color = const Color(0x4DF59E0B),
      );
      canvas.drawCircle(pt, 9.0, Paint()..color = AppColors.accent);
      canvas.drawCircle(
        pt,
        9.0,
        Paint()
          ..color = const Color(0xFF111317)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );

      final iconPaint = Paint()
        ..color = const Color(0xFF111317)
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(pt.dx, pt.dy - 3.8),
        Offset(pt.dx, pt.dy + 3.8),
        iconPaint,
      );
      canvas.drawLine(
        Offset(pt.dx - 2.4, pt.dy - 1.6),
        Offset(pt.dx, pt.dy - 3.8),
        iconPaint,
      );
      canvas.drawLine(
        Offset(pt.dx + 2.4, pt.dy - 1.6),
        Offset(pt.dx, pt.dy - 3.8),
        iconPaint,
      );
      canvas.drawLine(
        Offset(pt.dx - 2.4, pt.dy + 1.6),
        Offset(pt.dx, pt.dy + 3.8),
        iconPaint,
      );
      canvas.drawLine(
        Offset(pt.dx + 2.4, pt.dy + 1.6),
        Offset(pt.dx, pt.dy + 3.8),
        iconPaint,
      );

      final deltaCm = ((heightY - config.heightMeters) * 100).round();
      final sign = deltaCm >= 0 ? '+' : '';
      _drawLabel(
        canvas,
        '$sign$deltaCm cm',
        Offset(pt.dx, pt.dy - 20),
      );
    }

    if (config.hasCustomTopBends) {
      for (final cp in config.topControlPoints) {
        final wx = cp.t * config.widthMeters;
        final wy = config.topHeightAt(wx);
        final pt = transform.toCanvas(wx, wy);
        drawHandleAt(pt, wy, cp.id == activeTopControlPointId);
      }
      return;
    }

    if (config.topShape != TopShape.straight) {
      final cx = config.widthMeters / 2.0;
      final cy = summary.centerHeightMeters;
      drawHandleAt(transform.toCanvas(cx, cy), cy, isDraggingArch);
      return;
    }

    // Subtle hint dot on straight top rail showing it can be grabbed & bent anywhere
    final midPt =
        transform.toCanvas(config.widthMeters / 2.0, config.heightMeters);
    canvas.drawCircle(
      midPt,
      6.0,
      Paint()..color = const Color(0x99F59E0B),
    );
    canvas.drawCircle(
      midPt,
      6.0,
      Paint()
        ..color = const Color(0xFF111317)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  void _drawDimensions(Canvas canvas, DesignCanvasTransform transform) {
    final dimColor = _isBlueprint ? _blueprintWhite : AppColors.accent;
    final dimLinePaint = Paint()
      ..color = _isBlueprint ? _blueprintCyan : AppColors.accent
      ..strokeWidth = 1.2;

    final extLinePaint = Paint()
      ..color = _isBlueprint
          ? const Color(0x887DD3FC)
          : const Color(0x80F59E0B)
      ..strokeWidth = 0.9;

    String fmtDim(double meters) {
      if (_isBlueprint) {
        return '${(meters * 1000).round()} mm';
      }
      return '${formatDecimal(meters)} m';
    }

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
        fmtDim(config.widthMeters),
        Offset((leftBottom.dx + openRightBottom.dx) / 2.0, dimY + 13),
        accentColor: dimColor,
      );
      _drawLabel(
        canvas,
        '+${fmtDim(config.tailLengthMeters)}',
        Offset((openRightBottom.dx + tailEndBottom.dx) / 2.0, dimY + 13),
        accentColor: dimColor,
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

      final String widthLabel;
      if (config.template.hasTwoLeaves) {
        if (_isBlueprint) {
          final totalMm = (config.widthMeters * 1000).round();
          final halfMm = (config.widthMeters * 500).round();
          widthLabel = '$totalMm mm ($halfMm + $halfMm)';
        } else {
          widthLabel =
              '${formatDecimal(config.widthMeters)} m (${formatDecimal(config.widthMeters / 2)} + ${formatDecimal(config.widthMeters / 2)})';
        }
      } else {
        widthLabel = fmtDim(config.widthMeters);
      }

      _drawLabel(
        canvas,
        widthLabel,
        Offset((leftBottom.dx + openRightBottom.dx) / 2.0, dimY + 13),
        accentColor: dimColor,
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
      fmtDim(leftHeight),
      Offset(dimX - 14, (leftBottom.dy + leftTop.dy) / 2.0),
      accentColor: dimColor,
    );
  }

  void _drawBlueprintTitleStamp(Canvas canvas, Size size) {
    final now = stampDate ?? DateTime.now();
    final dateText =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final wMm = (config.widthMeters * 1000).round();
    final hMm = (config.heightMeters * 1000).round();

    const double stampW = 164.0;
    const double stampH = 48.0;
    if (size.width < stampW + 30 || size.height < stampH + 30) {
      return;
    }

    final rect = Rect.fromLTWH(
      size.width - stampW - 12,
      size.height - stampH - 12,
      stampW,
      stampH,
    );

    canvas.drawRect(rect, Paint()..color = const Color(0xE60A223E));
    final borderPaint = Paint()
      ..color = const Color(0xCC7DD3FC)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    canvas.drawRect(rect, borderPaint);

    // Internal horizontal divider inside engineering stamp
    canvas.drawLine(
      Offset(rect.left, rect.top + 17),
      Offset(rect.right, rect.top + 17),
      borderPaint,
    );

    void paintStampText(
      String text,
      Offset pos, {
      double fontSize = 9.0,
      FontWeight weight = FontWeight.w700,
      Color color = _blueprintWhite,
    }) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            fontWeight: weight,
            letterSpacing: 0.3,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: stampW - 12);
      tp.paint(canvas, pos);
    }

    paintStampText(
      config.template.estimateBaseTitle.toUpperCase(),
      Offset(rect.left + 6, rect.top + 3),
      fontSize: 8.8,
      weight: FontWeight.w800,
      color: _blueprintCyan,
    );
    paintStampText(
      '$wMm × $hMm mm',
      Offset(rect.left + 6, rect.top + 20),
      fontSize: 9.5,
      weight: FontWeight.w800,
      color: _blueprintWhite,
    );
    paintStampText(
      'KALVIO SĄMATA · $dateText',
      Offset(rect.left + 6, rect.top + 33),
      fontSize: 8.0,
      weight: FontWeight.w600,
      color: const Color(0xB3BAE6FD),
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

  void _drawLabel(
    Canvas canvas,
    String text,
    Offset center, {
    Color accentColor = AppColors.accent,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: accentColor,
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
      Paint()
        ..color =
            _isBlueprint ? const Color(0xE60A223E) : const Color(0xD90E131A),
    );
    painter.paint(
      canvas,
      Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
    );
  }

  void _drawRotatedLabel(
    Canvas canvas,
    String text,
    Offset center, {
    Color accentColor = AppColors.accent,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: accentColor,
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
      Paint()
        ..color =
            _isBlueprint ? const Color(0xE60A223E) : const Color(0xD90E131A),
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
