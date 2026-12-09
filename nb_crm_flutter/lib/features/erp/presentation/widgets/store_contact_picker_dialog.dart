import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/purchase_repository.dart';

class StoreContactChoice {
  const StoreContactChoice({
    required this.name,
    this.phone,
    this.employeeId,
  });

  final String name;
  final String? phone;
  final int? employeeId;
}

/// Pick store contact from employees (searchable) or enter manually — printed on PO.
Future<StoreContactChoice?> showStoreContactPickerDialog(
  BuildContext context, {
  required String title,
  required String subtitle,
  String confirmLabel = 'Continue',
  bool barrierDismissible = false,
}) {
  return showDialog<StoreContactChoice>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (ctx) => _StoreContactPickerDialog(
      title: title,
      subtitle: subtitle,
      confirmLabel: confirmLabel,
    ),
  );
}

class _StoreContactPickerDialog extends StatefulWidget {
  const _StoreContactPickerDialog({
    required this.title,
    required this.subtitle,
    required this.confirmLabel,
  });

  final String title;
  final String subtitle;
  final String confirmLabel;

  @override
  State<_StoreContactPickerDialog> createState() => _StoreContactPickerDialogState();
}

class _StoreContactPickerDialogState extends State<_StoreContactPickerDialog> {
  final _searchCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  List<Map<String, dynamic>> _employees = [];
  List<Map<String, dynamic>> _filtered = [];
  bool _loading = true;
  String? _error;
  int? _selectedEmployeeId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await context.read<PurchaseRepository>().listEmployeesForStoreContact();
      if (!mounted) return;
      setState(() {
        _employees = list;
        _filtered = list;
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

  void _applyFilter(String q) {
    final needle = q.trim().toLowerCase();
    setState(() {
      if (needle.isEmpty) {
        _filtered = _employees;
      } else {
        _filtered = _employees.where((e) {
          final hay = [
            e['fullName'],
            e['employeeCode'],
            e['phone'],
            e['displayLabel'],
          ].whereType<Object?>().map((v) => v.toString().toLowerCase()).join(' ');
          return hay.contains(needle);
        }).toList();
      }
    });
  }

  void _pickEmployee(Map<String, dynamic> e) {
    final id = int.tryParse('${e['id']}');
    final name = e['fullName']?.toString() ?? '';
    final phone = e['phone']?.toString() ?? '';
    setState(() {
      _selectedEmployeeId = id;
      _nameCtrl.text = name;
      _phoneCtrl.text = phone;
    });
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter or select store contact person name')),
      );
      return;
    }
    Navigator.pop(
      context,
      StoreContactChoice(
        name: name,
        phone: _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
        employeeId: _selectedEmployeeId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.subtitle, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 14),
            const Text(
              'Store contact person *',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Shown on the Purchase Order (delivery / site contact). Pick an employee or type manually.',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                labelText: 'Search employees',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: _applyFilter,
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_error != null)
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))
            else
              SizedBox(
                height: 160,
                child: _filtered.isEmpty
                    ? const Center(child: Text('No employees match — enter name manually below'))
                    : ListView.builder(
                        itemCount: _filtered.length,
                        itemBuilder: (context, i) {
                          final e = _filtered[i];
                          final id = int.tryParse('${e['id']}');
                          final selected = id != null && id == _selectedEmployeeId;
                          final phone = e['phone']?.toString();
                          return ListTile(
                            dense: true,
                            selected: selected,
                            leading: Icon(
                              selected ? Icons.check_circle : Icons.person_outline,
                              size: 20,
                            ),
                            title: Text(e['fullName']?.toString() ?? '—'),
                            subtitle: Text(
                              [
                                if ((e['employeeCode']?.toString() ?? '').isNotEmpty)
                                  e['employeeCode'],
                                if (phone != null && phone.isNotEmpty) phone,
                                if (phone == null || phone.isEmpty) 'No phone on file',
                              ].join(' · '),
                              style: const TextStyle(fontSize: 12),
                            ),
                            onTap: () => _pickEmployee(e),
                          );
                        },
                      ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Contact name *',
                hintText: 'Select above or type manually',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) {
                if (_selectedEmployeeId != null) {
                  setState(() => _selectedEmployeeId = null);
                }
              },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phoneCtrl,
              decoration: const InputDecoration(
                labelText: 'Contact number',
                hintText: 'Auto-filled from employee, or type',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              keyboardType: TextInputType.phone,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
