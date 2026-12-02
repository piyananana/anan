// lib/ar/screens/ar_billing_plan_report_screen.dart — รายงานกำหนดวางบิล บนชุดรายงานกลาง (user 2026-12-01, project_ar_redesign_parts)
//   เอกสารค้างชำระที่ถึงวันวางบิลในช่วง จัดกลุ่มตามผู้วางบิล/วันที่/ลูกค้า — ใช้มอบงานผู้วางบิล
//   ตัวเลือกรวมเอกสารที่สร้างใบวางบิลแล้ว (มีป้าย), เตือนลูกค้าไม่มีเบอร์โทร; กดลูกค้า = รายการเคลื่อนไหว
//   backend: GET /ar_billing_plan_report (billing_collector_id, include_billed + ตัวกรองมาตรฐาน)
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
import '../services/ar_collector_service.dart';
import '../widgets/ar_report_kit.dart';

class ArBillingPlanReportScreen extends StatefulWidget {
  const ArBillingPlanReportScreen({super.key});

  @override
  State<ArBillingPlanReportScreen> createState() => _ArBillingPlanReportScreenState();
}

class _ArBillingPlanReportScreenState extends State<ArBillingPlanReportScreen> {
  final _f = ArFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime.now();
  late DateTime _to = DateTime.now().add(const Duration(days: 14));
  List<ArLookup> _collectors = [];
  int? _collector;
  String _group = 'collector'; // collector / date / customer
  bool _includeBilled = false;

  List<Map<String, dynamic>> _docs = [];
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
      final cs = await ArCollectorService().fetchRows();
      _collectors = [for (final c in cs) if (c.id != null && c.isActive) ArLookup(c.id!, c.collectorCode, c.collectorNameThai, c.collectorNameEng ?? '')];
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await arReportGet('ar_billing_plan_report', {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        ..._f.params(),
        if (_collector != null) 'billing_collector_id': '$_collector',
        if (_includeBilled) 'include_billed': 'true',
      }) as List;
      final docs = <Map<String, dynamic>>[];
      for (final c in j) {
        final cm = Map<String, dynamic>.from(c as Map);
        for (final i in (cm['invoices'] as List? ?? const [])) {
          docs.add({...Map<String, dynamic>.from(i as Map), '_coll': '${cm['collector_code'] ?? ''}', '_collName': '${cm['collector_name_thai'] ?? ''}'});
        }
      }
      if (!mounted) return;
      setState(() {
        _docs = docs;
        _generated = true;
        _runCond = [
          '${_isEnglish ? 'Billing date' : 'วันวางบิล'} ${arDmy.format(_from)} - ${arDmy.format(_to)}',
          _f.label(_isEnglish),
          if (_collector != null) '${_isEnglish ? 'Collector' : 'ผู้วางบิล'}: ${_collectors.where((c) => c.id == _collector).map((c) => c.code).join()}',
        ].join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {..._f.toPreset(), 'coll': _collector, 'group': _group, 'billed': _includeBilled};

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _f.applyPreset(p);
      _collector = (p['coll'] as num?)?.toInt();
      _group = '${p['group'] ?? 'collector'}';
      _includeBilled = p['billed'] == true;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Billing date' : 'ช่วงวันที่วางบิล',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        ArFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Billing collector' : 'ผู้วางบิล', color: ImKit.gFin, children: [
          ReportLabel(e ? 'Collector' : 'ผู้วางบิล'),
          DropdownButtonFormField<int?>(
            value: _collectors.any((c) => c.id == _collector) ? _collector : null,
            isExpanded: true,
            isDense: true,
            decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
            items: [
              DropdownMenuItem<int?>(value: null, child: Text(e ? 'All' : 'ทุกคน', style: const TextStyle(fontSize: 12.5))),
              for (final c in _collectors) DropdownMenuItem<int?>(value: c.id, child: Text(c.label(e), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
            ],
            onChanged: (v) => setState(() => _collector = v),
          ),
          ReportLabel(e ? 'Group by' : 'จัดกลุ่ม'),
          ReportSeg<String>(
              options: [('collector', e ? 'Collector' : 'ผู้วางบิล'), ('date', e ? 'Date' : 'วันที่'), ('customer', e ? 'Customer' : 'ลูกค้า')],
              value: _group,
              onChanged: (v) => setState(() {
                    _group = v;
                    _version++;
                  })),
          ReportCheck(e ? 'Include documents already on a billing note' : 'รวมเอกสารที่สร้างใบวางบิลแล้ว', _includeBilled, (v) => setState(() => _includeBilled = v)),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'ar_bplan', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'AR Due Billing Report' : 'รายงานกำหนดวางบิล'));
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
    String collLabel(Map<String, dynamic> d) => '${d['_coll']}'.isEmpty ? (e ? '(no collector)' : '(ไม่ระบุผู้วางบิล)') : '${d['_coll']}  ${d['_collName']}';
    String key(Map<String, dynamic> d) => switch (_group) {
          'date' => '${d['billing_date']}',
          'customer' => '${d['customer_code']}',
          _ => '${d['_coll'].toString().isEmpty ? '~' : d['_coll']}',
        };
    String label(Map<String, dynamic> d) => switch (_group) {
          'date' => arDate(d['billing_date']),
          'customer' => '${d['customer_code']}  ${d['customer_name_th']}',
          _ => collLabel(d),
        };
    final docs = [..._docs]..sort((a, b) {
        final k = key(a).compareTo(key(b));
        return k != 0 ? k : '${a['billing_date']}${a['customer_code']}${a['doc_no']}'.compareTo('${b['billing_date']}${b['customer_code']}${b['doc_no']}');
      });
    final rows = <ArRow>[];
    String? cur;
    double gs = 0, total = 0;
    var gn = 0;
    final custs = <String>{}, noPhone = <String>{};
    var billed = 0;
    void close() {
      if (cur != null) rows.add(ArRow(ArRowKind.sub, [e ? 'Subtotal ($gn)' : 'รวม ($gn ใบ)', '', '', '', '', '', '', gs], indent: 1));
    }

    for (final d in docs) {
      final k = key(d);
      if (k != cur) {
        close();
        cur = k;
        gs = 0;
        gn = 0;
        rows.add(ArRow(ArRowKind.group, [label(d), '', '', '', '', '', '', null],
            customerCode: _group == 'customer' ? '${d['customer_code']}' : null, customerName: '${d['customer_name_th']}'));
      }
      final bal = arNum(d['balance_amount_lc']);
      gs += bal;
      total += bal;
      gn++;
      custs.add('${d['customer_code']}');
      final phone = '${d['customer_phone'] ?? ''}';
      if (phone.isEmpty) noPhone.add('${d['customer_code']}');
      if (d['has_bc'] == true) billed++;
      final fc = d['is_base_currency'] == false ? '  ${d['currency_code']} ${arMoney.format(arNum(d['balance_amount_fc']))}' : '';
      rows.add(ArRow(ArRowKind.detail, [
        _group == 'customer' ? '${d['doc_code'] ?? ''} ${d['doc_no']}' : '${d['customer_code']}  ${d['customer_name_th']}',
        _group == 'customer' ? arDate(d['billing_date']) : '${d['doc_code'] ?? ''} ${d['doc_no']}',
        arDate(d['doc_date']),
        arDate(d['due_date']),
        phone.isEmpty ? (e ? '(no phone)' : '(ไม่มีเบอร์)') : phone,
        '${d['ref_no'] ?? ''}$fc',
        d['has_bc'] == true ? (e ? 'billed' : 'สร้างใบวางบิลแล้ว') : '',
        bal,
      ], indent: 1, customerCode: _group == 'customer' ? null : '${d['customer_code']}', customerName: '${d['customer_name_th']}', color: phone.isEmpty ? ImKit.amber : null));
    }
    close();
    rows.add(ArRow(ArRowKind.total, [e ? 'Grand total (${docs.length})' : 'รวมทั้งสิ้น (${docs.length} ใบ)', '', '', '', '', '', '', total]));
    final colls = docs.map((d) => d['_coll']).toSet().length;
    final kpis = [
      ImKpi(e ? 'To bill' : 'ต้องวางบิล', arMoney.format(total), e ? '${docs.length} documents' : '${docs.length} เอกสาร'),
      ImKpi(e ? 'Customers' : 'ลูกค้า', '${custs.length}', e ? 'to visit' : 'รายที่ต้องไปวางบิล'),
      ImKpi(e ? 'Collectors' : 'ผู้วางบิล', '$colls', ''),
      if (_includeBilled) ImKpi(e ? 'Already billed' : 'สร้างใบวางบิลแล้ว', '$billed', e ? 'of ${docs.length} documents' : 'จาก ${docs.length} เอกสาร'),
      ImKpi(e ? 'Customers without phone' : 'ลูกค้าไม่มีเบอร์โทร', '${noPhone.length}', e ? 'add a default contact' : 'ควรเพิ่มผู้ติดต่อหลัก', warn: noPhone.isNotEmpty),
    ];
    return ArReportResult(
      key: const ValueKey('bplan'),
      kpis: kpis,
      cols: [
        ArCol(_group == 'customer' ? (e ? 'Customer / document' : 'ลูกค้า / เอกสาร') : (e ? 'Group / customer' : 'กลุ่ม / ลูกค้า'), 9),
        ArCol(_group == 'customer' ? (e ? 'Billing date' : 'วันวางบิล') : (e ? 'Document' : 'เอกสาร'), 5),
        ArCol(e ? 'Doc date' : 'วันแจ้งหนี้', 3.4),
        ArCol(e ? 'Due' : 'ครบกำหนด', 3.4),
        ArCol(e ? 'Phone' : 'เบอร์โทร', 4),
        ArCol(e ? 'Reference' : 'อ้างอิง', 5),
        ArCol('', 3.4),
        ArCol(e ? 'Outstanding' : 'ยอดคงค้าง', 4.4, fmt: ArFmt.money),
      ],
      rows: rows,
      title: title,
      fileTh: 'รายงานกำหนดวางบิล',
      fileEn: 'ArBillingPlan',
      condition: _runCond,
      summary: e ? '${docs.length} documents · ${custs.length} customers · ${arMoney.format(total)}' : '${docs.length} เอกสาร · ${custs.length} ลูกค้า · ${arMoney.format(total)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      onCustomer: (code, name) => showArCustomerMovement(context, code: code, name: name, from: DateTime(_to.year, 1, 1), to: _to, isEnglish: e),
    );
  }
}
