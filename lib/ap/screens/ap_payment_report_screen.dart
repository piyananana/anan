// lib/ap/screens/ap_payment_report_screen.dart — รายงานการจ่ายชำระ บนชุดรายงานกลาง (user 2026-12-02, project_ap_redesign_parts ส่วนที่ 1)
//   เงื่อนไข: ช่วงวันที่จ่ายชำระ · ผู้ขาย (มาตรฐาน AP) · วิธีจ่าย (กรองใบที่มีวิธีนั้น) · บัญชีธนาคารที่จ่าย · เรียงลำดับ · แสดงใบตั้งหนี้ที่จ่าย
//   ตัวเลขสรุปตามวิธีจ่าย + ภาษีหัก ณ ที่จ่าย / ส่วนลด แยกจากยอดจ่าย
//   backend: GET /ap_payment_report (+ bank_account_ids, wht_amount_lc, discount_amount_lc, apply_refs)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../cm/services/cm_bank_account_service.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/ap_report_kit.dart';

class ApPaymentReportScreen extends StatefulWidget {
  const ApPaymentReportScreen({super.key});

  @override
  State<ApPaymentReportScreen> createState() => _ApPaymentReportScreenState();
}

/// วิธีจ่าย: (key ใน JSON, ไทย, อังกฤษ)
const _methods = <(String, String, String)>[
  ('transfer_amount', 'เงินโอน', 'Transfer'),
  ('check_amount', 'เช็ค', 'Cheque'),
  ('cash_amount', 'เงินสด', 'Cash'),
  ('card_amount', 'บัตร', 'Card'),
  ('internet_amount', 'QR / Mobile', 'QR / Mobile'),
  ('boe_amount', 'ตั๋วแลกเงิน', 'Bill of exchange'),
  ('other_amount', 'อื่นๆ', 'Other'),
];

class _ApPaymentReportScreenState extends State<ApPaymentReportScreen> {
  final _f = ApFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  final Set<String> _only = {}; // วิธีจ่ายที่กรอง (ว่าง = ทั้งหมด)
  final Set<int> _banks = {}; // บัญชีธนาคารที่จ่าย (ว่าง = ทั้งหมด)
  List<ArLookup> _bankList = [];
  String _sort = 'vendor'; // vendor / amount_desc / date
  bool _applies = false;
  bool _perVendor = true;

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
      try {
        _bankList = [
          for (final b in await CmBankAccountService().fetchRows())
            if (b.id != null) ArLookup(b.id!, b.accountCode, '${b.bankNameTh ?? ''} ${b.accountNumber ?? ''}'.trim(), '${b.bankNameEn ?? b.bankNameTh ?? ''} ${b.accountNumber ?? ''}'.trim()),
        ];
      } catch (_) {}
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final p = {'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to), ..._f.params()};
      final j = await apReportGet('ap_payment_report', {...p, if (_banks.isNotEmpty) 'bank_account_ids': _banks.join(',')}) as List;
      final d = await apPendingDrafts(p);
      if (!mounted) return;
      setState(() {
        _data = [for (final x in j) Map<String, dynamic>.from(x as Map)];
        _drafts = d;
        _generated = true;
        _runCond = [
          '${arDmy.format(_from)} - ${arDmy.format(_to)}',
          _f.label(_isEnglish),
          if (_banks.isNotEmpty) '${_isEnglish ? 'Bank account' : 'บัญชีธนาคาร'}: ${_bankList.where((b) => _banks.contains(b.id)).map((b) => b.code).join(', ')}',
        ].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() =>
      {..._f.toPreset(), 'only': _only.toList(), 'banks': _banks.toList(), 'sort': _sort, 'applies': _applies, 'per': _perVendor};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _only
        ..clear()
        ..addAll(((p['only'] as List?) ?? const []).map((x) => '$x'));
      _banks
        ..clear()
        ..addAll(((p['banks'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _sort = '${p['sort'] ?? 'vendor'}';
      _applies = p['applies'] == true;
      _perVendor = p['per'] != false;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Payment date' : 'ช่วงวันที่จ่ายชำระ',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        ApFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Payments' : 'การจ่ายชำระ', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Payment method (payments that used it)' : 'วิธีจ่าย (ใบที่มีวิธีนี้)'),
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
          if (_bankList.isNotEmpty) ...[
            ReportLabel(e ? 'Paid from bank account' : 'บัญชีธนาคารที่จ่าย'),
            Wrap(spacing: 4, runSpacing: 4, children: [
              ReportChip(e ? 'All' : 'ทั้งหมด', _banks.isEmpty, () => setState(_banks.clear)),
              for (final b in _bankList)
                Tooltip(
                  message: b.label(e),
                  child: ReportChip(b.code, _banks.contains(b.id), () => setState(() => _banks.contains(b.id) ? _banks.remove(b.id) : _banks.add(b.id))),
                ),
            ]),
          ],
          ReportLabel(e ? 'Sort by' : 'เรียงตาม'),
          ReportSeg<String>(
              options: [('vendor', e ? 'Vendor' : 'ผู้ขาย'), ('amount_desc', e ? 'Amount' : 'ยอดมากไปน้อย'), ('date', e ? 'Date' : 'วันที่')],
              value: _sort,
              onChanged: (v) => setState(() {
                    _sort = v;
                    _version++;
                  })),
          ReportCheck(e ? 'Group by vendor' : 'จัดกลุ่มตามผู้ขาย', _perVendor, (v) => setState(() {
                _perVendor = v;
                _version++;
              })),
          ReportCheck(e ? 'Show bills paid' : 'แสดงใบตั้งหนี้ที่จ่าย', _applies, (v) => setState(() {
                _applies = v;
                _version++;
              })),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ap_payment', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'AP Payment Report' : 'รายงานการจ่ายชำระ'));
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
    // ใบจ่ายชำระทั้งหมด + ผู้ขาย
    final pays = <Map<String, dynamic>>[];
    for (final c in _data) {
      final name = e && '${c['vendor_name_en'] ?? ''}'.trim().isNotEmpty ? '${c['vendor_name_en']}' : '${c['vendor_name_th'] ?? ''}';
      for (final r in (c['payments'] as List? ?? const [])) {
        final m = Map<String, dynamic>.from(r as Map);
        if (_only.isNotEmpty && !_only.any((k) => arNum(m[k]).abs() > 0.005)) continue;
        pays.add({...m, '_code': '${c['vendor_code']}', '_name': name});
      }
    }
    switch (_sort) {
      case 'amount_desc':
        pays.sort((a, b) => arNum(b['total_amount_lc']).compareTo(arNum(a['total_amount_lc'])));
      case 'date':
        pays.sort((a, b) => '${a['doc_date']}${a['doc_no']}'.compareTo('${b['doc_date']}${b['doc_no']}'));
      default:
        pays.sort((a, b) => '${a['_code']}${a['doc_date']}${a['doc_no']}'.compareTo('${b['_code']}${b['doc_date']}${b['doc_no']}'));
    }
    final tot = {for (final m in _methods) m.$1: 0.0};
    double total = 0, wht = 0, disc = 0;
    final rows = <ArRow>[];
    List<Object?> amounts(Map<String, dynamic> r) => [for (final m in _methods) arNum(r[m.$1])];
    final grouped = _perVendor && _sort == 'vendor';
    String? cur;
    final vendTotals = <String, double>{};
    for (final r in pays) {
      vendTotals[r['_code']] = (vendTotals[r['_code']] ?? 0) + arNum(r['total_amount_lc']);
    }
    for (final r in pays) {
      if (grouped && r['_code'] != cur) {
        cur = r['_code'];
        rows.add(ArRow(ArRowKind.group, ['${r['_code']}  ${r['_name']}', '', for (final _ in _methods) null, null, vendTotals[cur]], customerCode: cur, customerName: '${r['_name']}'));
      }
      for (final m in _methods) {
        tot[m.$1] = tot[m.$1]! + arNum(r[m.$1]);
      }
      total += arNum(r['total_amount_lc']);
      wht += arNum(r['wht_amount_lc']);
      disc += arNum(r['discount_amount_lc']);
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
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total (${pays.length})' : 'รวมทั้งสิ้น (${pays.length} ใบ)', '', for (final m in _methods) tot[m.$1], wht, total]));
    String pct(double v) => total.abs() < 0.005 ? '' : '${(v / total * 100).toStringAsFixed(1)}%';
    final kpis = [
      ImKpi(e ? 'Total paid' : 'จ่ายชำระรวม', arMoney.format(total), e ? '${pays.length} payments' : '${pays.length} ใบ'),
      for (final m in _methods.take(3))
        ImKpi(e ? m.$3 : m.$2, arMoney.format(tot[m.$1]!), pct(tot[m.$1]!), onTap: () => setState(() {
              _only
                ..clear()
                ..add(m.$1);
              _version++;
            })),
      ImKpi(e ? 'WHT / discount' : 'หัก ณ ที่จ่าย / ส่วนลด', '${arMoney.format(wht)} / ${arMoney.format(disc)}', e ? 'separate from the amount paid' : 'แยกจากยอดจ่าย'),
      ImKpi(e ? 'Draft documents' : 'เอกสารร่างค้าง', '${_drafts.count}', e ? 'not in these figures' : 'ไม่อยู่ในยอด',
          warn: _drafts.count > 0, onTap: _drafts.count > 0 ? () => ImKit.openMenu(context, 'ApTransactionScreen', 'ธุรกรรมเจ้าหนี้', 'AP Transaction', e) : null),
    ];
    return ArReportResult(
      key: const ValueKey('pay'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'Payment / vendor' : 'เลขที่ / ผู้ขาย', 9),
        ArCol(e ? 'Date' : 'วันที่', 3.4),
        for (final m in _methods) ArCol(e ? m.$3 : m.$2, 3.8, fmt: ArFmt.money),
        ArCol(e ? 'WHT' : 'หัก ณ ที่จ่าย', 3.6, fmt: ArFmt.money),
        ArCol(e ? 'Total' : 'รวม', 4.2, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานการจ่ายชำระ',
      fileEn: 'ApPayment',
      condition: '$_runCond${_only.isEmpty ? '' : '  |  ${e ? 'Method' : 'วิธีจ่าย'}: ${_methods.where((m) => _only.contains(m.$1)).map((m) => e ? m.$3 : m.$2).join(', ')}'}',
      summary: e
          ? '${pays.length} payments · ${arMoney.format(total)} · WHT ${arMoney.format(wht)} · discount ${arMoney.format(disc)}'
          : '${pays.length} ใบ · ${arMoney.format(total)} · หัก ณ ที่จ่าย ${arMoney.format(wht)} · ส่วนลด ${arMoney.format(disc)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) => showApVendorMovement(context, code: code, name: name, from: _from, to: _to, isEnglish: e),
    );
  }
}
