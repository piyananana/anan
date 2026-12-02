// lib/ar/screens/ar_customer_report_screen.dart — รายงานลูกค้า บนชุดรายงานกลาง (user 2026-12-01, project_ar_redesign_parts)
//   ตัวกรองลูกค้ามาตรฐาน (ช่วงรหัส กลุ่ม พนักงานขายของลูกค้า สกุลเงิน) + สถานะ + หมวดรายละเอียดที่พิมพ์ (คงหมวดและรูปแบบข้อความเดิม)
//   โหลดรายละเอียดลูกค้าทีละรายเฉพาะเมื่อเลือกหมวดที่ต้องใช้; กดลูกค้า = รายการเคลื่อนไหว
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../cd/widgets/cd_tax_branch_field.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../models/ar_customer.dart';
import '../services/ar_customer_service.dart';
import '../widgets/ar_report_kit.dart';

// ---------------------------------------------------------------------------
// Category enum
// ---------------------------------------------------------------------------
enum _Category {
  generalInfo,
  salesTerritory,
  billingCondition,
  paymentCondition,
  address,
  contact,
  bankAccount,
  arAccount,
}

extension _CatLabel on _Category {
  String label(bool isEnglish) {
    switch (this) {
      case _Category.generalInfo:      return isEnglish ? 'General Information'          : 'ข้อมูลทั่วไป';
      case _Category.salesTerritory:   return isEnglish ? 'Sales Territory & Salesperson' : 'เขตการขายและพนักงานขาย';
      case _Category.billingCondition: return isEnglish ? 'Billing Condition'             : 'เงื่อนไขการวางบิล';
      case _Category.paymentCondition: return isEnglish ? 'Payment Condition'             : 'เงื่อนไขการรับชำระเงิน';
      case _Category.address:          return isEnglish ? 'Address'                       : 'ที่อยู่';
      case _Category.contact:          return isEnglish ? 'Contact'                       : 'ผู้ติดต่อ';
      case _Category.bankAccount:      return isEnglish ? 'Bank Account'                  : 'บัญชีธนาคาร';
      case _Category.arAccount:        return isEnglish ? 'AR Account Code'               : 'รหัสบัญชีลูกหนี้';
    }
  }
}

// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------
class ArCustomerReportScreen extends StatefulWidget {
  const ArCustomerReportScreen({super.key});

  @override
  State<ArCustomerReportScreen> createState() => _ArCustomerReportScreenState();
}

class _ArCustomerReportScreenState extends State<ArCustomerReportScreen> {
  final _f = ArFilter();
  final _customerSvc = ArCustomerService();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  final Set<String> _status = {'active'};
  final Set<_Category> _cats = {_Category.generalInfo};
  bool _oneLine = false;

  List<ArCustomer> _data = [];
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _f.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await ArFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  /// หมวดที่ต้องโหลดรายละเอียดลูกค้าทีละราย (เงื่อนไข ที่อยู่ ผู้ติดต่อ ธนาคาร บัญชี)
  bool get _needsFullData => _cats.any((c) => c != _Category.generalInfo && c != _Category.salesTerritory);

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      var list = await _customerSvc.fetchRows();
      final from = _f.codeFrom.text.trim(), to = _f.codeTo.text.trim();
      list = list.where((c) {
        if (_f.groups.isNotEmpty && !_f.groups.contains(c.customerGroupId)) return false;
        if (_f.salesperson != null && c.salespersonId != _f.salesperson) return false;
        if (from.isNotEmpty && c.customerCode.compareTo(from) < 0) return false;
        if (to.isNotEmpty && c.customerCode.compareTo(to) > 0) return false;
        if (_f.currencies.isNotEmpty && !_f.currencies.contains(c.currencyCode)) return false;
        if (!_status.contains(c.isActive ? 'active' : 'inactive')) return false;
        return true;
      }).toList()
        ..sort((a, b) => a.customerCode.compareTo(b.customerCode));
      if (_needsFullData && list.isNotEmpty) {
        final full = <ArCustomer>[];
        for (var i = 0; i < list.length; i += 8) {
          full.addAll(await Future.wait(list.skip(i).take(8).map((c) async {
            if (c.id == null) return c;
            try {
              return await _customerSvc.fetchRow(c.id!);
            } catch (_) {
              return c;
            }
          })));
        }
        list = full;
      }
      if (!mounted) return;
      setState(() {
        _data = list;
        _generated = true;
        _runCond = [
          _f.label(_isEnglish, branch: false),
          '${_isEnglish ? 'Status' : 'สถานะ'}: ${_status.map((s) => s == 'active' ? (_isEnglish ? 'active' : 'ใช้งาน') : (_isEnglish ? 'inactive' : 'ไม่ใช้งาน')).join(', ')}',
          '${_isEnglish ? 'Sections' : 'หมวด'}: ${_Category.values.where(_cats.contains).map((c) => c.label(_isEnglish)).join(', ')}',
        ].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'status': _status.toList(), 'cats': _cats.map((c) => c.name).toList(), 'one': _oneLine};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _status
        ..clear()
        ..addAll(((p['status'] as List?) ?? const ['active']).map((x) => '$x'));
      _cats
        ..clear()
        ..addAll(_Category.values.where((c) => ((p['cats'] as List?) ?? const ['generalInfo']).contains(c.name)));
      _oneLine = p['one'] == true;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArFilterCard(filter: _f, no: 1, isEnglish: e, onChanged: () => setState(() {}), showBranch: false, salespersonLabel: e ? 'Salesperson (of the customer)' : 'พนักงานขาย (ของลูกค้า)'),
        ReportFilterCard(no: 2, title: e ? 'Status and sections' : 'สถานะและหมวด', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Status' : 'สถานะ'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final s in const ['active', 'inactive'])
              ReportChip(s == 'active' ? (e ? 'Active' : 'ใช้งาน') : (e ? 'Inactive' : 'ไม่ใช้งาน'), _status.contains(s), () => setState(() {
                    _status.contains(s) ? _status.remove(s) : _status.add(s);
                    if (_status.isEmpty) _status.add('active');
                  })),
          ]),
          ReportLabel(e ? 'Detail sections to print' : 'หมวดรายละเอียดที่พิมพ์'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final c in _Category.values)
              ReportChip(c.label(e), _cats.contains(c), () => setState(() => _cats.contains(c) ? _cats.remove(c) : _cats.add(c))),
          ]),
          if (_needsFullData) Text(e ? 'These sections load each customer\'s details — larger lists take longer.' : 'หมวดเหล่านี้โหลดรายละเอียดลูกค้าทีละราย — รายชื่อมากจะใช้เวลานานขึ้น',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
          ReportCheck(e ? 'List only (no detail lines)' : 'รายชื่ออย่างเดียว (ไม่แสดงบรรทัดรายละเอียด)', _oneLine, (v) => setState(() {
                _oneLine = v;
                _version++;
              })),
        ]),
        ReportFilterCard(no: 3, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ar_customer', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Customer Information Report' : 'รายงานลูกค้า'));
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
              : ReportShell(
                  title: title,
                  condition: _generated ? _runCond : '',
                  generating: _generating,
                  onGenerate: _generate,
                  filters: _filters(e),
                  body: !_generated
                      ? Center(child: Text(e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _result(e, title, menu?.canPrint ?? true, menu?.canExport ?? true),
                ),
    );
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final rows = <ArRow>[];
    final detailCats = _Category.values.where((c) => _cats.contains(c) && c != _Category.generalInfo).toList();
    for (final c in _data) {
      final name = e && (c.customerNameEn ?? '').trim().isNotEmpty ? c.customerNameEn! : c.customerNameTh;
      final credit = [
        if (c.creditTermMonths > 0) e ? '${c.creditTermMonths} mo' : '${c.creditTermMonths} เดือน',
        if (c.creditTermDays > 0) e ? '${c.creditTermDays} days' : '${c.creditTermDays} วัน',
      ].join(' ');
      final branch = taxBranchLabel(c.taxBranchCode, e);
      rows.add(ArRow(!_oneLine && (detailCats.isNotEmpty || _cats.contains(_Category.generalInfo)) ? ArRowKind.group : ArRowKind.detail, [
        c.customerCode,
        name,
        c.customerGroupCode ?? '',
        '${c.taxId ?? ''}${branch.isEmpty ? '' : ' $branch'}',
        c.currencyCode,
        credit,
        c.creditLimit,
        c.salespersonCode ?? '',
        c.isActive ? (e ? 'Active' : 'ใช้งาน') : (e ? 'Inactive' : 'ไม่ใช้งาน'),
      ], customerCode: c.customerCode, customerName: name, color: c.isActive ? null : ImKit.ink3));
      if (_oneLine) continue;
      for (final cat in [if (_cats.contains(_Category.generalInfo)) _Category.generalInfo, ...detailCats]) {
        final lines = _catLines(c, cat, e);
        for (var i = 0; i < lines.length; i++) {
          rows.add(ArRow(ArRowKind.detail, ['', '${i == 0 ? '${cat.label(e)}: ' : ''}${lines[i]}', '', '', '', '', null, '', ''], indent: 1));
        }
      }
    }
    final active = _data.where((c) => c.isActive).length;
    final withLimit = _data.where((c) => c.creditLimit > 0).length;
    final foreign = _data.where((c) => ArFilter.baseCurrency.isNotEmpty && c.currencyCode != ArFilter.baseCurrency).toList();
    final noTax = _data.where((c) => (c.taxId ?? '').trim().isEmpty).length;
    final kpis = [
      ImKpi(e ? 'Customers' : 'ลูกค้า', '${_data.length}', e ? 'active $active · inactive ${_data.length - active}' : 'ใช้งาน $active · ไม่ใช้งาน ${_data.length - active}'),
      ImKpi(e ? 'With a credit limit' : 'มีวงเงิน', '$withLimit', ''),
      ImKpi(e ? 'Foreign currency' : 'เงินตราต่างประเทศ', '${foreign.length}', {for (final c in foreign) c.currencyCode}.join(' · ')),
      ImKpi(e ? 'No tax ID' : 'ไม่มีเลขผู้เสียภาษี', '$noTax', e ? 'needed for tax invoices' : 'ควรเพิ่มเพื่อออกใบกำกับภาษี', warn: noTax > 0),
    ];
    return ArReportResult(
      key: const ValueKey('custr'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Code' : 'รหัส', 3.6),
        ArCol(e ? 'Customer name / details' : 'ชื่อลูกค้า / รายละเอียด', 16),
        ArCol(e ? 'Group' : 'กลุ่ม', 3),
        ArCol(e ? 'Tax ID / branch' : 'เลขผู้เสียภาษี / สาขา', 6),
        ArCol(e ? 'Currency' : 'สกุลเงิน', 2.4),
        ArCol(e ? 'Credit' : 'เครดิต', 3),
        ArCol(e ? 'Credit limit' : 'วงเงิน', 4, fmt: ArFmt.money),
        ArCol(e ? 'Salesperson' : 'พนักงานขาย', 3.2),
        ArCol(e ? 'Status' : 'สถานะ', 2.8),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานลูกค้า',
      fileEn: 'ArCustomers',
      condition: _runCond,
      summary: e ? '${_data.length} customers' : '${_data.length} ลูกค้า',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      groupsCollapsible: true,
      onCustomer: (code, name) => showArCustomerMovement(context, code: code, name: name, from: DateTime(DateTime.now().year, 1, 1), to: DateTime.now(), isEnglish: e),
    );
  }

  // ─── formatters ───────────────────────────────────────────────────────────

  static String _billingCondStr(ArCustomerBillingCondition bc, bool isEnglish) {
    final p = <String>[];
    if (bc.billWithDelivery) {
      p.add(isEnglish ? 'Bill together with delivery' : 'วางบิลพร้อมส่งของ');
    } else {
      if (bc.billingDayOfMonth.isNotEmpty) {
        p.add('${isEnglish ? "Date" : "วันที่"}: ${bc.billingDayOfMonth.map((d) => d == 31 ? (isEnglish ? "End of month" : "สิ้นเดือน") : "$d").join(", ")}');
      }
      if (bc.billingDayOfWeek.isNotEmpty) {
        final dow = isEnglish
            ? ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
            : ['อา', 'จ', 'อ', 'พ', 'พฤ', 'ศ', 'ส'];
        p.add('${isEnglish ? "Day" : "วัน"}: ${bc.billingDayOfWeek.map((d) => dow[d]).join(", ")}');
      }
      if (bc.billingWeekOfMonth.isNotEmpty) {
        p.add('${isEnglish ? "Week" : "สัปดาห์"}: ${bc.billingWeekOfMonth.map((w) => w == -1 ? (isEnglish ? "Last" : "สุดท้าย") : (isEnglish ? "$w" : "ที่$w")).join(", ")}');
      }
    }
    if ((bc.billingTimeFrom ?? '').isNotEmpty || (bc.billingTimeTo ?? '').isNotEmpty) {
      p.add('${isEnglish ? "Time" : "เวลา"}: ${bc.billingTimeFrom ?? ""}-${bc.billingTimeTo ?? ""}');
    }
    if (bc.dueFromBillingDate) {
      p.add(isEnglish ? 'Due date from billing date' : 'Due จากวันวางบิล');
    }
    if ((bc.remark ?? '').isNotEmpty) p.add('${isEnglish ? "Remark" : "หมายเหตุ"}: ${bc.remark}');
    return p.isEmpty ? (isEnglish ? '(Not specified)' : '(ไม่ระบุรายละเอียด)') : p.join('  |  ');
  }

  static String _paymentCondStr(ArCustomerPaymentCondition pc, bool isEnglish) {
    final p = <String>[];
    if (pc.paymentDayOfMonth.isNotEmpty) {
      p.add('${isEnglish ? "Date" : "วันที่"}: ${pc.paymentDayOfMonth.map((d) => d == 31 ? (isEnglish ? "End of month" : "สิ้นเดือน") : "$d").join(", ")}');
    }
    if (pc.paymentDayOfWeek.isNotEmpty) {
      final dow = isEnglish
          ? ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
          : ['อา', 'จ', 'อ', 'พ', 'พฤ', 'ศ', 'ส'];
      p.add('${isEnglish ? "Day" : "วัน"}: ${pc.paymentDayOfWeek.map((d) => dow[d]).join(", ")}');
    }
    if (pc.paymentWeekOfMonth.isNotEmpty) {
      p.add('${isEnglish ? "Week" : "สัปดาห์"}: ${pc.paymentWeekOfMonth.map((w) => w == -1 ? (isEnglish ? "Last" : "สุดท้าย") : (isEnglish ? "$w" : "ที่$w")).join(", ")}');
    }
    if ((pc.paymentTimeFrom ?? '').isNotEmpty || (pc.paymentTimeTo ?? '').isNotEmpty) {
      p.add('${isEnglish ? "Time" : "เวลา"}: ${pc.paymentTimeFrom ?? ""}-${pc.paymentTimeTo ?? ""}');
    }
    if (pc.withinMonthsFromBilling > 0) {
      p.add(isEnglish ? 'Within ${pc.withinMonthsFromBilling} month(s)' : 'ภายใน ${pc.withinMonthsFromBilling} เดือน');
    }
    if (pc.additionalDays != 0) {
      p.add(isEnglish ? 'Plus ${pc.additionalDays} day(s)' : 'บวก ${pc.additionalDays} วัน');
    }
    if ((pc.remark ?? '').isNotEmpty) p.add('${isEnglish ? "Remark" : "หมายเหตุ"}: ${pc.remark}');
    return p.isEmpty ? (isEnglish ? '(Not specified)' : '(ไม่ระบุรายละเอียด)') : p.join('  |  ');
  }

  static String _addressStr(ArCustomerAddress a, bool isEnglish) {
    final typeName = isEnglish
        ? {'billing': 'Billing', 'shipping': 'Shipping', 'main': 'Main'}[a.addressType] ?? a.addressType
        : {'billing': 'วางบิล', 'shipping': 'จัดส่ง', 'main': 'หลัก'}[a.addressType] ?? a.addressType;
    final parts = [
      '[$typeName]${a.isDefault ? "(default)" : ""}',
      if ((a.addressNo ?? '').isNotEmpty) a.addressNo!,
      if ((a.addressBuildingVillage ?? '').isNotEmpty) a.addressBuildingVillage!,
      if ((a.addressAlley ?? '').isNotEmpty) '${isEnglish ? "Soi" : "ซ."}${a.addressAlley}',
      if ((a.addressRoad ?? '').isNotEmpty) '${isEnglish ? "Rd." : "ถ."}${a.addressRoad}',
      if ((a.addressSubDistrict ?? '').isNotEmpty) a.addressSubDistrict!,
      if ((a.addressDistrict ?? '').isNotEmpty) a.addressDistrict!,
      if ((a.addressProvince ?? '').isNotEmpty) a.addressProvince!,
      if ((a.addressZipCode ?? '').isNotEmpty) a.addressZipCode!,
      if ((a.addressCountry ?? '').isNotEmpty && a.addressCountry != 'Thailand') a.addressCountry!,
    ];
    return parts.join(' ');
  }

  static String _contactStr(ArCustomerContact ct, bool isEnglish) {
    return [
      if (ct.isDefault) '(default)',
      ct.contactName,
      if ((ct.position ?? '').isNotEmpty) ct.position!,
      if ((ct.phone ?? '').isNotEmpty) '${isEnglish ? "Tel" : "โทร"}:${ct.phone}',
      if ((ct.mobile ?? '').isNotEmpty) '${isEnglish ? "Mobile" : "มือถือ"}:${ct.mobile}',
      if ((ct.email ?? '').isNotEmpty) 'Email:${ct.email}',
    ].join('  ');
  }

  static String _bankStr(ArCustomerBankAccount ba, bool isEnglish) {
    final t = ba.accountType == 'current'
        ? (isEnglish ? 'Current' : 'กระแสรายวัน')
        : ba.accountType == 'savings'
            ? (isEnglish ? 'Savings' : 'ออมทรัพย์')
            : ba.accountType;
    return [
      if (ba.isDefault) '(default)',
      '${ba.bankName ?? ""}${(ba.branchName ?? "").isNotEmpty ? " ${isEnglish ? "Branch" : "สาขา"} ${ba.branchName}" : ""}',
      if ((ba.accountNumber ?? '').isNotEmpty) '${isEnglish ? "Account No." : "เลขบัญชี"}:${ba.accountNumber}',
      if ((ba.accountName ?? '').isNotEmpty)   '${isEnglish ? "Name" : "ชื่อ"}:${ba.accountName}',
      '[$t]',
    ].where((s) => s.trim().isNotEmpty).join('  ');
  }

  List<String> _catLines(ArCustomer c, _Category cat, bool isEnglish) {
    switch (cat) {
      case _Category.generalInfo:
        final p = <String>[];
        if ((c.taxId ?? '').isNotEmpty) {
          final branch = taxBranchLabel(c.taxBranchCode, isEnglish);
          p.add('${isEnglish ? "Tax ID" : "เลขผู้เสียภาษี"}: ${c.taxId}${branch.isEmpty ? '' : ' $branch'}');
        }
        if ((c.businessTypeNameThai ?? '').isNotEmpty) p.add('${isEnglish ? "Business Type" : "ประเภทธุรกิจ"}: ${c.businessTypeCode} ${c.businessTypeNameThai}');
        if ((c.customerGroupName ?? '').isNotEmpty)  p.add('${isEnglish ? "Customer Group" : "กลุ่มลูกค้า"}: ${c.customerGroupCode} ${c.customerGroupName}');
        p.add('${isEnglish ? "Currency" : "สกุลเงิน"}: ${c.currencyCode}');
        final credit = [
          if (c.creditTermMonths > 0) isEnglish ? '${c.creditTermMonths} month(s)' : '${c.creditTermMonths} เดือน',
          if (c.creditTermDays  > 0) isEnglish ? '${c.creditTermDays} day(s)' : '${c.creditTermDays} วัน',
        ].join(' ');
        if (credit.isNotEmpty) p.add('${isEnglish ? "Credit Term" : "เครดิต"}: $credit');
        if (c.creditLimit   > 0) p.add('${isEnglish ? "Credit Limit" : "วงเงิน"}: ${NumberFormat("#,##0.00").format(c.creditLimit)}');
        if (c.discountPercent > 0) p.add('${isEnglish ? "Discount" : "ส่วนลด"}: ${c.discountPercent}%');
        p.add('${isEnglish ? "Billing" : "วางบิล"}: ${c.requiresBilling ? (isEnglish ? "Required" : "ต้องวางบิล") : (isEnglish ? "Not required" : "ไม่บังคับ")}');
        p.add('${isEnglish ? "Status" : "สถานะ"}: ${c.isActive ? (isEnglish ? "Active" : "ใช้งาน") : (isEnglish ? "Inactive" : "ไม่ใช้งาน")}');
        if ((c.remark ?? '').isNotEmpty) p.add('${isEnglish ? "Remark" : "หมายเหตุ"}: ${c.remark}');
        return [p.join('  |  ')];

      case _Category.salesTerritory:
        final p = <String>[];
        if ((c.salesTerritoryNameThai ?? '').isNotEmpty) {
          p.add('${isEnglish ? "Sales Territory" : "เขตการขาย"}: ${c.salesTerritoryCode} ${c.salesTerritoryNameThai}');
        }
        if ((c.salespersonNameThai ?? '').isNotEmpty) {
          p.add('${isEnglish ? "Salesperson" : "พนักงานขาย"}: ${c.salespersonCode} ${c.salespersonNameThai}');
        }
        if ((c.billingCollectorNameThai ?? '').isNotEmpty) {
          p.add('${isEnglish ? "Billing Collector" : "ผู้วางบิล"}: ${c.billingCollectorCode} ${c.billingCollectorNameThai}');
        }
        if ((c.collectionCollectorNameThai ?? '').isNotEmpty) {
          p.add('${isEnglish ? "Collection Collector" : "ผู้รับชำระ"}: ${c.collectionCollectorCode} ${c.collectionCollectorNameThai}');
        }
        return p.isEmpty ? [isEnglish ? '(No data)' : '(ไม่มีข้อมูล)'] : [p.join('  |  ')];

      case _Category.billingCondition:
        return c.billingConditions.isEmpty
            ? [isEnglish ? '(No billing condition)' : '(ไม่มีเงื่อนไขการวางบิล)']
            : c.billingConditions.map((bc) => _billingCondStr(bc, isEnglish)).toList();

      case _Category.paymentCondition:
        return c.paymentConditions.isEmpty
            ? [isEnglish ? '(No payment condition)' : '(ไม่มีเงื่อนไขการรับชำระ)']
            : c.paymentConditions.map((pc) => _paymentCondStr(pc, isEnglish)).toList();

      case _Category.address:
        return c.addresses.isEmpty
            ? [isEnglish ? '(No address)' : '(ไม่มีที่อยู่)']
            : c.addresses.map((a) => _addressStr(a, isEnglish)).toList();

      case _Category.contact:
        return c.contacts.isEmpty
            ? [isEnglish ? '(No contact)' : '(ไม่มีผู้ติดต่อ)']
            : c.contacts.map((ct) => _contactStr(ct, isEnglish)).toList();

      case _Category.bankAccount:
        return c.bankAccounts.isEmpty
            ? [isEnglish ? '(No bank account)' : '(ไม่มีบัญชีธนาคาร)']
            : c.bankAccounts.map((ba) => _bankStr(ba, isEnglish)).toList();

      case _Category.arAccount:
        final p = <String>[];
        if ((c.arAccountCode ?? '').isNotEmpty) {
          p.add('${isEnglish ? "AR Account" : "บัญชีลูกหนี้"}: ${c.arAccountCode} ${c.arAccountNameThai ?? ""}');
        }
        if ((c.groupArAccountCode ?? '').isNotEmpty) {
          p.add('${isEnglish ? "Group Account" : "บัญชีกลุ่ม"}: ${c.groupArAccountCode} ${c.groupArAccountNameThai ?? ""}');
        }
        return p.isEmpty ? [isEnglish ? '(AR account code not specified)' : '(ไม่ระบุรหัสบัญชีลูกหนี้)'] : [p.join('  |  ')];
    }
  }

}
