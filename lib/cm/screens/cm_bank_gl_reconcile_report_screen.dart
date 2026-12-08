// lib/cm/screens/cm_bank_gl_reconcile_report_screen.dart — รายงานกระทบยอดบัญชีแยกประเภท บนชุดรายงานกลาง (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 1)
//   ซ้าย: ณ วันที่ / บัญชี (ตัวกรองมาตรฐาน CM) / เฉพาะบัญชีที่ยอดไม่ตรง / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (บัญชีที่ตรวจ ตรงกัน ไม่ตรง ยอด CM/GL) + ตาราง/PDF/Excel; กดบัญชี = รายการเคลื่อนไหว
//   backend: GET /cm_bank_gl_reconcile — ยอด GL ในปีบัญชีของวันที่ (เดิมรวมทุกปี ทำให้นับยอดยกไปซ้ำหลังปิดปี — แก้ 2026-12-02)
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
import '../widgets/cm_report_kit.dart';

class CmBankGlReconcileReportScreen extends StatefulWidget {
  const CmBankGlReconcileReportScreen({super.key});
  @override
  State<CmBankGlReconcileReportScreen> createState() => _CmBankGlReconcileReportScreenState();
}

class _CmBankGlReconcileReportScreenState extends State<CmBankGlReconcileReportScreen> {
  final _f = CmFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  bool _unmatchedOnly = false;

  List<Map<String, dynamic>> _rows = [];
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
      await CmFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await cmReportGet('cm_bank_gl_reconcile', {'as_of_date': arYmd.format(_asOf), ..._f.params()});
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = ['${_isEnglish ? 'As of' : 'ณ วันที่'} ${arDmy.format(_asOf)}', _f.label(_isEnglish)].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'un': _unmatchedOnly};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _unmatchedOnly = p['un'] == true;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'As of' : 'ณ วันที่', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'Balances as of' : 'ยอด ณ วันที่'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
        ]),
        CmFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Display' : 'การแสดงผล', color: ImKit.gFin, children: [
          ReportCheck(e ? 'Only accounts that do not match' : 'เฉพาะบัญชีที่ยอดไม่ตรง', _unmatchedOnly, (v) => setState(() {
                _unmatchedOnly = v;
                _version++;
              })),
          Text(e ? 'GL = posted entries in the fiscal year of the date (incl. the opening period).' : 'ยอด GL = รายการที่ผ่านแล้วในปีบัญชีของวันที่ (รวมงวดยกยอด)',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
          Text(
              e
                  ? 'Uncleared cheques = cheques still in a holding account (e.g. post-dated cheques); they move to the bank GL account when cleared. Difference = CM - uncleared cheques - GL.'
                  : 'เช็ครอผ่าน = เช็คที่ยังอยู่ในบัญชีพัก (เช่น เช็ครับ/จ่ายลงวันที่ล่วงหน้า) ย้ายเข้าบัญชี GL ธนาคารตอนผ่านเช็ค ผลต่าง = ยอด CM - เช็ครอผ่าน - ยอด GL',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'cm_gl_rec', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Bank vs GL Reconciliation' : 'รายงานกระทบยอดบัญชีแยกประเภท'));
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
    final list = _unmatchedOnly ? _rows.where((r) => r['is_matched'] != true).toList() : _rows;
    String name(Map<String, dynamic> r) => e && '${r['bank_account_name_en'] ?? ''}'.trim().isNotEmpty ? '${r['bank_account_name_en']}' : '${r['bank_account_name'] ?? ''}';
    String glName(Map<String, dynamic> r) => e && '${r['gl_account_name_en'] ?? ''}'.trim().isNotEmpty ? '${r['gl_account_name_en']}' : '${r['gl_account_name'] ?? ''}';
    final rows = <ArRow>[
      for (final r in list)
        ArRow(ArRowKind.detail, [
          '${r['bank_account_code']}  ${name(r)}${r['cm_type'] == 'PETTY_CASH' ? (e ? '  (petty cash)' : '  (เงินสดย่อย)') : ''}',
          '${r['gl_account_code'] ?? ''}  ${glName(r)}',
          '${r['currency_code'] ?? ''}',
          arNum(r['cm_balance']),
          arNum(r['checks_in_transit']),
          arNum(r['gl_balance']),
          arNum(r['difference']),
          r['is_matched'] == true ? (e ? 'Matched' : 'ตรงกัน') : (e ? 'Not matched' : 'ไม่ตรง'),
        ], customerCode: '${r['bank_account_code']}', customerName: name(r), color: r['is_matched'] == true ? null : ImKit.red),
    ];
    double s(String k) => list.fold(0.0, (a, r) => a + arNum(r[k]));
    rows.add(ArRow(ArRowKind.total, [e ? 'Total (${list.length})' : 'รวม (${list.length} บัญชี)', '', '', s('cm_balance'), s('checks_in_transit'), s('gl_balance'), s('difference'), '']));
    final bad = _rows.where((r) => r['is_matched'] != true).toList();
    final kpis = [
      ImKpi(e ? 'Accounts checked' : 'บัญชีที่ตรวจ', '${_rows.length}', e ? 'with a GL account' : 'ที่ผูกบัญชี GL'),
      ImKpi(e ? 'Matched' : 'ตรงกัน', '${_rows.length - bad.length}', ''),
      ImKpi(e ? 'Not matched' : 'ไม่ตรง', '${bad.length}', '${e ? 'difference' : 'ผลต่างรวม'} ${arMoney.format(bad.fold(0.0, (a, r) => a + arNum(r['difference'])))}',
          warn: bad.isNotEmpty, onTap: bad.isEmpty ? null : () => setState(() {
                _unmatchedOnly = true;
                _version++;
              })),
      ImKpi(e ? 'CM / GL' : 'ยอด CM / GL', arMoney.format(_rows.fold(0.0, (a, r) => a + arNum(r['cm_balance']))), arMoney.format(_rows.fold(0.0, (a, r) => a + arNum(r['gl_balance'])))),
    ];
    return ArReportResult(
      key: const ValueKey('cmglrec'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Account' : 'บัญชี', 9),
        ArCol(e ? 'GL account' : 'บัญชี GL', 8),
        ArCol(e ? 'Cur.' : 'สกุล', 2),
        ArCol(e ? 'CM balance' : 'ยอด CM', 4.4, fmt: ArFmt.money, blankZero: false),
        ArCol(e ? 'Uncleared cheques' : 'เช็ครอผ่าน', 4, fmt: ArFmt.money),
        ArCol(e ? 'GL balance' : 'ยอด GL', 4.4, fmt: ArFmt.money, blankZero: false),
        ArCol(e ? 'Difference' : 'ผลต่าง', 4, fmt: ArFmt.money),
        ArCol(e ? 'Status' : 'สถานะ', 3),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานกระทบยอดบัญชีแยกประเภท',
      fileEn: 'CmBankGlReconcile',
      condition: '$_runCond${_unmatchedOnly ? (e ? '  |  Not matched only' : '  |  เฉพาะที่ไม่ตรง') : ''}',
      summary: e ? '${_rows.length} accounts · ${bad.length} not matched' : '${_rows.length} บัญชี · ไม่ตรง ${bad.length} บัญชี',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No accounts with a GL account configured' : 'ไม่มีบัญชีที่ผูกบัญชี GL',
      onCustomer: (code, nm) {
        final a = CmFilter.accountList.where((x) => x.accountCode == code).firstOrNull;
        if (a?.id != null) showCmAccountMovement(context, accountId: a!.id!, code: code, name: nm, from: DateTime(_asOf.year, _asOf.month, 1), to: _asOf, isEnglish: e);
      },
    );
  }
}
