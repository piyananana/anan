// lib/cm/models/cm_bank_statement.dart

import '../../utils/date_utils.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../cd/services/cd_currency_service.dart';

double _d(dynamic v) => double.tryParse(v?.toString() ?? '') ?? 0;
double? _dn(dynamic v) => v == null ? null : double.tryParse(v.toString());

class CmBankStatement {
  final int id;
  final int? bankAccountId;
  final String? bankAccountCode;
  final String? bankAccountName;
  final String? bankAccountNameEn;
  final String? bankName;
  final String? bankShortName;
  final DateTime statementDateFrom;
  final DateTime statementDateTo;
  final double openingBalance;
  final double closingBalance;
  final String currencyCode;
  final String status; // Draft / Confirmed / Voided / Deleted
  final String? fileName;
  final String? notes;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  // ยอดรวมจากบรรทัด — difference = ยกมา + ฝาก − ถอน − ยอดปิด (ต้องเป็น 0 จึงยืนยันได้)
  final int lineCount;
  final int reconciledCount;
  final double totalDeposit;
  final double totalWithdrawal;
  final double difference;
  // จาก GET /cm_bank_statement/:id — Statement ก่อนหน้า, ช่วงวันที่ซ้อน, เหตุที่ทำรายการไม่ได้ (null = ทำได้) และประวัติ
  final String? overlaps;
  final double? prevClosingBalance;
  final DateTime? prevStatementDateTo;
  final String? confirmBlock;
  final String? confirmBlockRef;
  final String? reverseBlock;
  final String? voidBlock;
  final String? deleteBlock;
  final List<DocReverseLog> reverseHistory;

  const CmBankStatement({
    required this.id,
    this.bankAccountId,
    this.bankAccountCode,
    this.bankAccountName,
    this.bankAccountNameEn,
    this.bankName,
    this.bankShortName,
    required this.statementDateFrom,
    required this.statementDateTo,
    required this.openingBalance,
    required this.closingBalance,
    required this.currencyCode,
    required this.status,
    this.fileName,
    this.notes,
    this.createdAt,
    this.updatedAt,
    this.lineCount = 0,
    this.reconciledCount = 0,
    this.totalDeposit = 0,
    this.totalWithdrawal = 0,
    this.difference = 0,
    this.overlaps,
    this.prevClosingBalance,
    this.prevStatementDateTo,
    this.confirmBlock,
    this.confirmBlockRef,
    this.reverseBlock,
    this.voidBlock,
    this.deleteBlock,
    this.reverseHistory = const [],
  });

  bool get isDraft     => status == 'Draft';
  bool get isConfirmed => status == 'Confirmed';
  bool get isVoided    => status == 'Voided';
  bool get isDeleted   => status == 'Deleted';

  /// ยอดยกมาไม่ตรงกับยอดปิดของ Statement ที่ยืนยันแล้วก่อนหน้า (เตือนเท่านั้น)
  bool get openingMismatch => prevClosingBalance != null && (prevClosingBalance! - openingBalance).abs() >= 0.005;

  String accountName(bool isEnglish) =>
      isEnglish && (bankAccountNameEn ?? '').isNotEmpty ? bankAccountNameEn! : (bankAccountName ?? '');

  factory CmBankStatement.fromJson(Map<String, dynamic> j) => CmBankStatement(
    id:                  j['id'] as int,
    bankAccountId:       j['bank_account_id'] as int?,
    bankAccountCode:     j['bank_account_code'] as String?,
    bankAccountName:     j['bank_account_name'] as String?,
    bankAccountNameEn:   j['bank_account_name_en'] as String?,
    bankName:            j['bank_name'] as String?,
    bankShortName:       j['bank_short_name'] as String?,
    statementDateFrom:   parseLocalDate(j['statement_date_from']),
    statementDateTo:     parseLocalDate(j['statement_date_to']),
    openingBalance:      _d(j['opening_balance']),
    closingBalance:      _d(j['closing_balance']),
    currencyCode:        (j['account_currency_code'] ?? j['currency_code']) as String? ?? CurrencyService.baseCode,
    status:              j['status'] as String? ?? 'Draft',
    fileName:            j['file_name'] as String?,
    notes:               j['notes'] as String?,
    createdAt:           j['created_at'] != null ? DateTime.tryParse(j['created_at'].toString())?.toLocal() : null,
    updatedAt:           j['updated_at'] != null ? DateTime.tryParse(j['updated_at'].toString())?.toLocal() : null,
    lineCount:           (j['line_count'] as num?)?.toInt() ?? 0,
    reconciledCount:     (j['reconciled_count'] as num?)?.toInt() ?? 0,
    totalDeposit:        _d(j['total_deposit']),
    totalWithdrawal:     _d(j['total_withdrawal']),
    difference:          _d(j['difference']),
    overlaps:            j['overlaps'] as String?,
    prevClosingBalance:  _dn(j['prev_closing_balance']),
    prevStatementDateTo: parseLocalDateNullable(j['prev_statement_date_to']),
    confirmBlock:        j['confirm_block'] as String?,
    confirmBlockRef:     j['confirm_block_ref'] as String?,
    reverseBlock:        j['reverse_block'] as String?,
    voidBlock:           j['void_block'] as String?,
    deleteBlock:         j['delete_block'] as String?,
    reverseHistory:      DocReverseLog.listFromJson(j['reverse_history']),
  );
}

const Map<String, String> cmStmtStatusOptions = {
  'Draft':     'ร่าง',
  'Confirmed': 'ยืนยันแล้ว',
  'Voided':    'ยกเลิก',
  'Deleted':   'ลบแล้ว',
};

const Map<String, String> cmStmtStatusOptionsEng = {
  'Draft':     'Draft',
  'Confirmed': 'Confirmed',
  'Voided':    'Voided',
  'Deleted':   'Deleted',
};

String cmStmtStatusLabel(String s, bool isEnglish) =>
    (isEnglish ? cmStmtStatusOptionsEng[s] : cmStmtStatusOptions[s]) ?? s;

// ---------------------------------------------------------------------------

/// เอกสารที่จับคู่กับบรรทัด Statement (หนึ่งบรรทัดจับคู่ได้หลายเอกสาร)
class CmMatchedDoc {
  final String type; // RECEIPT / PAYMENT
  final int id;
  final String? docNo;
  final String? checkNo;
  const CmMatchedDoc({required this.type, required this.id, this.docNo, this.checkNo});

  String get label => [docNo, if ((checkNo ?? '').isNotEmpty) checkNo].whereType<String>().where((s) => s.isNotEmpty).join(' / ');

  factory CmMatchedDoc.fromJson(Map<String, dynamic> j) => CmMatchedDoc(
        type: j['type'] as String? ?? '',
        id: j['id'] as int,
        docNo: j['doc_no'] as String?,
        checkNo: j['check_no'] as String?,
      );

  static List<CmMatchedDoc> listFromJson(dynamic v) =>
      v is List ? [for (final x in v) CmMatchedDoc.fromJson(Map<String, dynamic>.from(x as Map))] : const [];
}

class CmBankStatementLine {
  final int id;
  final int statementId;
  final DateTime lineDate;
  final String? description;
  final double withdrawalAmount;
  final double depositAmount;
  final double balance;
  final String? reference;
  final bool isReconciled;
  final DateTime? reconcileDate;
  final List<CmMatchedDoc> matchedDocs;
  // ธุรกรรม CM ร่างที่สร้างจากบรรทัดนี้ (ปุ่ม "บันทึกค่าธรรมเนียม" ในหน้ากระทบยอด)
  final int? feeCmTransactionId;
  final String? feeDocNo;
  final String? feeDocStatus;

  const CmBankStatementLine({
    required this.id,
    required this.statementId,
    required this.lineDate,
    this.description,
    required this.withdrawalAmount,
    required this.depositAmount,
    required this.balance,
    this.reference,
    required this.isReconciled,
    this.reconcileDate,
    this.matchedDocs = const [],
    this.feeCmTransactionId,
    this.feeDocNo,
    this.feeDocStatus,
  });

  bool get isDeposit => depositAmount > 0;
  double get amount => isDeposit ? depositAmount : withdrawalAmount;
  bool get hasLiveFee => feeCmTransactionId != null && !['Voided', 'Deleted'].contains(feeDocStatus ?? 'Deleted');

  factory CmBankStatementLine.fromJson(Map<String, dynamic> j) => CmBankStatementLine(
    id:                 j['id'] as int,
    statementId:        j['statement_id'] as int,
    lineDate:           parseLocalDate(j['line_date']),
    description:        j['description'] as String?,
    withdrawalAmount:   _d(j['withdrawal_amount']),
    depositAmount:      _d(j['deposit_amount']),
    balance:            _d(j['balance']),
    reference:          j['reference'] as String?,
    isReconciled:       j['is_reconciled'] == true || j['is_reconciled'] == 'true',
    reconcileDate:      parseLocalDateNullable(j['reconcile_date']),
    matchedDocs:        CmMatchedDoc.listFromJson(j['matched_docs']),
    feeCmTransactionId: j['fee_cm_transaction_id'] as int?,
    feeDocNo:           j['fee_doc_no'] as String?,
    feeDocStatus:       j['fee_doc_status'] as String?,
  );
}

// ---------------------------------------------------------------------------

/// รายการเงินเข้า (RECEIPT = cm_receipt) / เงินออก (PAYMENT = cm_payment) สำหรับจับคู่ — amount เป็นสกุลเงินของบัญชี
class CmReconcileDoc {
  final String type;
  final int id;
  final DateTime date;
  final String? docNo;
  final String? checkNo;
  final String? partyName;
  final double amount;
  final String status;
  final bool isReconciled;
  final int? statementLineId;
  final String? sourceType;
  final String? methodType;
  final DateTime? clearingDate;

  const CmReconcileDoc({
    required this.type,
    required this.id,
    required this.date,
    this.docNo,
    this.checkNo,
    this.partyName,
    required this.amount,
    required this.status,
    required this.isReconciled,
    this.statementLineId,
    this.sourceType,
    this.methodType,
    this.clearingDate,
  });

  bool get isPending => status == 'Pending';
  bool get isCleared => status == 'Cleared';
  bool get isCheck => methodType == 'CHECK';
  bool get isReceipt => type == 'RECEIPT';
  String get key => '$type$id';

  factory CmReconcileDoc.fromJson(Map<String, dynamic> j) => CmReconcileDoc(
        type: j['type'] as String? ?? '',
        id: j['id'] as int,
        date: parseLocalDate(j['date']),
        docNo: j['doc_no'] as String?,
        checkNo: j['check_no'] as String?,
        partyName: j['party_name'] as String?,
        amount: _d(j['amount']),
        status: j['status'] as String? ?? '',
        isReconciled: j['is_reconciled'] == true,
        statementLineId: j['statement_line_id'] as int?,
        sourceType: j['source_type'] as String?,
        methodType: j['payment_method_type'] as String?,
        clearingDate: parseLocalDateNullable(j['clearing_date']),
      );
}

/// ผลของ GET /cm_reconcile/items
class CmReconcileData {
  final String accountCode;
  final String accountNameTh;
  final String? accountNameEn;
  final String currencyCode;
  final DateTime? openingDate;
  final double? statementBalance;
  final DateTime? statementDateTo;
  final double bookBalance;
  final List<CmBankStatementLine> lines;
  final List<CmReconcileDoc> docs;
  final List<Map<String, dynamic>> suggestions; // {statement_line_id, docs:[{type,id}], by_ref}
  final double depositsInTransit;
  final double outstandingPayments;
  final double unrecordedDeposits;
  final double unrecordedWithdrawals;
  final double? explainedBook;
  final double? difference;

  const CmReconcileData({
    required this.accountCode,
    required this.accountNameTh,
    this.accountNameEn,
    required this.currencyCode,
    this.openingDate,
    this.statementBalance,
    this.statementDateTo,
    required this.bookBalance,
    required this.lines,
    required this.docs,
    required this.suggestions,
    required this.depositsInTransit,
    required this.outstandingPayments,
    required this.unrecordedDeposits,
    required this.unrecordedWithdrawals,
    this.explainedBook,
    this.difference,
  });

  factory CmReconcileData.fromJson(Map<String, dynamic> j) {
    final a = Map<String, dynamic>.from(j['account'] as Map? ?? const {});
    final r = Map<String, dynamic>.from(j['recon'] as Map? ?? const {});
    final s = j['statement'] is Map ? Map<String, dynamic>.from(j['statement'] as Map) : null;
    return CmReconcileData(
      accountCode: a['account_code'] as String? ?? '',
      accountNameTh: a['account_name_th'] as String? ?? '',
      accountNameEn: a['account_name_en'] as String?,
      currencyCode: a['currency_code'] as String? ?? CurrencyService.baseCode,
      openingDate: parseLocalDateNullable(j['opening_date']),
      statementBalance: _dn(r['statement_balance']),
      statementDateTo: s == null ? null : parseLocalDateNullable(s['date_to']),
      bookBalance: _d(j['book_balance']),
      lines: [for (final x in (j['lines'] as List? ?? const [])) CmBankStatementLine.fromJson(Map<String, dynamic>.from(x as Map))],
      docs: [for (final x in (j['docs'] as List? ?? const [])) CmReconcileDoc.fromJson(Map<String, dynamic>.from(x as Map))],
      suggestions: [for (final x in (j['suggestions'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)],
      depositsInTransit: _d(r['deposits_in_transit']),
      outstandingPayments: _d(r['outstanding_payments']),
      unrecordedDeposits: _d(r['unrecorded_deposits']),
      unrecordedWithdrawals: _d(r['unrecorded_withdrawals']),
      explainedBook: _dn(r['explained_book']),
      difference: _dn(r['difference']),
    );
  }
}
