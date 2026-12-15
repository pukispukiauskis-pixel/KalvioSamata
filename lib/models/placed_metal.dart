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
  });

  static const double minLengthMeters = 0.05;
  static const double maxLengthMeters = 12.0;

  final String id;
  final String metalId;
  final String metalName;
  final double x1Meters;
  final double y1Meters;
  final double x2Meters;
  final double y2Meters;

  double get dx => x2Meters - x1Meters;
  double get dy => y2Meters - y1Meters;
  double get lengthMeters => math.sqrt(dx * dx + dy * dy);
  double get angleRadians => math.atan2(dy, dx);
  double get midXMeters => (x1Meters + x2Meters) / 2.0;
  double get midYMeters => (y1Meters + y2Meters) / 2.0;

  Offset get startWorld => Offset(x1Meters, y1Meters);
  Offset get endWorld => Offset(x2Meters, y2Meters);

  PlacedMetal copyWith({
    String? id,
    String? metalId,
    String? metalName,
    double? x1Meters,
    double? y1Meters,
    double? x2Meters,
    double? y2Meters,
  }) {
    return PlacedMetal(
      id: id ?? this.id,
      metalId: metalId ?? this.metalId,
      metalName: metalName ?? this.metalName,
      x1Meters: x1Meters ?? this.x1Meters,
      y1Meters: y1Meters ?? this.y1Meters,
      x2Meters: x2Meters ?? this.x2Meters,
      y2Meters: y2Meters ?? this.y2Meters,
    );
  }

  /// Sets an exact length (in meters) around the segment's midpoint, preserving angle.
  PlacedMetal withExactLength(double newLengthMeters) {
    final clamped = newLengthMeters.clamp(minLengthMeters, maxLengthMeters);
    final currentLen = lengthMeters;
    final ux = currentLen > 0.0001 ? dx / currentLen : 1.0;
    final uy = currentLen > 0.0001 ? dy / currentLen : 0.0;
    final half = clamped / 2.0;
    final mx = midXMeters;
    final my = midYMeters;
    return copyWith(
      x1Meters: mx - ux * half,
      y1Meters: my - uy * half,
      x2Meters: mx + ux * half,
      y2Meters: my + uy * half,
    );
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

    // Horizontal snap (near 0° or ±180°)
    if (absDeg <= snapAngleDegrees || (180.0 - absDeg) <= snapAngleDegrees) {
      final signX = vx >= 0 ? 1.0 : -1.0;
      return (
        point: Offset(anchorWorld.dx + signX * dist, anchorWorld.dy),
        snappedHorizontal: true,
        snappedVertical: false,
      );
    }

    // Vertical snap (near ±90°)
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
