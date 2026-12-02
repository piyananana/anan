// lib/cm/screens/cm_cash_flow_statement_screen.dart — งบกระแสเงินสด (CM) บนชุดรายงานกลาง (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 1)
//   ซ้าย: ช่วงวันที่ / บัญชี (ตัวกรองมาตรฐาน CM — รวมเงินสดย่อย) / การแสดงผล (สรุปรวม หรือแยกตามบัญชี) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (ยกมา รับ จ่าย โอน ปรับ FX ยกไป) + ตาราง/PDF/Excel; กดบัญชี = รายการเคลื่อนไหว
//   backend: GET /cm_cash_flow_statement (+ ตัวกรองมาตรฐาน) — คำนวณเดิม (ยกมาจาก utils/cmBankBalance.js, โอนระหว่างบัญชี CM50 แยกออก)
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

class CmCashFlowStatementScreen extends StatefulWidget {
  const CmCashFlowStatementScreen({super.key});
  @override
  State<CmCashFlowStatementScreen> createState() => _CmCashFlowStatementScreenState();
}

class _CmCashFlowStatementScreenState extends State<CmCashFlowStatementScreen> {
  final _f = CmFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  bool _byAccount = false;

  List<Map<String, dynamic>> _rows = [];
  Map<String, dynamic> _totals = {};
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
      final j = await cmReportGet('cm_cash_flow_statement', {'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to), ..._f.params()});
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _totals = Map<String, dynamic>.from((j['totals'] as Map?) ?? const {});
        _generated = true;
        _runCond = ['${arDmy.format(_from)} - ${arDmy.format(_to)}', _f.label(_isEnglish)].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'acc': _byAccount};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _byAccount = p['acc'] == true;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(no: 1, isEnglish: e, label: e ? 'Date range' : 'ช่วงวันที่', from: _from, to: _to, onChanged: (a, b) => setState(() {
              _from = a;
              _to = b;
            })),
        CmFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Display' : 'การแสดงผล', color: ImKit.gFin, children: [
          ReportSeg<bool>(options: [(false, e ? 'Summary' : 'รวมทุกบัญชี'), (true, e ? 'By account' : 'แยกตามบัญชี')], value: _byAccount, onChanged: (v) => setState(() {
                _byAccount = v;
                _version++;
              })),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'cm_cash_flow', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Cash Flow Statement' : 'งบกระแสเงินสด'));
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
    double t(String k) => arNum(_totals[k]);
    String name(Map<String, dynamic> r) => e && '${r['bank_account_name_en'] ?? ''}'.trim().isNotEmpty ? '${r['bank_account_name_en']}' : '${r['bank_account_name'] ?? ''}';
    final lines = <(String, String, String)>[
      ('receipts', 'รับ', 'Receipts'),
      ('payments', 'จ่าย', 'Payments'),
      ('transfer_in', 'โอนเข้าระหว่างบัญชี', 'Transfers in'),
      ('transfer_out', 'โอนออกระหว่างบัญชี', 'Transfers out'),
      ('fx_adj', 'ผลปรับมูลค่า FX', 'FX revaluation'),
    ];
    double signed(String k, double v) => (k == 'payments' || k == 'transfer_out') ? -v : v;
    final List<ArCol> cols;
    final rows = <ArRow>[];
    if (_byAccount) {
      cols = [
        ArCol(e ? 'Account' : 'บัญชี', 10),
        ArCol(e ? 'Cur.' : 'สกุล', 2),
        ArCol(e ? 'Opening' : 'ยกมา', 4, fmt: ArFmt.money, blankZero: false),
        for (final l in lines) ArCol(e ? l.$3 : l.$2, 3.8, fmt: ArFmt.money),
        ArCol(e ? 'Closing' : 'ยกไป', 4, fmt: ArFmt.money, blankZero: false),
      ];
      for (final r in _rows) {
        rows.add(ArRow(ArRowKind.detail, [
          '${r['bank_account_code']}  ${name(r)}${r['cm_type'] == 'PETTY_CASH' ? (e ? '  (petty cash)' : '  (เงินสดย่อย)') : ''}',
          '${r['currency_code'] ?? ''}',
          arNum(r['opening']),
          for (final l in lines) signed(l.$1, arNum(r[l.$1])),
          arNum(r['closing']),
        ], customerCode: '${r['bank_account_code']}', customerName: name(r)));
      }
      rows.add(ArRow(ArRowKind.total, [e ? 'Total' : 'รวม', '', t('opening'), for (final l in lines) signed(l.$1, t(l.$1)), t('closing')]));
    } else {
      cols = [ArCol(e ? 'Item' : 'รายการ', 14), ArCol(e ? 'Amount' : 'จำนวนเงิน', 5, fmt: ArFmt.money, blankZero: false)];
      rows.add(ArRow(ArRowKind.group, [e ? 'Opening balance' : 'ยอดยกมา', t('opening')]));
      for (final l in lines) {
        rows.add(ArRow(ArRowKind.detail, [e ? l.$3 : l.$2, signed(l.$1, t(l.$1))], indent: 1));
      }
      rows.add(ArRow(ArRowKind.detail, [e ? 'Net change' : 'เปลี่ยนแปลงสุทธิ', t('closing') - t('opening')], indent: 1, color: t('closing') < t('opening') ? ImKit.red : null));
      rows.add(ArRow(ArRowKind.total, [e ? 'Closing balance' : 'ยอดยกไป', t('closing')]));
    }
    final kpis = [
      ImKpi(e ? 'Opening' : 'ยอดยกมา', arMoney.format(t('opening')), arDmy.format(_from)),
      ImKpi(e ? 'Receipts' : 'รับ', arMoney.format(t('receipts')), ''),
      ImKpi(e ? 'Payments' : 'จ่าย', arMoney.format(t('payments')), ''),
      ImKpi(e ? 'Transfers in / out' : 'โอนเข้า / ออก', '${arMoney.format(t('transfer_in'))} / ${arMoney.format(t('transfer_out'))}', e ? 'between own accounts' : 'ระหว่างบัญชีของบริษัท'),
      ImKpi(e ? 'FX revaluation' : 'ปรับมูลค่า FX', arMoney.format(t('fx_adj')), ''),
      ImKpi(e ? 'Closing' : 'ยอดยกไป', arMoney.format(t('closing')), e ? '${_rows.length} accounts' : '${_rows.length} บัญชี'),
    ];
    return ArReportResult(
      key: const ValueKey('cmcf'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'งบกระแสเงินสด',
      fileEn: 'CmCashFlow',
      condition: _runCond,
      summary: e ? '${_rows.length} accounts · closing ${arMoney.format(t('closing'))}' : '${_rows.length} บัญชี · ยอดยกไป ${arMoney.format(t('closing'))}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      landscape: _byAccount,
      canPrint: canPrint,
      canExport: canExport,
      groupsCollapsible: false,
      onCustomer: (code, nm) {
        final a = CmFilter.accountList.where((x) => x.accountCode == code).firstOrNull;
        if (a?.id != null) showCmAccountMovement(context, accountId: a!.id!, code: code, name: nm, from: _from, to: _to, isEnglish: e);
      },
    );
  }
}
