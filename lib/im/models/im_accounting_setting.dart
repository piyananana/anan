// lib/im/models/im_accounting_setting.dart — โหมดบัญชีสินค้าระดับบริษัท (PERPETUAL/PERIODIC)

class ImAccountingSetting {
  final int? id;
  final String inventoryAccountingMode; // 'PERPETUAL' | 'PERIODIC'
  final int? modeEffectivePeriodId;
  final String? modeEffectivePeriodName;
  final int? inventoryAccountId;
  final String? inventoryAccountCode;
  final String? inventoryAccountName;
  final String? inventoryAccountNameEng;
  final int? cogsAccountId;
  final String? cogsAccountCode;
  final String? cogsAccountName;
  final String? cogsAccountNameEng;
  final int? purchasesAccountId;
  final String? purchasesAccountCode;
  final String? purchasesAccountName;
  final String? purchasesAccountNameEng;
  final int? closingGlDocId;
  final String? closingDocCode;
  final String? closingDocNameThai;
  final String? closingDocNameEng;
  // เกณฑ์เตือนผลต่างการตรวจนับสูง (IM ส่วนที่ 2 ข้อ 16) — มูลค่า หรือ % ของยอดระบบ
  final double countVarianceValue;
  final double countVariancePct;
  // ต้นทุน B3: ผลต่างราคาใบแจ้งหนี้ ('12') เข้าต้นทุนสินค้าส่วนคงเหลือ (false = ลงบัญชีผลต่างทั้งหมด)
  final bool priceDiffToStock;
  // ต้นทุน B4: บัญชีค่าเผื่อสินค้าลดมูลค่า (ใบทบทวนค่าเผื่อ — Cr เมื่อค่าเผื่อเพิ่ม)
  final int? nrvAllowanceAccountId;
  final String? nrvAllowanceAccountCode, nrvAllowanceAccountName, nrvAllowanceAccountNameEng;

  const ImAccountingSetting({
    this.id,
    this.inventoryAccountingMode = 'PERPETUAL',
    this.modeEffectivePeriodId,
    this.modeEffectivePeriodName,
    this.inventoryAccountId, this.inventoryAccountCode, this.inventoryAccountName, this.inventoryAccountNameEng,
    this.cogsAccountId, this.cogsAccountCode, this.cogsAccountName, this.cogsAccountNameEng,
    this.purchasesAccountId, this.purchasesAccountCode, this.purchasesAccountName, this.purchasesAccountNameEng,
    this.closingGlDocId, this.closingDocCode, this.closingDocNameThai, this.closingDocNameEng,
    this.countVarianceValue = 1000, this.countVariancePct = 20,
    this.priceDiffToStock = false,
    this.nrvAllowanceAccountId, this.nrvAllowanceAccountCode, this.nrvAllowanceAccountName, this.nrvAllowanceAccountNameEng,
  });

  bool get isPeriodic => inventoryAccountingMode == 'PERIODIC';

  factory ImAccountingSetting.fromJson(Map<String, dynamic> json) => ImAccountingSetting(
        id: json['id'],
        inventoryAccountingMode: json['inventory_accounting_mode'] ?? 'PERPETUAL',
        modeEffectivePeriodId: json['mode_effective_period_id'],
        modeEffectivePeriodName: json['mode_effective_period_name'],
        inventoryAccountId: json['inventory_account_id'],
        inventoryAccountCode: json['inventory_account_code'],
        inventoryAccountName: json['inventory_account_name'],
        inventoryAccountNameEng: json['inventory_account_name_eng'],
        cogsAccountId: json['cogs_account_id'],
        cogsAccountCode: json['cogs_account_code'],
        cogsAccountName: json['cogs_account_name'],
        cogsAccountNameEng: json['cogs_account_name_eng'],
        purchasesAccountId: json['purchases_account_id'],
        purchasesAccountCode: json['purchases_account_code'],
        purchasesAccountName: json['purchases_account_name'],
        purchasesAccountNameEng: json['purchases_account_name_eng'],
        closingGlDocId: json['closing_gl_doc_id'],
        closingDocCode: json['closing_doc_code'],
        closingDocNameThai: json['closing_doc_name_thai'],
        closingDocNameEng: json['closing_doc_name_eng'],
        countVarianceValue: double.tryParse('${json['count_variance_value'] ?? ''}') ?? 1000,
        countVariancePct: double.tryParse('${json['count_variance_pct'] ?? ''}') ?? 20,
        priceDiffToStock: json['price_diff_to_stock'] == true,
        nrvAllowanceAccountId: json['nrv_allowance_account_id'],
        nrvAllowanceAccountCode: json['nrv_allowance_account_code'],
        nrvAllowanceAccountName: json['nrv_allowance_account_name'],
        nrvAllowanceAccountNameEng: json['nrv_allowance_account_name_eng'],
      );

  Map<String, dynamic> toJson() => {
        'inventory_accounting_mode': inventoryAccountingMode,
        'mode_effective_period_id': modeEffectivePeriodId,
        'inventory_account_id': inventoryAccountId,
        'cogs_account_id': cogsAccountId,
        'purchases_account_id': purchasesAccountId,
        'closing_gl_doc_id': closingGlDocId,
        'count_variance_value': countVarianceValue,
        'count_variance_pct': countVariancePct,
        'price_diff_to_stock': priceDiffToStock,
        'nrv_allowance_account_id': nrvAllowanceAccountId,
      };
}
