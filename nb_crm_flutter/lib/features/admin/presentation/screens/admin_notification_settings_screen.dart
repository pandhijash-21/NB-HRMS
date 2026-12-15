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
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0];
        _audits = results[1];
        _audienceLists = results[2];
        _partners = results[3];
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

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Dynamic Mail & Notification Studio'),
          content: SizedBox(
            width: 560,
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
                      DropdownMenuItem(value: 'roles', child: Text('Specific Roles')),
                      DropdownMenuItem(value: 'partners', child: Text('Partners (CP / CA / DSA / Member)')),
                      DropdownMenuItem(value: 'audience_list', child: Text('Saved Audience List(s)')),
                    ],
                    onChanged: (v) => setLocal(() => audience = v ?? 'all'),
                  ),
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
                  TextField(controller: badgeCtrl, decoration: const InputDecoration(labelText: 'Badge / Header Tag')),
                  const SizedBox(height: 8),
                  TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title *')),
                  const SizedBox(height: 8),
                  TextField(controller: subtitleCtrl, decoration: const InputDecoration(labelText: 'Subtitle (Email)')),
                  const SizedBox(height: 8),
                  TextField(
                    controller: bodyCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Message Body *'),
                  ),
                  if (displayType == 'banner') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: bannerUrlCtrl,
                      decoration: const InputDecoration(labelText: 'Banner Image URL (optional)'),
                    ),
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
                            TextField(controller: slides[i]['title'], decoration: const InputDecoration(labelText: 'Slide Title')),
                            TextField(controller: slides[i]['body'], decoration: const InputDecoration(labelText: 'Slide Body')),
                            TextField(controller: slides[i]['imageUrl'], decoration: const InputDecoration(labelText: 'Slide Image URL (optional)')),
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
                      Expanded(child: TextField(controller: ctaLabelCtrl, decoration: const InputDecoration(labelText: 'CTA Button Label'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: ctaPathCtrl, decoration: const InputDecoration(labelText: 'CTA Route / URL'))),
                    ],
                  ),
                ],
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

    final isCompact = MediaQuery.sizeOf(context).width < 520;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications & Emails'),
        actions: [
          if (isCompact)
            IconButton(
              onPressed: _openDynamicComposer,
              tooltip: 'Send Dynamic Mail / Notification',
              icon: const Icon(Icons.campaign_rounded),
            )
          else
            FilledButton.icon(
              onPressed: _openDynamicComposer,
              icon: const Icon(Icons.campaign_rounded, size: 18),
              label: const Text('Send Dynamic'),
            ),
          const SizedBox(width: 4),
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
                  Card(
                    color: theme.colorScheme.primaryContainer.withValues(alpha: 0.25),
                    child: ListTile(
                      leading: const Icon(Icons.auto_awesome_rounded),
                      title: const Text('Dynamic Mail & Notification Studio'),
                      subtitle: const Text(
                        'Send Standard, Hero Banner, Multi-Slide Carousel, or Alert notifications & branded emails.',
                      ),
                      trailing: FilledButton(
                        onPressed: _openDynamicComposer,
                        child: const Text('Compose'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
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
