import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/crm_repository.dart';
import '../../domain/crm_models.dart';

/// Eye-catching, responsive slide-in follow-up reminder cards overlaid on the
/// authenticated shell whenever a lead follow-up enters its reminder window
/// (e.g. 5 min, 10 min, 15 min before scheduled time).
class FollowUpReminderOverlay extends StatefulWidget {
  const FollowUpReminderOverlay({super.key});

  @override
  State<FollowUpReminderOverlay> createState() => _FollowUpReminderOverlayState();
}

class _FollowUpReminderOverlayState extends State<FollowUpReminderOverlay> {
  Timer? _pollTimer;
  List<CrmFollowUp> _due = const [];
  final Set<String> _dismissedIds = <String>{};
  final Set<String> _busyIds = <String>{};
  bool _fetching = false;

  @override
  void initState() {
    super.initState();
    CrmRepository.leadMutationNotifier.addListener(_onMutation);
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetchDue());
    _pollTimer = Timer.periodic(const Duration(seconds: 25), (_) => _fetchDue());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    CrmRepository.leadMutationNotifier.removeListener(_onMutation);
    super.dispose();
  }

  void _onMutation() {
    _fetchDue();
  }

  Future<void> _fetchDue() async {
    if (!mounted || _fetching) return;
    final auth = context.read<AuthBloc>().state;
    if (!auth.isAuthenticated || auth.user == null) return;
    _fetching = true;
    try {
      final repo = context.read<CrmRepository>();
      final list = await repo.getDueFollowUpReminders();
      if (!mounted) return;
      setState(() {
        _due = list.where((f) => !_dismissedIds.contains(f.id)).toList();
      });
    } catch (_) {
      // Quietly ignore transient network or RBAC errors for non-CRM users.
    } finally {
      _fetching = false;
    }
  }

  Future<void> _snooze(CrmFollowUp fu, int minutes) async {
    setState(() => _busyIds.add(fu.id));
    try {
      await context.read<CrmRepository>().snoozeFollowUp(fu.id, minutes: minutes);
      if (!mounted) return;
      setState(() {
        _due = _due.where((x) => x.id != fu.id).toList();
      });
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text('Follow-up snoozed for $minutes min'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Could not snooze: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(fu.id));
    }
  }

  Future<void> _complete(CrmFollowUp fu) async {
    setState(() => _busyIds.add(fu.id));
    try {
      await context.read<CrmRepository>().completeFollowUp(fu.id);
      if (!mounted) return;
      setState(() {
        _due = _due.where((x) => x.id != fu.id).toList();
      });
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Follow-up marked completed'),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Could not complete: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(fu.id));
    }
  }

  void _dismiss(CrmFollowUp fu) {
    setState(() {
      _dismissedIds.add(fu.id);
      _due = _due.where((x) => x.id != fu.id).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_due.isEmpty) return const SizedBox.shrink();

    final size = MediaQuery.sizeOf(context);
    final isMobile = size.width < 600;
    final topPad = MediaQuery.paddingOf(context).top;
    final visible = _due.take(2).toList();
    final overflowCount = _due.length - visible.length;

    return Positioned(
      top: isMobile ? topPad + 58 : null,
      bottom: isMobile ? null : 20,
      right: isMobile ? 12 : 20,
      left: isMobile ? 12 : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isMobile ? size.width - 24 : 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final fu in visible) ...[
              _SlideInReminderCard(
                key: ValueKey('fu-rem-${fu.id}'),
                followUp: fu,
                isMobile: isMobile,
                busy: _busyIds.contains(fu.id),
                onOpenLead: () {
                  _dismiss(fu);
                  context.go('/crm/pre-sales');
                },
                onSnooze5: () => _snooze(fu, 5),
                onSnooze10: () => _snooze(fu, 10),
                onComplete: () => _complete(fu),
                onDismiss: () => _dismiss(fu),
              ),
              const SizedBox(height: 10),
            ],
            if (overflowCount > 0)
              Material(
                color: Colors.transparent,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: InkWell(
                    onTap: () => context.go('/crm/pre-sales'),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF17130C),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: const Color(0xFFC5A059).withValues(alpha: 0.55)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.35),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Text(
                        '+$overflowCount more follow-ups due · View All',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFE5C17A),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SlideInReminderCard extends StatefulWidget {
  final CrmFollowUp followUp;
  final bool isMobile;
  final bool busy;
  final VoidCallback onOpenLead;
  final VoidCallback onSnooze5;
  final VoidCallback onSnooze10;
  final VoidCallback onComplete;
  final VoidCallback onDismiss;

  const _SlideInReminderCard({
    super.key,
    required this.followUp,
    required this.isMobile,
    required this.busy,
    required this.onOpenLead,
    required this.onSnooze5,
    required this.onSnooze10,
    required this.onComplete,
    required this.onDismiss,
  });

  @override
  State<_SlideInReminderCard> createState() => _SlideInReminderCardState();
}

class _SlideInReminderCardState extends State<_SlideInReminderCard> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<Offset> _slide;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));
    final beginOffset = widget.isMobile ? const Offset(0, -0.35) : const Offset(1.08, 0);
    _slide = Tween<Offset>(begin: beginOffset, end: Offset.zero).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic),
    );
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fu = widget.followUp;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const gold = Color(0xFFC5A059);
    const goldLight = Color(0xFFE5C17A);
    const urgent = Color(0xFFEA580C);
    final mins = fu.minutesUntil ?? 0;

    final String badgeText;
    final Color badgeColor;
    if (mins > 0) {
      badgeText = 'IN $mins MIN';
      badgeColor = urgent;
    } else if (mins == 0) {
      badgeText = 'DUE NOW';
      badgeColor = const Color(0xFFDC2626);
    } else {
      badgeText = 'OVERDUE ${mins.abs()}M';
      badgeColor = const Color(0xFFDC2626);
    }

    final leadName = (fu.leadName ?? '').trim().isNotEmpty ? fu.leadName!.trim() : 'Lead Follow-Up';
    final phone = (fu.leadPhone ?? '').trim();
    final remarks = (fu.remarks ?? '').trim();

    return SlideTransition(
      position: _slide,
      child: FadeTransition(
        opacity: _fade,
        child: Material(
          color: Colors.transparent,
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? const [Color(0xFF1C1710), Color(0xFF110F0B)]
                    : const [Color(0xFFFFFFFF), Color(0xFFFFFBF2)],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: gold.withValues(alpha: isDark ? 0.65 : 0.85),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: gold.withValues(alpha: isDark ? 0.18 : 0.22),
                  blurRadius: 20,
                  spreadRadius: 1,
                  offset: const Offset(0, 8),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(15),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Accent header bar
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          urgent.withValues(alpha: 0.22),
                          gold.withValues(alpha: 0.16),
                        ],
                      ),
                      border: Border(
                        bottom: BorderSide(color: gold.withValues(alpha: 0.25)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: urgent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: urgent.withValues(alpha: 0.45)),
                          ),
                          child: const Icon(Icons.notifications_active_rounded, size: 15, color: urgent),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'FOLLOW-UP REMINDER',
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: isDark ? goldLight : const Color(0xFF8C6214),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: badgeColor,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badgeText,
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: widget.busy ? null : widget.onDismiss,
                          borderRadius: BorderRadius.circular(999),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: isDark ? Colors.white60 : Colors.black54,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Body
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                leadName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: isDark ? Colors.white : const Color(0xFF1E293B),
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: gold.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.access_time_rounded, size: 12, color: gold),
                                  const SizedBox(width: 4),
                                  Text(
                                    fu.scheduledTime,
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isDark ? goldLight : const Color(0xFF78530E),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (phone.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          InkWell(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: phone));
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                                SnackBar(
                                  content: Text('Copied $phone'),
                                  duration: const Duration(seconds: 1),
                                ),
                              );
                            },
                            borderRadius: BorderRadius.circular(4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.phone_rounded,
                                  size: 13,
                                  color: isDark ? Colors.white70 : const Color(0xFF475569),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  phone,
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: isDark ? Colors.white70 : const Color(0xFF475569),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.copy_rounded,
                                  size: 11,
                                  color: isDark ? Colors.white38 : Colors.black38,
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (remarks.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            remarks,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              height: 1.35,
                              color: isDark ? Colors.white60 : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: urgent,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                minimumSize: const Size(0, 30),
                                textStyle: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                              onPressed: widget.busy ? null : widget.onOpenLead,
                              icon: const Icon(Icons.open_in_new_rounded, size: 13),
                              label: const Text('Open Lead'),
                            ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                minimumSize: const Size(0, 30),
                                side: BorderSide(color: gold.withValues(alpha: 0.45)),
                                textStyle: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600),
                              ),
                              onPressed: widget.busy ? null : widget.onSnooze5,
                              child: const Text('+5m'),
                            ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                minimumSize: const Size(0, 30),
                                side: BorderSide(color: gold.withValues(alpha: 0.45)),
                                textStyle: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600),
                              ),
                              onPressed: widget.busy ? null : widget.onSnooze10,
                              child: const Text('+10m'),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF10B981),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                minimumSize: const Size(0, 30),
                                textStyle: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                              onPressed: widget.busy ? null : widget.onComplete,
                              icon: const Icon(Icons.check_circle_outline_rounded, size: 14),
                              label: const Text('Done'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
