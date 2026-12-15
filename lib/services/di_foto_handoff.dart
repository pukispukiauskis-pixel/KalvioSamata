import 'package:flutter/foundation.dart';

class DiFotoTransferPayload {
  const DiFotoTransferPayload({
    required this.imageBytes,
    required this.imageName,
    required this.widthMeters,
    required this.heightMeters,
    required this.notes,
  });

  final Uint8List imageBytes;
  final String imageName;
  final double widthMeters;
  final double heightMeters;
  final String notes;
}

class DiFotoHandoff {
  DiFotoHandoff._();

  static final ValueNotifier<DiFotoTransferPayload?> pendingPayload =
      ValueNotifier<DiFotoTransferPayload?>(null);

  static VoidCallback? onRequestSwitchToDiFoto;

  static void sendToDiFoto(DiFotoTransferPayload payload) {
    pendingPayload.value = payload;
    onRequestSwitchToDiFoto?.call();
  }

  static DiFotoTransferPayload? consume() {
    final value = pendingPayload.value;
    if (value != null) {
      pendingPayload.value = null;
    }
    return value;
  }
}
