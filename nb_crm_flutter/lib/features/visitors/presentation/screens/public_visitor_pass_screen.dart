import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:nb_crm_flutter/features/visitors/data/visitor_repository.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';

/// Public visitor pass page for `/visitor-pass/:qrToken`.
class PublicVisitorPassScreen extends StatefulWidget {
  const PublicVisitorPassScreen({super.key, required this.qrToken});

  final String qrToken;

  @override
  State<PublicVisitorPassScreen> createState() => _PublicVisitorPassScreenState();
}

class _PublicVisitorPassScreenState extends State<PublicVisitorPassScreen> {
  Map<String, dynamic>? _pass;
  String? _error;
  bool _loading = true;

  static const _gold = Color(0xFFC5A059);
  static const _bg = Color(0xFF121212);
  static const _card = Color(0xFF1E1B18);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final repo = context.read<VisitorRepository>();
      final pass = await repo.getPublicPass(widget.qrToken);
      if (!mounted) return;
      setState(() {
        _pass = pass;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  String _fmt(dynamic v) {
    if (v == null) return '—';
    final dt = DateTime.tryParse(v.toString());
    // Visitor-facing public pass — never include seconds.
    if (dt != null) return DateFormat('dd MMM yyyy, $kVisitorFacingTimePattern').format(dt.toLocal());
    return v.toString();
  }

  @override
  Widget build(BuildContext context) {
    final origin = Uri.base.origin;
    final qrPayload = '$origin/visitor-pass/${widget.qrToken}';

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: _loading
                  ? const CircularProgressIndicator(color: _gold)
                  : _error != null
                      ? Text(_error!, style: const TextStyle(color: Colors.redAccent))
                      : Container(
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            color: _card,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: _gold.withValues(alpha: 0.45)),
                          ),
                          child: SingleChildScrollView(
                            child: Column(
                              children: [
                                Text('NB VISITOR PASS', style: GoogleFonts.spaceMono(color: _gold, fontWeight: FontWeight.bold)),
                                const SizedBox(height: 14),
                                Container(
                                  width: 160,
                                  height: 160,
                                  color: Colors.white,
                                  padding: const EdgeInsets.all(8),
                                  child: QrImageView(data: qrPayload, backgroundColor: Colors.white),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  (_pass?['visitorName'] ?? 'Visitor').toString(),
                                  style: GoogleFonts.inter(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                                  textAlign: TextAlign.center,
                                ),
                                Text(
                                  (_pass?['companyName'] ?? '—').toString(),
                                  style: const TextStyle(color: Colors.white70),
                                ),
                                const SizedBox(height: 12),
                                _row('Status', (_pass?['status'] ?? '—').toString()),
                                _row('Type', (_pass?['visitorType'] ?? '—').toString()),
                                _row('Host', (_pass?['hostName'] ?? '—').toString()),
                                _row('Building', (_pass?['buildingName'] ?? '—').toString()),
                                _row('Members', '${_pass?['membersCount'] ?? 1}'),
                                if ((_pass?['memberNames'] ?? '').toString().isNotEmpty)
                                  _row('Names', _pass!['memberNames'].toString()),
                                _row('Entry code', (_pass?['entryCode'] ?? '—').toString()),
                                _row('Pass #', (_pass?['passNumber'] ?? '—').toString()),
                                _row('Check-in', _fmt(_pass?['checkInTime'])),
                                _row('Check-out', _fmt(_pass?['checkOutTime'])),
                              ],
                            ),
                          ),
                        ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(String k, String v) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(width: 100, child: Text(k, style: const TextStyle(color: Colors.white54, fontSize: 12))),
          Expanded(child: Text(v, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13))),
        ],
      ),
    );
  }
}
