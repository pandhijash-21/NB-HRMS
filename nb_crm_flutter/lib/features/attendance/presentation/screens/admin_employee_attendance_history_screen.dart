import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../../core/utils/open_url.dart';
import '../../../../core/widgets/header_action_button.dart';
import '../../domain/attendance_models.dart';
import '../../../leave/presentation/widgets/leave_shared_widgets.dart';
import '../attendance_providers.dart';
import 'admin_attendance_screen.dart';

class AdminEmployeeAttendanceHistoryScreen extends ConsumerWidget {
  const AdminEmployeeAttendanceHistoryScreen({
    super.key,
    required this.employeeId,
  });

  final int employeeId;

  static const _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  Future<void> _confirmDeletePunch(
    BuildContext context, {
    required WidgetRef ref,
    required int employeeId,
    required AttendancePunch punch,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Punch'),
        content: Text(
          'Are you sure you want to delete the ${punch.punchType ?? 'punch'} at ${formatIsoTime(punch.punchAt)} IST?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(attendanceRepositoryProvider).adminDeletePunch(punch.id);
      ref.invalidate(adminEmployeeHistoryProvider(employeeId));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Punch deleted successfully')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete punch: $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(adminEmployeeHistoryMonthProvider);
    final historyAsync = ref.watch(adminEmployeeHistoryProvider(employeeId));
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          'Employee Attendance',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 18,
            color: isDark ? Colors.white : const Color(0xFF212F3D),
          ),
        ),
        leading: const AppBackButton(fallbackLocation: '/admin/attendance'),
        actions: [
          HeaderActionButton(
            tooltip: 'Add punch',
            label: 'Add punch',
            icon: const Icon(Icons.add_rounded, size: 18, color: Color(0xFFC5A059)),
            onPressed: () => showAdminPunchDialog(
              context,
              ref: ref,
              employeeId: employeeId,
            ),
          ),
          const SizedBox(width: 4),
          PopupMenuButton<String>(
            tooltip: 'Export attendance report',
            icon: const Icon(Icons.download_rounded, color: Color(0xFFC5A059)),
            onSelected: (format) async {
              try {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Generating ${format.toUpperCase()} report…')),
                );
                final repo = ref.read(attendanceRepositoryProvider);
                final result = await repo.exportSingleEmployeeReport(
                  employeeId: employeeId,
                  year: month.year,
                  month: month.month,
                  format: format,
                );
                await downloadBytes(result.bytes, result.fileName, mimeType: result.mimeType);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Downloaded ${result.fileName}'),
                      backgroundColor: Colors.green.shade700,
                    ),
                  );
                }
              } catch (err) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Export failed: $err'), backgroundColor: Colors.red),
                  );
                }
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'pdf',
                child: Row(
                  children: [
                    Icon(Icons.picture_as_pdf_rounded, size: 18, color: Colors.red),
                    SizedBox(width: 10),
                    Text('Download PDF Report'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'excel',
                child: Row(
                  children: [
                    Icon(Icons.table_view_rounded, size: 18, color: Color(0xFF0F766E)),
                    SizedBox(width: 10),
                    Text('Download Excel (.xlsx)'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1.5),
          child: Container(
            color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.15) : const Color(0xFFCFD8DC),
            height: 1.5,
          ),
        ),
      ),
      body: Column(
        children: [
          Container(
            color: isDark ? const Color(0xFF1A1816) : Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                IconButton(
                  onPressed: () =>
                      ref.read(adminEmployeeHistoryMonthProvider.notifier).previousMonth(),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Text(
                    '${_monthNames[month.month - 1]} ${month.year}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: isDark ? Colors.white : const Color(0xFF212F3D),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () =>
                      ref.read(adminEmployeeHistoryMonthProvider.notifier).nextMonth(),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
          Expanded(
            child: historyAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: Color(0xFFC5A059)),
              ),
              error: (e, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$e', style: const TextStyle(color: Colors.red)),
                    FilledButton(
                      onPressed: () =>
                          ref.invalidate(adminEmployeeHistoryProvider(employeeId)),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
              data: (history) {
                final daysWithActivity = history.days.where((d) => d.punches.isNotEmpty).toList();
                return ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  children: [
                    Text(
                      history.fullName,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                        color: isDark ? Colors.white : const Color(0xFF212F3D),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (history.employeeCode != null) 'Code ${history.employeeCode}',
                        'ID ${history.employeeId}',
                        if (history.department != null) history.department!,
                      ].join(' • '),
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white54 : const Color(0xFF607D8B),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (daysWithActivity.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 40),
                        child: Center(
                          child: Text(
                            'No punches this month.',
                            style: TextStyle(
                              color: isDark ? Colors.white38 : const Color(0xFF90A4AE),
                            ),
                          ),
                        ),
                      )
                    else
                      ...daysWithActivity.reversed.map(
                        (day) => _HistoryDayCard(
                          day: day,
                          employeeId: employeeId,
                          onEdit: (punch) => showAdminPunchDialog(
                            context,
                            ref: ref,
                            employeeId: employeeId,
                            existing: punch,
                            dateYmd: day.date,
                          ),
                          onDelete: (punch) => _confirmDeletePunch(
                            context,
                            ref: ref,
                            employeeId: employeeId,
                            punch: punch,
                          ),
                          onAdd: () => showAdminPunchDialog(
                            context,
                            ref: ref,
                            employeeId: employeeId,
                            dateYmd: day.date,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryDayCard extends StatelessWidget {
  const _HistoryDayCard({
    required this.day,
    required this.employeeId,
    required this.onEdit,
    required this.onDelete,
    required this.onAdd,
  });

  final AdminAttendanceHistoryDay day;
  final int employeeId;
  final ValueChanged<AttendancePunch> onEdit;
  final ValueChanged<AttendancePunch> onDelete;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: isDark ? const Color(0xFF1E1B18) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.15) : const Color(0xFFCFD8DC),
          width: 1.5,
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          title: Text(
            day.date,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: isDark ? Colors.white : const Color(0xFF212F3D),
            ),
          ),
          subtitle: Row(
            children: [
              InkWell(
                onTap: day.firstPunch != null ? () => onEdit(day.firstPunch!) : onAdd,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'In ${day.firstIn != null ? '${formatIsoTime(day.firstIn)} IST' : '—'}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white70 : const Color(0xFF607D8B),
                        ),
                      ),
                      if (day.firstPunch != null) ...[
                        const SizedBox(width: 3),
                        Icon(Icons.edit_outlined, size: 12, color: isDark ? const Color(0xFFC5A059) : const Color(0xFF0F766E)),
                      ],
                    ],
                  ),
                ),
              ),
              const Text('  ·  '),
              InkWell(
                onTap: day.lastPunch != null ? () => onEdit(day.lastPunch!) : onAdd,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Out ${day.lastOut != null ? '${formatIsoTime(day.lastOut)} IST' : '—'}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white70 : const Color(0xFF607D8B),
                        ),
                      ),
                      if (day.lastPunch != null) ...[
                        const SizedBox(width: 3),
                        Icon(Icons.edit_outlined, size: 12, color: isDark ? const Color(0xFFC5A059) : const Color(0xFF0F766E)),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (day.isHalfDay == true)
                Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.deepOrange.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.deepOrange),
                  ),
                  child: const Text(
                    'HALF DAY',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: Colors.deepOrange,
                    ),
                  ),
                ),
              if (day.isLate == true)
                Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.orange),
                  ),
                  child: const Text(
                    'LATE',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: Colors.orange,
                    ),
                  ),
                ),
              Text(
                '${day.punches.length}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF263238),
                ),
              ),
            ],
          ),
          children: [
            ...day.punches.map(
              (p) {
                final isFirstIn = day.isLate == true &&
                    day.firstIn != null &&
                    p.punchAt == day.firstIn;
                return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.fingerprint_rounded,
                  color: (p.punchType?.toUpperCase() == 'OUT')
                      ? const Color(0xFFC5A059)
                      : Colors.green,
                ),
                title: Row(
                  children: [
                    Text(
                      '${formatIsoTime(p.punchAt)} IST',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (isFirstIn) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.orange.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.orange),
                        ),
                        child: const Text(
                          'LATE',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: Colors.orange,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                subtitle: Builder(
                  builder: (context) {
                    String? deviceName;
                    if (p.deviceInfo != null) {
                      deviceName = p.deviceInfo!['model'] ?? p.deviceInfo!['browserName'] ?? p.deviceInfo!['computerName'] ?? p.deviceInfo!['name'];
                      final platform = p.deviceInfo!['platform'] ?? p.deviceInfo!['systemName'];
                      if (platform != null && deviceName != null && !deviceName.contains(platform)) {
                        deviceName = '$deviceName ($platform)';
                      }
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text([
                          p.punchType,
                          p.location?['name'] != null ? 'Zone: ${p.location!['name']}' : p.terminalId,
                          deviceName != null ? 'Device: $deviceName' : p.source,
                        ].where((s) => s != null && s.toString().isNotEmpty).join(' • ')),
                        if (p.reason != null && p.reason!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Reason: ${p.reason}',
                              style: TextStyle(
                                color: Theme.of(context).brightness == Brightness.dark ? Colors.orange.shade300 : Colors.deepOrange.shade700,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    );
                  }
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (p.source == 'MOBILE_APP')
                      const Padding(
                        padding: EdgeInsets.only(right: 4),
                        child: Tooltip(
                          message: 'Geofenced Mobile App Punch',
                          child: Icon(Icons.verified_outlined, size: 16, color: Colors.green),
                        ),
                      )
                    else if (p.source == 'ESSL' || p.source == 'ETIMEOFFICE')
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Tooltip(
                          message: 'Biometric Machine Punch (${p.source})',
                          child: const Icon(Icons.fingerprint_rounded, size: 16, color: Colors.teal),
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      tooltip: (p.source == 'ESSL' || p.source == 'ETIMEOFFICE')
                          ? 'Edit Biometric Punch'
                          : 'Edit Punch',
                      onPressed: () => onEdit(p),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                      tooltip: 'Delete Punch',
                      onPressed: () => onDelete(p),
                    ),
                  ],
                ),
              );
              },
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add punch for this day'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
