// lib/ar/screens/ar_movement_report_screen.dart — รายงานการเคลื่อนไหวลูกหนี้ บนชุดรายงานกลาง (user 2026-12-01, project_ar_redesign_parts)
//   ต่อลูกค้า: ยอดยกมา → เอกสารในช่วง (เพิ่มหนี้/ลดหนี้/คงเหลือสะสม) → ยอดคงเหลือ; ย่อ/ขยายทีละลูกค้า
//   ตัวเลือก: แสดงการจับคู่เอกสาร (รับชำระ → ใบแจ้งหนี้, หักเงินมัดจำ), ซ่อนลูกค้าที่ไม่เคลื่อนไหว, ค้นหาเลขที่/อ้างอิงในผล
//   backend: GET /ar_movement_report (date_from, date_to + ตัวกรองมาตรฐาน)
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

class ArMovementReportScreen extends StatefulWidget {
  const ArMovementReportScreen({super.key});

  @override
  State<ArMovementReportScreen> createState() => _ArMovementReportScreenState();
}

class _ArMovementReportScreenState extends State<ArMovementReportScreen> {
  final _f = ArFilter();
  final _search = TextEditingController();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  bool _pairing = true;
  bool _hideIdle = true;

  List<Map<String, dynamic>> _data = [];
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
    _search.dispose();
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

  Map<String, String> get _p => {'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to), ..._f.params()};

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = [for (final x in await arReportGet('ar_movement_report', _p) as List) Map<String, dynamic>.from(x as Map)];
      final d = await arPendingDrafts(_p);
      if (!mounted) return;
      setState(() {
        _data = j;
        _drafts = d;
        _generated = true;
        _runCond = [
          '${arDmy.format(_from)} - ${arDmy.format(_to)}',
          _f.label(_isEnglish),
        ].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'pair': _pairing, 'idle': _hideIdle};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _pairing = p['pair'] != false;
      _hideIdle = p['idle'] != false;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Document date' : 'ช่วงวันที่เอกสาร',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        ArFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Display' : 'การแสดงผล', color: ImKit.gFin, children: [
          ReportCheck(e ? 'Show document matching' : 'แสดงการจับคู่เอกสาร', _pairing, (v) => setState(() {
                _pairing = v;
                _version++;
              }), hint: e ? 'receipt > invoice, deposit deducted' : 'รับชำระ > ใบแจ้งหนี้, หักเงินมัดจำ'),
          ReportCheck(e ? 'Hide customers without movement' : 'ซ่อนลูกค้าที่ไม่เคลื่อนไหว', _hideIdle, (v) => setState(() {
                _hideIdle = v;
                _version++;
              }), hint: e ? 'opening balance only' : 'มีแต่ยอดยกมา'),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ar_movement', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'AR Movement Report' : 'รายงานการเคลื่อนไหวลูกหนี้'));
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
    final q = _search.text.trim().toLowerCase();
    final rows = <ArRow>[];
    double open = 0, dr = 0, cr = 0, close = 0;
    var moved = 0, docs = 0;
    for (final c in _data) {
      final txAll = [for (final t in (c['transactions'] as List? ?? const [])) Map<String, dynamic>.from(t as Map)];
      final main = txAll.where((t) => t['is_advance_sub'] != true && t['is_applied_by_sub'] != true).toList();
      if (_hideIdle && main.isEmpty) continue;
      final tx = q.isEmpty
          ? txAll
          : txAll.where((t) => '${t['doc_no']} ${t['ref_doc_no']} ${(t['apply_refs'] as List? ?? const []).join(' ')} ${t['advance_ref'] ?? ''} ${t['applied_by_ref'] ?? ''}'.toLowerCase().contains(q)).toList();
      if (q.isNotEmpty && tx.isEmpty) continue;
      final code = '${c['customer_code'] ?? ''}';
      final name = e && '${c['customer_name_en'] ?? ''}'.trim().isNotEmpty ? '${c['customer_name_en']}' : '${c['customer_name_th'] ?? ''}';
      final o = arNum(c['opening_balance']);
      final cl = arNum(c['closing_balance']);
      final cdr = main.fold(0.0, (s, t) => s + arNum(t['debit_amount']));
      final ccr = main.fold(0.0, (s, t) => s + arNum(t['credit_amount']));
      open += o;
      close += cl;
      dr += cdr;
      cr += ccr;
      if (main.isNotEmpty) moved++;
      docs += main.length;
      rows.add(ArRow(ArRowKind.group, ['$code  $name', '', e ? 'Opening balance' : 'ยอดยกมา', '', null, null, o], customerCode: code, customerName: name));
      for (final t in tx) {
        final sub = t['is_advance_sub'] == true || t['is_applied_by_sub'] == true;
        if (sub && !_pairing) continue;
        if (sub) {
          final amt = arNum(t['advance_amount'] ?? t['applied_amount']);
          final ref = '${t['advance_ref'] ?? t['applied_by_ref'] ?? ''}';
          rows.add(ArRow(ArRowKind.detail, ['>> ${t['doc_name_thai'] ?? ''}', '', ref, arMoney.format(amt), null, null, null], indent: 2));
          continue;
        }
        final refs = (t['apply_refs'] as List? ?? const []).join(', ');
        rows.add(ArRow(ArRowKind.detail, [
          '${t['doc_no'] ?? ''}',
          arDate(t['doc_date']),
          '${t['doc_name_thai'] ?? ''}',
          [if ('${t['ref_doc_no'] ?? ''}'.isNotEmpty) '${t['ref_doc_no']}', if (_pairing && refs.isNotEmpty) '> $refs'].join('  '),
          arNum(t['debit_amount']),
          arNum(t['credit_amount']),
          arNum(t['running_balance']),
        ], indent: 1));
      }
      rows.add(ArRow(ArRowKind.sub, [e ? 'Closing balance' : 'ยอดคงเหลือ', '', '', '', cdr, ccr, cl], indent: 1));
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', e ? 'opening ${arMoney.format(open)}' : 'ยกมา ${arMoney.format(open)}', dr, cr, close]));
    final nCust = rows.where((r) => r.kind == ArRowKind.group).length;
    final kpis = [
      ImKpi(e ? 'Opening balance' : 'ยอดยกมา', arMoney.format(open), arDmy.format(_from)),
      ImKpi(e ? 'Increase' : 'เพิ่มหนี้', arMoney.format(dr), e ? 'invoices, debit notes' : 'แจ้งหนี้ เพิ่มหนี้'),
      ImKpi(e ? 'Decrease' : 'ลดหนี้ / รับชำระ', arMoney.format(cr), e ? 'receipts, credit notes, deposits' : 'รับชำระ ลดหนี้ มัดจำ'),
      ImKpi(e ? 'Closing balance' : 'คงเหลือ', arMoney.format(close), arDmy.format(_to)),
      ImKpi(e ? 'Customers with movement' : 'ลูกค้าที่เคลื่อนไหว', '$moved', e ? '$docs documents · $nCust shown' : '$docs เอกสาร · แสดง $nCust ลูกค้า'),
      ImKpi(e ? 'Draft documents' : 'เอกสารร่างค้าง', '${_drafts.count}', e ? 'not in these figures' : 'ไม่อยู่ในยอด',
          warn: _drafts.count > 0, onTap: _drafts.count > 0 ? () => ImKit.openMenu(context, 'ArTransactionScreen', 'ธุรกรรมลูกหนี้', 'AR Transaction', e) : null),
    ];
    final ok = (open + dr - cr - close).abs() < 0.01;
    return ArReportResult(
      key: const ValueKey('mov'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Customer / doc no.' : 'ลูกค้า / เลขที่', 8),
        ArCol(e ? 'Date' : 'วันที่', 3.4),
        ArCol(e ? 'Type' : 'ประเภท', 5),
        ArCol(e ? 'Reference / matched' : 'อ้างอิง / จับคู่', 8),
        ArCol(e ? 'Increase' : 'เพิ่มหนี้', 4.4, fmt: ArFmt.money),
        ArCol(e ? 'Decrease' : 'ลดหนี้', 4.4, fmt: ArFmt.money),
        ArCol(e ? 'Balance' : 'คงเหลือสะสม', 4.6, fmt: ArFmt.money, blankZero: false),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานการเคลื่อนไหวลูกหนี้',
      fileEn: 'ArMovement',
      condition: '$_runCond${q.isEmpty ? '' : '  |  ${e ? 'Search' : 'ค้นหา'}: $q'}',
      summary: e
          ? '$nCust customers · opening ${arMoney.format(open)} + ${arMoney.format(dr)} - ${arMoney.format(cr)} = ${arMoney.format(close)}${ok ? '' : ' (check)'}'
          : '$nCust ลูกค้า · ยกมา ${arMoney.format(open)} + ${arMoney.format(dr)} - ${arMoney.format(cr)} = ${arMoney.format(close)}${ok ? '' : ' (ตรวจสอบ)'}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: SizedBox(
        width: 320,
        child: TextField(
          controller: _search,
          style: const TextStyle(fontSize: 12.5),
          onChanged: (_) => setState(() => _version++),
          decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 18),
              hintText: e ? 'Search doc no. / reference in results' : 'ค้นหาเลขที่ / อ้างอิงในผล',
              border: const OutlineInputBorder(),
              contentPadding: const EdgeInsets.symmetric(vertical: 8)),
        ),
      ),
      onCustomer: (code, name) => showArCustomerMovement(context, code: code, name: name, from: _from, to: _to, isEnglish: e),
    );
  }
}
