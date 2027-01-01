import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'storage.dart';

/// Applies "keep screen on" and "full screen" (wall-tablet / kiosk use).
Future<void> applyDisplaySettings() async {
  try {
    if (appStorage.keepAwake) {
      await WakelockPlus.enable();
    } else {
      await WakelockPlus.disable();
    }
  } catch (_) {
    // Not fatal: some devices refuse wakelock changes.
  }
  await SystemChrome.setEnabledSystemUIMode(
    appStorage.fullscreen
        ? SystemUiMode.immersiveSticky
        : SystemUiMode.edgeToEdge,
  );
}
