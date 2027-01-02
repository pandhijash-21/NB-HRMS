import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/nb_searchable_dropdown.dart';
import '../../../admin/data/admin_repository.dart';
import '../../../admin/domain/admin_models.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/crm_repository.dart';
import '../../domain/crm_models.dart';
import '../../domain/hub_partner_model.dart';
import '../widgets/crm_commissions_sheet.dart';

class CrmPartnersScreen extends StatefulWidget {
  const CrmPartnersScreen({super.key});

  @override
  State<CrmPartnersScreen> createState() => _CrmPartnersScreenState();
}

class _CrmPartnersScreenState extends State<CrmPartnersScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  List<HubPartner> _partners = [];
  final Set<String> _selectedPartnerIds = {};
  List<EmployeeNameOption> _employees = [];
  String _selectedRoleFilter = 'ALL';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  List<CrmSalesUser> _crmSalesEmployees = [];
  List<String> _hubAdminCodes = [];
  List<Map<String, dynamic>> _hubAdmins = [];
  bool _savingHubAdmins = false;
  bool _hubAdminsExpanded = false;
  int _newCpLimit = 10;
  int? _cpDealsClosedByEmployeeId;
  String? _cpDealsClosedByName;
  bool _savingCpDealsClosedBy = false;
  bool _cpDealsClosedByExpanded = false;

  // Hierarchy & CP Self-Portal state
  String _viewMode = 'DIRECTORY'; // 'DIRECTORY' | 'HIERARCHY'
  bool _isCpUser = false;
  bool _isHierarchyLoading = false;
  String? _hierarchyError;
  List<Map<String, dynamic>> _hierarchyData = [];
  final Set<String> _expandedPartnerIds = {};
  final Set<String> _expandedClientIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final role = context.read<AuthBloc>().state.user?.role;
      final isCp = Permissions.isChannelPartnerRole(role);
      setState(() {
        _isCpUser = isCp;
        if (isCp) _viewMode = 'HIERARCHY';
      });
      _loadPartners();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadPartners() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _isHierarchyLoading = true;
      _hierarchyError = null;
    });

    try {
      final repo = context.read<CrmRepository>();
      if (_isCpUser) {
        final dashboard = await repo.getMyHubDashboard(search: _searchQuery);
        if (!mounted) return;
        setState(() {
          _hierarchyData = dashboard != null ? [dashboard] : [];
          if (_hierarchyData.isNotEmpty) {
            final pId = (_hierarchyData.first['partner']?['id'] ?? 'my_cp').toString();
            _expandedPartnerIds.add(pId);
          }
          _isLoading = false;
          _isHierarchyLoading = false;
        });
        return;
      }

      final adminRepo = context.read<AdminRepository>();
      final results = await Future.wait([
        repo.getHubPartners(),
        adminRepo.listEmployeeNames().catchError((_) => <EmployeeNameOption>[]),
        repo.getHubHierarchy(search: _searchQuery).catchError((e) {
          _hierarchyError = e.toString().replaceAll('Exception:', '').trim();
          return <Map<String, dynamic>>[];
        }),
        repo.getHubAdmins().catchError((_) => (employeeCodes: <String>[], admins: <Map<String, dynamic>>[])),
        repo.getHrmsEmployees().catchError((_) => <CrmSalesUser>[]),
        repo.getNewCpLimit().catchError((_) => 10),
        repo.getCpDealsClosedBy().catchError((_) => (employeeId: null, employeeName: null)),
      ]);
      if (!mounted) return;
      final admins = results[3] as ({List<String> employeeCodes, List<Map<String, dynamic>> admins});
      final cpCloser = results[6] as ({int? employeeId, String? employeeName});
      setState(() {
        _partners = results[0] as List<HubPartner>;
        _selectedPartnerIds.removeWhere((id) => !_partners.any((p) => p.id == id));
        _employees = results[1] as List<EmployeeNameOption>;
        _hierarchyData = results[2] as List<Map<String, dynamic>>;
        _hubAdminCodes = admins.employeeCodes;
        _hubAdmins = admins.admins;
        _crmSalesEmployees = results[4] as List<CrmSalesUser>;
        _newCpLimit = results[5] as int;
        _cpDealsClosedByEmployeeId = cpCloser.employeeId;
        _cpDealsClosedByName = cpCloser.employeeName;
        _isLoading = false;
        _isHierarchyLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception:', '').trim();
        _hierarchyError = _errorMessage;
        _isLoading = false;
        _isHierarchyLoading = false;
      });
    }
  }

  Future<void> _loadHierarchyOnly() async {
    setState(() {
      _isHierarchyLoading = true;
      _hierarchyError = null;
    });
    try {
      final repo = context.read<CrmRepository>();
      if (_isCpUser) {
        final dashboard = await repo.getMyHubDashboard(search: _searchQuery);
        if (!mounted) return;
        setState(() {
          _hierarchyData = dashboard != null ? [dashboard] : [];
          _isHierarchyLoading = false;
        });
      } else {
        final data = await repo.getHubHierarchy(search: _searchQuery);
        if (!mounted) return;
        setState(() {
          _hierarchyData = data;
          _isHierarchyLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hierarchyError = e.toString().replaceAll('Exception:', '').trim();
        _isHierarchyLoading = false;
      });
    }
  }

  List<String> _parseHubProfiles(dynamic raw) {
    if (raw is! List || raw.isEmpty) return const ['CP', 'CA', 'DSA', 'MEMBER'];
    final cleaned = raw
        .map((e) => e.toString().trim().toUpperCase())
        .where((p) => p == 'CP' || p == 'CA' || p == 'DSA' || p == 'MEMBER')
        .toSet()
        .toList();
    return cleaned.isEmpty ? const ['CP', 'CA', 'DSA', 'MEMBER'] : cleaned;
  }

  Map<String, List<String>> _hubProfilesByCode() {
    final out = <String, List<String>>{};
    for (final a in _hubAdmins) {
      final code = (a['employeeCode'] ?? a['employee_code'] ?? a['id'])
          ?.toString()
          .trim();
      if (code == null || code.isEmpty) continue;
      out[code] = _parseHubProfiles(a['profiles'] ?? a['profile']);
    }
    return out;
  }

  Future<void> _saveHubAdminsSelection(
    List<Map<String, dynamic>> admins,
  ) async {
    setState(() => _savingHubAdmins = true);
    try {
      final codes = admins
          .map((a) => (a['employeeCode'] ?? '').toString().trim())
          .where((c) => c.isNotEmpty)
          .toList();
      final res = await context.read<CrmRepository>().setHubAdmins(
            codes,
            admins: admins,
          );
      if (!mounted) return;
      setState(() {
        _hubAdminCodes = res.employeeCodes;
        _hubAdmins = res.admins;
        _savingHubAdmins = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.employeeCodes.isEmpty
                ? 'Hub admin access cleared'
                : 'Hub admin access updated (${res.employeeCodes.length})',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingHubAdmins = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceAll('Exception:', '').trim())),
      );
    }
  }

  Future<void> _removeHubAdmin(String code) async {
    final byCode = _hubProfilesByCode();
    byCode.remove(code);
    await _saveHubAdminsSelection(
      byCode.entries
          .map((e) => {'employeeCode': e.key, 'profiles': e.value})
          .toList(),
    );
  }

  void _openHubAdminsPicker() {
    final selectable = _crmSalesEmployees
        .where((e) => (e.employeeCode ?? '').trim().isNotEmpty)
        .toList();
    final selection = <String, Set<String>>{};
    for (final entry in _hubProfilesByCode().entries) {
      selection[entry.key] = entry.value.toSet();
    }
    var query = '';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const gold = Color(0xFFC5A059);

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final filtered = selectable.where((e) {
            if (query.isEmpty) return true;
            final q = query.toLowerCase();
            final code = (e.employeeCode ?? '').toLowerCase();
            return e.fullName.toLowerCase().contains(q) ||
                (e.designation ?? '').toLowerCase().contains(q) ||
                (e.role ?? '').toLowerCase().contains(q) ||
                code.contains(q) ||
                'code $code'.contains(q);
          }).toList();

          Widget profileChip(String empCode, String profile) {
            final selected = selection[empCode]?.contains(profile) == true;
            return FilterChip(
              label: Text(
                profile,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: selected
                      ? (isDark ? const Color(0xFF1A1510) : Colors.white)
                      : (isDark ? const Color(0xFFE7E0D4) : const Color(0xFF334155)),
                ),
              ),
              selected: selected,
              selectedColor: gold,
              checkmarkColor: isDark ? const Color(0xFF1A1510) : Colors.white,
              backgroundColor: isDark ? const Color(0xFF2A2622) : const Color(0xFFF1F5F9),
              side: BorderSide(
                color: selected
                    ? gold
                    : (isDark ? const Color(0xFF4A433C) : const Color(0xFFCBD5E1)),
              ),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onSelected: (v) {
                setLocal(() {
                  final set = selection.putIfAbsent(empCode, () => {'CP', 'CA', 'DSA', 'MEMBER'});
                  if (v) {
                    set.add(profile);
                  } else if (set.length > 1) {
                    set.remove(profile);
                  }
                });
              },
            );
          }

          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E1B18) : null,
            title: const Text('Select NB Hub admins'),
            content: SizedBox(
              width: MediaQuery.sizeOf(ctx).width < 560 ? double.maxFinite : 560,
              height: 560,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Assign CP / CA / DSA / MEMBER per admin. Hub only shows sections granted here.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: isDark ? const Color(0xFFB3ADA0) : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Search by name or employee code…',
                      border: const OutlineInputBorder(),
                      isDense: true,
                      filled: true,
                      fillColor: isDark ? const Color(0xFF252220) : const Color(0xFFF8FAFC),
                    ),
                    onChanged: (v) => setLocal(() => query = v.trim()),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${selection.length} selected · keyed by employee code',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('No employees with employee code found'))
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => Divider(
                              height: 1,
                              color: isDark ? const Color(0xFF3E3830) : Colors.grey.shade200,
                            ),
                            itemBuilder: (_, i) {
                              final e = filtered[i];
                              final code = e.employeeCode!.trim();
                              final selected = selection.containsKey(code);
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    CheckboxListTile(
                                      value: selected,
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      controlAffinity: ListTileControlAffinity.leading,
                                      title: Text(
                                        e.fullName,
                                        style: const TextStyle(fontWeight: FontWeight.w700),
                                      ),
                                      subtitle: Text(
                                        [
                                          'Code $code',
                                          if (e.designation != null) e.designation,
                                          if (e.role != null) e.role,
                                        ].whereType<String>().join(' · '),
                                      ),
                                      onChanged: (v) {
                                        setLocal(() {
                                          if (v == true) {
                                            selection[code] = {'CP', 'CA', 'DSA', 'MEMBER'};
                                          } else {
                                            selection.remove(code);
                                          }
                                        });
                                      },
                                    ),
                                    if (selected)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 40, bottom: 6),
                                        child: Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            profileChip(code, 'CP'),
                                            profileChip(code, 'CA'),
                                            profileChip(code, 'DSA'),
                                            profileChip(code, 'MEMBER'),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _saveHubAdminsSelection(
                    selection.entries
                        .map(
                          (e) => {
                            'employeeCode': e.key,
                            'profiles': e.value.toList()..sort(),
                          },
                        )
                        .toList(),
                  );
                },
                child: const Text('Save Hub admins'),
              ),
            ],
          );
        },
      ),
    );
  }

  String _hierarchyPartnerTitle(Map partner) {
    final firm = (partner['firmName'] ??
            partner['companyOrFirmName'] ??
            partner['company_or_firm_name'] ??
            '')
        .toString()
        .trim();
    final name = (partner['fullName'] ??
            partner['contactPersonName'] ??
            partner['contact_person_name'] ??
            partner['name'] ??
            '')
        .toString()
        .trim();
    if (firm.isNotEmpty) return firm;
    if (name.isNotEmpty) return name;
    return 'Channel Partner';
  }

  String _hierarchyPartnerPerson(Map partner) {
    return (partner['fullName'] ??
            partner['contactPersonName'] ??
            partner['contact_person_name'] ??
            partner['name'] ??
            '')
        .toString()
        .trim();
  }

  int _summaryInt(Map summary, List<String> keys) {
    for (final key in keys) {
      final v = summary[key];
      if (v is num) return v.toInt();
    }
    return 0;
  }

  Set<String> get _allowedHubProfiles {
    final user = context.read<AuthBloc>().state.user;
    final empId = user?.employeeId;
    String empCode = '';
    if (empId != null) {
      for (final e in _employees) {
        if (e.employeeId == empId) {
          empCode = (e.employeeCode ?? '').trim();
          break;
        }
      }
    }
    if (empCode.isNotEmpty) {
      for (final admin in _hubAdmins) {
        final code = (admin['employeeCode'] ?? admin['employee_code'] ?? '').toString().trim();
        if (code == empCode) {
          final raw = admin['profiles'];
          if (raw is List && raw.isNotEmpty) {
            return raw.map((e) => e.toString().toUpperCase()).toSet();
          }
        }
      }
    }
    return const {'CP', 'CA', 'DSA', 'MEMBER'};
  }

  List<HubPartner> get _filteredPartners {
    final allowed = _allowedHubProfiles;
    return _partners.where((p) {
      final roleUpper = p.role.toUpperCase();
      final mappedProfile = roleUpper == 'AP' ? 'CA' : roleUpper;
      if (allowed.isNotEmpty &&
          (mappedProfile == 'CP' || mappedProfile == 'CA' || mappedProfile == 'DSA' || mappedProfile == 'MEMBER') &&
          !allowed.contains(mappedProfile)) {
        return false;
      }
      final matchesRole = _selectedRoleFilter == 'ALL' ||
          (_selectedRoleFilter == 'NEW_CP' && p.isNewCp) ||
          (_selectedRoleFilter == 'CP' && p.role == 'CP') ||
          (_selectedRoleFilter == 'AP' && (p.role == 'AP' || p.role == 'CA')) ||
          (_selectedRoleFilter == 'DSA' && p.role == 'DSA') ||
          (_selectedRoleFilter == 'ACTIVE' && p.isActive) ||
          (_selectedRoleFilter == 'INACTIVE' && !p.isActive);

      if (!matchesRole) return false;

      if (_searchQuery.isEmpty) return true;

      final q = _searchQuery.toLowerCase();
      final name = p.displayName.toLowerCase();
      final contact = (p.contactPersonName ?? '').toLowerCase();
      final email = p.email.toLowerCase();
      final phone = (p.phone ?? '').toLowerCase();
      final city = (p.city ?? '').toLowerCase();
      final pan = (p.pan ?? '').toLowerCase();
      final rera = (p.reraNo ?? '').toLowerCase();
      final gst = (p.gstin ?? '').toLowerCase();

      return name.contains(q) ||
          contact.contains(q) ||
          email.contains(q) ||
          phone.contains(q) ||
          city.contains(q) ||
          pan.contains(q) ||
          rera.contains(q) ||
          gst.contains(q);
    }).toList();
  }

  int get _countTotal => _partners.length;
  int get _countCP => _partners.where((p) => p.role == 'CP').length;
  int get _countAP => _partners.where((p) => p.role == 'AP' || p.role == 'CA').length;
  int get _countActive => _partners.where((p) => p.isActive).length;

  Future<void> _openAddEditPartnerDialog([HubPartner? partner]) async {
    final isEdit = partner != null;
    HubPartner? seed = partner;

    // Prefer full Hub profile so edit form is not missing fields from list payloads.
    if (partner != null) {
      try {
        final id = partner.email.isNotEmpty ? partner.email : partner.username;
        final full = await context.read<CrmRepository>().getHubPartnerProfile(id);
        if (full != null) seed = full;
      } catch (_) {}
    }

    if (!mounted) return;

    final formKey = GlobalKey<FormState>();
    String role = seed?.role ?? 'CP';
    String status = seed?.status ?? 'ACTIVE';
    const permissionOptions = ['READ_ONLY', 'L1', 'L2', 'FULL'];
    String permissionLevel = seed?.permissionLevel.isNotEmpty == true ? seed!.permissionLevel : 'READ_ONLY';
    if (!permissionOptions.contains(permissionLevel)) {
      permissionLevel = 'READ_ONLY';
    }
    bool declarationAccepted = seed?.declarationAccepted ?? true;
    bool obscurePassword = true;
    List<String> natureOfBusiness = List<String>.from(seed?.natureOfBusiness ?? const []);
    List<String> areasOfPractice = List<String>.from(seed?.areasOfPractice ?? const []);
    String? companyLogo = seed?.companyLogo;

    EmployeeNameOption? assignedEmployee;
    final defaultEmpId = isEdit
        ? seed?.assignedToEmployeeId
        : context.read<AuthBloc>().state.user?.employeeId;
    if (defaultEmpId != null) {
      for (final e in _employees) {
        if (e.employeeId == defaultEmpId) {
          assignedEmployee = e;
          break;
        }
      }
    }

    EmployeeNameOption? dealsClosedByEmployee;
    final defaultClosedById = seed?.dealsClosedByEmployeeId;
    if (defaultClosedById != null) {
      for (final e in _employees) {
        if (e.employeeId == defaultClosedById) {
          dealsClosedByEmployee = e;
          break;
        }
      }
    }

    final emailCtrl = TextEditingController(text: seed?.email ?? '');
    final usernameCtrl = TextEditingController(text: seed?.username ?? '');
    final passwordCtrl = TextEditingController();
    final phoneCtrl = TextEditingController(text: seed?.phone ?? '');
    final companyCtrl = TextEditingController(text: seed?.companyOrFirmName ?? '');
    final contactCtrl = TextEditingController(text: seed?.contactPersonName ?? '');
    final streamCtrl = TextEditingController(text: seed?.professionalStream ?? '');
    final constitutionCtrl = TextEditingController(text: seed?.constitution ?? '');
    final panCtrl = TextEditingController(text: seed?.pan ?? '');
    final gstinCtrl = TextEditingController(text: seed?.gstin ?? '');
    final reraCtrl = TextEditingController(text: seed?.reraNo ?? '');
    final icaiCtrl = TextEditingController(text: seed?.icaiMembershipNo ?? '');
    final copCtrl = TextEditingController(text: seed?.copNo ?? '');
    final doiCtrl = TextEditingController(text: seed?.dateOfIncorporation ?? '');
    final cityCtrl = TextEditingController(text: seed?.city ?? '');
    final addressCtrl = TextEditingController(text: seed?.address ?? '');
    final pincodeCtrl = TextEditingController(text: seed?.pincode ?? '');
    final websiteCtrl = TextEditingController(text: seed?.website ?? '');
    final logoUrlCtrl = TextEditingController(text: seed?.companyLogo ?? '');
    final commissionRateCtrl = TextEditingController(
      text: seed?.commissionRate != null ? seed!.commissionRate!.toString() : '',
    );
    final commissionNotesCtrl = TextEditingController(text: seed?.commissionNotes ?? '');
    final natureChipCtrl = TextEditingController();
    final areasChipCtrl = TextEditingController();

    InputDecoration dense(String label, {IconData? icon, String? hint}) => InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
          isDense: true,
          prefixIcon: icon != null ? Icon(icon, size: 18) : null,
        );

    Widget sectionTitle(String title) => Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 10),
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryBlue),
          ),
        );

    Widget chipEditor({
      required String label,
      required List<String> values,
      required TextEditingController controller,
      required void Function(List<String>) onChanged,
    }) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ...values.map(
                (v) => InputChip(
                  label: Text(v, style: const TextStyle(fontSize: 12)),
                  onDeleted: () => onChanged([...values]..remove(v)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  decoration: dense('Add item', hint: 'Type and press Add'),
                  onSubmitted: (raw) {
                    final t = raw.trim();
                    if (t.isEmpty) return;
                    if (!values.contains(t)) onChanged([...values, t]);
                    controller.clear();
                  },
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () {
                  final t = controller.text.trim();
                  if (t.isEmpty) return;
                  if (!values.contains(t)) onChanged([...values, t]);
                  controller.clear();
                },
                child: const Text('Add'),
              ),
            ],
          ),
        ],
      );
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        bool isSaving = false;
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            Future<void> pickLogo() async {
              final result = await FilePicker.pickFiles(
                type: FileType.image,
                withData: true,
              );
              if (result == null || result.files.isEmpty) return;
              final file = result.files.first;
              final bytes = file.bytes;
              if (bytes == null || bytes.isEmpty) return;
              final mime = (file.extension ?? 'png').toLowerCase();
              final b64 = base64Encode(bytes);
              final dataUrl = 'data:image/$mime;base64,$b64';
              setDialogState(() {
                companyLogo = dataUrl;
                logoUrlCtrl.text = dataUrl;
              });
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primaryBlue.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      isEdit ? Icons.edit_note : Icons.person_add_alt_1,
                      color: AppColors.primaryBlue,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isEdit ? 'Edit Partner: ${seed?.displayName ?? ''}' : 'Add New Partner',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
                  ),
                ],
              ),
              content: SizedBox(
                width: 720,
                child: Form(
                  key: formKey,
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        sectionTitle('Partner Role & Credentials'),
                        Row(
                          children: [
                            Expanded(
                              child: NbDropdownButtonFormField<String>(
                                initialValue: role,
                                decoration: dense('Partner Role *'),
                                items: const [
                                  DropdownMenuItem(value: 'CP', child: Text('Channel Partner (CP)')),
                                  DropdownMenuItem(value: 'AP', child: Text('Associate Partner (AP)')),
                                  DropdownMenuItem(value: 'CA', child: Text('Chartered Accountant (CA)')),
                                  DropdownMenuItem(value: 'DSA', child: Text('Direct Selling Agent (DSA)')),
                                  DropdownMenuItem(value: 'MEMBER', child: Text('Member')),
                                ],
                                onChanged: (v) {
                                  if (v != null) setDialogState(() => role = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: NbDropdownButtonFormField<String>(
                                initialValue: status,
                                decoration: dense('Status'),
                                items: const [
                                  DropdownMenuItem(value: 'ACTIVE', child: Text('ACTIVE')),
                                  DropdownMenuItem(value: 'INACTIVE', child: Text('INACTIVE')),
                                ],
                                onChanged: (v) {
                                  if (v != null) setDialogState(() => status = v);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: usernameCtrl,
                                decoration: dense('Username *', icon: Icons.alternate_email),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty) ? 'Username is required' : null,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: emailCtrl,
                                decoration: dense('Email Address *', icon: Icons.email_outlined),
                                validator: (v) {
                                  if (v == null || v.trim().isEmpty) return 'Email is required';
                                  if (!v.contains('@')) return 'Enter a valid email';
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: passwordCtrl,
                                obscureText: obscurePassword,
                                decoration: dense(
                                  isEdit ? 'Password (leave blank to keep)' : 'Password *',
                                  icon: Icons.lock_outline,
                                ).copyWith(
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                      size: 18,
                                    ),
                                    onPressed: () =>
                                        setDialogState(() => obscurePassword = !obscurePassword),
                                  ),
                                ),
                                validator: (v) {
                                  if (!isEdit && (v == null || v.trim().length < 4)) {
                                    return 'Password required (min 4 chars)';
                                  }
                                  if (v != null && v.isNotEmpty && v.trim().length < 4) {
                                    return 'Min 4 characters';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: NbDropdownButtonFormField<String>(
                                initialValue: permissionLevel,
                                decoration: dense('Permission Level'),
                                items: const [
                                  DropdownMenuItem(value: 'READ_ONLY', child: Text('READ_ONLY')),
                                  DropdownMenuItem(value: 'L1', child: Text('L1')),
                                  DropdownMenuItem(value: 'L2', child: Text('L2')),
                                  DropdownMenuItem(value: 'FULL', child: Text('FULL')),
                                ],
                                onChanged: (v) {
                                  if (v != null) setDialogState(() => permissionLevel = v);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        NbSearchableDropdown<EmployeeNameOption>(
                          items: _employees,
                          value: assignedEmployee,
                          label: 'Assigned To (Staff)',
                          hint: 'Select staff member assigned to this CP...',
                          prefixIcon: Icons.assignment_ind_outlined,
                          itemLabel: (e) => e.fullName,
                          itemSubtitle: (e) => '${e.designationName ?? "Employee"} • Employee ID: ${e.employeeCode ?? e.employeeId}',
                          onChanged: (v) => setDialogState(() => assignedEmployee = v),
                        ),
                        const SizedBox(height: 10),
                        NbSearchableDropdown<EmployeeNameOption>(
                          items: _employees,
                          value: dealsClosedByEmployee,
                          label: 'CP Deals Closed By',
                          hint: 'Select employee who closes deals for this CP...',
                          prefixIcon: Icons.verified_user_outlined,
                          itemLabel: (e) => e.fullName,
                          itemSubtitle: (e) => '${e.designationName ?? "Employee"} • Employee ID: ${e.employeeCode ?? e.employeeId}',
                          onChanged: (v) => setDialogState(() => dealsClosedByEmployee = v),
                        ),
                        const SizedBox(height: 8),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Declaration accepted', style: TextStyle(fontSize: 13)),
                          value: declarationAccepted,
                          onChanged: (v) => setDialogState(() => declarationAccepted = v),
                        ),
                        const Divider(height: 24),
                        sectionTitle('Company & Contact'),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: companyCtrl,
                                decoration: dense('Company / Firm Name', icon: Icons.business_outlined),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: contactCtrl,
                                decoration: dense('Contact Person Name', icon: Icons.person_outline),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: phoneCtrl,
                                decoration: dense('Phone / Mobile Number', icon: Icons.phone_outlined),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: streamCtrl,
                                decoration: dense(
                                  'Professional Stream',
                                  hint: 'e.g. Real Estate, Finance, Legal',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: constitutionCtrl,
                          decoration: dense('Constitution', hint: 'e.g. Proprietorship, LLP, Pvt Ltd'),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: logoUrlCtrl,
                                decoration: dense('Company Logo URL / Data', icon: Icons.image_outlined),
                                onChanged: (v) => companyLogo = v.trim().isEmpty ? null : v.trim(),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: pickLogo,
                              icon: const Icon(Icons.upload_file_rounded, size: 16),
                              label: const Text('Upload'),
                            ),
                          ],
                        ),
                        if (companyLogo != null && companyLogo!.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: companyLogo!.startsWith('data:')
                                ? Image.memory(
                                    base64Decode(companyLogo!.split(',').last),
                                    height: 56,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                  )
                                : Image.network(
                                    companyLogo!,
                                    height: 56,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                  ),
                          ),
                        ],
                        const Divider(height: 28),
                        sectionTitle('Fixed Commission Terms (CP / DSA / Partner)'),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: commissionRateCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: dense('Commission Rate (%)', hint: 'e.g. 2.0'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: commissionNotesCtrl,
                                decoration: dense('Commission Notes / Terms', hint: 'e.g. 2% on net agreement value'),
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 28),
                        sectionTitle('Statutory & Registration'),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: panCtrl,
                                decoration: dense('PAN Number'),
                                textCapitalization: TextCapitalization.characters,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: gstinCtrl,
                                decoration: dense('GSTIN'),
                                textCapitalization: TextCapitalization.characters,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: reraCtrl,
                                decoration: dense('RERA Registration No'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: icaiCtrl,
                                decoration: dense('ICAI Membership No'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: copCtrl,
                                decoration: dense('COP No'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: doiCtrl,
                                decoration: dense(
                                  'Date of Incorporation',
                                  hint: 'YYYY-MM-DD',
                                  icon: Icons.calendar_today_outlined,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 28),
                        sectionTitle('Practice Focus'),
                        chipEditor(
                          label: 'Nature of Business',
                          values: natureOfBusiness,
                          controller: natureChipCtrl,
                          onChanged: (v) => setDialogState(() => natureOfBusiness = v),
                        ),
                        const SizedBox(height: 12),
                        chipEditor(
                          label: 'Areas of Practice',
                          values: areasOfPractice,
                          controller: areasChipCtrl,
                          onChanged: (v) => setDialogState(() => areasOfPractice = v),
                        ),
                        const Divider(height: 28),
                        sectionTitle('Address & Location'),
                        TextFormField(
                          controller: addressCtrl,
                          decoration: dense('Office Address', icon: Icons.location_on_outlined),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: cityCtrl,
                                decoration: dense('City'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: pincodeCtrl,
                                decoration: dense('Pincode'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: websiteCtrl,
                                decoration: dense('Website', icon: Icons.language_outlined),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  icon: isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.check, size: 18),
                  label: Text(isEdit ? 'Save Changes' : 'Create Partner'),
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setDialogState(() => isSaving = true);
                          final firm = companyCtrl.text.trim();
                          final contact = contactCtrl.text.trim();
                          final cleanEmail = emailCtrl.text.trim().toLowerCase();
                          final cleanUsername = usernameCtrl.text.trim();
                          final pwd = passwordCtrl.text.trim();
                          final logo = (companyLogo ?? logoUrlCtrl.text).trim();

                          final payload = <String, dynamic>{
                            'role': role,
                            'status': status,
                            'username': cleanUsername,
                            'email': cleanEmail,
                            'phone': phoneCtrl.text.trim(),
                            'company_or_firm_name': firm,
                            'companyOrFirmName': firm,
                            'contact_person_name': contact,
                            'contactPersonName': contact,
                            'name': contact.isNotEmpty ? contact : firm,
                            'professional_stream': streamCtrl.text.trim(),
                            'professionalStream': streamCtrl.text.trim(),
                            'constitution': constitutionCtrl.text.trim(),
                            'pan': panCtrl.text.trim().toUpperCase(),
                            'gstin': gstinCtrl.text.trim().toUpperCase(),
                            'rera_no': reraCtrl.text.trim(),
                            'reraNo': reraCtrl.text.trim(),
                            'icai_membership_no': icaiCtrl.text.trim(),
                            'icaiMembershipNo': icaiCtrl.text.trim(),
                            'cop_no': copCtrl.text.trim(),
                            'copNo': copCtrl.text.trim(),
                            'date_of_incorporation': doiCtrl.text.trim(),
                            'dateOfIncorporation': doiCtrl.text.trim(),
                            'address': addressCtrl.text.trim(),
                            'city': cityCtrl.text.trim(),
                            'pincode': pincodeCtrl.text.trim(),
                            'website': websiteCtrl.text.trim(),
                            'nature_of_business': natureOfBusiness,
                            'natureOfBusiness': natureOfBusiness,
                            'areas_of_practice': areasOfPractice,
                            'areasOfPractice': areasOfPractice,
                            'declaration_accepted': declarationAccepted,
                            'declarationAccepted': declarationAccepted,
                            'permission_level': permissionLevel,
                            'permissionLevel': permissionLevel,
                            'assigned_to_employee_id': assignedEmployee?.employeeId,
                            'assignedToEmployeeId': assignedEmployee?.employeeId,
                            'assigned_to_name': assignedEmployee?.fullName,
                            'assignedToName': assignedEmployee?.fullName,
                            'deals_closed_by_employee_id': dealsClosedByEmployee?.employeeId,
                            'dealsClosedByEmployeeId': dealsClosedByEmployee?.employeeId,
                            'deals_closed_by_name': dealsClosedByEmployee?.fullName,
                            'dealsClosedByName': dealsClosedByEmployee?.fullName,
                            'is_new_cp': assignedEmployee == null,
                            'isNewCp': assignedEmployee == null,
                            'commissionRate': double.tryParse(commissionRateCtrl.text.trim()),
                            'commission_rate': double.tryParse(commissionRateCtrl.text.trim()),
                            'commissionNotes': commissionNotesCtrl.text.trim(),
                            'commission_notes': commissionNotesCtrl.text.trim(),
                            if (logo.isNotEmpty) ...{
                              'company_logo': logo,
                              'companyLogo': logo,
                            },
                            if (pwd.isNotEmpty) 'password': pwd,
                          };

                          try {
                            final repo = context.read<CrmRepository>();
                            if (isEdit && seed != null) {
                              await repo.updateHubPartner(seed.id, payload);
                            } else {
                              await repo.createHubPartner(payload);
                            }

                            if (!dialogCtx.mounted) return;
                            Navigator.pop(dialogCtx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    isEdit
                                        ? 'Partner updated successfully in NB Hub!'
                                        : 'New partner created successfully in NB Hub!',
                                  ),
                                  backgroundColor: Colors.green.shade700,
                                ),
                              );
                              _loadPartners();
                            }
                          } catch (err) {
                            setDialogState(() => isSaving = false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Error: ${err.toString().replaceAll('Exception:', '').trim()}',
                                  ),
                                  backgroundColor: Colors.red.shade700,
                                ),
                              );
                            }
                          }
                        },
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openCommissionDialog(HubPartner partner) async {
    final rateCtrl = TextEditingController(
      text: partner.commissionRate != null ? partner.commissionRate!.toString() : '',
    );
    final notesCtrl = TextEditingController(text: partner.commissionNotes ?? '');
    bool saving = false;
    String? errorMsg;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Fixed Commission — ${partner.displayName}'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: rateCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Commission Rate (%)',
                    hintText: 'e.g. 2.0',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Commission Terms / Notes',
                    hintText: 'e.g. 2% on net agreement value',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                if (errorMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(errorMsg!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final raw = rateCtrl.text.trim();
                      final parsed = raw.isEmpty ? null : double.tryParse(raw);
                      if (raw.isNotEmpty && (parsed == null || parsed < 0 || parsed > 100)) {
                        setDlg(() => errorMsg = 'Enter a valid rate between 0 and 100.');
                        return;
                      }
                      setDlg(() {
                        saving = true;
                        errorMsg = null;
                      });
                      try {
                        await context.read<CrmRepository>().updatePartnerCommission(
                              partner.id,
                              commissionRate: parsed,
                              commissionNotes: notesCtrl.text.trim(),
                              email: partner.email,
                              phone: partner.phone,
                              companyOrFirmName: partner.companyOrFirmName,
                              contactPersonName: partner.contactPersonName,
                            );
                        if (!mounted) return;
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        _loadPartners();
                      } catch (e) {
                        setDlg(() {
                          saving = false;
                          errorMsg = 'Failed: $e';
                        });
                      }
                    },
              child: Text(saving ? 'Saving…' : 'Save Commission'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openNewCpLimitDialog() async {
    final ctrl = TextEditingController(text: '$_newCpLimit');
    bool saving = false;
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          title: const Text('NB Hub "New CP" Count'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Set how many latest onboarded Channel Partners (x) appear in the "New CP" tab in NB Hub.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Number of New CPs (x)',
                    hintText: 'e.g. 10',
                    errorText: err,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final parsed = int.tryParse(ctrl.text.trim());
                      if (parsed == null || parsed < 1 || parsed > 500) {
                        setDialogState(() => err = 'Enter a whole number between 1 and 500.');
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        final saved = await context.read<CrmRepository>().setNewCpLimit(parsed);
                        if (!mounted) return;
                        setState(() => _newCpLimit = saved);
                        if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('NB Hub New CP count updated to $saved')),
                        );
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          err = 'Failed: $e';
                        });
                      }
                    },
              child: Text(saving ? 'Saving…' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDeletePartner(HubPartner partner) {
    showDialog(
      context: context,
      builder: (ctx) {
        bool isDeleting = false;
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: const Row(
                children: [
                  Icon(Icons.delete_outline, color: Colors.red),
                  SizedBox(width: 8),
                  Text('Move to Trash?'),
                ],
              ),
              content: Text(
                'Are you sure you want to move partner "${partner.displayName}" to trash in NB Hub?\n\n'
                'The record will be archived in NB Hub trash records.',
              ),
              actions: [
                TextButton(
                  onPressed: isDeleting ? null : () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                  onPressed: isDeleting
                      ? null
                      : () async {
                          setDialogState(() => isDeleting = true);
                          try {
                            final repo = context.read<CrmRepository>();
                            await repo.deleteHubPartner(partner.id);
                            if (!dialogCtx.mounted) return;
                            Navigator.pop(dialogCtx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Partner moved to trash in NB Hub.'),
                                  backgroundColor: Colors.green,
                                ),
                              );
                              _loadPartners();
                            }
                          } catch (e) {
                            setDialogState(() => isDeleting = false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Delete failed: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                  child: isDeleting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Move to Trash'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _confirmBulkDeletePartners(List<HubPartner> selected) {
    if (selected.isEmpty) return;
    showDialog(
      context: context,
      builder: (ctx) {
        bool isDeleting = false;
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: const Row(
                children: [
                  Icon(Icons.delete_sweep_rounded, color: Colors.red),
                  SizedBox(width: 8),
                  Expanded(child: Text('Bulk Move to Trash?')),
                ],
              ),
              content: Text(
                'Are you sure you want to move ${selected.length} selected partner(s) to trash in NB Hub?\n\n'
                'These records will be archived in NB Hub trash records.',
              ),
              actions: [
                TextButton(
                  onPressed: isDeleting ? null : () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                  onPressed: isDeleting
                      ? null
                      : () async {
                          setDialogState(() => isDeleting = true);
                          try {
                            final repo = context.read<CrmRepository>();
                            final res = await repo.bulkDeleteHubPartners(
                              selected.map((p) => p.id).toList(),
                            );
                            final deleted = (res['deleted'] as num?)?.toInt() ?? selected.length;
                            final failed = (res['failed'] as num?)?.toInt() ?? 0;
                            if (!dialogCtx.mounted) return;
                            Navigator.pop(dialogCtx);
                            if (mounted) {
                              setState(() => _selectedPartnerIds.clear());
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    failed > 0
                                        ? '$deleted moved to trash, $failed failed.'
                                        : '$deleted partner(s) moved to trash in NB Hub.',
                                  ),
                                  backgroundColor: failed > 0 ? Colors.orange.shade800 : Colors.green,
                                ),
                              );
                              _loadPartners();
                            }
                          } catch (e) {
                            setDialogState(() => isDeleting = false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Bulk delete failed: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                  child: isDeleting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text('Move ${selected.length} to Trash'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showPartnerProfile(HubPartner partner) {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          titlePadding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
          contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          title: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: AppColors.primaryBlue.withValues(alpha: 0.15),
                child: Text(
                  partner.displayName.isNotEmpty ? partner.displayName[0].toUpperCase() : 'P',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryBlue, fontSize: 18),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(partner.displayName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    Text(
                      '${partner.roleDisplay} • ${partner.status}',
                      style: TextStyle(
                        fontSize: 12,
                        color: partner.isActive ? Colors.green.shade700 : Colors.grey.shade600,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
            ],
          ),
          content: SizedBox(
            width: 580,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(height: 24),
                  _buildProfileSection(
                    'Contact & Identity',
                    [
                      _ProfileRow('Username', partner.username),
                      _ProfileRow('Email', partner.email, canCopy: true),
                      if (partner.phone != null && partner.phone!.isNotEmpty)
                        _ProfileRow('Phone', partner.phone!, canCopy: true),
                      if (partner.contactPersonName != null && partner.contactPersonName!.isNotEmpty)
                        _ProfileRow('Contact Person', partner.contactPersonName!),
                      _ProfileRow('Assigned To', partner.assignedToName ?? 'Unassigned'),
                      if (partner.dealsClosedByName != null && partner.dealsClosedByName!.isNotEmpty)
                        _ProfileRow('CP Deals Closed By', partner.dealsClosedByName!),
                      if (partner.onboardedByName != null && partner.onboardedByName!.isNotEmpty)
                        _ProfileRow('Onboarded By', partner.onboardedByName!),
                      if (partner.isNewCp)
                        _ProfileRow('Onboarding Status', 'NEW CP (Self-Onboarded / Needs Review)'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildProfileSection(
                    'Company & Stream',
                    [
                      if (partner.companyOrFirmName != null)
                        _ProfileRow('Firm Name', partner.companyOrFirmName!),
                      if (partner.professionalStream != null)
                        _ProfileRow('Professional Stream', partner.professionalStream!),
                      if (partner.constitution != null)
                        _ProfileRow('Constitution', partner.constitution!),
                      if (partner.website != null && partner.website!.isNotEmpty)
                        _ProfileRow('Website', partner.website!),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildProfileSection(
                    'Registrations & Taxes',
                    [
                      if (partner.reraNo != null && partner.reraNo!.isNotEmpty)
                        _ProfileRow('RERA No', partner.reraNo!, canCopy: true),
                      if (partner.pan != null && partner.pan!.isNotEmpty)
                        _ProfileRow('PAN', partner.pan!, canCopy: true),
                      if (partner.gstin != null && partner.gstin!.isNotEmpty)
                        _ProfileRow('GSTIN', partner.gstin!, canCopy: true),
                      if (partner.icaiMembershipNo != null && partner.icaiMembershipNo!.isNotEmpty)
                        _ProfileRow('ICAI Membership', partner.icaiMembershipNo!, canCopy: true),
                      if (partner.copNo != null && partner.copNo!.isNotEmpty)
                        _ProfileRow('COP No', partner.copNo!),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildProfileSection(
                    'Address',
                    [
                      _ProfileRow(
                        'Location',
                        partner.formattedAddress.isNotEmpty ? partner.formattedAddress : 'Not specified',
                      ),
                    ],
                  ),
                  if (partner.natureOfBusiness.isNotEmpty || partner.areasOfPractice.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text('Practice & Business Areas', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ...partner.natureOfBusiness.map((b) => Chip(
                              label: Text(b, style: const TextStyle(fontSize: 11)),
                              backgroundColor: Colors.blue.shade50,
                              padding: EdgeInsets.zero,
                            )),
                        ...partner.areasOfPractice.map((a) => Chip(
                              label: Text(a, style: const TextStyle(fontSize: 11)),
                              backgroundColor: Colors.purple.shade50,
                              padding: EdgeInsets.zero,
                            )),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    'Record ID: ${partner.id}',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            FilledButton.icon(
              icon: const Icon(Icons.edit, size: 16),
              label: const Text('Edit Partner'),
              onPressed: () {
                Navigator.pop(ctx);
                _openAddEditPartnerDialog(partner);
              },
            ),
          ],
        );
      },
    );
  }

  void _openTrashDialog() async {
    showDialog(
      context: context,
      builder: (ctx) {
        return FutureBuilder<List<Map<String, dynamic>>>(
          future: context.read<CrmRepository>().getHubTrash(),
          builder: (context, snapshot) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: const Row(
                children: [
                  Icon(Icons.archive_outlined, color: Colors.brown),
                  SizedBox(width: 8),
                  Text('NB Hub Trash Archive'),
                ],
              ),
              content: SizedBox(
                width: 600,
                height: 350,
                child: snapshot.connectionState == ConnectionState.waiting
                    ? const Center(child: CircularProgressIndicator())
                    : (snapshot.hasError
                        ? Center(child: Text('Failed to load trash: ${snapshot.error}'))
                        : (snapshot.data == null || snapshot.data!.isEmpty)
                            ? const Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.delete_sweep_outlined, size: 48, color: Colors.grey),
                                    SizedBox(height: 8),
                                    Text('Trash is empty', style: TextStyle(color: Colors.grey)),
                                  ],
                                ),
                              )
                            : ListView.separated(
                                itemCount: snapshot.data!.length,
                                separatorBuilder: (_, __) => const Divider(),
                                itemBuilder: (c, idx) {
                                  final item = snapshot.data![idx];
                                  final title = item['company_or_firm_name'] ??
                                      item['name'] ??
                                      item['username'] ??
                                      'Archived Item #${idx + 1}';
                                  final deletedAt = item['deleted_at'] ?? item['created_at'] ?? '';
                                  return ListTile(
                                    leading: const CircleAvatar(
                                      child: Icon(Icons.restore_from_trash, size: 18),
                                    ),
                                    title: Text(title.toString()),
                                    subtitle: Text('Archived: $deletedAt'),
                                  );
                                },
                              )),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildProfileSection(String title, List<_ProfileRow> rows) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryBlue)),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: Colors.grey.shade50,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Column(
            children: rows.map((r) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 130,
                      child: Text(
                        r.label,
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        r.value,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                      ),
                    ),
                    if (r.canCopy)
                      IconButton(
                        icon: const Icon(Icons.copy, size: 14),
                        tooltip: 'Copy',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: r.value));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Copied ${r.label} to clipboard'),
                              duration: const Duration(seconds: 1),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF141210) : const Color(0xFFF8FAFC),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 768;
            final stackHeader = constraints.maxWidth < 1180;
            return Column(
              children: [
                _buildHeader(isCompact, stackHeader: stackHeader),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _loadPartners,
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!_isCpUser) ...[
                            const SizedBox(height: 12),
                            _buildHubAdminsBar(isCompact),
                          ],
                          _buildStatKpiStrip(isCompact),
                          _buildFilterBar(isCompact),
                          (_isCpUser || _viewMode == 'HIERARCHY')
                              ? _buildHierarchyContent(isCompact)
                              : _buildMainContent(isCompact),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(bool isCompact, {bool stackHeader = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const gold = Color(0xFFC5A059);

    ButtonStyle quietOutline() => OutlinedButton.styleFrom(
          foregroundColor: isDark ? const Color(0xFFE7E0D4) : const Color(0xFF334155),
          side: BorderSide(color: isDark ? const Color(0xFF4A433C) : const Color(0xFFCBD5E1)),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          minimumSize: const Size(0, 40),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        );

    final titleSection = Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: gold.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: gold.withValues(alpha: 0.35)),
          ),
          child: const Icon(Icons.handshake_outlined, color: gold, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _isCpUser ? 'My Partner Portal' : 'NB Hub Partners',
                style: TextStyle(
                  fontSize: isCompact ? 16 : 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: isDark ? const Color(0xFFF5F0E8) : const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _isCpUser
                    ? 'Clients, follow-ups, site visits & transfers'
                    : 'Directory, hierarchy, admins & onboarding',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? const Color(0xFFB3ADA0) : const Color(0xFF64748B),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );

    final actionButtons = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: stackHeader ? WrapAlignment.start : WrapAlignment.end,
      children: [
        if (!_isCpUser) ...[
          SegmentedButton<String>(
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
            ),
            segments: const [
              ButtonSegment(
                value: 'DIRECTORY',
                icon: Icon(Icons.people_alt_outlined, size: 16),
                label: Text('Directory', style: TextStyle(fontSize: 12)),
              ),
              ButtonSegment(
                value: 'HIERARCHY',
                icon: Icon(Icons.account_tree_outlined, size: 16),
                label: Text('Hierarchy', style: TextStyle(fontSize: 12)),
              ),
            ],
            selected: {_viewMode},
            onSelectionChanged: (s) {
              setState(() => _viewMode = s.first);
              if (_viewMode == 'HIERARCHY' &&
                  _hierarchyData.isEmpty &&
                  !_isHierarchyLoading) {
                _loadHierarchyOnly();
              }
            },
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.percent_rounded, size: 16),
            label: Text(isCompact ? 'Comm.' : 'Commissions'),
            onPressed: () => CrmCommissionsSheet.show(context, initialTab: 1),
            style: quietOutline(),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.link_rounded, size: 16),
            label: Text(isCompact ? 'Links' : 'Onboarding Links'),
            onPressed: _openOnboardingLinksDialog,
            style: quietOutline(),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.fiber_new_rounded, size: 16),
            label: Text(isCompact ? 'New: $_newCpLimit' : 'New CP: $_newCpLimit'),
            onPressed: _openNewCpLimitDialog,
            style: quietOutline(),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.archive_outlined, size: 16),
            label: Text(isCompact ? 'Trash' : 'Trash Archive'),
            onPressed: _openTrashDialog,
            style: quietOutline(),
          ),
        ],
        IconButton(
          tooltip: 'Refresh',
          onPressed: _loadPartners,
          style: IconButton.styleFrom(
            foregroundColor: isDark ? const Color(0xFFE7E0D4) : const Color(0xFF475569),
            minimumSize: const Size(40, 40),
            side: BorderSide(
              color: isDark ? const Color(0xFF4A433C) : const Color(0xFFCBD5E1),
            ),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          icon: const Icon(Icons.refresh_rounded, size: 18),
        ),
        if (!_isCpUser)
          FilledButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: Text(isCompact ? 'Add' : 'Add Partner'),
            onPressed: () => _openAddEditPartnerDialog(),
            style: FilledButton.styleFrom(
              backgroundColor: gold,
              foregroundColor: const Color(0xFF1A1510),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              minimumSize: const Size(0, 40),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
      ],
    );

    return Container(
      padding: EdgeInsets.fromLTRB(
        isCompact ? 14 : 24,
        isCompact ? 12 : 14,
        isCompact ? 14 : 20,
        isCompact ? 12 : 14,
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFF3E3830) : Colors.grey.shade200,
          ),
        ),
      ),
      child: stackHeader
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                titleSection,
                const SizedBox(height: 12),
                actionButtons,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: titleSection,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: actionButtons,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildStatKpiStrip(bool isCompact) {
    final List<Widget> cards;
    if (_isCpUser || _viewMode == 'HIERARCHY') {
      int totalClients = 0;
      int totalVisits = 0;
      int totalDisbursed = 0;
      int totalTransfers = 0;
      for (final node in _hierarchyData) {
        final s = Map<String, dynamic>.from(node['summary'] as Map? ?? {});
        totalClients += _summaryInt(s, const ['currentClients']);
        totalVisits += _summaryInt(s, const ['siteVisits', 'siteVisitsDone']);
        totalDisbursed += _summaryInt(s, const ['disbursed', 'wonClients']);
        totalTransfers +=
            _summaryInt(s, const ['transferredOut', 'transferredOutClients']);
      }
      cards = [
        _buildKpiCard(_isCpUser ? 'My Active Clients' : 'CP Clients', '$totalClients', Icons.people_alt_outlined, const Color(0xFF2563EB), isCompact),
        _buildKpiCard('Site Visits', '$totalVisits', Icons.location_on_outlined, const Color(0xFF0D9488), isCompact),
        _buildKpiCard('Loans Disbursed', '$totalDisbursed', Icons.verified_outlined, const Color(0xFF16A34A), isCompact),
        _buildKpiCard('Transferred Leads', '$totalTransfers', Icons.swap_horiz_rounded, const Color(0xFF7C3AED), isCompact),
      ];
    } else {
      cards = [
        _buildKpiCard('Total Partners', '$_countTotal', Icons.people_alt_outlined, const Color(0xFF2563EB), isCompact),
        _buildKpiCard('Channel Partners (CP)', '$_countCP', Icons.storefront_outlined, const Color(0xFF0D9488), isCompact),
        _buildKpiCard('Associate Partners (AP)', '$_countAP', Icons.badge_outlined, const Color(0xFF7C3AED), isCompact),
        _buildKpiCard('Active Onboarded', '$_countActive', Icons.verified_outlined, const Color(0xFF16A34A), isCompact),
      ];
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 14 : 24, vertical: 12),
      child: isCompact
          ? Wrap(
              spacing: 10,
              runSpacing: 10,
              children: cards.map((c) => SizedBox(width: (MediaQuery.sizeOf(context).width - 38) / 2, child: c)).toList(),
            )
          : Row(
              children: [
                Expanded(child: cards[0]),
                const SizedBox(width: 14),
                Expanded(child: cards[1]),
                const SizedBox(width: 14),
                Expanded(child: cards[2]),
                const SizedBox(width: 14),
                Expanded(child: cards[3]),
              ],
            ),
    );
  }

  Widget _buildKpiCard(String title, String count, IconData icon, Color color, bool isCompact) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 12 : 16, vertical: isCompact ? 10 : 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isDark ? const Color(0xFF3E3830) : Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: isCompact ? 18 : 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 11, color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade600, fontWeight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  count,
                  style: TextStyle(fontSize: isCompact ? 16 : 18, fontWeight: FontWeight.bold, color: color),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHubAdminsBar(bool isCompact) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const gold = Color(0xFFC5A059);
    final profilesByCode = _hubProfilesByCode();
    final selected = _crmSalesEmployees
        .where((e) => _hubAdminCodes.contains((e.employeeCode ?? '').trim()))
        .toList();
    final labels = selected.isNotEmpty
        ? selected
        : _hubAdmins
            .map((a) {
              // employee_code only — never Hub admin row UUID (`rowId`) / employees.id
              final code = (a['employeeCode'] ?? a['employee_code'] ?? a['id'])
                  ?.toString()
                  .trim();
              if (code == null || code.isEmpty) return null;
              if (RegExp(
                r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
                caseSensitive: false,
              ).hasMatch(code)) {
                return null;
              }
              return CrmSalesUser(
                employeeId: 0,
                employeeCode: code,
                fullName: (a['fullName'] ?? a['email'] ?? 'Admin').toString(),
                designation: 'Code $code',
              );
            })
            .whereType<CrmSalesUser>()
            .toList();

    return Container(
      margin: EdgeInsets.fromLTRB(isCompact ? 14 : 24, 0, isCompact ? 14 : 24, 8),
      padding: EdgeInsets.all(isCompact ? 12 : 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _hubAdminsExpanded = !_hubAdminsExpanded),
            borderRadius: BorderRadius.circular(8),
            child: Row(
              children: [
                Icon(
                  Icons.admin_panel_settings_outlined,
                  size: 20,
                  color: isDark ? gold : const Color(0xFF1E3A5F),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'NB Hub admins',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: isDark ? const Color(0xFFF5F0E8) : null,
                        ),
                      ),
                      if (!_hubAdminsExpanded && labels.isNotEmpty)
                        Text(
                          '(${labels.map((e) => e.fullName).join(', ')})',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? const Color(0xFFA8A29E) : const Color(0xFF64748B),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                if (_savingHubAdmins)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  FilledButton.tonalIcon(
                    onPressed: _openHubAdminsPicker,
                    icon: const Icon(Icons.checklist_rtl, size: 18),
                    label: Text(
                      _hubAdminCodes.isEmpty
                          ? 'Select admins'
                          : '${_hubAdminCodes.length} selected',
                    ),
                  ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: _hubAdminsExpanded ? 'Collapse' : 'Expand admins',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    _hubAdminsExpanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  ),
                  onPressed: () => setState(() => _hubAdminsExpanded = !_hubAdminsExpanded),
                ),
              ],
            ),
          ),
          if (_hubAdminsExpanded) ...[
          const SizedBox(height: 6),
          Text(
            'Grant Hub access per employee code, then choose CP / CA / MEMBER for each admin. Hub only shows those profiles.',
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: isDark ? const Color(0xFFA8A29E) : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 10),
          InkWell(
            onTap: _savingHubAdmins ? null : _openHubAdminsPicker,
            borderRadius: BorderRadius.circular(10),
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: 'Hub admin access',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                suffixIcon: const Icon(Icons.arrow_drop_down),
                isDense: true,
                filled: true,
                fillColor: isDark ? const Color(0xFF252220) : Colors.white,
              ),
              child: Text(
                labels.isEmpty
                    ? 'Tap to select admins & profiles…'
                    : labels.map((e) => e.fullName).join(', '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: labels.isEmpty
                      ? (isDark ? const Color(0xFF78716C) : Colors.grey)
                      : (isDark ? const Color(0xFFF5F0E8) : null),
                ),
              ),
            ),
          ),
          if (labels.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: labels.map((e) {
                final code = (e.employeeCode ?? '').trim();
                final profiles = profilesByCode[code] ?? const ['CP', 'CA', 'MEMBER'];
                return Container(
                  padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF252220) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDark ? const Color(0xFF4A433C) : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: isCompact ? 140 : 200),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              e.fullName,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: isDark ? const Color(0xFFF5F0E8) : null,
                              ),
                            ),
                            Text(
                              'Code $code',
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? const Color(0xFFA8A29E) : const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: profiles
                                  .map(
                                    (p) => Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: gold.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: gold.withValues(alpha: 0.4)),
                                      ),
                                      child: Text(
                                        p,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: isDark ? gold : const Color(0xFF8B6914),
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove admin',
                        visualDensity: VisualDensity.compact,
                        onPressed: _savingHubAdmins || code.isEmpty
                            ? null
                            : () => _removeHubAdmin(code),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: isDark ? const Color(0xFFA8A29E) : Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
          ],
          const Divider(height: 22),
          InkWell(
            onTap: () => setState(() => _cpDealsClosedByExpanded = !_cpDealsClosedByExpanded),
            borderRadius: BorderRadius.circular(8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lock_person_outlined,
                      size: 19,
                      color: isDark ? gold : const Color(0xFF4F46E5),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'All CP Deals Closed By',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                              color: isDark ? const Color(0xFFF5F0E8) : null,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: (_cpDealsClosedByName != null && _cpDealsClosedByName!.isNotEmpty)
                                  ? const Color(0xFF4F46E5).withValues(alpha: 0.12)
                                  : Colors.orange.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              (_cpDealsClosedByName != null && _cpDealsClosedByName!.isNotEmpty)
                                  ? _cpDealsClosedByName!
                                  : 'Not set',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: (_cpDealsClosedByName != null && _cpDealsClosedByName!.isNotEmpty)
                                    ? const Color(0xFF4F46E5)
                                    : Colors.orange.shade800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_savingCpDealsClosedBy)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      TextButton.icon(
                        onPressed: () => setState(() => _cpDealsClosedByExpanded = !_cpDealsClosedByExpanded),
                        icon: Icon(_cpDealsClosedByExpanded ? Icons.expand_less : Icons.edit_outlined, size: 16),
                        label: Text(_cpDealsClosedByExpanded ? 'Hide' : 'Select Employee'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (_cpDealsClosedByExpanded) ...[
            const SizedBox(height: 8),
            Text(
              'Once any CP deal is closed, this employee\'s name is auto-assigned to "Closed By" and locked for that lead (Admin-only to change later, even if the employee leaves).',
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: isDark ? const Color(0xFFA8A29E) : const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 10),
            Builder(
              builder: (context) {
                EmployeeNameOption? currentCloser;
                if (_cpDealsClosedByEmployeeId != null) {
                  for (final e in _employees) {
                    if (e.employeeId == _cpDealsClosedByEmployeeId) {
                      currentCloser = e;
                      break;
                    }
                  }
                }
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 260, maxWidth: 420),
                      child: NbSearchableDropdown<EmployeeNameOption>(
                        items: _employees,
                        value: currentCloser,
                        label: 'Fixed Employee for All CP Closed Deals',
                        hint: 'Select employee from list...',
                        prefixIcon: Icons.verified_user_outlined,
                        itemLabel: (e) => e.fullName,
                        itemSubtitle: (e) =>
                            '${e.designationName ?? "Employee"} • Employee ID: ${e.employeeCode ?? e.employeeId}',
                        onChanged: _savingCpDealsClosedBy
                            ? null
                            : (picked) async {
                                setState(() => _savingCpDealsClosedBy = true);
                                try {
                                  final saved = await context.read<CrmRepository>().saveCpDealsClosedBy(
                                        employeeId: picked?.employeeId,
                                        employeeName: picked?.fullName,
                                      );
                                  if (!mounted) return;
                                  setState(() {
                                    _cpDealsClosedByEmployeeId = saved.employeeId;
                                    _cpDealsClosedByName = saved.employeeName;
                                    _savingCpDealsClosedBy = false;
                                  });
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        saved.employeeName != null
                                            ? 'All CP Deals Closed By set to ${saved.employeeName}'
                                            : 'All CP Deals Closed By cleared',
                                      ),
                                      backgroundColor: const Color(0xFF4F46E5),
                                    ),
                                  );
                                } catch (e) {
                                  if (!mounted) return;
                                  setState(() => _savingCpDealsClosedBy = false);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('Failed to save: $e'), backgroundColor: Colors.red),
                                  );
                                }
                              },
                      ),
                    ),
                    if (_cpDealsClosedByEmployeeId != null)
                      OutlinedButton.icon(
                        onPressed: _savingCpDealsClosedBy
                            ? null
                            : () async {
                                setState(() => _savingCpDealsClosedBy = true);
                                try {
                                  await context.read<CrmRepository>().saveCpDealsClosedBy(employeeId: null);
                                  if (!mounted) return;
                                  setState(() {
                                    _cpDealsClosedByEmployeeId = null;
                                    _cpDealsClosedByName = null;
                                    _savingCpDealsClosedBy = false;
                                  });
                                } catch (e) {
                                  if (!mounted) return;
                                  setState(() => _savingCpDealsClosedBy = false);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('Failed to clear: $e'), backgroundColor: Colors.red),
                                  );
                                }
                              },
                        icon: const Icon(Icons.clear, size: 16),
                        label: const Text('Clear'),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterBar(bool isCompact) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filterChips = (_isCpUser || _viewMode == 'HIERARCHY')
        ? const SizedBox.shrink()
        : Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildFilterChip('ALL', 'All Partners'),
              _buildFilterChip('NEW_CP', 'New CP (${_partners.where((p) => p.isNewCp).length})'),
              _buildFilterChip('CP', 'Channel Partners'),
              _buildFilterChip('AP', 'Associate Partners'),
              _buildFilterChip('DSA', 'DSA Partners'),
              _buildFilterChip('ACTIVE', 'Active'),
              _buildFilterChip('INACTIVE', 'Inactive'),
            ],
          );

    final searchBox = SizedBox(
      width: isCompact ? double.infinity : 320,
      height: 38,
      child: TextField(
        controller: _searchController,
        decoration: InputDecoration(
          hintText: (_isCpUser || _viewMode == 'HIERARCHY')
              ? 'Search CP, client name, phone, status...'
              : 'Search firm, person, email, city, RERA...',
          hintStyle: TextStyle(
            fontSize: 12,
            color: isDark ? const Color(0xFF707070) : Colors.grey.shade400,
          ),
          prefixIcon: const Icon(Icons.search, size: 18),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear, size: 16),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                    if (_isCpUser || _viewMode == 'HIERARCHY') _loadHierarchyOnly();
                  },
                )
              : null,
          contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: isDark ? const Color(0xFF3D3834) : Colors.grey.shade300),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: isDark ? const Color(0xFF3D3834) : Colors.grey.shade300),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: isDark ? const Color(0xFFC5A059) : AppColors.primaryBlue),
          ),
          filled: true,
          fillColor: isDark ? const Color(0xFF252220) : const Color(0xFFF8FAFC),
        ),
        onChanged: (val) {
          setState(() => _searchQuery = val.trim());
        },
        onSubmitted: (_) {
          if (_isCpUser || _viewMode == 'HIERARCHY') _loadHierarchyOnly();
        },
      ),
    );

    return Container(
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 14 : 24, vertical: 10),
      color: isDark ? const Color(0xFF1E1B18) : Colors.white,
      child: isCompact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_isCpUser && _viewMode == 'DIRECTORY') ...[
                  filterChips,
                  const SizedBox(height: 10),
                ],
                searchBox,
              ],
            )
          : Row(
              children: [
                Expanded(child: filterChips),
                const SizedBox(width: 12),
                searchBox,
              ],
            ),
    );
  }

  Future<void> _openOnboardingLinksDialog() async {
    const hubBase = 'https://hub.nbsince1946.com';
    final links = <({String role, String title, String subtitle, String url, Color color})>[
      (
        role: 'CP',
        title: 'Channel Partner (CP)',
        subtitle: 'Real estate channel partner onboarding',
        url: '$hubBase/signup-cp',
        color: const Color(0xFF0D9488),
      ),
      (
        role: 'CA',
        title: 'Chartered Accountant (CA)',
        subtitle: 'CA & professional partner onboarding',
        url: '$hubBase/signup-ca',
        color: const Color(0xFF2563EB),
      ),
      (
        role: 'DSA',
        title: 'Direct Selling Agent (DSA)',
        subtitle: 'NB Capital DSA partner application & onboarding',
        url: '$hubBase/signup-dsa',
        color: const Color(0xFFD97706),
      ),
      (
        role: 'MEMBER',
        title: 'Internal Member',
        subtitle: 'NB Hub internal team member onboarding',
        url: '$hubBase/signup-member',
        color: const Color(0xFF7C3AED),
      ),
    ];

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        return AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.link_rounded, size: 22),
              SizedBox(width: 8),
              Expanded(child: Text('NB Hub Onboarding Links')),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Share these public onboarding links with prospective partners to register directly into NB Hub.',
                      style: Theme.of(dialogCtx).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    for (final item in links)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark ? const Color(0xFF3E3830) : Colors.grey.shade300,
                          ),
                          color: isDark ? const Color(0xFF24201C) : const Color(0xFFF8FAFC),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: item.color.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                item.role,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11,
                                  color: item.color,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                  ),
                                  Text(
                                    item.url,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark ? const Color(0xFFB3ADA0) : const Color(0xFF475569),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Copy ${item.role} link',
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: item.url));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('${item.title} link copied: ${item.url}')),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFilterChip(String key, String label) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSelected = _selectedRoleFilter == key;
    final selectedBg = isDark ? const Color(0xFFC5A059) : AppColors.primaryBlue;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
          color: isSelected
              ? (isDark ? const Color(0xFF1A1510) : Colors.white)
              : (isDark ? const Color(0xFFE7E0D4) : const Color(0xFF334155)),
        ),
      ),
      selected: isSelected,
      selectedColor: selectedBg,
      backgroundColor: isDark ? const Color(0xFF2A2622) : Colors.grey.shade100,
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isSelected
              ? selectedBg
              : (isDark ? const Color(0xFF4A433C) : Colors.grey.shade300),
        ),
      ),
      onSelected: (selected) {
        if (selected) {
          setState(() => _selectedRoleFilter = key);
        }
      },
    );
  }

  Widget _buildMainContent(bool isCompact) {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 14),
            Text('Loading NB Hub partners via REST API...', style: TextStyle(color: Colors.grey)),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 480),
          padding: const EdgeInsets.all(24),

          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1B18) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: isDark ? Colors.red.shade800 : Colors.red.shade200),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 48, color: Colors.red.shade600),
              const SizedBox(height: 12),
              Text(
                'Could not load NB Hub Partners',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: isDark ? const Color(0xFFF5F0E8) : const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade700),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Try Again'),
                onPressed: _loadPartners,
              ),
            ],
          ),
        ),
      );
    }

    final filtered = _filteredPartners;

    if (filtered.isEmpty) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF25221E) : Colors.grey.shade100,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.handshake_outlined, size: 48, color: Colors.grey),
            ),
            const SizedBox(height: 16),
            Text(
              'No Partners Found',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: isDark ? const Color(0xFFF5F0E8) : const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _searchQuery.isNotEmpty
                  ? 'No partners match "$_searchQuery"'
                  : 'No partner records are registered in NB Hub onboarding.',
              style: TextStyle(fontSize: 13, color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade600),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add First Partner'),
              onPressed: () => _openAddEditPartnerDialog(),
            ),
          ],
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final allFilteredSelected =
        filtered.isNotEmpty && filtered.every((p) => _selectedPartnerIds.contains(p.id));
    final selectedFiltered =
        filtered.where((p) => _selectedPartnerIds.contains(p.id)).toList();

    return Column(
      children: [
        if (selectedFiltered.isNotEmpty || isCompact)
          Container(
            width: double.infinity,
            margin: EdgeInsets.fromLTRB(isCompact ? 14 : 24, 10, isCompact ? 14 : 24, 0),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: selectedFiltered.isNotEmpty
                  ? Colors.red.withValues(alpha: isDark ? 0.16 : 0.07)
                  : (isDark ? const Color(0xFF1E1B18) : Colors.white),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selectedFiltered.isNotEmpty
                    ? Colors.red.withValues(alpha: 0.35)
                    : (isDark ? const Color(0xFF3E3830) : Colors.grey.shade200),
              ),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (isCompact)
                  InkWell(
                    onTap: () {
                      setState(() {
                        if (allFilteredSelected) {
                          _selectedPartnerIds.removeAll(filtered.map((p) => p.id));
                        } else {
                          _selectedPartnerIds.addAll(filtered.map((p) => p.id));
                        }
                      });
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: allFilteredSelected,
                          visualDensity: VisualDensity.compact,
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _selectedPartnerIds.addAll(filtered.map((p) => p.id));
                              } else {
                                _selectedPartnerIds.removeAll(filtered.map((p) => p.id));
                              }
                            });
                          },
                        ),
                        Text(
                          'Select All (${filtered.length})',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                if (selectedFiltered.isNotEmpty) ...[
                  Text(
                    '${selectedFiltered.length} selected',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.red.shade700,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.delete_sweep_rounded, size: 16),
                    label: const Text('Move Selected to Trash', style: TextStyle(fontSize: 12)),
                    onPressed: () => _confirmBulkDeletePartners(selectedFiltered),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _selectedPartnerIds.clear()),
                    child: const Text('Clear', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ],
            ),
          ),
        if (!isCompact)
          Container(
            margin: const EdgeInsets.fromLTRB(24, 12, 24, 6),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Checkbox(
                  value: allFilteredSelected,
                  visualDensity: VisualDensity.compact,
                  onChanged: (v) {
                    setState(() {
                      if (v == true) {
                        _selectedPartnerIds.addAll(filtered.map((p) => p.id));
                      } else {
                        _selectedPartnerIds.removeAll(filtered.map((p) => p.id));
                      }
                    });
                  },
                ),
                const SizedBox(width: 50), // Avatar + spacing
                const Expanded(
                  flex: 3,
                  child: Text(
                    'PARTNER & FIRM',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B), letterSpacing: 0.5),
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  flex: 2,
                  child: Text(
                    'ROLE & STATUS',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B), letterSpacing: 0.5),
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  flex: 3,
                  child: Text(
                    'CONTACT INFO',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B), letterSpacing: 0.5),
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  flex: 2,
                  child: Text(
                    'LOCATION & PAN',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B), letterSpacing: 0.5),
                  ),
                ),
                const SizedBox(width: 8),
                const SizedBox(
                  width: 110,
                  child: Text(
                    'ACTIONS',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B), letterSpacing: 0.5),
                  ),
                ),
              ],
            ),
          ),
        // List of partner rows
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(isCompact ? 14 : 24, isCompact ? 12 : 0, isCompact ? 14 : 24, 24),
          itemCount: filtered.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final partner = filtered[index];
            return isCompact ? _buildPartnerMobileCard(partner) : _buildPartnerSingleLineRow(partner);
          },
        ),
      ],
    );
  }

  Widget _buildPartnerMobileCard(HubPartner partner) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final roleColor = partner.role == 'CP'
        ? const Color(0xFF0D9488)
        : partner.role == 'DSA'
            ? const Color(0xFFD97706)
            : (partner.role == 'AP' ? const Color(0xFF7C3AED) : const Color(0xFF2563EB));
    final firm = (partner.companyOrFirmName ?? '').trim();
    final contact = (partner.contactPersonName ?? '').trim();
    final primaryTitle = firm.isNotEmpty ? firm : (contact.isNotEmpty ? contact : partner.username);

    return Card(
      color: isDark ? const Color(0xFF1E1B18) : Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: isDark ? const Color(0xFF3E3830) : Colors.grey.shade200),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _showPartnerProfile(partner),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Checkbox(
                    value: _selectedPartnerIds.contains(partner.id),
                    visualDensity: VisualDensity.compact,
                    onChanged: (v) {
                      setState(() {
                        if (v == true) {
                          _selectedPartnerIds.add(partner.id);
                        } else {
                          _selectedPartnerIds.remove(partner.id);
                        }
                      });
                    },
                  ),
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: roleColor.withValues(alpha: 0.14),
                    child: Text(
                      primaryTitle.isNotEmpty ? primaryTitle[0].toUpperCase() : 'P',
                      style: TextStyle(fontWeight: FontWeight.bold, color: roleColor),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(primaryTitle, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        Text(
                          partner.assignedToName != null ? 'Assigned: ${partner.assignedToName}' : 'Unassigned',
                          style: TextStyle(
                            fontSize: 11,
                            color: partner.assignedToName != null ? const Color(0xFF0D9488) : Colors.orange.shade700,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (partner.dealsClosedByName != null && partner.dealsClosedByName!.isNotEmpty)
                          Text(
                            'Deals Closed By: ${partner.dealsClosedByName}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF4F46E5),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Chip(
                    label: Text(partner.role, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: roleColor)),
                    backgroundColor: roleColor.withValues(alpha: 0.12),
                    visualDensity: VisualDensity.compact,
                    side: BorderSide.none,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (partner.phone != null && partner.phone!.isNotEmpty)
                    Text('Tel: ${partner.phone}', style: const TextStyle(fontSize: 12)),
                  Text(partner.email, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                  if (partner.city != null && partner.city!.isNotEmpty)
                    Text('• ${partner.city}', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                  InkWell(
                    onTap: () => _openCommissionDialog(partner),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFF0D9488).withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        partner.commissionRate != null
                            ? 'Comm: ${partner.commissionRate!.toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '')}%'
                            : '+ Set Commission',
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF0D9488)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHierarchyContent(bool isCompact) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_isHierarchyLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Loading CP Hierarchy & Client Updates...', style: TextStyle(color: Colors.grey)),
          ],
        ),
      );
    }

    if (_hierarchyError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 42, color: Colors.red.shade400),
              const SizedBox(height: 10),
              Text(_hierarchyError!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Retry'),
                onPressed: _loadHierarchyOnly,
              ),
            ],
          ),
        ),
      );
    }

    final q = _searchQuery.toLowerCase();
    final filteredNodes = _hierarchyData.where((node) {
      if (q.isEmpty) return true;
      final partner = node['partner'] as Map? ?? {};
      final pStr = [
        partner['fullName'],
        partner['firmName'],
        partner['companyOrFirmName'],
        partner['company_or_firm_name'],
        partner['contactPersonName'],
        partner['contact_person_name'],
        partner['phone'],
        partner['email'],
      ].where((v) => v != null).join(' ').toLowerCase();
      if (pStr.contains(q)) return true;
      final clients = node['clients'] as List? ?? [];
      return clients.any((c) {
        final cm = c as Map? ?? {};
        return '${cm['name'] ?? ''} ${cm['phone'] ?? ''} ${cm['status'] ?? ''}'.toLowerCase().contains(q);
      });
    }).toList();

    if (filteredNodes.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.account_tree_outlined, size: 48, color: Colors.grey.shade400),
            const SizedBox(height: 10),
            Text(
              _isCpUser ? 'No clients linked to your Channel Partner account yet.' : 'No CP hierarchy records found.',
              style: TextStyle(color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade600, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(isCompact ? 12 : 24, 10, isCompact ? 12 : 24, 24),
      itemCount: filteredNodes.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) => _buildHierarchyPartnerCard(filteredNodes[index], isCompact),
    );
  }

  Widget _buildHierarchyPartnerCard(Map<String, dynamic> node, bool isCompact) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final partner = Map<String, dynamic>.from(node['partner'] as Map? ?? {});
    final summary = Map<String, dynamic>.from(node['summary'] as Map? ?? {});
    final clients = (node['clients'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

    final cpId = (partner['id'] ?? '').toString();
    final isExpanded = _isCpUser || _expandedPartnerIds.contains(cpId);
    final firm = (partner['firmName'] ??
            partner['companyOrFirmName'] ??
            partner['company_or_firm_name'] ??
            '')
        .toString()
        .trim();
    final name = _hierarchyPartnerPerson(partner);
    final title = _hierarchyPartnerTitle(partner);
    final isNewCp = partner['isNewCp'] == true || partner['is_new_cp'] == true;
    final visits = _summaryInt(summary, const ['siteVisits', 'siteVisitsDone']);
    final disbursed = _summaryInt(summary, const ['disbursed', 'wonClients']);
    final transferred =
        _summaryInt(summary, const ['transferredOut', 'transferredOutClients']);

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? const Color(0xFF3E3830) : Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            onTap: _isCpUser
                ? null
                : () {
                    setState(() {
                      if (_expandedPartnerIds.contains(cpId)) {
                        _expandedPartnerIds.remove(cpId);
                      } else {
                        _expandedPartnerIds.add(cpId);
                      }
                    });
                  },
            child: Padding(
              padding: EdgeInsets.all(isCompact ? 12 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: isCompact ? 18 : 20,
                        backgroundColor: const Color(0xFF0D9488).withValues(alpha: 0.14),
                        child: Text(
                          title.isNotEmpty ? title[0].toUpperCase() : 'C',
                          style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF0D9488)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  title,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: isDark ? const Color(0xFFF5F0E8) : null,
                                  ),
                                ),
                                if (isNewCp)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.amber.withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text('NEW CP', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFB45309))),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (name.isNotEmpty && firm.isNotEmpty) name,
                                if ((partner['phone'] ?? '').toString().isNotEmpty) partner['phone'].toString(),
                                if ((partner['assignedToName'] ?? partner['assigned_to_name'] ?? '')
                                    .toString()
                                    .isNotEmpty)
                                  'Staff: ${partner['assignedToName'] ?? partner['assigned_to_name']}',
                              ].join(' • '),
                              style: TextStyle(fontSize: 12, color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade600),
                            ),
                          ],
                        ),
                      ),
                      if (!_isCpUser)
                        Icon(
                          isExpanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                          color: isDark ? const Color(0xFFB3ADA0) : null,
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _miniMetricPill('Clients: ${summary['currentClients'] ?? 0}', const Color(0xFF2563EB)),
                      _miniMetricPill('Visits: $visits', const Color(0xFF0D9488)),
                      _miniMetricPill('Disbursed: $disbursed', const Color(0xFF16A34A)),
                      if (transferred > 0)
                        _miniMetricPill('Transferred Out: $transferred', const Color(0xFF7C3AED)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (isExpanded) ...[
            Divider(height: 1, color: isDark ? const Color(0xFF3E3830) : Colors.grey.shade200),
            if (clients.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'No client leads linked to this Channel Partner yet.',
                  style: TextStyle(fontSize: 12.5, color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade600),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.all(isCompact ? 10 : 14),
                itemCount: clients.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, idx) => _buildHierarchyClientCard(clients[idx], isCompact),
              ),
          ],
        ],
      ),
    );
  }

  Widget _miniMetricPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }

  Widget _buildHierarchyClientCard(Map<String, dynamic> client, bool isCompact) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final clientId = (client['id'] ?? '').toString();
    final isExpanded = _expandedClientIds.contains(clientId);
    final ownership = (client['ownership'] ?? 'CURRENT').toString();
    final isTransferredOut = ownership == 'TRANSFERRED_OUT';
    final isTransferred = client['isTransferred'] == true ||
        (client['cpTransferHistory'] is List && (client['cpTransferHistory'] as List).isNotEmpty);
    final isDuplicate = client['isDuplicate'] == true;

    final followUps = (client['followUps'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final updates = (client['updates'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final transfers = (client['cpTransferHistory'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final loan = client['loan'] is Map ? Map<String, dynamic>.from(client['loan'] as Map) : null;

    final fmt = DateFormat('dd MMM yyyy, hh:mm a');
    String formatTs(dynamic raw) {
      if (raw == null) return '';
      final dt = DateTime.tryParse(raw.toString());
      return dt != null ? fmt.format(dt.toLocal()) : raw.toString();
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF25221E) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDuplicate
              ? const Color(0xFFF59E0B).withValues(alpha: 0.65)
              : (isTransferredOut || isTransferred
                  ? const Color(0xFF7C3AED).withValues(alpha: 0.55)
                  : (isDark ? const Color(0xFF3E3830) : Colors.grey.shade200)),
          width: (isDuplicate || isTransferred || isTransferredOut) ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              setState(() {
                if (_expandedClientIds.contains(clientId)) {
                  _expandedClientIds.remove(clientId);
                } else {
                  _expandedClientIds.add(clientId);
                }
              });
            },
            child: Padding(
              padding: EdgeInsets.all(isCompact ? 10 : 12),
              child: Row(
                children: [
                  Icon(
                    isTransferredOut ? Icons.swap_horiz_rounded : Icons.person_outline,
                    size: 18,
                    color: isTransferredOut ? const Color(0xFF7C3AED) : const Color(0xFF2563EB),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              (client['name'] ?? 'Unnamed Client').toString(),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                            ),
                            _miniMetricPill((client['status'] ?? 'NEW').toString(), const Color(0xFF2563EB)),
                            if (isDuplicate)
                              _miniMetricPill('DUPLICATE', const Color(0xFFD97706)),
                            if (isTransferredOut)
                              _miniMetricPill('TRANSFERRED OUT', const Color(0xFF7C3AED))
                            else if (isTransferred)
                              _miniMetricPill('TRANSFERRED', const Color(0xFF7C3AED)),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            (client['phone'] ?? '').toString(),
                            if ((client['assignedToName'] ?? '').toString().isNotEmpty)
                              'Rep: ${client['assignedToName']}',
                            'Visits: ${client['siteVisitCount'] ?? 0}',
                            if (loan != null && (loan['loanStage'] ?? '').toString().isNotEmpty)
                              'Loan: ${loan['loanStage']}',
                          ].where((e) => e.isNotEmpty).join(' • '),
                          style: TextStyle(fontSize: 11.5, color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade600),
                        ),
                      ],
                    ),
                  ),
                  Icon(isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, size: 20),
                ],
              ),
            ),
          ),
          if (isExpanded) ...[
            Divider(height: 1, color: isDark ? const Color(0xFF3E3830) : Colors.grey.shade200),
            Padding(
              padding: EdgeInsets.all(isCompact ? 10 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (loan != null) ...[
                    Text('Loan Details', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87)),
                    const SizedBox(height: 4),
                    Text(
                      'Type: ${loan['loanType'] ?? '-'} • Stage: ${loan['loanStage'] ?? '-'}'
                      '${loan['isDisbursed'] == true ? ' • Disbursed: ${loan['disbursedAmount'] ?? 'Yes'}' : ''}',
                      style: TextStyle(fontSize: 12, color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade700),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Text('Follow-ups (${followUps.length})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  if (followUps.isEmpty)
                    Text('No follow-ups logged yet.', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500))
                  else
                    ...followUps.take(5).map((f) => Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '• [${f['status'] ?? ''}] ${formatTs(f['scheduledDate'])} — ${f['remarks'] ?? 'No remarks'}',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        )),
                  const SizedBox(height: 8),
                  Text('Activity & Status Updates (${updates.length})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  if (updates.isEmpty)
                    Text('No activity updates yet.', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500))
                  else
                    ...updates.reversed.take(5).map((u) => Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '• ${u['type'] ?? 'UPDATE'}: ${u['remarks'] ?? u['to'] ?? u['toCpName'] ?? ''} (${formatTs(u['timestamp'])})',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        )),
                  if (transfers.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    const Text('CP Transfer History', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF7C3AED))),
                    const SizedBox(height: 4),
                    ...transfers.map((t) => Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '• ${t['fromCpName'] ?? 'Direct'} -> ${t['toCpName'] ?? ''} (${formatTs(t['transferredAt'])})'
                            '${(t['remarks'] ?? '').toString().isNotEmpty ? ' — ${t['remarks']}' : ''}',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        )),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('View Full Details'),
                      onPressed: () => _openFullClientDetailDialog(
                        client: client,
                        followUps: followUps,
                        updates: updates,
                        transfers: transfers,
                        loan: loan,
                        formatTs: formatTs,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openFullClientDetailDialog({
    required Map<String, dynamic> client,
    required List<Map<String, dynamic>> followUps,
    required List<Map<String, dynamic>> updates,
    required List<Map<String, dynamic>> transfers,
    required Map<String, dynamic>? loan,
    required String Function(dynamic) formatTs,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.person_outline_rounded, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                (client['name'] ?? 'Client Details').toString(),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            _miniMetricPill((client['status'] ?? 'NEW').toString(), const Color(0xFF2563EB)),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 560),
          child: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      if ((client['phone'] ?? '').toString().isNotEmpty)
                        Text('Phone: ${client['phone']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      if ((client['email'] ?? '').toString().isNotEmpty)
                        Text('Email: ${client['email']}'),
                      if ((client['assignedToName'] ?? '').toString().isNotEmpty)
                        Text('Assigned Rep: ${client['assignedToName']}'),
                      Text('Site Visits: ${client['siteVisitCount'] ?? 0}'),
                    ],
                  ),
                  if (loan != null) ...[
                    const SizedBox(height: 12),
                    const Text('Loan Details', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 4),
                    Text(
                      'Type: ${loan['loanType'] ?? '-'} • Stage: ${loan['loanStage'] ?? '-'}'
                      '${loan['isDisbursed'] == true ? ' • Disbursed: ${loan['disbursedAmount'] ?? 'Yes'}' : ''}',
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text('All Follow-ups (${followUps.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 6),
                  if (followUps.isEmpty)
                    Text('No follow-ups logged yet.', style: TextStyle(color: isDark ? Colors.white60 : Colors.grey.shade600))
                  else
                    for (final f in followUps)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text('• [${f['status'] ?? ''}] ${formatTs(f['scheduledDate'])} — ${f['remarks'] ?? 'No remarks'}'),
                      ),
                  const SizedBox(height: 12),
                  Text('All Activity & Status Updates (${updates.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 6),
                  if (updates.isEmpty)
                    Text('No activity updates yet.', style: TextStyle(color: isDark ? Colors.white60 : Colors.grey.shade600))
                  else
                    for (final u in updates.reversed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text('• ${u['type'] ?? 'UPDATE'}: ${u['remarks'] ?? u['to'] ?? u['toCpName'] ?? ''} (${formatTs(u['timestamp'])})'),
                      ),
                  if (transfers.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('CP Transfer History', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF7C3AED))),
                    const SizedBox(height: 6),
                    for (final t in transfers)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          '• ${t['fromCpName'] ?? 'Direct'} -> ${t['toCpName'] ?? ''} (${formatTs(t['transferredAt'])})'
                          '${(t['remarks'] ?? '').toString().isNotEmpty ? ' — ${t['remarks']}' : ''}',
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dlgCtx), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _buildPartnerSingleLineRow(HubPartner partner) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final roleColor = partner.role == 'CP'
        ? const Color(0xFF0D9488)
        : partner.role == 'DSA'
            ? const Color(0xFFD97706)
            : (partner.role == 'AP' ? const Color(0xFF7C3AED) : const Color(0xFF2563EB));

    final firm = (partner.companyOrFirmName ?? '').trim();
    final contact = (partner.contactPersonName ?? '').trim();
    final primaryTitle = firm.isNotEmpty ? firm : (contact.isNotEmpty ? contact : partner.username);
    final secondaryTitle = firm.isNotEmpty && contact.isNotEmpty ? contact : (firm.isEmpty ? partner.username : '');

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isDark ? const Color(0xFF3E3830) : Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.02),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _showPartnerProfile(partner),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Checkbox(
                  value: _selectedPartnerIds.contains(partner.id),
                  visualDensity: VisualDensity.compact,
                  onChanged: (v) {
                    setState(() {
                      if (v == true) {
                        _selectedPartnerIds.add(partner.id);
                      } else {
                        _selectedPartnerIds.remove(partner.id);
                      }
                    });
                  },
                ),
                const SizedBox(width: 4),
                // 1. Avatar
                CircleAvatar(
                  radius: 17,
                  backgroundColor: roleColor.withValues(alpha: 0.12),
                  child: Text(
                    primaryTitle.isNotEmpty ? primaryTitle[0].toUpperCase() : 'P',
                    style: TextStyle(fontWeight: FontWeight.bold, color: roleColor, fontSize: 14),
                  ),
                ),
                const SizedBox(width: 14),

                // 2. Partner / Firm & Contact Person
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        primaryTitle,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: isDark ? const Color(0xFFF5F0E8) : const Color(0xFF0F172A),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (secondaryTitle.isNotEmpty)
                        Text(
                          secondaryTitle,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      Text(
                        partner.assignedToName != null
                            ? 'Assigned: ${partner.assignedToName}'
                            : 'Unassigned',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: partner.assignedToName != null
                              ? const Color(0xFF0D9488)
                              : (isDark ? Colors.orange.shade300 : Colors.orange.shade800),
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 12),

                // 3. Role & Status Badges
                Expanded(
                  flex: 3,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: roleColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          partner.role,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: roleColor,
                          ),
                        ),
                      ),
                      if (partner.isNewCp)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFFF59E0B).withValues(alpha: 0.16) : Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: isDark ? const Color(0xFFF59E0B).withValues(alpha: 0.45) : Colors.amber.shade400,
                            ),
                          ),
                          child: Text(
                            'NEW CP',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: isDark ? const Color(0xFFFCD34D) : Colors.amber.shade900,
                            ),
                          ),
                        ),
                      InkWell(
                        onTap: () => _openCommissionDialog(partner),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFF0D9488).withValues(alpha: 0.35)),
                          ),
                          child: Text(
                            partner.commissionRate != null
                                ? '${partner.commissionRate!.toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '')}% Comm.'
                                : '+ Comm.',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0D9488),
                            ),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: isDark
                              ? (partner.isActive
                                  ? Colors.green.withValues(alpha: 0.16)
                                  : Colors.red.withValues(alpha: 0.16))
                              : (partner.isActive ? Colors.green.shade50 : Colors.red.shade50),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: partner.isActive
                                    ? (isDark ? Colors.green.shade400 : Colors.green.shade600)
                                    : (isDark ? Colors.red.shade400 : Colors.red.shade600),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              partner.status,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: partner.isActive
                                    ? (isDark ? Colors.green.shade300 : Colors.green.shade700)
                                    : (isDark ? Colors.red.shade300 : Colors.red.shade700),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 12),

                // 4. Contact (Email & Phone)
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.email_outlined,
                            size: 13,
                            color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade500,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              partner.email,
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? const Color(0xFFE7E0D4) : Colors.grey.shade800,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      if (partner.phone != null && partner.phone!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(
                              Icons.phone_outlined,
                              size: 13,
                              color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade500,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              partner.phone!,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(width: 12),

                // 5. City & PAN
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (partner.city != null && partner.city!.isNotEmpty)
                        Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 13,
                              color: isDark ? const Color(0xFFB3ADA0) : Colors.grey.shade500,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                partner.city!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark ? const Color(0xFFE7E0D4) : Colors.grey.shade700,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        )
                      else
                        Text(
                          '—',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? const Color(0xFF78716C) : Colors.grey.shade400,
                          ),
                        ),
                      if (partner.pan != null && partner.pan!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.blue.withValues(alpha: 0.16) : Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: isDark ? Colors.blue.withValues(alpha: 0.4) : Colors.blue.shade200,
                            ),
                          ),
                          child: Text(
                            'PAN: ${partner.pan}',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.blue.shade200 : Colors.blue.shade900,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(width: 8),

                // 6. Action buttons
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.visibility_outlined, size: 18),
                      tooltip: 'View Profile',
                      onPressed: () => _showPartnerProfile(partner),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      tooltip: 'Edit Partner',
                      onPressed: () => _openAddEditPartnerDialog(partner),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                      tooltip: 'Move to Trash',
                      onPressed: () => _confirmDeletePartner(partner),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileRow {
  final String label;
  final String value;
  final bool canCopy;

  _ProfileRow(this.label, this.value, {this.canCopy = false});
}
