import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../../core/services/form_draft_service.dart';
import '../../../../core/widgets/form_draft_banner.dart';
import '../../../../core/tour/models/tour_models.dart';
import '../../../../core/tour/widgets/tour_target.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/platform_file_picker.dart';
import '../../../../core/widgets/bloc_async_body.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/leave_repository.dart';
import '../../domain/leave_models.dart';
import '../bloc/leave_bloc.dart';
import '../widgets/leave_shared_widgets.dart';

class LeaveApplyScreen extends StatelessWidget {
  const LeaveApplyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => LeaveBloc(
        leaveRepository: context.read<LeaveRepository>(),
      )..add(const LeaveLoadRequested()),
      child: const _LeaveApplyView(),
    );
  }
}

class _LeaveApplyView extends StatefulWidget {
  const _LeaveApplyView();

  @override
  State<_LeaveApplyView> createState() => _LeaveApplyViewState();
}

class _LeaveApplyViewState extends State<_LeaveApplyView> {
  final _formKey = GlobalKey<FormState>();
  final _reasonController = TextEditingController();

  String? _leaveTypeId;
  DateTime? _fromDate;
  DateTime? _toDate;
  bool _isHalfDay = false;
  String? _halfDaySession;
  bool _submitting = false;
  bool _uploadingDoc = false;
  String? _documentUrl;
  String? _documentName;
  FormDraftInfo? _draftInfo;

  @override
  void initState() {
    super.initState();
    _reasonController.addListener(_autoSaveDraft);
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreDraftIfAny());
  }

  void _autoSaveDraft({bool immediate = false}) {
    if (_submitting) return;
    final data = {
      'leaveTypeId': _leaveTypeId,
      'fromDate': _fromDate?.toIso8601String(),
      'toDate': _toDate?.toIso8601String(),
      'isHalfDay': _isHalfDay,
      'halfDaySession': _halfDaySession,
      'reason': _reasonController.text.trim(),
      'documentUrl': _documentUrl,
      'documentName': _documentName,
    };
    FormDraftService.instance.autoSave(
      formId: 'hrms_leave_apply',
      data: data,
      immediate: immediate,
    );
  }

  Future<void> _restoreDraftIfAny() async {
    final draft = await FormDraftService.instance.loadDraftInfo('hrms_leave_apply');
    if (draft != null && mounted) {
      setState(() {
        _draftInfo = draft;
        final d = draft.data;
        if (d['leaveTypeId'] != null) _leaveTypeId = d['leaveTypeId'];
        if (d['fromDate'] != null) {
          _fromDate = DateTime.tryParse(d['fromDate'].toString());
        }
        if (d['toDate'] != null) {
          _toDate = DateTime.tryParse(d['toDate'].toString());
        }
        if (d['isHalfDay'] != null) _isHalfDay = d['isHalfDay'] == true;
        if (d['halfDaySession'] != null) _halfDaySession = d['halfDaySession'];
        if ((d['reason'] as String?)?.isNotEmpty == true) {
          _reasonController.text = d['reason'];
        }
        if (d['documentUrl'] != null) _documentUrl = d['documentUrl'];
        if (d['documentName'] != null) _documentName = d['documentName'];
      });
    }
  }

  void _discardDraft() {
    FormDraftService.instance.clearDraft('hrms_leave_apply');
    setState(() {
      _draftInfo = null;
      _leaveTypeId = null;
      _fromDate = null;
      _toDate = null;
      _isHalfDay = false;
      _halfDaySession = null;
      _reasonController.clear();
      _documentUrl = null;
      _documentName = null;
    });
  }

  @override
  void dispose() {
    _autoSaveDraft(immediate: true);
    _reasonController.dispose();
    super.dispose();
  }

  LeaveType? _selectedType(List<LeaveType> types) {
    if (_leaveTypeId == null) return null;
    try {
      return types.firstWhere((t) => t.id == _leaveTypeId);
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final initial =
        isFrom ? (_fromDate ?? DateTime.now()) : (_toDate ?? _fromDate ?? DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(DateTime.now().year - 1),
      lastDate: DateTime(DateTime.now().year + 2),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _fromDate = picked;
        if (_toDate != null && _toDate!.isBefore(picked)) {
          _toDate = picked;
        }
      } else {
        _toDate = picked;
      }
    });
    _autoSaveDraft();
  }

  Future<void> _pickDocument() async {
    final employeeId = context.read<AuthBloc>().state.user?.employeeId;
    if (employeeId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Employee profile not linked to this account.')),
      );
      return;
    }

    final picked = await pickFileFromDevice(
      imagesOnly: false,
      extensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
    );
    if (picked == null) return;

    setState(() => _uploadingDoc = true);
    try {
      if (!mounted) return;
      final url = await context.read<LeaveRepository>().uploadLeaveDocument(
            employeeId: employeeId,
            bytes: picked.bytes,
            filename: picked.name,
          );
      if (!mounted) return;
      setState(() {
        _documentUrl = url;
        _documentName = picked.name;
      });
      _autoSaveDraft();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _uploadingDoc = false);
    }
  }

  Future<void> _submit(List<LeaveType> types) async {
    if (!_formKey.currentState!.validate()) return;
    if (_leaveTypeId == null || _fromDate == null || _toDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please complete all required fields.')),
      );
      return;
    }
    if (_toDate!.isBefore(_fromDate!)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('To date must be on or after from date.')),
      );
      return;
    }
    if (_isHalfDay && _halfDaySession == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select half-day session.')),
      );
      return;
    }

    final selected = _selectedType(types);
    if (selected?.requiresDocument == true &&
        (_documentUrl == null || _documentUrl!.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Supporting document is required for this leave type.'),
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      await context.read<LeaveRepository>().applyLeave({
        'leaveTypeId': _leaveTypeId,
        'fromDate': formatDateYmd(_fromDate!),
        'toDate': formatDateYmd(_toDate!),
        'isHalfDay': _isHalfDay,
        'halfDaySession': _isHalfDay ? _halfDaySession : null,
        'reason': _reasonController.text.trim(),
        if (_documentUrl != null) 'documentUrl': _documentUrl,
      });
      await FormDraftService.instance.clearDraft('hrms_leave_apply');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Leave application submitted.')),
        );
        context.go('/leave');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LeaveBloc>().state;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        _autoSaveDraft(immediate: true);
      },
      child: Scaffold(
      appBar: AppBar(
        title: const Text('Apply Leave'),
        leading: const AppBackButton(fallbackLocation: '/leave'),
      ),
      body: BlocAsyncBody<List<LeaveType>>(
        status: state.status,
        data: state.leaveTypes,
        emptyMessage: 'No leave types available.',
        onRetry: () => context.read<LeaveBloc>().add(const LeaveRefreshRequested()),
        builder: (types) {
          final applicable = types.where((t) => t.employeeCanApply && t.isActive).toList();
          final selected = _selectedType(applicable);
          final docRequired = selected?.requiresDocument == true;
          final allowHalf = selected?.allowHalfDay ?? true;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: TourTarget(
              id: TourIds.step('hrms.leave', 3),
              child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FormDraftBanner(
                    formId: 'hrms_leave_apply',
                    draftInfo: _draftInfo,
                    onDiscard: _draftInfo != null ? _discardDraft : null,
                  ),
                  NbDropdownButtonFormField<String>(
                    key: ValueKey('leave_type_$_leaveTypeId'),
                    initialValue: _leaveTypeId,
                    decoration: const InputDecoration(
                      labelText: 'Leave type *',
                      border: OutlineInputBorder(),
                    ),
                    items: applicable
                        .map((t) => DropdownMenuItem(value: t.id, child: Text(t.name)))
                        .toList(),
                    onChanged: (v) {
                      setState(() {
                        _leaveTypeId = v;
                        _documentUrl = null;
                        _documentName = null;
                        LeaveType? next;
                        for (final t in applicable) {
                          if (t.id == v) {
                            next = t;
                            break;
                          }
                        }
                        if (next != null && !next.allowHalfDay) {
                          _isHalfDay = false;
                          _halfDaySession = null;
                        }
                      });
                      _autoSaveDraft();
                    },
                    validator: (v) => v == null ? 'Select leave type' : null,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _pickDate(isFrom: true),
                          child: Text(
                            _fromDate == null
                                ? 'From date *'
                                : formatDateYmd(_fromDate!),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _pickDate(isFrom: false),
                          child: Text(
                            _toDate == null ? 'To date *' : formatDateYmd(_toDate!),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (allowHalf)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Half day'),
                      value: _isHalfDay,
                      onChanged: (v) {
                        setState(() {
                          _isHalfDay = v;
                          if (!v) _halfDaySession = null;
                        });
                        _autoSaveDraft();
                      },
                    ),
                  if (_isHalfDay) ...[
                    NbDropdownButtonFormField<String>(
                      key: ValueKey('session_$_halfDaySession'),
                      initialValue: _halfDaySession,
                      decoration: const InputDecoration(
                        labelText: 'Session *',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'MORNING', child: Text('Morning')),
                        DropdownMenuItem(value: 'AFTERNOON', child: Text('Afternoon')),
                      ],
                      onChanged: (v) {
                        setState(() => _halfDaySession = v);
                        _autoSaveDraft();
                      },
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextFormField(
                    controller: _reasonController,
                    decoration: const InputDecoration(
                      labelText: 'Reason *',
                      border: OutlineInputBorder(),
                    ),
                    minLines: 3,
                    maxLines: 5,
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      if (t.length < 5) return 'Reason must be at least 5 characters';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  InputDecorator(
                    decoration: InputDecoration(
                      labelText: docRequired
                          ? 'Supporting document *'
                          : 'Supporting document',
                      border: const OutlineInputBorder(),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _documentName ??
                                (docRequired
                                    ? 'Upload required (PDF/image)'
                                    : 'Optional PDF or image'),
                            style: TextStyle(
                              color: _documentUrl != null
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ),
                        if (_documentUrl != null)
                          TextButton(
                            onPressed: _uploadingDoc || _submitting
                                ? null
                                : () => setState(() {
                                      _documentUrl = null;
                                      _documentName = null;
                                    }),
                            child: const Text('Remove'),
                          ),
                        TextButton(
                          onPressed: _uploadingDoc || _submitting ? null : _pickDocument,
                          child: _uploadingDoc
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Text(_documentUrl == null ? 'Upload' : 'Replace'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _submitting || _uploadingDoc
                        ? null
                        : () => _submit(applicable),
                    child: _submitting
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Submit application'),
                  ),
                ],
              ),
            ),
            ),
          );
        },
      ),
    ),
    );
  }
}
