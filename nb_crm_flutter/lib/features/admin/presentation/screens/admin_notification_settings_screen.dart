import 'dart:convert';

import 'package:file_picker/file_picker.dart';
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
  List<Map<String, dynamic>> _audienceLists = const [];
  List<Map<String, dynamic>> _partners = const [];
  List<Map<String, dynamic>> _users = const [];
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
      final results = await Future.wait([
        _repo.list(),
        _repo.audits(),
        _repo.listAudienceLists().catchError((_) => const <Map<String, dynamic>>[]),
        _repo.listPartnersForTargeting().catchError((_) => const <Map<String, dynamic>>[]),
        _repo.listUsersForTargeting().catchError((_) => const <Map<String, dynamic>>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0];
        _audits = results[1];
        _audienceLists = results[2];
        _partners = results[3];
        _users = results[4];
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

  Future<void> _createAudienceListDialog() async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create Saved Audience List'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'List Name *', hintText: 'e.g. VIP Channel Partners'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: descCtrl,
              decoration: const InputDecoration(labelText: 'Description (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().length < 2) return;
    try {
      await _repo.createAudienceList(name: nameCtrl.text.trim(), description: descCtrl.text.trim());
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _manageAudienceListDialog(Map<String, dynamic> list) async {
    final listId = list['id']?.toString() ?? '';
    if (listId.isEmpty) return;
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final bulkCtrl = TextEditingController();
    String selectedRole = 'OTHER';
    List<Map<String, dynamic>> members = (list['members'] is List)
        ? (list['members'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];
    bool busy = false;

    Future<void> refreshMembers(StateSetter setLocal) async {
      final all = await _repo.listAudienceLists();
      final updated = all.where((l) => l['id']?.toString() == listId).firstOrNull;
      if (mounted) {
        setState(() => _audienceLists = all);
      }
      if (updated != null && updated['members'] is List) {
        setLocal(() {
          members = (updated['members'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        });
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Manage Emails · ${list['name'] ?? ''} (${members.length})'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Add Single Contact / Email', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Name (optional)', isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(flex: 2, child: TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Email *', isDense: true))),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: NbDropdownButtonFormField<String>(
                          initialValue: selectedRole,
                          decoration: const InputDecoration(labelText: 'Tag / Role', isDense: true),
                          items: const [
                            DropdownMenuItem(value: 'CP', child: Text('CP')),
                            DropdownMenuItem(value: 'CA', child: Text('CA')),
                            DropdownMenuItem(value: 'DSA', child: Text('DSA')),
                            DropdownMenuItem(value: 'MEMBER', child: Text('Member')),
                            DropdownMenuItem(value: 'OTHER', child: Text('Other / External')),
                          ],
                          onChanged: (v) => setLocal(() => selectedRole = v ?? 'OTHER'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: busy || emailCtrl.text.trim().isEmpty
                            ? null
                            : () async {
                                setLocal(() => busy = true);
                                try {
                                  await _repo.addAudienceMember(
                                    listId,
                                    name: nameCtrl.text.trim(),
                                    email: emailCtrl.text.trim(),
                                    partnerRole: selectedRole,
                                  );
                                  nameCtrl.clear();
                                  emailCtrl.clear();
                                  await refreshMembers(setLocal);
                                } catch (e) {
                                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                                } finally {
                                  setLocal(() => busy = false);
                                }
                              },
                        icon: const Icon(Icons.person_add_alt_1, size: 16),
                        label: const Text('Add'),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      const Text('Bulk Upload (CSV / Paste)', style: TextStyle(fontWeight: FontWeight.w700)),
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () async {
                                final picked = await FilePicker.pickFiles(
                                  type: FileType.custom,
                                  allowedExtensions: ['csv', 'txt'],
                                  withData: true,
                                );
                                if (picked == null || picked.files.isEmpty) return;
                                final bytes = picked.files.first.bytes;
                                if (bytes == null) return;
                                final text = utf8.decode(bytes, allowMalformed: true);
                                setLocal(() => busy = true);
                                try {
                                  final res = await _repo.importCsvToAudienceList(listId, text);
                                  await refreshMembers(setLocal);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Imported ${res['added'] ?? 0} emails (skipped ${res['skipped'] ?? 0}, invalid ${res['invalidCount'] ?? 0})',
                                        ),
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                                } finally {
                                  setLocal(() => busy = false);
                                }
                              },
                        icon: const Icon(Icons.upload_file_rounded, size: 16),
                        label: const Text('Upload CSV/TXT'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: bulkCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Or paste emails / CSV lines (Name, Email, Role)',
                      hintText: 'Amit Shah, amit@example.com, CP\nneha@example.com',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonal(
                      onPressed: busy || bulkCtrl.text.trim().isEmpty
                          ? null
                          : () async {
                              setLocal(() => busy = true);
                              try {
                                final res = await _repo.importCsvToAudienceList(listId, bulkCtrl.text);
                                bulkCtrl.clear();
                                await refreshMembers(setLocal);
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Added ${res['added'] ?? 0} emails (skipped ${res['skipped'] ?? 0}, invalid ${res['invalidCount'] ?? 0})',
                                      ),
                                    ),
                                  );
                                }
                              } catch (e) {
                                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                              } finally {
                                setLocal(() => busy = false);
                              }
                            },
                      child: const Text('Import Pasted Emails'),
                    ),
                  ),
                  const Divider(height: 24),
                  const Text('Saved Contacts', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  if (members.isEmpty)
                    const Text('No emails in this list yet.', style: TextStyle(fontSize: 12.5, color: Colors.grey))
                  else
                    for (final m in members)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(m['email']?.toString() ?? m['userId']?.toString() ?? ''),
                        subtitle: Text(
                          [
                            if ((m['name']?.toString() ?? '').isNotEmpty) m['name'].toString(),
                            if ((m['partnerRole']?.toString() ?? '').isNotEmpty) m['partnerRole'].toString(),
                            if ((m['sourceType']?.toString() ?? '').isNotEmpty) m['sourceType'].toString(),
                          ].join(' · '),
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: busy
                              ? null
                              : () async {
                                  setLocal(() => busy = true);
                                  try {
                                    await _repo.removeAudienceMember(listId, m['id'].toString());
                                    await refreshMembers(setLocal);
                                  } finally {
                                    setLocal(() => busy = false);
                                  }
                                },
                        ),
                      ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      ),
    );
  }

  Future<void> _openDynamicComposer() async {
    String displayType = 'banner';
    String deliveryMode = 'both';
    String audience = 'all';
    final badgeCtrl = TextEditingController(text: 'NB INFRA PROJECTS LTD.');
    final titleCtrl = TextEditingController();
    final subtitleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    final bannerUrlCtrl = TextEditingController();
    final ctaLabelCtrl = TextEditingController(text: 'Open in NB CRM');
    final ctaPathCtrl = TextEditingController(text: '/notifications');
    final rolesCtrl = TextEditingController();
    final extraEmailsCtrl = TextEditingController();
    final saveAsListCtrl = TextEditingController();
    final selectedPartnerRoles = <String>{'CP'};
    final selectedPartnerIds = <String>{};
    final selectedListIds = <String>{};
    final selectedUserIds = <String>{};
    final userSearchCtrl = TextEditingController();
    final slides = <Map<String, TextEditingController>>[
      {
        'title': TextEditingController(),
        'body': TextEditingController(),
        'imageUrl': TextEditingController(),
        'ctaLabel': TextEditingController(),
        'ctaPath': TextEditingController(),
      },
    ];
    bool sending = false;
    int previewTab = 0; // 0 = Notification, 1 = Email

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Dynamic Mail & Notification Studio'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NbDropdownButtonFormField<String>(
                    initialValue: displayType,
                    decoration: const InputDecoration(labelText: 'Notification / Mail Type'),
                    items: const [
                      DropdownMenuItem(value: 'standard', child: Text('Standard Notification')),
                      DropdownMenuItem(value: 'banner', child: Text('Hero Banner Notification')),
                      DropdownMenuItem(value: 'multi_slide', child: Text('Multi-Slide Carousel')),
                      DropdownMenuItem(value: 'alert', child: Text('High-Priority Alert')),
                    ],
                    onChanged: (v) => setLocal(() => displayType = v ?? 'banner'),
                  ),
                  const SizedBox(height: 10),
                  NbDropdownButtonFormField<String>(
                    initialValue: deliveryMode,
                    decoration: const InputDecoration(labelText: 'Delivery Channel'),
                    items: const [
                      DropdownMenuItem(value: 'both', child: Text('Push + In-App + Branded Email')),
                      DropdownMenuItem(value: 'push_and_inapp', child: Text('Push + In-App Only')),
                      DropdownMenuItem(value: 'email_only', child: Text('Branded Email Only')),
                    ],
                    onChanged: (v) => setLocal(() => deliveryMode = v ?? 'both'),
                  ),
                  const SizedBox(height: 10),
                  NbDropdownButtonFormField<String>(
                    initialValue: audience,
                    decoration: const InputDecoration(labelText: 'Audience'),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('All Active Employees')),
                      DropdownMenuItem(value: 'users', child: Text('Specific Person(s) / User(s)')),
                      DropdownMenuItem(value: 'roles', child: Text('Specific Roles')),
                      DropdownMenuItem(value: 'partners', child: Text('Partners (CP / CA / DSA / Member)')),
                      DropdownMenuItem(value: 'audience_list', child: Text('Saved Audience List(s)')),
                    ],
                    onChanged: (v) => setLocal(() => audience = v ?? 'all'),
                  ),
                  if (audience == 'users') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: userSearchCtrl,
                      onChanged: (_) => setLocal(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Search person by name, username, or email',
                        prefixIcon: Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 130,
                      child: ListView(
                        children: [
                          for (final u in _users.where((u) {
                            final q = userSearchCtrl.text.trim().toLowerCase();
                            if (q.isEmpty) return true;
                            return (u['fullName'] ?? '').toString().toLowerCase().contains(q) ||
                                (u['email'] ?? '').toString().toLowerCase().contains(q) ||
                                (u['username'] ?? '').toString().toLowerCase().contains(q);
                          }))
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              value: selectedUserIds.contains(u['userId']?.toString()),
                              title: Text('${u['fullName'] ?? u['username']}', overflow: TextOverflow.ellipsis),
                              subtitle: Text(
                                '${u['role'] ?? ''}${(u['email'] ?? '').toString().isNotEmpty ? ' · ${u['email']}' : ''}',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              onChanged: (chk) => setLocal(() {
                                final uid = u['userId']?.toString() ?? '';
                                if (uid.isEmpty) return;
                                if (chk == true) {
                                  selectedUserIds.add(uid);
                                } else {
                                  selectedUserIds.remove(uid);
                                }
                              }),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (audience == 'roles') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: rolesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Role names (comma separated)',
                        hintText: 'SALES, HR, ADMIN',
                      ),
                    ),
                  ],
                  if (audience == 'partners') ...[
                    const SizedBox(height: 8),
                    const Text('Partner Types', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final r in const ['ALL', 'CP', 'CA', 'DSA', 'MEMBER'])
                          FilterChip(
                            label: Text(r),
                            selected: selectedPartnerRoles.contains(r),
                            onSelected: (sel) => setLocal(() {
                              if (r == 'ALL') {
                                selectedPartnerRoles.clear();
                                if (sel) selectedPartnerRoles.add('ALL');
                              } else {
                                selectedPartnerRoles.remove('ALL');
                                if (sel) {
                                  selectedPartnerRoles.add(r);
                                } else {
                                  selectedPartnerRoles.remove(r);
                                }
                              }
                            }),
                          ),
                      ],
                    ),
                    if (_partners.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Optional: pick specific partners (${selectedPartnerIds.length} selected, leave empty for all matching roles)',
                        style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 110,
                        child: ListView(
                          children: [
                            for (final p in _partners.where((pt) {
                              if (selectedPartnerRoles.isEmpty || selectedPartnerRoles.contains('ALL')) return true;
                              return selectedPartnerRoles.contains((pt['role'] ?? 'CP').toString().toUpperCase());
                            }))
                              CheckboxListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                value: selectedPartnerIds.contains(p['id'].toString()),
                                title: Text('${p['name']} (${p['role']})', style: const TextStyle(fontSize: 12.5)),
                                subtitle: Text(p['email']?.toString() ?? 'No email', style: const TextStyle(fontSize: 11)),
                                onChanged: (v) => setLocal(() {
                                  final id = p['id'].toString();
                                  if (v == true) {
                                    selectedPartnerIds.add(id);
                                  } else {
                                    selectedPartnerIds.remove(id);
                                  }
                                }),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                  if (audience == 'audience_list') ...[
                    const SizedBox(height: 8),
                    if (_audienceLists.isEmpty)
                      const Text('No saved audience lists yet. Create one in the Audiences section.', style: TextStyle(fontSize: 12, color: Colors.orange))
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final l in _audienceLists)
                            FilterChip(
                              label: Text('${l['name']} (${(l['_count'] as Map?)?['members'] ?? 0})'),
                              selected: selectedListIds.contains(l['id'].toString()),
                              onSelected: (sel) => setLocal(() {
                                final id = l['id'].toString();
                                if (sel) {
                                  selectedListIds.add(id);
                                } else {
                                  selectedListIds.remove(id);
                                }
                              }),
                            ),
                        ],
                      ),
                  ],
                  const SizedBox(height: 8),
                  TextField(
                    controller: extraEmailsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Extra external emails (optional, comma separated)',
                    ),
                  ),
                  if (extraEmailsCtrl.text.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: saveAsListCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Save these emails as a reusable Audience List (optional)',
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextField(controller: badgeCtrl, onChanged: (_) => setLocal(() {}), decoration: const InputDecoration(labelText: 'Badge / Header Tag')),
                  const SizedBox(height: 8),
                  TextField(controller: titleCtrl, onChanged: (_) => setLocal(() {}), decoration: const InputDecoration(labelText: 'Title *')),
                  const SizedBox(height: 8),
                  TextField(controller: subtitleCtrl, onChanged: (_) => setLocal(() {}), decoration: const InputDecoration(labelText: 'Subtitle (Email)')),
                  const SizedBox(height: 8),
                  TextField(
                    controller: bodyCtrl,
                    onChanged: (_) => setLocal(() {}),
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Message Body *'),
                  ),
                  if (displayType == 'banner') ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: bannerUrlCtrl,
                            onChanged: (_) => setLocal(() {}),
                            decoration: const InputDecoration(labelText: 'Banner Image URL (optional)'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          onPressed: sending
                              ? null
                              : () async {
                                  final picked = await FilePicker.pickFiles(
                                    type: FileType.image,
                                    withData: true,
                                  );
                                  if (picked == null || picked.files.isEmpty) return;
                                  final f = picked.files.first;
                                  if (f.bytes == null) return;
                                  try {
                                    final up = await _repo.uploadNotificationImage(
                                      bytes: f.bytes!,
                                      filename: f.name,
                                    );
                                    setLocal(() => bannerUrlCtrl.text = up.url);
                                  } catch (e) {
                                    if (mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('Image upload failed: $e')),
                                      );
                                    }
                                  }
                                },
                          icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                          label: const Text('Upload'),
                        ),
                      ],
                    ),
                    if (bannerUrlCtrl.text.trim().startsWith('http')) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          bannerUrlCtrl.text.trim(),
                          height: 90,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    ],
                  ],
                  if (displayType == 'multi_slide') ...[
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Slides', style: TextStyle(fontWeight: FontWeight.w700)),
                        TextButton.icon(
                          onPressed: () => setLocal(() {
                            slides.add({
                              'title': TextEditingController(),
                              'body': TextEditingController(),
                              'imageUrl': TextEditingController(),
                              'ctaLabel': TextEditingController(),
                              'ctaPath': TextEditingController(),
                            });
                          }),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Add Slide'),
                        ),
                      ],
                    ),
                    for (int i = 0; i < slides.length; i++) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade400),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('Slide ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w600)),
                                if (slides.length > 1)
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline, size: 18),
                                    onPressed: () => setLocal(() => slides.removeAt(i)),
                                  ),
                              ],
                            ),
                            TextField(controller: slides[i]['title'], onChanged: (_) => setLocal(() {}), decoration: const InputDecoration(labelText: 'Slide Title')),
                            TextField(controller: slides[i]['body'], onChanged: (_) => setLocal(() {}), decoration: const InputDecoration(labelText: 'Slide Body')),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: slides[i]['imageUrl'],
                                    decoration: const InputDecoration(labelText: 'Slide Image URL (optional)'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IconButton(
                                  tooltip: 'Upload slide image',
                                  icon: const Icon(Icons.cloud_upload_outlined, size: 20),
                                  onPressed: sending
                                      ? null
                                      : () async {
                                          final picked = await FilePicker.pickFiles(
                                            type: FileType.image,
                                            withData: true,
                                          );
                                          if (picked == null || picked.files.isEmpty) return;
                                          final f = picked.files.first;
                                          if (f.bytes == null) return;
                                          try {
                                            final up = await _repo.uploadNotificationImage(
                                              bytes: f.bytes!,
                                              filename: f.name,
                                            );
                                            setLocal(() => slides[i]['imageUrl']!.text = up.url);
                                          } catch (e) {
                                            if (mounted) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(content: Text('Image upload failed: $e')),
                                              );
                                            }
                                          }
                                        },
                                ),
                              ],
                            ),
                            TextField(controller: slides[i]['ctaLabel'], decoration: const InputDecoration(labelText: 'CTA Label (optional)')),
                            TextField(controller: slides[i]['ctaPath'], decoration: const InputDecoration(labelText: 'CTA Path / URL (optional)')),
                          ],
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: ctaLabelCtrl, onChanged: (_) => setLocal(() {}), decoration: const InputDecoration(labelText: 'CTA Button Label'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: ctaPathCtrl, onChanged: (_) => setLocal(() {}), decoration: const InputDecoration(labelText: 'CTA Route / URL'))),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildLiveStudioPreview(
                    ctx: ctx,
                    displayType: displayType,
                    deliveryMode: deliveryMode,
                    previewTab: previewTab,
                    onTabChanged: (t) => setLocal(() => previewTab = t),
                    badge: badgeCtrl.text.trim(),
                    title: titleCtrl.text.trim(),
                    subtitle: subtitleCtrl.text.trim(),
                    body: bodyCtrl.text.trim(),
                    bannerUrl: bannerUrlCtrl.text.trim(),
                    ctaLabel: ctaLabelCtrl.text.trim(),
                    slides: slides,
                  ),
                ],
              ),
            ),
          ),
          ),
          actions: [
            TextButton(onPressed: sending ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: sending
                  ? null
                  : () async {
                      if (titleCtrl.text.trim().length < 2 || bodyCtrl.text.trim().length < 2) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Title and Message Body are required.')),
                        );
                        return;
                      }
                      setLocal(() => sending = true);
                      try {
                        final res = await _repo.sendRichBroadcast({
                          'displayType': displayType,
                          'deliveryMode': deliveryMode,
                          'audience': audience,
                          if (audience == 'users' && selectedUserIds.isNotEmpty)
                            'userIds': selectedUserIds.toList(),
                          if (audience == 'roles')
                            'roleNames': rolesCtrl.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
                          if (audience == 'partners') ...{
                            'partnerRoles': selectedPartnerRoles.toList(),
                            if (selectedPartnerIds.isNotEmpty) 'partnerIds': selectedPartnerIds.toList(),
                          },
                          if (audience == 'audience_list')
                            'audienceListIds': selectedListIds.toList(),
                          if (extraEmailsCtrl.text.trim().isNotEmpty)
                            'extraEmails': extraEmailsCtrl.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
                          if (saveAsListCtrl.text.trim().isNotEmpty)
                            'saveAsListName': saveAsListCtrl.text.trim(),
                          'badge': badgeCtrl.text.trim(),
                          'title': titleCtrl.text.trim(),
                          'subtitle': subtitleCtrl.text.trim(),
                          'body': bodyCtrl.text.trim(),
                          if (bannerUrlCtrl.text.trim().isNotEmpty) 'bannerImageUrl': bannerUrlCtrl.text.trim(),
                          'ctaLabel': ctaLabelCtrl.text.trim(),
                          'ctaPath': ctaPathCtrl.text.trim(),
                          if (displayType == 'multi_slide')
                            'slides': slides
                                .map((s) => {
                                      'title': s['title']!.text.trim(),
                                      'body': s['body']!.text.trim(),
                                      if (s['imageUrl']!.text.trim().isNotEmpty) 'imageUrl': s['imageUrl']!.text.trim(),
                                      if (s['ctaLabel']!.text.trim().isNotEmpty) 'ctaLabel': s['ctaLabel']!.text.trim(),
                                      if (s['ctaPath']!.text.trim().isNotEmpty) 'ctaPath': s['ctaPath']!.text.trim(),
                                    })
                                .where((s) => (s['title'] as String).isNotEmpty || (s['body'] as String).isNotEmpty)
                                .toList(),
                        });
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Sent! Push: ${res['pushSent'] ?? 0}, Emails: ${res['emailSent'] ?? 0}',
                              ),
                            ),
                          );
                        }
                      } catch (e) {
                        setLocal(() => sending = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                        }
                      }
                    },
              child: Text(sending ? 'Sending...' : 'Send Now'),
            ),
          ],
        ),
      ),
    );
    userSearchCtrl.dispose();
  }

  /// Gmail-style Compose window for direct To / CC / BCC emails to specific people.
  Future<void> _openGmailComposeDialog() async {
    final toEmails = <String>[];
    final ccEmails = <String>[];
    final bccEmails = <String>[];
    final toCtrl = TextEditingController();
    final ccCtrl = TextEditingController();
    final bccCtrl = TextEditingController();
    final subjectCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    bool showCc = false;
    bool showBcc = false;
    bool useBrandedShell = false;
    bool sending = false;
    bool isExpanded = false;

    final directory = <({String name, String email, String tag})>[
      for (final u in _users)
        if ((u['email'] ?? '').toString().contains('@'))
          (
            name: (u['fullName'] ?? u['username'] ?? '').toString(),
            email: (u['email'] ?? '').toString().trim().toLowerCase(),
            tag: (u['role'] ?? 'STAFF').toString(),
          ),
      for (final p in _partners)
        if ((p['email'] ?? '').toString().contains('@'))
          (
            name: (p['companyOrFirmName'] ?? p['contactPersonName'] ?? p['username'] ?? '').toString(),
            email: (p['email'] ?? '').toString().trim().toLowerCase(),
            tag: (p['role'] ?? 'PARTNER').toString(),
          ),
    ];

    void addEmailsFromText(TextEditingController ctrl, List<String> target) {
      final raw = ctrl.text.trim();
      if (raw.isEmpty) return;
      for (final part in raw.split(RegExp(r'[,;\s]+'))) {
        final em = part.trim().toLowerCase();
        if (em.contains('@') && em.contains('.') && !target.contains(em)) {
          target.add(em);
        }
      }
      ctrl.clear();
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final theme = Theme.of(ctx);
          final isDark = theme.brightness == Brightness.dark;
          final surface = isDark ? const Color(0xFF1E1E22) : Colors.white;
          final headerBg = isDark ? const Color(0xFF2B2B30) : const Color(0xFFF2F6FC);
          final border = isDark ? const Color(0xFF33363D) : const Color(0xFFE0E3E7);
          final muted = isDark ? Colors.white60 : const Color(0xFF5F6368);
          const gmailBlue = Color(0xFF0B57D0);

          Future<void> pickFromDirectory(List<String> target) async {
            final searchCtrl = TextEditingController();
            await showDialog<void>(
              context: ctx,
              builder: (pCtx) => StatefulBuilder(
                builder: (pCtx, setPick) {
                  final q = searchCtrl.text.trim().toLowerCase();
                  final filtered = directory.where((d) {
                    if (q.isEmpty) return true;
                    return d.name.toLowerCase().contains(q) ||
                        d.email.toLowerCase().contains(q) ||
                        d.tag.toLowerCase().contains(q);
                  }).toList();
                  return AlertDialog(
                    title: const Text('Select Recipients'),
                    content: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440, maxHeight: 380),
                      child: SizedBox(
                        width: double.maxFinite,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextField(
                              controller: searchCtrl,
                              onChanged: (_) => setPick(() {}),
                              decoration: const InputDecoration(
                                hintText: 'Search staff or partner by name / email...',
                                prefixIcon: Icon(Icons.search_rounded, size: 18),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: ListView.builder(
                                itemCount: filtered.length,
                                itemBuilder: (_, i) {
                                  final item = filtered[i];
                                  final selected = target.contains(item.email);
                                  return CheckboxListTile(
                                    dense: true,
                                    value: selected,
                                    title: Text(item.name, overflow: TextOverflow.ellipsis),
                                    subtitle: Text('${item.email} · ${item.tag}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5)),
                                    onChanged: (chk) {
                                      setPick(() {
                                        if (chk == true) {
                                          if (!target.contains(item.email)) target.add(item.email);
                                        } else {
                                          target.remove(item.email);
                                        }
                                      });
                                      setLocal(() {});
                                    },
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    actions: [
                      FilledButton(
                        onPressed: () => Navigator.pop(pCtx),
                        child: const Text('Done'),
                      ),
                    ],
                  );
                },
              ),
            );
            searchCtrl.dispose();
          }

          Widget recipientRow({
            required String label,
            required List<String> emails,
            required TextEditingController ctrl,
            Widget? trailing,
          }) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: border)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 42,
                    child: Text(label, style: TextStyle(fontSize: 13, color: muted, fontWeight: FontWeight.w500)),
                  ),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final em in emails)
                          InputChip(
                            label: Text(em, style: const TextStyle(fontSize: 12)),
                            visualDensity: VisualDensity.compact,
                            onDeleted: sending ? null : () => setLocal(() => emails.remove(em)),
                          ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 140, maxWidth: 280),
                          child: TextField(
                            controller: ctrl,
                            enabled: !sending,
                            style: const TextStyle(fontSize: 13.5),
                            decoration: const InputDecoration(
                              hintText: 'Type email & press Enter',
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(vertical: 6),
                            ),
                            onChanged: (val) {
                              if (val.endsWith(',') || val.endsWith(' ')) {
                                setLocal(() => addEmailsFromText(ctrl, emails));
                              }
                            },
                            onSubmitted: (_) => setLocal(() => addEmailsFromText(ctrl, emails)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Pick from Directory',
                    icon: Icon(Icons.person_add_alt_1_outlined, size: 18, color: muted),
                    onPressed: sending ? null : () => pickFromDirectory(emails),
                  ),
                  if (trailing != null) trailing,
                ],
              ),
            );
          }

          final maxW = isExpanded ? 860.0 : 620.0;
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxW, maxHeight: isExpanded ? 740 : 620),
              child: Material(
                color: surface,
                elevation: 16,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      color: headerBg,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(
                        children: [
                          Icon(Icons.mail_outline_rounded, size: 18, color: isDark ? Colors.white : const Color(0xFF1F1F1F)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'New Message',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                                color: isDark ? Colors.white : const Color(0xFF1F1F1F),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: isExpanded ? 'Default size' : 'Expand',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(isExpanded ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded, size: 16, color: muted),
                            onPressed: () => setLocal(() => isExpanded = !isExpanded),
                          ),
                          IconButton(
                            tooltip: 'Close',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(Icons.close_rounded, size: 18, color: muted),
                            onPressed: sending ? null : () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                    ),
                    recipientRow(
                      label: 'To',
                      emails: toEmails,
                      ctrl: toCtrl,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!showCc)
                            TextButton(
                              onPressed: () => setLocal(() => showCc = true),
                              style: TextButton.styleFrom(minimumSize: Size.zero, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4)),
                              child: Text('Cc', style: TextStyle(fontSize: 12.5, color: muted)),
                            ),
                          if (!showBcc)
                            TextButton(
                              onPressed: () => setLocal(() => showBcc = true),
                              style: TextButton.styleFrom(minimumSize: Size.zero, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4)),
                              child: Text('Bcc', style: TextStyle(fontSize: 12.5, color: muted)),
                            ),
                        ],
                      ),
                    ),
                    if (showCc)
                      recipientRow(label: 'Cc', emails: ccEmails, ctrl: ccCtrl),
                    if (showBcc)
                      recipientRow(label: 'Bcc', emails: bccEmails, ctrl: bccCtrl),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: border))),
                      child: TextField(
                        controller: subjectCtrl,
                        enabled: !sending,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                        decoration: InputDecoration(
                          hintText: 'Subject',
                          hintStyle: TextStyle(color: muted, fontWeight: FontWeight.w400),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: TextField(
                          controller: bodyCtrl,
                          enabled: !sending,
                          maxLines: null,
                          expands: true,
                          textAlignVertical: TextAlignVertical.top,
                          style: const TextStyle(fontSize: 14, height: 1.5),
                          decoration: InputDecoration(
                            hintText: 'Write your message here...',
                            hintStyle: TextStyle(color: muted),
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(border: Border(top: BorderSide(color: border))),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: gmailBlue,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                ),
                                onPressed: sending
                                    ? null
                                    : () async {
                                        addEmailsFromText(toCtrl, toEmails);
                                        addEmailsFromText(ccCtrl, ccEmails);
                                        addEmailsFromText(bccCtrl, bccEmails);
                                        if (toEmails.isEmpty && ccEmails.isEmpty && bccEmails.isEmpty) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(content: Text('Add at least one recipient email.')),
                                          );
                                          return;
                                        }
                                        if (subjectCtrl.text.trim().isEmpty || bodyCtrl.text.trim().isEmpty) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(content: Text('Subject and Message body are required.')),
                                          );
                                          return;
                                        }
                                        setLocal(() => sending = true);
                                        try {
                                          final res = await _repo.sendDirectEmail(
                                            to: toEmails,
                                            cc: ccEmails,
                                            bcc: bccEmails,
                                            subject: subjectCtrl.text.trim(),
                                            body: bodyCtrl.text.trim(),
                                            useBrandedShell: useBrandedShell,
                                          );
                                          if (!ctx.mounted) return;
                                          Navigator.pop(ctx);
                                          if (mounted) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  res['skipped'] == true
                                                      ? 'SMTP not configured on server — email skipped.'
                                                      : 'Email sent to ${res['sent'] ?? toEmails.length} recipient(s).',
                                                ),
                                              ),
                                            );
                                          }
                                        } catch (e) {
                                          setLocal(() => sending = false);
                                          if (mounted) {
                                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                                          }
                                        }
                                      },
                                icon: sending
                                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Icon(Icons.send_rounded, size: 16),
                                label: Text(sending ? 'Sending...' : 'Send'),
                              ),
                              const SizedBox(width: 10),
                              FilterChip(
                                label: const Text('NB Branded Card', style: TextStyle(fontSize: 12)),
                                selected: useBrandedShell,
                                onSelected: sending ? null : (v) => setLocal(() => useBrandedShell = v),
                              ),
                              const SizedBox(width: 6),
                              OutlinedButton.icon(
                                onPressed: () => _showGmailPreviewDialog(
                                  to: toEmails,
                                  cc: ccEmails,
                                  bcc: bccEmails,
                                  subject: subjectCtrl.text.trim(),
                                  body: bodyCtrl.text.trim(),
                                  useBrandedShell: useBrandedShell,
                                ),
                                icon: const Icon(Icons.visibility_outlined, size: 16),
                                label: const Text('Preview', style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                          IconButton(
                            tooltip: 'Discard draft',
                            icon: Icon(Icons.delete_outline_rounded, color: muted),
                            onPressed: sending ? null : () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    toCtrl.dispose();
    ccCtrl.dispose();
    bccCtrl.dispose();
    subjectCtrl.dispose();
    bodyCtrl.dispose();
  }

  Widget _buildLiveStudioPreview({
    required BuildContext ctx,
    required String displayType,
    required String deliveryMode,
    required int previewTab,
    required ValueChanged<int> onTabChanged,
    required String badge,
    required String title,
    required String subtitle,
    required String body,
    required String bannerUrl,
    required String ctaLabel,
    required List<Map<String, TextEditingController>> slides,
  }) {
    final theme = Theme.of(ctx);
    const gold = Color(0xFFC5A059);
    final effectiveTab = deliveryMode == 'email_only'
        ? 1
        : (deliveryMode == 'push_and_inapp' ? 0 : previewTab);
    final effTitle = title.isEmpty ? 'Your Notification / Mail Title' : title;
    final effBody = body.isEmpty ? 'Your message content will appear here in real time.' : body;
    final effBadge = badge.isEmpty ? 'NB INFRA PROJECTS LTD.' : badge;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: gold.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.visibility_outlined, size: 16, color: gold),
                  SizedBox(width: 6),
                  Text('Live Preview', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                ],
              ),
              if (deliveryMode == 'both')
                SegmentedButton<int>(
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10, vertical: 4)),
                  ),
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Notification', style: TextStyle(fontSize: 11.5))),
                    ButtonSegment(value: 1, label: Text('Branded Email', style: TextStyle(fontSize: 11.5))),
                  ],
                  selected: {effectiveTab},
                  onSelectionChanged: (s) => onTabChanged(s.first),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (effectiveTab == 0)
            Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: displayType == 'alert' ? Colors.redAccent : gold.withValues(alpha: 0.55),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (bannerUrl.startsWith('http'))
                    Image.network(
                      bannerUrl,
                      height: 110,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF141416),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: gold.withValues(alpha: 0.6)),
                              ),
                              child: Image.asset('assets/images/nb-logo.png', fit: BoxFit.contain),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    margin: const EdgeInsets.only(bottom: 4),
                                    decoration: BoxDecoration(
                                      color: gold.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(effBadge, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: gold)),
                                  ),
                                  Text(effTitle, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                                  const SizedBox(height: 3),
                                  Text(effBody, style: theme.textTheme.bodySmall),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (displayType == 'multi_slide' && slides.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 115,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: slides.length,
                              separatorBuilder: (_, __) => const SizedBox(width: 8),
                              itemBuilder: (_, idx) {
                                final sImg = slides[idx]['imageUrl']?.text.trim() ?? '';
                                final sTitle = slides[idx]['title']?.text.trim() ?? '';
                                final sBody = slides[idx]['body']?.text.trim() ?? '';
                                return Container(
                                  width: 170,
                                  clipBehavior: Clip.antiAlias,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: theme.dividerColor),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (sImg.startsWith('http'))
                                        Image.network(sImg, height: 54, width: double.infinity, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                                      Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(sTitle.isEmpty ? 'Slide ${idx + 1}' : sTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11)),
                                            if (sBody.isNotEmpty)
                                              Text(sBody, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10)),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                        if (ctaLabel.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Text('$ctaLabel →', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: gold)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE5DFD3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(colors: [Color(0xFF11100E), Color(0xFF231E17)]),
                    ),
                    child: Row(
                      children: [
                        Image.asset('assets/images/nb-logo.png', height: 26),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('NB INFRA PROJECTS LTD.', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                              Text('BUILDING TRUST SINCE 1946', style: TextStyle(color: gold, fontSize: 8.5, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: gold.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: gold.withValues(alpha: 0.5)),
                          ),
                          child: Text(effBadge, style: const TextStyle(color: gold, fontSize: 8.5, fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                  ),
                  if (bannerUrl.startsWith('http'))
                    Image.network(bannerUrl, height: 100, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink())
                  else
                    Container(
                      height: 36,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(colors: [Color(0xFF1A1815), Color(0xFF2A241A)]),
                        border: Border(bottom: BorderSide(color: gold, width: 2)),
                      ),
                      alignment: Alignment.center,
                      child: const Text('ARCHITECTURAL HERO BANNER (INLINE)', style: TextStyle(color: gold, fontSize: 9.5, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
                    ),
                  Container(
                    color: const Color(0xFF181613),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(effTitle, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
                        if (subtitle.isNotEmpty)
                          Text(subtitle, style: const TextStyle(color: Color(0xFFD6D3D1), fontSize: 11.5)),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(effBody, style: const TextStyle(color: Color(0xFF1E293B), fontSize: 12.5, height: 1.45)),
                        if (ctaLabel.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1A1A1C),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: gold),
                              ),
                              child: Text(ctaLabel, style: const TextStyle(color: gold, fontSize: 11.5, fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showGmailPreviewDialog({
    required List<String> to,
    required List<String> cc,
    required List<String> bcc,
    required String subject,
    required String body,
    required bool useBrandedShell,
  }) async {
    const gold = Color(0xFFC5A059);
    await showDialog<void>(
      context: context,
      builder: (pCtx) => AlertDialog(
        title: Text(useBrandedShell ? 'NB Branded Email Preview' : 'Gmail-Style Email Preview'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (to.isNotEmpty) Text('To: ${to.join(', ')}', style: const TextStyle(fontSize: 12)),
                  if (cc.isNotEmpty) Text('Cc: ${cc.join(', ')}', style: const TextStyle(fontSize: 12)),
                  if (bcc.isNotEmpty) Text('Bcc: ${bcc.join(', ')}', style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 8),
                  if (useBrandedShell)
                    _buildLiveStudioPreview(
                      ctx: pCtx,
                      displayType: 'banner',
                      deliveryMode: 'email_only',
                      previewTab: 1,
                      onTabChanged: (_) {},
                      badge: 'NB DIRECT MAIL',
                      title: subject.isEmpty ? 'Subject' : subject,
                      subtitle: '',
                      body: body.isEmpty ? 'Message body...' : body,
                      bannerUrl: '',
                      ctaLabel: '',
                      slides: const [],
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            subject.isEmpty ? '(No Subject)' : subject,
                            style: const TextStyle(color: Color(0xFF202124), fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                          const Divider(),
                          Text(
                            body.isEmpty ? '(No Message)' : body,
                            style: const TextStyle(color: Color(0xFF202124), fontSize: 13.5, height: 1.5),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Sent via NB HRMS Mail',
                            style: TextStyle(color: gold, fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(pCtx), child: const Text('Close')),
        ],
      ),
    );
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

    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final pushCount = _items.where((i) => i['enabledPush'] == true).length;
    final emailCount = _items.where((i) => i['enabledEmail'] == true).length;
    final isDark = theme.brightness == Brightness.dark;
    const gold = Color(0xFFC5A059);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications & Emails'),
        actions: [
          if (isCompact) ...[
            IconButton(
              onPressed: _openGmailComposeDialog,
              tooltip: 'Gmail Compose',
              icon: const Icon(Icons.mail_outline_rounded),
            ),
            IconButton(
              onPressed: _openDynamicComposer,
              tooltip: 'Notification Studio',
              icon: const Icon(Icons.campaign_rounded),
            ),
          ] else ...[
            OutlinedButton.icon(
              onPressed: _openGmailComposeDialog,
              icon: const Icon(Icons.mail_outline_rounded, size: 17),
              label: const Text('Gmail Compose'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: _openDynamicComposer,
              icon: const Icon(Icons.campaign_rounded, size: 18),
              label: const Text('Notification Studio'),
            ),
          ],
          const SizedBox(width: 4),
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: EdgeInsets.all(isCompact ? 12 : 20),
                children: [
                  // Luxury Hero Communications Hub Card
                  Container(
                    padding: EdgeInsets.all(isCompact ? 16 : 22),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: LinearGradient(
                        colors: isDark
                            ? const [Color(0xFF1E1B16), Color(0xFF2B2419)]
                            : const [Color(0xFF1A1714), Color(0xFF2E261C)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      border: Border.all(color: gold.withValues(alpha: 0.45)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.14),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 620),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: gold.withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: gold.withValues(alpha: 0.45)),
                                    ),
                                    child: const Text(
                                      'NB COMMUNICATIONS STUDIO',
                                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: gold),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  const Text(
                                    'Mail, Push & Audience Control Center',
                                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Send direct Gmail-style emails (To / CC / BCC) to specific people, launch Hero Banners & Carousels, or manage system-wide push & email channels.',
                                    style: TextStyle(fontSize: 12.5, color: Colors.white.withValues(alpha: 0.78), height: 1.4),
                                  ),
                                ],
                              ),
                            ),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: const Color(0xFF0B57D0),
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  ),
                                  onPressed: _openGmailComposeDialog,
                                  icon: const Icon(Icons.edit_rounded, size: 17),
                                  label: const Text('Gmail Compose', style: TextStyle(fontWeight: FontWeight.w700)),
                                ),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: gold,
                                    foregroundColor: Colors.black,
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  ),
                                  onPressed: _openDynamicComposer,
                                  icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                                  label: const Text('Broadcast Studio', style: TextStyle(fontWeight: FontWeight.w700)),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            _heroStatPill(Icons.tune_rounded, '${_items.length} Channels'),
                            _heroStatPill(Icons.notifications_active_outlined, '$pushCount Push Active'),
                            _heroStatPill(Icons.mark_email_read_outlined, '$emailCount Email Active'),
                            _heroStatPill(Icons.groups_2_outlined, '${_audienceLists.length} Saved Lists'),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              Text('Saved Audiences & Bulk Email Lists (${_audienceLists.length})', style: theme.textTheme.titleMedium),
                              FilledButton.tonalIcon(
                                onPressed: _createAudienceListDialog,
                                icon: const Icon(Icons.add, size: 18),
                                label: const Text('New List'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (_audienceLists.isEmpty)
                            Text(
                              'Create reusable audience lists and bulk upload CSV/TXT emails to repeatedly target the same groups.',
                              style: theme.textTheme.bodySmall,
                            )
                          else
                            for (final list in _audienceLists)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.group_rounded),
                                title: Text(list['name']?.toString() ?? ''),
                                subtitle: Text(
                                  '${(list['_count'] as Map?)?['members'] ?? 0} contacts${(list['description']?.toString() ?? '').isNotEmpty ? ' · ${list['description']}' : ''}',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => _manageAudienceListDialog(list),
                                      icon: const Icon(Icons.upload_file_rounded, size: 16),
                                      label: const Text('Manage / CSV'),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, size: 18),
                                      onPressed: () async {
                                        await _repo.deleteAudienceList(list['id'].toString());
                                        await _load();
                                      },
                                    ),
                                  ],
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Notification & Email Channels', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 860 ? 2 : 1;
                      final cardWidth = cols == 2 ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final item in _items)
                            SizedBox(
                              width: cardWidth,
                              child: _buildChannelCard(theme, item, gold),
                            ),
                        ],
                      );
                    },
                  ),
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

  Widget _heroStatPill(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFFC5A059)),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _buildChannelCard(ThemeData theme, Map<String, dynamic> item, Color gold) {
    final key = item['key']?.toString() ?? '';
    final recipients = (item['recipients'] is List ? item['recipients'] as List : const [])
        .whereType<Map>()
        .toList();
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: gold.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.notifications_outlined, size: 18, color: gold),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item['label']?.toString() ?? key,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        item['description']?.toString() ?? '',
                        style: theme.textTheme.bodySmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilterChip(
                  label: const Text('In-app'),
                  selected: item['enabledInbox'] == true,
                  onSelected: (v) => _toggle(key, 'inbox', v),
                ),
                FilterChip(
                  label: const Text('Push'),
                  selected: item['enabledPush'] == true,
                  onSelected: (v) => _toggle(key, 'push', v),
                ),
                FilterChip(
                  label: const Text('Email'),
                  selected: item['enabledEmail'] == true,
                  onSelected: (v) => _toggle(key, 'email', v),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text('Recipients (${recipients.length})', style: theme.textTheme.labelLarge),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => _addRecipient(key),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add'),
                ),
              ],
            ),
            if (recipients.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final r in recipients)
                    InputChip(
                      label: Text('${r['kind']}: ${r['value']}', style: const TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      onDeleted: () => _removeRecipient(key, Map<String, dynamic>.from(r)),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
