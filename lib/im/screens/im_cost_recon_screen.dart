// lib/im/screens/im_cost_recon_screen.dart — กระทบยอดสต็อกกับบัญชี GL (วิเคราะห์ต้นทุนสินค้า ระยะ A1)
// (user 2026-12-22, project_inventory_costing_design)
//   คำถาม: มูลค่าสต็อกจากระบบสินค้าตรงกับยอดบัญชีสินค้าคงเหลือใน GL ไหม ต่างกันเพราะอะไร
//   ซ้าย: ณ วันที่ · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + ตารางต่อบัญชีสต็อก (มูลค่าสต็อก Perpetual / Periodic, ยอด GL, ผลต่าง)
//        ใต้แต่ละบัญชี = สะพานอธิบายผลต่าง 6 ส่วน (รวมกันเท่าผลต่างพอดี) และแสดงรายการประกอบได้ (กดเอกสาร IM เพื่อเปิดดู)
//   backend: GET /im/im_cost_recon (controllers/im/imCostAnalysisController.js fetchCostRecon)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/im_cost_kit.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_report_kit.dart';

const _warnBg = Color(0xFFFBE3E1);

// ส่วนของสะพาน: คีย์ในแถวบัญชี, ชนิดรายการประกอบ (docs.kind)
const _bridge = [
  ('doc_diff', 'doc'),
  ('opening_perpetual', 'opening'),
  ('periodic_stock', null),
  ('closing_gl', 'closing'),
  ('periodic_gl', 'periodic_gl'),
  ('other_gl', 'other_gl'),
];

String _bridgeName(String k, bool e) => switch (k) {
      'doc_diff' => e ? 'Document differences (Perpetual)' : 'ผลต่างรายเอกสาร (Perpetual)',
      'opening_perpetual' => e ? 'Imported opening stock without GL' : 'ยอดยกมานำเข้า (ไม่มีรายการ GL)',
      'periodic_stock' => e ? 'Periodic stock (reaches GL only at closing)' : 'สต็อก Periodic (เข้า GL ตอนปิดงวดเท่านั้น)',
      'closing_gl' => e ? 'Periodic closing entries' : 'รายการปิดงวด Periodic',
      'periodic_gl' => e ? 'GL of Periodic documents in this account' : 'GL ของเอกสาร Periodic ที่ลงบัญชีนี้',
      'other_gl' => e ? 'GL not from inventory documents (BF, JV, AP direct)' : 'GL ที่ไม่ได้มาจากเอกสารสินค้า (ยกมา, JV, AP ลงตรง)',
      _ => k,
    };

String _bridgeHint(String k, bool e) => switch (k) {
      'doc_diff' => e ? 'Should be 0. Not 0 = the GL entry of the document hit another account or amount' : 'ควรเป็น 0 · ไม่เป็น 0 = รายการ GL ของเอกสารลงบัญชีหรือยอดอื่น',
      'opening_perpetual' => e ? 'Set the opening balance in GL to match' : 'ต้องตั้งยอดยกมาใน GL ให้ตรง',
      'periodic_stock' => e ? 'Expected in Periodic mode; closing brings GL to the stock value' : 'ปกติของโหมด Periodic · ปิดงวดปรับ GL ให้เท่ามูลค่าสต็อก',
      'closing_gl' => '',
      'periodic_gl' => e ? 'This account is set as an inventory account and also receives Periodic purchases' : 'บัญชีนี้ถูกตั้งเป็นบัญชีสต็อก และรับยอดซื้อของ Periodic ด้วย',
      'other_gl' => e ? 'Check each entry: opening balance, manual JV, AP bills posted straight to inventory' : 'ตรวจทีละรายการ: ยอดยกมา JV ที่บันทึกเอง ใบตั้งหนี้ที่ลงบัญชีสต็อกตรง',
      _ => '',
    };

class ImCostReconScreen extends StatefulWidget {
  const ImCostReconScreen({super.key});
  @override
  State<ImCostReconScreen> createState() => _State();
}

class _State extends State<ImCostReconScreen> {
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  bool _showDocs = false, _onlyDiff = false;

  List<Map<String, dynamic>> _accounts = [], _docs = [];
  Map<String, dynamic>? _lastClose;
  String _mode = '';
  bool _truncated = false;
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    final e = _isEnglish;
    setState(() => _generating = true);
    try {
      final j = await imReportGet('im_cost_recon', {'as_of_date': arYmd.format(_asOf)});
      if (!mounted) return;
      List<Map<String, dynamic>> rows(dynamic x) => [for (final r in (x as List? ?? const [])) Map<String, dynamic>.from(r as Map)];
      setState(() {
        _accounts = rows(j['accounts']);
        _docs = rows(j['docs']);
        _lastClose = j['last_closing'] == null ? null : Map<String, dynamic>.from(j['last_closing'] as Map);
        _mode = '${j['default_mode'] ?? ''}';
        _truncated = j['truncated'] == true;
        _generated = true;
        _runCond = '${e ? 'As of' : 'ณ วันที่'} ${arDmy.format(_asOf)}';
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  List<Widget> _filters(bool e) {
    final n = DateTime.now();
    final presets = <(String, DateTime)>[
      (e ? 'Today' : 'วันนี้', DateTime(n.year, n.month, n.day)),
      (e ? 'End of last month' : 'สิ้นเดือนก่อน', DateTime(n.year, n.month, 0)),
      (e ? 'End of last year' : 'สิ้นปีก่อน', DateTime(n.year - 1, 12, 31)),
    ];
    return [
      ReportFilterCard(no: 1, title: e ? 'As of' : 'ณ วันที่', color: ImKit.gDoc, children: [
        ReportLabel(e ? 'Stock value and GL balance on this date' : 'มูลค่าสต็อกและยอด GL ณ วันที่นี้'),
        ArDateField(e ? 'Date' : 'วันที่', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (final p in presets) ReportChip(p.$1, _asOf == p.$2, () => setState(() => _asOf = p.$2)),
        ]),
      ]),
      ReportFilterCard(no: 2, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
        ReportPresetBar(
            reportKey: 'im_cost_recon',
            current: () => {'d': _showDocs, 'o': _onlyDiff},
            onApply: (p) {
              setState(() {
                _showDocs = p['d'] == true;
                _onlyDiff = p['o'] == true;
              });
              _generate();
            }),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Stock vs GL Reconciliation' : 'กระทบยอดสต็อกกับบัญชี'));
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
                      ? Center(child: Text(e ? 'Choose a date and press Generate' : 'เลือกวันที่แล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _result(e, title, menu?.canPrint ?? true, menu?.canExport ?? true),
                ),
    );
  }

  void _set(VoidCallback f) => setState(() {
        f();
        _version++;
      });

  Widget _toolbar(bool e) => Wrap(spacing: 6, runSpacing: 6, children: [
        ReportChip(e ? 'Show supporting entries' : 'แสดงรายการประกอบ', _showDocs, () => _set(() => _showDocs = !_showDocs)),
        ReportChip(e ? 'Only accounts with a difference' : 'เฉพาะบัญชีที่มีผลต่าง', _onlyDiff, () => _set(() => _onlyDiff = !_onlyDiff)),
      ]);

  String _accName(Map<String, dynamic> a, bool e) {
    if (a['account_id'] == null) return e ? '(no inventory account resolved)' : '(หาบัญชีสต็อกไม่ได้)';
    final n = e && '${a['account_name_eng'] ?? ''}'.trim().isNotEmpty ? a['account_name_eng'] : a['account_name_thai'];
    return '${a['account_code'] ?? ''}  ${n ?? ''}';
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final accs = _accounts.where((a) => !_onlyDiff || arNum(a['diff']).abs() >= 0.005).toList();
    final rows = <ArRow>[];
    double stock = 0, glT = 0, perp = 0, per = 0;
    for (final a in accs) {
      final diff = arNum(a['diff']);
      stock += arNum(a['stock']);
      glT += arNum(a['gl']);
      perp += arNum(a['stock_perpetual']);
      per += arNum(a['stock_periodic']);
      rows.add(ArRow(ArRowKind.group, [_accName(a, e), arNum(a['stock_perpetual']), arNum(a['stock_periodic']), arNum(a['stock']), arNum(a['gl']), diff],
          color: diff.abs() >= 0.005 ? ImKit.red : null));
      for (final (k, kind) in _bridge) {
        final v = arNum(a[k]);
        if (v.abs() < 0.005) continue;
        final hint = _bridgeHint(k, e);
        rows.add(ArRow(ArRowKind.sub, ['${_bridgeName(k, e)}${hint.isEmpty ? '' : '  ·  $hint'}', null, null, null, null, v], indent: 1));
        if (!_showDocs || kind == null) continue;
        for (final d in _docs.where((x) => x['account_id'] == a['account_id'] && x['kind'] == kind)) {
          final glNo = d['gl_doc_no'] != null && d['gl_doc_no'] != d['doc_no'] ? '  ·  GL ${d['gl_doc_no']}' : '';
          final ref = d['ref_doc_no'] != null ? '  ·  ${e ? 'ref' : 'อ้างอิง'} ${d['ref_doc_no']}' : '';
          rows.add(ArRow(
              ArRowKind.detail,
              ['${arDate(d['doc_date'])}  ${d['doc_no'] ?? ''}$glNo$ref', null, null, arNum(d['stock']) == 0 ? null : arNum(d['stock']), arNum(d['gl']) == 0 ? null : arNum(d['gl']), arNum(d['diff'])],
              indent: 2,
              customerCode: d['txn_id'] == null ? '' : 'IM:${d['txn_id']}',
              customerName: '${d['doc_no'] ?? ''}'));
        }
      }
    }
    if (rows.isNotEmpty) rows.add(ArRow(ArRowKind.total, [e ? 'All inventory accounts' : 'บัญชีสต็อกทั้งหมด', perp, per, stock, glT, glT - stock]));
    final cols = [
      ArCol(e ? 'Inventory account / explanation' : 'บัญชีสต็อก / คำอธิบายผลต่าง', 12),
      ArCol(e ? 'Stock (Perpetual)' : 'สต็อก Perpetual', 3.2, fmt: ArFmt.money),
      ArCol(e ? 'Stock (Periodic)' : 'สต็อก Periodic', 3.2, fmt: ArFmt.money),
      ArCol(e ? 'Stock value' : 'มูลค่าสต็อก', 3.4, fmt: ArFmt.money),
      ArCol(e ? 'GL balance' : 'ยอด GL', 3.4, fmt: ArFmt.money),
      ArCol(e ? 'GL - stock' : 'ผลต่าง GL − สต็อก', 3.4, fmt: ArFmt.money),
    ];
    final withDiff = _accounts.where((a) => arNum(a['diff']).abs() >= 0.005).length;
    final docDiff = _accounts.fold<double>(0, (s, a) => s + arNum(a['doc_diff']));
    final kpis = [
      ImKpi(e ? 'Stock value' : 'มูลค่าสต็อก', arMoney.format(stock), '${e ? 'Perpetual' : 'Perpetual'} ${arMoney.format(perp)} · Periodic ${arMoney.format(per)}'),
      ImKpi(e ? 'GL balance' : 'ยอด GL บัญชีสต็อก', arMoney.format(glT), '${accs.length} ${e ? 'accounts' : 'บัญชี'}'),
      ImKpi(e ? 'Difference' : 'ผลต่าง GL − สต็อก', arMoney.format(glT - stock), '${e ? 'accounts with a difference' : 'บัญชีที่มีผลต่าง'} $withDiff', warn: (glT - stock).abs() >= 0.005),
      ImKpi(e ? 'Document differences' : 'ผลต่างรายเอกสาร', arMoney.format(docDiff), e ? 'Perpetual documents; should be 0' : 'เอกสาร Perpetual ควรเป็น 0', warn: docDiff.abs() >= 0.005),
      ImKpi(e ? 'Last Periodic closing' : 'ปิดงวด Periodic ล่าสุด', _lastClose == null ? '-' : '${_lastClose!['period_name']}',
          _lastClose == null ? (e ? 'none up to this date · default mode $_mode' : 'ยังไม่มีถึงวันนี้ · โหมดตั้งต้น $_mode') : arDate(_lastClose!['end_date'])),
    ];
    return ArReportResult(
      key: const ValueKey('imcostrecon'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'กระทบยอดสต็อกกับบัญชี',
      fileEn: 'StockGlReconciliation',
      condition: _runCond,
      summary: [
        '${accs.length} ${e ? 'accounts' : 'บัญชี'}',
        '${e ? 'difference' : 'ผลต่าง'} ${arMoney.format(glT - stock)}',
        if (_truncated) e ? 'first 3,000 supporting entries only' : 'รายการประกอบแสดง 3,000 แถวแรก',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No stock or inventory GL balance on this date' : 'ไม่มีมูลค่าสต็อกหรือยอดบัญชีสต็อก ณ วันที่นี้',
      cellBg: (ri, ci) {
        if (ci != 5 || ri >= rows.length || rows[ri].kind != ArRowKind.group) return null;
        final c = rows[ri].cells[5];
        return c is double && c.abs() >= 0.005 ? _warnBg : null;
      },
      onCustomer: (code, name) {
        if (code.startsWith('IM:')) imCostOpenDoc(context, id: int.parse(code.substring(3)), docNo: name, isEnglish: e);
      },
    );
  }
}
