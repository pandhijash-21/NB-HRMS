class ErpPurchaseSettings {
  const ErpPurchaseSettings({
    required this.id,
    this.defaultApproverEmployeeId,
    this.defaultApproverName,
    this.csApproverEmployeeId,
    this.csApproverName,
    this.defaultPoTerms = const [],
    this.priorityHighWithinDays = 3,
    this.priorityMedWithinDays = 7,
    this.vendorPortalEnabled = false,
    this.vendorPortalAutoEmail = false,
    this.fyStartMonth = 4,
    this.fyStartDay = 1,
    this.docSequenceStart = 1,
    this.financialYear,
    this.financialYearCode,
    this.documentNumberResetDate,
    this.nextDocumentNumberResetDate,
  });

  final String id;
  final int? defaultApproverEmployeeId;
  final String? defaultApproverName;
  final int? csApproverEmployeeId;
  final String? csApproverName;
  final List<String> defaultPoTerms;
  /// Need-by within this many days → HIGH
  final int priorityHighWithinDays;
  /// Need-by within this many days (above high) → MEDIUM; else LOW
  final int priorityMedWithinDays;
  final bool vendorPortalEnabled;
  final bool vendorPortalAutoEmail;
  final int fyStartMonth;
  final int fyStartDay;
  /// Default first PR/PO #### for projects without their own start (1 → 0001).
  final int docSequenceStart;
  /// e.g. 2026-2027
  final String? financialYear;
  /// e.g. 2026-27
  final String? financialYearCode;
  /// Current FY reset date display e.g. 01 Apr 2026
  final String? documentNumberResetDate;
  final String? nextDocumentNumberResetDate;

  factory ErpPurchaseSettings.fromJson(Map<String, dynamic> json) {
    final approver = json['defaultApprover'];
    final cs = json['csApprover'];
    final termsRaw = json['defaultPoTerms'];
    return ErpPurchaseSettings(
      id: json['id']?.toString() ?? '',
      defaultApproverEmployeeId: json['defaultApproverEmployeeId'] is int
          ? json['defaultApproverEmployeeId'] as int
          : int.tryParse('${json['defaultApproverEmployeeId'] ?? ''}'),
      defaultApproverName: approver is Map ? approver['name']?.toString() : null,
      csApproverEmployeeId: json['csApproverEmployeeId'] is int
          ? json['csApproverEmployeeId'] as int
          : int.tryParse('${json['csApproverEmployeeId'] ?? ''}'),
      csApproverName: cs is Map ? cs['name']?.toString() : null,
      defaultPoTerms: termsRaw is List
          ? termsRaw.map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList()
          : const [],
      priorityHighWithinDays: int.tryParse('${json['priorityHighWithinDays'] ?? 3}') ?? 3,
      priorityMedWithinDays: int.tryParse('${json['priorityMedWithinDays'] ?? 7}') ?? 7,
      vendorPortalEnabled: json['vendorPortalEnabled'] == true,
      vendorPortalAutoEmail: json['vendorPortalAutoEmail'] == true,
      fyStartMonth: int.tryParse('${json['fyStartMonth'] ?? 4}') ?? 4,
      fyStartDay: int.tryParse('${json['fyStartDay'] ?? 1}') ?? 1,
      docSequenceStart: int.tryParse('${json['docSequenceStart'] ?? 1}') ?? 1,
      financialYear: json['financialYear']?.toString(),
      financialYearCode: json['financialYearCode']?.toString(),
      documentNumberResetDate: json['documentNumberResetDate']?.toString(),
      nextDocumentNumberResetDate: json['nextDocumentNumberResetDate']?.toString(),
    );
  }
}

class ErpProjectSequenceStart {
  const ErpProjectSequenceStart({
    required this.id,
    required this.name,
    this.purchaseCode,
    this.projectNo,
    this.docSequenceStart = 1,
  });

  final String id;
  final String name;
  final String? purchaseCode;
  final int? projectNo;
  final int docSequenceStart;

  factory ErpProjectSequenceStart.fromJson(Map<String, dynamic> json) {
    return ErpProjectSequenceStart(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      purchaseCode: json['purchaseCode']?.toString(),
      projectNo: int.tryParse('${json['projectNo'] ?? ''}'),
      docSequenceStart: int.tryParse('${json['docSequenceStart'] ?? 1}') ?? 1,
    );
  }
}

class ErpPoDocSealVerifyResult {
  const ErpPoDocSealVerifyResult({
    required this.valid,
    required this.source,
    required this.poNumber,
    required this.controlCode,
    required this.message,
    this.purchaseOrderId,
    this.expectedControlCode,
  });

  final bool valid;
  /// SYSTEM = matched a live PO in DB; MANUAL = checked entered fields only.
  final String source;
  final String poNumber;
  final String controlCode;
  final String message;
  final String? purchaseOrderId;
  final String? expectedControlCode;

  factory ErpPoDocSealVerifyResult.fromJson(Map<String, dynamic> json) {
    return ErpPoDocSealVerifyResult(
      valid: json['valid'] == true,
      source: json['source']?.toString() ?? 'MANUAL',
      poNumber: json['poNumber']?.toString() ?? '',
      controlCode: json['controlCode']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
      purchaseOrderId: json['purchaseOrderId']?.toString(),
      expectedControlCode: json['expectedControlCode']?.toString(),
    );
  }
}

class ErpPurchaseOrderDetail {
  const ErpPurchaseOrderDetail({
    required this.id,
    required this.poNumber,
    required this.vendorName,
    required this.orderDate,
    required this.status,
    this.totalAmount,
    this.cgstRate = 9,
    this.sgstRate = 9,
    this.termsAndConditions = const [],
    this.shippingAddress,
    this.billingAddress,
    this.remarks,
    this.project,
    this.organization,
    this.freightMode = 'INCLUSIVE',
    this.freightAmount = 0,
    this.freightGstApplicable = false,
  });

  final String id;
  final String poNumber;
  final String vendorName;
  final DateTime orderDate;
  final String status;
  final double? totalAmount;
  final double cgstRate;
  final double sgstRate;
  final List<String> termsAndConditions;
  final String? shippingAddress;
  final String? billingAddress;
  final String? remarks;
  final Map<String, dynamic>? project;
  final Map<String, dynamic>? organization;
  final String freightMode;
  final double freightAmount;
  final bool freightGstApplicable;

  String get freightSummary {
    if (freightMode == 'EXCLUSIVE') {
      final amt = freightAmount.toStringAsFixed(2);
      return freightGstApplicable
          ? 'Freight extra ₹$amt (GST on freight)'
          : 'Freight extra ₹$amt';
    }
    return 'Freight inclusive';
  }

  /// Prefer saved PO shipping; else project site fallback for the editor.
  String get effectiveShipping {
    final saved = shippingAddress?.trim();
    if (saved != null && saved.isNotEmpty) return saved;
    final p = project;
    if (p == null) return '';
    return [p['name'], p['address']].whereType<String>().where((s) => s.trim().isNotEmpty).join('\n');
  }

  String get effectiveBilling {
    final saved = billingAddress?.trim();
    if (saved != null && saved.isNotEmpty) return saved;
    final o = organization;
    if (o == null) return '';
    return [
      o['name'],
      [o['address1'], o['address2']].whereType<String>().where((s) => s.trim().isNotEmpty).join(', '),
      [o['city'], o['state'], o['pinCode']].whereType<String>().where((s) => s.trim().isNotEmpty).join(' '),
      if ((o['gstNo']?.toString() ?? '').isNotEmpty) 'GSTIN: ${o['gstNo']}',
      if ((o['panNo']?.toString() ?? '').isNotEmpty) 'PAN: ${o['panNo']}',
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join('\n');
  }

  factory ErpPurchaseOrderDetail.fromJson(Map<String, dynamic> json) {
    final termsRaw = json['termsAndConditions'];
    final project = json['project'];
    final organization = json['organization'];
    final quotation = json['quotation'];
    final q = quotation is Map ? Map<String, dynamic>.from(quotation) : null;
    return ErpPurchaseOrderDetail(
      id: json['id']?.toString() ?? '',
      poNumber: json['poNumber']?.toString() ?? '',
      vendorName: json['vendorName']?.toString() ?? '',
      orderDate: DateTime.tryParse(json['orderDate']?.toString() ?? '') ?? DateTime.now(),
      status: json['status']?.toString() ?? 'OPEN',
      totalAmount: json['totalAmount'] == null
          ? null
          : double.tryParse('${json['totalAmount']}'),
      cgstRate: double.tryParse('${json['cgstRate'] ?? 9}') ?? 9,
      sgstRate: double.tryParse('${json['sgstRate'] ?? 9}') ?? 9,
      termsAndConditions: termsRaw is List
          ? termsRaw.map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList()
          : const [],
      shippingAddress: json['shippingAddress']?.toString(),
      billingAddress: json['billingAddress']?.toString(),
      remarks: json['remarks']?.toString(),
      project: project is Map ? Map<String, dynamic>.from(project) : null,
      organization: organization is Map ? Map<String, dynamic>.from(organization) : null,
      freightMode: (q?['freightMode']?.toString() ?? 'INCLUSIVE').toUpperCase(),
      freightAmount: double.tryParse('${q?['freightAmount'] ?? 0}') ?? 0,
      freightGstApplicable: q?['freightGstApplicable'] == true ||
          q?['freightGstApplicable']?.toString() == 'true',
    );
  }
}

class ErpPurchaseRequestLine {
  const ErpPurchaseRequestLine({
    this.id,
    this.materialId,
    this.itemCode,
    this.categoryCode,
    this.brandCode,
    this.brand,
    required this.itemName,
    this.unitCode,
    this.sizeCode,
    this.size,
    required this.qty,
    this.remark,
    this.vendorRemark,
    this.qtyAvailable,
    this.qtyTotal,
    this.qtyUsed,
    this.qtyOnHand,
  });

  final String? id;
  final String? materialId;
  final String? itemCode;
  final String? categoryCode;
  final String? brandCode;
  final String? brand;
  final String itemName;
  final String? unitCode;
  final String? sizeCode;
  final String? size;
  final double qty;
  final String? remark;
  /// Post-approval remark shown to vendors on the portal.
  final String? vendorRemark;

  /// PR remark and/or agency remark for display (approver / portal / CS).
  String? get displayRemark {
    final a = remark?.trim() ?? '';
    final b = vendorRemark?.trim() ?? '';
    if (a.isNotEmpty && b.isNotEmpty && a.toLowerCase() != b.toLowerCase()) {
      return '$a · $b';
    }
    if (a.isNotEmpty) return a;
    if (b.isNotEmpty) return b;
    return null;
  }
  final double? qtyAvailable;
  final double? qtyTotal;
  final double? qtyUsed;
  final double? qtyOnHand;

  factory ErpPurchaseRequestLine.fromJson(Map<String, dynamic> json) => ErpPurchaseRequestLine(
        id: json['id']?.toString(),
        materialId: json['materialId']?.toString(),
        itemCode: json['itemCode']?.toString(),
        categoryCode: json['categoryCode']?.toString(),
        brandCode: json['brandCode']?.toString(),
        brand: json['brand']?.toString(),
        itemName: json['itemName']?.toString() ?? '',
        unitCode: json['unitCode']?.toString(),
        sizeCode: json['sizeCode']?.toString(),
        size: json['size']?.toString(),
        qty: double.tryParse('${json['qty'] ?? 0}') ?? 0,
        remark: json['remark']?.toString(),
        vendorRemark: json['vendorRemark']?.toString(),
        qtyAvailable: json['qtyAvailable'] == null
            ? null
            : double.tryParse('${json['qtyAvailable']}'),
        qtyTotal: json['qtyTotal'] == null ? null : double.tryParse('${json['qtyTotal']}'),
        qtyUsed: json['qtyUsed'] == null ? null : double.tryParse('${json['qtyUsed']}'),
        qtyOnHand: json['qtyOnHand'] == null ? null : double.tryParse('${json['qtyOnHand']}'),
      );

  Map<String, dynamic> toJson() => {
        if (materialId != null) 'materialId': materialId,
        if (itemCode != null) 'itemCode': itemCode,
        if (categoryCode != null) 'categoryCode': categoryCode,
        if (brandCode != null) 'brandCode': brandCode,
        if (brand != null) 'brand': brand,
        'itemName': itemName,
        if (unitCode != null) 'unitCode': unitCode,
        if (sizeCode != null) 'sizeCode': sizeCode,
        if (size != null) 'size': size,
        'qty': qty,
        if (remark != null) 'remark': remark,
        if (vendorRemark != null) 'vendorRemark': vendorRemark,
      };
}

class ErpPurchaseRequest {
  const ErpPurchaseRequest({
    required this.id,
    required this.prNumber,
    required this.prDate,
    this.prTypeCode,
    this.projectId,
    this.projectName,
    this.activityId,
    this.activityName,
    this.vendorId,
    this.vendorName,
    this.requestedByName,
    this.requiredByDate,
    this.priorityCode,
    this.storeId,
    this.storeName,
    this.propertyId,
    required this.status,
    this.approverName,
    this.rejectionReason,
    this.remarks,
    this.lines = const [],
  });

  final String id;
  final String prNumber;
  final DateTime prDate;
  final String? prTypeCode;
  final String? projectId;
  final String? projectName;
  final String? activityId;
  final String? activityName;
  final String? vendorId;
  final String? vendorName;
  final String? requestedByName;
  final DateTime? requiredByDate;
  final String? priorityCode;
  final String? storeId;
  final String? storeName;
  final String? propertyId;
  final String status;
  final String? approverName;
  final String? rejectionReason;
  final String? remarks;
  final List<ErpPurchaseRequestLine> lines;

  factory ErpPurchaseRequest.fromJson(Map<String, dynamic> json) {
    final project = json['project'];
    final activity = json['activity'];
    final vendor = json['vendor'];
    final store = json['store'];
    final requestedBy = json['requestedBy'];
    final approver = json['approver'];
    return ErpPurchaseRequest(
      id: json['id']?.toString() ?? '',
      prNumber: json['prNumber']?.toString() ?? '',
      prDate: DateTime.tryParse(json['prDate']?.toString() ?? '') ?? DateTime.now(),
      prTypeCode: json['prTypeCode']?.toString(),
      projectId: json['projectId']?.toString() ?? (project is Map ? project['id']?.toString() : null),
      projectName: project is Map ? project['name']?.toString() : null,
      activityId: json['activityId']?.toString() ?? (activity is Map ? activity['id']?.toString() : null),
      activityName: activity is Map ? activity['name']?.toString() : null,
      vendorId: json['vendorId']?.toString() ?? (vendor is Map ? vendor['id']?.toString() : null),
      vendorName: vendor is Map ? vendor['name']?.toString() : null,
      requestedByName: requestedBy is Map ? requestedBy['name']?.toString() : null,
      requiredByDate: DateTime.tryParse(json['requiredByDate']?.toString() ?? ''),
      priorityCode: json['priorityCode']?.toString(),
      storeId: json['storeId']?.toString() ?? (store is Map ? store['id']?.toString() : null),
      storeName: store is Map ? store['name']?.toString() : null,
      propertyId: json['propertyId']?.toString(),
      status: json['status']?.toString() ?? 'DRAFT',
      approverName: approver is Map ? approver['name']?.toString() : null,
      rejectionReason: json['rejectionReason']?.toString(),
      remarks: json['remarks']?.toString(),
      lines: json['lines'] is List
          ? (json['lines'] as List)
              .map((e) => ErpPurchaseRequestLine.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList()
          : const [],
    );
  }
}

class ErpPurchaseQuotationLine {
  const ErpPurchaseQuotationLine({
    this.id,
    this.purchaseRequestLineId,
    this.materialId,
    this.itemCode,
    this.brand,
    required this.itemName,
    this.unitCode,
    this.size,
    required this.qty,
    required this.rate,
    required this.amount,
  });

  final String? id;
  final String? purchaseRequestLineId;
  final String? materialId;
  final String? itemCode;
  final String? brand;
  final String itemName;
  final String? unitCode;
  final String? size;
  final double qty;
  final double rate;
  final double amount;

  factory ErpPurchaseQuotationLine.fromJson(Map<String, dynamic> json) {
    final qty = double.tryParse('${json['qty'] ?? 0}') ?? 0;
    final rate = double.tryParse('${json['rate'] ?? 0}') ?? 0;
    final amount = double.tryParse('${json['amount'] ?? (qty * rate)}') ?? (qty * rate);
    return ErpPurchaseQuotationLine(
      id: json['id']?.toString(),
      purchaseRequestLineId: json['purchaseRequestLineId']?.toString(),
      materialId: json['materialId']?.toString(),
      itemCode: json['itemCode']?.toString(),
      brand: json['brand']?.toString(),
      itemName: json['itemName']?.toString() ?? '',
      unitCode: json['unitCode']?.toString(),
      size: json['size']?.toString(),
      qty: qty,
      rate: rate,
      amount: amount,
    );
  }

  Map<String, dynamic> toJson() => {
        if (purchaseRequestLineId != null) 'purchaseRequestLineId': purchaseRequestLineId,
        if (materialId != null) 'materialId': materialId,
        if (itemCode != null) 'itemCode': itemCode,
        if (brand != null) 'brand': brand,
        'itemName': itemName,
        if (unitCode != null) 'unitCode': unitCode,
        if (size != null) 'size': size,
        'qty': qty,
        'rate': rate,
        'amount': amount,
      };

  ErpPurchaseQuotationLine copyWith({double? rate, String? brand}) {
    final r = rate ?? this.rate;
    return ErpPurchaseQuotationLine(
      id: id,
      purchaseRequestLineId: purchaseRequestLineId,
      materialId: materialId,
      itemCode: itemCode,
      brand: brand ?? this.brand,
      itemName: itemName,
      unitCode: unitCode,
      size: size,
      qty: qty,
      rate: r,
      amount: double.parse((qty * r).toStringAsFixed(2)),
    );
  }
}

class ErpPurchaseQuotation {
  const ErpPurchaseQuotation({
    required this.id,
    required this.purchaseRequestId,
    required this.quotationNo,
    required this.quotationDate,
    this.vendorId,
    required this.vendorName,
    this.address,
    this.gstNo,
    this.panNo,
    this.gstMode = 'INCLUSIVE',
    this.gstTaxType,
    this.vendorStateCode,
    this.cgstRate,
    this.sgstRate,
    this.igstRate,
    this.cgstAmount = 0,
    this.sgstAmount = 0,
    this.igstAmount = 0,
    this.freightMode = 'INCLUSIVE',
    this.freightAmount = 0,
    this.freightGstApplicable = false,
    this.paymentTerms,
    this.deliveryDays,
    this.warrantyMonths,
    this.rating,
    this.comparisonRank,
    required this.status,
    required this.totalAmount,
    this.finalAmount = 0,
    this.remarks,
    this.selectedByName,
    this.purchaseOrderId,
    this.purchaseOrderNo,
    this.contactPerson,
    this.contactNumber,
    this.contactEmail,
    this.resolvedAddress,
    this.lines = const [],
  });

  final String id;
  final String purchaseRequestId;
  final String quotationNo;
  final DateTime quotationDate;
  final String? vendorId;
  final String vendorName;
  final String? address;
  final String? gstNo;
  final String? panNo;
  final String gstMode;
  final String? gstTaxType;
  final String? vendorStateCode;
  final double? cgstRate;
  final double? sgstRate;
  final double? igstRate;
  final double cgstAmount;
  final double sgstAmount;
  final double igstAmount;
  final String freightMode;
  final double freightAmount;
  final bool freightGstApplicable;
  final String? paymentTerms;
  final int? deliveryDays;
  final int? warrantyMonths;
  final double? rating;
  /// Auto CS rank from final amount (L1, L2, L3, L4… or L2-A for ties).
  final String? comparisonRank;
  final String status;
  final double totalAmount;
  final double finalAmount;
  final String? remarks;
  final String? selectedByName;
  final String? purchaseOrderId;
  final String? purchaseOrderNo;
  final String? contactPerson;
  final String? contactNumber;
  final String? contactEmail;
  final String? resolvedAddress;
  final List<ErpPurchaseQuotationLine> lines;

  double get displayFinal => finalAmount > 0 ? finalAmount : totalAmount;

  factory ErpPurchaseQuotation.fromJson(Map<String, dynamic> json) {
    final selectedBy = json['selectedBy'];
    final po = json['purchaseOrder'];
    final total = double.tryParse('${json['totalAmount'] ?? 0}') ?? 0;
    return ErpPurchaseQuotation(
      id: json['id']?.toString() ?? '',
      purchaseRequestId: json['purchaseRequestId']?.toString() ?? '',
      quotationNo: json['quotationNo']?.toString() ?? '',
      quotationDate:
          DateTime.tryParse(json['quotationDate']?.toString() ?? '') ?? DateTime.now(),
      vendorId: json['vendorId']?.toString(),
      vendorName: json['vendorName']?.toString() ?? '',
      address: json['address']?.toString(),
      gstNo: json['gstNo']?.toString(),
      panNo: json['panNo']?.toString(),
      gstMode: (json['gstMode']?.toString() ?? 'INCLUSIVE').toUpperCase(),
      gstTaxType: json['gstTaxType']?.toString(),
      vendorStateCode: json['vendorStateCode']?.toString(),
      cgstRate: json['cgstRate'] == null ? null : double.tryParse('${json['cgstRate']}'),
      sgstRate: json['sgstRate'] == null ? null : double.tryParse('${json['sgstRate']}'),
      igstRate: json['igstRate'] == null ? null : double.tryParse('${json['igstRate']}'),
      cgstAmount: double.tryParse('${json['cgstAmount'] ?? 0}') ?? 0,
      sgstAmount: double.tryParse('${json['sgstAmount'] ?? 0}') ?? 0,
      igstAmount: double.tryParse('${json['igstAmount'] ?? 0}') ?? 0,
      freightMode: (json['freightMode']?.toString() ?? 'INCLUSIVE').toUpperCase(),
      freightAmount: double.tryParse('${json['freightAmount'] ?? 0}') ?? 0,
      freightGstApplicable: json['freightGstApplicable'] == true ||
          json['freightGstApplicable']?.toString() == 'true',
      paymentTerms: json['paymentTerms']?.toString(),
      deliveryDays: json['deliveryDays'] == null
          ? null
          : int.tryParse('${json['deliveryDays']}'),
      warrantyMonths: json['warrantyMonths'] == null
          ? null
          : int.tryParse('${json['warrantyMonths']}'),
      rating: json['rating'] == null ? null : double.tryParse('${json['rating']}'),
      comparisonRank: json['comparisonRank']?.toString(),
      status: json['status']?.toString() ?? 'DRAFT',
      totalAmount: total,
      finalAmount: double.tryParse('${json['finalAmount'] ?? total}') ?? total,
      remarks: json['remarks']?.toString(),
      selectedByName: selectedBy is Map ? selectedBy['name']?.toString() : null,
      purchaseOrderId: po is Map ? po['id']?.toString() : null,
      purchaseOrderNo: po is Map ? po['poNumber']?.toString() : null,
      contactPerson: json['contactPerson']?.toString(),
      contactNumber: json['contactNumber']?.toString(),
      contactEmail: json['contactEmail']?.toString(),
      resolvedAddress: json['resolvedAddress']?.toString(),
      lines: json['lines'] is List
          ? (json['lines'] as List)
              .map((e) => ErpPurchaseQuotationLine.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList()
          : const [],
    );
  }
}

class ErpPurchaseComparisonSheet {
  const ErpPurchaseComparisonSheet({
    required this.purchaseRequest,
    this.quotations = const [],
  });

  final ErpPurchaseRequest purchaseRequest;
  final List<ErpPurchaseQuotation> quotations;

  factory ErpPurchaseComparisonSheet.fromJson(Map<String, dynamic> json) {
    final pr = json['purchaseRequest'];
    return ErpPurchaseComparisonSheet(
      purchaseRequest: ErpPurchaseRequest.fromJson(
        Map<String, dynamic>.from(pr is Map ? pr : json),
      ),
      quotations: json['quotations'] is List
          ? (json['quotations'] as List)
              .map((e) => ErpPurchaseQuotation.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList()
          : const [],
    );
  }
}

class ErpPoRegisterItem {
  const ErpPoRegisterItem({
    required this.source,
    required this.id,
    this.poNumber,
    this.vendorName,
    this.orderDate,
    this.status,
    this.totalAmount,
    this.projectName,
    this.fileUrl,
    this.fileName,
    this.mimeType,
    this.remarks,
    this.createdAt,
  });

  final String source;
  final String id;
  final String? poNumber;
  final String? vendorName;
  final DateTime? orderDate;
  final String? status;
  final double? totalAmount;
  final String? projectName;
  final String? fileUrl;
  final String? fileName;
  final String? mimeType;
  final String? remarks;
  final DateTime? createdAt;

  bool get isUploaded => source.toUpperCase() == 'UPLOADED';
  bool get isSystem => !isUploaded;

  String get displayNumber {
    final n = poNumber?.trim();
    if (n != null && n.isNotEmpty) return n;
    final f = fileName?.trim();
    if (f != null && f.isNotEmpty) return f;
    return 'Purchase order';
  }

  factory ErpPoRegisterItem.fromJson(Map<String, dynamic> json) {
    return ErpPoRegisterItem(
      source: json['source']?.toString() ?? 'SYSTEM',
      id: json['id']?.toString() ?? '',
      poNumber: json['poNumber']?.toString(),
      vendorName: json['vendorName']?.toString(),
      orderDate: DateTime.tryParse(json['orderDate']?.toString() ?? ''),
      status: json['status']?.toString(),
      totalAmount: json['totalAmount'] == null ? null : double.tryParse('${json['totalAmount']}'),
      projectName: json['projectName']?.toString(),
      fileUrl: json['fileUrl']?.toString(),
      fileName: json['fileName']?.toString(),
      mimeType: json['mimeType']?.toString(),
      remarks: json['remarks']?.toString(),
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
    );
  }
}

class ErpPoRegister {
  const ErpPoRegister({required this.system, required this.uploaded});

  final List<ErpPoRegisterItem> system;
  final List<ErpPoRegisterItem> uploaded;

  factory ErpPoRegister.fromJson(Map<String, dynamic> json) {
    List<ErpPoRegisterItem> parse(Object? raw) {
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => ErpPoRegisterItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    return ErpPoRegister(
      system: parse(json['system']),
      uploaded: parse(json['uploaded']),
    );
  }
}
