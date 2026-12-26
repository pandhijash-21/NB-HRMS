import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stable per-install device id, plus a hardware id when the OS exposes one.
class DeviceIdService {
  DeviceIdService._();

  static const _prefsKey = 'nb_device_id';
  static String? _cachedDeviceId;
  static String? _cachedHardwareId;

  static Future<String> deviceId() async {
    if (_cachedDeviceId != null && _cachedDeviceId!.isNotEmpty) return _cachedDeviceId!;
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_prefsKey)?.trim();
    if (existing != null && existing.isNotEmpty) {
      _cachedDeviceId = existing;
      return existing;
    }
    final created = _newId();
    await prefs.setString(_prefsKey, created);
    _cachedDeviceId = created;
    return created;
  }

  static Future<String?> hardwareDeviceId() async {
    if (_cachedHardwareId != null) {
      return _cachedHardwareId!.isEmpty ? null : _cachedHardwareId;
    }
    try {
      final plugin = DeviceInfoPlugin();
      if (kIsWeb) {
        _cachedHardwareId = '';
        return null;
      }
      if (defaultTargetPlatform == TargetPlatform.android) {
        final info = await plugin.androidInfo;
        final id = info.id.trim();
        _cachedHardwareId = id;
        return id.isEmpty ? null : id;
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final info = await plugin.iosInfo;
        final id = (info.identifierForVendor ?? '').trim();
        _cachedHardwareId = id;
        return id.isEmpty ? null : id;
      }
    } catch (_) {}
    _cachedHardwareId = '';
    return null;
  }

  static Future<Map<String, String>> loginPayload() async {
    final id = await deviceId();
    final hardware = await hardwareDeviceId();
    return {
      'deviceId': id,
      if (hardware != null && hardware.isNotEmpty) 'hardwareDeviceId': hardware,
    };
  }

  static String _newId() {
    final random = Random.secure();
    return List<int>.generate(16, (_) => random.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }
}
