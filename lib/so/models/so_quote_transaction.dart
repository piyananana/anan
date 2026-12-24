// lib/so/models/so_quote_transaction.dart — ใบเสนอราคา (Sale Quote, sys_module='41', อยู่ใต้โหนด SO)
// มิเรอร์ po_pr_transaction.dart ทุกประการ (vendor->customer) — ต่างจาก PR ตรงที่มี validUntilDate ระดับหัวเอกสาร
// (ไม่ใช่ per-line neededByDate ของ PR เพราะวันหมดอายุใบเสนอราคาเป็นค่าเดียวต่อทั้งใบตามธรรมชาติ)
import '../../utils/date_utils.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/models/sa_doc_approval.dart';
import '../../cd/models/cd_doc_salesperson.dart';

const Map<String, String> quoteTransactionStatusLabelsTh = {
  'Draft': 'ร่าง',
  'Submitted': 'รออนุมัติ',
  'Approved': 'อนุมัติแล้ว',
  'Rejected': 'ถูกปฏิเสธ',
  'PartiallyConverted': 'แปลงเป็น SO บางส่วน',
  'FullyConverted': 'แปลงเป็น SO ครบแล้ว',
  'Closed': 'ปิดแล้ว',
  'Void': 'ยกเลิก',
  'Deleted': 'ลบแล้ว',
};

const Map<String, String> quoteTransactionStatusLabelsEn = {
  'Draft': 'Draft',
  'Submitted': 'Submitted',
  'Approved': 'Approved',
  'Rejected': 'Rejected',
  'PartiallyConverted': 'Partially Converted',
  'FullyConverted': 'Fully Converted',
  'Closed': 'Closed',
  'Void': 'Void',
  'Deleted': 'Deleted',
};

String quoteTransactionStatusLabel(String s, bool isEnglish) =>
    (isEnglish ? quoteTransactionStatusLabelsEn[s] : quoteTransactionStatusLabelsTh[s]) ?? s;

class QuoteTransactionHeader {
  final int id;
  final int docId;
  final String docNo;
  final DateTime docDate;
  final int? preparedBy;
  final String? preparedByName;
  final int? customerId;
  final String? customerCode;
  final String? customerNameTh;
  final String? customerNameEn; // จากรายการ (list) — ชื่อภาษาอังกฤษ
  final int? warehouseId;
  final String? warehouseCode;
  final String? warehouseNameTh;
  final String? warehouseNameEn;
  final int? currencyId;
  final String? currencyCode;
  final double exchangeRate;
  final DateTime? validUntilDate;
  final String status;
  final String approvalMode;
  final String? voidReason;
  /// เหตุผลที่ไม่ได้งาน (so_lost_reason) — ตั้งตอนปิดใบที่ยังสั่งไม่ครบ · backend จัดการเอง ไม่ส่งกลับตอนบันทึก
  final int? lostReasonId;
  // ถอย / ยกเลิก / ลบ + ประวัติ (เฉพาะ fetchRow)
  final DocActions actions;
  final double totalQty;
  final double totalValueLc; // หลังส่วนลด ก่อน VAT (บาท)
  final double totalAmountLc; // รวม VAT (บาท)
  // ราคาที่กรอกรวม VAT — ส่งต่อไปใบสั่งขายที่ดึงรายการ
  final bool priceIncludesVat;
  // ส่วนลดท้ายบิล: % ของยอดหลังส่วนลดรายการ แล้วตามด้วยส่วนลดเงินสด — ปันส่วนเข้าแต่ละรายการ
  final double billDiscountPercent;
  final double cashDiscountAmount;
  final String? description;
  // ข้อมูลสำหรับพิมพ์ใบเสนอราคา: เรียน / CC / อ้างถึง (ของลูกค้า) / กำหนดวันส่งของ / สถานที่ส่งของ / กำหนดการชำระเงิน
  final String? attentionTo, ccTo, customerRef, deliveryTerm, deliveryPlace, paymentTerm;
  // มิติหัวเอกสาร — SO ที่ดึงรายการจากใบเสนอราคาใช้เป็นค่าเริ่มต้น
  final int? dim1Id, dim2Id, dim3Id, dim4Id, dim5Id;
  final int? branchId;
  final String? branchCode;
  final String? branchNameThai;
  // From join
  final String? docCode;
  final String? docNameThai;
  final String? docNameEng;
  final bool? isAutoNumbering;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? createdBy;
  final String? updatedBy;
  final List<QuoteTransactionDetail> details;
  // พนักงานขาย + สัดส่วน (จำนวนเงินจากมูลค่ารวมสกุลท้องถิ่น)
  final List<DocSalesperson> salespersons;
  final List<DocApprovalStep> approvals; // คิวผู้อนุมัติที่ตารางกลาง doc_approval

  const QuoteTransactionHeader({
    this.id = 0,
    required this.docId,
    this.docNo = 'AUTO',
    required this.docDate,
    this.preparedBy,
    this.preparedByName,
    this.customerId,
    this.customerCode,
    this.customerNameTh,
    this.customerNameEn,
    this.warehouseId,
    this.warehouseCode,
    this.warehouseNameTh,
    this.warehouseNameEn,
    this.currencyId,
    this.currencyCode,
    this.exchangeRate = 1,
    this.validUntilDate,
    this.status = 'Draft',
    this.approvalMode = 'ALL',
    this.voidReason,
    this.lostReasonId,
    this.actions = const DocActions(),
    this.totalQty = 0,
    this.totalValueLc = 0,
    this.totalAmountLc = 0,
    this.priceIncludesVat = false,
    this.billDiscountPercent = 0,
    this.cashDiscountAmount = 0,
    this.description,
    this.attentionTo, this.ccTo, this.customerRef, this.deliveryTerm, this.deliveryPlace, this.paymentTerm,
    this.dim1Id, this.dim2Id, this.dim3Id, this.dim4Id, this.dim5Id,
    this.branchId,
    this.branchCode,
    this.branchNameThai,
    this.docCode,
    this.docNameThai,
    this.docNameEng,
    this.isAutoNumbering,
    this.createdAt,
    this.updatedAt,
    this.createdBy,
    this.updatedBy,
    this.details = const [],
    this.salespersons = const [],
    this.approvals = const [],
  });

  factory QuoteTransactionHeader.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic v) => double.tryParse(v?.toString() ?? '0') ?? 0;
    return QuoteTransactionHeader(
      id: json['id'] ?? 0,
      docId: json['doc_id'] ?? 0,
      docNo: json['doc_no'] ?? 'AUTO',
      docDate: parseLocalDate(json['doc_date']),
      preparedBy: json['prepared_by'],
      preparedByName: json['prepared_by_name'],
      customerId: json['customer_id'],
      customerCode: json['customer_code'] ?? json['c_customer_code'],
      customerNameTh: json['customer_name_th'] ?? json['c_customer_name_th'],
      customerNameEn: json['customer_name_en'],
      warehouseId: json['warehouse_id'],
      warehouseCode: json['warehouse_code'],
      warehouseNameTh: json['warehouse_name_th'],
      warehouseNameEn: json['warehouse_name_en'],
      currencyId: json['currency_id'],
      currencyCode: json['currency_code'],
      exchangeRate: toDouble(json['exchange_rate']) == 0 ? 1 : toDouble(json['exchange_rate']),
      validUntilDate: json['valid_until_date'] != null ? parseLocalDate(json['valid_until_date']) : null,
      status: json['status'] ?? 'Draft',
      approvalMode: json['approval_mode'] ?? 'ALL',
      voidReason: json['void_reason'],
      lostReasonId: (json['lost_reason_id'] as num?)?.toInt(),
      actions: DocActions.fromJson(json),
      totalQty: toDouble(json['total_qty']),
      totalValueLc: toDouble(json['total_value_lc']),
      totalAmountLc: toDouble(json['total_amount_lc']),
      priceIncludesVat: json['price_includes_vat'] == true,
      billDiscountPercent: toDouble(json['bill_discount_percent']),
      cashDiscountAmount: toDouble(json['cash_discount_amount']),
      description: json['description'],
      attentionTo: json['attention_to'], ccTo: json['cc_to'], customerRef: json['customer_ref'],
      deliveryTerm: json['delivery_term'], deliveryPlace: json['delivery_place'], paymentTerm: json['payment_term'],
      dim1Id: json['dim1_id'], dim2Id: json['dim2_id'], dim3Id: json['dim3_id'],
      dim4Id: json['dim4_id'], dim5Id: json['dim5_id'],
      branchId: json['branch_id'],
      branchCode: json['branch_code'],
      branchNameThai: json['branch_name_thai'],
      docCode: json['doc_code'] ?? json['d_doc_code'],
      docNameThai: json['doc_name_thai'],
      docNameEng: json['doc_name_eng'],
      isAutoNumbering: json['is_auto_numbering'],
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'].toString())?.toLocal() : null,
      updatedAt: json['updated_at'] != null ? DateTime.tryParse(json['updated_at'].toString())?.toLocal() : null,
      createdBy: json['created_by'],
      updatedBy: json['updated_by'],
      details: (json['details'] as List<dynamic>? ?? []).map((e) => QuoteTransactionDetail.fromJson(e as Map<String, dynamic>)).toList(),
      salespersons: DocSalesperson.listFromJson(json['salespersons']),
      approvals: DocApprovalStep.listFromJson(json['approvals']),
    );
  }

  Map<String, dynamic> toJson() => {
        'doc_id': docId,
        'doc_no': docNo,
        'doc_date': formatLocalDate(docDate),
        if (customerId != null) 'customer_id': customerId,
        if (warehouseId != null) 'warehouse_id': warehouseId,
        if (currencyId != null) 'currency_id': currencyId,
        if (currencyCode != null) 'currency_code': currencyCode,
        'exchange_rate': exchangeRate,
        'price_includes_vat': priceIncludesVat,
        'bill_discount_percent': billDiscountPercent,
        'cash_discount_amount': cashDiscountAmount,
        if (validUntilDate != null) 'valid_until_date': formatLocalDate(validUntilDate!),
        if (description != null) 'description': description,
        // ส่งทุกช่องเสมอ (ว่าง = ล้างค่า)
        'attention_to': attentionTo ?? '', 'cc_to': ccTo ?? '', 'customer_ref': customerRef ?? '',
        'delivery_term': deliveryTerm ?? '', 'delivery_place': deliveryPlace ?? '', 'payment_term': paymentTerm ?? '',
        // ส่งทุกช่องเสมอ — backend เขียนทับมิติด้วยค่าที่ส่งมา
        'dim1_id': dim1Id, 'dim2_id': dim2Id, 'dim3_id': dim3Id, 'dim4_id': dim4Id, 'dim5_id': dim5Id,
        if (branchId != null) 'branch_id': branchId,
        if (createdBy != null) 'created_by': createdBy,
        if (updatedBy != null) 'updated_by': updatedBy,
      };
}

class QuoteTransactionDetail {
  final int? id;
  final int? headerId;
  final int lineNo;
  final int itemId;
  final String? itemCode;
  final String? itemName;
  final int? uomId;
  final String? uomCode;
  final String? uomNameTh, uomNameEn;
  final double conversionFactor; // จำนวนหน่วยหลักต่อ 1 หน่วยของบรรทัด ณ ตอนบันทึก (1 = หน่วยหลัก/ใบเก่า)
  final double qtyQuoted;
  final double unitPriceFc;
  final double discountPercent; // % เทียบเท่าของส่วนลดรวม (ใบสั่งขายที่ดึงจากใบเสนอราคาใช้ค่านี้)
  // ส่วนลดเอกสารขาย (หน่วยราคาที่กรอก): ขั้นบันได "10+5+2", ส่วนลดเงินของบรรทัด, ส่วนที่ปันมาจากท้ายบิล, รวม
  final String? discountText;
  final double lineDiscountAmount;
  final double billDiscountAmount;
  final double? discountAmount;
  final String? vatType; // ว่าง = ใบเสนอราคาก่อนมี VAT ต่อบรรทัด (ใช้ VAT ตั้งต้นของสินค้า)
  final double vatRate;
  final double totalValueLc;
  final double qtyConverted; // computed server-side — จำนวนที่แปลงเป็น SO แล้ว (ref_quote_detail_id, SO ไม่ Void)
  final String? description;

  double get qtyRemaining => qtyQuoted - qtyConverted;

  const QuoteTransactionDetail({
    this.id,
    this.headerId,
    required this.lineNo,
    required this.itemId,
    this.itemCode,
    this.itemName,
    this.uomId,
    this.uomCode,
    this.uomNameTh,
    this.uomNameEn,
    this.conversionFactor = 1,
    this.qtyQuoted = 0,
    this.unitPriceFc = 0,
    this.discountPercent = 0,
    this.discountText,
    this.lineDiscountAmount = 0,
    this.billDiscountAmount = 0,
    this.discountAmount,
    this.vatType,
    this.vatRate = 0,
    this.totalValueLc = 0,
    this.qtyConverted = 0,
    this.description,
  });

  factory QuoteTransactionDetail.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic v) => double.tryParse(v?.toString() ?? '0') ?? 0;
    return QuoteTransactionDetail(
      id: json['id'],
      headerId: json['header_id'],
      lineNo: json['line_no'] ?? 0,
      itemId: json['item_id'] ?? 0,
      itemCode: json['item_code'],
      itemName: json['item_name'],
      uomId: json['uom_id'],
      uomCode: json['uom_code'],
      uomNameTh: json['uom_name_th']?.toString(),
      uomNameEn: json['uom_name_en']?.toString(),
      conversionFactor: json['conversion_factor'] == null ? 1 : toDouble(json['conversion_factor']),
      qtyQuoted: toDouble(json['qty_quoted']),
      unitPriceFc: toDouble(json['unit_price_fc']),
      discountPercent: toDouble(json['discount_percent']),
      discountText: json['discount_text'],
      lineDiscountAmount: toDouble(json['line_discount_amount']),
      billDiscountAmount: toDouble(json['bill_discount_amount']),
      discountAmount: json['discount_amount'] == null ? null : toDouble(json['discount_amount']),
      vatType: json['vat_type'],
      vatRate: toDouble(json['vat_rate']),
      totalValueLc: toDouble(json['total_value_lc']),
      qtyConverted: toDouble(json['qty_converted']),
      description: json['description'],
    );
  }

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'line_no': lineNo,
        'item_id': itemId,
        if (itemCode != null) 'item_code': itemCode,
        if (itemName != null) 'item_name': itemName,
        if (uomId != null) 'uom_id': uomId,
        'qty_quoted': qtyQuoted,
        'unit_price_fc': unitPriceFc,
        'discount_percent': discountPercent,
        if (discountText != null) 'discount_text': discountText,
        if (discountText != null) 'line_discount_amount': lineDiscountAmount,
        'vat_type': vatType,
        'vat_rate': vatRate,
        if (description != null) 'description': description,
      };
}
