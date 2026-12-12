import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/notification_settings_repository.dart';

class AdminNotificationSettingsScreen extends StatefulWidget {
  const AdminNotificationSettingsScreen({super.key});

  @override
  State<AdminNotificationSettingsScreen> createState() =>
      _AdminNotificationSettingsScreenState();
}

class _AdminNotificationSettingsScreenState
    extends State<AdminNotificationSettingsScreen> {
  late final NotificationSettingsRepository _repo;
  List<Map<String, dynamic>> _items = const [];
  List<Map<String, dynamic>> _audits = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = NotificationSettingsRepository(dioClient: context.read<DioClient>());
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await _repo.list();
      final audits = await _repo.audits();
      if (!mounted) return;
      setState(() {
        _items = items;
        _audits = audits;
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

  Future<void> _toggle(String key, String channel, bool value) async {
    try {
      await _repo.updateChannels(
        key,
        enabledInbox: channel == 'inbox' ? value : null,
        enabledPush: channel == 'push' ? value : null,
        enabledEmail: channel == 'email' ? value : null,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _addRecipient(String key) async {
    final kindCtrl = ValueNotifier('email');
    final valueCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add recipient'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            NbDropdownButtonFormField<String>(
              initialValue: 'email',
              items: const [
                DropdownMenuItem(value: 'email', child: Text('Email')),
                DropdownMenuItem(value: 'user', child: Text('User ID')),
                DropdownMenuItem(value: 'role', child: Text('Role name')),
              ],
              onChanged: (v) => kindCtrl.value = v ?? 'email',
              decoration: const InputDecoration(labelText: 'Kind'),
            ),
            TextField(
              controller: valueCtrl,
              decoration: const InputDecoration(labelText: 'Value'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _repo.addRecipient(key, kind: kindCtrl.value, value: valueCtrl.text.trim());
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _removeRecipient(String key, Map<String, dynamic> recipient) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove recipient?'),
        content: Text('${recipient['kind']}: ${recipient['value']}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _repo.removeRecipient(key, recipient['id'].toString());
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final role = auth.user?.role;
    final can = Permissions.canManageNotificationAdmin(auth.permissions, role);
    final theme = Theme.of(context);

    if (!can) {
      return const Scaffold(
        body: Center(child: Text('You do not have access to Notification settings.')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications & Emails'),
        actions: [
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    'Global catalog of in-app, push, and email channels. Location-unavailable email stays off by default.',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                  const SizedBox(height: 12),
                  for (final item in _items) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item['label']?.toString() ?? item['key']?.toString() ?? '',
                                style: theme.textTheme.titleMedium),
                            Text(item['description']?.toString() ?? '',
                                style: theme.textTheme.bodySmall),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                FilterChip(
                                  label: const Text('In-app'),
                                  selected: item['enabledInbox'] == true,
                                  onSelected: (v) =>
                                      _toggle(item['key'].toString(), 'inbox', v),
                                ),
                                FilterChip(
                                  label: const Text('Push'),
                                  selected: item['enabledPush'] == true,
                                  onSelected: (v) =>
                                      _toggle(item['key'].toString(), 'push', v),
                                ),
                                FilterChip(
                                  label: const Text('Email'),
                                  selected: item['enabledEmail'] == true,
                                  onSelected: (v) =>
                                      _toggle(item['key'].toString(), 'email', v),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Text('Recipients', style: theme.textTheme.labelLarge),
                                const Spacer(),
                                TextButton.icon(
                                  onPressed: () => _addRecipient(item['key'].toString()),
                                  icon: const Icon(Icons.add, size: 16),
                                  label: const Text('Add'),
                                ),
                              ],
                            ),
                            ...(item['recipients'] is List
                                    ? (item['recipients'] as List)
                                    : const [])
                                .whereType<Map>()
                                .map(
                                  (r) => ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text('${r['kind']}: ${r['value']}'),
                                    trailing: IconButton(
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: () => _removeRecipient(
                                        item['key'].toString(),
                                        Map<String, dynamic>.from(r),
                                      ),
                                    ),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  const SizedBox(height: 16),
                  Text('Recent changes', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  for (final a in _audits.take(20))
                    ListTile(
                      dense: true,
                      title: Text('${a['action']} · ${a['settingKey']}'),
                      subtitle: Text('${a['actorUserId']} · ${a['createdAt']}'),
                    ),
                ],
              ),
            ),
    );
  }
}
