import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/visitor_repository.dart';
import '../../domain/visitor_models.dart';

class VisitorWorkflowsSheet extends StatefulWidget {
  final VisitorRepository repo;
  final List<VisitorTypeWorkflowConfig> initialWorkflows;
  final ValueChanged<List<VisitorTypeWorkflowConfig>> onSaved;

  const VisitorWorkflowsSheet({
    super.key,
    required this.repo,
    required this.initialWorkflows,
    required this.onSaved,
  });

  static Future<void> show(
    BuildContext context, {
    required VisitorRepository repo,
    required List<VisitorTypeWorkflowConfig> initialWorkflows,
    required ValueChanged<List<VisitorTypeWorkflowConfig>> onSaved,
  }) {
    final isWide = MediaQuery.of(context).size.width >= 760;
    if (isWide) {
      return showDialog(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760, maxHeight: 720),
            child: VisitorWorkflowsSheet(
              repo: repo,
              initialWorkflows: initialWorkflows,
              onSaved: onSaved,
            ),
          ),
        ),
      );
    }
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: DraggableScrollableSheet(
          initialChildSize: 0.9,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          builder: (_, __) => VisitorWorkflowsSheet(
            repo: repo,
            initialWorkflows: initialWorkflows,
            onSaved: onSaved,
          ),
        ),
      ),
    );
  }

  @override
  State<VisitorWorkflowsSheet> createState() => _VisitorWorkflowsSheetState();
}

class _VisitorWorkflowsSheetState extends State<VisitorWorkflowsSheet> {
  late List<VisitorTypeWorkflowConfig> _items;
  bool _saving = false;
  String? _error;

  static const _modes = <({String value, String label, String hint})>[
    (value: 'DIRECT_CLIENT', label: 'Direct Client', hint: 'Standard walk-in client (no CP or lead sync)'),
    (value: 'REGISTERED_CP', label: 'Registered CP (Hub)', hint: 'Matched in NB Hub; creates/assigns lead when client is provided'),
    (value: 'UNREGISTERED_CP', label: 'Visitor CP (Unregistered)', hint: 'New/unregistered CP tracked locally until registered in Hub'),
    (value: 'CP_CUSTOMER', label: 'CP Customer', hint: 'Customer brought/referred by a registered CP; creates & links lead'),
    (value: 'VENDOR_OTHER', label: 'Vendor / DSA / Other', hint: 'General visitor or partner without CP lead sync'),
  ];

  @override
  void initState() {
    super.initState();
    _items = List<VisitorTypeWorkflowConfig>.from(widget.initialWorkflows);
  }

  Future<void> _saveAll() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await widget.repo.updateConfig({
        'visitorWorkflows': _items.map((e) => e.toJson()).toList(),
      });
      if (!mounted) return;
      widget.onSaved(updated.visitorWorkflows);
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Failed to save workflows: $e';
      });
    }
  }

  Future<void> _addCustomType() async {
    final codeCtrl = TextEditingController();
    final labelCtrl = TextEditingController();
    String mode = 'VENDOR_OTHER';

    final created = await showDialog<VisitorTypeWorkflowConfig>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Add Visitor Type & Workflow'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: labelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Display Label *',
                    hintText: 'e.g. Corporate Partner',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: codeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Code (auto-uppercased) *',
                    hintText: 'e.g. CORPORATE_PARTNER',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: mode,
                  decoration: const InputDecoration(labelText: 'Workflow Mode'),
                  items: _modes
                      .map((m) => DropdownMenuItem(value: m.value, child: Text(m.label)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => mode = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final label = labelCtrl.text.trim();
                final rawCode = codeCtrl.text.trim().isEmpty ? label : codeCtrl.text.trim();
                final code = rawCode.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]+'), '_');
                if (label.isEmpty || code.isEmpty) return;
                Navigator.of(ctx).pop(
                  VisitorTypeWorkflowConfig(
                    code: code,
                    label: label,
                    sortOrder: _items.length + 1,
                    workflowMode: mode,
                    requiresCompanyClient: mode == 'REGISTERED_CP' || mode == 'UNREGISTERED_CP',
                    requiresAssignedStaff: mode == 'REGISTERED_CP' || mode == 'UNREGISTERED_CP',
                    showHubCpPicker: mode == 'REGISTERED_CP',
                    showReferringCpPicker: mode == 'CP_CUSTOMER',
                    isUnregisteredCp: mode == 'UNREGISTERED_CP',
                    createsLeadOnCheckIn: mode == 'REGISTERED_CP' || mode == 'CP_CUSTOMER',
                    syncsLeadToHub: mode == 'REGISTERED_CP' || mode == 'CP_CUSTOMER',
                    allowsCpTransfer: mode == 'REGISTERED_CP' || mode == 'CP_CUSTOMER',
                    showInPublicForm: mode != 'CP_CUSTOMER',
                  ),
                );
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (created != null && mounted) {
      setState(() {
        final idx = _items.indexWhere((e) => e.code == created.code);
        if (idx >= 0) {
          _items[idx] = created;
        } else {
          _items.add(created);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1A1714) : Colors.white;
    final card = isDark ? const Color(0xFF231F1B) : const Color(0xFFF8FAFC);
    final border = isDark ? const Color(0xFF3A332A) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textMuted = isDark ? Colors.white60 : const Color(0xFF64748B);
    const gold = Color(0xFFC5A059);

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 12),
            child: Row(
              children: [
                const Icon(Icons.tune_rounded, color: gold, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Visitor Types & Dynamic Workflows',
                        style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800, color: textPrimary),
                      ),
                      Text(
                        'Configure dropdown options, required fields, CRM lead creation, and NB Hub sync per visitor type.',
                        style: GoogleFonts.inter(fontSize: 12, color: textMuted),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _addCustomType,
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Add Type'),
                ),
                const SizedBox(width: 6),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: textMuted),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: border),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12.5)),
            ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount: _items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, idx) {
                final wf = _items[idx];
                return Container(
                  decoration: BoxDecoration(
                    color: card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: border),
                  ),
                  child: ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            wf.label,
                            style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: textPrimary),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: gold.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            wf.code,
                            style: GoogleFonts.spaceMono(fontSize: 10.5, fontWeight: FontWeight.w700, color: gold),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch.adaptive(
                          value: wf.isActive,
                          activeTrackColor: gold,
                          onChanged: (v) => setState(() => _items[idx] = wf.copyWith(isActive: v)),
                        ),
                      ],
                    ),
                    subtitle: Text(
                      'Mode: ${wf.workflowMode} • ${wf.createsLeadOnCheckIn ? "Creates Lead" : "Log Only"}${wf.syncsLeadToHub ? " • NB Hub Sync" : ""}',
                      style: GoogleFonts.inter(fontSize: 11.5, color: textMuted),
                    ),
                    children: [
                      const SizedBox(height: 6),
                      TextFormField(
                        initialValue: wf.label,
                        decoration: const InputDecoration(
                          labelText: 'Dropdown Label',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) => _items[idx] = _items[idx].copyWith(label: v),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: wf.workflowMode,
                        decoration: const InputDecoration(
                          labelText: 'Workflow Mode',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: _modes
                            .map((m) => DropdownMenuItem(value: m.value, child: Text(m.label)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _items[idx] = wf.copyWith(workflowMode: v));
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _flagChip('Require Company & Client', wf.requiresCompanyClient, (v) {
                            setState(() => _items[idx] = wf.copyWith(requiresCompanyClient: v));
                          }),
                          _flagChip('Require Assigned & Handled Staff', wf.requiresAssignedStaff, (v) {
                            setState(() => _items[idx] = wf.copyWith(requiresAssignedStaff: v));
                          }),
                          _flagChip('NB Hub CP Picker', wf.showHubCpPicker, (v) {
                            setState(() => _items[idx] = wf.copyWith(showHubCpPicker: v));
                          }),
                          _flagChip('Referring CP Picker', wf.showReferringCpPicker, (v) {
                            setState(() => _items[idx] = wf.copyWith(showReferringCpPicker: v));
                          }),
                          _flagChip('Track as Unregistered CP', wf.isUnregisteredCp, (v) {
                            setState(() => _items[idx] = wf.copyWith(isUnregisteredCp: v));
                          }),
                          _flagChip('Create CRM Lead on Check-In', wf.createsLeadOnCheckIn, (v) {
                            setState(() => _items[idx] = wf.copyWith(createsLeadOnCheckIn: v));
                          }),
                          _flagChip('Sync Lead to NB Hub', wf.syncsLeadToHub, (v) {
                            setState(() => _items[idx] = wf.copyWith(syncsLeadToHub: v));
                          }),
                          _flagChip('Allow CP Transfer', wf.allowsCpTransfer, (v) {
                            setState(() => _items[idx] = wf.copyWith(allowsCpTransfer: v));
                          }),
                          _flagChip('Show on Public Form', wf.showInPublicForm, (v) {
                            setState(() => _items[idx] = wf.copyWith(showInPublicForm: v));
                          }),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          Divider(height: 1, color: border),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: _saving ? null : _saveAll,
                  style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: Colors.black),
                  icon: _saving
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.save_rounded, size: 18),
                  label: Text(_saving ? 'Saving…' : 'Save Workflows'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _flagChip(String label, bool selected, ValueChanged<bool> onChanged) {
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 11.5)),
      selected: selected,
      onSelected: onChanged,
      selectedColor: const Color(0xFFC5A059).withValues(alpha: 0.22),
      checkmarkColor: const Color(0xFFC5A059),
    );
  }
}
