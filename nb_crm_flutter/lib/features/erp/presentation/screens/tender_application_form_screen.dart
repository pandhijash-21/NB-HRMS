import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../../core/services/form_draft_service.dart';
import '../../../../core/widgets/form_draft_banner.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/project_repository.dart';
import '../../data/tender_repository.dart';
import '../../data/work_order_repository.dart';
import '../../domain/project_models.dart';
import '../../domain/tender_models.dart';
import '../../domain/work_order_models.dart';
import '../bloc/erp_tenders_bloc.dart';
import '../widgets/quick_create_vendor_dialog.dart';

class TenderApplicationFormScreen extends StatefulWidget {
  const TenderApplicationFormScreen({super.key});

  @override
  State<TenderApplicationFormScreen> createState() => _TenderApplicationFormScreenState();
}

class _TenderApplicationFormScreenState extends State<TenderApplicationFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _appNoCtrl = TextEditingController();
  final _createdByCtrl = TextEditingController();
  final _df = DateFormat('dd/MM/yyyy');

  DateTime _applicationDate = DateTime.now();
  String? _projectId;
  String? _tenderId;
  String? _activityKey;
  String? _activityId;
  String? _activityName;
  String? _contractorId;
  List<ErpProject> _projects = [];
  List<ErpContractor> _contractors = [];
  List<ErpTender> _projectTenders = [];
  List<TenderActivityOption> _activities = [];
  bool _loadingInitial = true;
  bool _loadingTenders = false;
  bool _loadingActivities = false;
  bool _saving = false;
  String _status = 'APPROVED';
  FormDraftInfo? _draftInfo;

  @override
  void initState() {
    super.initState();
    _appNoCtrl.addListener(_autoSaveDraft);
    _createdByCtrl.addListener(_autoSaveDraft);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final user = context.read<AuthBloc>().state.user;
      if (user?.name != null && _createdByCtrl.text.isEmpty) {
        _createdByCtrl.text = user!.name;
      }
      _loadInitialData();
    });
  }

  void _autoSaveDraft({bool immediate = false}) {
    if (_saving || _loadingInitial) return;
    final data = {
      'applicationNo': _appNoCtrl.text.trim(),
      'applicationDate': _applicationDate.toIso8601String(),
      'projectId': _projectId,
      'tenderId': _tenderId,
      'activityKey': _activityKey,
      'activityId': _activityId,
      'activityName': _activityName,
      'contractorId': _contractorId,
      'createdByName': _createdByCtrl.text.trim(),
    };
    FormDraftService.instance.autoSave(
      formId: 'erp_tender_application',
      data: data,
      immediate: immediate,
    );
  }

  Future<void> _restoreDraftIfAny() async {
    final draft = await FormDraftService.instance.loadDraftInfo('erp_tender_application');
    if (draft != null && mounted) {
      setState(() {
        _draftInfo = draft;
        final d = draft.data;
        if ((d['applicationNo'] as String?)?.isNotEmpty == true) _appNoCtrl.text = d['applicationNo'];
        if (d['applicationDate'] != null) {
          _applicationDate = DateTime.tryParse(d['applicationDate'].toString()) ?? _applicationDate;
        }
        if (d['projectId'] != null) _projectId = d['projectId'];
        if (d['tenderId'] != null) _tenderId = d['tenderId'];
        if (d['activityKey'] != null) _activityKey = d['activityKey'];
        if (d['activityId'] != null) _activityId = d['activityId'];
        if (d['activityName'] != null) _activityName = d['activityName'];
        if (d['contractorId'] != null) _contractorId = d['contractorId'];
        if ((d['createdByName'] as String?)?.isNotEmpty == true) {
          _createdByCtrl.text = d['createdByName'];
        }
      });
    }
  }

  void _discardDraft() {
    FormDraftService.instance.clearDraft('erp_tender_application');
    setState(() {
      _draftInfo = null;
      _appNoCtrl.clear();
      _projectId = null;
      _tenderId = null;
      _activityKey = null;
      _activityId = null;
      _activityName = null;
      _contractorId = null;
    });
  }

  Future<void> _loadInitialData() async {
    final projectRepo = context.read<ProjectRepository>();
    final workOrderRepo = context.read<WorkOrderRepository>();
    setState(() => _loadingInitial = true);
    try {
      final projects = await projectRepo.list();
      final contractors = await workOrderRepo.listContractors();
      if (!mounted) return;
      setState(() {
        _projects = projects;
        _contractors = contractors;
        _loadingInitial = false;
      });
      await _restoreDraftIfAny();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingInitial = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  void dispose() {
    _autoSaveDraft(immediate: true);
    _appNoCtrl.dispose();
    _createdByCtrl.dispose();
    super.dispose();
  }

  InputDecoration _dec(String label, {bool required = false, String? hint}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      labelText: required ? '$label *' : label,
      hintText: hint,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB),
          width: 1.5,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFDC2626)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.5),
      ),
      filled: true,
      fillColor: isDark ? const Color(0xFF252220) : Colors.white,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _applicationDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2040),
    );
    if (picked == null) return;
    setState(() => _applicationDate = picked);
    _autoSaveDraft();
  }

  Future<void> _onProjectChanged(String? id) async {
    setState(() {
      _projectId = id;
      _tenderId = null;
      _activityKey = null;
      _activityId = null;
      _activityName = null;
      _projectTenders = [];
      _activities = [];
      _loadingTenders = id != null;
    });
    _autoSaveDraft();
    if (id == null) return;
    try {
      final tenders = await context.read<TenderRepository>().list(projectId: id);
      if (!mounted) return;
      setState(() {
        _projectTenders = tenders;
        _loadingTenders = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingTenders = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _onTenderChanged(String? id) async {
    setState(() {
      _tenderId = id;
      _activityKey = null;
      _activityId = null;
      _activityName = null;
      _activities = [];
      _loadingActivities = id != null;
    });
    _autoSaveDraft();
    if (id == null) return;
    try {
      final tender = await context.read<TenderRepository>().getById(id);
      if (!mounted) return;
      final seen = <String>{};
      final acts = <TenderActivityOption>[];
      for (final line in tender.lines) {
        final key = (line.activityId?.isNotEmpty == true)
            ? line.activityId!
            : line.activityName;
        if (key.isEmpty || seen.contains(key)) continue;
        seen.add(key);
        acts.add(TenderActivityOption(id: line.activityId, name: line.activityName));
      }
      setState(() {
        _activities = acts;
        _loadingActivities = false;
        if (_projectId == null && tender.projectId.isNotEmpty) {
          _projectId = tender.projectId;
        }
      });
      _autoSaveDraft();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingActivities = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_projectId == null ||
        _tenderId == null ||
        _activityName == null ||
        _contractorId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Project, tender, activity and contractor are required')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await context.read<TenderRepository>().createApplication({
        'applicationNo': _appNoCtrl.text.trim(),
        'applicationDate': _applicationDate.toIso8601String(),
        'createdByName': _createdByCtrl.text.trim().isEmpty ? null : _createdByCtrl.text.trim(),
        'projectId': _projectId,
        'tenderId': _tenderId,
        'activityId': _activityId,
        'activityName': _activityName,
        'contractorId': _contractorId,
        'status': _status,
      });
      await FormDraftService.instance.clearDraft('erp_tender_application');
      if (mounted) {
        try {
          context.read<ErpTendersBloc>().add(const ErpTenderApplicationsRequested());
        } catch (_) {}
        context.go('/erp/tender-applications');
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _autoSaveDraft(immediate: true);
      },
      child: Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: const Text('Tender Application'),
        leading: const AppBackButton(fallbackLocation: '/erp/tender-applications'),
      ),
      body: Form(
        key: _formKey,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1100),
                    child: Column(
                      children: [
                        FormDraftBanner(
                          formId: 'erp_tender_application',
                          draftInfo: _draftInfo,
                          onDiscard: _draftInfo != null ? _discardDraft : null,
                        ),
                        Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: LayoutBuilder(
                        builder: (context, c) {
                          final wide = c.maxWidth >= 720;
                          final gap = wide ? 12.0 : 10.0;
                          final children = [
                            InkWell(
                              onTap: _pickDate,
                              child: InputDecorator(
                                decoration: _dec('Application Date'),
                                child: Text(_df.format(_applicationDate)),
                              ),
                            ),
                            TextFormField(
                              controller: _appNoCtrl,
                              decoration: _dec('Tender Application No', required: true, hint: 'e.g. APN00001'),
                              validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                            ),
                            TextFormField(
                              controller: _createdByCtrl,
                              decoration: _dec('Tender Application Created By'),
                            ),
                            if (_loadingInitial)
                              const LinearProgressIndicator()
                            else
                              NbDropdownButtonFormField<String>(
                                key: ValueKey('project_$_projectId'),
                                isExpanded: true,
                                initialValue: _projectId,
                                decoration: _dec('Project', required: true),
                                hint: const Text('Select Project'),
                                items: _projects
                                    .map(
                                      (p) => DropdownMenuItem(
                                        value: p.id,
                                        child: Text(p.name, overflow: TextOverflow.ellipsis),
                                      ),
                                    )
                                    .toList(),
                                onChanged: _onProjectChanged,
                                validator: (v) => v == null ? 'Required' : null,
                              ),
                            if (_loadingTenders)
                              const LinearProgressIndicator()
                            else
                              NbDropdownButtonFormField<String>(
                                key: ValueKey('tender_$_tenderId'),
                                isExpanded: true,
                                initialValue: _tenderId,
                                decoration: _dec('Project Tenders', required: true),
                                hint: const Text('Select Tender'),
                                items: _projectTenders
                                    .map(
                                      (t) => DropdownMenuItem(
                                        value: t.id,
                                        child: Text(t.tenderNo, overflow: TextOverflow.ellipsis),
                                      ),
                                    )
                                    .toList(),
                                onChanged: _projectId == null ? null : _onTenderChanged,
                                validator: (v) => v == null ? 'Required' : null,
                              ),
                            if (_loadingActivities)
                              const LinearProgressIndicator()
                            else
                              NbDropdownButtonFormField<String>(
                                key: ValueKey('activity_$_activityKey'),
                                isExpanded: true,
                                initialValue: _activityKey,
                                decoration: _dec('Activity', required: true),
                                hint: const Text('Select Activity'),
                                items: _activities
                                    .map(
                                      (a) {
                                        final key = (a.id?.isNotEmpty == true) ? a.id! : a.name;
                                        return DropdownMenuItem(
                                          value: key,
                                          child: Text(a.name, overflow: TextOverflow.ellipsis),
                                        );
                                      },
                                    )
                                    .toList(),
                                onChanged: _tenderId == null
                                    ? null
                                    : (key) {
                                        final a = _activities.firstWhere(
                                          (x) => ((x.id?.isNotEmpty == true) ? x.id! : x.name) == key,
                                        );
                                        setState(() {
                                          _activityKey = key;
                                          _activityId = a.id;
                                          _activityName = a.name;
                                        });
                                        _autoSaveDraft();
                                      },
                                validator: (v) => v == null ? 'Required' : null,
                              ),
                            if (_loadingInitial)
                              const LinearProgressIndicator()
                            else
                              VendorDropdownWithCreate(
                                value: _contractorId,
                                vendors: _contractors,
                                required: true,
                                decoration: _dec('Vendor', required: true),
                                hint: const Text('Select Vendor'),
                                onChanged: (v) {
                                  setState(() => _contractorId = v);
                                  _autoSaveDraft();
                                },
                                onVendorCreated: (created) {
                                  setState(() {
                                    _contractors = [..._contractors, created];
                                    _contractorId = created.id;
                                  });
                                  _autoSaveDraft();
                                },
                              ),
                            NbDropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: _status,
                              decoration: _dec('Status', required: true),
                              items: const [
                                DropdownMenuItem(value: 'APPROVED', child: Text('APPROVED')),
                                DropdownMenuItem(value: 'SUBMITTED', child: Text('SUBMITTED')),
                                DropdownMenuItem(value: 'UNDER_REVIEW', child: Text('UNDER REVIEW')),
                                DropdownMenuItem(value: 'ACCEPTED', child: Text('ACCEPTED')),
                                DropdownMenuItem(value: 'REJECTED', child: Text('REJECTED')),
                              ],
                              onChanged: (v) {
                                setState(() => _status = v ?? 'APPROVED');
                                _autoSaveDraft();
                              },
                            ),
                          ];

                          if (!wide) {
                            return Column(
                              children: [
                                for (var i = 0; i < children.length; i++) ...[
                                  if (i > 0) SizedBox(height: gap),
                                  children[i],
                                ],
                              ],
                            );
                          }

                          return Column(
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: children[0]),
                                  SizedBox(width: gap),
                                  Expanded(child: children[1]),
                                  SizedBox(width: gap),
                                  Expanded(child: children[2]),
                                  SizedBox(width: gap),
                                  Expanded(child: children[3]),
                                ],
                              ),
                              SizedBox(height: gap),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: children[4]),
                                  SizedBox(width: gap),
                                  Expanded(child: children[5]),
                                  SizedBox(width: gap),
                                  Expanded(child: children[6]),
                                  SizedBox(width: gap),
                                  Expanded(child: children[7]),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1A1816) : Colors.white,
                border: Border(
                  top: BorderSide(color: isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0)),
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Row(
                    children: [
                      FilledButton(
                        onPressed: _saving ? null : _submit,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF1e3a5f),
                          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                        ),
                        child: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Text('Submit'),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton(
                        onPressed: _saving ? null : () => context.go('/erp/tender-applications'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                        ),
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
}
