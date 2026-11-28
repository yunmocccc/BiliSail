import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Keeps the iPad display awake only while actual video/live playback is
/// running. Pausing releases the native idle-timer suppression.
class ScreenWakeService {
  static const _channel = MethodChannel('bilisail/screen_wake');

  bool get isNative => Platform.isIOS;

  Future<void> setEnabled(bool enabled) async {
    if (!isNative) return;
    await _channel
        .invokeMethod<void>('set', {'enabled': enabled})
        .timeout(const Duration(seconds: 2));
  }
}
