import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Controls the iOS system output volume through the native MPVolumeView
/// bridge. The app player volume stays at its neutral value on iPad.
class SystemVolumeService {
  static const _channel = MethodChannel('bilisail/system_volume');
  Future<void> _writes = Future<void>.value();

  bool get isNative => Platform.isIOS;

  Future<double> read() async {
    if (!isNative) return 1;
    final value = await _channel
        .invokeMethod<double>('get')
        .timeout(const Duration(seconds: 2));
    if (value == null || !value.isFinite || value < 0 || value > 1) {
      throw const FormatException('Invalid system volume');
    }
    return value;
  }

  Future<void> set(double value) {
    if (!isNative) return Future.value();
    final bounded = value.clamp(0.0, 1.0);
    final result = _writes.then(
      (_) => _channel
          .invokeMethod<void>('set', {'value': bounded})
          .timeout(const Duration(seconds: 2)),
    );
    _writes = result.then((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}
