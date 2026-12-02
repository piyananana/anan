// lib/ap/screens/ap_due_report_screen.dart — รายงานกำหนดชำระ (คาดการณ์จ่ายเงิน) บนชุดรายงานกลาง (user 2026-12-02, project_ap_redesign_parts)
//   ช่วงคาดการณ์จาก ณ วันที่: วัน/สัปดาห์/เดือน × จำนวนช่วง + คอลัมน์ "เกินกำหนดแล้ว" และ "หลังจากนั้น"
//   นับตามวันครบกำหนดของเอกสาร; ป้าย "ขออนุมัติจ่ายแล้ว" = อยู่ในใบขออนุมัติจ่ายที่ยังไม่จ่าย (ร่าง/รออนุมัติ/อนุมัติ)
//   เลือกไม่รวมเอกสารที่ขออนุมัติจ่ายแล้วได้ (ดูเฉพาะที่ยังต้องวางแผนจ่าย); กดผู้ขาย = รายการเคลื่อนไหว
//   backend: GET /ap_aging_report (ยอดค้างของเอกสาร + payment_run_no + ตัวกรองมาตรฐาน)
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
import '../../utils/date_utils.dart';
import '../widgets/ap_report_kit.dart';

class ApDueReportScreen extends StatefulWidget {
  const ApDueReportScreen({super.key});

  @override
  State<ApDueReportScreen> createState() => _ApDueReportScreenState();
}

class _ApDueReportScreenState extends State<ApDueReportScreen> {
  final _f = ApFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  String _unit = 'week'; // day / week / month
  int _periods = 4;
  int _len = 1;
  bool _overdue = true;
  bool _detail = true;
  bool _inRun = true; // รวมเอกสารที่อยู่ในใบขออนุมัติจ่ายแล้ว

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

  DateTime get _d0 => DateTime(_asOf.year, _asOf.month, _asOf.day);

  /// ขอบช่วง: [start, end] ของช่วง i (0-based) นับจาก ณ วันที่
  (DateTime, DateTime) _range(int i) {
    switch (_unit) {
      case 'month':
        final s = DateTime(_d0.year, _d0.month + i * _len, i == 0 ? _d0.day : 1);
        final e = DateTime(_d0.year, _d0.month + (i + 1) * _len, 0);
        return (s, e);
      case 'week':
        final s = _d0.add(Duration(days: i * 7 * _len));
        return (s, s.add(Duration(days: 7 * _len - 1)));
      default:
        final s = _d0.add(Duration(days: i * _len));
        return (s, s.add(Duration(days: _len - 1)));
    }
  }

  List<String> _labels(bool e) {
    String dm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
    return [
      e ? 'Overdue' : 'เกินกำหนดแล้ว',
      for (var i = 0; i < _periods; i++) '${dm(_range(i).$1)}-${dm(_range(i).$2)}',
      '${e ? 'After' : 'หลัง'} ${dm(_range(_periods - 1).$2)}',
    ];
  }

  DateTime? _date(Map<String, dynamic> v) {
    return parseLocalDateNullable(v['due_date']) ?? parseLocalDateNullable(v['doc_date']);
  }

  /// 0 = เกินกำหนด, 1.._periods = ช่วง, _periods+1 = หลังจากนั้น
  int _bucket(Map<String, dynamic> v) {
    final d = _date(v);
    if (d == null) return 1;
    final x = DateTime(d.year, d.month, d.day);
    if (x.isBefore(_d0)) return 0;
    for (var i = 0; i < _periods; i++) {
      if (!x.isAfter(_range(i).$2)) return i + 1;
    }
    return _periods + 1;
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final p = {'as_of_date': arYmd.format(_asOf), ..._f.params()};
      final j = [for (final x in await apReportGet('ap_aging_report', p) as List) Map<String, dynamic>.from(x as Map)];
      final d = await apPendingDrafts(p);
      if (!mounted) return;
      setState(() {
        _data = j.where((c) => (c['invoices'] as List? ?? const []).isNotEmpty).toList();
        _drafts = d;
        _generated = true;
        _runCond = _cond(_isEnglish);
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  String _unitName(bool e) => _unit == 'month' ? (e ? 'month(s)' : 'เดือน') : (_unit == 'week' ? (e ? 'week(s)' : 'สัปดาห์') : (e ? 'day(s)' : 'วัน'));

  String _cond(bool e) => [
        '${e ? 'As of' : 'ณ วันที่'} ${arDmy.format(_asOf)}',
        _f.label(e),
        '$_periods x $_len ${_unitName(e)} · ${e ? 'by due date' : 'ตามวันครบกำหนด'}',
        if (!_inRun) e ? 'Excluding documents already in a payment run' : 'ไม่รวมเอกสารที่ขออนุมัติจ่ายแล้ว',
      ].join('  |  ');

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'unit': _unit, 'n': _periods, 'len': _len, 'od': _overdue, 'detail': _detail, 'run': _inRun};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _unit = '${p['unit'] ?? 'week'}';
      _periods = (p['n'] as num?)?.toInt() ?? 4;
      _len = (p['len'] as num?)?.toInt() ?? 1;
      _overdue = p['od'] != false;
      _detail = p['detail'] != false;
      _inRun = p['run'] != false;
    });
    _generate();
  }

  Widget _drop(int value, List<int> opts, String suffix, ValueChanged<int> on) => DropdownButtonFormField<int>(
        value: opts.contains(value) ? value : opts.first,
        isDense: true,
        decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
        items: [for (final n in opts) DropdownMenuItem(value: n, child: Text('$n $suffix', style: const TextStyle(fontSize: 12.5)))],
        onChanged: (v) => on(v ?? value),
      );

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'As of' : 'ณ วันที่', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'Forecast starts on' : 'คาดการณ์เริ่มจากวันที่'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
        ]),
        ApFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Forecast periods' : 'ช่วงคาดการณ์', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Split by' : 'แบ่งตาม'),
          ReportSeg<String>(
              options: [('day', e ? 'Days' : 'วัน'), ('week', e ? 'Weeks' : 'สัปดาห์'), ('month', e ? 'Months' : 'เดือน')],
              value: _unit,
              onChanged: (v) => setState(() {
                    _unit = v;
                    _len = v == 'day' ? 7 : 1;
                  })),
          ReportLabel(e ? 'Periods / length' : 'จำนวนช่วง / ความยาวช่วง'),
          Row(children: [
            Expanded(child: _drop(_periods, const [2, 3, 4, 5, 6, 8, 12], e ? 'periods' : 'ช่วง', (v) => setState(() => _periods = v))),
            const SizedBox(width: 6),
            Expanded(child: _drop(_len, _unit == 'day' ? const [1, 7, 10, 15, 30] : const [1, 2, 3], _unitName(e), (v) => setState(() => _len = v))),
          ]),
          ReportCheck(e ? 'Include overdue column' : 'รวมคอลัมน์เกินกำหนดแล้ว', _overdue, (v) => setState(() => _overdue = v)),
          ReportCheck(e ? 'Show each document' : 'แสดงเอกสารรายใบ', _detail, (v) => setState(() => _detail = v)),
          ReportCheck(e ? 'Include documents already in a payment run' : 'รวมเอกสารที่ขออนุมัติจ่ายแล้ว', _inRun, (v) => setState(() => _inRun = v),
              hint: e ? 'draft / submitted / approved runs' : 'ใบขออนุมัติจ่ายที่ยังไม่จ่าย'),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ap_due', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'AP Due Payment Report' : 'รายงานกำหนดชำระ'));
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
    final labels = _labels(e);
    final first = _overdue ? 0 : 1; // ซ่อนคอลัมน์เกินกำหนด
    final nb = _periods + 2;
    final tot = List<double>.filled(nb, 0);
    final rows = <ArRow>[];
    var docs = 0;
    final custs = [..._data]..sort((a, b) => '${a['vendor_code']}'.compareTo('${b['vendor_code']}'));
    for (final c in custs) {
      final inv = [for (final x in (c['invoices'] as List)) Map<String, dynamic>.from(x as Map)].where((v) => _inRun || '${v['payment_run_no'] ?? ''}'.isEmpty).toList()..sort((a, b) => (_date(a) ?? DateTime(0)).compareTo(_date(b) ?? DateTime(0)));
      final a = List<double>.filled(nb, 0);
      for (final v in inv) {
        a[_bucket(v)] += arNum(v['balance_amount_lc']);
      }
      final shownSum = a.skip(first).fold(0.0, (s, v) => s + v);
      if (shownSum.abs() < 0.005) continue;
      for (var i = 0; i < nb; i++) {
        tot[i] += a[i];
      }
      final code = '${c['vendor_code'] ?? ''}';
      final name = e && '${c['vendor_name_en'] ?? ''}'.trim().isNotEmpty ? '${c['vendor_name_en']}' : '${c['vendor_name_th'] ?? ''}';
      rows.add(ArRow(_detail ? ArRowKind.group : ArRowKind.detail, ['$code  $name', '', '', '', ...a.skip(first), shownSum],
          customerCode: code, customerName: name));
      if (_detail) {
        for (final v in inv) {
          final b = _bucket(v);
          if (b < first) continue;
          docs++;
          rows.add(ArRow(ArRowKind.detail, [
            '${v['doc_no'] ?? ''}',
            arDate(v['doc_date']),
            arDate(v['due_date']),
            '${v['payment_run_no'] ?? ''}',
            for (var i = first; i < nb; i++) i == b ? arNum(v['balance_amount_lc']) : null,
            arNum(v['balance_amount_lc']),
          ], indent: 1));
        }
      } else {
        docs += inv.length;
      }
    }
    final grand = tot.skip(first).fold(0.0, (s, v) => s + v);
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', '', ...tot.skip(first), grand]));
    // ยอดที่อยู่ในใบขออนุมัติจ่ายแล้ว (ยังไม่จ่าย)
    var inRunAmt = 0.0, inRunDocs = 0;
    for (final c in _data) {
      for (final x in (c['invoices'] as List)) {
        if ('${(x as Map)['payment_run_no'] ?? ''}'.isNotEmpty) {
          inRunAmt += arNum(x['balance_amount_lc']);
          inRunDocs++;
        }
      }
    }
    final nCust = rows.where((r) => r.customerCode != null).length;
    final kpis = <ImKpi>[
      if (_overdue) ImKpi(labels[0], arMoney.format(tot[0]), e ? 'should have been paid' : 'ควรจ่ายแล้ว', warn: tot[0] > 0.005),
      for (var i = 1; i <= _periods && i <= 3; i++) ImKpi(labels[i], arMoney.format(tot[i]), i == 1 ? (e ? 'first period' : 'ช่วงแรก') : ''),
      ImKpi(e ? 'Total' : 'รวมทั้งหมด', arMoney.format(grand), e ? '$nCust vendors · $docs documents' : '$nCust ผู้ขาย · $docs เอกสาร'),
      ImKpi(e ? 'In a payment run' : 'ขออนุมัติจ่ายแล้ว', arMoney.format(inRunAmt),
          e ? '$inRunDocs documents · not yet paid${_inRun ? '' : ' · excluded'}' : '$inRunDocs เอกสาร · ยังไม่จ่าย${_inRun ? '' : ' · ไม่รวมในตาราง'}'),
      ImKpi(e ? 'Draft documents' : 'เอกสารร่างค้าง', '${_drafts.count}', e ? 'not in these figures' : 'ไม่อยู่ในยอด',
          warn: _drafts.count > 0, onTap: _drafts.count > 0 ? () => ImKit.openMenu(context, 'ApTransactionScreen', 'ธุรกรรมเจ้าหนี้', 'AP Transaction', e) : null),
    ];
    final cols = [
      ArCol(e ? 'Vendor / document' : 'ผู้ขาย / เอกสาร', 10),
      ArCol(e ? 'Doc date' : 'วันที่เอกสาร', 3.4),
      ArCol(e ? 'Due' : 'ครบกำหนด', 3.4),
      ArCol(e ? 'Payment run' : 'ใบขออนุมัติจ่าย', 4),
      for (var i = first; i < nb; i++) ArCol(labels[i], 4.2, fmt: ArFmt.money),
      ArCol(e ? 'Total' : 'รวม', 4.6, fmt: ArFmt.money),
    ];
    return ArReportResult(
      key: const ValueKey('due'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'รายงานกำหนดชำระ',
      fileEn: 'ApDuePayment',
      condition: _runCond,
      summary: e
          ? '$nCust vendors · total ${arMoney.format(grand)}${_overdue ? ' · overdue ${arMoney.format(tot[0])}' : ''}${_drafts.count > 0 ? ' · ${_drafts.count} draft documents not included' : ''}'
          : '$nCust ผู้ขาย · รวม ${arMoney.format(grand)}${_overdue ? ' · เกินกำหนด ${arMoney.format(tot[0])}' : ''}${_drafts.count > 0 ? ' · เอกสารร่าง ${_drafts.count} ใบไม่รวมในยอด' : ''}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version * 10 + (_detail ? 1 : 0) + (_overdue ? 2 : 0) + (_inRun ? 4 : 0),
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) => showApVendorMovement(context, code: code, name: name, from: DateTime(_asOf.year, 1, 1), to: _asOf, isEnglish: e),
    );
  }
}
