import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../../core/services/form_draft_service.dart';
import '../../../../core/widgets/form_draft_banner.dart';
import '../../../../core/utils/platform_file_picker.dart';
import '../../../../core/widgets/mobile_input_formatter.dart';
import '../../../lookups/domain/lookup_models.dart';
import '../../../lookups/presentation/lookup_dropdown.dart';
import '../../data/work_order_repository.dart';
import '../../domain/contractor_lookup_keys.dart';
import '../../domain/work_order_models.dart';
import '../bloc/erp_work_orders_bloc.dart';

class ContractorFormScreen extends StatefulWidget {
  const ContractorFormScreen({super.key, this.id});

  final String? id;
  bool get isEdit => id != null && id!.isNotEmpty;

  @override
  State<ContractorFormScreen> createState() => _ContractorFormScreenState();
}

class _ContractorFormScreenState extends State<ContractorFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _altMobileCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  final _branchCtrl = TextEditingController();
  final _ifscCtrl = TextEditingController();
  final _accountCtrl = TextEditingController();
  final _paymentCtrl = TextEditingController();

  // Draft location fields before Add
  final _locNameCtrl = TextEditingController();
  final _addr1Ctrl = TextEditingController();
  final _addr2Ctrl = TextEditingController();
  final _postCtrl = TextEditingController();
  final _panCtrl = TextEditingController();
  final _gstCtrl = TextEditingController();

  String? _tdsCode;
  String? _contractorTypeCode;
  bool _isActive = true;

  String? _draftAddressType;
  String? _draftCountry = 'INDIA';
  String? _draftState;
  String? _draftCity;

  List<ErpContractorLocation> _locations = [];
  List<ErpContractorContact> _contacts = [const ErpContractorContact(name: '')];
  List<ErpContractorDocument> _documents = [];

  bool _hydrated = false;
  bool _saving = false;
  FormDraftInfo? _draftInfo;

  @override
  void initState() {
    super.initState();
    _nameCtrl.addListener(_autoSaveDraft);
    _mobileCtrl.addListener(_autoSaveDraft);
    _emailCtrl.addListener(_autoSaveDraft);
    _altMobileCtrl.addListener(_autoSaveDraft);
    _bankCtrl.addListener(_autoSaveDraft);
    _branchCtrl.addListener(_autoSaveDraft);
    _ifscCtrl.addListener(_autoSaveDraft);
    _accountCtrl.addListener(_autoSaveDraft);
    _paymentCtrl.addListener(_autoSaveDraft);
    _panCtrl.addListener(_autoSaveDraft);
    _gstCtrl.addListener(_autoSaveDraft);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.isEdit) {
        if (mounted) _loadContractor();
      } else {
        _restoreDraftIfAny();
      }
    });
  }

  void _autoSaveDraft({bool immediate = false}) {
    if (_saving) return;
    final data = {
      'name': _nameCtrl.text.trim(),
      'mobile': _mobileCtrl.text.trim(),
      'email': _emailCtrl.text.trim(),
      'altMobile': _altMobileCtrl.text.trim(),
      'bank': _bankCtrl.text.trim(),
      'branch': _branchCtrl.text.trim(),
      'ifsc': _ifscCtrl.text.trim(),
      'account': _accountCtrl.text.trim(),
      'payment': _paymentCtrl.text.trim(),
      'pan': _panCtrl.text.trim(),
      'gst': _gstCtrl.text.trim(),
      'tdsCode': _tdsCode,
      'contractorTypeCode': _contractorTypeCode,
      'isActive': _isActive,
    };
    FormDraftService.instance.autoSave(
      formId: 'erp_contractor',
      entityId: widget.id,
      data: data,
      immediate: immediate,
    );
  }

  Future<void> _restoreDraftIfAny() async {
    if (widget.isEdit) return;
    final draft = await FormDraftService.instance.loadDraftInfo('erp_contractor');
    if (draft != null && mounted) {
      setState(() {
        _draftInfo = draft;
        final d = draft.data;
        if ((d['name'] as String?)?.isNotEmpty == true) _nameCtrl.text = d['name'];
        if ((d['mobile'] as String?)?.isNotEmpty == true) _mobileCtrl.text = d['mobile'];
        if ((d['email'] as String?)?.isNotEmpty == true) _emailCtrl.text = d['email'];
        if ((d['altMobile'] as String?)?.isNotEmpty == true) _altMobileCtrl.text = d['altMobile'];
        if ((d['bank'] as String?)?.isNotEmpty == true) _bankCtrl.text = d['bank'];
        if ((d['branch'] as String?)?.isNotEmpty == true) _branchCtrl.text = d['branch'];
        if ((d['ifsc'] as String?)?.isNotEmpty == true) _ifscCtrl.text = d['ifsc'];
        if ((d['account'] as String?)?.isNotEmpty == true) _accountCtrl.text = d['account'];
        if ((d['payment'] as String?)?.isNotEmpty == true) _paymentCtrl.text = d['payment'];
        if ((d['pan'] as String?)?.isNotEmpty == true) _panCtrl.text = d['pan'];
        if ((d['gst'] as String?)?.isNotEmpty == true) _gstCtrl.text = d['gst'];
        if (d['tdsCode'] != null) _tdsCode = d['tdsCode'];
        if (d['contractorTypeCode'] != null) _contractorTypeCode = d['contractorTypeCode'];
        if (d['isActive'] != null) _isActive = d['isActive'] == true;
      });
    }
  }

  void _discardDraft() {
    FormDraftService.instance.clearDraft('erp_contractor', entityId: widget.id);
    setState(() {
      _draftInfo = null;
      _nameCtrl.clear();
      _mobileCtrl.clear();
      _emailCtrl.clear();
      _altMobileCtrl.clear();
      _bankCtrl.clear();
      _branchCtrl.clear();
      _ifscCtrl.clear();
      _accountCtrl.clear();
      _paymentCtrl.clear();
      _panCtrl.clear();
      _gstCtrl.clear();
      _tdsCode = null;
      _contractorTypeCode = null;
    });
  }

  Future<void> _loadContractor() async {
    if (_hydrated) return;
    try {
      final c = await context.read<WorkOrderRepository>().getContractor(widget.id!);
      if (!mounted) return;
      setState(() => _hydrate(c));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  void dispose() {
    _autoSaveDraft(immediate: true);
    for (final c in [
      _nameCtrl,
      _mobileCtrl,
      _emailCtrl,
      _altMobileCtrl,
      _bankCtrl,
      _branchCtrl,
      _ifscCtrl,
      _accountCtrl,
      _paymentCtrl,
      _locNameCtrl,
      _addr1Ctrl,
      _addr2Ctrl,
      _postCtrl,
      _panCtrl,
      _gstCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  InputDecoration _dec(String label, {bool required = false, String? hint, Widget? prefix}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      labelText: required ? '$label *' : label,
      hintText: hint,
      prefixIcon: prefix,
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

  void _hydrate(ErpContractor c) {
    _nameCtrl.text = c.name;
    _mobileCtrl.text = cleanMobile10(c.mobileNo ?? c.phone);
    _emailCtrl.text = c.email ?? '';
    _altMobileCtrl.text = cleanMobile10(c.alternateMobileNo);
    _bankCtrl.text = c.bankName ?? '';
    _branchCtrl.text = c.branchName ?? '';
    _ifscCtrl.text = c.ifscCode ?? '';
    _accountCtrl.text = c.accountNo ?? '';
    _paymentCtrl.text = c.paymentTerms ?? '';
    _tdsCode = c.tdsCode;
    _contractorTypeCode = c.contractorTypeCode;
    _isActive = c.isActive;
    _locations = List.of(c.locations);
    _contacts = c.contacts.isEmpty
        ? [const ErpContractorContact(name: '')]
        : c.contacts
            .map((ct) => ct.copyWith(
                  mobileNo: cleanMobile10(ct.mobileNo),
                  alternateMobileNo: cleanMobile10(ct.alternateMobileNo),
                ))
            .toList();
    _documents = List.of(c.documents);
    _hydrated = true;
  }

  void _addLocation() {
    if ((_draftAddressType == null || _draftAddressType!.isEmpty) ||
        (_draftCountry == null || _draftCountry!.isEmpty) ||
        (_draftState == null || _draftState!.isEmpty) ||
        (_draftCity == null || _draftCity!.isEmpty) ||
        _addr1Ctrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Address Type, Country, State, City and Address1 are required')),
      );
      return;
    }
    setState(() {
      _locations = [
        ..._locations,
        ErpContractorLocation(
          locationName: _locNameCtrl.text.trim().isEmpty ? null : _locNameCtrl.text.trim(),
          addressTypeCode: _draftAddressType,
          countryCode: _draftCountry,
          stateCode: _draftState,
          cityCode: _draftCity,
          address1: _addr1Ctrl.text.trim(),
          address2: _addr2Ctrl.text.trim().isEmpty ? null : _addr2Ctrl.text.trim(),
          postCode: _postCtrl.text.trim().isEmpty ? null : _postCtrl.text.trim(),
          panNo: _panCtrl.text.trim().isEmpty ? null : _panCtrl.text.trim(),
          gstNo: _gstCtrl.text.trim().isEmpty ? null : _gstCtrl.text.trim(),
          sortOrder: _locations.length,
        ),
      ];
      _locNameCtrl.clear();
      _addr1Ctrl.clear();
      _addr2Ctrl.clear();
      _postCtrl.clear();
      _panCtrl.clear();
      _gstCtrl.clear();
    });
  }

  Future<void> _uploadDoc(int index) async {
    final repo = context.read<WorkOrderRepository>();
    final picked = await pickFileFromDevice(imagesOnly: false, extensions: ['pdf', 'png', 'jpg', 'jpeg', 'doc', 'docx']);
    if (picked == null) return;
    try {
      final uploaded = await repo.uploadContractorFile(
            bytes: picked.bytes,
            filename: picked.name,
          );
      setState(() {
        _documents[index] = _documents[index].copyWith(
          fileUrl: uploaded['url']?.toString(),
          fileName: uploaded['fileName']?.toString() ?? picked.name,
          mimeType: uploaded['mimeType']?.toString(),
          fileSize: int.tryParse('${uploaded['fileSize']}'),
          name: _documents[index].name?.isNotEmpty == true ? _documents[index].name : picked.name,
        );
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _save({bool andNew = false}) async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final contacts = _contacts.where((c) => c.name.trim().isNotEmpty).toList();
      final body = {
        'name': _nameCtrl.text.trim(),
        'mobileNo': _mobileCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'alternateMobileNo': _altMobileCtrl.text.trim().isEmpty ? null : _altMobileCtrl.text.trim(),
        'tdsCode': _tdsCode,
        'bankName': _bankCtrl.text.trim().isEmpty ? null : _bankCtrl.text.trim(),
        'branchName': _branchCtrl.text.trim().isEmpty ? null : _branchCtrl.text.trim(),
        'ifscCode': _ifscCtrl.text.trim().isEmpty ? null : _ifscCtrl.text.trim(),
        'accountNo': _accountCtrl.text.trim().isEmpty ? null : _accountCtrl.text.trim(),
        'paymentTerms': _paymentCtrl.text.trim().isEmpty ? null : _paymentCtrl.text.trim(),
        'contractorTypeCode': _contractorTypeCode,
        'isActive': _isActive,
        'locations': _locations.asMap().entries.map((e) {
          final m = e.value.toJson();
          m['sortOrder'] = e.key;
          return m;
        }).toList(),
        'contacts': contacts.asMap().entries.map((e) {
          final m = e.value.toJson();
          m['sortOrder'] = e.key;
          return m;
        }).toList(),
        'documents': _documents.asMap().entries.map((e) {
          final m = e.value.toJson();
          m['sortOrder'] = e.key;
          return m;
        }).toList(),
      };

      final repo = context.read<WorkOrderRepository>();
      await FormDraftService.instance.clearDraft('erp_contractor', entityId: widget.id);
      if (widget.isEdit) {
        await repo.updateContractor(widget.id!, body);
      } else {
        await repo.createContractor(body);
      }
      if (mounted) {
        try {
          context.read<ErpWorkOrdersBloc>().add(const ErpContractorsRequested(includeInactive: true));
        } catch (_) {}
      }
      if (!mounted) return;
      if (andNew) {
        context.go('/erp/configurations/vendors/new');
        // Reset local state for new form if same route reused
        setState(() {
          _nameCtrl.clear();
          _mobileCtrl.clear();
          _emailCtrl.clear();
          _altMobileCtrl.clear();
          _bankCtrl.clear();
          _branchCtrl.clear();
          _ifscCtrl.clear();
          _accountCtrl.clear();
          _paymentCtrl.clear();
          _tdsCode = null;
          _contractorTypeCode = null;
          _isActive = true;
          _locations = [];
          _contacts = [const ErpContractorContact(name: '')];
          _documents = [];
          _hydrated = false;
        });
      } else {
        context.go('/erp/configurations/vendors');
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _section({required String title, required Widget child, Widget? trailing}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                if (trailing != null) trailing,
              ],
            ),
          ),
          Divider(height: 1, color: isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0)),
          Padding(padding: const EdgeInsets.all(16), child: child),
        ],
      ),
    );
  }

  Widget _grid(List<Widget> children, {int cols = 4}) {
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        if (!wide) {
          return Column(
            children: [
              for (final w in children) ...[w, const SizedBox(height: 10)],
            ],
          );
        }
        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += cols) {
          final slice = children.sublist(i, i + cols > children.length ? children.length : i + cols);
          while (slice.length < cols) {
            slice.add(const SizedBox.shrink());
          }
          rows.add(
            Padding(
              padding: EdgeInsets.only(bottom: i + cols < children.length ? 12 : 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var j = 0; j < slice.length; j++) ...[
                    if (j > 0) const SizedBox(width: 12),
                    Expanded(child: slice[j]),
                  ],
                ],
              ),
            ),
          );
        }
        return Column(children: rows);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        _autoSaveDraft(immediate: true);
      },
      child: Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: Text(widget.isEdit ? 'Edit Agency' : 'Add Agency'),
        leading: const AppBackButton(fallbackLocation: '/erp/configurations/vendors'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          children: [
            FormDraftBanner(
              formId: 'erp_contractor',
              entityId: widget.id,
              draftInfo: _draftInfo,
              onDiscard: _draftInfo != null ? _discardDraft : null,
            ),
            _section(
              title: 'Agency Details',
              child: Column(
                children: [
                  _grid([
                    TextFormField(
                      controller: _nameCtrl,
                      decoration: _dec('Company Name', required: true, hint: 'Enter Company Name'),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    MobileNumberFormField(
                      controller: _mobileCtrl,
                      label: 'Mobile No',
                      required: true,
                      decoration: _dec('Mobile No', required: true),
                    ),
                    TextFormField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: _dec('Email', required: true, hint: 'Enter Email'),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    MobileNumberFormField(
                      controller: _altMobileCtrl,
                      label: 'Alternate Mobile No',
                      required: false,
                      decoration: _dec('Alternate Mobile No'),
                    ),
                    lookupNullableDropdown(
                      context: context,
                      category: kContractorTds,
                      label: 'TDS',
                      value: _tdsCode,
                      onChanged: (v) => setState(() => _tdsCode = v),
                    ),
                    TextFormField(
                      controller: _bankCtrl,
                      decoration: _dec('Bank Name', hint: 'Enter Bank Name'),
                    ),
                    TextFormField(
                      controller: _branchCtrl,
                      decoration: _dec('Branch Name', hint: 'Enter Branch Name'),
                    ),
                    TextFormField(
                      controller: _ifscCtrl,
                      decoration: _dec('IFSC code', hint: 'Enter IFSC code'),
                    ),
                    TextFormField(
                      controller: _accountCtrl,
                      decoration: _dec('Account No', hint: 'Enter Account No'),
                    ),
                    TextFormField(
                      controller: _paymentCtrl,
                      maxLines: 2,
                      decoration: _dec('Payment Terms', hint: 'Enter Payment Terms'),
                    ),
                    lookupNullableDropdown(
                      context: context,
                      category: kContractorType,
                      label: 'Who are they?',
                      value: _contractorTypeCode,
                      onChanged: (v) => setState(() => _contractorTypeCode = v),
                      fallback: const [
                        LookupOption(id: 'VENDOR', category: 'CONTRACTOR_TYPE', code: 'VENDOR', label: 'Vendor'),
                        LookupOption(id: 'CONTRACTOR', category: 'CONTRACTOR_TYPE', code: 'CONTRACTOR', label: 'Contractor'),
                        LookupOption(id: 'OTHER', category: 'CONTRACTOR_TYPE', code: 'OTHER', label: 'Other'),
                      ],
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Active'),
                      value: _isActive,
                      onChanged: (v) => setState(() => _isActive = v ?? true),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                  ]),
                ],
              ),
            ),
            _section(
              title: 'Location Details',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _grid([
                    TextFormField(
                      controller: _locNameCtrl,
                      decoration: _dec('Location Name', hint: 'Enter Location Name'),
                    ),
                    lookupDropdown(
                      context: context,
                      category: kContractorAddressType,
                      label: 'Address Type',
                      value: _draftAddressType,
                      required: true,
                      onChanged: (v) => setState(() => _draftAddressType = v),
                    ),
                    lookupDropdown(
                      context: context,
                      category: kContractorCountry,
                      label: 'Country',
                      value: _draftCountry,
                      required: true,
                      onChanged: (v) => setState(() => _draftCountry = v),
                    ),
                    lookupDropdown(
                      context: context,
                      category: kContractorState,
                      label: 'State',
                      value: _draftState,
                      required: true,
                      onChanged: (v) => setState(() => _draftState = v),
                    ),
                    lookupDropdown(
                      context: context,
                      category: kContractorCity,
                      label: 'City',
                      value: _draftCity,
                      required: true,
                      onChanged: (v) => setState(() => _draftCity = v),
                    ),
                    TextFormField(
                      controller: _addr1Ctrl,
                      maxLines: 2,
                      decoration: _dec('Address1', required: true, hint: 'Address'),
                    ),
                    TextFormField(
                      controller: _addr2Ctrl,
                      maxLines: 2,
                      decoration: _dec('Address2', hint: 'Address'),
                    ),
                    TextFormField(
                      controller: _postCtrl,
                      decoration: _dec('PostCode', hint: 'Enter Post Code'),
                    ),
                    TextFormField(
                      controller: _panCtrl,
                      decoration: _dec('PAN No', hint: 'Enter PAN No'),
                    ),
                    TextFormField(
                      controller: _gstCtrl,
                      decoration: _dec('GST No', hint: 'Enter GST No'),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _addLocation,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add'),
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1e3a5f)),
                  ),
                  if (_locations.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowHeight: 40,
                        columns: const [
                          DataColumn(label: Text('#')),
                          DataColumn(label: Text('Location')),
                          DataColumn(label: Text('Address Type')),
                          DataColumn(label: Text('State')),
                          DataColumn(label: Text('City')),
                          DataColumn(label: Text('Address1')),
                          DataColumn(label: Text('PAN')),
                          DataColumn(label: Text('GST')),
                          DataColumn(label: Text('')),
                        ],
                        rows: [
                          for (var i = 0; i < _locations.length; i++)
                            DataRow(
                              cells: [
                                DataCell(Text('${i + 1}')),
                                DataCell(Text(_locations[i].locationName ?? '—')),
                                DataCell(Text(_locations[i].addressTypeCode ?? '—')),
                                DataCell(Text(_locations[i].stateCode ?? '—')),
                                DataCell(Text(_locations[i].cityCode ?? '—')),
                                DataCell(SizedBox(
                                  width: 160,
                                  child: Text(_locations[i].address1 ?? '—', maxLines: 2, overflow: TextOverflow.ellipsis),
                                )),
                                DataCell(Text(_locations[i].panNo ?? '—')),
                                DataCell(Text(_locations[i].gstNo ?? '—')),
                                DataCell(IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                                  onPressed: () => setState(() => _locations.removeAt(i)),
                                )),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            _section(
              title: 'Contact Person Details',
              trailing: TextButton.icon(
                onPressed: () => setState(() => _contacts = [..._contacts, const ErpContractorContact(name: '')]),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Row'),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < _contacts.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _grid([
                        TextFormField(
                          key: ValueKey('cname-$i'),
                          initialValue: _contacts[i].name,
                          decoration: _dec('Name', hint: 'Enter Contact Person'),
                          onChanged: (v) => _contacts[i] = _contacts[i].copyWith(name: v),
                        ),
                        TextFormField(
                          key: ValueKey('cemail-$i'),
                          initialValue: _contacts[i].email ?? '',
                          decoration: _dec('Email', hint: 'Enter Email'),
                          onChanged: (v) => _contacts[i] = _contacts[i].copyWith(email: v),
                        ),
                        MobileNumberFormField(
                          key: ValueKey('cmobile-$i'),
                          initialValue: cleanMobile10(_contacts[i].mobileNo),
                          label: 'Mobile No',
                          required: false,
                          decoration: _dec('Mobile No', hint: 'Enter Mobile No'),
                          onChanged: (v) => _contacts[i] = _contacts[i].copyWith(mobileNo: v),
                        ),
                        MobileNumberFormField(
                          key: ValueKey('calt-$i'),
                          initialValue: cleanMobile10(_contacts[i].alternateMobileNo),
                          label: 'Alternate Mobile',
                          required: false,
                          decoration: _dec('Alternate Mobile', hint: 'Enter Alternate Mobile'),
                          onChanged: (v) => _contacts[i] = _contacts[i].copyWith(alternateMobileNo: v),
                        ),
                        TextFormField(
                          key: ValueKey('cdesig-$i'),
                          initialValue: _contacts[i].designation ?? '',
                          decoration: _dec('Designation', hint: 'Enter Designation Name'),
                          onChanged: (v) => _contacts[i] = _contacts[i].copyWith(designation: v),
                        ),
                        TextFormField(
                          key: ValueKey('cloc-$i'),
                          initialValue: _contacts[i].locationName ?? '',
                          decoration: _dec('Location', hint: 'Enter Location Name'),
                          onChanged: (v) => _contacts[i] = _contacts[i].copyWith(locationName: v),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: IconButton(
                            tooltip: 'Remove',
                            onPressed: _contacts.length <= 1
                                ? null
                                : () => setState(() => _contacts.removeAt(i)),
                            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                          ),
                        ),
                      ], cols: 4),
                    ),
                ],
              ),
            ),
            _section(
              title: 'Document Detail',
              trailing: TextButton.icon(
                onPressed: () => setState(() => _documents = [..._documents, const ErpContractorDocument()]),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Row'),
              ),
              child: _documents.isEmpty
                  ? Text('No documents yet.', style: TextStyle(color: Theme.of(context).hintColor))
                  : Column(
                      children: [
                        for (var i = 0; i < _documents.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _grid([
                              OutlinedButton.icon(
                                onPressed: () => _uploadDoc(i),
                                icon: const Icon(Icons.upload_file, size: 16),
                                label: Text(_documents[i].fileName ?? 'Upload'),
                              ),
                              lookupNullableDropdown(
                                context: context,
                                category: kContractorDocumentType,
                                label: 'Type',
                                value: _documents[i].typeCode,
                                onChanged: (v) => setState(() => _documents[i] = _documents[i].copyWith(typeCode: v)),
                              ),
                              TextFormField(
                                key: ValueKey('dname-$i'),
                                initialValue: _documents[i].name ?? '',
                                decoration: _dec('Name'),
                                onChanged: (v) => _documents[i] = _documents[i].copyWith(name: v),
                              ),
                              TextFormField(
                                key: ValueKey('drem-$i'),
                                initialValue: _documents[i].remarks ?? '',
                                decoration: _dec('Remarks'),
                                onChanged: (v) => _documents[i] = _documents[i].copyWith(remarks: v),
                              ),
                              IconButton(
                                onPressed: () => setState(() => _documents.removeAt(i)),
                                icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                              ),
                            ]),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1B18) : Colors.white,
            border: Border(top: BorderSide(color: isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0))),
          ),
          child: Row(
            children: [
              FilledButton(
                onPressed: _saving ? null : () => _save(),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1e3a5f)),
                child: Text(_saving ? 'Saving…' : 'Submit'),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: _saving ? null : () => _save(andNew: true),
                child: const Text('Submit & New'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => context.go('/erp/configurations/vendors'),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}
