// lib/ap/screens/ap_vendor_report_screen.dart — รายงานผู้ขาย บนชุดรายงานกลาง (user 2026-12-02, project_ap_redesign_parts ส่วนที่ 1)
//   ตัวกรองผู้ขายมาตรฐาน (ช่วงรหัส หลายกลุ่ม ประเภท สกุลเงิน) + สถานะ + หมวดรายละเอียดที่พิมพ์ (คงหมวดและรูปแบบข้อความเดิม)
//   backend GET /ap_vendor/report ส่งที่อยู่/ผู้ติดต่อ/บัญชีธนาคารมาในครั้งเดียว (ไม่ต้องโหลดทีละราย); กดผู้ขาย = รายการเคลื่อนไหว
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
import '../models/ap_vendor.dart';
import '../widgets/ap_report_kit.dart';

enum _Category { generalInfo, address, contact, bankAccount, apAccount }

extension _CatLabel on _Category {
  String label(bool e) => switch (this) {
        _Category.generalInfo => e ? 'General Information' : 'ข้อมูลทั่วไป',
        _Category.address => e ? 'Address' : 'ที่อยู่',
        _Category.contact => e ? 'Contact' : 'ผู้ติดต่อ',
        _Category.bankAccount => e ? 'Bank Account' : 'บัญชีธนาคาร',
        _Category.apAccount => e ? 'AP Account / Payment Method' : 'บัญชีเจ้าหนี้/ประเภทการชำระ',
      };
}

class ApVendorReportScreen extends StatefulWidget {
  const ApVendorReportScreen({super.key});

  @override
  State<ApVendorReportScreen> createState() => _ApVendorReportScreenState();
}

class _ApVendorReportScreenState extends State<ApVendorReportScreen> {
  final _f = ApFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  final Set<String> _status = {'active'};
  final Set<_Category> _cats = {_Category.generalInfo};
  bool _oneLine = false;

  List<ApVendor> _data = [];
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
      await ApFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await apReportGet('ap_vendor/report', {
        ..._f.params(branch: false),
        if (_status.length == 1) 'status': _status.first,
      }) as List;
      final list = [for (final x in j) ApVendor.fromJson(Map<String, dynamic>.from(x as Map))]..sort((a, b) => a.vendorCode.compareTo(b.vendorCode));
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _data = list;
        _generated = true;
        _runCond = [
          _f.label(e, branch: false),
          '${e ? 'Status' : 'สถานะ'}: ${_status.map((s) => s == 'active' ? (e ? 'active' : 'ใช้งาน') : (e ? 'inactive' : 'ไม่ใช้งาน')).join(', ')}',
          '${e ? 'Sections' : 'หมวด'}: ${_Category.values.where(_cats.contains).map((c) => c.label(e)).join(', ')}',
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
        ApFilterCard(filter: _f, no: 1, isEnglish: e, onChanged: () => setState(() {}), showBranch: false),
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
              ReportChip(c.label(e), _cats.contains(c), () => setState(() {
                    _cats.contains(c) ? _cats.remove(c) : _cats.add(c);
                    _version++;
                  })),
          ]),
          ReportCheck(e ? 'List only (no detail lines)' : 'รายชื่ออย่างเดียว (ไม่แสดงบรรทัดรายละเอียด)', _oneLine, (v) => setState(() {
                _oneLine = v;
                _version++;
              })),
        ]),
        ReportFilterCard(no: 3, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ap_vendor', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Vendor Report' : 'รายงานผู้ขาย'));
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

  String _typeName(String? t, bool e) => t == 'individual' ? (e ? 'Individual' : 'บุคคลธรรมดา') : (t == 'juristic' ? (e ? 'Juristic' : 'นิติบุคคล') : '');

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final rows = <ArRow>[];
    final detailCats = _Category.values.where((c) => _cats.contains(c) && c != _Category.generalInfo).toList();
    for (final v in _data) {
      final name = e && (v.vendorNameEn ?? '').trim().isNotEmpty ? v.vendorNameEn! : v.vendorNameTh;
      final credit = [
        if (v.creditTermMonths > 0) e ? '${v.creditTermMonths} mo' : '${v.creditTermMonths} เดือน',
        if (v.creditTermDays > 0) e ? '${v.creditTermDays} days' : '${v.creditTermDays} วัน',
      ].join(' ');
      final branch = taxBranchLabel(v.taxBranchCode, e);
      rows.add(ArRow(!_oneLine && _cats.isNotEmpty ? ArRowKind.group : ArRowKind.detail, [
        v.vendorCode,
        name,
        v.vendorGroupCode ?? '',
        '${v.taxId ?? ''}${branch.isEmpty ? '' : ' $branch'}',
        _typeName(v.vendorType, e),
        v.currencyCode,
        credit,
        v.creditLimit,
        v.isActive ? (e ? 'Active' : 'ใช้งาน') : (e ? 'Inactive' : 'ไม่ใช้งาน'),
      ], customerCode: v.vendorCode, customerName: name, color: v.isActive ? null : ImKit.ink3));
      if (_oneLine) continue;
      for (final cat in [if (_cats.contains(_Category.generalInfo)) _Category.generalInfo, ...detailCats]) {
        final lines = _catLines(v, cat, e);
        for (var i = 0; i < lines.length; i++) {
          rows.add(ArRow(ArRowKind.detail, ['', '${i == 0 ? '${cat.label(e)}: ' : ''}${lines[i]}', '', '', '', '', '', null, ''], indent: 1));
        }
      }
    }
    final active = _data.where((v) => v.isActive).length;
    final indiv = _data.where((v) => v.vendorType == 'individual').length;
    final foreign = _data.where((v) => ApFilter.baseCurrency.isNotEmpty && v.currencyCode != ApFilter.baseCurrency).toList();
    final noBank = _data.where((v) => v.bankAccounts.isEmpty).length;
    final noTax = _data.where((v) => (v.taxId ?? '').trim().isEmpty).length;
    final kpis = [
      ImKpi(e ? 'Vendors' : 'ผู้ขาย', '${_data.length}', e ? 'active $active · inactive ${_data.length - active}' : 'ใช้งาน $active · ไม่ใช้งาน ${_data.length - active}'),
      ImKpi(e ? 'Juristic / individual' : 'นิติบุคคล / บุคคลธรรมดา', '${_data.length - indiv} / $indiv', e ? 'PND 53 / PND 3' : 'ภ.ง.ด.53 / ภ.ง.ด.3'),
      ImKpi(e ? 'Foreign currency' : 'เงินตราต่างประเทศ', '${foreign.length}', {for (final v in foreign) v.currencyCode}.join(' · ')),
      ImKpi(e ? 'No bank account' : 'ไม่มีบัญชีธนาคาร', '$noBank', e ? 'cannot pay by transfer' : 'จ่ายโอนไม่ได้', warn: noBank > 0),
      ImKpi(e ? 'No tax ID' : 'ไม่มีเลขผู้เสียภาษี', '$noTax', e ? 'needed for WHT forms' : 'ต้องใช้ในใบแนบ ภ.ง.ด.', warn: noTax > 0),
    ];
    return ArReportResult(
      key: const ValueKey('vendr'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Code' : 'รหัส', 3.6),
        ArCol(e ? 'Vendor name / details' : 'ชื่อผู้ขาย / รายละเอียด', 16),
        ArCol(e ? 'Group' : 'กลุ่ม', 3),
        ArCol(e ? 'Tax ID / branch' : 'เลขผู้เสียภาษี / สาขา', 6),
        ArCol(e ? 'Type' : 'ประเภท', 3),
        ArCol(e ? 'Currency' : 'สกุลเงิน', 2.4),
        ArCol(e ? 'Credit' : 'เครดิต', 3),
        ArCol(e ? 'Credit limit' : 'วงเงิน', 4, fmt: ArFmt.money),
        ArCol(e ? 'Status' : 'สถานะ', 2.8),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานผู้ขาย',
      fileEn: 'ApVendors',
      condition: _runCond,
      summary: e ? '${_data.length} vendors' : '${_data.length} ผู้ขาย',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) => showApVendorMovement(context, code: code, name: name, from: DateTime(DateTime.now().year, 1, 1), to: DateTime.now(), isEnglish: e),
    );
  }

  // ─── formatters (รูปแบบข้อความเดิม) ───────────────────────────────────────
  static String _addressStr(ApVendorAddress a, bool e) {
    final typeLabel = {
      'billing': e ? 'Invoice' : 'ใบแจ้งหนี้',
      'shipping': e ? 'Shipping' : 'จัดส่ง',
      'billing note': e ? 'Billing Note' : 'วางบิล',
      'payment': e ? 'Payment' : 'ชำระเงิน',
    };
    final t = typeLabel[a.addressType] ?? a.addressType;
    return [
      '[$t]${a.isDefault ? (e ? '(Primary)' : '(หลัก)') : ''}',
      if ((a.addressNo ?? '').isNotEmpty) a.addressNo!,
      if ((a.addressBuildingVillage ?? '').isNotEmpty) a.addressBuildingVillage!,
      if ((a.addressAlley ?? '').isNotEmpty) '${e ? 'Alley ' : 'ซ.'}${a.addressAlley}',
      if ((a.addressRoad ?? '').isNotEmpty) '${e ? 'Road ' : 'ถ.'}${a.addressRoad}',
      if ((a.addressSubDistrict ?? '').isNotEmpty) a.addressSubDistrict!,
      if ((a.addressDistrict ?? '').isNotEmpty) a.addressDistrict!,
      if ((a.addressProvince ?? '').isNotEmpty) a.addressProvince!,
      if ((a.addressZipCode ?? '').isNotEmpty) a.addressZipCode!,
      if ((a.addressCountry ?? '').isNotEmpty && a.addressCountry != 'Thailand') a.addressCountry!,
    ].join(' ');
  }

  static String _contactStr(ApVendorContact ct, bool e) => [
        if (ct.isDefault) (e ? '(Primary)' : '(หลัก)'),
        ct.contactName,
        if ((ct.position ?? '').isNotEmpty) ct.position!,
        if ((ct.phone ?? '').isNotEmpty) '${e ? 'Tel:' : 'โทร:'}${ct.phone}',
        if ((ct.mobile ?? '').isNotEmpty) '${e ? 'Mobile:' : 'มือถือ:'}${ct.mobile}',
        if ((ct.email ?? '').isNotEmpty) 'Email:${ct.email}',
      ].join('  ');

  static String _bankStr(ApVendorBankAccount ba, bool e) {
    final t = ba.accountType == 'current' ? (e ? 'Current' : 'กระแสรายวัน') : (ba.accountType == 'savings' ? (e ? 'Savings' : 'ออมทรัพย์') : ba.accountType);
    return [
      if (ba.isDefault) (e ? '(Primary)' : '(หลัก)'),
      '${ba.bankName ?? ''}${(ba.branchName ?? '').isNotEmpty ? '${e ? ' Branch ' : ' สาขา '}${ba.branchName}' : ''}',
      if ((ba.accountNumber ?? '').isNotEmpty) '${e ? 'Account No.:' : 'เลขบัญชี:'}${ba.accountNumber}',
      if ((ba.accountName ?? '').isNotEmpty) '${e ? 'Name:' : 'ชื่อ:'}${ba.accountName}',
      '[$t]',
    ].where((s) => s.trim().isNotEmpty).join('  ');
  }

  List<String> _catLines(ApVendor v, _Category cat, bool e) {
    switch (cat) {
      case _Category.generalInfo:
        final p = <String>[];
        if ((v.businessTypeNameThai ?? '').isNotEmpty) p.add('${e ? 'Business Type: ' : 'ประเภทธุรกิจ: '}${v.businessTypeCode} ${v.businessTypeNameThai}');
        if ((v.vendorGroupName ?? '').isNotEmpty) p.add('${e ? 'Vendor Group: ' : 'กลุ่มผู้ขาย: '}${v.vendorGroupCode} ${v.vendorGroupName}');
        if (v.creditLimit > 0) p.add('${e ? 'Credit Limit: ' : 'วงเงินเครดิต: '}${NumberFormat('#,##0.00').format(v.creditLimit)}');
        if ((v.oldVendorCode ?? '').isNotEmpty) p.add('${e ? 'Old code: ' : 'รหัสเก่า: '}${v.oldVendorCode}');
        if ((v.remark ?? '').isNotEmpty) p.add('${e ? 'Remark: ' : 'หมายเหตุ: '}${v.remark}');
        return p.isEmpty ? [e ? '(No data)' : '(ไม่มีข้อมูล)'] : [p.join('  |  ')];
      case _Category.address:
        return v.addresses.isEmpty ? [e ? '(No address)' : '(ไม่มีที่อยู่)'] : v.addresses.map((a) => _addressStr(a, e)).toList();
      case _Category.contact:
        return v.contacts.isEmpty ? [e ? '(No contact)' : '(ไม่มีผู้ติดต่อ)'] : v.contacts.map((c) => _contactStr(c, e)).toList();
      case _Category.bankAccount:
        return v.bankAccounts.isEmpty ? [e ? '(No bank account)' : '(ไม่มีบัญชีธนาคาร)'] : v.bankAccounts.map((b) => _bankStr(b, e)).toList();
      case _Category.apAccount:
        final p = <String>[
          (v.apAccountCode ?? '').isNotEmpty
              ? '${e ? 'AP Account: ' : 'บัญชีเจ้าหนี้: '}${v.apAccountCode} ${v.apAccountNameThai ?? ''}'
              : (e ? '(AP account not specified)' : '(ไม่ระบุรหัสบัญชีเจ้าหนี้)'),
          (v.paymentMethodCode ?? '').isNotEmpty
              ? '${e ? 'Payment Method: ' : 'ประเภทการชำระ: '}${v.paymentMethodCode} ${(e && (v.paymentMethodNameEng ?? '').isNotEmpty ? v.paymentMethodNameEng : v.paymentMethodNameThai) ?? ''}'
              : (e ? '(Payment method not specified)' : '(ไม่ระบุประเภทการชำระ)'),
        ];
        return [p.join('  |  ')];
    }
  }
}
