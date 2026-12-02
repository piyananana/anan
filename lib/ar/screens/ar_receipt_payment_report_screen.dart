// lib/ar/screens/ar_receipt_payment_report_screen.dart — รายงานการรับชำระ บนชุดรายงานกลาง (user 2026-12-01, project_ar_redesign_parts)
//   เงื่อนไข: ช่วงวันที่รับชำระ · ลูกค้า (มาตรฐาน AR) · วิธีรับชำระ (กรองใบที่มีวิธีนั้น) · เรียงลำดับ · แสดงเอกสารที่ตัดชำระ
//   ตัวเลขสรุปตามวิธีรับชำระ + ภาษีหัก ณ ที่จ่าย / ส่วนลด แยกจากยอดรับ
//   backend: GET /ar_receipt_payment_report (+ wht_amount_lc, discount_amount_lc, apply_refs)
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

class ArReceiptPaymentReportScreen extends StatefulWidget {
  const ArReceiptPaymentReportScreen({super.key});

  @override
  State<ArReceiptPaymentReportScreen> createState() => _ArReceiptPaymentReportScreenState();
}

/// วิธีรับชำระ: (key ใน JSON, ไทย, อังกฤษ)
const _methods = <(String, String, String)>[
  ('cash_amount', 'เงินสด', 'Cash'),
  ('check_amount', 'เช็ค', 'Cheque'),
  ('transfer_amount', 'เงินโอน', 'Transfer'),
  ('card_amount', 'บัตร', 'Card'),
  ('internet_amount', 'QR / Mobile', 'QR / Mobile'),
  ('boe_amount', 'ตั๋วแลกเงิน', 'Bill of exchange'),
  ('other_amount', 'อื่นๆ', 'Other'),
];

class _ArReceiptPaymentReportScreenState extends State<ArReceiptPaymentReportScreen> {
  final _f = ArFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  final Set<String> _only = {}; // วิธีรับชำระที่กรอง (ว่าง = ทั้งหมด)
  String _sort = 'customer'; // customer / amount_desc / date
  bool _applies = true;
  bool _perCustomer = true;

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
      await ArFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final p = {'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to), ..._f.params()};
      final j = await arReportGet('ar_receipt_payment_report', p) as List;
      final d = await arPendingDrafts(p);
      if (!mounted) return;
      setState(() {
        _data = [for (final x in j) Map<String, dynamic>.from(x as Map)];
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

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'only': _only.toList(), 'sort': _sort, 'applies': _applies, 'per': _perCustomer};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _only
        ..clear()
        ..addAll(((p['only'] as List?) ?? const []).map((x) => '$x'));
      _sort = '${p['sort'] ?? 'customer'}';
      _applies = p['applies'] != false;
      _perCustomer = p['per'] != false;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Receipt date' : 'ช่วงวันที่รับชำระ',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        ArFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Receipts' : 'การรับชำระ', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Payment method (receipts that used it)' : 'วิธีรับชำระ (ใบที่มีวิธีนี้)'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            ReportChip(e ? 'All' : 'ทั้งหมด', _only.isEmpty, () => setState(() {
                  _only.clear();
                  _version++;
                })),
            for (final m in _methods)
              ReportChip(e ? m.$3 : m.$2, _only.contains(m.$1), () => setState(() {
                    _only.contains(m.$1) ? _only.remove(m.$1) : _only.add(m.$1);
                    _version++;
                  })),
          ]),
          ReportLabel(e ? 'Sort by' : 'เรียงตาม'),
          ReportSeg<String>(
              options: [('customer', e ? 'Customer' : 'ลูกค้า'), ('amount_desc', e ? 'Amount' : 'ยอดมากไปน้อย'), ('date', e ? 'Date' : 'วันที่')],
              value: _sort,
              onChanged: (v) => setState(() {
                    _sort = v;
                    _version++;
                  })),
          ReportCheck(e ? 'Group by customer' : 'จัดกลุ่มตามลูกค้า', _perCustomer, (v) => setState(() {
                _perCustomer = v;
                _version++;
              })),
          ReportCheck(e ? 'Show invoices settled' : 'แสดงเอกสารที่ตัดชำระ', _applies, (v) => setState(() {
                _applies = v;
                _version++;
              })),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ar_receipt', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Receipt Payment Report' : 'รายงานการรับชำระ'));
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
    // ใบรับชำระทั้งหมด + ลูกค้า
    final recs = <Map<String, dynamic>>[];
    for (final c in _data) {
      final name = e && '${c['customer_name_en'] ?? ''}'.trim().isNotEmpty ? '${c['customer_name_en']}' : '${c['customer_name_th'] ?? ''}';
      for (final r in (c['receipts'] as List? ?? const [])) {
        final m = Map<String, dynamic>.from(r as Map);
        if (_only.isNotEmpty && !_only.any((k) => arNum(m[k]).abs() > 0.005)) continue;
        recs.add({...m, '_code': '${c['customer_code']}', '_name': name});
      }
    }
    switch (_sort) {
      case 'amount_desc':
        recs.sort((a, b) => arNum(b['total_amount_lc']).compareTo(arNum(a['total_amount_lc'])));
      case 'date':
        recs.sort((a, b) => '${a['doc_date']}${a['doc_no']}'.compareTo('${b['doc_date']}${b['doc_no']}'));
      default:
        recs.sort((a, b) => '${a['_code']}${a['doc_date']}${a['doc_no']}'.compareTo('${b['_code']}${b['doc_date']}${b['doc_no']}'));
    }
    final tot = {for (final m in _methods) m.$1: 0.0};
    double total = 0, wht = 0, disc = 0;
    final rows = <ArRow>[];
    List<Object?> amounts(Map<String, dynamic> r) => [for (final m in _methods) arNum(r[m.$1])];
    String? cur;
    final custTotals = <String, double>{};
    for (final r in recs) {
      custTotals[r['_code']] = (custTotals[r['_code']] ?? 0) + arNum(r['total_amount_lc']);
    }
    for (final r in recs) {
      if (_perCustomer && _sort == 'customer' && r['_code'] != cur) {
        cur = r['_code'];
        rows.add(ArRow(ArRowKind.group, ['${r['_code']}  ${r['_name']}', '', for (final _ in _methods) null, null, custTotals[cur]], customerCode: cur, customerName: '${r['_name']}'));
      }
      for (final m in _methods) {
        tot[m.$1] = tot[m.$1]! + arNum(r[m.$1]);
      }
      total += arNum(r['total_amount_lc']);
      wht += arNum(r['wht_amount_lc']);
      disc += arNum(r['discount_amount_lc']);
      final grouped = _perCustomer && _sort == 'customer';
      rows.add(ArRow(ArRowKind.detail, [
        '${r['doc_no'] ?? ''}${grouped ? '' : '  ${r['_code']} ${r['_name']}'}',
        arDate(r['doc_date']),
        ...amounts(r),
        arNum(r['wht_amount_lc']),
        arNum(r['total_amount_lc']),
      ], indent: grouped ? 1 : 0, customerCode: grouped ? null : '${r['_code']}', customerName: '${r['_name']}'));
      final refs = (r['apply_refs'] as List? ?? const []);
      if (_applies && refs.isNotEmpty) {
        rows.add(ArRow(ArRowKind.detail, ['>> ${refs.join(', ')}', '', for (final _ in _methods) null, null, null], indent: grouped ? 2 : 1, color: ImKit.ink2));
      }
    }
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total (${recs.length})' : 'รวมทั้งสิ้น (${recs.length} ใบ)', '', for (final m in _methods) tot[m.$1], wht, total]));
    String pct(double v) => total.abs() < 0.005 ? '' : '${(v / total * 100).toStringAsFixed(1)}%';
    final kpis = [
      ImKpi(e ? 'Total received' : 'รับชำระรวม', arMoney.format(total), e ? '${recs.length} receipts' : '${recs.length} ใบ'),
      for (final m in _methods.take(3)) ImKpi(e ? m.$3 : m.$2, arMoney.format(tot[m.$1]!), pct(tot[m.$1]!), onTap: () => setState(() {
            _only
              ..clear()
              ..add(m.$1);
            _version++;
          })),
      ImKpi(e ? 'WHT / discount' : 'หัก ณ ที่จ่าย / ส่วนลด', '${arMoney.format(wht)} / ${arMoney.format(disc)}', e ? 'separate from the amount received' : 'แยกจากยอดรับ'),
      ImKpi(e ? 'Draft documents' : 'เอกสารร่างค้าง', '${_drafts.count}', e ? 'not in these figures' : 'ไม่อยู่ในยอด',
          warn: _drafts.count > 0, onTap: _drafts.count > 0 ? () => ImKit.openMenu(context, 'ArTransactionScreen', 'ธุรกรรมลูกหนี้', 'AR Transaction', e) : null),
    ];
    return ArReportResult(
      key: const ValueKey('rcpt'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Receipt / customer' : 'เลขที่ / ลูกค้า', 9),
        ArCol(e ? 'Date' : 'วันที่', 3.4),
        for (final m in _methods) ArCol(e ? m.$3 : m.$2, 3.8, fmt: ArFmt.money),
        ArCol(e ? 'WHT' : 'หัก ณ ที่จ่าย', 3.6, fmt: ArFmt.money),
        ArCol(e ? 'Total' : 'รวม', 4.2, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานการรับชำระ',
      fileEn: 'ArReceipt',
      condition: '$_runCond${_only.isEmpty ? '' : '  |  ${e ? 'Method' : 'วิธีรับชำระ'}: ${_methods.where((m) => _only.contains(m.$1)).map((m) => e ? m.$3 : m.$2).join(', ')}'}',
      summary: e
          ? '${recs.length} receipts · ${arMoney.format(total)} · WHT ${arMoney.format(wht)} · discount ${arMoney.format(disc)}'
          : '${recs.length} ใบ · ${arMoney.format(total)} · หัก ณ ที่จ่าย ${arMoney.format(wht)} · ส่วนลด ${arMoney.format(disc)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) => showArCustomerMovement(context, code: code, name: name, from: _from, to: _to, isEnglish: e),
    );
  }
}
