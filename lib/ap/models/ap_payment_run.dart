// lib/ap/models/ap_payment_run.dart
import '../../utils/date_utils.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/models/sa_doc_approval.dart';
import '../../cd/services/cd_currency_service.dart';
double _d(dynamic v, [double def = 0]) => v == null ? def : (v is num ? v.toDouble() : double.tryParse(v.toString()) ?? def);

const Map<String, String> apPaymentRunStatusLabels = {
  'Draft':     'ร่าง',
  'Submitted': 'รออนุมัติ',
  'Approved':  'อนุมัติแล้ว',
  'Rejected':  'ปฏิเสธ',
  'Completed': 'จ่ายแล้ว',
  'Void':      'ยกเลิก',
  'Deleted':   'ลบแล้ว',
};

const Map<String, String> apPaymentRunStatusLabelsEn = {
  'Draft':     'Draft',
  'Submitted': 'Submitted',
  'Approved':  'Approved',
  'Rejected':  'Rejected',
  'Completed': 'Paid',
  'Void':      'Void',
  'Deleted':   'Deleted',
};

String apPaymentRunStatusLabel(String s, bool isEnglish) =>
    (isEnglish ? apPaymentRunStatusLabelsEn[s] : apPaymentRunStatusLabels[s]) ?? s;

// ── Open invoice returned by open_invoices endpoint ───────────────────────────
class ApOpenInvoice {
  final int txnId;
  final String docNo;
  final DateTime docDate;
  final DateTime? dueDate;
  final String? refNo;
  final int vendorId;
  final String vendorCode;
  final String vendorNameTh;
  final String? vendorNameEn;
  final double totalAmountLc;
  final double balanceAmountLc;
  final String currencyCode;
  final double exchangeRate;
  final String? bankName;
  final String? bankBranchName;
  final String? accountNumber;
  final String? accountName;
  /// อยู่ในใบขออนุมัติจ่าย/ชุดจ่ายอื่นที่ยังไม่จ่าย (เลขที่) — null = เลือกได้
  final String? inRef;

  /// เฟส 3: ระงับการจ่ายรายผู้ขาย / รายใบ (เหตุผล) และการเปลี่ยนบัญชีผู้ขายที่ยังมีผล ('Pending' รออนุมัติ / 'Approved' อยู่ในช่วงพักโอน)
  final bool vendorHold;
  final String? vendorHoldReason;
  final bool invoiceHold;
  final String? invoiceHoldReason;
  final String? bankChangeStatus;

  const ApOpenInvoice({
    required this.txnId,
    required this.docNo,
    required this.docDate,
    this.dueDate,
    this.refNo,
    required this.vendorId,
    required this.vendorCode,
    required this.vendorNameTh,
    this.vendorNameEn,
    required this.totalAmountLc,
    required this.balanceAmountLc,
    this.currencyCode = 'THB',
    this.exchangeRate = 1.0,
    this.bankName,
    this.bankBranchName,
    this.accountNumber,
    this.accountName,
    this.inRef,
    this.vendorHold = false,
    this.vendorHoldReason,
    this.invoiceHold = false,
    this.invoiceHoldReason,
    this.bankChangeStatus,
  });

  factory ApOpenInvoice.fromJson(Map<String, dynamic> json) => ApOpenInvoice(
        txnId: json['txn_id'] as int,
        docNo: json['doc_no'] ?? '',
        docDate: parseLocalDate(json['doc_date']),
        dueDate: parseLocalDateNullable(json['due_date']),
        refNo: json['ref_no'],
        vendorId: json['vendor_id'] as int,
        vendorCode: json['vendor_code'] ?? '',
        vendorNameTh: json['vendor_name_th'] ?? '',
        vendorNameEn: json['vendor_name_en'],
        totalAmountLc: _d(json['total_amount_lc']),
        balanceAmountLc: _d(json['balance_amount_lc']),
        currencyCode: json['currency_code'] ?? CurrencyService.baseCode,
        exchangeRate: _d(json['exchange_rate'], 1.0),
        bankName: json['bank_name'],
        bankBranchName: json['bank_branch_name'],
        accountNumber: json['account_number'],
        accountName: json['account_name'],
        inRef: (json['in_run_no'] ?? json['in_bulk_no'])?.toString(),
        vendorHold: json['vendor_hold'] == true,
        vendorHoldReason: json['vendor_hold_reason']?.toString(),
        invoiceHold: json['invoice_hold'] == true,
        invoiceHoldReason: json['invoice_hold_reason']?.toString(),
        bankChangeStatus: json['bank_change_status']?.toString(),
      );
}

// ── Payment run detail line ───────────────────────────────────────────────────
class ApPaymentRunLine {
  final int? id;
  final int? runId;
  final int apTransactionId;
  final int vendorId;
  final String vendorCode;
  final String vendorNameTh;
  final String? bankName;
  final String? bankBranchName;
  final String? accountNumber;
  final String? accountName;
  final String invoiceNo;
  final DateTime? invoiceDate;
  final DateTime? dueDate;
  final double invoiceAmountLc;
  final double paymentAmountLc;
  final String currencyCode;
  final double exchangeRate;
  final int sortOrder;

  const ApPaymentRunLine({
    this.id,
    this.runId,
    required this.apTransactionId,
    required this.vendorId,
    required this.vendorCode,
    required this.vendorNameTh,
    this.bankName,
    this.bankBranchName,
    this.accountNumber,
    this.accountName,
    required this.invoiceNo,
    this.invoiceDate,
    this.dueDate,
    required this.invoiceAmountLc,
    required this.paymentAmountLc,
    this.currencyCode = 'THB',
    this.exchangeRate = 1.0,
    this.sortOrder = 0,
  });

  factory ApPaymentRunLine.fromJson(Map<String, dynamic> json) => ApPaymentRunLine(
        id: json['id'],
        runId: json['run_id'],
        apTransactionId: json['ap_transaction_id'] as int,
        vendorId: json['vendor_id'] as int,
        vendorCode: json['vendor_code'] ?? '',
        vendorNameTh: json['vendor_name_th'] ?? '',
        bankName: json['bank_name'],
        bankBranchName: json['bank_branch_name'],
        accountNumber: json['account_number'],
        accountName: json['account_name'],
        invoiceNo: json['invoice_no'] ?? '',
        invoiceDate: parseLocalDateNullable(json['invoice_date']),
        dueDate: parseLocalDateNullable(json['due_date']),
        invoiceAmountLc: _d(json['invoice_amount_lc']),
        paymentAmountLc: _d(json['payment_amount_lc']),
        currencyCode: json['currency_code'] ?? CurrencyService.baseCode,
        exchangeRate: _d(json['exchange_rate'], 1.0),
        sortOrder: json['sort_order'] ?? 0,
      );

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        if (runId != null) 'run_id': runId,
        'ap_transaction_id': apTransactionId,
        'vendor_id': vendorId,
        'vendor_code': vendorCode,
        'vendor_name_th': vendorNameTh,
        'bank_name': bankName,
        'bank_branch_name': bankBranchName,
        'account_number': accountNumber,
        'account_name': accountName,
        'invoice_no': invoiceNo,
        'invoice_date': invoiceDate != null ? formatLocalDate(invoiceDate!) : null,
        'due_date': dueDate != null ? formatLocalDate(dueDate!) : null,
        'invoice_amount_lc': invoiceAmountLc,
        'payment_amount_lc': paymentAmountLc,
        'currency_code': currencyCode,
        'exchange_rate': exchangeRate,
        'sort_order': sortOrder,
      };

  ApPaymentRunLine copyWith({double? paymentAmountLc}) => ApPaymentRunLine(
        id: id,
        runId: runId,
        apTransactionId: apTransactionId,
        vendorId: vendorId,
        vendorCode: vendorCode,
        vendorNameTh: vendorNameTh,
        bankName: bankName,
        bankBranchName: bankBranchName,
        accountNumber: accountNumber,
        accountName: accountName,
        invoiceNo: invoiceNo,
        invoiceDate: invoiceDate,
        dueDate: dueDate,
        invoiceAmountLc: invoiceAmountLc,
        paymentAmountLc: paymentAmountLc ?? this.paymentAmountLc,
        currencyCode: currencyCode,
        exchangeRate: exchangeRate,
        sortOrder: sortOrder,
      );
}

// ── การหักต่อผู้ขาย (หัก ณ ที่จ่าย / หักมัดจำ) — เฟส 2 การจ่ายชำระใหม่ 2026-12-25 ─────────────
class ApPaymentRunDeduction {
  final int vendorId;

  /// 'WHT' / 'ADVANCE' / 'CN' (หักใบลดหนี้ — advanceId/advanceDocNo = ใบลดหนี้)
  final String kind;
  final int? whtTypeId;
  final String? whtType;
  final String? incomeType;
  final double whtRate;
  final double baseAmountLc;
  final int? advanceId;
  final String? advanceDocNo;
  final double amountLc;

  const ApPaymentRunDeduction({
    required this.vendorId,
    required this.kind,
    this.whtTypeId,
    this.whtType,
    this.incomeType,
    this.whtRate = 0,
    this.baseAmountLc = 0,
    this.advanceId,
    this.advanceDocNo,
    required this.amountLc,
  });

  bool get isWht => kind == 'WHT';
  bool get isAdvance => kind == 'ADVANCE';
  bool get isCn => kind == 'CN';

  factory ApPaymentRunDeduction.fromJson(Map<String, dynamic> j) => ApPaymentRunDeduction(
        vendorId: j['vendor_id'] as int,
        kind: (j['kind'] ?? 'WHT').toString(),
        whtTypeId: j['wht_type_id'] as int?,
        whtType: j['wht_type']?.toString(),
        incomeType: j['income_type']?.toString(),
        whtRate: _d(j['wht_rate']),
        baseAmountLc: _d(j['base_amount_lc']),
        advanceId: j['advance_id'] as int?,
        advanceDocNo: j['advance_doc_no']?.toString(),
        amountLc: _d(j['amount_lc']),
      );

  Map<String, dynamic> toJson() => {
        'vendor_id': vendorId,
        'kind': kind,
        'wht_type_id': whtTypeId,
        'wht_type': whtType,
        'income_type': incomeType,
        'wht_rate': whtRate,
        'base_amount_lc': baseAmountLc,
        'advance_id': advanceId,
        'advance_doc_no': advanceDocNo,
        'amount_lc': amountLc,
      };
}

/// ประเภทภาษีหัก ณ ที่จ่าย (ตัวเลือกในหน้าต่างการหัก)
class ApRunWhtType {
  final int id;
  final String code, name;
  final String? nameEn, incomeType;
  final double rate;
  const ApRunWhtType(this.id, this.code, this.name, this.nameEn, this.incomeType, this.rate);
  String label(bool e) =>
      '$code  ${e && (nameEn ?? '').isNotEmpty ? nameEn : name} (${rate.toStringAsFixed(rate % 1 == 0 ? 0 : 2)}%)';
  factory ApRunWhtType.fromJson(Map<String, dynamic> j) => ApRunWhtType(j['id'] as int, (j['wht_code'] ?? '').toString(),
      (j['wht_name'] ?? '').toString(), j['wht_name_en']?.toString(), j['income_type']?.toString(), _d(j['wht_rate']));
}

/// ใบจ่ายเงินมัดจำของผู้ขายที่ยังหักได้
class ApRunAdvance {
  final int id;
  final String docNo;
  final DateTime? docDate;
  final String? refPoDocNo;

  /// ยอดที่ยังหักได้ (คงเหลือ - ที่ใบขออนุมัติจ่ายอื่นกันไว้)
  final double availableLc;
  const ApRunAdvance(this.id, this.docNo, this.docDate, this.refPoDocNo, this.availableLc);
  factory ApRunAdvance.fromJson(Map<String, dynamic> j) => ApRunAdvance(j['id'] as int, (j['doc_no'] ?? '').toString(),
      parseLocalDateNullable(j['doc_date']), j['ref_po_doc_no']?.toString(), _d(j['available_lc']));
}

/// บัญชีธนาคารที่จ่าย (ไม่รวมกองเงินสดย่อย)
class ApRunBankAccount {
  final int id;
  final String code, nameTh, number;
  final String? nameEn, bankTh, bankEn;
  const ApRunBankAccount(this.id, this.code, this.nameTh, this.number, this.nameEn, this.bankTh, this.bankEn);
  String label(bool e) => [code, (e ? (bankEn ?? bankTh) : bankTh) ?? '', number].where((x) => x.isNotEmpty).join('  ');
  factory ApRunBankAccount.fromJson(Map<String, dynamic> j) => ApRunBankAccount(
      j['id'] as int,
      (j['account_code'] ?? '').toString(),
      (j['account_name_th'] ?? '').toString(),
      (j['account_number'] ?? '').toString(),
      j['account_name_en']?.toString(),
      j['bank_name_th']?.toString(),
      j['bank_name_en']?.toString());
}

// ── Payment run header ────────────────────────────────────────────────────────
class ApPaymentRun {
  final int? id;
  final String? runNumber;
  final DateTime runDate;
  final String? description;
  final int? bankFileFormatId;
  final String? bankFileFormatCode;
  final String? bankFileFormatName;
  final int? checkPrintConfigId;
  final String? checkPrintConfigName;
  final DateTime? paymentDate;
  final int? paymentMethodId;
  final String? paymentMethodCode;
  final String? paymentMethodName;
  final DateTime? dueDateFilter;
  /// ยอดจ่ายสุทธิ (หลังหัก ณ ที่จ่าย/มัดจำ = เงินออกจริง)
  final double totalAmountLc;
  /// ยอดจ่ายก่อนหัก (รวมยอดจ่ายใบตั้งหนี้)
  final double grossAmountLc;
  /// จ่ายจากบัญชีธนาคาร (ต้องระบุเมื่อโอน/เช็ค)
  final int? cmBankAccountId;
  final String status;
  final List<ApPaymentRunLine> lines;
  final List<ApPaymentRunDeduction> deductions;
  // คิวผู้อนุมัติที่ตารางกลาง doc_approval — ALL / ANY + ขั้นตอนแต่ละลำดับ
  final String? approvalMode;
  final List<DocApprovalStep> approvals;
  final String? voidReason;

  /// เฟส 3: เหตุที่ผู้ใช้นี้ส่งชำระ (ปล่อยจ่าย) ไม่ได้ตามนโยบายผู้ปล่อยจ่าย — null = ได้
  final String? releaseBlock;
  // ถอย / ยกเลิก / ลบ + ประวัติ (เฉพาะ fetchRow)
  final DocActions actions;
  final int? glEntryId;
  final String? glDocNo;
  final String? createdBy;
  final String? updatedBy;

  const ApPaymentRun({
    this.id,
    this.runNumber,
    required this.runDate,
    this.description,
    this.bankFileFormatId,
    this.bankFileFormatCode,
    this.bankFileFormatName,
    this.checkPrintConfigId,
    this.checkPrintConfigName,
    this.paymentDate,
    this.paymentMethodId,
    this.paymentMethodCode,
    this.paymentMethodName,
    this.dueDateFilter,
    this.totalAmountLc = 0,
    this.grossAmountLc = 0,
    this.cmBankAccountId,
    this.status = 'Draft',
    this.lines = const [],
    this.deductions = const [],
    this.approvalMode,
    this.approvals = const [],
    this.voidReason,
    this.releaseBlock,
    this.actions = const DocActions(),
    this.glEntryId,
    this.glDocNo,
    this.createdBy,
    this.updatedBy,
  });

  factory ApPaymentRun.fromJson(Map<String, dynamic> json) => ApPaymentRun(
        id: json['id'],
        runNumber: json['run_number'],
        runDate: parseLocalDate(json['run_date']),
        description: json['description'],
        bankFileFormatId: json['bank_file_format_id'],
        bankFileFormatCode: json['bank_file_format_code'],
        bankFileFormatName: json['bank_file_format_name'],
        checkPrintConfigId: json['check_print_config_id'],
        checkPrintConfigName: json['check_print_config_name'],
        paymentDate: parseLocalDateNullable(json['payment_date']),
        paymentMethodId: json['payment_method_id'],
        paymentMethodCode: json['payment_method_code'],
        paymentMethodName: json['payment_method_name'],
        dueDateFilter: parseLocalDateNullable(json['due_date_filter']),
        totalAmountLc: _d(json['total_amount_lc'], 0),
        grossAmountLc: _d(json['gross_amount_lc'] ?? json['total_amount_lc'], 0),
        cmBankAccountId: json['cm_bank_account_id'] as int?,
        status: json['status'] ?? 'Draft',
        lines: (json['lines'] as List<dynamic>? ?? [])
            .map((e) => ApPaymentRunLine.fromJson(e as Map<String, dynamic>))
            .toList(),
        deductions: (json['deductions'] as List<dynamic>? ?? [])
            .map((e) => ApPaymentRunDeduction.fromJson(e as Map<String, dynamic>))
            .toList(),
        approvalMode: json['approval_mode'] as String?,
        approvals: DocApprovalStep.listFromJson(json['approvals']),
        voidReason: json['void_reason'],
        releaseBlock: json['release_block']?.toString(),
        actions: DocActions.fromJson(json),
        glEntryId: json['gl_entry_id'],
        glDocNo: json['gl_doc_no'],
        createdBy: json['created_by'],
        updatedBy: json['updated_by'],
      );

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'run_date': formatLocalDate(runDate),
        'description': description,
        'bank_file_format_id': bankFileFormatId,
        'check_print_config_id': checkPrintConfigId,
        'payment_date': paymentDate != null ? formatLocalDate(paymentDate!) : null,
        'payment_method_id': paymentMethodId,
        'due_date_filter': dueDateFilter != null ? formatLocalDate(dueDateFilter!) : null,
        'cm_bank_account_id': cmBankAccountId,
        'lines': lines.map((l) => l.toJson()).toList(),
        'deductions': deductions.map((d) => d.toJson()).toList(),
      };
}
