import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:nb_crm_flutter/features/visitors/data/visitor_repository.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';

/// Public PIN-gated scanner page for `/visitor-scanner/:token` (Flutter web + mobile).
class PublicVisitorScannerScreen extends StatefulWidget {
  const PublicVisitorScannerScreen({super.key, required this.token});

  final String token;

  @override
  State<PublicVisitorScannerScreen> createState() => _PublicVisitorScannerScreenState();
}

class _PublicVisitorScannerScreenState extends State<PublicVisitorScannerScreen> {
  final _pinCtrl = TextEditingController();
  final _manualCtrl = TextEditingController();
  late final MobileScannerController _scannerController;

  String? _sessionToken;
  String? _label;
  String? _error;
  bool _loading = true;
  bool _unlocking = false;
  VisitorScanResult? _lastResult;
  Timer? _idleTimer;
  bool _scanningBusy = false;
  bool _preferManualEntry = false;

  static const _gold = Color(0xFFC5A059);
  static const _bg = Color(0xFF121212);
  static const _card = Color(0xFF1E1B18);

  @override
  void initState() {
    super.initState();
    // Rear camera by default — required for desk / phone scanning of visitor passes.
    _scannerController = MobileScannerController(
      facing: CameraFacing.back,
      detectionSpeed: DetectionSpeed.normal,
    );
    _loadMeta();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _pinCtrl.dispose();
    _manualCtrl.dispose();
    _scannerController.dispose();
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

  String _extractCode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final passMatch = RegExp(r'/visitor-pass/([a-f0-9]{32})', caseSensitive: false).firstMatch(trimmed);
    if (passMatch != null) return passMatch.group(1)!;
    return trimmed;
  }

  Future<void> _processCode(String raw) async {
    if (_scanningBusy || _sessionToken == null) return;
    final code = _extractCode(raw);
    if (code.isEmpty) return;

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

  Future<void> _onDetect(BarcodeCapture capture) async {
    final raw = capture.barcodes
        .map((b) => b.rawValue)
        .whereType<String>()
        .map((s) => s.trim())
        .firstWhere((s) => s.isNotEmpty, orElse: () => '');
    if (raw.isNotEmpty) await _processCode(raw);
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 480;
    final pad = narrow ? 14.0 : 20.0;

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: EdgeInsets.all(pad),
              child: _loading
                  ? const CircularProgressIndicator(color: _gold)
                  : _sessionToken == null
                      ? _buildUnlockCard(narrow: narrow)
                      : _buildScanner(narrow: narrow),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUnlockCard({required bool narrow}) {
    return Container(
      padding: EdgeInsets.all(narrow ? 18 : 24),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _gold.withValues(alpha: 0.4)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.qr_code_scanner_rounded, color: _gold, size: narrow ? 36 : 40),
          const SizedBox(height: 12),
          Text(
            'Visitor Scanner',
            style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20),
          ),
          if (_label != null && _label!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(_label!, style: GoogleFonts.inter(color: Colors.white70), textAlign: TextAlign.center),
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
            Text(_error!, style: TextStyle(color: Colors.red.shade300, fontSize: 12), textAlign: TextAlign.center),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: _gold, foregroundColor: Colors.black),
              onPressed: _unlocking ? null : _unlock,
              child: _unlocking
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Unlock Scanner', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
          if (kIsWeb) ...[
            const SizedBox(height: 10),
            const Text(
              'Camera access needs HTTPS. Allow the camera permission when prompted.',
              style: TextStyle(color: Colors.white38, fontSize: 11),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildScanner({required bool narrow}) {
    final result = _lastResult;
    return Column(
      children: [
        Text(
          'Scan visitor QR / entry code',
          style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold, fontSize: narrow ? 15 : 16),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: result != null
                ? _resultCard(result)
                : _preferManualEntry
                    ? _manualOnlyPane()
                    : MobileScanner(
                        controller: _scannerController,
                        onDetect: _onDetect,
                        errorBuilder: (context, error) => _cameraErrorPane(error),
                      ),
          ),
        ),
        const SizedBox(height: 12),
        _manualEntryRow(),
      ],
    );
  }

  Widget _cameraErrorPane(MobileScannerException error) {
    final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    return Container(
      width: double.infinity,
      color: _card,
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            denied ? Icons.videocam_off_rounded : Icons.error_outline_rounded,
            color: Colors.amber,
            size: 40,
          ),
          const SizedBox(height: 12),
          Text(
            denied ? 'Camera permission denied' : 'Camera unavailable',
            style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            denied
                ? 'Allow camera access in the browser/app settings, or enter the entry code manually below.'
                : (error.errorDetails?.message ?? error.toString()),
            style: const TextStyle(color: Colors.white70, fontSize: 13),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: _gold, side: const BorderSide(color: _gold)),
              onPressed: () => setState(() => _preferManualEntry = true),
              child: const Text('Use manual entry'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _manualOnlyPane() {
    return Container(
      width: double.infinity,
      color: _card,
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.keyboard_alt_outlined, color: _gold, size: 36),
          const SizedBox(height: 12),
          Text(
            'Manual entry mode',
            style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          const Text(
            'Type or paste the visitor entry code or pass token below.',
            style: TextStyle(color: Colors.white70, fontSize: 13),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => setState(() => _preferManualEntry = false),
            child: const Text('Try camera again', style: TextStyle(color: _gold)),
          ),
        ],
      ),
    );
  }

  Widget _manualEntryRow() {
    return Row(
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
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            ),
            onSubmitted: _processCode,
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 48,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _gold,
              foregroundColor: Colors.black,
              minimumSize: const Size(72, 48),
            ),
            onPressed: _scanningBusy ? null : () => _processCode(_manualCtrl.text),
            child: const Text('Scan', style: TextStyle(fontWeight: FontWeight.bold)),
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
          const Text('Returning to scanner…', style: TextStyle(color: Colors.white38, fontSize: 12)),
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
