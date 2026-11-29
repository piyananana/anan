// lib/cd/models/cd_master_summary.dart — ข้อมูลสรุปของหน้าจอข้อมูลทั่วไป (CD) แบบ B (user 2026-11-29)
int _i(dynamic v) => v == null ? 0 : (v is num ? v.toInt() : int.tryParse(v.toString()) ?? 0);
String _nm(String? th, String? en, bool e) => e && (en ?? '').isNotEmpty ? en! : (th ?? '');

/// อ่านข้อความผิดพลาดจาก backend ({message} หรือ {error})
String cdErrorText(String body) {
  final m = RegExp(r'"(?:message|error)"\s*:\s*"((?:[^"\\]|\\.)*)"').firstMatch(body);
  return m?.group(1) ?? body;
}

class CdCodeName {
  final String code;
  final String? nameTh;
  final String? nameEn;
  final bool isActive;
  const CdCodeName({required this.code, this.nameTh, this.nameEn, this.isActive = true});
  String name(bool e) => _nm(nameTh, nameEn, e);
}

// ─── สาขา ──────────────────────────────────────────────────────────────────────
class CdBranchUsage {
  final int id;
  final int userCount;
  final int warehouseCount;
  final int bankAccountCount;
  const CdBranchUsage({required this.id, required this.userCount, required this.warehouseCount, required this.bankAccountCount});
  factory CdBranchUsage.fromJson(Map<String, dynamic> j) => CdBranchUsage(
      id: _i(j['id']), userCount: _i(j['user_count']), warehouseCount: _i(j['warehouse_count']), bankAccountCount: _i(j['bank_account_count']));
}

class CdModuleCount {
  final String module;
  final int count;
  const CdModuleCount(this.module, this.count);
}

class CdBranchSummary {
  final int userCount;
  final int defaultUserCount;
  final List<CdCodeName> warehouses;
  final List<CdCodeName> bankAccounts;
  final int docNumberCount;
  final List<CdModuleCount> docs;
  final int docTotal;
  const CdBranchSummary({
    required this.userCount,
    required this.defaultUserCount,
    required this.warehouses,
    required this.bankAccounts,
    required this.docNumberCount,
    required this.docs,
    required this.docTotal,
  });
  factory CdBranchSummary.fromJson(Map<String, dynamic> j) => CdBranchSummary(
        userCount: _i(j['user_count']),
        defaultUserCount: _i(j['default_user_count']),
        warehouses: [
          for (final w in (j['warehouses'] as List? ?? const []))
            CdCodeName(code: w['warehouse_code'] ?? '', nameTh: w['warehouse_name_th'], nameEn: w['warehouse_name_en'], isActive: w['is_active'] != false),
        ],
        bankAccounts: [
          for (final b in (j['bank_accounts'] as List? ?? const []))
            CdCodeName(code: b['account_code'] ?? '', nameTh: b['account_name_th'], nameEn: b['account_name_en'], isActive: b['is_active'] != false),
        ],
        docNumberCount: _i(j['doc_number_count']),
        docs: [for (final d in (j['docs'] as List? ?? const [])) CdModuleCount(d['module'] ?? '', _i(d['count']))],
        docTotal: _i(j['doc_total']),
      );
}


double _dd(dynamic v) => v == null ? 0 : (v is num ? v.toDouble() : double.tryParse(v.toString()) ?? 0);
Map<String, int> _counts(dynamic m) => {for (final e in ((m as Map?) ?? const {}).entries) e.key.toString(): _i(e.value)};

// ─── ธนาคาร ─────────────────────────────────────────────────────────────────────
class CdBankUsage {
  final int id;
  final int branchCount;
  final int companyAccountCount;
  const CdBankUsage({required this.id, required this.branchCount, required this.companyAccountCount});
  factory CdBankUsage.fromJson(Map<String, dynamic> j) =>
      CdBankUsage(id: _i(j['id']), branchCount: _i(j['branch_count']), companyAccountCount: _i(j['company_account_count']));
}

class CdBankAccountRef {
  final String code;
  final String? nameTh;
  final String? nameEn;
  final String? number;
  final String? accountType;
  final bool isCheck;
  final bool isActive;
  const CdBankAccountRef({required this.code, this.nameTh, this.nameEn, this.number, this.accountType, required this.isCheck, required this.isActive});
  String name(bool e) => _nm(nameTh, nameEn, e);
}

class CdBankSummary {
  final List<CdBankAccountRef> accounts;
  final int pdcHoldingCount;
  final double pdcHoldingAmount;
  const CdBankSummary({required this.accounts, required this.pdcHoldingCount, required this.pdcHoldingAmount});
  factory CdBankSummary.fromJson(Map<String, dynamic> j) => CdBankSummary(
        accounts: [
          for (final a in (j['accounts'] as List? ?? const []))
            CdBankAccountRef(
              code: a['account_code'] ?? '',
              nameTh: a['account_name_th'],
              nameEn: a['account_name_en'],
              number: a['account_number'],
              accountType: a['account_type'],
              isCheck: a['is_check_account'] == true,
              isActive: a['is_active'] != false,
            ),
        ],
        pdcHoldingCount: _i(j['pdc_holding_count']),
        pdcHoldingAmount: _dd(j['pdc_holding_amount']),
      );
}

// ─── ประเภทธุรกิจ ────────────────────────────────────────────────────────────────
class CdPartyCount {
  final int id;
  final int customerCount;
  final int vendorCount;
  const CdPartyCount({required this.id, required this.customerCount, required this.vendorCount});
  factory CdPartyCount.fromJson(Map<String, dynamic> j) => CdPartyCount(id: _i(j['id']), customerCount: _i(j['customer_count']), vendorCount: _i(j['vendor_count']));
}

class CdPartyRow {
  final String code;
  final String? nameTh;
  final String? nameEn;
  final bool isActive;
  final String? groupCode;
  const CdPartyRow({required this.code, this.nameTh, this.nameEn, required this.isActive, this.groupCode});
  factory CdPartyRow.fromJson(Map<String, dynamic> j) =>
      CdPartyRow(code: j['code'] ?? '', nameTh: j['name_th'], nameEn: j['name_en'], isActive: j['is_active'] != false, groupCode: j['group_code']);
  String name(bool e) => _nm(nameTh, nameEn, e);
}

class CdPartySide {
  final int total;
  final int active;
  final List<CdPartyRow> rows;
  const CdPartySide({required this.total, required this.active, required this.rows});
  factory CdPartySide.fromJson(Map<String, dynamic>? j) => CdPartySide(
      total: _i(j?['total']), active: _i(j?['active']), rows: [for (final r in (j?['rows'] as List? ?? const [])) CdPartyRow.fromJson(Map<String, dynamic>.from(r))]);
}

class CdBusinessTypeSummary {
  final CdPartySide customers;
  final CdPartySide vendors;
  const CdBusinessTypeSummary({required this.customers, required this.vendors});
  factory CdBusinessTypeSummary.fromJson(Map<String, dynamic> j) => CdBusinessTypeSummary(
      customers: CdPartySide.fromJson((j['customers'] as Map?)?.cast<String, dynamic>()), vendors: CdPartySide.fromJson((j['vendors'] as Map?)?.cast<String, dynamic>()));
}

// ─── เขตการขาย ──────────────────────────────────────────────────────────────────
class CdTerritoryUsage {
  final int id;
  final int salespersonCount;
  final int customerCount;
  const CdTerritoryUsage({required this.id, required this.salespersonCount, required this.customerCount});
  factory CdTerritoryUsage.fromJson(Map<String, dynamic> j) =>
      CdTerritoryUsage(id: _i(j['id']), salespersonCount: _i(j['salesperson_count']), customerCount: _i(j['customer_count']));
}

class CdTerritorySalesperson {
  final String code;
  final String? nameTh;
  final String? nameEn;
  final String? type;
  final bool isActive;
  final bool isPrimary;
  final String? dateFrom;
  final String? dateTo;
  const CdTerritorySalesperson({required this.code, this.nameTh, this.nameEn, this.type, required this.isActive, required this.isPrimary, this.dateFrom, this.dateTo});
  String name(bool e) => _nm(nameTh, nameEn, e);
}

class CdTerritorySummary {
  final int subCount;
  final List<CdTerritorySalesperson> salespeople;
  final int salespersonCountAll;
  final int customerCount;
  final int customerCountAll;
  const CdTerritorySummary({required this.subCount, required this.salespeople, required this.salespersonCountAll, required this.customerCount, required this.customerCountAll});
  factory CdTerritorySummary.fromJson(Map<String, dynamic> j) => CdTerritorySummary(
        subCount: _i(j['sub_count']),
        salespeople: [
          for (final s in (j['salespeople'] as List? ?? const []))
            CdTerritorySalesperson(
              code: s['salesperson_code'] ?? '',
              nameTh: s['salesperson_name_thai'],
              nameEn: s['salesperson_name_eng'],
              type: s['salesperson_type'],
              isActive: s['is_active'] != false,
              isPrimary: s['is_primary'] == true,
              dateFrom: s['date_from'],
              dateTo: s['date_to'],
            ),
        ],
        salespersonCountAll: _i(j['salesperson_count_all']),
        customerCount: _i(j['customer_count']),
        customerCountAll: _i(j['customer_count_all']),
      );
}

// ─── พนักงานขาย ─────────────────────────────────────────────────────────────────
class CdSalespersonCustomer {
  final String code;
  final String? nameTh;
  final String? nameEn;
  final bool isActive;
  final bool isPrimary;
  final double? sharePercent;
  final String? territoryCode;
  const CdSalespersonCustomer({required this.code, this.nameTh, this.nameEn, required this.isActive, required this.isPrimary, this.sharePercent, this.territoryCode});
  String name(bool e) => _nm(nameTh, nameEn, e);
}

class CdSalespersonSummary {
  final double monthSales;
  final int monthDocCount;
  final List<CdSalespersonCustomer> customers;
  final int customerCount;
  final int primaryCustomerCount;
  const CdSalespersonSummary({required this.monthSales, required this.monthDocCount, required this.customers, required this.customerCount, required this.primaryCustomerCount});
  factory CdSalespersonSummary.fromJson(Map<String, dynamic> j) => CdSalespersonSummary(
        monthSales: _dd(j['month_sales']),
        monthDocCount: _i(j['month_doc_count']),
        customers: [
          for (final c in (j['customers'] as List? ?? const []))
            CdSalespersonCustomer(
              code: c['customer_code'] ?? '',
              nameTh: c['customer_name_th'],
              nameEn: c['customer_name_en'],
              isActive: c['is_active'] != false,
              isPrimary: c['is_primary'] == true,
              sharePercent: c['share_percent'] == null ? null : _dd(c['share_percent']),
              territoryCode: c['territory_code'],
            ),
        ],
        customerCount: _i(j['customer_count']),
        primaryCustomerCount: _i(j['primary_customer_count']),
      );
}

// ─── สกุลเงิน ───────────────────────────────────────────────────────────────────
class CdCurrencyUsage {
  final String code;
  final Map<String, int> docs;
  final int docTotal;
  final int customerCount;
  final int vendorCount;
  final List<String> bankAccounts;
  const CdCurrencyUsage({required this.code, required this.docs, required this.docTotal, required this.customerCount, required this.vendorCount, required this.bankAccounts});
  factory CdCurrencyUsage.fromJson(Map<String, dynamic> j) => CdCurrencyUsage(
        code: j['currency_code'] ?? '',
        docs: _counts(j['docs']),
        docTotal: _i(j['doc_total']),
        customerCount: _i(j['customer_count']),
        vendorCount: _i(j['vendor_count']),
        bankAccounts: [for (final b in (j['bank_accounts'] as List? ?? const [])) b.toString()],
      );
}

// ─── อัตรา VAT ──────────────────────────────────────────────────────────────────
class CdVatUsage {
  final String code;
  final int itemCount;
  final Map<String, int> lines;
  final int lineTotal;
  const CdVatUsage({required this.code, required this.itemCount, required this.lines, required this.lineTotal});
  factory CdVatUsage.fromJson(Map<String, dynamic> j) =>
      CdVatUsage(code: j['vat_code'] ?? '', itemCount: _i(j['item_count']), lines: _counts(j['lines']), lineTotal: _i(j['line_total']));
}

// ─── ภาษีหัก ณ ที่จ่าย ───────────────────────────────────────────────────────────
class CdWhtUsage {
  final int id;
  final Map<String, int> byModule;
  final int count;
  final double whtAmount;
  final double baseAmount;
  const CdWhtUsage({required this.id, required this.byModule, required this.count, required this.whtAmount, required this.baseAmount});
  factory CdWhtUsage.fromJson(Map<String, dynamic> j) => CdWhtUsage(
      id: _i(j['id']), byModule: _counts(j['by_module']), count: _i(j['count']), whtAmount: _dd(j['wht_amount']), baseAmount: _dd(j['base_amount']));
}

/// สถานะตามวันที่: มีผล / หมดอายุ / ยังไม่ถึงวัน
enum CdDateState { active, expired, future }

CdDateState cdDateState(DateTime? from, DateTime? to) {
  final now = DateTime.now();
  final d = DateTime(now.year, now.month, now.day);
  if (from != null && from.isAfter(d)) return CdDateState.future;
  if (to != null && to.isBefore(d)) return CdDateState.expired;
  return CdDateState.active;
}

class CdSalespersonUsage {
  final int id;
  final int customerCount;
  final int territoryCount;
  final List<int> territoryIds;
  final String? mainTerritoryCode;
  const CdSalespersonUsage({required this.id, required this.customerCount, required this.territoryCount, required this.territoryIds, this.mainTerritoryCode});
  factory CdSalespersonUsage.fromJson(Map<String, dynamic> j) => CdSalespersonUsage(
        id: _i(j['id']),
        customerCount: _i(j['customer_count']),
        territoryCount: _i(j['territory_count']),
        territoryIds: [for (final t in (j['territory_ids'] as List? ?? const [])) _i(t)],
        mainTerritoryCode: j['main_territory_code'],
      );
}
