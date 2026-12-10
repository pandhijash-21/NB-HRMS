import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:nb_crm_flutter/features/visitors/data/visitor_repository.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';

/// Public PIN-gated scanner page for `/visitor-scanner/:token` (Flutter web).
class PublicVisitorScannerScreen extends StatefulWidget {
  const PublicVisitorScannerScreen({super.key, required this.token});

  final String token;

  @override
  State<PublicVisitorScannerScreen> createState() => _PublicVisitorScannerScreenState();
}

class _PublicVisitorScannerScreenState extends State<PublicVisitorScannerScreen> {
  final _pinCtrl = TextEditingController();
  String? _sessionToken;
  String? _label;
  String? _error;
  bool _loading = true;
  bool _unlocking = false;
  VisitorScanResult? _lastResult;
  Timer? _idleTimer;
  bool _scanningBusy = false;

  static const _gold = Color(0xFFC5A059);
  static const _bg = Color(0xFF121212);
  static const _card = Color(0xFF1E1B18);

  @override
  void initState() {
    super.initState();
    _loadMeta();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMeta() async {
    try {
      final repo = context.read<VisitorRepository>();
      final meta = await repo.getPublicScannerMeta(widget.token);
      if (!mounted) return;
      setState(() {
        _label = meta['label']?.toString() ?? meta['buildingName']?.toString();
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

  Future<void> _unlock() async {
    final pin = _pinCtrl.text.trim();
    if (pin.length < 4) {
      setState(() => _error = 'Enter the 4–8 digit PIN');
      return;
    }
    setState(() {
      _unlocking = true;
      _error = null;
    });
    try {
      final repo = context.read<VisitorRepository>();
      final session = await repo.unlockPublicScanner(widget.token, pin);
      if (!mounted) return;
      setState(() {
        _sessionToken = session['sessionToken']?.toString() ?? session['token']?.toString();
        _unlocking = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _unlocking = false;
      });
    }
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_scanningBusy || _sessionToken == null) return;
    final raw = capture.barcodes
        .map((b) => b.rawValue)
        .whereType<String>()
        .map((s) => s.trim())
        .firstWhere((s) => s.isNotEmpty, orElse: () => '');
    if (raw.isEmpty) return;

    var code = raw;
    final passMatch = RegExp(r'/visitor-pass/([a-f0-9]{32})', caseSensitive: false).firstMatch(raw);
    if (passMatch != null) code = passMatch.group(1)!;

    setState(() => _scanningBusy = true);
    try {
      final repo = context.read<VisitorRepository>();
      final result = await repo.publicSessionScan(sessionToken: _sessionToken!, code: code);
      if (!mounted) return;
      setState(() => _lastResult = result);
      _idleTimer?.cancel();
      _idleTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _lastResult = null);
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: Colors.red.shade800),
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      if (mounted) setState(() => _scanningBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: _loading
                  ? const CircularProgressIndicator(color: _gold)
                  : _sessionToken == null
                      ? _buildUnlockCard()
                      : _buildScanner(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUnlockCard() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _gold.withValues(alpha: 0.4)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.qr_code_scanner_rounded, color: _gold, size: 40),
          const SizedBox(height: 12),
          Text(
            'Visitor Scanner',
            style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20),
          ),
          if (_label != null && _label!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(_label!, style: GoogleFonts.inter(color: Colors.white70)),
          ],
          const SizedBox(height: 18),
          TextField(
            controller: _pinCtrl,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 8,
            style: const TextStyle(color: Colors.white, letterSpacing: 4),
            decoration: InputDecoration(
              labelText: 'PIN',
              labelStyle: const TextStyle(color: _gold),
              counterText: '',
              filled: true,
              fillColor: Colors.black26,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onSubmitted: (_) => _unlock(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: Colors.red.shade300, fontSize: 12)),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: _gold, foregroundColor: Colors.black),
              onPressed: _unlocking ? null : _unlock,
              child: _unlocking
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Unlock Scanner', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScanner() {
    final result = _lastResult;
    return Column(
      children: [
        Text(
          'Scan visitor QR / entry code',
          style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: result != null ? _resultCard(result) : MobileScanner(onDetect: _onDetect),
          ),
        ),
      ],
    );
  }

  Widget _resultCard(VisitorScanResult result) {
    final v = result.visitor;
    return Container(
      width: double.infinity,
      color: _card,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            result.isCheckedOut ? 'CHECKED OUT' : result.isCheckedIn ? 'CHECKED IN' : result.action,
            style: GoogleFonts.spaceMono(
              color: result.isCheckedOut ? Colors.amber : Colors.greenAccent,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          const SizedBox(height: 12),
          Text(v.visitorName, style: GoogleFonts.inter(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
          Text(v.companyName ?? '—', style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 12),
          _row('Type', v.visitorType),
          _row('Host', v.hostEmployeeName ?? '—'),
          _row('Building', v.buildingName ?? '—'),
          _row('Members', '${v.membersCount}'),
          if (v.entryCode != null) _row('Entry code', v.entryCode!),
          if (v.passNumber != null) _row('Pass', v.passNumber!),
          const Spacer(),
          Text('Returning to scanner…', style: TextStyle(color: Colors.white38, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _row(String k, String v) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(width: 100, child: Text(k, style: const TextStyle(color: Colors.white54))),
          Expanded(child: Text(v, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}
