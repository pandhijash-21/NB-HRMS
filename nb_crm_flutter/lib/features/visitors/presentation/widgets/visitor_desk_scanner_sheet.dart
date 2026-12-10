import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:nb_crm_flutter/features/visitors/data/visitor_repository.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';

/// In-app authenticated desk scanner (POST /visitors/scan).
class VisitorDeskScannerSheet extends StatefulWidget {
  const VisitorDeskScannerSheet({
    super.key,
    required this.visitorRepo,
    this.buildingId,
    required this.onScanned,
  });

  final VisitorRepository visitorRepo;
  final String? buildingId;
  final ValueChanged<VisitorScanResult> onScanned;

  static Future<void> show(
    BuildContext context, {
    required VisitorRepository visitorRepo,
    String? buildingId,
    required ValueChanged<VisitorScanResult> onScanned,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => VisitorDeskScannerSheet(
        visitorRepo: visitorRepo,
        buildingId: buildingId,
        onScanned: onScanned,
      ),
    );
  }

  @override
  State<VisitorDeskScannerSheet> createState() => _VisitorDeskScannerSheetState();
}

class _VisitorDeskScannerSheetState extends State<VisitorDeskScannerSheet> {
  VisitorScanResult? _result;
  String? _error;
  bool _busy = false;
  Timer? _idleTimer;
  final _manualCtrl = TextEditingController();

  @override
  void dispose() {
    _idleTimer?.cancel();
    _manualCtrl.dispose();
    super.dispose();
  }

  String _extractCode(String raw) {
    final trimmed = raw.trim();
    final passMatch = RegExp(r'/visitor-pass/([a-f0-9]{32})', caseSensitive: false).firstMatch(trimmed);
    if (passMatch != null) return passMatch.group(1)!;
    final tokenMatch = RegExp(r'([a-f0-9]{32})', caseSensitive: false).firstMatch(trimmed);
    if (tokenMatch != null && trimmed.length <= 80) return tokenMatch.group(1)!;
    return trimmed;
  }

  Future<void> _processCode(String raw) async {
    if (_busy) return;
    final code = _extractCode(raw);
    if (code.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.visitorRepo.scan(
        code: code,
        buildingId: widget.buildingId,
      );
      if (!mounted) return;
      widget.onScanned(result);
      setState(() => _result = result);
      _idleTimer?.cancel();
      _idleTimer = Timer(Duration(milliseconds: result.isCheckedOut ? 2800 : 2200), () {
        if (!mounted) return;
        setState(() => _result = null);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onDetect(BarcodeCapture capture) {
    final raw = capture.barcodes
        .map((b) => b.rawValue)
        .whereType<String>()
        .map((s) => s.trim())
        .firstWhere((s) => s.isNotEmpty, orElse: () => '');
    if (raw.isNotEmpty) _processCode(raw);
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height * 0.88;
    return Container(
      height: h,
      decoration: const BoxDecoration(
        color: Color(0xFF161412),
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
            child: Row(
              children: [
                const Icon(Icons.qr_code_scanner_rounded, color: Color(0xFFC5A059)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Scan Visitor Pass',
                    style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: Colors.white54),
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(_error!, style: TextStyle(color: Colors.red.shade300, fontSize: 12)),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: _result != null ? _buildResult(_result!) : MobileScanner(onDetect: _onDetect),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _manualCtrl,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Or enter entry code / token',
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: Colors.white10,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      isDense: true,
                    ),
                    onSubmitted: _processCode,
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFC5A059),
                    foregroundColor: Colors.black,
                  ),
                  onPressed: _busy ? null : () => _processCode(_manualCtrl.text),
                  child: const Text('Scan'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResult(VisitorScanResult result) {
    final v = result.visitor;
    return Container(
      width: double.infinity,
      color: const Color(0xFF1E1B18),
      padding: const EdgeInsets.all(18),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              result.isCheckedOut ? 'CHECKED OUT' : result.isCheckedIn ? 'CHECKED IN' : result.action,
              style: GoogleFonts.spaceMono(
                color: result.isCheckedOut ? const Color(0xFFF59E0B) : const Color(0xFF22C55E),
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 10),
            Text(v.visitorName, style: GoogleFonts.inter(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
            Text(v.companyName ?? 'Independent', style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 12),
            _info('Type', v.visitorType),
            _info('Host', v.hostEmployeeName ?? '—'),
            _info('Building', v.buildingName ?? '—'),
            _info('Members', '${v.membersCount}${v.memberNames != null && v.memberNames!.isNotEmpty ? ' • ${v.memberNames}' : ''}'),
            if (v.entryCode != null) _info('Entry code', v.entryCode!),
            if (v.passNumber != null) _info('Pass', v.passNumber!),
            const SizedBox(height: 10),
            const Text('Returning to idle scanner…', style: TextStyle(color: Colors.white38, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _info(String k, String v) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 90, child: Text(k, style: const TextStyle(color: Colors.white54, fontSize: 12))),
          Expanded(child: Text(v, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13))),
        ],
      ),
    );
  }
}
