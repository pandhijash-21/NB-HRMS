import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/realtime/app_event_bus.dart';
import '../domain/purchase_models.dart';

DioMediaType? _poUploadMediaType(String filename) {
  final lower = filename.toLowerCase();
  if (lower.endsWith('.pdf')) return DioMediaType('application', 'pdf');
  if (lower.endsWith('.xlsx')) {
    return DioMediaType(
      'application',
      'vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
  }
  if (lower.endsWith('.xls')) return DioMediaType('application', 'vnd.ms-excel');
  return null;
}

bool _looksLikeOriginalPoBytes(Uint8List bytes, String fileName) {
  if (bytes.length < 4) return false;
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.pdf')) {
    return bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46;
  }
  if (lower.endsWith('.xlsx')) {
    return bytes[0] == 0x50 && bytes[1] == 0x4b;
  }
  if (lower.endsWith('.xls')) {
    return bytes[0] == 0xd0 && bytes[1] == 0xcf;
  }
  return true;
}

String? _fileNameFromDisposition(String disposition) {
  final star = RegExp(r"filename\*=UTF-8''([^;]+)", caseSensitive: false).firstMatch(disposition);
  if (star != null) return Uri.decodeComponent(star.group(1)!.trim());
  final plain = RegExp(r'filename="?([^";]+)"?', caseSensitive: false).firstMatch(disposition);
  return plain?.group(1)?.trim();
}

class PurchaseRepository {
  const PurchaseRepository({required DioClient dioClient}) : _dio = dioClient;

  final DioClient _dio;

  /// Binary exports return JSON error bodies as bytes on 4xx — surface the server message.
  Never _throwExportError(Object error, String fallback) {
    if (error is DioException) {
      final data = error.response?.data;
      String? serverMsg;
      if (data is List<int>) {
        try {
          final decoded = jsonDecode(utf8.decode(data));
          if (decoded is Map) {
            final err = decoded['error'] ?? decoded['message'];
            if (err is String && err.trim().isNotEmpty) serverMsg = err.trim();
          }
        } catch (_) {}
      } else if (data is Map) {
        final err = data['error'] ?? data['message'];
        if (err is String && err.trim().isNotEmpty) serverMsg = err.trim();
      } else if (data is String && data.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(data);
          if (decoded is Map) {
            final err = decoded['error'] ?? decoded['message'];
            if (err is String && err.trim().isNotEmpty) serverMsg = err.trim();
          }
        } catch (_) {
          serverMsg = data.trim();
        }
      }
      throw ApiException(serverMsg ?? fallback, statusCode: error.response?.statusCode);
    }
    if (error is ApiException) throw error;
    throw ApiException('$error');
  }

  Future<ErpPurchaseSettings> getSettings() {
    return _dio.getEnvelope(
      'erp/purchase/settings',
      parse: (raw) => ErpPurchaseSettings.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<List<ErpProjectSequenceStart>> listProjectSequenceStarts() {
    return _dio.getEnvelope(
      'erp/purchase/settings/project-sequence-starts',
      parse: (raw) {
        if (raw is! List) throw const FormatException('Invalid project sequence starts');
        return raw
            .map((e) => ErpProjectSequenceStart.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<ErpProjectSequenceStart> updateProjectSequenceStart({
    required String projectId,
    required int docSequenceStart,
  }) {
    return _dio.patchEnvelope(
      'erp/purchase/settings/project-sequence-starts/$projectId',
      data: {'docSequenceStart': docSequenceStart},
      parse: (raw) =>
          ErpProjectSequenceStart.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<ErpPurchaseSettings> updateSettings({
    int? defaultApproverEmployeeId,
    int? csApproverEmployeeId,
    List<String>? defaultPoTerms,
    int? priorityHighWithinDays,
    int? priorityMedWithinDays,
    bool? vendorPortalEnabled,
    bool? vendorPortalAutoEmail,
    int? fyStartMonth,
    int? fyStartDay,
    int? docSequenceStart,
    bool updatePrApprover = false,
    bool updateCsApprover = false,
    bool updateDefaultPoTerms = false,
    bool updatePriorityThresholds = false,
    bool updateVendorPortal = false,
    bool updateFinancialYear = false,
  }) {
    return _dio.patchEnvelope(
      'erp/purchase/settings',
      data: {
        if (updatePrApprover) 'defaultApproverEmployeeId': defaultApproverEmployeeId,
        if (updateCsApprover) 'csApproverEmployeeId': csApproverEmployeeId,
        if (updateDefaultPoTerms) 'defaultPoTerms': defaultPoTerms ?? const <String>[],
        if (updatePriorityThresholds) ...{
          'priorityHighWithinDays': priorityHighWithinDays,
          'priorityMedWithinDays': priorityMedWithinDays,
        },
        if (updateVendorPortal) ...{
          if (vendorPortalEnabled != null) 'vendorPortalEnabled': vendorPortalEnabled,
          if (vendorPortalAutoEmail != null) 'vendorPortalAutoEmail': vendorPortalAutoEmail,
        },
        if (updateFinancialYear) ...{
          'fyStartMonth': fyStartMonth,
          'fyStartDay': fyStartDay,
          if (docSequenceStart != null) 'docSequenceStart': docSequenceStart,
        },
      },
      parse: (raw) => ErpPurchaseSettings.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<Map<String, dynamic>> getVendorPortalInvite(String purchaseRequestId) {
    return _dio.getEnvelope(
      'erp/purchase/requests/$purchaseRequestId/vendor-portal',
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> ensureVendorPortalInvite(String purchaseRequestId) {
    return _dio.postEnvelope(
      'erp/purchase/requests/$purchaseRequestId/vendor-portal/ensure',
      data: const {},
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> rotateVendorPortalInvite(String purchaseRequestId) {
    return _dio.postEnvelope(
      'erp/purchase/requests/$purchaseRequestId/vendor-portal/rotate',
      data: const {},
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> emailVendorPortalInvite(
    String purchaseRequestId, {
    required List<String> emails,
  }) {
    return _dio.postEnvelope(
      'erp/purchase/requests/$purchaseRequestId/vendor-portal/email',
      data: {'emails': emails},
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<List<ErpPurchaseRequest>> listRequests({
    String? status,
    bool pendingForMe = false,
    bool mine = false,
  }) {
    return _dio.getEnvelope<List<ErpPurchaseRequest>>(
      'erp/purchase/requests',
      queryParameters: {
        if (status != null && status.isNotEmpty) 'status': status,
        if (pendingForMe) 'pendingForMe': 'true',
        if (mine) 'mine': 'true',
      },
      parse: (raw) {
        if (raw is! List) return [];
        return raw
            .map((e) => ErpPurchaseRequest.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<ErpPurchaseRequest> getRequest(String id) {
    return _dio.getEnvelope(
      'erp/purchase/requests/$id',
      parse: (raw) => ErpPurchaseRequest.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  /// Peek next shared PR/PO sequence for a project/date without consuming it.
  Future<({String prNumber, String poNumber, int? sequence})> previewDocNumbers({
    required String projectId,
    required DateTime date,
  }) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return _dio.getEnvelope(
      'erp/purchase/requests/preview-number',
      queryParameters: {
        'projectId': projectId,
        'date': '$y-$m-$d',
      },
      parse: (raw) {
        final map = Map<String, dynamic>.from(raw as Map);
        final pr = map['prNumber']?.toString() ?? '';
        final po = map['poNumber']?.toString() ??
            (pr.contains('/PR/') ? pr.replaceFirst('/PR/', '/PO/') : '');
        return (
          prNumber: pr,
          poNumber: po,
          sequence: int.tryParse('${map['sequence'] ?? ''}'),
        );
      },
    );
  }

  /// Peek next PR number for a project/date without consuming the sequence.
  Future<String> previewPrNumber({
    required String projectId,
    required DateTime date,
  }) async {
    final preview = await previewDocNumbers(projectId: projectId, date: date);
    return preview.prNumber;
  }

  Future<ErpPurchaseRequest> createRequest(Map<String, dynamic> body) async {
    final res = await _dio.postEnvelope(
      'erp/purchase/requests',
      data: body,
      parse: (raw) => ErpPurchaseRequest.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
    AppEventBus.instance.fireErpMutated(module: 'purchase', entityId: res.id, action: 'created');
    return res;
  }

  Future<ErpPurchaseRequest> updateRequest(String id, Map<String, dynamic> body) async {
    final res = await _dio.patchEnvelope(
      'erp/purchase/requests/$id',
      data: body,
      parse: (raw) => ErpPurchaseRequest.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
    AppEventBus.instance.fireErpMutated(module: 'purchase', entityId: id, action: 'updated');
    return res;
  }

  /// After PR approval: set per-line remarks that vendors see on the portal.
  Future<ErpPurchaseRequest> updateLineRemarks(
    String id, {
    required List<Map<String, dynamic>> lines,
  }) async {
    final res = await _dio.patchEnvelope(
      'erp/purchase/requests/$id/line-remarks',
      data: {'lines': lines},
      parse: (raw) => ErpPurchaseRequest.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
    AppEventBus.instance.fireErpMutated(module: 'purchase', entityId: id, action: 'line-remarks');
    return res;
  }

  Future<ErpPurchaseRequest> submitRequest(String id) async {
    final res = await _dio.postEnvelope(
      'erp/purchase/requests/$id/submit',
      data: const {},
      parse: (raw) => ErpPurchaseRequest.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
    AppEventBus.instance.fireErpMutated(module: 'purchase', entityId: id, action: 'submitted');
    return res;
  }

  Future<ErpPurchaseRequest> approveRequest(String id) async {
    final res = await _dio.postEnvelope(
      'erp/purchase/requests/$id/approve',
      data: const {},
      parse: (raw) => ErpPurchaseRequest.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
    AppEventBus.instance.fireErpMutated(module: 'purchase', entityId: id, action: 'approved');
    return res;
  }

  Future<ErpPurchaseRequest> rejectRequest(String id, {String? reason}) async {
    final res = await _dio.postEnvelope(
      'erp/purchase/requests/$id/reject',
      data: {'reason': reason},
      parse: (raw) => ErpPurchaseRequest.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
    AppEventBus.instance.fireErpMutated(module: 'purchase', entityId: id, action: 'rejected');
    return res;
  }

  Future<List<ErpPurchaseQuotation>> listQuotations(String purchaseRequestId) {
    return _dio.getEnvelope<List<ErpPurchaseQuotation>>(
      'erp/purchase/requests/$purchaseRequestId/quotations',
      parse: (raw) {
        if (raw is! List) return [];
        return raw
            .map((e) => ErpPurchaseQuotation.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<ErpPurchaseComparisonSheet> getComparison(String purchaseRequestId) {
    return _dio.getEnvelope(
      'erp/purchase/requests/$purchaseRequestId/comparison',
      parse: (raw) =>
          ErpPurchaseComparisonSheet.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<ErpPurchaseQuotation> createQuotation(
    String purchaseRequestId,
    Map<String, dynamic> body,
  ) {
    return _dio.postEnvelope(
      'erp/purchase/requests/$purchaseRequestId/quotations',
      data: body,
      parse: (raw) => ErpPurchaseQuotation.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<ErpPurchaseQuotation> updateQuotation(String id, Map<String, dynamic> body) {
    return _dio.patchEnvelope(
      'erp/purchase/quotations/$id',
      data: body,
      parse: (raw) => ErpPurchaseQuotation.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<ErpPurchaseQuotation> submitQuotation(String id) {
    return _dio.postEnvelope(
      'erp/purchase/quotations/$id/submit',
      data: const {},
      parse: (raw) => ErpPurchaseQuotation.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<List<Map<String, dynamic>>> listEmployeesForStoreContact() {
    return _dio.getEnvelope(
      'erp/purchase/employees-for-store-contact',
      parse: (raw) {
        if (raw is! List) return <Map<String, dynamic>>[];
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      },
    );
  }

  Future<Map<String, dynamic>> selectQuotation(
    String id, {
    String? storeContactName,
    String? storeContactPhone,
    int? storeContactEmployeeId,
  }) {
    return _dio.postEnvelope(
      'erp/purchase/quotations/$id/select',
      data: {
        if (storeContactName != null && storeContactName.trim().isNotEmpty)
          'storeContactName': storeContactName.trim(),
        if (storeContactPhone != null && storeContactPhone.trim().isNotEmpty)
          'storeContactPhone': storeContactPhone.trim(),
        if (storeContactEmployeeId != null) 'storeContactEmployeeId': storeContactEmployeeId,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<void> deleteQuotation(String id) {
    return _dio.deleteEnvelope('erp/purchase/quotations/$id', parse: (_) => true);
  }

  Future<Uint8List> exportComparisonExcel(
    String purchaseRequestId, {
    String? companyName,
  }) async {
    try {
      final response = await _dio.dio.get<List<int>>(
        'erp/purchase/requests/$purchaseRequestId/comparison/export.xlsx',
        queryParameters: {
          if (companyName != null && companyName.trim().isNotEmpty)
            'companyName': companyName.trim(),
        },
        options: Options(responseType: ResponseType.bytes),
      );
      return Uint8List.fromList(response.data ?? const []);
    } catch (e) {
      _throwExportError(e, 'Failed to export Comparison Sheet Excel');
    }
  }

  Future<Uint8List> exportComparisonPdf(
    String purchaseRequestId, {
    String? companyName,
  }) async {
    try {
      final response = await _dio.dio.get<List<int>>(
        'erp/purchase/requests/$purchaseRequestId/comparison/export.pdf',
        queryParameters: {
          if (companyName != null && companyName.trim().isNotEmpty)
            'companyName': companyName.trim(),
        },
        options: Options(responseType: ResponseType.bytes),
      );
      return Uint8List.fromList(response.data ?? const []);
    } catch (e) {
      _throwExportError(e, 'Failed to export Comparison Sheet PDF');
    }
  }

  /// Approving manager creates an auto-approved PO with full vendor commercial details.
  Future<Map<String, dynamic>> createDirectPurchaseOrder(Map<String, dynamic> body) {
    return _dio.postEnvelope(
      'erp/purchase/orders/direct',
      data: body,
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<ErpPoRegister> listPurchaseOrderRegister() {
    return _dio.getEnvelope(
      'erp/purchase/orders',
      parse: (raw) => ErpPoRegister.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<ErpPoRegisterItem> uploadHistoricalPurchaseOrder({
    required List<int> bytes,
    required String filename,
    String? poNumber,
    String? vendorName,
    String? orderDate,
    String? remarks,
  }) {
    final formData = FormData.fromMap({
      'file': MultipartFile.fromBytes(
        bytes,
        filename: filename,
        contentType: _poUploadMediaType(filename),
      ),
      if (poNumber != null && poNumber.trim().isNotEmpty) 'poNumber': poNumber.trim(),
      if (vendorName != null && vendorName.trim().isNotEmpty) 'vendorName': vendorName.trim(),
      if (orderDate != null && orderDate.trim().isNotEmpty) 'orderDate': orderDate.trim(),
      if (remarks != null && remarks.trim().isNotEmpty) 'remarks': remarks.trim(),
    });
    return _dio.postMultipartEnvelope(
      'erp/purchase/orders/upload',
      data: formData,
      parse: (raw) => ErpPoRegisterItem.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<void> deleteUploadedPurchaseOrder(String id) {
    return _dio.deleteEnvelope(
      'erp/purchase/orders/uploaded/$id',
      parse: (_) {},
    );
  }

  Future<({Uint8List bytes, String fileName, String mimeType})> downloadUploadedPurchaseOrder(
    String id, {
    String? fallbackFileName,
    String? fallbackMimeType,
  }) async {
    try {
      final response = await _dio.dio.get<List<int>>(
        'erp/purchase/orders/uploaded/$id/file',
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = Uint8List.fromList(response.data ?? const []);
      if (bytes.isEmpty) {
        throw Exception('Downloaded file is empty');
      }
      if (!_looksLikeOriginalPoBytes(bytes, fallbackFileName ?? '')) {
        throw Exception('Downloaded file is not the original Excel or PDF');
      }
      final headerName = response.headers.value('x-filename');
      final disposition = response.headers.value('content-disposition') ?? '';
      final parsedName = _fileNameFromDisposition(disposition);
      final fileName = (fallbackFileName != null && fallbackFileName.trim().isNotEmpty)
          ? fallbackFileName.trim()
          : ((headerName != null && headerName.trim().isNotEmpty)
              ? Uri.decodeComponent(headerName)
              : (parsedName ?? 'purchase-order'));
      final mimeType = fallbackMimeType ??
          response.headers.value('content-type')?.split(';').first.trim() ??
          'application/octet-stream';
      return (bytes: bytes, fileName: fileName, mimeType: mimeType);
    } catch (e) {
      _throwExportError(e, 'Failed to download uploaded purchase order');
    }
  }

  Future<ErpPurchaseOrderDetail> getPurchaseOrder(String id) {
    return _dio.getEnvelope(
      'erp/purchase/orders/$id',
      parse: (raw) => ErpPurchaseOrderDetail.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<ErpPurchaseOrderDetail> updatePurchaseOrder(
    String id, {
    List<String>? termsAndConditions,
    double? cgstRate,
    double? sgstRate,
    String? shippingAddress,
    String? billingAddress,
  }) {
    return _dio.patchEnvelope(
      'erp/purchase/orders/$id',
      data: {
        if (termsAndConditions != null) 'termsAndConditions': termsAndConditions,
        if (cgstRate != null) 'cgstRate': cgstRate,
        if (sgstRate != null) 'sgstRate': sgstRate,
        if (shippingAddress != null) 'shippingAddress': shippingAddress,
        if (billingAddress != null) 'billingAddress': billingAddress,
      },
      parse: (raw) => ErpPurchaseOrderDetail.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<Uint8List> exportPurchaseOrderExcel(String purchaseOrderId) async {
    try {
      final response = await _dio.dio.get<List<int>>(
        'erp/purchase/orders/$purchaseOrderId/export.xlsx',
        options: Options(responseType: ResponseType.bytes),
      );
      return Uint8List.fromList(response.data ?? const []);
    } catch (e) {
      _throwExportError(e, 'Failed to export Purchase Order Excel');
    }
  }

  Future<Uint8List> exportPurchaseOrderPdf(String purchaseOrderId) async {
    try {
      final response = await _dio.dio.get<List<int>>(
        'erp/purchase/orders/$purchaseOrderId/export.pdf',
        options: Options(responseType: ResponseType.bytes),
      );
      return Uint8List.fromList(response.data ?? const []);
    } catch (e) {
      _throwExportError(e, 'Failed to export Purchase Order PDF');
    }
  }
}
