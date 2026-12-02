import '../../cd/services/cd_currency_service.dart';
// lib/cm/models/cm_bank_account.dart
class CmBankAccount {
  final int? id;
  final String accountCode;
  final String accountNameTh;
  final String? accountNameEn;
  final int? bankId;
  final String? bankCode;
  final String? bankNameTh;
  final String? bankShortName;
  final String? accountNumber;
  // เลขประจำตัวผู้เสียภาษี/สาขาของธนาคาร — ผู้ขายในรายงานภาษีซื้อของค่าธรรมเนียมธนาคาร (CM 70)
  final String? taxId;
  final String? taxBranchCode;
  // สาขาของบัญชีธนาคาร (cd_branch) — ตีราคา FX ธนาคารลงรายการบัญชีที่สาขานี้
  final int? branchId;
  final String? branchCode;
  final String? branchNameTh;
  final String? branchNameEn;
  final String accountType;     // SAVING / CURRENT / FIXED (ประเภทบัญชีธนาคาร)
  final String cmType;          // BANK / PETTY_CASH (ประเภทหลัก)
  final String currencyCode;    // THB / USD / ...
  final bool isCheckAccount;    // รองรับการออก/รับเช็ค
  final double? pettyCashLimit; // วงเงินกองเงินสดย่อย (เฉพาะ PETTY_CASH) — แดชบอร์ด CM
  final int? glAccountId;
  final String? glAccountCode;
  final String? glAccountName;
  final String? glAccountNameEn;
  final String? bankNameEn;
  final bool isActive;
  final String? remark;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? createdBy;
  final String? updatedBy;

  CmBankAccount({
    this.id,
    required this.accountCode,
    required this.accountNameTh,
    this.accountNameEn,
    this.bankId,
    this.bankCode,
    this.bankNameTh,
    this.bankShortName,
    this.accountNumber,
    this.taxId,
    this.taxBranchCode,
    this.branchId,
    this.branchCode,
    this.branchNameTh,
    this.branchNameEn,
    required this.accountType,
    this.cmType = 'BANK',
    this.currencyCode = 'THB',
    this.isCheckAccount = false,
    this.pettyCashLimit,
    this.glAccountId,
    this.glAccountCode,
    this.glAccountName,
    this.glAccountNameEn,
    this.bankNameEn,
    required this.isActive,
    this.remark,
    this.createdAt,
    this.updatedAt,
    this.createdBy,
    this.updatedBy,
  });

  factory CmBankAccount.fromJson(Map<String, dynamic> json) => CmBankAccount(
        id: json['id'],
        accountCode: json['account_code'] ?? '',
        accountNameTh: json['account_name_th'] ?? '',
        accountNameEn: json['account_name_en'],
        bankId: json['bank_id'],
        bankCode: json['bank_code'],
        bankNameTh: json['bank_name_th'],
        bankShortName: json['bank_short_name'],
        accountNumber: json['account_number'],
        taxId: json['tax_id'],
        taxBranchCode: json['tax_branch_code'],
        branchId: json['branch_id'],
        branchCode: json['branch_code'],
        branchNameTh: json['branch_name_thai'],
        branchNameEn: json['branch_name_eng'],
        accountType: json['account_type'] ?? 'SAVING',
        cmType: json['cm_type'] ?? 'BANK',
        currencyCode: json['currency_code'] ?? CurrencyService.baseCode,
        isCheckAccount: json['is_check_account'] ?? false,
        pettyCashLimit: json['petty_cash_limit'] == null ? null : double.tryParse('${json['petty_cash_limit']}'),
        glAccountId: json['gl_account_id'],
        glAccountCode: json['gl_account_code'],
        glAccountName: json['gl_account_name'],
        glAccountNameEn: json['gl_account_name_en'],
        bankNameEn: json['bank_name_en'],
        isActive: json['is_active'] ?? true,
        remark: json['remark'],
        createdAt: json['created_at'] != null ? DateTime.parse(json['created_at']).toLocal() : null,
        updatedAt: json['updated_at'] != null ? DateTime.parse(json['updated_at']).toLocal() : null,
        createdBy: json['created_by']?.toString(),
        updatedBy: json['updated_by']?.toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'account_code': accountCode,
        'account_name_th': accountNameTh,
        'account_name_en': accountNameEn,
        'bank_id': bankId,
        'account_number': accountNumber,
        'tax_id': taxId,
        'tax_branch_code': taxBranchCode,
        'branch_id': branchId,
        'account_type': accountType,
        'cm_type': cmType,
        'currency_code': currencyCode,
        'is_check_account': isCheckAccount,
        'petty_cash_limit': pettyCashLimit,
        'gl_account_id': glAccountId,
        'is_active': isActive,
        'remark': remark,
      };

  /// ชื่อบัญชีตามภาษา (ว่างอังกฤษ = ใช้ไทย)
  String name(bool isEnglish) => isEnglish && (accountNameEn ?? '').isNotEmpty ? accountNameEn! : accountNameTh;
  String glName(bool isEnglish) => isEnglish && (glAccountNameEn ?? '').isNotEmpty ? glAccountNameEn! : (glAccountName ?? '');
  String bankName(bool isEnglish) => isEnglish && (bankNameEn ?? '').isNotEmpty ? bankNameEn! : (bankNameTh ?? '');

  String get bankDisplay {
    if (bankShortName != null && bankShortName!.isNotEmpty) return bankShortName!;
    if (bankNameTh != null && bankNameTh!.isNotEmpty) return bankNameTh!;
    return bankCode ?? '';
  }

  bool get isPettyCash => cmType == 'PETTY_CASH';
  bool get isFcy       => currencyCode != CurrencyService.baseCode;

  String get displayName => '$accountCode — $accountNameTh';
  String get cmTypeLabel => cmCmTypeOptions[cmType] ?? cmType;
}

const Map<String, String> cmCmTypeOptions = {
  'BANK':       'บัญชีธนาคาร (Bank)',
  'PETTY_CASH': 'เงินสดย่อย (Petty Cash)',
};

const Map<String, String> cmCmTypeOptionsEng = {
  'BANK':       'Bank Account',
  'PETTY_CASH': 'Petty Cash',
};

String cmCmTypeLabel(String t, bool isEnglish) =>
    (isEnglish ? cmCmTypeOptionsEng[t] : cmCmTypeOptions[t]) ?? t;

const Map<String, String> cmAccountTypeOptions = {
  'SAVING':  'ออมทรัพย์ (Saving)',
  'CURRENT': 'กระแสรายวัน (Current)',
  'FIXED':   'ฝากประจำ (Fixed)',
};

const Map<String, String> cmAccountTypeOptionsEng = {
  'SAVING':  'Saving',
  'CURRENT': 'Current',
  'FIXED':   'Fixed',
};

String cmAccountTypeLabel(String t, bool isEnglish) =>
    (isEnglish ? cmAccountTypeOptionsEng[t] : cmAccountTypeOptions[t]) ?? t;
