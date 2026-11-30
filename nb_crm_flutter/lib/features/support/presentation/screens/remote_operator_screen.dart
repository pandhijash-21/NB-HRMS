import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../support_providers.dart';

/// Clean AnyDesk Remote Support screen for IT Specialists & Employees.
/// Replaces the browser-streaming WebRTC canvas with native AnyDesk connection controls
/// and direct AnyDesk executable downloads.
class RemoteOperatorScreen extends ConsumerStatefulWidget {
  const RemoteOperatorScreen({
    super.key,
    required this.ticketId,
    required this.sessionId,
    required this.roomName,
    this.token,
    this.livekitUrl,
  });

  final String ticketId;
  final String sessionId;
  final String roomName;
  final String? token;
  final String? livekitUrl;

  @override
  ConsumerState<RemoteOperatorScreen> createState() =>
      _RemoteOperatorScreenState();
}

class _RemoteOperatorScreenState extends ConsumerState<RemoteOperatorScreen> {
  final _deskIdCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _ending = false;

  @override
  void dispose() {
    _deskIdCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _downloadAnyDesk() async {
    final uri = Uri.parse('https://download.anydesk.com/AnyDesk.exe');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _launchAnyDesk(String anydeskId) async {
    final cleanId = anydeskId.replaceAll(RegExp(r'\s+'), '');
    Clipboard.setData(ClipboardData(text: cleanId));

    final uri = Uri.parse('anydesk:$cleanId');
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('AnyDesk Address ($cleanId) copied to clipboard! Please open AnyDesk to connect.'),
              duration: const Duration(seconds: 4),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Launching AnyDesk for $cleanId... Address copied to clipboard.'),
              backgroundColor: const Color(0xFF10B981),
              duration: const Duration(seconds: 3),
            ),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('AnyDesk Address ($cleanId) copied! Open AnyDesk and paste to connect.'),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  }

  Future<void> _endSession() async {
    setState(() => _ending = true);
    try {
      await ref
          .read(supportRepositoryProvider)
          .endRemoteSession(widget.sessionId);
      if (mounted) {
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to end session: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _ending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ticketAsync = ref.watch(supportTicketDetailProvider(widget.ticketId));

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: Text('AnyDesk Remote Support #${widget.ticketId}'),
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Download AnyDesk (.exe)',
            icon: const Icon(Icons.download_rounded),
            onPressed: _downloadAnyDesk,
          ),
          IconButton(
            tooltip: 'Refresh Ticket',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(supportTicketDetailProvider(widget.ticketId)),
          ),
        ],
      ),
      body: ticketAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: Color(0xFFE53935)),
        ),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 48, color: Colors.red),
                const SizedBox(height: 12),
                Text('Error loading ticket: $err'),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref.invalidate(supportTicketDetailProvider(widget.ticketId)),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (ticket) {
          final session = ticket.activeRemoteSession;
          final anydeskId = session?.remoteDeskId;
          final hasDeskId = anydeskId != null && anydeskId.isNotEmpty;

          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(
                      color: isDark ? Colors.white12 : const Color(0xFFE2E8F0),
                    ),
                  ),
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Header icon & title
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE53935).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.desktop_windows_rounded,
                                color: Color(0xFFE53935),
                                size: 32,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'AnyDesk Remote Control',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 20,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Direct standalone remote desktop for ticket #${ticket.ticketNo}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: isDark ? Colors.white60 : const Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (hasDeskId)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF10B981).withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFF10B981)),
                                ),
                                child: const Text(
                                  'READY',
                                  style: TextStyle(
                                    color: Color(0xFF10B981),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        const Divider(height: 1),
                        const SizedBox(height: 20),

                        // AnyDesk Address Display or Waiting notice
                        if (hasDeskId) ...[
                          Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFFFF1F2),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFFE53935).withValues(alpha: 0.3),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Client AnyDesk Address:',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    SelectableText(
                                      anydeskId,
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 24,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 2.0,
                                        color: Color(0xFFE53935),
                                      ),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      tooltip: 'Copy AnyDesk Address',
                                      icon: const Icon(Icons.copy_rounded, size: 20),
                                      onPressed: () {
                                        Clipboard.setData(ClipboardData(text: anydeskId));
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(
                                            content: Text('AnyDesk Address copied to clipboard!'),
                                            duration: Duration(seconds: 2),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                                if (session?.remoteDeskPassword != null &&
                                    session!.remoteDeskPassword!.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    'Unattended Password: ${session.remoteDeskPassword}',
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),

                          // Connect Button
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFE53935),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () => _launchAnyDesk(anydeskId),
                            icon: const Icon(Icons.rocket_launch_rounded, size: 22),
                            label: const Text(
                              '🚀 Connect with AnyDesk',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ] else ...[
                          Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isDark ? Colors.white12 : const Color(0xFFCBD5E1),
                              ),
                            ),
                            child: const Row(
                              children: [
                                SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                                SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    'Waiting for the employee to launch AnyDesk and share their 9-digit AnyDesk Address...',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: 16),

                        // Secondary actions
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: _downloadAnyDesk,
                                icon: const Icon(Icons.download_rounded, size: 18),
                                label: const Text('Download AnyDesk (.exe)'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.redAccent,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: _ending ? null : _endSession,
                              icon: const Icon(Icons.stop_circle_outlined, size: 18),
                              label: const Text('End Session'),
                            ),
                          ],
                        ),

                        const SizedBox(height: 24),
                        const Divider(height: 1),
                        const SizedBox(height: 16),

                        // Instructions
                        const Text(
                          'Instructions for Remote Assistance:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text('1. Both IT and the user run AnyDesk (no installation required).'),
                        const SizedBox(height: 4),
                        const Text('2. The employee provides their 9-digit AnyDesk Address on the ticket.'),
                        const SizedBox(height: 4),
                        const Text('3. Click "Connect with AnyDesk" to launch the native session immediately.'),
                        const SizedBox(height: 4),
                        const Text('4. The employee clicks "Accept" to grant full remote access with UAC.'),
                        const SizedBox(height: 16),

                        Center(
                          child: TextButton.icon(
                            onPressed: () => context.pop(),
                            icon: const Icon(Icons.arrow_back_rounded, size: 18),
                            label: const Text('Back to Ticket'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
