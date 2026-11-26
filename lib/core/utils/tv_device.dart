import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutx_core/flutx_core.dart';

/// Whether the app is running on Android TV / Google TV.
///
/// Read once at startup (see AppInitializer) from MainActivity's
/// `labby/device` channel, so widgets can branch on [isTv] synchronously.
/// Always false on phones, tablets and iOS — every TV-only behaviour is
/// gated on it so the phone app is unchanged.
class TvDevice {
  static const _channel = MethodChannel('labby/device');

  static bool _isTv = false;
  static bool _isEmulator = false;

  static bool get isTv => _isTv;

  /// True on an Android emulator; real-hardware-only tuning checks it.
  static bool get isEmulator => _isEmulator;

  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    try {
      _isTv = await _channel.invokeMethod<bool>('isTv') ?? false;
      _isEmulator = await _channel.invokeMethod<bool>('isEmulator') ?? false;
    } catch (e) {
      DPrint.error("TvDevice.isTv check failed: $e");
    }
  }
}
