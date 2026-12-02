// lib/ar/screens/ar_due_report_screen.dart — รายงานกำหนดชำระ (คาดการณ์รับเงิน) บนชุดรายงานกลาง (user 2026-12-01, project_ar_redesign_parts)
//   ช่วงคาดการณ์จาก ณ วันที่: วัน/สัปดาห์/เดือน × จำนวนช่วง + คอลัมน์ "เกินกำหนดแล้ว" และ "หลังจากนั้น"
//   นับตามวันครบกำหนดของเอกสาร หรือวันที่คาดว่าจะได้รับเงิน (expected_payment_date ตามเงื่อนไขรับชำระของลูกค้า)
//   แสดงเงื่อนไขวางบิล/รับชำระของลูกค้าได้ (โหลดรายละเอียดลูกค้าเฉพาะเมื่อเลือก); กดลูกค้า = รายการเคลื่อนไหว
//   backend: GET /ar_aging_report (ยอดค้างของเอกสาร + ตัวกรองมาตรฐาน)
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
import '../models/ar_customer.dart';
import '../services/ar_customer_service.dart';
import '../widgets/ar_report_kit.dart';

class ArDueReportScreen extends StatefulWidget {
  const ArDueReportScreen({super.key});

  @override
  State<ArDueReportScreen> createState() => _ArDueReportScreenState();
}

class _ArDueReportScreenState extends State<ArDueReportScreen> {
  final _f = ArFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime.now();
  String _unit = 'week'; // day / week / month
  int _periods = 4;
  int _len = 1;
  String _basis = 'due'; // due / expected
  bool _overdue = true;
  bool _detail = true;
  bool _conds = false;

  List<Map<String, dynamic>> _data = [];
  Map<int, ArCustomer> _custDetail = {};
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
      await ArFilter.loadLookups();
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
    final x = _basis == 'expected' ? (parseLocalDateNullable(v['expected_payment_date']) ?? parseLocalDateNullable(v['due_date'])) : parseLocalDateNullable(v['due_date']);
    return x ?? parseLocalDateNullable(v['doc_date']);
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
      final j = [for (final x in await arReportGet('ar_aging_report', p) as List) Map<String, dynamic>.from(x as Map)];
      final d = await arPendingDrafts(p);
      final det = <int, ArCustomer>{};
      if (_conds) {
        // เงื่อนไขวางบิล/รับชำระอยู่ที่รายละเอียดลูกค้า — โหลดเฉพาะเมื่อเลือกแสดง
        final ids = j.map((c) => (c['customer_id'] as num?)?.toInt()).whereType<int>().toList();
        for (var i = 0; i < ids.length; i += 8) {
          final res = await Future.wait(ids.skip(i).take(8).map((id) async {
            try {
              return await ArCustomerService().fetchRow(id);
            } catch (_) {
              return null;
            }
          }));
          for (final c in res) {
            if (c?.id != null) det[c!.id!] = c;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _data = j.where((c) => (c['invoices'] as List? ?? const []).isNotEmpty).toList();
        _custDetail = det;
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
        '$_periods x $_len ${_unitName(e)} · ${_basis == 'expected' ? (e ? 'by expected payment date' : 'ตามวันที่คาดว่าจะได้รับเงิน') : (e ? 'by due date' : 'ตามวันครบกำหนด')}',
      ].join('  |  ');

  String _condText(ArCustomer c, bool e) {
    final parts = <String>[];
    for (final b in c.billingConditions) {
      final d = [
        if (b.billingDayOfMonth.isNotEmpty) b.billingDayOfMonth.map((x) => x == 31 ? (e ? 'EOM' : 'สิ้นเดือน') : '$x').join(','),
        if (b.dueFromBillingDate) e ? 'due from billing' : 'ครบกำหนดนับจากวางบิล',
      ].join(' ');
      if (d.isNotEmpty) parts.add('${e ? 'Billing' : 'วางบิล'} $d');
    }
    for (final p in c.paymentConditions) {
      final d = [
        if (p.paymentDayOfMonth.isNotEmpty) p.paymentDayOfMonth.map((x) => x == 31 ? (e ? 'EOM' : 'สิ้นเดือน') : '$x').join(','),
        if (p.additionalDays != 0) '+${p.additionalDays} ${e ? 'days' : 'วัน'}',
      ].join(' ');
      if (d.isNotEmpty) parts.add('${e ? 'Payment' : 'รับชำระ'} $d');
    }
    return parts.join(' · ');
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'unit': _unit, 'n': _periods, 'len': _len, 'basis': _basis, 'od': _overdue, 'detail': _detail, 'conds': _conds};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _unit = '${p['unit'] ?? 'week'}';
      _periods = (p['n'] as num?)?.toInt() ?? 4;
      _len = (p['len'] as num?)?.toInt() ?? 1;
      _basis = '${p['basis'] ?? 'due'}';
      _overdue = p['od'] != false;
      _detail = p['detail'] != false;
      _conds = p['conds'] == true;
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
        ArFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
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
          ReportLabel(e ? 'Date used' : 'ใช้วันที่'),
          ReportSeg<String>(options: [('due', e ? 'Due date' : 'วันครบกำหนด'), ('expected', e ? 'Expected payment' : 'วันคาดว่ารับเงิน')], value: _basis, onChanged: (v) => setState(() => _basis = v)),
          ReportCheck(e ? 'Include overdue column' : 'รวมคอลัมน์เกินกำหนดแล้ว', _overdue, (v) => setState(() => _overdue = v)),
          ReportCheck(e ? 'Show each document' : 'แสดงเอกสารรายใบ', _detail, (v) => setState(() => _detail = v)),
          ReportCheck(e ? 'Show billing/payment terms' : 'แสดงเงื่อนไขวางบิล/รับชำระ', _conds, (v) => setState(() => _conds = v), hint: e ? 'loads customer details' : 'โหลดรายละเอียดลูกค้าเพิ่ม'),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ar_due', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'AR Due Payment Report' : 'รายงานกำหนดชำระ'));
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
    final custs = [..._data]..sort((a, b) => '${a['customer_code']}'.compareTo('${b['customer_code']}'));
    for (final c in custs) {
      final inv = [for (final x in (c['invoices'] as List)) Map<String, dynamic>.from(x as Map)]..sort((a, b) => (_date(a) ?? DateTime(0)).compareTo(_date(b) ?? DateTime(0)));
      final a = List<double>.filled(nb, 0);
      for (final v in inv) {
        a[_bucket(v)] += arNum(v['balance_amount_lc']);
      }
      final shownSum = a.skip(first).fold(0.0, (s, v) => s + v);
      if (shownSum.abs() < 0.005) continue;
      for (var i = 0; i < nb; i++) {
        tot[i] += a[i];
      }
      final code = '${c['customer_code'] ?? ''}';
      final name = e && '${c['customer_name_en'] ?? ''}'.trim().isNotEmpty ? '${c['customer_name_en']}' : '${c['customer_name_th'] ?? ''}';
      final det = _custDetail[(c['customer_id'] as num?)?.toInt()];
      final cond = det == null ? '' : _condText(det, e);
      rows.add(ArRow(_detail ? ArRowKind.group : ArRowKind.detail, ['$code  $name${cond.isEmpty ? '' : '  ($cond)'}', '', '', ...a.skip(first), shownSum],
          customerCode: code, customerName: name));
      if (_detail) {
        for (final v in inv) {
          final b = _bucket(v);
          if (b < first) continue;
          docs++;
          rows.add(ArRow(ArRowKind.detail, [
            '${v['doc_no'] ?? ''}',
            arDate(v['doc_date']),
            arDate(_basis == 'expected' ? (v['expected_payment_date'] ?? v['due_date']) : v['due_date']),
            for (var i = first; i < nb; i++) i == b ? arNum(v['balance_amount_lc']) : null,
            arNum(v['balance_amount_lc']),
          ], indent: 1));
        }
      } else {
        docs += inv.length;
      }
    }
    final grand = tot.skip(first).fold(0.0, (s, v) => s + v);
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', ...tot.skip(first), grand]));
    final nCust = rows.where((r) => r.customerCode != null).length;
    final kpis = <ImKpi>[
      if (_overdue) ImKpi(labels[0], arMoney.format(tot[0]), e ? 'should have been received' : 'ควรได้รับแล้ว', warn: tot[0] > 0.005),
      for (var i = 1; i <= _periods && i <= 3; i++) ImKpi(labels[i], arMoney.format(tot[i]), i == 1 ? (e ? 'first period' : 'ช่วงแรก') : ''),
      ImKpi(e ? 'Total' : 'รวมทั้งหมด', arMoney.format(grand), e ? '$nCust customers · $docs documents' : '$nCust ลูกค้า · $docs เอกสาร'),
      ImKpi(e ? 'Draft documents' : 'เอกสารร่างค้าง', '${_drafts.count}', e ? 'not in these figures' : 'ไม่อยู่ในยอด',
          warn: _drafts.count > 0, onTap: _drafts.count > 0 ? () => ImKit.openMenu(context, 'ArTransactionScreen', 'ธุรกรรมลูกหนี้', 'AR Transaction', e) : null),
    ];
    final cols = [
      ArCol(e ? 'Customer / document' : 'ลูกค้า / เอกสาร', 10),
      ArCol(e ? 'Doc date' : 'วันแจ้งหนี้', 3.4),
      ArCol(_basis == 'expected' ? (e ? 'Expected' : 'คาดว่ารับ') : (e ? 'Due' : 'ครบกำหนด'), 3.4),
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
      fileEn: 'ArDuePayment',
      condition: _runCond,
      summary: e
          ? '$nCust customers · total ${arMoney.format(grand)}${_overdue ? ' · overdue ${arMoney.format(tot[0])}' : ''}${_drafts.count > 0 ? ' · ${_drafts.count} draft documents not included' : ''}'
          : '$nCust ลูกค้า · รวม ${arMoney.format(grand)}${_overdue ? ' · เกินกำหนด ${arMoney.format(tot[0])}' : ''}${_drafts.count > 0 ? ' · เอกสารร่าง ${_drafts.count} ใบไม่รวมในยอด' : ''}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version * 10 + (_detail ? 1 : 0) + (_overdue ? 2 : 0),
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) => showArCustomerMovement(context, code: code, name: name, from: DateTime(_asOf.year, 1, 1), to: _asOf, isEnglish: e),
    );
  }
}
