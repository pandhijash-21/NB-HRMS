import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/crm_repository.dart';

/// Responsive Commissions & Approvals modal/sheet:
/// - My Commissions: visible to any assigned employee (including Hub Admins)
/// - Deal Approvals: Partner commissions (Hub Admin / System Admin) & Salesperson commissions (HR / System Admin / CRM_COMMISSION_APPROVE)
/// - Salesperson Rates: HR / System Admin only
class CrmCommissionsSheet extends StatefulWidget {
  final int initialTab;

  const CrmCommissionsSheet({super.key, this.initialTab = 0});

  static Future<void> show(BuildContext context, {int initialTab = 0}) {
    final isWide = MediaQuery.of(context).size.width >= 760;
    if (isWide) {
      return showDialog(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840, maxHeight: 720),
            child: CrmCommissionsSheet(initialTab: initialTab),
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
          initialChildSize: 0.92,
          minChildSize: 0.55,
          maxChildSize: 0.96,
          builder: (_, __) => CrmCommissionsSheet(initialTab: initialTab),
        ),
      ),
    );
  }

  @override
  State<CrmCommissionsSheet> createState() => _CrmCommissionsSheetState();
}

class _CrmCommissionsSheetState extends State<CrmCommissionsSheet> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _loading = true;
  Map<String, dynamic>? _myData;
  List<Map<String, dynamic>> _deals = [];
  List<Map<String, dynamic>> _employees = [];
  bool _canManageEmployeeRates = false;
  String _statusFilter = 'ALL';
  String _empSearch = '';

  @override
  void initState() {
    super.initState();
    final authState = context.read<AuthBloc>().state;
    final role = (authState.user?.role ?? '').toUpperCase();
    final isAdminOrHr = role == 'ADMIN' ||
        role == 'SUPER_ADMIN' ||
        role == 'SYSTEM_ADMIN' ||
        role == 'HR' ||
        role == 'HR_HEAD' ||
        role == 'HR_ADMIN' ||
        role == 'HR_MANAGER' ||
        authState.user?.companyAdminGranted == true;
    _canManageEmployeeRates = isAdminOrHr;
    _tabController = TabController(
      length: _canManageEmployeeRates ? 3 : 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, _canManageEmployeeRates ? 2 : 1),
    );
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    final repo = context.read<CrmRepository>();
    try {
      final results = await Future.wait([
        repo.getMySalesCommissions().catchError((_) => <String, dynamic>{}),
        repo.listDealCommissions(status: _statusFilter).catchError((_) => <Map<String, dynamic>>[]),
        if (_canManageEmployeeRates)
          repo.listEmployeeSalesCommissions().catchError((_) => <Map<String, dynamic>>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _myData = results[0] as Map<String, dynamic>;
        _deals = results[1] as List<Map<String, dynamic>>;
        if (_canManageEmployeeRates && results.length > 2) {
          _employees = results[2] as List<Map<String, dynamic>>;
        }
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _decideDeal(Map<String, dynamic> deal, String action) async {
    final dealCtrl = TextEditingController(text: (deal['dealAmount'] ?? 0).toString());
    final rateCtrl = TextEditingController(text: (deal['commissionRate'] ?? 0).toString());
    final remarksCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${action == 'APPROVE' ? 'Approve' : 'Reject'} Commission'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${deal['beneficiaryType'] == 'PARTNER' ? (deal['partnerName'] ?? 'Partner') : (deal['employeeName'] ?? 'Salesperson')} • Lead: ${deal['leadName'] ?? ''}',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: dealCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Deal Amount', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: rateCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Commission Rate (%)', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: remarksCtrl,
                decoration: InputDecoration(
                  labelText: action == 'REJECT' ? 'Rejection Reason' : 'Remarks (Optional)',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: action == 'APPROVE' ? const Color(0xFF0D9488) : Colors.redAccent,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(action == 'APPROVE' ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    try {
      await context.read<CrmRepository>().decideDealCommission(
            deal['id'].toString(),
            action: action,
            dealAmount: double.tryParse(dealCtrl.text.trim()),
            commissionRate: double.tryParse(rateCtrl.text.trim()),
            rejectionReason: action == 'REJECT' ? remarksCtrl.text.trim() : null,
            remarks: remarksCtrl.text.trim(),
          );
      if (!mounted) return;
      _loadAll();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _editEmployeeRate(Map<String, dynamic> emp) async {
    final rateCtrl = TextEditingController(
      text: emp['commissionRate'] != null ? emp['commissionRate'].toString() : '',
    );
    final notesCtrl = TextEditingController(text: (emp['notes'] ?? '').toString());
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Sales Commission — ${emp['fullName'] ?? ''}'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: rateCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Fixed Sales Commission Rate (%) *',
                  hintText: 'e.g. 1.5',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Notes / Terms',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Save')),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    final parsed = double.tryParse(rateCtrl.text.trim());
    if (parsed == null || parsed < 0 || parsed > 100) return;
    try {
      await context.read<CrmRepository>().updateEmployeeSalesCommission(
            (emp['employeeId'] as num).toInt(),
            commissionRate: parsed,
            notes: notesCtrl.text.trim(),
          );
      if (!mounted) return;
      _loadAll();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1A1714) : Colors.white;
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
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
            child: Row(
              children: [
                const Icon(Icons.percent_rounded, color: gold, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Commissions & Deal Approvals',
                        style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800, color: textPrimary),
                      ),
                      Text(
                        'View your assigned commission, approve Partner/Salesperson deals, and manage fixed rates.',
                        style: GoogleFonts.inter(fontSize: 12, color: textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(onPressed: _loadAll, icon: Icon(Icons.refresh_rounded, color: textMuted)),
                IconButton(onPressed: () => Navigator.of(context).pop(), icon: Icon(Icons.close_rounded, color: textMuted)),
              ],
            ),
          ),
          TabBar(
            controller: _tabController,
            labelColor: gold,
            indicatorColor: gold,
            unselectedLabelColor: textMuted,
            tabs: [
              const Tab(text: 'My Commissions'),
              const Tab(text: 'Deal Approvals'),
              if (_canManageEmployeeRates) const Tab(text: 'Salesperson Rates'),
            ],
          ),
          Divider(height: 1, color: border),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildMyTab(textPrimary, textMuted, border),
                      _buildDealsTab(textPrimary, textMuted, border),
                      if (_canManageEmployeeRates) _buildEmployeesTab(textPrimary, textMuted, border),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildMyTab(Color textPrimary, Color textMuted, Color border) {
    final rate = _myData?['commissionRate'];
    final approved = _myData?['approvedTotal'] ?? 0;
    final pending = _myData?['pendingTotal'] ?? 0;
    final deals = (_myData?['deals'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _statCard('Fixed Sales Rate', rate != null ? '$rate%' : 'Not Set', const Color(0xFFC5A059), border),
            _statCard('Approved Earnings', '₹$approved', const Color(0xFF10B981), border),
            _statCard('Pending Approval', '₹$pending', const Color(0xFFF59E0B), border),
          ],
        ),
        const SizedBox(height: 16),
        Text('My Deal Commissions', style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: textPrimary)),
        const SizedBox(height: 8),
        if (deals.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text('No deal commissions recorded yet.', style: TextStyle(color: textMuted))),
          )
        else
          ...deals.map((d) => _dealCard(d, textPrimary, textMuted, border, showActions: false)),
      ],
    );
  }

  Widget _buildDealsTab(Color textPrimary, Color textMuted, Color border) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: ['ALL', 'PENDING', 'APPROVED', 'REJECTED'].map((st) {
              final selected = _statusFilter == st;
              return ChoiceChip(
                label: Text(st, style: const TextStyle(fontSize: 11.5)),
                selected: selected,
                onSelected: (_) {
                  setState(() => _statusFilter = st);
                  _loadAll();
                },
              );
            }).toList(),
          ),
        ),
        Expanded(
          child: _deals.isEmpty
              ? Center(child: Text('No deal commissions found.', style: TextStyle(color: textMuted)))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _deals.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) => _dealCard(_deals[idx], textPrimary, textMuted, border, showActions: true),
                ),
        ),
      ],
    );
  }

  Widget _buildEmployeesTab(Color textPrimary, Color textMuted, Color border) {
    final q = _empSearch.trim().toLowerCase();
    final filtered = _employees.where((e) {
      if (q.isEmpty) return true;
      return (e['fullName'] ?? '').toString().toLowerCase().contains(q) ||
          (e['employeeCode'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Search employee by name or code…',
              prefixIcon: Icon(Icons.search_rounded, size: 18),
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _empSearch = v),
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: filtered.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, idx) {
              final emp = filtered[idx];
              final rate = emp['commissionRate'];
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${emp['fullName'] ?? ''} (${emp['employeeCode'] ?? ''})',
                            style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: textPrimary),
                          ),
                          Text(
                            '${emp['designation'] ?? 'Staff'} • ${emp['department'] ?? ''}',
                            style: GoogleFonts.inter(fontSize: 11.5, color: textMuted),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      rate != null ? '$rate%' : 'Not Set',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: rate != null ? const Color(0xFF0D9488) : textMuted,
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: () => _editEmployeeRate(emp),
                      child: Text(rate != null ? 'Edit' : 'Set Rate'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _statCard(String title, String value, Color color, Color border) {
    return Container(
      constraints: const BoxConstraints(minWidth: 160),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }

  Widget _dealCard(
    Map<String, dynamic> deal,
    Color textPrimary,
    Color textMuted,
    Color border, {
    required bool showActions,
  }) {
    final isPartner = deal['beneficiaryType'] == 'PARTNER';
    final status = (deal['status'] ?? 'PENDING').toString();
    final canApprove = showActions && status == 'PENDING' && deal['canApprove'] == true;
    final statusColor = status == 'APPROVED'
        ? const Color(0xFF10B981)
        : (status == 'REJECTED' ? Colors.redAccent : const Color(0xFFF59E0B));

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isPartner
                      ? '🤝 Partner: ${deal['partnerName'] ?? 'CP'}'
                      : '👤 Salesperson: ${deal['employeeName'] ?? 'Staff'}',
                  style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: textPrimary),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(status, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: statusColor)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Lead: ${deal['leadName'] ?? ''} (${deal['leadPhone'] ?? ''}) • Deal: ₹${deal['dealAmount']} • Rate: ${deal['commissionRate']}% • Commission: ₹${deal['commissionAmount']}',
            style: GoogleFonts.inter(fontSize: 12, color: textMuted),
          ),
          if (canApprove) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: () => _decideDeal(deal, 'REJECT'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent),
                  child: const Text('Reject'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => _decideDeal(deal, 'APPROVE'),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0D9488)),
                  child: const Text('Approve'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
