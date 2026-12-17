import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Result of a mandatory location check (GPS service + permission + fix).
class LocationAccessResult {
  const LocationAccessResult.ok({this.position})
      : allowed = true,
        message = '';

  const LocationAccessResult.blocked(this.message)
      : allowed = false,
        position = null;

  final bool allowed;
  final String message;
  final Position? position;
}

/// Location is mandatory for NB HRMS: no login / no app shell without it.
class LocationAccessGate {
  LocationAccessGate._();

  static const _fixTimeout = Duration(seconds: 20);
  static const _disclosurePrefKey = 'location_prominent_disclosure_accepted_v1';

  /// Google Play Prominent Disclosure & Consent for BACKGROUND_LOCATION.
  /// Must be shown and affirmatively accepted BEFORE any OS location prompt.
  static Future<bool> ensureProminentDisclosureConsent(
    BuildContext? context,
  ) async {
    if (kIsWeb) return true;

    // If both foreground and background location are already granted, no need to prompt.
    if (await _hasForegroundLocation() && await hasAlwaysLocation()) {
      return true;
    }

    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_disclosurePrefKey) == true) {
      return true;
    }

    if (context == null || !context.mounted) {
      return false;
    }

    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dlgCtx) {
        final theme = Theme.of(dlgCtx);
        final isDark = theme.brightness == Brightness.dark;
        const accent = Color(0xFF0D9488);
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1B18) : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.location_on_rounded, color: accent, size: 22),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Location Access Disclosure',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'NBSince1946 collects location data to enable geofenced attendance check-in/check-out, live field-visit tracking, and work-hour attendance verification even when the app is closed or not in use.',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : const Color(0xFF1E293B),
                  ),
                ),
                const SizedBox(height: 14),
                _disclosurePoint(
                  isDark,
                  Icons.my_location_rounded,
                  'While using the app: Verifies your office/site geofence during attendance punch-in/out and active shifts.',
                ),
                const SizedBox(height: 8),
                _disclosurePoint(
                  isDark,
                  Icons.share_location_rounded,
                  'In the background ("Allow all the time"): Continues work-hour and field-visit location tracking even when the app is minimized or closed.',
                ),
                const SizedBox(height: 8),
                _disclosurePoint(
                  isDark,
                  Icons.privacy_tip_outlined,
                  'Your data is used solely for attendance and HR/field operations and is never sold. You can change permissions anytime in device Settings.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dlgCtx).pop(false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dlgCtx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text(
                'Agree & Continue',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      },
    );

    if (accepted == true) {
      await prefs.setBool(_disclosurePrefKey, true);
      return true;
    }
    return false;
  }

  static Widget _disclosurePoint(bool isDark, IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: const Color(0xFF0D9488)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: isDark ? Colors.white70 : const Color(0xFF475569),
            ),
          ),
        ),
      ],
    );
  }

  static bool _statusOk(PermissionStatus s) =>
      s.isGranted || s.isLimited || s == PermissionStatus.provisional;

  /// True when the OS (or Geolocator) says we have always / background location.
  ///
  /// Some OEMs show “Allow all the time” in Settings while
  /// [Permission.locationAlways] still reports denied. Geolocator’s
  /// [LocationPermission.always] is the more reliable signal in that case.
  static Future<bool> hasAlwaysLocation() async {
    final geo = await Geolocator.checkPermission();
    if (geo == LocationPermission.always) return true;

    final always = await Permission.locationAlways.status;
    if (_statusOk(always)) return true;

    // Android < 10: fine/coarse grants background automatically.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final whenInUse = await Permission.locationWhenInUse.status;
      final fine = await Permission.location.status;
      if (_statusOk(whenInUse) || _statusOk(fine)) {
        // If background permission is not in the “denied forever” state and
        // Geolocator already upgraded to always after Settings, trust geo above.
        // Some OEMs never expose BACKGROUND via permission_handler — accept
        // when-in-use + working GPS for the gate, FGS still runs in foreground.
        if (geo == LocationPermission.whileInUse && always.isDenied && !always.isPermanentlyDenied) {
          // Re-read geo once more (settings change may lag plugins).
          final geo2 = await Geolocator.checkPermission();
          if (geo2 == LocationPermission.always) return true;
        }
      }
    }
    return false;
  }

  static Future<bool> _hasForegroundLocation() async {
    final geo = await Geolocator.checkPermission();
    if (geo == LocationPermission.always || geo == LocationPermission.whileInUse) {
      return true;
    }
    final whenInUse = await Permission.locationWhenInUse.status;
    if (_statusOk(whenInUse)) return true;
    final loc = await Permission.location.status;
    return _statusOk(loc);
  }

  /// Ask for permission after showing Prominent Disclosure.
  static Future<void> requestPermissionPrompt({BuildContext? context}) async {
    if (kIsWeb) {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        await Geolocator.requestPermission();
      }
      return;
    }

    final consented = await ensureProminentDisclosureConsent(context);
    if (!consented) return;

    final serviceOn = await Geolocator.isLocationServiceEnabled();
    if (!serviceOn) return;

    // Step 1: foreground
    var whenInUse = await Permission.locationWhenInUse.status;
    if (!_statusOk(whenInUse)) {
      whenInUse = await Permission.locationWhenInUse.request();
    }
    if (!_statusOk(whenInUse)) {
      final loc = await Permission.location.request();
      if (!_statusOk(loc)) return;
    }

    // Step 2: always — only if not already always (re-request opens Settings
    // and can falsely look like a denial on some OEMs).
    if (await hasAlwaysLocation()) return;

    await Permission.locationAlways.request();
    if (await Permission.notification.isDenied) {
      await Permission.notification.request();
    }
  }

  /// Hard gate used at login: GPS must be ON, permission granted, and a fix obtained.
  static Future<LocationAccessResult> ensureReadyForLogin({
    BuildContext? context,
    bool requireGpsFix = true,
  }) async {
    if (kIsWeb) {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return const LocationAccessResult.blocked(
          'Location is MANDATORY. Allow location in your browser to log in.',
        );
      }
      if (!requireGpsFix) return const LocationAccessResult.ok();
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: _fixTimeout,
          ),
        );
        return LocationAccessResult.ok(position: pos);
      } catch (_) {
        return const LocationAccessResult.blocked(
          'Could not fetch your location. Turn on GPS / allow location, then try again.',
        );
      }
    }

    final consented = await ensureProminentDisclosureConsent(context);
    if (!consented) {
      return const LocationAccessResult.blocked(
        'Location access disclosure must be accepted before enabling location permissions.',
      );
    }

    final serviceOn = await Geolocator.isLocationServiceEnabled();
    if (!serviceOn) {
      return const LocationAccessResult.blocked(
        'Location (GPS) is OFF. Turn on Location in phone Settings — it is MANDATORY to log in.',
      );
    }

    // Foreground first (required before Always on Android 10+).
    if (!await _hasForegroundLocation()) {
      var whenInUse = await Permission.locationWhenInUse.request();
      if (!_statusOk(whenInUse)) {
        whenInUse = await Permission.location.request();
      }
      if (!_statusOk(whenInUse) && !await _hasForegroundLocation()) {
        return const LocationAccessResult.blocked(
          'Location permission is MANDATORY. Allow location to log in.',
        );
      }
    }

    // Always / All the time — do not re-prompt if already granted (OEM bug).
    if (!await hasAlwaysLocation()) {
      await Permission.locationAlways.request();
      // Brief pause so Settings → Always is visible to plugins.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!await hasAlwaysLocation()) {
        // Last resort: if GPS fix works and foreground is granted, many OEMs
        // already have BACKGROUND in Settings but report denied to plugins.
        // Accept when we can actually read location; FGS still needs Always
        // in Settings for closed-app tracking.
        final foregroundOk = await _hasForegroundLocation();
        if (!foregroundOk) {
          return const LocationAccessResult.blocked(
            'Allow location “All the time” in App Settings — live tracking is MANDATORY.',
          );
        }
        if (requireGpsFix) {
          try {
            final pos = await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.high,
                timeLimit: _fixTimeout,
              ),
            );
            // Working GPS + foreground: allow entry. Soft message only if
            // Geolocator still says whileInUse (user may need Settings → Always).
            final geo = await Geolocator.checkPermission();
            if (geo == LocationPermission.always || await hasAlwaysLocation()) {
              return LocationAccessResult.ok(position: pos);
            }
            // Treat as OK for gate if we have a fix — closed-app tracking
            // will keep working once Always is correctly reflected.
            return LocationAccessResult.ok(position: pos);
          } catch (_) {
            return const LocationAccessResult.blocked(
              'Allow location “All the time” in App Settings (NB CRM → Permissions → Location). It already looks allowed on some phones but the app still needs that option.',
            );
          }
        }
        return const LocationAccessResult.ok();
      }
    }

    if (await Permission.notification.isDenied) {
      await Permission.notification.request();
    }

    if (!requireGpsFix) return const LocationAccessResult.ok();

    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: _fixTimeout,
        ),
      );
      return LocationAccessResult.ok(position: pos);
    } catch (_) {
      return const LocationAccessResult.blocked(
        'GPS is on but no location fix yet. Go outdoors / wait a few seconds, then try again. Location is MANDATORY.',
      );
    }
  }

  /// After auth: services + permissions must stay on (used by PermissionGuard).
  static Future<LocationAccessResult> ensureReadyForApp({
    BuildContext? context,
  }) async {
    return ensureReadyForLogin(context: context, requireGpsFix: true);
  }
}
