import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import 'package:nb_crm_flutter/features/visitors/data/visitor_repository.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';

/// Lifetime public self check-in page: `/visitor-entry` or `/visitor-entry/:buildingId`.
class PublicVisitorEntryScreen extends StatefulWidget {
  const PublicVisitorEntryScreen({super.key, this.buildingId});

  final String? buildingId;

  @override
  State<PublicVisitorEntryScreen> createState() => _PublicVisitorEntryScreenState();
}

class _PublicVisitorEntryScreenState extends State<PublicVisitorEntryScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _purposeCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _clientCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _hostSearchCtrl = TextEditingController();

  bool _loadingMeta = true;
  bool _submitting = false;
  bool _codeMode = false;
  String? _error;
  String? _success;
  String? _buildingId;
  String? _buildingName;
  List<Map<String, dynamic>> _buildings = const [];
  List<Map<String, dynamic>> _hosts = const [];
  Map<String, dynamic>? _selectedHost;
  String _visitorType = 'CLIENT';

  VisitorRepository get _repo => context.read<VisitorRepository>();

  bool get _needsCompanyClient {
    final t = _visitorType.toUpperCase();
    return t == 'CHANNEL_PARTNER' || t == 'DSA' || t == 'CP' || t == 'VISITOR_CP';
  }

  @override
  void initState() {
    super.initState();
    _buildingId = (widget.buildingId ?? '').trim().isEmpty ? null : widget.buildingId!.trim();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMeta());
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _purposeCtrl.dispose();
    _companyCtrl.dispose();
    _clientCtrl.dispose();
    _codeCtrl.dispose();
    _hostSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMeta() async {
    setState(() {
      _loadingMeta = true;
      _error = null;
    });
    try {
      final data = await _repo.getPublicEntryMeta(buildingId: _buildingId);
      final buildings = (data['buildings'] is List)
          ? (data['buildings'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _buildingId = data['buildingId']?.toString() ?? _buildingId;
        _buildingName = data['buildingName']?.toString();
        _buildings = buildings;
        _loadingMeta = false;
      });
      await _searchHosts('');
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingMeta = false;
        _error = 'Could not load visitor entry. Check your connection and try again.';
      });
    }
  }

  Future<void> _searchHosts(String q) async {
    try {
      final list = await _repo.searchPublicHosts(q: q, limit: 25);
      if (!mounted) return;
      setState(() => _hosts = list);
    } catch (_) {}
  }

  Future<void> _submitWalkIn() async {
    FocusScope.of(context).unfocus();
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final purpose = _purposeCtrl.text.trim();
    if (name.isEmpty || phone.length < 10 || purpose.isEmpty || _selectedHost == null) {
      setState(() => _error = 'Name, mobile, To meet, and Purpose are required.');
      return;
    }
    if (_buildingId == null || _buildingId!.isEmpty) {
      setState(() => _error = kVisitorBuildingRequiredMessage);
      return;
    }
    if (_needsCompanyClient &&
        (_companyCtrl.text.trim().isEmpty || _clientCtrl.text.trim().isEmpty)) {
      setState(() => _error = 'Company name and Client name are required for CP / DSA.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _success = null;
    });
    try {
      final pass = await _repo.publicSelfCheckIn({
        'visitorName': name,
        'phoneNumber': phone,
        'hostEmployeeId': _selectedHost!['employeeId'],
        'purpose': purpose,
        'visitorType': _visitorType,
        'buildingId': _buildingId,
        if (_needsCompanyClient) 'companyName': _companyCtrl.text.trim(),
        if (_needsCompanyClient) 'clientName': _clientCtrl.text.trim(),
      });
      final when = DateFormat(kVisitorFacingTimePattern).format(pass.checkInTime.toLocal());
      if (!mounted) return;
      setState(() {
        _success =
            'Welcome ${pass.visitorName}! Checked in at $when. Show this confirmation at reception if asked.';
        _nameCtrl.clear();
        _phoneCtrl.clear();
        _purposeCtrl.clear();
        _companyCtrl.clear();
        _clientCtrl.clear();
        _selectedHost = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _redeemCode() async {
    FocusScope.of(context).unfocus();
    final code = _codeCtrl.text.trim().toUpperCase();
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-character entry code from WhatsApp.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _success = null;
    });
    try {
      final result = await _repo.redeemEntryCode(code: code, buildingId: _buildingId);
      if (!mounted) return;
      setState(() {
        _success =
            'Welcome ${result.visitor.visitorName}! You are checked in.';
        _codeCtrl.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final pad = width < 420 ? 16.0 : 24.0;

    return Scaffold(
      backgroundColor: const Color(0xFFF7F4EF),
      body: SafeArea(
        child: _loadingMeta
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(pad, 20, pad, 32),
                    children: [
                      Text(
                        'NB Visitor Entry',
                        style: GoogleFonts.inter(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF1C1917),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _buildingName != null
                            ? 'Self check-in · ${_buildingName!}'
                            : 'Self check-in',
                        style: GoogleFonts.inter(fontSize: 15, color: const Color(0xFF57534E)),
                      ),
                      const SizedBox(height: 18),
                      if (_buildings.length > 1 &&
                          (widget.buildingId == null || widget.buildingId!.isEmpty)) ...[
                        Text('Building', style: _labelStyle),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<String>(
                          value: _buildingId,
                          items: _buildings
                              .map(
                                (b) => DropdownMenuItem(
                                  value: b['id']?.toString(),
                                  child: Text(b['name']?.toString() ?? 'Building'),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() {
                            _buildingId = v;
                            _buildingName = _buildings
                                .cast<Map<String, dynamic>?>()
                                .firstWhere(
                                  (b) => b?['id']?.toString() == v,
                                  orElse: () => null,
                                )?['name']
                                ?.toString();
                          }),
                          decoration: _decoration('Select building'),
                        ),
                        const SizedBox(height: 14),
                      ],
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: false,
                            label: Text('Walk-in'),
                            icon: Icon(Icons.edit_outlined),
                          ),
                          ButtonSegment(
                            value: true,
                            label: Text('I have a code'),
                            icon: Icon(Icons.pin_outlined),
                          ),
                        ],
                        selected: {_codeMode},
                        onSelectionChanged: (s) => setState(() {
                          _codeMode = s.first;
                          _error = null;
                          _success = null;
                        }),
                      ),
                      const SizedBox(height: 18),
                      if (_error != null) _banner(_error!, isError: true),
                      if (_success != null) _banner(_success!, isError: false),
                      if (_codeMode) ..._codeForm() else ..._walkInForm(),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  List<Widget> _walkInForm() {
    return [
      Text('Name *', style: _labelStyle),
      const SizedBox(height: 6),
      TextField(
        controller: _nameCtrl,
        textCapitalization: TextCapitalization.words,
        decoration: _decoration('Your full name'),
      ),
      const SizedBox(height: 12),
      Text('Mobile number *', style: _labelStyle),
      const SizedBox(height: 6),
      TextField(
        controller: _phoneCtrl,
        keyboardType: TextInputType.phone,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(10),
        ],
        decoration: _decoration('10-digit mobile'),
      ),
      const SizedBox(height: 12),
      Text('Visitor type', style: _labelStyle),
      const SizedBox(height: 6),
      DropdownButtonFormField<String>(
        value: _visitorType,
        items: const [
          DropdownMenuItem(value: 'CLIENT', child: Text('Visitor')),
          DropdownMenuItem(value: 'CHANNEL_PARTNER', child: Text('CP')),
          DropdownMenuItem(value: 'DSA', child: Text('DSA')),
        ],
        onChanged: (v) => setState(() => _visitorType = v ?? 'CLIENT'),
        decoration: _decoration('Type'),
      ),
      if (_needsCompanyClient) ...[
        const SizedBox(height: 12),
        Text('Company name *', style: _labelStyle),
        const SizedBox(height: 6),
        TextField(controller: _companyCtrl, decoration: _decoration('Company / firm')),
        const SizedBox(height: 12),
        Text('Client name *', style: _labelStyle),
        const SizedBox(height: 6),
        TextField(controller: _clientCtrl, decoration: _decoration('Client name')),
      ],
      const SizedBox(height: 12),
      Text('To meet *', style: _labelStyle),
      const SizedBox(height: 6),
      TextField(
        controller: _hostSearchCtrl,
        decoration: _decoration('Search employee').copyWith(
          suffixIcon: IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => _searchHosts(_hostSearchCtrl.text),
          ),
        ),
        onChanged: (v) {
          if (v.trim().length >= 2 || v.isEmpty) _searchHosts(v);
        },
      ),
      const SizedBox(height: 8),
      if (_selectedHost != null)
        Chip(
          label: Text(_selectedHost!['fullName']?.toString() ?? 'Host'),
          onDeleted: () => setState(() => _selectedHost = null),
        ),
      ..._hosts.take(8).map((h) {
        final selected = _selectedHost?['employeeId'] == h['employeeId'];
        return ListTile(
          dense: true,
          selected: selected,
          title: Text(h['fullName']?.toString() ?? ''),
          subtitle: Text(
            [
              h['designation'],
              h['department'],
            ].where((e) => e != null && e.toString().isNotEmpty).join(' · '),
          ),
          onTap: () => setState(() => _selectedHost = h),
          contentPadding: EdgeInsets.zero,
          minVerticalPadding: 8,
        );
      }),
      const SizedBox(height: 12),
      Text('Purpose *', style: _labelStyle),
      const SizedBox(height: 6),
      TextField(
        controller: _purposeCtrl,
        decoration: _decoration('e.g. Meeting, Delivery'),
      ),
      const SizedBox(height: 20),
      SizedBox(
        height: 48,
        width: double.infinity,
        child: FilledButton(
          onPressed: _submitting ? null : _submitWalkIn,
          child: _submitting
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('Check in'),
        ),
      ),
    ];
  }

  List<Widget> _codeForm() {
    return [
      Text(
        'Enter the 6-character code from WhatsApp. Valid around your scheduled time (Asia/Kolkata), single use.',
        style: GoogleFonts.inter(fontSize: 14, color: const Color(0xFF57534E)),
      ),
      const SizedBox(height: 14),
      Text('Entry code *', style: _labelStyle),
      const SizedBox(height: 6),
      TextField(
        controller: _codeCtrl,
        textCapitalization: TextCapitalization.characters,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
          LengthLimitingTextInputFormatter(6),
        ],
        decoration: _decoration('e.g. AB12CD'),
      ),
      const SizedBox(height: 20),
      SizedBox(
        height: 48,
        width: double.infinity,
        child: FilledButton(
          onPressed: _submitting ? null : _redeemCode,
          child: _submitting
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('Check in with code'),
        ),
      ),
    ];
  }

  Widget _banner(String text, {required bool isError}) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isError ? const Color(0xFFFEE2E2) : const Color(0xFFDCFCE7),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: GoogleFonts.inter(
          color: isError ? const Color(0xFF991B1B) : const Color(0xFF166534),
          fontSize: 14,
        ),
      ),
    );
  }

  TextStyle get _labelStyle => GoogleFonts.inter(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: const Color(0xFF44403C),
      );

  InputDecoration _decoration(String hint) => InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      );
}
