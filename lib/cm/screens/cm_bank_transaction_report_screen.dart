// lib/cm/screens/cm_bank_transaction_report_screen.dart — รายงานธุรกรรมธนาคาร บนชุดรายงานกลาง (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 1)
//   ซ้าย: ช่วงวันที่ / บัญชี (ตัวกรองมาตรฐาน CM) / รายการ (รับ/จ่าย, สถานะเคลียร์, ที่มา AR/AP/CM — กรองในผล) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (รับ จ่าย สุทธิ รอเคลียร์) + ตารางจัดกลุ่มตามบัญชี (ยอดยกมา → รายการ → คงเหลือสะสม) / PDF / Excel
//   backend: GET /cm_report/bank_transactions (+ ตัวกรองมาตรฐาน, ส่ง source/status ต่อรายการ)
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

class CmBankTransactionReportScreen extends StatefulWidget {
  const CmBankTransactionReportScreen({super.key});
  @override
  State<CmBankTransactionReportScreen> createState() => _CmBankTransactionReportScreenState();
}

class _CmBankTransactionReportScreenState extends State<CmBankTransactionReportScreen> {
  final _f = CmFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  final Set<String> _types = {}; // RECEIPT / PAYMENT — ว่าง = ทั้งหมด
  final Set<String> _status = {}; // Cleared / Pending
  final Set<String> _sources = {}; // AR / AP / CM
  bool _hideIdle = true;

  List<Map<String, dynamic>> _accounts = [];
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
      final j = await cmReportGet('cm_report/bank_transactions', p);
      final d = await cmPendingDrafts({'date_from': p['date_from']!, 'date_to': p['date_to']!, ..._f.params(currency: false)});
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _accounts = [for (final x in (j['accounts'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _drafts = d;
        _generated = true;
        _runCond = [
          '${arDmy.format(_from)} - ${arDmy.format(_to)}',
          _f.label(e),
        ].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'types': _types.toList(), 'st': _status.toList(), 'src': _sources.toList(), 'idle': _hideIdle};
  void _applyPreset(Map<String, dynamic> p) {
    void set(Set<String> s, String k) => s
      ..clear()
      ..addAll(((p[k] as List?) ?? const []).map((x) => '$x'));
    setState(() {
      _f.applyPreset(p);
      set(_types, 'types');
      set(_status, 'st');
      set(_sources, 'src');
      _hideIdle = p['idle'] != false;
    });
    _generate();
  }

  Widget _chips(bool e, Set<String> sel, List<(String, String)> items) => Wrap(spacing: 4, runSpacing: 4, children: [
        ReportChip(e ? 'All' : 'ทั้งหมด', sel.isEmpty, () => setState(() {
              sel.clear();
              _version++;
            })),
        for (final x in items)
          ReportChip(x.$2, sel.contains(x.$1), () => setState(() {
                sel.contains(x.$1) ? sel.remove(x.$1) : sel.add(x.$1);
                if (sel.length == items.length) sel.clear();
                _version++;
              })),
      ]);

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(no: 1, isEnglish: e, label: e ? 'Item date' : 'ช่วงวันที่รายการ', from: _from, to: _to, onChanged: (a, b) => setState(() {
              _from = a;
              _to = b;
            })),
        CmFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Items' : 'รายการ', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Direction' : 'ประเภท'),
          _chips(e, _types, [('RECEIPT', e ? 'In' : 'รับ'), ('PAYMENT', e ? 'Out' : 'จ่าย')]),
          ReportLabel(e ? 'Clearing status' : 'สถานะเคลียร์'),
          _chips(e, _status, [('Cleared', e ? 'Cleared' : 'เคลียร์แล้ว'), ('Pending', e ? 'Pending' : 'รอเคลียร์')]),
          ReportLabel(e ? 'Source' : 'ที่มา'),
          _chips(e, _sources, [('AR', 'AR'), ('AP', 'AP'), ('CM', 'CM')]),
          ReportCheck(e ? 'Hide accounts without items' : 'ซ่อนบัญชีที่ไม่มีรายการ', _hideIdle, (v) => setState(() {
                _hideIdle = v;
                _version++;
              })),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'cm_bank_tx', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Bank Transaction Report' : 'รายงานธุรกรรมธนาคาร'));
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

  String _statusName(String s, bool e) => s == 'Cleared' ? (e ? 'Cleared' : 'เคลียร์แล้ว') : (s == 'Pending' ? (e ? 'Pending' : 'รอเคลียร์') : s);

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    bool keep(Map<String, dynamic> t) =>
        (_types.isEmpty || _types.contains('${t['record_type']}')) &&
        (_status.isEmpty || _status.contains('${t['status']}')) &&
        (_sources.isEmpty || _sources.contains('${t['source']}'));
    final rows = <ArRow>[];
    double tin = 0, tout = 0, pending = 0;
    var n = 0, nPending = 0, nAcc = 0;
    final filtered = _types.isNotEmpty || _status.isNotEmpty || _sources.isNotEmpty; // กรองแล้ว คงเหลือสะสมไม่ตรง จึงไม่แสดง
    for (final a in _accounts) {
      final tx = [for (final t in (a['transactions'] as List? ?? const [])) Map<String, dynamic>.from(t as Map)].where(keep).toList();
      if (_hideIdle && tx.isEmpty) continue;
      nAcc++;
      final name = e && '${a['bank_account_name_en'] ?? ''}'.trim().isNotEmpty ? '${a['bank_account_name_en']}' : '${a['bank_account_name'] ?? ''}';
      final ain = tx.fold(0.0, (s, t) => s + arNum(t['credit_amount'])), aout = tx.fold(0.0, (s, t) => s + arNum(t['debit_amount']));
      rows.add(ArRow(ArRowKind.group, [
        '${a['bank_account_code']}  $name${a['cm_type'] == 'PETTY_CASH' ? (e ? '  (petty cash)' : '  (เงินสดย่อย)') : ''}  ${a['currency_code'] ?? ''}',
        '',
        '${e ? 'Opening' : 'ยกมา'} ${arMoney.format(arNum(a['opening_balance']))}',
        ain,
        aout,
        filtered ? null : arNum(a['closing_balance']),
        '',
      ], customerCode: '${a['bank_account_code']}', customerName: name));
      for (final t in tx) {
        n++;
        tin += arNum(t['credit_amount']);
        tout += arNum(t['debit_amount']);
        if (t['status'] == 'Pending') {
          pending += arNum(t['credit_amount']) + arNum(t['debit_amount']);
          nPending++;
        }
        rows.add(ArRow(ArRowKind.detail, [
          '${arDate(t['record_date'])}  ${t['doc_no'] ?? ''}',
          '${t['source'] ?? ''}',
          [
            '${t['description'] ?? ''}',
            if ('${t['check_no'] ?? ''}'.isNotEmpty) '${e ? 'chq' : 'เช็ค'} ${t['check_no']}',
            if ('${t['reference_no'] ?? ''}'.isNotEmpty) '${t['reference_no']}',
          ].join(' · '),
          arNum(t['credit_amount']),
          arNum(t['debit_amount']),
          filtered ? null : arNum(t['running_balance']),
          _statusName('${t['status'] ?? ''}', e),
        ], indent: 1, color: t['status'] == 'Pending' ? ImKit.amber : null));
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total ($n items)' : 'รวมทั้งสิ้น ($n รายการ)', '', '', tin, tout, null, '']));
    final kpis = [
      ImKpi(e ? 'In' : 'รับ', arMoney.format(tin), e ? 'base currency' : 'สกุลเงินหลัก'),
      ImKpi(e ? 'Out' : 'จ่าย', arMoney.format(tout), ''),
      ImKpi(e ? 'Net' : 'สุทธิ', arMoney.format(tin - tout), tin >= tout ? (e ? 'more in than out' : 'เงินเข้ามากกว่าออก') : (e ? 'more out than in' : 'เงินออกมากกว่าเข้า'), warn: tin < tout),
      ImKpi(e ? 'Pending clearing' : 'รอเคลียร์', arMoney.format(pending), e ? '$nPending items' : '$nPending รายการ', warn: nPending > 0, onTap: () => setState(() {
            _status
              ..clear()
              ..add('Pending');
            _version++;
          })),
      ImKpi(e ? 'Draft CM documents' : 'ธุรกรรมร่างค้าง', '${_drafts.count}', e ? 'not in these figures' : 'ไม่อยู่ในยอด', warn: _drafts.count > 0),
    ];
    return ArReportResult(
      key: const ValueKey('cmtx'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Account / date · doc no.' : 'บัญชี / วันที่ · เลขที่', 9),
        ArCol(e ? 'Source' : 'ที่มา', 1.8),
        ArCol(e ? 'Description / cheque / ref.' : 'คำอธิบาย / เช็ค / อ้างอิง', 9),
        ArCol(e ? 'In' : 'รับ', 4.2, fmt: ArFmt.money),
        ArCol(e ? 'Out' : 'จ่าย', 4.2, fmt: ArFmt.money),
        ArCol(e ? 'Running balance' : 'คงเหลือสะสม', 4.4, fmt: ArFmt.money, blankZero: false),
        ArCol(e ? 'Status' : 'สถานะ', 3),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานธุรกรรมธนาคาร',
      fileEn: 'CmBankTransactions',
      condition: '$_runCond${_types.length == 1 ? (_types.first == 'RECEIPT' ? (e ? '  |  In only' : '  |  เฉพาะรับ') : (e ? '  |  Out only' : '  |  เฉพาะจ่าย')) : ''}${_status.isEmpty ? '' : '  |  ${_status.map((s) => _statusName(s, e)).join(', ')}'}${_sources.isEmpty ? '' : '  |  ${_sources.join(', ')}'}',
      summary: e ? '$nAcc accounts · $n items · in ${arMoney.format(tin)} · out ${arMoney.format(tout)}' : '$nAcc บัญชี · $n รายการ · รับ ${arMoney.format(tin)} · จ่าย ${arMoney.format(tout)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No items in this period' : 'ไม่มีรายการในช่วงนี้',
      onCustomer: (code, name) {
        final a = CmFilter.accountList.where((x) => x.accountCode == code).firstOrNull;
        if (a?.id != null) showCmAccountMovement(context, accountId: a!.id!, code: code, name: name, from: _from, to: _to, isEnglish: e);
      },
    );
  }
}
