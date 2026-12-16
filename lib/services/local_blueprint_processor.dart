import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:image/image.dart' as img;

/// Pre-computed grayscale luminance buffer for ultra-fast real-time
/// "Kontūrų ryškumas" slider re-rendering without re-decoding or re-cropping.
class LocalBlueprintBuffer {
  const LocalBlueprintBuffer({
    required this.width,
    required this.height,
    required this.luma,
    required this.sobelMag,
    required this.maxSobel,
    required this.croppedJpegBytes,
  });

  final int width;
  final int height;
  final Uint8List luma;
  final Uint16List sobelMag;
  final int maxSobel;
  final Uint8List croppedJpegBytes;
}

class LocalBlueprintProcessor {
  LocalBlueprintProcessor._();

  // Pure white 2D CAD technical drawing background (#FFFFFF)
  static const int _bgR = 255;
  static const int _bgG = 255;
  static const int _bgB = 255;

  // Crisp jet-black CAD technical ink line (#0A0A0A)
  static const int _fgR = 10;
  static const int _fgG = 10;
  static const int _fgB = 10;

  /// Crops [sourceBytes] to the normalized [cropRect] (`0.0..1.0`), resizes so
  /// the longest edge is at most [maxDimension] px, and pre-computes Sobel edge
  /// gradients for instant real-time slider updates.
  static LocalBlueprintBuffer prepareBuffer(
    Uint8List sourceBytes, {
    Rect cropRect = const Rect.fromLTRB(0.0, 0.0, 1.0, 1.0),
    int maxDimension = 840,
  }) {
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) {
      throw const FormatException('Nepavyko nuskaityti paveikslėlio apdorojimui.');
    }

    final left = (cropRect.left.clamp(0.0, 0.95) * decoded.width).round();
    final top = (cropRect.top.clamp(0.0, 0.95) * decoded.height).round();
    final right = (cropRect.right.clamp(0.05, 1.0) * decoded.width).round();
    final bottom = (cropRect.bottom.clamp(0.05, 1.0) * decoded.height).round();

    final cropW = math.max(16, right - left);
    final cropH = math.max(16, bottom - top);

    img.Image working = img.copyCrop(
      decoded,
      x: left.clamp(0, math.max(0, decoded.width - 16)),
      y: top.clamp(0, math.max(0, decoded.height - 16)),
      width: math.min(cropW, decoded.width - left.clamp(0, decoded.width - 1)),
      height: math.min(cropH, decoded.height - top.clamp(0, decoded.height - 1)),
    );

    if (working.width > maxDimension || working.height > maxDimension) {
      if (working.width >= working.height) {
        working = img.copyResize(
          working,
          width: maxDimension,
          interpolation: img.Interpolation.linear,
        );
      } else {
        working = img.copyResize(
          working,
          height: maxDimension,
          interpolation: img.Interpolation.linear,
        );
      }
    }

    final w = working.width;
    final h = working.height;
    final luma = Uint8List(w * h);

    // 1. Extract grayscale luminance (0..255)
    int idx = 0;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final pixel = working.getPixel(x, y);
        final r = pixel.r.toInt();
        final g = pixel.g.toInt();
        final b = pixel.b.toInt();
        luma[idx++] = ((77 * r + 150 * g + 29 * b) >> 8).clamp(0, 255);
      }
    }

    // 2. Mild 3x3 Gaussian-like box denoise pass to clean photo grain before Sobel
    final smooth = Uint8List(w * h);
    for (int y = 0; y < h; y++) {
      final yUp = math.max(0, y - 1);
      final yDn = math.min(h - 1, y + 1);
      for (int x = 0; x < w; x++) {
        final xLt = math.max(0, x - 1);
        final xRt = math.min(w - 1, x + 1);
        final sum = (luma[yUp * w + xLt] +
                2 * luma[yUp * w + x] +
                luma[yUp * w + xRt] +
                2 * luma[y * w + xLt] +
                4 * luma[y * w + x] +
                2 * luma[y * w + xRt] +
                luma[yDn * w + xLt] +
                2 * luma[yDn * w + x] +
                luma[yDn * w + xRt]) >>
            4;
        smooth[y * w + x] = sum;
      }
    }

    // 3. Compute 3x3 Sobel gradient magnitude |Gx| + |Gy|
    final sobel = Uint16List(w * h);
    int maxMag = 1;
    for (int y = 1; y < h - 1; y++) {
      final rowUp = (y - 1) * w;
      final rowMid = y * w;
      final rowDn = (y + 1) * w;
      for (int x = 1; x < w - 1; x++) {
        final tl = smooth[rowUp + x - 1];
        final tc = smooth[rowUp + x];
        final tr = smooth[rowUp + x + 1];
        final ml = smooth[rowMid + x - 1];
        final mr = smooth[rowMid + x + 1];
        final bl = smooth[rowDn + x - 1];
        final bc = smooth[rowDn + x];
        final br = smooth[rowDn + x + 1];

        final gx = -tl + tr - 2 * ml + 2 * mr - bl + br;
        final gy = -tl - 2 * tc - tr + bl + 2 * bc + br;
        final mag = gx.abs() + gy.abs();
        sobel[rowMid + x] = mag;
        if (mag > maxMag) {
          maxMag = mag;
        }
      }
    }

    final croppedJpeg = Uint8List.fromList(img.encodeJpg(working, quality: 82));

    return LocalBlueprintBuffer(
      width: w,
      height: h,
      luma: luma,
      sobelMag: sobel,
      maxSobel: maxMag,
      croppedJpegBytes: croppedJpeg,
    );
  }

  /// Renders crisp black 2D CAD technical lines (#0A0A0A) on pure white (#FFFFFF)
  /// from [buffer] at the chosen [sensitivity] (`0.15..1.0`, default `0.55`),
  /// preserving 100% of original photograph geometry and lower gate details.
  static Uint8List renderFromBuffer(
    LocalBlueprintBuffer buffer, {
    double sensitivity = 0.55,
  }) {
    final s = sensitivity.clamp(0.15, 1.0);
    final w = buffer.width;
    final h = buffer.height;
    final out = img.Image(width: w, height: h);

    // Higher sensitivity lowers the edge cutoff threshold & boosts crispness
    final edgeThreshold = (1.05 - s * 0.85) * 145.0; // ~130 at 0.15 -> ~29 at 1.0
    final edgeGain = 1.0 / math.max(24.0, 190.0 - s * 135.0);

    // Subtle dark-iron highlight for matte black wrought iron bars & lower panels
    final darkBoostWeight = 0.22 + s * 0.30;
    final darkCutoff = (72 + s * 52).round(); // dark wrought iron pixels stay solid black

    final sobel = buffer.sobelMag;
    final luma = buffer.luma;

    int idx = 0;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final mag = sobel[idx].toDouble();
        double edgeAlpha = 0.0;
        if (mag > edgeThreshold) {
          edgeAlpha = ((mag - edgeThreshold) * edgeGain).clamp(0.0, 1.0);
          // S-curve contrast punch for sharp black-on-white CAD line aesthetics
          edgeAlpha = edgeAlpha * edgeAlpha * (3.0 - 2.0 * edgeAlpha);
        }

        // Preserve solid matte-black wrought iron bars & ornaments without losing thin details
        final lum = luma[idx];
        double ironAlpha = 0.0;
        if (lum < darkCutoff) {
          ironAlpha = ((darkCutoff - lum) / darkCutoff) * darkBoostWeight;
        }

        double alpha = math.max(edgeAlpha, ironAlpha).clamp(0.0, 1.0);
        // Snap faint noise straight to pure #FFFFFF paper background
        if (alpha < 0.08) {
          alpha = 0.0;
        }
        final r = (_bgR + (_fgR - _bgR) * alpha).round();
        final g = (_bgG + (_fgG - _bgG) * alpha).round();
        final b = (_bgB + (_fgB - _bgB) * alpha).round();

        out.setPixelRgb(x, y, r, g, b);
        idx++;
      }
    }

    return Uint8List.fromList(img.encodeJpg(out, quality: 92));
  }
}
