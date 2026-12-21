// lib/po/models/po_transaction.dart — ใบสั่งซื้อ (Purchase Order, sys_module='51')
import '../../utils/date_utils.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/models/sa_doc_approval.dart';
import '../../utils/order_ref_picker.dart';

const Map<String, String> poTransactionStatusLabelsTh = {
  'Draft': 'ร่าง',
  'Submitted': 'รออนุมัติ',
  'Rejected': 'ถูกปฏิเสธ',
  'Approved': 'อนุมัติแล้ว',
  'PartiallyReceived': 'รับสินค้าบางส่วน',
  'FullyReceived': 'รับสินค้าครบแล้ว',
  'Closed': 'ปิดแล้ว',
  'Void': 'ยกเลิก',
  'Deleted': 'ลบแล้ว',
};

const Map<String, String> poTransactionStatusLabelsEn = {
  'Draft': 'Draft',
  'Submitted': 'Submitted',
  'Rejected': 'Rejected',
  'Approved': 'Approved',
  'PartiallyReceived': 'Partially Received',
  'FullyReceived': 'Fully Received',
  'Closed': 'Closed',
  'Void': 'Void',
  'Deleted': 'Deleted',
};

String poTransactionStatusLabel(String s, bool isEnglish) =>
    (isEnglish ? poTransactionStatusLabelsEn[s] : poTransactionStatusLabelsTh[s]) ?? s;

class PoTransactionHeader {
  final int id;
  final int docId;
  final String docNo;
  final DateTime docDate;
  final int vendorId;
  final String? vendorCode;
  final String? vendorNameTh;
  final String? vendorNameEn; // จากรายการ (list) — ชื่อภาษาอังกฤษ
  final int warehouseId;
  final String? warehouseCode;
  final String? warehouseNameTh;
  final String? warehouseNameEn;
  final int? currencyId;
  final String? currencyCode;
  final double exchangeRate;
  final DateTime? dueDate;
  final DateTime? deliveryDate; // วันที่สัญญาส่งของ (ค่าตั้งต้นของบรรทัด) — ต่างจาก dueDate = ครบกำหนดจ่าย
  // ระยะเครดิต (เดือน/วัน) — ค่าเริ่มต้นจากผู้ขาย; ใบตั้งหนี้ที่ GRN สร้างใช้ค่านี้ (null = ใช้ของผู้ขาย)
  final int? creditTermMonths;
  final int? creditTermDays;
  final String status;
  final double totalQty;
  final double totalValueLc; // หลังส่วนลด ก่อน VAT (บาท)
  final double vatAmountLc;
  final double totalAmountLc; // รวม VAT (บาท)
  // ราคาที่กรอกรวม VAT (user-approved 2026-10-31) — ส่งต่อไปใบรับสินค้าที่ดึงรายการ
  final bool priceIncludesVat;
  final String? description;
  final int? branchId;
  final String? branchCode;
  final String? branchNameThai;
  final DateTime? approvedAt;
  final String? approvedBy;
  final String? voidReason;
  // คิวผู้อนุมัติ (utils/docApproval.js) — ALL / ANY + ขั้นตอนแต่ละลำดับ
  final String? approvalMode;
  final List<DocApprovalStep> approvals;
  final List<OrderDeposit> deposits; // ใบมัดจำที่อ้างอิงใบสั่งนี้
  // ถอย / ยกเลิก / ลบ + ประวัติ (เฉพาะ fetchRow)
  final DocActions actions;
  final int? refPrId; // ใบขอซื้อ (PR) ต้นทาง — สะดวก/แสดงผลเท่านั้น
  final String? refPrDocNo;
  // มิติหัวเอกสาร — IM ที่รับสินค้าตามใบสั่งซื้อใช้มิตินี้ (ล็อก)
  final int? dim1Id, dim2Id, dim3Id, dim4Id, dim5Id;
  // From join
  final String? docCode;
  final String? docNameThai;
  final String? docNameEng;
  final bool? isAutoNumbering;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? createdBy;
  final String? updatedBy;
  final List<PoTransactionDetail> details;

  const PoTransactionHeader({
    this.id = 0,
    required this.docId,
    this.docNo = 'AUTO',
    required this.docDate,
    required this.vendorId,
    this.vendorCode,
    this.vendorNameTh,
    this.vendorNameEn,
    required this.warehouseId,
    this.warehouseCode,
    this.warehouseNameTh,
    this.warehouseNameEn,
    this.currencyId,
    this.currencyCode,
    this.exchangeRate = 1,
    this.dueDate,
    this.deliveryDate,
    this.creditTermMonths,
    this.creditTermDays,
    this.status = 'Draft',
    this.totalQty = 0,
    this.totalValueLc = 0,
    this.vatAmountLc = 0,
    this.totalAmountLc = 0,
    this.priceIncludesVat = false,
    this.description,
    this.branchId,
    this.branchCode,
    this.branchNameThai,
    this.approvedAt,
    this.approvedBy,
    this.voidReason,
    this.approvalMode,
    this.approvals = const [],
    this.deposits = const [],
    this.actions = const DocActions(),
    this.refPrId,
    this.refPrDocNo,
    this.dim1Id, this.dim2Id, this.dim3Id, this.dim4Id, this.dim5Id,
    this.docCode,
    this.docNameThai,
    this.docNameEng,
    this.isAutoNumbering,
    this.createdAt,
    this.updatedAt,
    this.createdBy,
    this.updatedBy,
    this.details = const [],
  });

  factory PoTransactionHeader.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic v) => double.tryParse(v?.toString() ?? '0') ?? 0;
    return PoTransactionHeader(
      id: json['id'] ?? 0,
      docId: json['doc_id'] ?? 0,
      docNo: json['doc_no'] ?? 'AUTO',
      docDate: parseLocalDate(json['doc_date']),
      vendorId: json['vendor_id'] ?? 0,
      vendorCode: json['vendor_code'] ?? json['v_vendor_code'],
      vendorNameTh: json['vendor_name_th'] ?? json['v_vendor_name_th'],
      vendorNameEn: json['vendor_name_en'],
      warehouseId: json['warehouse_id'] ?? 0,
      warehouseCode: json['warehouse_code'],
      warehouseNameTh: json['warehouse_name_th'],
      warehouseNameEn: json['warehouse_name_en'],
      currencyId: json['currency_id'],
      currencyCode: json['currency_code'],
      exchangeRate: toDouble(json['exchange_rate']) == 0 ? 1 : toDouble(json['exchange_rate']),
      dueDate: json['due_date'] != null ? parseLocalDate(json['due_date']) : null,
      deliveryDate: json['delivery_date'] != null ? parseLocalDate(json['delivery_date']) : null,
      creditTermMonths: int.tryParse(json['credit_term_months']?.toString() ?? ''),
      creditTermDays: int.tryParse(json['credit_term_days']?.toString() ?? ''),
      status: json['status'] ?? 'Draft',
      totalQty: toDouble(json['total_qty']),
      totalValueLc: toDouble(json['total_value_lc']),
      vatAmountLc: toDouble(json['vat_amount_lc']),
      totalAmountLc: toDouble(json['total_amount_lc']),
      priceIncludesVat: json['price_includes_vat'] == true,
      description: json['description'],
      branchId: json['branch_id'],
      branchCode: json['branch_code'],
      branchNameThai: json['branch_name_thai'],
      approvedAt: json['approved_at'] != null ? DateTime.tryParse(json['approved_at'].toString())?.toLocal() : null,
      approvedBy: json['approved_by'],
      voidReason: json['void_reason'],
      approvalMode: json['approval_mode'],
      approvals: DocApprovalStep.listFromJson(json['approvals']),
      deposits: OrderDeposit.listFromJson(json['deposits']),
      actions: DocActions.fromJson(json),
      refPrId: json['ref_pr_id'],
      refPrDocNo: json['ref_pr_doc_no'],
      dim1Id: json['dim1_id'], dim2Id: json['dim2_id'], dim3Id: json['dim3_id'],
      dim4Id: json['dim4_id'], dim5Id: json['dim5_id'],
      docCode: json['doc_code'] ?? json['d_doc_code'],
      docNameThai: json['doc_name_thai'],
      docNameEng: json['doc_name_eng'],
      isAutoNumbering: json['is_auto_numbering'],
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'].toString())?.toLocal() : null,
      updatedAt: json['updated_at'] != null ? DateTime.tryParse(json['updated_at'].toString())?.toLocal() : null,
      createdBy: json['created_by'],
      updatedBy: json['updated_by'],
      details: (json['details'] as List<dynamic>? ?? []).map((e) => PoTransactionDetail.fromJson(e as Map<String, dynamic>)).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'doc_id': docId,
        'doc_no': docNo,
        'doc_date': formatLocalDate(docDate),
        'vendor_id': vendorId,
        'warehouse_id': warehouseId,
        if (currencyId != null) 'currency_id': currencyId,
        if (currencyCode != null) 'currency_code': currencyCode,
        'exchange_rate': exchangeRate,
        'price_includes_vat': priceIncludesVat,
        if (dueDate != null) 'due_date': formatLocalDate(dueDate!),
        'delivery_date': deliveryDate == null ? null : formatLocalDate(deliveryDate!),
        'credit_term_months': creditTermMonths,
        'credit_term_days': creditTermDays,
        if (description != null) 'description': description,
        if (refPrId != null) 'ref_pr_id': refPrId,
        // ส่งทุกช่องเสมอ — backend เขียนทับมิติด้วยค่าที่ส่งมา
        'dim1_id': dim1Id, 'dim2_id': dim2Id, 'dim3_id': dim3Id, 'dim4_id': dim4Id, 'dim5_id': dim5Id,
        if (branchId != null) 'branch_id': branchId,
        if (createdBy != null) 'created_by': createdBy,
        if (updatedBy != null) 'updated_by': updatedBy,
      };
}

class PoTransactionDetail {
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
  final double qtyOrdered;
  final double unitPriceFc;
  final double discountPercent;
  final String? vatType; // ว่าง = ใบสั่งซื้อก่อนมี VAT ต่อบรรทัด (ใช้ VAT ตั้งต้นของสินค้า)
  final double vatRate;
  final double totalValueLc; // หลังส่วนลด ก่อน VAT (บาท)
  final double qtyReceived; // computed server-side — จำนวนที่รับแล้วผ่าน GRN ที่ Posted/Received (ref_po_detail_id)
  final int? refPrDetailId; // บรรทัดใบขอซื้อ (PR) ต้นทาง ถ้าบรรทัดนี้แปลงมาจาก PR
  final String? refPrDocNo; // เลขที่ใบขอซื้อของบรรทัดต้นทาง (join)
  final String? description;
  final DateTime? deliveryDate; // กำหนดส่งของบรรทัด — ว่าง = ตามหัวเอกสาร

  double get qtyRemaining => qtyOrdered - qtyReceived;

  const PoTransactionDetail({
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
    this.qtyOrdered = 0,
    this.unitPriceFc = 0,
    this.discountPercent = 0,
    this.vatType,
    this.vatRate = 0,
    this.totalValueLc = 0,
    this.qtyReceived = 0,
    this.refPrDetailId,
    this.refPrDocNo,
    this.description,
    this.deliveryDate,
  });

  factory PoTransactionDetail.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic v) => double.tryParse(v?.toString() ?? '0') ?? 0;
    return PoTransactionDetail(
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
      conversionFactor: double.tryParse(json['conversion_factor']?.toString() ?? '') ?? 1,
      qtyOrdered: toDouble(json['qty_ordered']),
      unitPriceFc: toDouble(json['unit_price_fc']),
      discountPercent: toDouble(json['discount_percent']),
      vatType: json['vat_type'],
      vatRate: toDouble(json['vat_rate']),
      totalValueLc: toDouble(json['total_value_lc']),
      qtyReceived: toDouble(json['qty_received']),
      refPrDetailId: json['ref_pr_detail_id'],
      refPrDocNo: json['ref_pr_doc_no']?.toString(),
      description: json['description'],
      deliveryDate: json['delivery_date'] != null ? parseLocalDate(json['delivery_date']) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'line_no': lineNo,
        'item_id': itemId,
        if (itemCode != null) 'item_code': itemCode,
        if (itemName != null) 'item_name': itemName,
        if (uomId != null) 'uom_id': uomId,
        'qty_ordered': qtyOrdered,
        'unit_price_fc': unitPriceFc,
        'discount_percent': discountPercent,
        'vat_type': vatType,
        'vat_rate': vatRate,
        if (refPrDetailId != null) 'ref_pr_detail_id': refPrDetailId,
        if (description != null) 'description': description,
        'delivery_date': deliveryDate == null ? null : formatLocalDate(deliveryDate!),
      };
}
