// lib/ar/screens/ar_billing_status_report_screen.dart — รายงานสถานะวางบิล บนชุดรายงานกลาง (user 2026-12-01, project_ar_redesign_parts)
//   ใบวางบิลในช่วง + สถานะ (รอชำระ/ชำระแล้ว/ยกเลิก) + จำนวนวันที่ค้างหลังวางบิล (กรอง "ค้างเกิน N วัน" ได้)
//   แสดงเอกสารในใบวางบิลได้; กดลูกค้า = รายการเคลื่อนไหว
//   backend: GET /ar_billing_status_report (status_filter=all + ตัวกรองมาตรฐาน; กรองสถานะ/วันค้างที่หน้าจอ)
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
import '../widgets/ar_report_kit.dart';

class ArBillingStatusReportScreen extends StatefulWidget {
  const ArBillingStatusReportScreen({super.key});

  @override
  State<ArBillingStatusReportScreen> createState() => _ArBillingStatusReportScreenState();
}

class _ArBillingStatusReportScreenState extends State<ArBillingStatusReportScreen> {
  final _f = ArFilter();
  final _overDays = TextEditingController();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  final Set<String> _status = {'pending', 'paid'};
  bool _showInv = false;
  String _sort = 'date'; // date / customer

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
    _overDays.dispose();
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
      final j = await arReportGet('ar_billing_status_report', {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        'status_filter': 'all',
        'sort_by': 'customer',
        ..._f.params(),
      }) as List;
      if (!mounted) return;
      setState(() {
        _data = [for (final x in j) Map<String, dynamic>.from(x as Map)];
        _generated = true;
        _runCond = ['${_isEnglish ? 'Billing date' : 'วันวางบิล'} ${arDmy.format(_from)} - ${arDmy.format(_to)}', _f.label(_isEnglish)].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  String _st(Map<String, dynamic> b) => b['status'] == 'Void' ? 'void' : (arNum(b['balance_amount_lc']) > 0.005 ? 'pending' : 'paid');
  String _stName(String s) => switch (s) {
        'void' => _isEnglish ? 'Cancelled' : 'ยกเลิก',
        'paid' => _isEnglish ? 'Paid' : 'ชำระแล้ว',
        _ => _isEnglish ? 'Awaiting payment' : 'รอชำระ',
      };

  /// วันค้างหลังวางบิล (รอชำระ = ถึงวันนี้, ชำระแล้ว = ถึงวันรับชำระล่าสุด)
  int? _days(Map<String, dynamic> b) {
    final d = parseLocalDateNullable(b['bc_doc_date']);
    if (d == null || _st(b) == 'void') return null;
    final end = _st(b) == 'paid' ? (parseLocalDateNullable(b['last_paid_date']) ?? DateTime.now()) : DateTime.now();
    return DateTime(end.year, end.month, end.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'status': _status.toList(), 'inv': _showInv, 'sort': _sort, 'over': _overDays.text};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _status
        ..clear()
        ..addAll(((p['status'] as List?) ?? const ['pending', 'paid']).map((x) => '$x'));
      _showInv = p['inv'] == true;
      _sort = '${p['sort'] ?? 'date'}';
      _overDays.text = '${p['over'] ?? ''}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Billing note date' : 'ช่วงวันที่วางบิล',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        ArFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Status' : 'สถานะ', color: ImKit.gFin, children: [
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final s in const ['pending', 'paid', 'void'])
              ReportChip(_stName(s), _status.contains(s), () => setState(() {
                    _status.contains(s) ? _status.remove(s) : _status.add(s);
                    if (_status.isEmpty) _status.add('pending');
                    _version++;
                  })),
          ]),
          ReportLabel(e ? 'Outstanding more than (days after billing)' : 'ค้างเกิน (วันหลังวางบิล)'),
          TextField(
            controller: _overDays,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 12.5),
            onChanged: (_) => setState(() => _version++),
            decoration: InputDecoration(isDense: true, hintText: e ? 'e.g. 30' : 'เช่น 30', border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
          ),
          ReportLabel(e ? 'Sort by' : 'เรียงตาม'),
          ReportSeg<String>(options: [('date', e ? 'Date' : 'วันที่'), ('customer', e ? 'Customer' : 'ลูกค้า')], value: _sort, onChanged: (v) => setState(() {
                _sort = v;
                _version++;
              })),
          ReportCheck(e ? 'Show documents in each note' : 'แสดงเอกสารในใบวางบิล', _showInv, (v) => setState(() {
                _showInv = v;
                _version++;
              })),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ar_bstat', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Status of Billing Collection Report' : 'รายงานสถานะวางบิล'));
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
    final over = int.tryParse(_overDays.text.trim());
    final list = _data.where((b) => _status.contains(_st(b))).where((b) => over == null || (_st(b) == 'pending' && (_days(b) ?? 0) > over)).toList();
    if (_sort == 'date') {
      list.sort((a, b) => '${a['bc_doc_date']}${a['bc_doc_no']}'.compareTo('${b['bc_doc_date']}${b['bc_doc_no']}'));
    } else {
      list.sort((a, b) => '${a['customer_code']}${a['bc_doc_date']}'.compareTo('${b['customer_code']}${b['bc_doc_date']}'));
    }
    final rows = <ArRow>[];
    double amt = 0, paid = 0, bal = 0;
    for (final b in list) {
      final name = e && '${b['customer_name_en'] ?? ''}'.trim().isNotEmpty ? '${b['customer_name_en']}' : '${b['customer_name_th'] ?? ''}';
      final st = _st(b);
      final t = arNum(b['total_amount_lc']), r = arNum(b['balance_amount_lc']);
      if (st != 'void') {
        amt += t;
        paid += t - r;
        bal += r;
      }
      final inv = (b['invoices'] as List? ?? const []);
      final d = _days(b);
      rows.add(ArRow(_showInv && inv.isNotEmpty ? ArRowKind.group : ArRowKind.detail, [
        '${b['doc_code'] ?? ''} ${b['bc_doc_no']}',
        arDate(b['bc_doc_date']),
        '${b['customer_code']}  $name',
        e ? '${inv.length} docs' : '${inv.length} ใบ',
        st == 'void' ? null : t,
        st == 'void' ? null : t - r,
        st == 'void' ? null : r,
        d == null ? '' : '$d',
        _stName(st),
      ], customerCode: '${b['customer_code']}', customerName: name, color: st == 'void' ? ImKit.ink3 : (over != null || (st == 'pending' && (d ?? 0) > 30) ? ImKit.red : null)));
      if (_showInv) {
        for (final i in inv) {
          final m = Map<String, dynamic>.from(i as Map);
          rows.add(ArRow(ArRowKind.detail, ['${m['doc_no']}', arDate(m['doc_date']), '${m['doc_name_thai'] ?? ''}', '${m['ref_doc_no'] ?? ''}', arNum(m['applied_amount']), null, arNum(m['inv_balance']), '', ''], indent: 1));
        }
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total (${list.length})' : 'รวมทั้งสิ้น (${list.length} ใบ)', '', '', '', amt, paid, bal, '', '']));
    final pend = _data.where((b) => _st(b) == 'pending').toList();
    final late = pend.where((b) => (_days(b) ?? 0) > 30).toList();
    final kpis = [
      ImKpi(e ? 'Billing notes' : 'ใบวางบิล', '${_data.length}', e ? 'in the period' : 'ในช่วงที่เลือก'),
      ImKpi(e ? 'Awaiting payment' : 'รอชำระ', arMoney.format(pend.fold(0.0, (s, b) => s + arNum(b['balance_amount_lc']))), e ? '${pend.length} notes' : '${pend.length} ใบ'),
      ImKpi(e ? 'Paid' : 'ชำระแล้ว', '${_data.where((b) => _st(b) == 'paid').length}', e ? 'notes fully paid' : 'ใบที่ชำระครบ'),
      ImKpi(e ? 'Cancelled' : 'ยกเลิก', '${_data.where((b) => _st(b) == 'void').length}', e ? 'not in totals' : 'ไม่รวมในยอด'),
      ImKpi(e ? 'Over 30 days after billing' : 'ค้างเกิน 30 วันหลังวางบิล', '${late.length}', arMoney.format(late.fold(0.0, (s, b) => s + arNum(b['balance_amount_lc']))),
          warn: late.isNotEmpty, onTap: () => setState(() {
                _overDays.text = '30';
                _version++;
              })),
    ];
    return ArReportResult(
      key: const ValueKey('bstat'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Billing note / document' : 'ใบวางบิล / เอกสาร', 6.5),
        ArCol(e ? 'Date' : 'วันที่', 3.4),
        ArCol(e ? 'Customer' : 'ลูกค้า', 8),
        ArCol(e ? 'Documents / ref.' : 'เอกสาร / อ้างอิง', 4),
        ArCol(e ? 'Amount' : 'ยอด', 4.2, fmt: ArFmt.money),
        ArCol(e ? 'Paid' : 'ชำระแล้ว', 4.2, fmt: ArFmt.money),
        ArCol(e ? 'Outstanding' : 'คงค้าง', 4.2, fmt: ArFmt.money),
        ArCol(e ? 'Days' : 'ค้าง (วัน)', 2.6),
        ArCol(e ? 'Status' : 'สถานะ', 3.6),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานสถานะวางบิล',
      fileEn: 'ArBillingStatus',
      condition: '$_runCond  |  ${_status.map(_stName).join(', ')}${over == null ? '' : '  |  ${e ? 'over' : 'ค้างเกิน'} $over ${e ? 'days' : 'วัน'}'}',
      summary: e
          ? '${list.length} billing notes · outstanding ${arMoney.format(bal)} · days counted to today (or to the last receipt)'
          : '${list.length} ใบ · คงค้าง ${arMoney.format(bal)} · วันค้างนับถึงวันนี้ (ชำระแล้วนับถึงวันรับชำระล่าสุด)',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) => showArCustomerMovement(context, code: code, name: name, from: _from, to: DateTime.now(), isEnglish: e),
    );
  }
}
