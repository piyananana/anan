// lib/im/screens/im_cost_health_screen.dart — ตรวจสุขภาพต้นทุน (วิเคราะห์ต้นทุนสินค้า ระยะ A3)
// (user 2026-12-22, project_inventory_costing_design)
//   คำถาม: มีต้นทุนผิดปกติที่ควรแก้ไหม
//   ข้อตรวจ: จ่ายออกที่ต้นทุน 0 · ต้นทุนติดลบ · รับเข้าต่างจากต้นทุนเฉลี่ยมาก · ราคาซื้อต่างจากต้นทุนมาตรฐานมาก
//            · ลงย้อนวันที่ก่อนการจ่ายที่มีแล้ว · ต้นทุนต่างกันระหว่างตำแหน่ง/ล็อต (ยอดคงเหลือปัจจุบัน)
//   เกณฑ์ % (10/20/50) ใช้กับข้อที่เทียบต้นทุน · ผลกระทบ = มูลค่าโดยประมาณ (บาท) · กดเอกสารเพื่อเปิดดู
//   backend: GET /im/im_cost_health (controllers/im/imCostAnalysisController.js fetchCostHealth)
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

class ImCostHealthScreen extends StatefulWidget {
  const ImCostHealthScreen({super.key});
  @override
  State<ImCostHealthScreen> createState() => _State();
}

class _State extends State<ImCostHealthScreen> {
  final _f = ImFilter();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month - 2, 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  int _thr = 20;
  final Set<String> _checks = {};

  List<Map<String, dynamic>> _rows = [];
  int _limit = 0;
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
      await ImFilter.loadLookups();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    final e = _isEnglish;
    if (_to.isBefore(_from)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'The start date is after the end date' : 'วันที่เริ่มต้องไม่เกินวันที่สิ้นสุด'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final fp = _f.params(uom: false, items: false);
      final wh = fp['warehouse_ids'], br = fp['branch_ids'];
      final j = await imReportGet('im_cost_health', {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        'threshold': '$_thr',
        if (wh != null && wh.isNotEmpty) 'warehouse_ids': wh,
        if (br != null && br.isNotEmpty) 'branch_ids': br,
      });
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _limit = arNum(j['limit']).toInt();
        _generated = true;
        _runCond = ['${arDmy.format(_from)} - ${arDmy.format(_to)}', '${e ? 'threshold' : 'เกณฑ์'} $_thr%', _f.label(e)].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(no: 1, isEnglish: e, label: e ? 'Document date' : 'วันที่เอกสาร', from: _from, to: _to, onChanged: (a, b) => setState(() {
              _from = a;
              _to = b;
            })),
        ImWarehouseFilterCard(filter: _f, no: 2, isEnglish: e, onChanged: () => setState(() {}), showUom: false),
        ReportFilterCard(no: 3, title: e ? 'Threshold' : 'เกณฑ์', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Flag cost differences over' : 'เตือนเมื่อต้นทุนต่างกันเกิน'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final t in const [10, 20, 50]) ReportChip('$t%', _thr == t, () => setState(() => _thr = t)),
          ]),
        ]),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(
              reportKey: 'im_cost_health',
              current: () => {..._f.toPreset(), 'thr': _thr},
              onApply: (p) {
                setState(() {
                  _f.applyPreset(p);
                  _thr = const [10, 20, 50].contains(p['thr']) ? p['thr'] as int : 20;
                });
                _generate();
              }),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Cost Health Check' : 'ตรวจสุขภาพต้นทุน'));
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

  Widget _toolbar(bool e) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (final c in imCostChecks)
          ReportChip('${imCostCheckName(c, e)} (${_rows.where((r) => r['check'] == c).length})', _checks.contains(c), () => setState(() {
                _checks.contains(c) ? _checks.remove(c) : _checks.add(c);
                _version++;
              })),
      ]);

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final rs = _rows.where((r) => _checks.isEmpty || _checks.contains(r['check'])).toList();
    final rows = <ArRow>[];
    for (final c in imCostChecks) {
      final l = rs.where((r) => r['check'] == c).toList();
      if (l.isEmpty) continue;
      final impact = l.fold<double>(0, (s, r) => s + arNum(r['impact']).abs());
      rows.add(ArRow(ArRowKind.group, ['${imCostCheckName(c, e)}  ·  ${imCostCheckHint(c, e)}', '${l.length} ${e ? 'rows' : 'แถว'}', null, null, null, null, null, impact],
          color: l.first['severity'] == 'high' ? ImKit.red : null));
      for (final r in l) {
        final found = r['found'] == null ? null : arNum(r['found']);
        final cmp = r['compare'] == null ? null : arNum(r['compare']);
        final pct = found != null && cmp != null && cmp.abs() > 0.000001 ? (found / cmp - 1) * 100 : null;
        final item = '${r['item_code'] ?? ''}  ${imName(r, 'item_name_th', 'item_name_en', e)}';
        final doc = r['doc_no'] == null ? '' : '${arDate(r['doc_date'])}  ${r['doc_no']}  ·  ';
        final extra = c == 'backdated'
            ? '  ·  ${e ? 'later issue' : 'จ่ายที่วันหลังกว่า'} ${r['later_doc_no']} ${arDate(r['later_doc_date'])}${arNum(r['later_count']) > 1 ? ' (+${arNum(r['later_count']).toInt() - 1})' : ''}'
            : (c == 'location_spread' ? '  ·  ${arNum(r['rows_count']).toInt()} ${e ? 'locations/lots' : 'ตำแหน่ง/ล็อต'}' : (r['lot_no'] != null ? '  ·  ${e ? 'lot' : 'ล็อต'} ${r['lot_no']}' : ''));
        rows.add(ArRow(
            ArRowKind.detail,
            ['$doc$item$extra', '${r['warehouse_code'] ?? ''}', r['qty'] == null ? null : arNum(r['qty']), found, cmp, pct, r['costing_method'] ?? '', r['impact'] == null ? null : arNum(r['impact'])],
            indent: 1,
            customerCode: r['im_id'] == null ? '' : 'IM:${r['im_id']}',
            customerName: '${r['doc_no'] ?? ''}'));
      }
    }
    final cols = [
      ArCol(e ? 'Check / date · document · item' : 'ข้อตรวจ / วันที่ · เอกสาร · สินค้า', 12),
      ArCol(e ? 'Warehouse' : 'คลัง', 2.2),
      ArCol(e ? 'Qty' : 'จำนวน', 2.2, fmt: ArFmt.qty),
      ArCol(e ? 'Cost found' : 'ต้นทุนที่พบ', 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Compared with' : 'เทียบกับ', 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Diff %' : 'ต่าง %', 2, fmt: ArFmt.pct),
      ArCol(e ? 'Method' : 'วิธีต้นทุน', 2),
      ArCol(e ? 'Impact (approx.)' : 'ผลกระทบโดยประมาณ', 3, fmt: ArFmt.money),
    ];
    int n(String c) => _rows.where((r) => r['check'] == c).length;
    double imp(String c) => _rows.where((r) => r['check'] == c).fold<double>(0, (s, r) => s + arNum(r['impact']).abs());
    final high = n('zero_cost') + n('negative_cost');
    final kpis = [
      ImKpi(e ? 'Issues found' : 'รายการที่พบ', '${_rows.length}', '${e ? 'serious' : 'ร้ายแรง'} $high', warn: high > 0),
      ImKpi(imCostCheckName('zero_cost', e), '${n('zero_cost')}', '${e ? 'approx.' : 'ประมาณ'} ${arMoney.format(imp('zero_cost'))}', warn: n('zero_cost') > 0),
      ImKpi(imCostCheckName('receipt_jump', e), '${n('receipt_jump')}', '${e ? 'over' : 'เกิน'} $_thr% · ${arMoney.format(imp('receipt_jump'))}'),
      ImKpi(imCostCheckName('backdated', e), '${n('backdated')}', e ? 'lines to review before closing' : 'บรรทัดที่ควรตรวจก่อนปิดงวด', warn: n('backdated') > 0),
      ImKpi(imCostCheckName('location_spread', e), '${n('location_spread')}', e ? 'item x warehouse (current balance)' : 'สินค้า x คลัง (ยอดปัจจุบัน)'),
    ];
    return ArReportResult(
      key: const ValueKey('imcosthealth'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ตรวจสุขภาพต้นทุน',
      fileEn: 'CostHealthCheck',
      condition: '$_runCond${_checks.isEmpty ? '' : '  |  ${_checks.map((c) => imCostCheckName(c, e)).join(', ')}'}',
      summary: [
        '${rs.length} ${e ? 'rows' : 'แถว'}',
        if (_rows.length >= _limit && _limit > 0) e ? 'each check shows up to $_limit rows' : 'แต่ละข้อแสดงไม่เกิน $_limit แถว',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No cost issues found' : 'ไม่พบต้นทุนผิดปกติ',
      onCustomer: (code, name) {
        if (code.startsWith('IM:')) imCostOpenDoc(context, id: int.parse(code.substring(3)), docNo: name, isEnglish: e);
      },
    );
  }
}
