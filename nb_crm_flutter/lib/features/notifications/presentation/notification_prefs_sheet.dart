import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/push/os_permission_ux.dart';
import '../../../core/push/push_service.dart';

/// Per-module OS push toggles + quiet hours (defaults 22:00–07:00 Asia/Kolkata).
class NotificationPrefsSheet extends ConsumerStatefulWidget {
  const NotificationPrefsSheet({super.key});

  @override
  ConsumerState<NotificationPrefsSheet> createState() => _NotificationPrefsSheetState();
}

class _NotificationPrefsSheetState extends ConsumerState<NotificationPrefsSheet> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  Map<String, bool> _modules = {};
  bool _quietEnabled = true;
  final _startCtrl = TextEditingController(text: '22:00');
  final _endCtrl = TextEditingController(text: '07:00');

  static const _labels = <String, String>{
    'leave': 'Leave / WFH',
    'support': 'Support',
    'reimbursement': 'Reimbursements',
    'crm': 'CRM leads',
    'announce': 'Announcements',
    'visitor': 'Visitors',
    'task': 'Tasks',
    'purchase': 'Purchase',
    'punch': 'Punch reminders',
    'payment': 'Payment due',
    'profile': 'Profile changes',
    'meet': 'Meet / calls',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _startCtrl.dispose();
    _endCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref.read(pushApiProvider).getPreferences();
      final modules = data['modules'];
      final map = <String, bool>{};
      if (modules is Map) {
        for (final e in modules.entries) {
          map[e.key.toString()] = e.value == true;
        }
      }
      if (!mounted) return;
      setState(() {
        _modules = map.isEmpty
            ? {for (final k in _labels.keys) k: true}
            : map;
        _quietEnabled = data['quietHoursEnabled'] != false;
        _startCtrl.text = data['quietHoursStart']?.toString() ?? '22:00';
        _endCtrl.text = data['quietHoursEnd']?.toString() ?? '07:00';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(pushApiProvider).updatePreferences({
        'modules': _modules,
        'quietHoursEnabled': _quietEnabled,
        'quietHoursStart': _startCtrl.text.trim(),
        'quietHoursEnd': _endCtrl.text.trim(),
        'timezone': 'Asia/Kolkata',
      });
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Save failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: _loading
            ? const SizedBox(height: 180, child: Center(child: CircularProgressIndicator()))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Notification preferences', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    'Quiet hours default 22:00–07:00 Asia/Kolkata. Visitor & call alerts still notify.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  const OsNotifyPermissionBanner(),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Quiet hours'),
                    value: _quietEnabled,
                    onChanged: (v) => setState(() => _quietEnabled = v),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _startCtrl,
                          decoration: const InputDecoration(labelText: 'Start (HH:mm)'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _endCtrl,
                          decoration: const InputDecoration(labelText: 'End (HH:mm)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final e in _labels.entries)
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(e.value),
                            value: _modules[e.key] ?? true,
                            onChanged: (v) => setState(() => _modules[e.key] = v),
                          ),
                      ],
                    ),
                  ),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Saving…' : 'Save preferences'),
                  ),
                ],
              ),
      ),
    );
  }
}
