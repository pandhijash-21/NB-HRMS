import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/bloc/load_status.dart';
import '../../../../core/router/app_back_button.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../bloc/admin_login_logs_bloc.dart';

class AdminLoginLogsScreen extends StatefulWidget {
  const AdminLoginLogsScreen({super.key});

  @override
  State<AdminLoginLogsScreen> createState() => _AdminLoginLogsScreenState();
}

class _AdminLoginLogsScreenState extends State<AdminLoginLogsScreen> {
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    context.read<AdminLoginLogsBloc>().add(const AdminLoginLogsLoadRequested());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final canView = Permissions.canViewAdminLoginLogs(
      auth.permissions,
      auth.user?.employeeViewScope,
      auth.user?.role,
      auth.user?.username,
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!canView) {
      return Scaffold(
        appBar: AppBar(leading: const AppBackButton(), title: const Text('Admin login logs')),
        body: const Center(child: Text('You do not have access to admin login logs.')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(),
        title: const Text('Admin login logs'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () {
              final state = context.read<AdminLoginLogsBloc>().state;
              context.read<AdminLoginLogsBloc>().add(
                    AdminLoginLogsLoadRequested(search: state.search, page: state.page),
                  );
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: BlocBuilder<AdminLoginLogsBloc, AdminLoginLogsState>(
        builder: (context, state) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Search admin, IP, location, device, employee',
                    prefixIcon: const Icon(Icons.search_rounded),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.arrow_forward_rounded),
                      onPressed: () => context.read<AdminLoginLogsBloc>().add(
                            AdminLoginLogsLoadRequested(search: _searchCtrl.text, page: 1),
                          ),
                    ),
                  ),
                  onSubmitted: (value) => context.read<AdminLoginLogsBloc>().add(
                        AdminLoginLogsLoadRequested(search: value, page: 1),
                      ),
                ),
              ),
              if (state.status == LoadStatus.loading) const LinearProgressIndicator(minHeight: 2),
              if (state.errorMessage != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(state.errorMessage!, style: const TextStyle(color: Colors.red)),
                ),
              Expanded(
                child: state.logs.isEmpty && state.status != LoadStatus.loading
                    ? const Center(child: Text('No admin logins recorded yet.'))
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: state.logs.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) => _LoginLogCard(entry: state.logs[index], isDark: isDark),
                      ),
              ),
              if (state.pages > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TextButton(
                        onPressed: state.page > 1
                            ? () => context.read<AdminLoginLogsBloc>().add(
                                  AdminLoginLogsLoadRequested(search: state.search, page: state.page - 1),
                                )
                            : null,
                        child: const Text('Previous'),
                      ),
                      Text('${state.page} / ${state.pages}'),
                      TextButton(
                        onPressed: state.page < state.pages
                            ? () => context.read<AdminLoginLogsBloc>().add(
                                  AdminLoginLogsLoadRequested(search: state.search, page: state.page + 1),
                                )
                            : null,
                        child: const Text('Next'),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _LoginLogCard extends StatelessWidget {
  const _LoginLogCard({required this.entry, required this.isDark});

  final AdminLoginLogEntry entry;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final when = entry.loggedAt == null
        ? 'Unknown time'
        : DateFormat('dd MMM yyyy, hh:mm a').format(entry.loggedAt!.toLocal());
    final matchLabel = _matchLabel(entry);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isDark ? Colors.white12 : const Color(0xFFE2DDD5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(entry.displayName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 2),
          Text(
            [
              if ((entry.username ?? '').isNotEmpty) entry.username,
              entry.roleName,
              when,
            ].whereType<String>().join(' · '),
            style: TextStyle(fontSize: 12, color: isDark ? Colors.white60 : const Color(0xFF607D8B)),
          ),
          const SizedBox(height: 10),
          _row('IP', entry.ipAddress ?? 'Unknown'),
          _row('Location', (entry.location ?? '').isEmpty ? 'Unknown' : entry.location!),
          _row('Device ID', (entry.deviceId ?? '').isEmpty ? 'Not sent' : entry.deviceId!),
          if ((entry.hardwareDeviceId ?? '').isNotEmpty) _row('Hardware ID', entry.hardwareDeviceId!),
          if ((entry.platform ?? '').isNotEmpty) _row('Platform', entry.platform!),
          const SizedBox(height: 6),
          Text(
            matchLabel,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: entry.matchedEmployees.isEmpty && (entry.matchedEmployeeName ?? '').isEmpty
                  ? (isDark ? Colors.white54 : const Color(0xFF607D8B))
                  : const Color(0xFFB45309),
            ),
          ),
        ],
      ),
    );
  }

  String _matchLabel(AdminLoginLogEntry entry) {
    if (entry.matchedEmployees.isNotEmpty) {
      return entry.matchedEmployees.map((m) {
        final name = m['fullName']?.toString() ?? 'Employee';
        final code = m['employeeCode']?.toString();
        return code == null || code.isEmpty ? name : '$name ($code)';
      }).join(', ');
    }
    if ((entry.matchedEmployeeName ?? '').isNotEmpty) {
      final code = entry.matchedEmployeeCode;
      return code == null || code.isEmpty
          ? 'Matched employee: ${entry.matchedEmployeeName}'
          : 'Matched employee: ${entry.matchedEmployeeName} ($code)';
    }
    return 'No employee device match';
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 12))),
        ],
      ),
    );
  }
}
