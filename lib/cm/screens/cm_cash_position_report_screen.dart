// lib/cm/screens/cm_cash_position_report_screen.dart — รายงานสถานะเงินสด/เงินฝาก บนชุดรายงานกลาง (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 1)
//   ซ้าย: ช่วงวันที่ / บัญชี (ตัวกรองมาตรฐาน CM — รวมเงินสดย่อย) / การแสดงผล (ซ่อนบัญชีที่ไม่มีรายการ, จัดกลุ่มธนาคาร/สกุลเงิน) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (คงเหลือ ยกมา รับ จ่าย บัญชีติดลบ ธุรกรรมร่าง) + ตาราง/PDF/Excel; กดบัญชี = รายการเคลื่อนไหว
//   backend: GET /cm_report/cash_position (+ ตัวกรองมาตรฐาน utils/cmReportFilter.js) — ยอดยกมา/คงเหลือจาก utils/cmBankBalance.js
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

class CmCashPositionReportScreen extends StatefulWidget {
  const CmCashPositionReportScreen({super.key});
  @override
  State<CmCashPositionReportScreen> createState() => _CmCashPositionReportScreenState();
}

class _CmCashPositionReportScreenState extends State<CmCashPositionReportScreen> {
  final _f = CmFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  bool _hideIdle = true;
  String _group = 'bank'; // none / bank / currency

  List<Map<String, dynamic>> _rows = [];
  ({int count, double amount}) _drafts = (count: 0, amount: 0.0);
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
      final p = {'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to), ..._f.params()};
      final j = await cmReportGet('cm_report/cash_position', p);
      final d = await cmPendingDrafts({'date_from': p['date_from']!, 'date_to': p['date_to']!, ..._f.params(currency: false)});
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _drafts = d;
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

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'idle': _hideIdle, 'group': _group};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _hideIdle = p['idle'] != false;
      _group = '${p['group'] ?? 'bank'}';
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
          ReportCheck(e ? 'Hide accounts with no movement and zero balance' : 'ซ่อนบัญชีที่ไม่มีรายการและยอดเป็นศูนย์', _hideIdle, (v) => setState(() {
                _hideIdle = v;
                _version++;
              })),
          ReportLabel(e ? 'Group by' : 'จัดกลุ่มตาม'),
          ReportSeg<String>(options: [('none', e ? 'None' : 'ไม่จัดกลุ่ม'), ('bank', e ? 'Bank' : 'ธนาคาร'), ('currency', e ? 'Currency' : 'สกุลเงิน')], value: _group, onChanged: (v) => setState(() {
                _group = v;
                _version++;
              })),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'cm_cash_position', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Cash Position Report' : 'รายงานสถานะเงินสด/เงินฝาก'));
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

  String _name(Map<String, dynamic> r, bool e) => e && '${r['bank_account_name_en'] ?? ''}'.trim().isNotEmpty ? '${r['bank_account_name_en']}' : '${r['bank_account_name'] ?? ''}';

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    var list = _rows;
    if (_hideIdle) {
      list = list.where((r) => [r['opening_balance'], r['period_receipts'], r['period_payments'], r['closing_balance']].any((v) => arNum(v).abs() > 0.005)).toList();
    }
    String key(Map<String, dynamic> r) => _group == 'bank'
        ? (r['cm_type'] == 'PETTY_CASH' ? cmTypeName('PETTY_CASH', e) : '${r['bank_short_name'] ?? (e ? '(no bank)' : '(ไม่ระบุธนาคาร)')}')
        : '${r['currency_code'] ?? ''}';
    final sorted = [...list]..sort((a, b) => _group == 'none' ? '${a['bank_account_code']}'.compareTo('${b['bank_account_code']}') : '${key(a)}${a['bank_account_code']}'.compareTo('${key(b)}${b['bank_account_code']}'));
    double sum(Iterable<Map<String, dynamic>> l, String k) => l.fold(0.0, (s, r) => s + arNum(r[k]));
    List<Object?> nums(Iterable<Map<String, dynamic>> l) => [sum(l, 'opening_balance'), sum(l, 'period_receipts'), sum(l, 'period_payments'), sum(l, 'fx_adj'), sum(l, 'closing_balance')];
    final rows = <ArRow>[];
    String? cur;
    for (final r in sorted) {
      if (_group != 'none' && key(r) != cur) {
        cur = key(r);
        final g = sorted.where((x) => key(x) == cur);
        rows.add(ArRow(ArRowKind.group, ['$cur (${g.length})', '', '', ...nums(g)]));
      }
      final petty = r['cm_type'] == 'PETTY_CASH';
      rows.add(ArRow(ArRowKind.detail, [
        '${r['bank_account_code']}  ${_name(r, e)}${petty ? (e ? '  (petty cash)' : '  (เงินสดย่อย)') : ''}',
        '${r['bank_short_name'] ?? ''}',
        '${r['currency_code'] ?? ''}',
        arNum(r['opening_balance']),
        arNum(r['period_receipts']),
        arNum(r['period_payments']),
        arNum(r['fx_adj']),
        arNum(r['closing_balance']),
      ], indent: _group == 'none' ? 0 : 1, customerCode: '${r['bank_account_code']}', customerName: _name(r, e), color: arNum(r['closing_balance']) < -0.005 ? ImKit.red : null));
    }
    final t = nums(sorted);
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total (${sorted.length})' : 'รวมทั้งสิ้น (${sorted.length} บัญชี)', '', '', ...t]));
    final neg = sorted.where((r) => arNum(r['closing_balance']) < -0.005).toList();
    final byCur = <String, double>{};
    for (final r in sorted) {
      byCur.update('${r['currency_code']}', (v) => v + arNum(r['closing_balance']), ifAbsent: () => arNum(r['closing_balance']));
    }
    final kpis = [
      ImKpi(e ? 'Closing balance' : 'ยอดคงเหลือรวม', arMoney.format(t[4] as double), e ? '${sorted.length} accounts' : '${sorted.length} บัญชี'),
      ImKpi(e ? 'Opening' : 'ยอดยกมา', arMoney.format(t[0] as double), arDmy.format(_from)),
      ImKpi(e ? 'In' : 'รับ', arMoney.format(t[1] as double), ''),
      ImKpi(e ? 'Out' : 'จ่าย', arMoney.format(t[2] as double), ''),
      if (byCur.length > 1) ImKpi(e ? 'By currency (base)' : 'แยกสกุลเงิน (สกุลหลัก)', '${byCur.length}', byCur.entries.map((x) => '${x.key} ${arMoney.format(x.value)}').join(' · ')),
      ImKpi(e ? 'Negative balance' : 'ยอดติดลบ', '${neg.length}', neg.take(3).map((r) => '${r['bank_account_code']}').join(', '), warn: neg.isNotEmpty),
      ImKpi(e ? 'Draft CM documents' : 'ธุรกรรมร่างค้าง', '${_drafts.count}', e ? 'not in these figures' : 'ไม่อยู่ในยอด',
          warn: _drafts.count > 0, onTap: _drafts.count > 0 ? () => ImKit.openMenu(context, 'CmTransactionScreen', 'ธุรกรรมเงินสดย่อยและเช็ค', 'CM Transaction', e) : null),
    ];
    return ArReportResult(
      key: const ValueKey('cmpos'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Account' : 'บัญชี', 11),
        ArCol(e ? 'Bank' : 'ธนาคาร', 3),
        ArCol(e ? 'Cur.' : 'สกุล', 2),
        ArCol(e ? 'Opening' : 'ยอดยกมา', 4.4, fmt: ArFmt.money),
        ArCol(e ? 'In' : 'รับ', 4.4, fmt: ArFmt.money),
        ArCol(e ? 'Out' : 'จ่าย', 4.4, fmt: ArFmt.money),
        ArCol(e ? 'FX / other' : 'ปรับ FX/อื่นๆ', 3.6, fmt: ArFmt.money),
        ArCol(e ? 'Closing' : 'คงเหลือ', 4.6, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานสถานะเงินสดเงินฝาก',
      fileEn: 'CmCashPosition',
      condition: _runCond,
      summary: e ? '${sorted.length} accounts · closing ${arMoney.format(t[4] as double)}' : '${sorted.length} บัญชี · คงเหลือ ${arMoney.format(t[4] as double)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) {
        final a = CmFilter.accountList.where((x) => x.accountCode == code).firstOrNull;
        if (a?.id != null) showCmAccountMovement(context, accountId: a!.id!, code: code, name: name, from: _from, to: _to, isEnglish: e);
      },
    );
  }
}
