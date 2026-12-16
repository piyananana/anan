// lib/ar/screens/ar_ap_netting_balance_report_screen.dart — รายงานยอดคงค้างคู่ค้าที่เป็นทั้งลูกค้าและผู้ขาย
//   (user 2026-12-16, project_ar_ap_netting ข้อ 4) บนชุดรายงานกลาง — เมนูอยู่ทั้งใน AR และ AP (หน้าจอเดียวกัน)
//   ต่อคู่: ลูกหนี้คงค้าง/เกินกำหนด, เจ้าหนี้คงค้าง/เกินกำหนด, สุทธิ (ลูกหนี้ − เจ้าหนี้), รอหักกลบ (เอกสารยังไม่โพสต์),
//   หักกลบได้ (ฝั่งที่น้อยกว่า − รอหักกลบ), หักกลบล่าสุด · รวมคู่ที่ยังไม่ผูกแต่เลขภาษี/ชื่อตรงกันได้ (หาคู่ที่ควรผูก)
//   backend: GET /ar_ap_netting/balance_report (ตัวกรองลูกค้ามาตรฐาน + include_suggested) — ยอด ณ ปัจจุบัน สกุลเงินหลัก
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/ar_report_kit.dart';

class ArApNettingBalanceReportScreen extends StatefulWidget {
  const ArApNettingBalanceReportScreen({super.key});

  @override
  State<ArApNettingBalanceReportScreen> createState() => _ArApNettingBalanceReportScreenState();
}

class _ArApNettingBalanceReportScreenState extends State<ArApNettingBalanceReportScreen> {
  final _f = ArFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  bool _suggested = false; // รวมคู่ที่ยังไม่ผูก
  bool _nettableOnly = true; // เฉพาะคู่ที่มียอดค้างทั้งสองฝั่ง
  String _sort = 'nettable'; // nettable / code / net

  List<Map<String, dynamic>> _data = [];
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

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await arReportGet('ar_ap_netting/balance_report', {
        ..._f.params(branch: false, sales: false),
        if (_suggested) 'include_suggested': '1',
      }) as List;
      if (!mounted) return;
      setState(() {
        _data = [for (final x in j) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = [
          '${_isEnglish ? 'As of' : 'ณ วันที่'} ${arDmy.format(DateTime.now())}',
          _f.label(_isEnglish, branch: false),
        ].where((s) => s.trim().isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'sug': _suggested, 'both': _nettableOnly, 'sort': _sort};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _suggested = p['sug'] == true;
      _nettableOnly = p['both'] != false;
      _sort = '${p['sort'] ?? 'nettable'}';
    });
    _generate();
  }

  void _bump(VoidCallback f) => setState(() {
        f();
        _version++;
      });

  List<Widget> _filters(bool e) => [
        ArFilterCard(filter: _f, no: 1, isEnglish: e, onChanged: () => setState(() {}), showBranch: false, showSalesperson: false),
        ReportFilterCard(no: 2, title: e ? 'Options' : 'ตัวเลือก', color: ImKit.gFin, children: [
          ReportCheck(e ? 'Only pairs with balances on both sides' : 'เฉพาะคู่ที่มียอดค้างทั้งสองฝั่ง (หักกลบได้)', _nettableOnly, (v) => _bump(() => _nettableOnly = v)),
          ReportCheck(e ? 'Include unlinked matches (tax ID / name)' : 'รวมคู่ที่ยังไม่ผูก แต่เลขภาษี/ชื่อตรงกัน', _suggested, (v) => setState(() => _suggested = v),
              hint: e ? 'press Generate again' : 'กดประมวลผลใหม่'),
          ReportLabel(e ? 'Sort by' : 'เรียงตาม'),
          ReportSeg<String>(
              options: [('nettable', e ? 'Nettable' : 'ยอดหักกลบได้'), ('net', e ? 'Net' : 'ยอดสุทธิ'), ('code', e ? 'Code' : 'รหัส')],
              value: _sort,
              onChanged: (v) => _bump(() => _sort = v)),
        ]),
        ReportFilterCard(no: 3, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ar_ap_netting_bal', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty
        ? menu.menuNameEn
        : (menu?.menuName ?? (e ? 'Customer-Vendor Balance Report' : 'รายงานยอดคงค้างคู่ค้าที่เป็นทั้งลูกค้าและผู้ขาย'));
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

  String _name(Map<String, dynamic> x, String p) =>
      _isEnglish && '${x['${p}_name_en'] ?? ''}'.trim().isNotEmpty ? '${x['${p}_name_en']}' : '${x['${p}_name_th'] ?? ''}';

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final list = _data.where((x) => !_nettableOnly || (arNum(x['ar_open']) > 0.005 && arNum(x['ap_open']) > 0.005)).toList();
    switch (_sort) {
      case 'net':
        list.sort((a, b) => arNum(b['net']).abs().compareTo(arNum(a['net']).abs()));
      case 'code':
        list.sort((a, b) => '${a['customer_code']}'.compareTo('${b['customer_code']}'));
      default:
        list.sort((a, b) => arNum(b['nettable']).compareTo(arNum(a['nettable'])));
    }
    double arT = 0, arO = 0, apT = 0, apO = 0, pend = 0, nett = 0;
    final rows = <ArRow>[];
    for (final x in list) {
      arT += arNum(x['ar_open']);
      arO += arNum(x['ar_overdue']);
      apT += arNum(x['ap_open']);
      apO += arNum(x['ap_overdue']);
      pend += arNum(x['pending']);
      nett += arNum(x['nettable']);
      final sug = x['suggested'] == true;
      final last = '${x['last_netting_no'] ?? ''}';
      rows.add(ArRow(ArRowKind.detail, [
        '${x['customer_code']}  ${_name(x, 'customer')}',
        '${x['vendor_code']}${sug ? (e ? '  (not linked)' : '  (ยังไม่ผูก)') : ''}',
        arNum(x['ar_open']),
        arNum(x['ar_overdue']),
        arNum(x['ap_open']),
        arNum(x['ap_overdue']),
        arNum(x['net']),
        arNum(x['pending']),
        arNum(x['nettable']),
        last.isEmpty ? '' : '$last ${arDate(x['last_netting_date'])}',
      ], customerCode: '${x['customer_code']}', customerName: _name(x, 'customer'), color: sug ? ImKit.amber : null));
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Total (${list.length})' : 'รวม (${list.length} คู่)', '', arT, arO, apT, apO, arT - apT, pend, nett, '']));
    final linked = _data.where((x) => x['suggested'] != true).toList();
    final both = linked.where((x) => arNum(x['ar_open']) > 0.005 && arNum(x['ap_open']) > 0.005).length;
    final sugCount = _data.where((x) => x['suggested'] == true).length;
    void openNetting() => ImKit.openMenu(context, 'ArApNettingScreen', 'หักกลบลบหนี้ (ลูกหนี้-เจ้าหนี้)', 'AR/AP Netting', e);
    final kpis = [
      ImKpi(e ? 'Linked pairs' : 'คู่ที่ผูกแล้ว', '${linked.length}', e ? '$both with balances on both sides' : 'มียอดค้างทั้งสองฝั่ง $both คู่'),
      ImKpi(e ? 'Nettable now' : 'หักกลบได้ตอนนี้', arMoney.format(nett), e ? 'smaller side less pending' : 'ฝั่งที่น้อยกว่า หักยอดที่รอหักกลบแล้ว', onTap: nett > 0 ? openNetting : null),
      ImKpi(e ? 'Awaiting netting' : 'รอหักกลบ (ยังไม่โพสต์)', arMoney.format(pend), e ? 'draft / awaiting approval' : 'ร่าง / รออนุมัติ / อนุมัติแล้ว', onTap: pend > 0 ? openNetting : null),
      ImKpi(e ? 'AR / AP open' : 'ลูกหนี้ / เจ้าหนี้คงค้าง', '${arMoney.format(arT)} / ${arMoney.format(apT)}', e ? 'net ${arMoney.format(arT - apT)}' : 'สุทธิ ${arMoney.format(arT - apT)}'),
      if (_suggested) ImKpi(e ? 'Not linked yet' : 'ยังไม่ผูก (แนะนำ)', '$sugCount', e ? 'link them on the netting screen' : 'ผูกได้ที่หน้าหักกลบลบหนี้', warn: sugCount > 0, onTap: sugCount > 0 ? openNetting : null),
    ];
    return ArReportResult(
      key: const ValueKey('netting_bal'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Customer' : 'ลูกค้า', 9),
        ArCol(e ? 'Vendor' : 'ผู้ขาย', 3.6),
        ArCol(e ? 'AR open' : 'ลูกหนี้คงค้าง', 3.8, fmt: ArFmt.money),
        ArCol(e ? 'AR overdue' : 'ลูกหนี้เกินกำหนด', 3.6, fmt: ArFmt.money),
        ArCol(e ? 'AP open' : 'เจ้าหนี้คงค้าง', 3.8, fmt: ArFmt.money),
        ArCol(e ? 'AP overdue' : 'เจ้าหนี้เกินกำหนด', 3.6, fmt: ArFmt.money),
        ArCol(e ? 'Net (AR - AP)' : 'สุทธิ (ลูกหนี้-เจ้าหนี้)', 3.8, fmt: ArFmt.money, blankZero: false),
        ArCol(e ? 'Awaiting netting' : 'รอหักกลบ', 3.4, fmt: ArFmt.money),
        ArCol(e ? 'Nettable' : 'หักกลบได้', 3.8, fmt: ArFmt.money),
        ArCol(e ? 'Last netting' : 'หักกลบล่าสุด', 5),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานยอดคงค้างคู่ค้าลูกค้าผู้ขาย',
      fileEn: 'CustomerVendorBalance',
      condition: '$_runCond${_nettableOnly ? (e ? '  |  both sides open' : '  |  มียอดค้างทั้งสองฝั่ง') : ''}${_suggested ? (e ? '  |  incl. unlinked matches' : '  |  รวมคู่ที่ยังไม่ผูก') : ''}',
      summary: e ? '${list.length} pairs · nettable ${arMoney.format(nett)}' : '${list.length} คู่ · หักกลบได้ ${arMoney.format(nett)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      landscape: true,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No customer is linked to a vendor yet' : 'ยังไม่มีลูกค้าที่ผูกกับผู้ขาย',
      onCustomer: (code, name) => showArCustomerMovement(context, code: code, name: name, from: DateTime(DateTime.now().year, 1, 1), to: DateTime.now(), isEnglish: e),
    );
  }
}
