import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../../core/services/form_draft_service.dart';
import '../../../../core/widgets/form_draft_banner.dart';
import '../../../../core/utils/platform_file_picker.dart';
import '../../../../core/widgets/dropdown_with_add.dart';
import '../../../../core/widgets/nb_form_layout.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../lookups/presentation/lookup_dropdown.dart';
import '../../../org/data/org_repository.dart';
import '../../../org/domain/org_models.dart';
import '../../../org/presentation/widgets/quick_create_org_masters.dart';
import '../../data/project_repository.dart';
import '../../domain/project_models.dart';

class _DocDraft {
  _DocDraft({
    this.id,
    this.typeCode,
    this.name = '',
    this.remarks = '',
    this.fileUrl,
    this.fileName,
    this.mimeType,
    this.fileSize,
  });

  String? id;
  String? typeCode;
  String name;
  String remarks;
  String? fileUrl;
  String? fileName;
  String? mimeType;
  int? fileSize;
  bool uploading = false;
}

class ProjectFormScreen extends StatefulWidget {
  const ProjectFormScreen({super.key, this.projectId});

  final String? projectId;

  @override
  State<ProjectFormScreen> createState() => _ProjectFormScreenState();
}

class _ProjectFormScreenState extends State<ProjectFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _projectId = TextEditingController();
  final _name = TextEditingController();
  final _purchaseCode = TextEditingController();
  final _docSequenceStart = TextEditingController(text: '1');
  final _rera = TextEditingController();
  final _notes = TextEditingController();
  final _projectArea = TextEditingController(text: '0.00');
  final _cost = TextEditingController(text: '0');
  final _address = TextEditingController();
  final _landmark = TextEditingController();
  final _pincode = TextEditingController(text: '0');
  final _plotArea = TextEditingController(text: '0.00');
  final _specNotes = TextEditingController();

  String? _organizationId;
  String? _instituteId;
  String? _categoryCode;
  final _subCategoryCodes = <String>{};
  final _structureCodes = <String>{};
  final _segmentCodes = <String>{};
  DateTime? _completion;
  String? _statusCode = 'ACTIVE';
  int? _ownerEmployeeId;
  String? _areaUnitCode;
  String? _imageUrl;
  bool _imageUploading = false;

  String? _countryCode;
  String? _stateCode;
  String? _cityCode;
  String? _areaCode;

  final _amenitiesCodes = <String>{};
  final _livabilityCodes = <String>{};
  final _bankTieUpCodes = <String>{};
  final _devAuthorityCodes = <String>{};
  final _elecProviderCodes = <String>{};

  final _docs = <_DocDraft>[];
  bool _saving = false;
  bool _hydrated = false;
  FormDraftInfo? _draftInfo;

  List<Organization> _orgs = const [];
  List<Institute> _institutes = const [];
  List<ProjectEmployeeOption> _owners = const [];
  String? _ownersError;
  bool _loadingInitial = true;
  bool _reloadingOwners = false;

  bool get _isEdit => widget.projectId != null;

  @override
  void initState() {
    super.initState();
    _setupAutoSaveListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadInitialData());
  }

  void _setupAutoSaveListeners() {
    _projectId.addListener(_autoSaveDraft);
    _name.addListener(_autoSaveDraft);
    _rera.addListener(_autoSaveDraft);
    _notes.addListener(_autoSaveDraft);
    _projectArea.addListener(_autoSaveDraft);
    _cost.addListener(_autoSaveDraft);
    _address.addListener(_autoSaveDraft);
    _landmark.addListener(_autoSaveDraft);
    _pincode.addListener(_autoSaveDraft);
    _plotArea.addListener(_autoSaveDraft);
    _specNotes.addListener(_autoSaveDraft);
  }

  void _autoSaveDraft({bool immediate = false}) {
    if (_saving || _loadingInitial) return;
    final data = {
      'projectNo': _projectId.text.trim(),
      'name': _name.text.trim(),
      'purchaseCode': _purchaseCode.text.trim().toUpperCase(),
      'docSequenceStart': int.tryParse(_docSequenceStart.text.trim()) ?? 1,
      'organizationId': _organizationId,
      'instituteId': _instituteId,
      'categoryCode': _categoryCode,
      'subCategoryCodes': _subCategoryCodes.toList(),
      'structureCodes': _structureCodes.toList(),
      'segmentCodes': _segmentCodes.toList(),
      'reraNo': _rera.text.trim(),
      'expectedCompletionDate': _completion?.toIso8601String(),
      'notes': _notes.text.trim(),
      'statusCode': _statusCode,
      'ownerEmployeeId': _ownerEmployeeId,
      'totalProjectArea': _projectArea.text.trim(),
      'areaUnitCode': _areaUnitCode,
      'estimatedCost': _cost.text.trim(),
      'address': _address.text.trim(),
      'landmark': _landmark.text.trim(),
      'pincode': _pincode.text.trim(),
      'plotArea': _plotArea.text.trim(),
      'countryCode': _countryCode,
      'stateCode': _stateCode,
      'cityCode': _cityCode,
      'areaCode': _areaCode,
      'amenitiesCodes': _amenitiesCodes.toList(),
      'livabilityCodes': _livabilityCodes.toList(),
      'bankTieUpCodes': _bankTieUpCodes.toList(),
      'devAuthorityCodes': _devAuthorityCodes.toList(),
      'elecProviderCodes': _elecProviderCodes.toList(),
      'specNotes': _specNotes.text.trim(),
    };
    FormDraftService.instance.autoSave(
      formId: 'erp_project',
      entityId: widget.projectId,
      data: data,
      immediate: immediate,
    );
  }

  Future<void> _restoreDraftIfAny() async {
    if (_isEdit) return;
    final draft = await FormDraftService.instance.loadDraftInfo('erp_project');
    if (draft != null && mounted) {
      setState(() {
        _draftInfo = draft;
        final d = draft.data;
        if ((d['projectNo'] as String?)?.isNotEmpty == true) _projectId.text = d['projectNo'];
        if ((d['name'] as String?)?.isNotEmpty == true) _name.text = d['name'];
        if ((d['purchaseCode'] as String?)?.isNotEmpty == true) {
          _purchaseCode.text = d['purchaseCode'].toString();
        }
        if (d['docSequenceStart'] != null) {
          _docSequenceStart.text = '${d['docSequenceStart']}';
        }
        if (d['organizationId'] != null) _organizationId = d['organizationId'];
        if (d['instituteId'] != null) _instituteId = d['instituteId'];
        if (d['categoryCode'] != null) _categoryCode = d['categoryCode'];
        if (d['subCategoryCodes'] is List) {
          _subCategoryCodes
            ..clear()
            ..addAll((d['subCategoryCodes'] as List).map((e) => e.toString()));
        }
        if (d['structureCodes'] is List) {
          _structureCodes
            ..clear()
            ..addAll((d['structureCodes'] as List).map((e) => e.toString()));
        }
        if (d['segmentCodes'] is List) {
          _segmentCodes
            ..clear()
            ..addAll((d['segmentCodes'] as List).map((e) => e.toString()));
        }
        if ((d['reraNo'] as String?)?.isNotEmpty == true) _rera.text = d['reraNo'];
        if (d['expectedCompletionDate'] != null) {
          _completion = DateTime.tryParse(d['expectedCompletionDate'].toString());
        }
        if ((d['notes'] as String?)?.isNotEmpty == true) _notes.text = d['notes'];
        if (d['statusCode'] != null) _statusCode = d['statusCode'];
        if (d['ownerEmployeeId'] != null) _ownerEmployeeId = d['ownerEmployeeId'] as int?;
        if ((d['totalProjectArea'] as String?)?.isNotEmpty == true) _projectArea.text = d['totalProjectArea'];
        if (d['areaUnitCode'] != null) _areaUnitCode = d['areaUnitCode'];
        if ((d['estimatedCost'] as String?)?.isNotEmpty == true) _cost.text = d['estimatedCost'];
        if ((d['address'] as String?)?.isNotEmpty == true) _address.text = d['address'];
        if ((d['landmark'] as String?)?.isNotEmpty == true) _landmark.text = d['landmark'];
        if ((d['pincode'] as String?)?.isNotEmpty == true) _pincode.text = d['pincode'];
        if ((d['plotArea'] as String?)?.isNotEmpty == true) _plotArea.text = d['plotArea'];
        if (d['countryCode'] != null) _countryCode = d['countryCode'];
        if (d['stateCode'] != null) _stateCode = d['stateCode'];
        if (d['cityCode'] != null) _cityCode = d['cityCode'];
        if (d['areaCode'] != null) _areaCode = d['areaCode'];
        if (d['amenitiesCodes'] is List) {
          _amenitiesCodes
            ..clear()
            ..addAll((d['amenitiesCodes'] as List).map((e) => e.toString()));
        }
        if (d['livabilityCodes'] is List) {
          _livabilityCodes
            ..clear()
            ..addAll((d['livabilityCodes'] as List).map((e) => e.toString()));
        }
        if (d['bankTieUpCodes'] is List) {
          _bankTieUpCodes
            ..clear()
            ..addAll((d['bankTieUpCodes'] as List).map((e) => e.toString()));
        }
        if (d['devAuthorityCodes'] is List) {
          _devAuthorityCodes
            ..clear()
            ..addAll((d['devAuthorityCodes'] as List).map((e) => e.toString()));
        }
        if (d['elecProviderCodes'] is List) {
          _elecProviderCodes
            ..clear()
            ..addAll((d['elecProviderCodes'] as List).map((e) => e.toString()));
        }
        if ((d['specNotes'] as String?)?.isNotEmpty == true) _specNotes.text = d['specNotes'];
      });
    }
  }

  void _discardDraft() {
    FormDraftService.instance.clearDraft('erp_project', entityId: widget.projectId);
    setState(() {
      _draftInfo = null;
      _projectId.clear();
      _name.clear();
      _rera.clear();
      _notes.clear();
      _projectArea.text = '0.00';
      _cost.text = '0';
      _address.clear();
      _landmark.clear();
      _pincode.text = '0';
      _plotArea.text = '0.00';
      _specNotes.clear();
      _subCategoryCodes.clear();
      _structureCodes.clear();
      _segmentCodes.clear();
      _amenitiesCodes.clear();
      _livabilityCodes.clear();
      _bankTieUpCodes.clear();
      _devAuthorityCodes.clear();
      _elecProviderCodes.clear();
      _completion = null;
    });
  }

  void _ensureOwnerInList(List<ProjectEmployeeOption> owners, {int? preferId, String? preferName}) {
    if (preferId == null || preferId <= 0) return;
    if (owners.any((o) => o.id == preferId)) return;
    owners.add(
      ProjectEmployeeOption(
        id: preferId,
        fullName: (preferName != null && preferName.trim().isNotEmpty)
            ? preferName.trim()
            : 'Employee #$preferId',
      ),
    );
  }

  Future<void> _reloadOwners() async {
    if (_reloadingOwners) return;
    setState(() {
      _reloadingOwners = true;
      _ownersError = null;
    });
    try {
      final projectRepo = context.read<ProjectRepository>();
      final authUser = context.read<AuthBloc>().state.user;
      final owners = List<ProjectEmployeeOption>.from(await projectRepo.listEmployees());
      _ensureOwnerInList(
        owners,
        preferId: _ownerEmployeeId ?? authUser?.employeeId,
        preferName: authUser?.name,
      );
      owners.sort((a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
      if (!mounted) return;
      setState(() {
        _owners = owners;
        _ownersError = owners.isEmpty ? 'No active employees found for Project Owner' : null;
        if (!_isEdit && _ownerEmployeeId == null && authUser?.employeeId != null) {
          _ownerEmployeeId = authUser!.employeeId;
        }
        _reloadingOwners = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ownersError = '$e';
        _reloadingOwners = false;
      });
    }
  }

  Future<void> _loadInitialData() async {
    try {
      final projectRepo = context.read<ProjectRepository>();
      final orgRepo = context.read<OrgRepository>();
      final authUser = context.read<AuthBloc>().state.user;

      final orgsFuture = orgRepo.listActiveOrganizations().catchError((e) {
        debugPrint('Failed to load active organizations: $e');
        return <Organization>[];
      });
      final institutesFuture = orgRepo.listActiveInstitutes().catchError((e) {
        debugPrint('Failed to load active institutes: $e');
        return <Institute>[];
      });
      List<ProjectEmployeeOption> owners = const [];
      String? ownersError;
      try {
        owners = await projectRepo.listEmployees();
      } catch (e) {
        debugPrint('Failed to load project owners: $e');
        ownersError = '$e';
      }

      final nextOrProject = _isEdit
          ? await projectRepo.getById(widget.projectId!)
          : await projectRepo.nextNumber().catchError((e) {
              debugPrint('Failed to get next number: $e');
              return (projectNo: 1, displayId: '0001');
            });

      final orgs = await orgsFuture;
      final institutes = await institutesFuture;
      final mutableOwners = List<ProjectEmployeeOption>.from(owners);

      if (!mounted) return;
      setState(() {
        _orgs = orgs;
        _institutes = institutes;
        if (_isEdit) {
          _hydrate(nextOrProject as ErpProject);
          _ensureOwnerInList(
            mutableOwners,
            preferId: _ownerEmployeeId,
          );
        } else {
          final next = nextOrProject as ({int projectNo, String displayId});
          _projectId.text = next.displayId;
          if (_organizationId == null && _orgs.isNotEmpty) {
            _organizationId = _orgs.first.id;
          }
          if (_ownerEmployeeId == null && authUser?.employeeId != null) {
            _ownerEmployeeId = authUser!.employeeId;
          }
          _ensureOwnerInList(
            mutableOwners,
            preferId: _ownerEmployeeId,
            preferName: authUser?.name,
          );
        }
        mutableOwners.sort(
          (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
        );
        _owners = mutableOwners;
        _ownersError = mutableOwners.isEmpty
            ? (ownersError ?? 'No active employees found for Project Owner')
            : null;
        _loadingInitial = false;
      });
      await _restoreDraftIfAny();
    } catch (e) {
      if (mounted) {
        setState(() => _loadingInitial = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load project details: $e')),
        );
      }
    }
  }

  @override
  void dispose() {
    _autoSaveDraft(immediate: true);
    _projectId.dispose();
    _name.dispose();
    _purchaseCode.dispose();
    _docSequenceStart.dispose();
    _rera.dispose();
    _notes.dispose();
    _projectArea.dispose();
    _cost.dispose();
    _address.dispose();
    _landmark.dispose();
    _pincode.dispose();
    _plotArea.dispose();
    _specNotes.dispose();
    super.dispose();
  }

  void _hydrate(ErpProject p) {
    if (_hydrated) return;
    _hydrated = true;
    _projectId.text = p.displayId;
    _name.text = p.name;
    _purchaseCode.text = p.purchaseCode ?? '';
    _docSequenceStart.text = p.docSequenceStart.toString();
    _organizationId = p.organizationId;
    _instituteId = p.instituteId;
    _categoryCode = p.categoryCode;
    _subCategoryCodes
      ..clear()
      ..addAll((p.subCategoryCode ?? '')
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty));
    _structureCodes
      ..clear()
      ..addAll((p.structureCode ?? '')
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty));
    _segmentCodes
      ..clear()
      ..addAll((p.segmentCode ?? '')
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty));
    _rera.text = p.reraNo ?? '';
    _completion = p.expectedCompletionDate;
    _notes.text = p.notes ?? '';
    _statusCode = p.statusCode ?? 'ACTIVE';
    _ownerEmployeeId = p.ownerEmployeeId;
    _projectArea.text = (p.totalProjectArea ?? 0).toStringAsFixed(2);
    _areaUnitCode = p.areaUnitCode;
    _cost.text = (p.estimatedCost ?? 0).toStringAsFixed(0);
    _imageUrl = p.imageUrl;
    _address.text = p.address ?? '';
    _landmark.text = p.landmark ?? '';
    _countryCode = p.countryCode;
    _stateCode = p.stateCode;
    _cityCode = p.cityCode;
    _areaCode = p.areaCode;
    _pincode.text = p.pincode ?? '0';
    _plotArea.text = (p.totalPlotArea ?? 0).toStringAsFixed(2);
    _amenitiesCodes
      ..clear()
      ..addAll(p.amenitiesCodes);
    _livabilityCodes
      ..clear()
      ..addAll(p.livabilityCode?.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty) ?? const []);
    _bankTieUpCodes
      ..clear()
      ..addAll(p.bankTieUpCode?.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty) ?? const []);
    _devAuthorityCodes
      ..clear()
      ..addAll(p.developmentAuthorityCode?.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty) ?? const []);
    _elecProviderCodes
      ..clear()
      ..addAll(p.electricityProviderCode?.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty) ?? const []);
    _specNotes.text = p.specNotes ?? '';
    _docs
      ..clear()
      ..addAll(
        p.documents.map(
          (d) => _DocDraft(
            id: d.id,
            typeCode: d.typeCode,
            name: d.name,
            remarks: d.remarks ?? '',
            fileUrl: d.fileUrl,
            fileName: d.fileName,
            mimeType: d.mimeType,
            fileSize: d.fileSize,
          ),
        ),
      );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _completion ?? DateTime.now().add(const Duration(days: 365)),
      firstDate: DateTime(DateTime.now().year - 1),
      lastDate: DateTime(DateTime.now().year + 20),
    );
    if (picked != null) setState(() => _completion = picked);
  }

  Future<void> _uploadImage() async {
    final projectRepo = context.read<ProjectRepository>();
    final picked = await pickFileFromDevice(imagesOnly: true);
    if (picked == null || !mounted) return;
    setState(() => _imageUploading = true);
    try {
      final uploaded = await projectRepo.uploadFile(
            bytes: picked.bytes,
            filename: picked.name,
            folder: 'erp/projects/images',
          );
      if (!mounted) return;
      setState(() {
        _imageUrl = uploaded.url;
        _imageUploading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _imageUploading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _uploadDoc(_DocDraft row) async {
    final projectRepo = context.read<ProjectRepository>();
    final picked = await pickFileFromDevice(
      imagesOnly: false,
      extensions: const ['pdf', 'png', 'jpg', 'jpeg', 'doc', 'docx'],
    );
    if (picked == null || !mounted) return;
    setState(() => row.uploading = true);
    try {
      final uploaded = await projectRepo.uploadFile(
            bytes: picked.bytes,
            filename: picked.name,
            folder: 'erp/projects/docs',
          );
      if (!mounted) return;
      setState(() {
        row.fileUrl = uploaded.url;
        row.fileName = uploaded.fileName ?? picked.name;
        row.mimeType = uploaded.mimeType;
        row.fileSize = uploaded.fileSize;
        if (row.name.trim().isEmpty) row.name = picked.name;
        row.uploading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => row.uploading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_isEdit) {
      final projectNo = int.tryParse(_projectId.text.trim());
      if (projectNo == null || projectNo < 1) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid Project ID')),
        );
        return;
      }
    }
    if (_completion == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Expected completion date is required')),
      );
      return;
    }
    if (_subCategoryCodes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('At least one Project Sub Category is required')),
      );
      return;
    }
    if (_structureCodes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('At least one Project Structure is required')),
      );
      return;
    }
    if (_devAuthorityCodes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('At least one Development authority is required')),
      );
      return;
    }
    if (_elecProviderCodes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('At least one Electricity provider is required')),
      );
      return;
    }
    setState(() => _saving = true);
    final projectNo = int.tryParse(_projectId.text.trim());
    final body = {
      if (!_isEdit && projectNo != null) 'projectNo': projectNo,
      'name': _name.text.trim(),
      'purchaseCode': _purchaseCode.text.trim().toUpperCase(),
      'docSequenceStart': () {
        final n = int.tryParse(_docSequenceStart.text.trim()) ?? 1;
        return n < 1 ? 1 : (n > 9999 ? 9999 : n);
      }(),
      'organizationId': _organizationId,
      'instituteId': _instituteId,
      'categoryCode': _categoryCode,
      'subCategoryCode': _subCategoryCodes.join(','),
      'subCategoryCodes': _subCategoryCodes.toList(),
      'structureCode': _structureCodes.join(','),
      'structureCodes': _structureCodes.toList(),
      'segmentCode': _segmentCodes.join(','),
      'segmentCodes': _segmentCodes.toList(),
      'reraNo': _rera.text.trim(),
      'expectedCompletionDate':
          '${_completion!.year.toString().padLeft(4, '0')}-${_completion!.month.toString().padLeft(2, '0')}-${_completion!.day.toString().padLeft(2, '0')}',
      'notes': _notes.text.trim(),
      'statusCode': _statusCode,
      'ownerEmployeeId': _ownerEmployeeId,
      'totalProjectArea': double.tryParse(_projectArea.text) ?? 0,
      'areaUnitCode': _areaUnitCode,
      'estimatedCost': double.tryParse(_cost.text) ?? 0,
      'imageUrl': _imageUrl,
      'address': _address.text.trim(),
      'landmark': _landmark.text.trim(),
      'countryCode': _countryCode,
      'stateCode': _stateCode,
      'cityCode': _cityCode,
      'areaCode': _areaCode,
      'pincode': _pincode.text.trim(),
      'totalPlotArea': double.tryParse(_plotArea.text) ?? 0,
      'amenitiesCodes': _amenitiesCodes.toList(),
      'livabilityCode': _livabilityCodes.join(','),
      'livabilityCodes': _livabilityCodes.toList(),
      'bankTieUpCode': _bankTieUpCodes.join(','),
      'bankTieUpCodes': _bankTieUpCodes.toList(),
      'developmentAuthorityCode': _devAuthorityCodes.join(','),
      'developmentAuthorityCodes': _devAuthorityCodes.toList(),
      'electricityProviderCode': _elecProviderCodes.join(','),
      'electricityProviderCodes': _elecProviderCodes.toList(),
      'specNotes': _specNotes.text.trim(),
      'documents': _docs
          .where((d) => d.fileUrl != null && d.fileUrl!.isNotEmpty)
          .map(
            (d) => {
              if (d.id != null) 'id': d.id,
              'typeCode': d.typeCode,
              'name': d.name.trim().isEmpty ? (d.fileName ?? 'Document') : d.name.trim(),
              'remarks': d.remarks.trim(),
              'fileUrl': d.fileUrl,
              'fileName': d.fileName,
              'mimeType': d.mimeType,
              'fileSize': d.fileSize,
            },
          )
          .toList(),
    };
    try {
      final repo = context.read<ProjectRepository>();
      if (_isEdit) {
        await repo.update(widget.projectId!, body);
      } else {
        await repo.create(body);
      }
      await FormDraftService.instance.clearDraft('erp_project', entityId: widget.projectId);
      if (!mounted) return;
      context.go('/erp/projects');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _dec(String label, {bool required = false, String? hint}) {
    return InputDecoration(
      labelText: required ? '$label *' : label,
      hintText: hint,
      border: const OutlineInputBorder(),
      isDense: true,
    );
  }

  Widget _fieldGrid(List<Widget> fields) {
    return NbFormGrid(
      maxColumns: 3,
      minColumnWidth: 240,
      children: fields,
    );
  }

  Widget _stringDropdown({
    required String label,
    required String? value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
    bool required = false,
    String? hint,
  }) {
    final valid = items.any((i) => i.value == value);
    return NbDropdownButtonFormField<String>(
      key: ValueKey('$label-$value-${items.length}'),
      isExpanded: true,
      initialValue: valid ? value : null,
      decoration: _dec(label, required: required, hint: items.isEmpty ? 'No $label found' : hint),
      hint: hint != null ? Text(items.isEmpty ? 'No $label found' : hint, overflow: TextOverflow.ellipsis) : null,
      items: items.isEmpty
          ? [
              DropdownMenuItem<String>(
                value: '__EMPTY__',
                enabled: false,
                child: Text('No $label found', style: const TextStyle(color: Colors.grey)),
              )
            ]
          : items,
      onChanged: items.isEmpty
          ? null
          : (v) {
              onChanged(v);
              _autoSaveDraft();
            },
      validator: required ? (v) => (v == null || v == '__EMPTY__') ? 'Required' : null : null,
    );
  }

  Widget _card(String title, List<Widget> children, {Widget? fullWidth}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? const Color(0xFFC5A059).withValues(alpha: 0.15)
              : const Color(0xFFCFD8DC),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 14),
          _fieldGrid(children),
          if (fullWidth != null) ...[
            const SizedBox(height: 12),
            fullWidth,
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_loadingInitial) {
      return Scaffold(
        backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
        appBar: AppBar(
          backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
          elevation: 0,
          title: Text(_isEdit ? 'Edit Project' : 'Add Projects'),
          leading: const AppBackButton(fallbackLocation: '/erp/projects'),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final orgs = _orgs;
    final institutes = _institutes;
    final owners = _owners;
    final filteredInstitutes = _organizationId == null
        ? institutes
        : institutes
            .where(
              (i) =>
                  i.parentOrganizationId == _organizationId ||
                  i.parentOrganizationId == null,
            )
            .toList();

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        _autoSaveDraft(immediate: true);
      },
      child: Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
        elevation: 0,
        title: Text(_isEdit ? 'Edit Project' : 'Add Projects'),
        leading: const AppBackButton(fallbackLocation: '/erp/projects'),
        actions: [
          if (_isEdit)
            IconButton(
              tooltip: 'Manage structure',
              onPressed: () => context.go('/erp/structure/${widget.projectId}'),
              icon: const Icon(Icons.account_tree_outlined),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save'),
            ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: NbFormBody(
          maxWidth: 1100,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            FormDraftBanner(
              formId: 'erp_project',
              entityId: widget.projectId,
              draftInfo: _draftInfo,
              onDiscard: _draftInfo != null ? _discardDraft : null,
            ),
            _card(
              'Project Basic Details',
              [
                TextFormField(
                  controller: _projectId,
                  readOnly: _isEdit,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: _dec('Project ID', required: !_isEdit, hint: 'e.g. 0008'),
                  validator: (v) {
                    if (_isEdit) return null;
                    if (v == null || v.trim().isEmpty) return 'Required';
                    if (int.tryParse(v.trim()) == null || int.parse(v.trim()) < 1) {
                      return 'Enter a valid number';
                    }
                    return null;
                  },
                ),
                TextFormField(
                  controller: _name,
                  decoration: _dec('Project Name', required: true),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                  onChanged: (v) {
                    if (_isEdit) return;
                    if (_purchaseCode.text.trim().isNotEmpty) return;
                    final parts = v
                        .trim()
                        .replaceAll(RegExp(r'[^A-Za-z0-9\s]'), ' ')
                        .split(RegExp(r'\s+'))
                        .where((p) => p.isNotEmpty)
                        .toList();
                    if (parts.isEmpty) return;
                    final code = parts.length == 1
                        ? parts.first.toUpperCase().substring(0, parts.first.length.clamp(0, 6))
                        : parts
                            .map((p) => p.length <= 2 ? p.toUpperCase() : p[0].toUpperCase())
                            .join();
                    _purchaseCode.text = code.substring(0, code.length.clamp(0, 12));
                  },
                ),
                TextFormField(
                  controller: _purchaseCode,
                  textCapitalization: TextCapitalization.characters,
                  decoration: _dec(
                    'Purchase Code',
                    required: true,
                    hint: 'e.g. NBLT — used in PR/PO numbers',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required for PR/PO numbering' : null,
                ),
                TextFormField(
                  controller: _docSequenceStart,
                  keyboardType: TextInputType.number,
                  decoration: _dec(
                    'Start PR/PO number from',
                    hint: 'e.g. 1001 — first #### for this project each FY',
                  ),
                  validator: (v) {
                    final n = int.tryParse((v ?? '').trim());
                    if (n == null || n < 1 || n > 9999) return 'Enter 1–9999';
                    return null;
                  },
                ),
                dropdownWithAddButton(
                  tooltip: 'Add organization',
                  onAdd: () async {
                    final created = await showQuickCreateOrganizationDialog(context);
                    if (created == null || !mounted) return;
                    setState(() {
                      _orgs = [..._orgs, created];
                      _organizationId = created.id;
                      _instituteId = null;
                    });
                  },
                  child: _stringDropdown(
                    label: 'Organization',
                    value: orgs.any((o) => o.id == _organizationId) ? _organizationId : null,
                    hint: 'Select Organization',
                    required: true,
                    items: orgs
                        .map(
                          (o) => DropdownMenuItem(
                            value: o.id,
                            child: Text(o.name, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() {
                      _organizationId = v;
                      _instituteId = null;
                    }),
                  ),
                ),
                dropdownWithAddButton(
                  tooltip: 'Add Subsidiary Company',
                  onAdd: () async {
                    final created = await showQuickCreateInstituteDialog(
                      context,
                      preselectedParentOrgId: _organizationId,
                    );
                    if (created == null || !mounted) return;
                    setState(() {
                      _institutes = [..._institutes, created];
                      _instituteId = created.id;
                      if (created.parentOrganizationId != null) {
                        _organizationId = created.parentOrganizationId;
                      }
                    });
                  },
                  child: _stringDropdown(
                    label: 'Sub Organization',
                    value: filteredInstitutes.any((i) => i.id == _instituteId)
                        ? _instituteId
                        : null,
                    hint: 'Select Sub Organization',
                    required: true,
                    items: filteredInstitutes
                        .map(
                          (i) => DropdownMenuItem(
                            value: i.id,
                            child: Text(i.name, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _instituteId = v),
                  ),
                ),
                lookupDropdown(
                  context: context,
                  category: 'PROJECT_CATEGORY',
                  label: 'Project Category',
                  value: _categoryCode,
                  required: true,
                  onChanged: (v) => setState(() => _categoryCode = v),
                ),
                lookupCheckboxGroup(
                  context: context,
                  category: 'PROJECT_SUB_CATEGORY',
                  label: 'Project Sub Category',
                  selected: _subCategoryCodes,
                  required: true,
                  onChanged: (v) => setState(() {
                    _subCategoryCodes
                      ..clear()
                      ..addAll(v);
                  }),
                ),
                lookupCheckboxGroup(
                  context: context,
                  category: 'PROJECT_STRUCTURE',
                  label: 'Project Structure',
                  selected: _structureCodes,
                  required: true,
                  onChanged: (v) => setState(() {
                    _structureCodes
                      ..clear()
                      ..addAll(v);
                  }),
                ),
                lookupCheckboxGroup(
                  context: context,
                  category: 'PROJECT_SEGMENT',
                  label: 'Project Segment',
                  selected: _segmentCodes,
                  onChanged: (v) => setState(() {
                    _segmentCodes
                      ..clear()
                      ..addAll(v);
                  }),
                ),
                TextFormField(
                  controller: _rera,
                  decoration: _dec('RERA No.', required: true),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(4),
                  child: InputDecorator(
                    decoration: _dec('Expected Completion Date', required: true),
                    child: Text(
                      _completion == null
                          ? 'Select date'
                          : '${_completion!.day.toString().padLeft(2, '0')} / ${_completion!.month.toString().padLeft(2, '0')} / ${_completion!.year}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                lookupDropdown(
                  context: context,
                  category: 'PROJECT_STATUS',
                  label: 'Status',
                  value: _statusCode,
                  required: true,
                  onChanged: (v) => setState(() => _statusCode = v),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NbDropdownButtonFormField<int>(
                      key: ValueKey('owner-$_ownerEmployeeId-${owners.length}'),
                      isExpanded: true,
                      initialValue:
                          owners.any((o) => o.id == _ownerEmployeeId) ? _ownerEmployeeId : null,
                      decoration: _dec(
                        'Project Owner',
                        required: true,
                        hint: owners.isEmpty ? 'No owners loaded' : null,
                      ),
                      hint: Text(
                        owners.isEmpty ? 'No owners loaded' : 'Select Owner',
                        overflow: TextOverflow.ellipsis,
                      ),
                      items: owners.isEmpty
                          ? const [
                              DropdownMenuItem<int>(
                                value: -1,
                                enabled: false,
                                child: Text(
                                  'No owners loaded',
                                  style: TextStyle(color: Colors.grey),
                                ),
                              ),
                            ]
                          : owners
                              .map(
                                (o) => DropdownMenuItem(
                                  value: o.id,
                                  child: Text(
                                    '#${o.id} ${o.fullName}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                      onChanged: owners.isEmpty
                          ? null
                          : (v) => setState(() => _ownerEmployeeId = v),
                      validator: (v) =>
                          (v == null || v <= 0) ? 'Required' : null,
                    ),
                    if (_ownersError != null || owners.isEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _ownersError ?? 'Could not load project owners',
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _reloadingOwners ? null : _reloadOwners,
                            icon: _reloadingOwners
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.refresh, size: 16),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
                TextFormField(
                  controller: _projectArea,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: _dec('Total Project Area'),
                ),
                lookupNullableDropdown(
                  context: context,
                  category: 'PROJECT_AREA_UNIT',
                  label: 'Area Unit',
                  value: _areaUnitCode,
                  onChanged: (v) => setState(() => _areaUnitCode = v),
                ),
                TextFormField(
                  controller: _cost,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: _dec('Estimated Project Cost'),
                ),
              ],
              fullWidth: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _notes,
                    maxLines: 3,
                    decoration: _dec('Notes', hint: 'Enter Notes'),
                  ),
                  const SizedBox(height: 12),
                  _imageBox(),
                ],
              ),
            ),
            _card('Location', [
              TextFormField(
                controller: _address,
                maxLines: 3,
                decoration: _dec('Address', required: true, hint: 'Enter Address'),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              TextFormField(
                controller: _landmark,
                decoration: _dec('Landmark', hint: 'Enter Landmark'),
              ),
              lookupDropdown(
                context: context,
                category: 'PROJECT_COUNTRY',
                label: 'Country',
                value: _countryCode,
                required: true,
                onChanged: (v) => setState(() => _countryCode = v),
              ),
              lookupDropdown(
                context: context,
                category: 'PROJECT_STATE',
                label: 'State',
                value: _stateCode,
                required: true,
                parentCategory: 'PROJECT_COUNTRY',
                parentCode: _countryCode,
                parentLabel: _countryCode,
                onChanged: (v) => setState(() => _stateCode = v),
              ),
              lookupDropdown(
                context: context,
                category: 'PROJECT_CITY',
                label: 'City',
                value: _cityCode,
                required: true,
                parentCategory: 'PROJECT_STATE',
                parentCode: _stateCode,
                parentLabel: _stateCode,
                onChanged: (v) => setState(() => _cityCode = v),
              ),
              lookupDropdown(
                context: context,
                category: 'PROJECT_LOCATION_AREA',
                label: 'Area',
                value: _areaCode,
                required: true,
                parentCategory: 'PROJECT_CITY',
                parentCode: _cityCode,
                parentLabel: _cityCode,
                onChanged: (v) => setState(() => _areaCode = v),
              ),
              TextFormField(
                controller: _pincode,
                keyboardType: TextInputType.number,
                decoration: _dec('Pincode', required: true),
                validator: (v) => (v == null || v.trim().isEmpty || v.trim() == '0')
                    ? 'Required'
                    : null,
              ),
            ]),
            _card(
              'Specification',
              [
                TextFormField(
                  controller: _plotArea,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: _dec('Total Plot Area'),
                ),
                lookupNullableDropdown(
                  context: context,
                  category: 'PROJECT_AREA_UNIT',
                  label: 'Plot Area Unit',
                  value: _areaUnitCode,
                  onChanged: (v) => setState(() => _areaUnitCode = v),
                ),
              ],
              fullWidth: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  lookupMultiCheckbox(
                    context: context,
                    category: 'PROJECT_LIVABILITY',
                    label: 'Livability',
                    selected: _livabilityCodes,
                    onChanged: (v) => setState(() {
                      _livabilityCodes
                        ..clear()
                        ..addAll(v);
                    }),
                  ),
                  const SizedBox(height: 12),
                  lookupMultiCheckbox(
                    context: context,
                    category: 'PROJECT_BANK_TIE_UP',
                    label: 'Bank Tie-Ups for Customer Loan',
                    selected: _bankTieUpCodes,
                    onChanged: (v) => setState(() {
                      _bankTieUpCodes
                        ..clear()
                        ..addAll(v);
                    }),
                  ),
                  const SizedBox(height: 12),
                  lookupMultiCheckbox(
                    context: context,
                    category: 'PROJECT_DEV_AUTHORITY',
                    label: 'Development Authority *',
                    selected: _devAuthorityCodes,
                    onChanged: (v) => setState(() {
                      _devAuthorityCodes
                        ..clear()
                        ..addAll(v);
                    }),
                  ),
                  const SizedBox(height: 12),
                  lookupMultiCheckbox(
                    context: context,
                    category: 'PROJECT_ELEC_PROVIDER',
                    label: 'Electricity Provider *',
                    selected: _elecProviderCodes,
                    onChanged: (v) => setState(() {
                      _elecProviderCodes
                        ..clear()
                        ..addAll(v);
                    }),
                  ),
                  const SizedBox(height: 12),
                  lookupMultiCheckbox(
                    context: context,
                    category: 'PROJECT_AMENITY',
                    label: 'Amenities',
                    selected: _amenitiesCodes,
                    onChanged: (v) => setState(() {
                      _amenitiesCodes
                        ..clear()
                        ..addAll(v);
                    }),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _specNotes,
                    maxLines: 3,
                    decoration: _dec('Notes', hint: 'Enter Notes'),
                  ),
                ],
              ),
            ),
            _documentsCard(),
          ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _imageBox() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Upload Image', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          InkWell(
            onTap: _imageUploading ? null : _uploadImage,
            child: Container(
              width: double.infinity,
              height: 140,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF90CAF9), style: BorderStyle.solid),
                color: const Color(0xFFF5F9FF),
              ),
              child: _imageUploading
                  ? const CircularProgressIndicator()
                  : _imageUrl != null
                      ? Text(_imageUrl!, maxLines: 2, overflow: TextOverflow.ellipsis)
                      : const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.cloud_upload_outlined, color: Color(0xFF42A5F5)),
                            SizedBox(height: 6),
                            Text('Drag and drop a file here or click'),
                          ],
                        ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _documentsCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? const Color(0xFFC5A059).withValues(alpha: 0.15)
              : const Color(0xFFCFD8DC),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Document Detail', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ),
              FilledButton.icon(
                onPressed: () => setState(() => _docs.add(_DocDraft())),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add Row'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_docs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('No data available in table')),
            )
          else
            Column(
              children: [
                for (var i = 0; i < _docs.length; i++) _docRow(i),
              ],
            ),
        ],
      ),
    );
  }

  Widget _docRow(int index) {
    final row = _docs[index];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth;
          final cols = maxW >= 900 ? 5 : maxW >= 600 ? 3 : 1;
          const gap = 8.0;
          final cellW = (maxW - 36 - gap * (cols - 1)) / cols;
          return Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: gap,
            runSpacing: gap,
            children: [
              SizedBox(
                width: 28,
                child: Text('${index + 1}', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              SizedBox(
                width: cellW,
                child: InkWell(
                  onTap: row.uploading ? null : () => _uploadDoc(row),
                  child: InputDecorator(
                    decoration: _dec('Upload'),
                    child: row.uploading
                        ? const LinearProgressIndicator()
                        : Text(
                            row.fileName ?? row.fileUrl ?? 'Drag and drop a file here or click',
                            overflow: TextOverflow.ellipsis,
                          ),
                  ),
                ),
              ),
              SizedBox(
                width: cellW,
                child: lookupNullableDropdown(
                  context: context,
                  category: 'PROJECT_DOCUMENT_TYPE',
                  label: 'Type',
                  value: row.typeCode,
                  onChanged: (v) => setState(() => row.typeCode = v),
                ),
              ),
              SizedBox(
                width: cellW,
                child: TextFormField(
                  initialValue: row.name,
                  decoration: _dec('Name').copyWith(hintText: 'Document Name'),
                  onChanged: (v) => row.name = v,
                ),
              ),
              SizedBox(
                width: cellW,
                child: TextFormField(
                  initialValue: row.remarks,
                  decoration: _dec('Remarks').copyWith(hintText: 'Document Remarks'),
                  onChanged: (v) => row.remarks = v,
                ),
              ),
              IconButton(
                tooltip: 'Delete',
                onPressed: () => setState(() => _docs.removeAt(index)),
                icon: const Icon(Icons.delete_outline, color: Color(0xFFEF4444)),
              ),
            ],
          );
        },
      ),
    );
  }
}
