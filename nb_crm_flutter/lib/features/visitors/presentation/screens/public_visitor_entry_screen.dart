import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:nb_crm_flutter/features/visitors/data/visitor_repository.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';

/// Lifetime public self check-in page — building-specific only: `/visitor-entry/:buildingId`.
/// Self-contained light/dark palettes so MaterialApp theme never hides labels/inputs.
class PublicVisitorEntryScreen extends StatefulWidget {
  const PublicVisitorEntryScreen({super.key, required this.buildingId});

  final String buildingId;

  @override
  State<PublicVisitorEntryScreen> createState() => _PublicVisitorEntryScreenState();
}

class _PublicEntryPalette {
  const _PublicEntryPalette({
    required this.bg,
    required this.card,
    required this.border,
    required this.text,
    required this.muted,
    required this.hint,
    required this.fieldFill,
    required this.accent,
    required this.onAccent,
    required this.errorBg,
    required this.errorFg,
    required this.okBg,
    required this.okFg,
    required this.chipBg,
  });

  final Color bg;
  final Color card;
  final Color border;
  final Color text;
  final Color muted;
  final Color hint;
  final Color fieldFill;
  final Color accent;
  final Color onAccent;
  final Color errorBg;
  final Color errorFg;
  final Color okBg;
  final Color okFg;
  final Color chipBg;

  static _PublicEntryPalette of(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const _PublicEntryPalette(
        bg: Color(0xFF121214),
        card: Color(0xFF1C1C1F),
        border: Color(0xFF3F3F46),
        text: Color(0xFFF5F5F4),
        muted: Color(0xFFA8A29E),
        hint: Color(0xFF78716C),
        fieldFill: Color(0xFF27272A),
        accent: Color(0xFFC4A46A),
        onAccent: Color(0xFF1A1A1C),
        errorBg: Color(0xFF450A0A),
        errorFg: Color(0xFFFECACA),
        okBg: Color(0xFF052E16),
        okFg: Color(0xFFBBF7D0),
        chipBg: Color(0xFF292524),
      );
    }
    return const _PublicEntryPalette(
      bg: Color(0xFFF7F4EF),
      card: Color(0xFFFFFFFF),
      border: Color(0xFFD6D3D1),
      text: Color(0xFF1C1917),
      muted: Color(0xFF57534E),
      hint: Color(0xFF78716C),
      fieldFill: Color(0xFFFFFFFF),
      accent: Color(0xFF8F7644),
      onAccent: Color(0xFFFFFFFF),
      errorBg: Color(0xFFFEE2E2),
      errorFg: Color(0xFF991B1B),
      okBg: Color(0xFFDCFCE7),
      okFg: Color(0xFF166534),
      chipBg: Color(0xFFF5F5F4),
    );
  }
}

class _PublicVisitorEntryScreenState extends State<PublicVisitorEntryScreen> with WidgetsBindingObserver {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _clientCtrl = TextEditingController();
  final _clientPhoneCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _hostSearchCtrl = TextEditingController();

  bool _loadingMeta = true;
  bool _submitting = false;
  bool _searchingHosts = false;
  bool _codeMode = false;
  String? _error;
  String? _success;
  String? _hostSearchError;
  late final String _buildingId;
  String? _buildingName;
  List<Map<String, dynamic>> _hosts = const [];
  List<ChannelPartnerOption> _channelPartners = const [];
  ChannelPartnerOption? _selectedChannelPartner;
  ChannelPartnerOption? _referredByCp;
  List<Map<String, String>> _visitorTypes = const [
    {'code': 'CHANNEL_PARTNER', 'label': 'Channel Partner', 'requiresCompanyClient': 'true'},
    {'code': 'VISITOR', 'label': 'Visitor', 'requiresCompanyClient': 'false'},
    {'code': 'CLIENT', 'label': 'Client / Customer', 'requiresCompanyClient': 'false'},
    {'code': 'CP_CUSTOMER', 'label': 'CP Customer', 'requiresCompanyClient': 'false'},
    {'code': 'DSA', 'label': 'DSA', 'requiresCompanyClient': 'true'},
    {'code': 'VISITOR_CP', 'label': 'Visitor CP (Unregistered)', 'requiresCompanyClient': 'true'},
    {'code': 'VENDOR', 'label': 'Vendor / Partner', 'requiresCompanyClient': 'false'},
    {'code': 'PERSONAL_GUEST', 'label': 'Personal Guest', 'requiresCompanyClient': 'false'},
    {'code': 'OTHER', 'label': 'Other', 'requiresCompanyClient': 'false'},
  ];
  List<Map<String, String>> _purposes = const [
    {'code': 'BUSINESS_MEETING', 'label': 'Business Meeting'},
    {'code': 'JOB_INTERVIEW', 'label': 'Job Interview'},
    {'code': 'VENDOR_MEET', 'label': 'Vendor Discussion'},
    {'code': 'MAINTENANCE_SERVICE', 'label': 'Maintenance / Service'},
    {'code': 'SITE_INSPECTION', 'label': 'Site Inspection / Audit'},
    {'code': 'DELIVERY_PICKUP', 'label': 'Delivery / Pickup'},
    {'code': 'OTHER', 'label': 'Other'},
  ];
  Map<String, dynamic>? _selectedHost;
  String _visitorType = 'CLIENT';
  String _purpose = 'BUSINESS_MEETING';
  Timer? _hostDebounce;

  VisitorRepository get _repo => context.read<VisitorRepository>();

  Map<String, String>? get _activeTypeMeta {
    final t = _visitorType.toUpperCase();
    for (final item in _visitorTypes) {
      if ((item['code'] ?? '').toString().toUpperCase() == t) return item;
    }
    return null;
  }

  bool get _isCpCustomerType {
    final t = _visitorType.toUpperCase();
    final mode = (_activeTypeMeta?['workflowMode'] ?? '').toUpperCase();
    return mode == 'CP_CUSTOMER' || t == 'CP_CUSTOMER';
  }

  bool get _isChannelPartner {
    final t = _visitorType.toUpperCase();
    final mode = (_activeTypeMeta?['workflowMode'] ?? '').toUpperCase();
    return mode == 'REGISTERED_CP' ||
        mode == 'VISITOR_CP' ||
        t == 'CHANNEL_PARTNER' ||
        t == 'VISITOR_CP' ||
        t == 'CP' ||
        t == 'DSA';
  }

  bool get _needsCompanyClient {
    final meta = _activeTypeMeta;
    if (meta != null && meta.containsKey('requiresCompanyClient')) {
      return meta['requiresCompanyClient'].toString().toLowerCase() == 'true';
    }
    final t = _visitorType.toUpperCase();
    return t == 'CHANNEL_PARTNER' || t == 'DSA' || t == 'CP' || t == 'VISITOR_CP';
  }

  bool get _hasBuildingId => _buildingId.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _buildingId = widget.buildingId.trim();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMeta());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _hasBuildingId && !_loadingMeta) {
      _loadMeta(silent: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hostDebounce?.cancel();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _companyCtrl.dispose();
    _clientCtrl.dispose();
    _clientPhoneCtrl.dispose();
    _codeCtrl.dispose();
    _hostSearchCtrl.dispose();
    super.dispose();
  }

  List<Map<String, String>> _parseLookupList(dynamic raw) {
    final out = <Map<String, String>>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          final code = item['code']?.toString().trim() ?? '';
          final label = item['label']?.toString().trim() ?? code;
          if (code.isNotEmpty) {
            out.add({
              'code': code,
              'label': label.isEmpty ? code : label,
              if (item.containsKey('requiresCompanyClient'))
                'requiresCompanyClient': item['requiresCompanyClient'].toString(),
              if (item.containsKey('workflowMode') && item['workflowMode'] != null)
                'workflowMode': item['workflowMode'].toString(),
            });
          }
        }
      }
    }
    return out;
  }

  Future<void> _loadMeta({bool silent = false}) async {
    if (!_hasBuildingId) {
      if (!silent) {
        setState(() {
          _loadingMeta = false;
          _error =
              'This entry link is invalid. Please scan the visitor poster for this building (building-specific QR).';
        });
      }
      return;
    }
    if (!silent) {
      setState(() {
        _loadingMeta = true;
        _error = null;
      });
    }
    try {
      final data = await _repo.getPublicEntryMeta(buildingId: _buildingId);
      if (!mounted) return;
      final types = _parseLookupList(data['visitorTypes']);
      final purposes = _parseLookupList(data['purposes']);
      final rawCps = data['channelPartners'];
      final cps = <ChannelPartnerOption>[
        if (rawCps is List)
          for (final item in rawCps)
            if (item is Map)
              ChannelPartnerOption.fromJson(Map<String, dynamic>.from(item)),
      ];
      setState(() {
        _buildingName = data['buildingName']?.toString();
        _channelPartners = cps;
        if (types.isNotEmpty) {
          _visitorTypes = types;
          if (!_visitorTypes.any((t) => t['code'] == _visitorType)) {
            _visitorType = _visitorTypes.first['code']!;
          }
        }
        if (purposes.isNotEmpty) {
          _purposes = purposes;
          if (!_purposes.any((p) => p['code'] == _purpose)) {
            _purpose = _purposes.first['code']!;
          }
        }
        if (!silent) {
          _hosts = const [];
          _loadingMeta = false;
        }
      });
    } catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _loadingMeta = false;
        _error = _friendlyError(
          e,
          fallback: 'Could not load visitor entry for this building. Check the poster QR or ask reception.',
        );
      });
    }
  }

  String _friendlyError(Object e, {required String fallback}) {
    final raw = e.toString().replaceFirst('Exception: ', '').trim();
    if (raw.isEmpty || raw == 'null') return fallback;
    return raw;
  }

  void _onHostQueryChanged(String v) {
    if (_selectedHost != null) {
      setState(() => _selectedHost = null);
    }
    _hostDebounce?.cancel();
    _hostDebounce = Timer(const Duration(milliseconds: 280), () {
      _searchHosts(v);
    });
  }

  Future<void> _searchHosts(String q) async {
    if (!_hasBuildingId) return;
    final trimmed = q.trim();
    if (trimmed.isEmpty) {
      if (!mounted) return;
      setState(() {
        _hosts = const [];
        _searchingHosts = false;
        _hostSearchError = null;
      });
      return;
    }
    setState(() {
      _searchingHosts = true;
      _hostSearchError = null;
    });
    try {
      final list = await _repo.searchPublicHosts(buildingId: _buildingId, q: trimmed, limit: 25);
      if (!mounted) return;
      setState(() {
        _hosts = list;
        _searchingHosts = false;
        if (list.isEmpty) {
          _hostSearchError = 'No employees matched “$trimmed”. Try another name or department.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hosts = const [];
        _searchingHosts = false;
        _hostSearchError = _friendlyError(e, fallback: 'Could not search employees. Check your connection and retry.');
      });
    }
  }

  Future<void> _submitWalkIn() async {
    FocusScope.of(context).unfocus();
    if (!_hasBuildingId) {
      setState(() => _error = 'Building-specific entry link required.');
      return;
    }
    final name = _nameCtrl.text.trim();
    final phoneDigits = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    final phone = phoneDigits.length >= 10 ? phoneDigits.substring(phoneDigits.length - 10) : phoneDigits;
    final purpose = _purpose.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter your full name.');
      return;
    }
    if (phone.length != 10) {
      setState(() => _error = 'Please enter a 10-digit mobile number.');
      return;
    }
    if (!RegExp(r'^[6-9]\d{9}$').hasMatch(phone)) {
      setState(() => _error = 'Enter a valid 10-digit Indian mobile number (starting with 6–9).');
      return;
    }
    if (_selectedHost == null) {
      setState(() => _error = 'Please search and select who you are here to meet.');
      return;
    }
    if (purpose.isEmpty) {
      setState(() => _error = 'Please select a purpose for your visit.');
      return;
    }
    if (_needsCompanyClient) {
      if (_companyCtrl.text.trim().isEmpty) {
        setState(() => _error = 'Company name is required for CP / DSA.');
        return;
      }
      if (_clientCtrl.text.trim().isEmpty) {
        setState(() => _error = 'Client name is required for CP / DSA.');
        return;
      }
    }
    final hostId = _selectedHost!['employeeId'];
    final hostEmployeeId = hostId is int ? hostId : int.tryParse('$hostId');
    if (hostEmployeeId == null) {
      setState(() => _error = 'Please select a host from the search results.');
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
        'hostEmployeeId': hostEmployeeId,
        'purpose': purpose,
        'visitorType': _visitorType,
        'buildingId': _buildingId,
        if (_needsCompanyClient) 'companyName': _companyCtrl.text.trim(),
        if (_needsCompanyClient) 'clientName': _clientCtrl.text.trim(),
        if (_needsCompanyClient && _clientPhoneCtrl.text.trim().isNotEmpty)
          'clientPhone': _clientPhoneCtrl.text.trim(),
        if (_isChannelPartner && _selectedChannelPartner != null)
          'hubPartnerId': _selectedChannelPartner!.id,
        if (_isCpCustomerType && _referredByCp != null) ...{
          'referredByCpId': _referredByCp!.id,
          'referredByCpName': _referredByCp!.displayName,
        },
      });
      final when = DateFormat(kVisitorFacingTimePattern).format(pass.checkInTime.toLocal());
      if (!mounted) return;
      setState(() {
        _success =
            'Welcome ${pass.visitorName}! Checked in at $when${_buildingName != null ? " · $_buildingName" : ""}.';
        _nameCtrl.clear();
        _phoneCtrl.clear();
        _purpose = _purposes.any((p) => p['code'] == 'BUSINESS_MEETING')
            ? 'BUSINESS_MEETING'
            : (_purposes.isNotEmpty ? _purposes.first['code']! : '');
        _companyCtrl.clear();
        _clientCtrl.clear();
        _clientPhoneCtrl.clear();
        _selectedChannelPartner = null;
        _referredByCp = null;
        _hostSearchCtrl.clear();
        _selectedHost = null;
        _hosts = const [];
        _hostSearchError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _friendlyError(e, fallback: 'Check-in failed. Please try again or ask reception.'));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _redeemCode() async {
    FocusScope.of(context).unfocus();
    if (!_hasBuildingId) {
      setState(() => _error = 'Building-specific entry link required.');
      return;
    }
    final code = _codeCtrl.text.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{6}$').hasMatch(code)) {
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
            'Welcome ${result.visitor.visitorName}! You are checked in${_buildingName != null ? " at $_buildingName" : ""}.';
        _codeCtrl.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _friendlyError(e, fallback: 'Could not redeem that code. Ask reception for help.'));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final p = _PublicEntryPalette.of(brightness);
    final width = MediaQuery.sizeOf(context).width;
    final pad = width < 420 ? 16.0 : 24.0;

    return Theme(
      data: ThemeData(
        useMaterial3: true,
        brightness: brightness,
        colorScheme: ColorScheme.fromSeed(
          seedColor: p.accent,
          brightness: brightness,
          surface: p.card,
          onSurface: p.text,
        ),
        scaffoldBackgroundColor: p.bg,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: p.fieldFill,
          hintStyle: TextStyle(color: p.hint),
          labelStyle: TextStyle(color: p.muted),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
        segmentedButtonTheme: SegmentedButtonThemeData(
          style: ButtonStyle(
            foregroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) return p.onAccent;
              return p.text;
            }),
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) return p.accent;
              return p.card;
            }),
          ),
        ),
      ),
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: _loadingMeta
              ? Center(child: CircularProgressIndicator(color: p.accent))
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(pad, 20, pad, 32),
                      children: [
                        Text(
                          _buildingName != null && _buildingName!.isNotEmpty
                              ? _buildingName!
                              : 'NB Visitor Entry',
                          style: GoogleFonts.inter(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            color: p.text,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _buildingName != null && _buildingName!.isNotEmpty
                              ? 'Visitor self check-in · this building only'
                              : (_hasBuildingId
                                  ? 'Visitor self check-in · this building only'
                                  : 'Scan the building-specific poster QR (no global entry link)'),
                          style: GoogleFonts.inter(fontSize: 15, color: p.muted),
                        ),
                        const SizedBox(height: 18),
                        if (_error != null) _banner(p, _error!, isError: true),
                        if (_success != null) _banner(p, _success!, isError: false),
                        if (_hasBuildingId) ...[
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
                          if (_codeMode) ..._codeForm(p) else ..._walkInForm(p),
                        ],
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  List<Widget> _walkInForm(_PublicEntryPalette p) {
    return [
      Text('Name *', style: _labelStyle(p)),
      const SizedBox(height: 6),
      TextField(
        controller: _nameCtrl,
        textCapitalization: TextCapitalization.words,
        style: TextStyle(color: p.text),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: _decoration(p, 'Your full name'),
      ),
      const SizedBox(height: 12),
      Text('Mobile number *', style: _labelStyle(p)),
      const SizedBox(height: 6),
      TextField(
        controller: _phoneCtrl,
        keyboardType: TextInputType.phone,
        style: TextStyle(color: p.text),
        inputFormatters: [_IndianMobileInputFormatter()],
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: _decoration(p, '10-digit mobile (starts with 6–9)'),
      ),
      const SizedBox(height: 12),
      Text('Visitor type *', style: _labelStyle(p)),
      const SizedBox(height: 6),
      NbDropdownButtonFormField<String>(
        // ignore: deprecated_member_use — controlled field; value tracks visitor type
        value: _visitorTypes.any((t) => t['code'] == _visitorType) ? _visitorType : null,
        items: [
          for (final t in _visitorTypes)
            DropdownMenuItem(
              value: t['code'],
              child: Text(t['label'] ?? t['code']!, style: TextStyle(color: p.text)),
            ),
        ],
        onChanged: (v) => setState(() {
          _visitorType = v ?? _visitorTypes.first['code']!;
          if (!_isChannelPartner) _selectedChannelPartner = null;
          if (!_isCpCustomerType) _referredByCp = null;
          _error = null;
        }),
        decoration: _decoration(p, 'Visitor type'),
        dropdownColor: p.card,
      ),
      if (_isCpCustomerType && _channelPartners.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('Referring Channel Partner', style: _labelStyle(p)),
        const SizedBox(height: 6),
        NbSearchableDropdown<ChannelPartnerOption>(
          key: ValueKey('pub-ref-cp-${_referredByCp?.id ?? "none"}'),
          items: _channelPartners,
          value: _referredByCp,
          hint: 'Select which Channel Partner referred you…',
          prefixIcon: Icons.handshake_outlined,
          dropdownColor: p.card,
          itemLabel: (cp) => cp.displayName,
          itemSubtitle: (cp) => cp.contactPersonName ?? '',
          onChanged: (val) => setState(() {
            _referredByCp = val;
            _error = null;
          }),
          decoration: _decoration(p, 'Select referring Channel Partner'),
        ),
      ],
      if (_isChannelPartner && _channelPartners.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('Channel Partner (if registered)', style: _labelStyle(p)),
        const SizedBox(height: 6),
        NbSearchableDropdown<ChannelPartnerOption>(
          key: ValueKey('pub-cp-${_selectedChannelPartner?.id ?? "none"}'),
          items: _channelPartners,
          value: _selectedChannelPartner,
          hint: 'Search existing Channel Partner (optional)…',
          prefixIcon: Icons.handshake_outlined,
          dropdownColor: p.card,
          itemLabel: (cp) => cp.displayName,
          itemSubtitle: (cp) => cp.contactPersonName ?? '',
          onChanged: (val) => setState(() {
            _selectedChannelPartner = val;
            if (val != null) {
              if (_companyCtrl.text.trim().isEmpty && (val.companyOrFirmName ?? '').trim().isNotEmpty) {
                _companyCtrl.text = val.companyOrFirmName!.trim();
              }
              if (_nameCtrl.text.trim().isEmpty && (val.contactPersonName ?? '').trim().isNotEmpty) {
                _nameCtrl.text = val.contactPersonName!.trim();
              }
            }
            _error = null;
          }),
          decoration: _decoration(p, 'Search existing Channel Partner'),
        ),
      ],
      if (_needsCompanyClient) ...[
        const SizedBox(height: 12),
        Text('Company name *', style: _labelStyle(p)),
        const SizedBox(height: 6),
        TextField(
          controller: _companyCtrl,
          style: TextStyle(color: p.text),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          decoration: _decoration(p, 'Company / firm'),
        ),
        const SizedBox(height: 12),
        Text('Client name *', style: _labelStyle(p)),
        const SizedBox(height: 6),
        TextField(
          controller: _clientCtrl,
          style: TextStyle(color: p.text),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          decoration: _decoration(p, 'Client name'),
        ),
        const SizedBox(height: 12),
        Text('Client phone (optional)', style: _labelStyle(p)),
        const SizedBox(height: 6),
        TextField(
          controller: _clientPhoneCtrl,
          keyboardType: TextInputType.phone,
          style: TextStyle(color: p.text),
          inputFormatters: [_IndianMobileInputFormatter()],
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          decoration: _decoration(p, 'Optional 10-digit client mobile'),
        ),
      ],
      const SizedBox(height: 12),
      Text('To meet *', style: _labelStyle(p)),
      const SizedBox(height: 6),
      TextField(
        controller: _hostSearchCtrl,
        style: TextStyle(color: p.text),
        decoration: _decoration(p, 'Search by name or department').copyWith(
          suffixIcon: _searchingHosts
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
                  ),
                )
              : IconButton(
                  icon: Icon(Icons.search, color: p.muted),
                  onPressed: () {
                    final q = _hostSearchCtrl.text;
                    if (q.trim().isEmpty) {
                      setState(() {
                        _hosts = const [];
                        _hostSearchError = 'Type a name or department to search.';
                      });
                      return;
                    }
                    _searchHosts(q);
                  },
                ),
        ),
        onChanged: _onHostQueryChanged,
        onSubmitted: (v) {
          if (v.trim().isEmpty) {
            setState(() {
              _hosts = const [];
              _hostSearchError = 'Type a name or department to search.';
            });
            return;
          }
          _searchHosts(v);
        },
      ),
      if (_hostSearchError != null) ...[
        const SizedBox(height: 6),
        Text(_hostSearchError!, style: GoogleFonts.inter(fontSize: 13, color: p.errorFg)),
      ] else if (_selectedHost == null && _hostSearchCtrl.text.trim().isEmpty && !_searchingHosts) ...[
        const SizedBox(height: 6),
        Text(
          'Type a name or department to search for your host.',
          style: GoogleFonts.inter(fontSize: 12.5, color: p.muted),
        ),
      ],
      const SizedBox(height: 8),
      if (_selectedHost != null) ...[
        Align(
          alignment: Alignment.centerLeft,
          child: Chip(
            backgroundColor: p.chipBg,
            label: Text(
              () {
                final name = _selectedHost!['fullName']?.toString() ?? 'Host';
                final dept = _selectedHost!['department']?.toString().trim() ?? '';
                return dept.isEmpty ? name : '$name · $dept';
              }(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.text),
            ),
            deleteIconColor: p.muted,
            onDeleted: () => setState(() => _selectedHost = null),
          ),
        ),
        const SizedBox(height: 6),
      ],
      if (_hostSearchCtrl.text.trim().isNotEmpty && _hosts.isNotEmpty)
        ..._hosts.take(8).map((h) {
          final dept = h['department']?.toString().trim();
          final isSelected = _selectedHost != null &&
              '${_selectedHost!['employeeId']}' == '${h['employeeId']}';
          return Material(
            color: isSelected ? p.chipBg : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: CheckboxListTile(
              dense: true,
              value: isSelected,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: p.accent,
              checkColor: Colors.white,
              side: BorderSide(color: p.muted),
              title: Text(
                h['fullName']?.toString() ?? '',
                style: TextStyle(color: p.text, fontWeight: FontWeight.w600),
              ),
              subtitle: dept == null || dept.isEmpty
                  ? null
                  : Text(dept, style: TextStyle(color: p.muted, fontSize: 12)),
              onChanged: (checked) => setState(() {
                if (checked == true) {
                  _selectedHost = h;
                  _hostSearchError = null;
                  _error = null;
                } else if (isSelected) {
                  _selectedHost = null;
                }
              }),
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          );
        }),
      const SizedBox(height: 12),
      Text('Purpose *', style: _labelStyle(p)),
      const SizedBox(height: 6),
      NbDropdownButtonFormField<String>(
        // ignore: deprecated_member_use — controlled field; value tracks purpose
        value: _purposes.any((item) => item['code'] == _purpose) ? _purpose : null,
        items: [
          for (final item in _purposes)
            DropdownMenuItem(
              value: item['code'],
              child: Text(item['label'] ?? item['code']!, style: TextStyle(color: p.text)),
            ),
        ],
        onChanged: (v) => setState(() {
          _purpose = v ?? _purposes.first['code']!;
          _error = null;
        }),
        decoration: _decoration(p, 'Select purpose'),
        dropdownColor: p.card,
      ),
      const SizedBox(height: 20),
      SizedBox(
        height: 48,
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: p.accent,
            foregroundColor: p.onAccent,
            disabledBackgroundColor: p.accent.withValues(alpha: 0.4),
          ),
          onPressed: _submitting ? null : _submitWalkIn,
          child: _submitting
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2, color: p.onAccent),
                )
              : const Text('Check in'),
        ),
      ),
    ];
  }

  List<Widget> _codeForm(_PublicEntryPalette p) {
    return [
      Text(
        'Enter the 6-character code from WhatsApp for a visit scheduled at ${_buildingName ?? "this building"}. Valid any time on your visit day (Asia/Kolkata), single use.',
        style: GoogleFonts.inter(fontSize: 14, color: p.muted),
      ),
      const SizedBox(height: 14),
      Text('Entry code *', style: _labelStyle(p)),
      const SizedBox(height: 6),
      TextField(
        controller: _codeCtrl,
        style: TextStyle(color: p.text, letterSpacing: 2, fontWeight: FontWeight.w600),
        textCapitalization: TextCapitalization.characters,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
          LengthLimitingTextInputFormatter(6),
        ],
        decoration: _decoration(p, 'e.g. AB12CD'),
        onSubmitted: (_) {
          if (!_submitting) _redeemCode();
        },
      ),
      const SizedBox(height: 20),
      SizedBox(
        height: 48,
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: p.accent,
            foregroundColor: p.onAccent,
            disabledBackgroundColor: p.accent.withValues(alpha: 0.4),
          ),
          onPressed: _submitting ? null : _redeemCode,
          child: _submitting
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2, color: p.onAccent),
                )
              : const Text('Check in with code'),
        ),
      ),
    ];
  }

  Widget _banner(_PublicEntryPalette p, String text, {required bool isError}) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isError ? p.errorBg : p.okBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isError ? p.errorFg.withValues(alpha: 0.35) : p.okFg.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        style: GoogleFonts.inter(
          color: isError ? p.errorFg : p.okFg,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  TextStyle _labelStyle(_PublicEntryPalette p) => GoogleFonts.inter(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: p.text,
      );

  InputDecoration _decoration(_PublicEntryPalette p, String hint) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: p.hint),
        filled: true,
        fillColor: p.fieldFill,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.accent, width: 1.5)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      );
}

/// Strips non-digits and keeps the trailing 10 digits when pasting `+91...` or `0...`.
class _IndianMobileInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final clipped = digits.length > 10 ? digits.substring(digits.length - 10) : digits;
    return TextEditingValue(
      text: clipped,
      selection: TextSelection.collapsed(offset: clipped.length),
    );
  }
}
