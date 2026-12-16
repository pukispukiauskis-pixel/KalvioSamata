import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../models/design_config.dart';
import '../models/ornament.dart';

enum DesignCanvasViewMode {
  workshop,
  blueprint;

  String get label => switch (this) {
        DesignCanvasViewMode.workshop => 'Dirbtuvė',
        DesignCanvasViewMode.blueprint => 'Blueprint',
      };
}

class Design2DTransferPayload {
  const Design2DTransferPayload({
    required this.config,
    required this.ornaments,
    required this.tracingImageBytes,
    this.viewMode = DesignCanvasViewMode.workshop,
    this.tracingOpacity = 0.42,
    this.sourceLabel,
    this.isCadBlueprint = false,
    this.originalPhotoBytes,
  });

  final DesignConfig config;
  final List<PlacedOrnament> ornaments;
  final Uint8List tracingImageBytes;
  final DesignCanvasViewMode viewMode;
  final double tracingOpacity;
  final String? sourceLabel;

  /// True when transferred directly as a 1:1 B&W 2D CAD technical drawing from DI Foto / DI Dizaineris.
  final bool isCadBlueprint;
  final Uint8List? originalPhotoBytes;
}

class Design2DHandoff {
  Design2DHandoff._();

  static final ValueNotifier<Design2DTransferPayload?> pendingPayload =
      ValueNotifier<Design2DTransferPayload?>(null);

  static VoidCallback? onRequestSwitchToDizainas;

  static void sendToDizainas(Design2DTransferPayload payload) {
    pendingPayload.value = payload;
    onRequestSwitchToDizainas?.call();
  }

  static Design2DTransferPayload? consume() {
    final value = pendingPayload.value;
    if (value != null) {
      pendingPayload.value = null;
    }
    return value;
  }
}
