import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum OsNotifyPermissionState { notAsked, granted, denied, blocked, unsupported }

/// Tracks OS/browser notification permission without nagging repeatedly.
class OsNotifyPermissionUx {
  static const _prefKey = 'os_notify_perm_prompt_dismissed_at';
  static const _cooldown = Duration(days: 14);

  static Future<OsNotifyPermissionState> current() async {
    if (kIsWeb) {
      // Web permission is requested via PushPlatform / Notification.requestPermission.
      return OsNotifyPermissionState.notAsked;
    }
    if (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) {
      final status = await Permission.notification.status;
      if (status.isGranted) return OsNotifyPermissionState.granted;
      if (status.isPermanentlyDenied) return OsNotifyPermissionState.blocked;
      if (status.isDenied) return OsNotifyPermissionState.denied;
      return OsNotifyPermissionState.notAsked;
    }
    return OsNotifyPermissionState.unsupported;
  }

  static Future<bool> shouldShowBanner() async {
    final state = await current();
    if (state == OsNotifyPermissionState.granted ||
        state == OsNotifyPermissionState.unsupported) {
      return false;
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey);
    if (raw != null) {
      final at = DateTime.tryParse(raw);
      if (at != null && DateTime.now().difference(at) < _cooldown) {
        return false;
      }
    }
    return true;
  }

  static Future<void> dismissBanner() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, DateTime.now().toIso8601String());
  }

  static Future<OsNotifyPermissionState> request() async {
    if (kIsWeb) return current();
    final status = await Permission.notification.request();
    if (status.isGranted) return OsNotifyPermissionState.granted;
    if (status.isPermanentlyDenied) return OsNotifyPermissionState.blocked;
    if (status.isDenied) return OsNotifyPermissionState.denied;
    return OsNotifyPermissionState.notAsked;
  }

  static Future<void> openSystemSettings() async {
    await openAppSettings();
  }
}

/// Compact banner for Notifications screen / prefs sheet.
class OsNotifyPermissionBanner extends StatefulWidget {
  const OsNotifyPermissionBanner({super.key});

  @override
  State<OsNotifyPermissionBanner> createState() => _OsNotifyPermissionBannerState();
}

class _OsNotifyPermissionBannerState extends State<OsNotifyPermissionBanner> {
  OsNotifyPermissionState? _state;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final show = await OsNotifyPermissionUx.shouldShowBanner();
    final state = await OsNotifyPermissionUx.current();
    if (!mounted) return;
    setState(() {
      _visible = show;
      _state = state;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible || _state == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final blocked = _state == OsNotifyPermissionState.blocked;
    return Card(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              blocked
                  ? 'Notifications are blocked for this app'
                  : 'Enable notifications to get leave, visitor, and CRM alerts',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              blocked
                  ? 'Open system settings → Apps → NBSince1946 → Notifications, then turn them on.'
                  : 'We only ask occasionally. You can change this later in system settings.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton(
                  onPressed: () async {
                    await OsNotifyPermissionUx.dismissBanner();
                    if (mounted) setState(() => _visible = false);
                  },
                  child: const Text('Not now'),
                ),
                const Spacer(),
                if (blocked)
                  FilledButton(
                    onPressed: () async {
                      await OsNotifyPermissionUx.openSystemSettings();
                      await _refresh();
                    },
                    child: const Text('Open settings'),
                  )
                else
                  FilledButton(
                    onPressed: () async {
                      final next = await OsNotifyPermissionUx.request();
                      if (next == OsNotifyPermissionState.granted) {
                        await OsNotifyPermissionUx.dismissBanner();
                      }
                      await _refresh();
                    },
                    child: const Text('Allow'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
