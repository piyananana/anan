// lib/cm/screens/cm_fx_gain_loss_report_screen.dart — รายงานกำไร/ขาดทุนจากอัตราแลกเปลี่ยน (CM) บนชุดรายงานกลาง (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 1)
//   ซ้าย: ช่วงวันที่ปรับมูลค่า / บัญชี (ตัวกรองมาตรฐาน CM) / การแสดงผล / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (กำไร ขาดทุน สุทธิ แยกสกุล) + ตารางจัดกลุ่มตามเอกสารปรับมูลค่าหรือบัญชี / PDF / Excel
//   backend: GET /cm_fx_gain_loss_report (+ ตัวกรองมาตรฐาน) — จากการปรับมูลค่าเงินฝากต่างประเทศที่ผ่านรายการแล้ว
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

class CmFxGainLossReportScreen extends StatefulWidget {
  const CmFxGainLossReportScreen({super.key});
  @override
  State<CmFxGainLossReportScreen> createState() => _CmFxGainLossReportScreenState();
}

class _CmFxGainLossReportScreenState extends State<CmFxGainLossReportScreen> {
  final _f = CmFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, 1, 1);
  DateTime _to = DateTime.now();
  String _group = 'doc'; // doc / account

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
      final j = await cmReportGet('cm_fx_gain_loss_report', {'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to), ..._f.params()});
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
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

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'group': _group};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _group = '${p['group'] ?? 'doc'}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(no: 1, isEnglish: e, label: e ? 'Revaluation date' : 'ช่วงวันที่ปรับมูลค่า', from: _from, to: _to, onChanged: (a, b) => setState(() {
              _from = a;
              _to = b;
            })),
        CmFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Display' : 'การแสดงผล', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Group by' : 'จัดกลุ่มตาม'),
          ReportSeg<String>(options: [('doc', e ? 'Revaluation' : 'เอกสารปรับมูลค่า'), ('account', e ? 'Account' : 'บัญชี')], value: _group, onChanged: (v) => setState(() {
                _group = v;
                _version++;
              })),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'cm_fx', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'CM FX Gain/Loss Report' : 'รายงานกำไร/ขาดทุนจากอัตราแลกเปลี่ยน'));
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
    String name(Map<String, dynamic> r) => e && '${r['bank_account_name_en'] ?? ''}'.trim().isNotEmpty ? '${r['bank_account_name_en']}' : '${r['bank_account_name'] ?? ''}';
    String acc(Map<String, dynamic> r) => '${r['bank_account_code'] ?? ''}  ${name(r)}';
    String doc(Map<String, dynamic> r) => '${r['gl_doc_no'] ?? '#${r['revaluation_id']}'}  ${arDate(r['revaluation_date'])}';
    String key(Map<String, dynamic> r) => _group == 'doc' ? doc(r) : acc(r);
    final sorted = [..._rows]..sort((a, b) => key(a).compareTo(key(b)));
    final rows = <ArRow>[];
    String? cur;
    for (final r in sorted) {
      if (key(r) != cur) {
        cur = key(r);
        final g = sorted.where((x) => key(x) == cur);
        rows.add(ArRow(ArRowKind.group, ['$cur (${g.length})', '', null, null, g.fold<double>(0, (s, x) => s + arNum(x['balance_lc_book'])), g.fold<double>(0, (s, x) => s + arNum(x['balance_lc_new'])), g.fold<double>(0, (s, x) => s + arNum(x['fx_gain_loss']))],
            customerCode: _group == 'account' ? '${r['bank_account_code']}' : null, customerName: name(r)));
      }
      rows.add(ArRow(ArRowKind.detail, [
        _group == 'doc' ? acc(r) : doc(r),
        '${r['currency_code'] ?? ''}',
        arNum(r['balance_fc']),
        arNum(r['new_rate']),
        arNum(r['balance_lc_book']),
        arNum(r['balance_lc_new']),
        arNum(r['fx_gain_loss']),
      ], indent: 1, customerCode: _group == 'doc' ? '${r['bank_account_code']}' : null, customerName: name(r), color: arNum(r['fx_gain_loss']) < 0 ? ImKit.red : null));
    }
    final gain = _rows.fold(0.0, (s, r) => s + (arNum(r['fx_gain_loss']) > 0 ? arNum(r['fx_gain_loss']) : 0));
    final loss = _rows.fold(0.0, (s, r) => s + (arNum(r['fx_gain_loss']) < 0 ? arNum(r['fx_gain_loss']) : 0));
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', null, null, _rows.fold<double>(0.0, (s, r) => s + arNum(r['balance_lc_book'])), _rows.fold<double>(0.0, (s, r) => s + arNum(r['balance_lc_new'])), gain + loss]));
    final byCur = <String, double>{};
    for (final r in _rows) {
      byCur.update('${r['currency_code']}', (v) => v + arNum(r['fx_gain_loss']), ifAbsent: () => arNum(r['fx_gain_loss']));
    }
    String m(double v) => v < 0 ? '(${arMoney.format(-v)})' : arMoney.format(v);
    final kpis = [
      ImKpi(e ? 'FX gain' : 'กำไร FX', arMoney.format(gain), e ? '${_rows.where((r) => arNum(r['fx_gain_loss']) > 0).length} lines' : '${_rows.where((r) => arNum(r['fx_gain_loss']) > 0).length} รายการ'),
      ImKpi(e ? 'FX loss' : 'ขาดทุน FX', m(loss), '', warn: loss < 0),
      ImKpi(e ? 'Net' : 'สุทธิ', m(gain + loss), gain + loss >= 0 ? (e ? 'gain' : 'กำไร') : (e ? 'loss' : 'ขาดทุน'), warn: gain + loss < 0),
      for (final c in byCur.entries.take(3)) ImKpi(c.key, m(c.value), ''),
    ];
    return ArReportResult(
      key: const ValueKey('cmfx'),
      kpis: kpis,
      cols: [
        ArCol(_group == 'doc' ? (e ? 'Revaluation / account' : 'เอกสารปรับมูลค่า / บัญชี') : (e ? 'Account / revaluation' : 'บัญชี / เอกสารปรับมูลค่า'), 11),
        ArCol(e ? 'Cur.' : 'สกุล', 2),
        ArCol(e ? 'Foreign balance' : 'ยอด ตปท.', 4, fmt: ArFmt.money),
        ArCol(e ? 'New rate' : 'อัตราใหม่', 3, fmt: ArFmt.rate),
        ArCol(e ? 'Before' : 'ก่อนปรับ', 4.2, fmt: ArFmt.money),
        ArCol(e ? 'After' : 'หลังปรับ', 4.2, fmt: ArFmt.money),
        ArCol(e ? 'Gain / (loss)' : 'กำไร / (ขาดทุน)', 4, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานกำไรขาดทุนอัตราแลกเปลี่ยน CM',
      fileEn: 'CmFxGainLoss',
      condition: _runCond,
      summary: e ? '${_rows.length} lines · net ${m(gain + loss)}' : '${_rows.length} รายการ · สุทธิ ${m(gain + loss)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No FX revaluation in the selected range' : 'ไม่มีการปรับมูลค่าในช่วงที่เลือก',
      onCustomer: (code, nm) {
        final a = CmFilter.accountList.where((x) => x.accountCode == code).firstOrNull;
        if (a?.id != null) showCmAccountMovement(context, accountId: a!.id!, code: code, name: nm, from: _from, to: _to, isEnglish: e);
      },
    );
  }
}
