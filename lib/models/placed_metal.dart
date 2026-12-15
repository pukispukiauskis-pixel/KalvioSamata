import 'dart:math' as math;

import 'package:flutter/material.dart';

class PlacedMetal {
  const PlacedMetal({
    required this.id,
    required this.metalId,
    required this.metalName,
    required this.x1Meters,
    required this.y1Meters,
    required this.x2Meters,
    required this.y2Meters,
    this.bendOffsetMeters = 0.0,
  });

  static const double minLengthMeters = 0.05;
  static const double maxLengthMeters = 12.0;
  static const double maxBendMeters = 2.0;
  static const double straightSnapThresholdMeters = 0.022;

  final String id;
  final String metalId;
  final String metalName;
  final double x1Meters;
  final double y1Meters;
  final double x2Meters;
  final double y2Meters;

  /// Perpendicular signed displacement (in meters) of the curve's midpoint
  /// from the straight chord P1->P2. 0.0 means a straight bar.
  final double bendOffsetMeters;

  double get dx => x2Meters - x1Meters;
  double get dy => y2Meters - y1Meters;
  double get chordLengthMeters => math.sqrt(dx * dx + dy * dy);
  double get angleRadians => math.atan2(dy, dx);
  double get midXMeters => (x1Meters + x2Meters) / 2.0;
  double get midYMeters => (y1Meters + y2Meters) / 2.0;

  bool get isBent => bendOffsetMeters.abs() >= 0.004;

  Offset get startWorld => Offset(x1Meters, y1Meters);
  Offset get endWorld => Offset(x2Meters, y2Meters);
  Offset get chordMidWorld => Offset(midXMeters, midYMeters);

  /// Unit perpendicular normal pointing "up" (left of P1->P2 in world Y-up coords).
  Offset get normalWorld {
    final len = chordLengthMeters;
    if (len < 0.0001) {
      return const Offset(0.0, 1.0);
    }
    return Offset(-dy / len, dx / len);
  }

  /// Actual midpoint sitting ON the bent quadratic Bézier curve (where the bend handle is drawn).
  Offset get curveMidWorld {
    final n = normalWorld;
    return Offset(
      midXMeters + n.dx * bendOffsetMeters,
      midYMeters + n.dy * bendOffsetMeters,
    );
  }

  /// Quadratic Bézier control point C such that B(0.5) == [curveMidWorld].
  Offset get bezierControlWorld {
    final n = normalWorld;
    return Offset(
      midXMeters + n.dx * (2.0 * bendOffsetMeters),
      midYMeters + n.dy * (2.0 * bendOffsetMeters),
    );
  }

  /// Evaluates point on the quadratic Bézier curve at parameter [t] in [0, 1].
  Offset pointAt(double t) {
    final omt = 1.0 - t;
    final c = bezierControlWorld;
    return Offset(
      omt * omt * x1Meters + 2.0 * omt * t * c.dx + t * t * x2Meters,
      omt * omt * y1Meters + 2.0 * omt * t * c.dy + t * t * y2Meters,
    );
  }

  /// True arc length of the metal bar in meters (accounts for curve bending!).
  double get lengthMeters {
    if (!isBent) {
      return chordLengthMeters;
    }
    const int samples = 48;
    double total = 0.0;
    Offset prev = startWorld;
    for (int i = 1; i <= samples; i++) {
      final curr = pointAt(i / samples);
      total += (curr - prev).distance;
      prev = curr;
    }
    return total;
  }

  PlacedMetal copyWith({
    String? id,
    String? metalId,
    String? metalName,
    double? x1Meters,
    double? y1Meters,
    double? x2Meters,
    double? y2Meters,
    double? bendOffsetMeters,
  }) {
    return PlacedMetal(
      id: id ?? this.id,
      metalId: metalId ?? this.metalId,
      metalName: metalName ?? this.metalName,
      x1Meters: x1Meters ?? this.x1Meters,
      y1Meters: y1Meters ?? this.y1Meters,
      x2Meters: x2Meters ?? this.x2Meters,
      y2Meters: y2Meters ?? this.y2Meters,
      bendOffsetMeters: bendOffsetMeters ?? this.bendOffsetMeters,
    );
  }

  /// Sets an exact true arc length (in meters) around the chord midpoint,
  /// scaling both chord and bend proportionally so the shape is preserved.
  PlacedMetal withExactLength(double newLengthMeters) {
    final clamped = newLengthMeters.clamp(minLengthMeters, maxLengthMeters);
    final currentLen = lengthMeters;
    if (currentLen < 0.0001) {
      final half = clamped / 2.0;
      return copyWith(
        x1Meters: midXMeters - half,
        y1Meters: midYMeters,
        x2Meters: midXMeters + half,
        y2Meters: midYMeters,
        bendOffsetMeters: 0.0,
      );
    }

    final ratio = clamped / currentLen;
    final mx = midXMeters;
    final my = midYMeters;
    return copyWith(
      x1Meters: mx + (x1Meters - mx) * ratio,
      y1Meters: my + (y1Meters - my) * ratio,
      x2Meters: mx + (x2Meters - mx) * ratio,
      y2Meters: my + (y2Meters - my) * ratio,
      bendOffsetMeters:
          (bendOffsetMeters * ratio).clamp(-maxBendMeters, maxBendMeters),
    );
  }

  /// Computes a new [bendOffsetMeters] when the user drags the middle bend handle
  /// to [targetWorld], snapping gently to 0.0 when close to straight.
  double bendOffsetFromWorldPoint(Offset targetWorld) {
    final n = normalWorld;
    final vx = targetWorld.dx - midXMeters;
    final vy = targetWorld.dy - midYMeters;
    final proj = (vx * n.dx + vy * n.dy).clamp(-maxBendMeters, maxBendMeters);
    if (proj.abs() <= straightSnapThresholdMeters) {
      return 0.0;
    }
    return (proj * 100).round() / 100.0;
  }

  /// Minimum pixel distance from [canvasPoint] to this (possibly bent) bar.
  double distanceToCanvasPoint(
    Offset canvasPoint,
    Offset Function(double x, double y) toCanvas,
  ) {
    if (!isBent) {
      return distanceToSegment(
        canvasPoint,
        toCanvas(x1Meters, y1Meters),
        toCanvas(x2Meters, y2Meters),
      );
    }
    const int samples = 24;
    double best = double.infinity;
    Offset prev = toCanvas(x1Meters, y1Meters);
    for (int i = 1; i <= samples; i++) {
      final w = pointAt(i / samples);
      final curr = toCanvas(w.dx, w.dy);
      final d = distanceToSegment(canvasPoint, prev, curr);
      if (d < best) {
        best = d;
      }
      prev = curr;
    }
    return best;
  }

  /// Gently snaps a dragged endpoint to exact horizontal (0°/180°) or vertical (90°/-90°)
  /// when within [snapAngleDegrees] of an axis, while enforcing [minLengthMeters].
  static ({Offset point, bool snappedHorizontal, bool snappedVertical})
      snapEndpoint({
    required Offset anchorWorld,
    required Offset rawTargetWorld,
    double snapAngleDegrees = 6.5,
  }) {
    double vx = rawTargetWorld.dx - anchorWorld.dx;
    double vy = rawTargetWorld.dy - anchorWorld.dy;
    double dist = math.sqrt(vx * vx + vy * vy);

    if (dist < minLengthMeters) {
      if (dist < 0.0001) {
        vx = minLengthMeters;
        vy = 0.0;
      } else {
        vx = (vx / dist) * minLengthMeters;
        vy = (vy / dist) * minLengthMeters;
      }
      dist = minLengthMeters;
    }

    final angleDeg = math.atan2(vy, vx) * 180.0 / math.pi;
    final absDeg = angleDeg.abs();

    if (absDeg <= snapAngleDegrees || (180.0 - absDeg) <= snapAngleDegrees) {
      final signX = vx >= 0 ? 1.0 : -1.0;
      return (
        point: Offset(anchorWorld.dx + signX * dist, anchorWorld.dy),
        snappedHorizontal: true,
        snappedVertical: false,
      );
    }

    if ((absDeg - 90.0).abs() <= snapAngleDegrees) {
      final signY = vy >= 0 ? 1.0 : -1.0;
      return (
        point: Offset(anchorWorld.dx, anchorWorld.dy + signY * dist),
        snappedHorizontal: false,
        snappedVertical: true,
      );
    }

    return (
      point: Offset(anchorWorld.dx + vx, anchorWorld.dy + vy),
      snappedHorizontal: false,
      snappedVertical: false,
    );
  }

  /// Perpendicular Euclidean distance from [point] to line segment [a]-[b].
  static double distanceToSegment(Offset point, Offset a, Offset b) {
    final abx = b.dx - a.dx;
    final aby = b.dy - a.dy;
    final lenSq = abx * abx + aby * aby;
    if (lenSq < 0.000001) {
      return (point - a).distance;
    }
    final t = (((point.dx - a.dx) * abx) + ((point.dy - a.dy) * aby)) / lenSq;
    final clampedT = t.clamp(0.0, 1.0);
    final proj = Offset(a.dx + clampedT * abx, a.dy + clampedT * aby);
    return (point - proj).distance;
  }
}
