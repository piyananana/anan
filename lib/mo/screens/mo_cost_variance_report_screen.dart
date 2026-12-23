// lib/mo/screens/mo_cost_variance_report_screen.dart — ต้นทุนการผลิต แผนเทียบจริง บนชุดรายงานกลาง
// (user 2026-12-04, project_mo_redesign_parts ส่วนที่ 1 ข้อ 1, 5, 6)
//   ซ้าย: วันที่ใบสั่งผลิต · หลายสถานะ · สินค้าผลิต · คลัง · มุมมอง (สรุปต่อใบ / รายละเอียดวัตถุดิบ) · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (จริง แผน ผลต่าง ผลต่างที่โพสต์) + ตาราง/PDF/Excel จัดกลุ่มตามใบสั่งผลิต
//     สรุป: วัตถุดิบ / แรงงาน / เครื่องจักร+โสหุ้ย แผน-จริง-ผลต่าง-% (แผนปรับตามจำนวนที่ผลิตได้, แรงงาน/โสหุ้ยจริง = ที่ลงบัญชีจากบันทึกเวลา)
//     รายละเอียดวัตถุดิบ: จำนวนตามแผนเทียบเบิกจริง ผลต่างจำนวน (× ต้นทุนมาตรฐาน) และผลต่างราคา
//   backend: GET /mo_header/report/cost_variance (controllers/mo/moReportController.js)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../po/widgets/po_report_kit.dart' show PoWarehouseCard;
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../models/mo_header.dart';
import '../widgets/mo_report_kit.dart';
import '../../im/models/im_uom.dart';

class MoCostVarianceReportScreen extends StatefulWidget {
  const MoCostVarianceReportScreen({super.key});
  @override
  State<MoCostVarianceReportScreen> createState() => _State();
}

const _statuses = ['Released', 'InProgress', 'Completed', 'Closed'];

class _State extends State<MoCostVarianceReportScreen> {
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {};
  final Set<String> _st = {'Completed', 'Closed'};
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  String _view = 'summary'; // summary / detail
  String _rowsView = 'summary';

  List<Map<String, dynamic>> _rows = [];
  String _runCond = '';
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _im.dispose();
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
    setState(() => _generating = true);
    try {
      final j = await moGet('mo_header/report/cost_variance', {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        if (_st.isNotEmpty) 'statuses': _st.join(','),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_view == 'detail') 'view': 'detail',
      });
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _rowsView = _view;
        _generated = true;
        _runCond = [
          '${e ? 'MO date' : 'วันที่ใบสั่งผลิต'} ${arDmy.format(_from)} - ${arDmy.format(_to)}',
          MoStatusCard.label(_st, e),
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          _view == 'detail' ? (e ? 'material detail' : 'รายละเอียดวัตถุดิบ') : '',
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {'im': _im.toPreset(), 'wh': _wh.toList(), 'st': _st.toList(), 'v': _view};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(((p['wh'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _st
        ..clear()
        ..addAll(((p['st'] as List?) ?? const []).map((x) => '$x'));
      _view = p['v'] == 'detail' ? 'detail' : 'summary';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'MO date' : 'วันที่ใบสั่งผลิต',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        MoStatusCard(no: 2, isEnglish: e, selected: _st, statuses: _statuses, onChanged: () => setState(() {})),
        ImItemFilterCard(filter: _im, no: 3, isEnglish: e, onChanged: () => setState(() {}), showType: false, showCosting: false),
        PoWarehouseCard(no: 4, isEnglish: e, selected: _wh, onChanged: () => setState(() {})),
        ReportFilterCard(no: 5, title: e ? 'View' : 'มุมมอง', color: ImKit.gMore, children: [
          ReportSeg<String>(options: [('summary', e ? 'Summary per MO' : 'สรุปต่อใบ'), ('detail', e ? 'Material detail' : 'รายละเอียดวัตถุดิบ')], value: _view, onChanged: (v) => setState(() => _view = v)),
          Text(
              e
                  ? 'Plan = BOM quantities x standard cost and planned hours x rates, scaled to the quantity actually produced. Actual labor/overhead = posted time logs.'
                  : 'แผน = จำนวนตามแผน × ต้นทุนมาตรฐาน และชั่วโมงตามแผน × อัตรา ปรับตามจำนวนที่ผลิตได้จริง · แรงงาน/โสหุ้ยจริง = ที่ลงบัญชีจากบันทึกเวลา',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
          const SizedBox(height: 8),
          ReportPresetBar(reportKey: 'mo_cost_variance', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'MO Cost / Variance Report' : 'รายงานต้นทุนการผลิต / ผลต่าง'));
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

  String _item(Map<String, dynamic> r, bool e) => '${r['item_code'] ?? ''}  ${imName(r, 'item_name_th', 'item_name_en', e)}';
  double? _pctOf(double plan, double act) => plan.abs() > 0.005 ? (act - plan) / plan * 100 : null;

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final detail = _rowsView == 'detail';
    final rows = <ArRow>[];
    double plan = 0, act = 0, posted = 0, matVar = 0;
    var noStd = 0;
    for (final r in _rows) {
      final p = arNum(r['plan_total']), a = arNum(r['actual_total']);
      plan += p;
      act += a;
      posted += arNum(r['variance_posted']);
      matVar += arNum(r['actual_material']) - arNum(r['plan_material']);
      if (r['missing_std_cost'] == true) noStd++;
      final head = [
        '${r['doc_no']}',
        _item(r, e),
        '${e ? 'produced' : 'ผลิตได้'} ${imQty(r['received_qty'])} / ${imQty(r['order_qty'])} ${uomNameOf(r, e)}',
        moHeaderStatusLabel('${r['status']}', e),
        if (r['actual_unit_cost'] != null) '${e ? 'per unit' : 'ต่อหน่วย'} ${arMoney.format(arNum(r['actual_unit_cost']))}',
        if (r['missing_std_cost'] == true) e ? 'no standard cost' : 'ไม่มีต้นทุนมาตรฐาน',
      ].join(' · ');
      final v = a - p;
      if (!detail) {
        rows.add(ArRow(ArRowKind.group, [head, p, a, v, _pctOf(p, a)], color: v > 0.005 ? ImKit.red : null));
        for (final el in [
          (e ? 'Material' : 'วัตถุดิบ', 'material'),
          (e ? 'Labor (posted time logs)' : 'แรงงาน (จากบันทึกเวลาที่ลงบัญชี)', 'labor'),
          (e ? 'Machine + overhead' : 'เครื่องจักร + โสหุ้ย', 'overhead'),
        ]) {
          final pp = arNum(r['plan_${el.$2}']), aa = arNum(r['actual_${el.$2}']);
          if (pp.abs() < 0.005 && aa.abs() < 0.005) continue;
          rows.add(ArRow(ArRowKind.detail, [el.$1, pp, aa, aa - pp, _pctOf(pp, aa)],
              indent: 1, customerCode: '${r['id']}', customerName: '${r['doc_no']}', color: aa - pp > 0.005 ? ImKit.red : null));
        }
      } else {
        rows.add(ArRow(ArRowKind.group, [head, '', '', '', null, arNum(r['plan_material']), arNum(r['actual_material']), null, null]));
        for (final c in (r['components'] as List? ?? const [])) {
          final m = Map<String, dynamic>.from(c as Map);
          rows.add(ArRow(ArRowKind.detail, [
            '${m['item_code'] ?? ''}  ${imName(m, 'item_name_th', 'item_name_en', e)}',
            '${imQty(m['planned_qty'])} ${uomNameOf(m, e)}',
            '${imQty(m['issued_qty'])} ${uomNameOf(m, e)}',
            arMoney.format(arNum(m['std_cost'])),
            m['actual_unit_cost'] == null ? null : arNum(m['actual_unit_cost']),
            arNum(m['planned_value']),
            arNum(m['actual_value']),
            arNum(m['qty_variance']),
            arNum(m['price_variance']),
          ], indent: 1, customerCode: '${r['id']}', customerName: '${r['doc_no']}', color: arNum(m['qty_variance']) > 0.005 ? ImKit.red : (arNum(m['std_cost']) == 0 ? ImKit.amber : null)));
        }
      }
    }
    if (!detail) rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', plan, act, act - plan, _pctOf(plan, act)]));
    final kpis = [
      ImKpi(e ? 'Actual cost' : 'ต้นทุนจริงรวม', arMoney.format(act), e ? '${_rows.length} MOs' : '${_rows.length} ใบ'),
      ImKpi(e ? 'Planned cost' : 'ต้นทุนตามแผน', arMoney.format(plan), e ? 'scaled to quantity produced' : 'ปรับตามจำนวนที่ผลิตได้'),
      ImKpi(e ? 'Variance' : 'ผลต่าง', arMoney.format(act - plan),
          '${_pctOf(plan, act) == null ? '' : '${_pctOf(plan, act)! >= 0 ? '+' : ''}${_pctOf(plan, act)!.toStringAsFixed(1)}% · '}${e ? 'material' : 'วัตถุดิบ'} ${arMoney.format(matVar)}',
          warn: act - plan > 0.005),
      ImKpi(e ? 'Posted variance' : 'ผลต่างที่โพสต์แล้ว', arMoney.format(posted), e ? 'standard-cost MOs' : 'ใบต้นทุนมาตรฐาน'),
      if (noStd > 0) ImKpi(e ? 'No standard cost' : 'ไม่มีต้นทุนมาตรฐาน', '$noStd', e ? 'MOs with plan material 0' : 'ใบที่แผนวัตถุดิบเป็น 0', warn: true),
    ];
    return ArReportResult(
      key: ValueKey('mocost$_rowsView'),
      kpis: kpis,
      cols: detail
          ? [
              ArCol(e ? 'Component' : 'ส่วนประกอบ', 9),
              ArCol(e ? 'Planned qty' : 'จำนวนตามแผน', 3),
              ArCol(e ? 'Issued qty' : 'เบิกจริง', 3),
              ArCol(e ? 'Std cost' : 'ต้นทุนมาตรฐาน', 2.6),
              ArCol(e ? 'Actual cost' : 'ต้นทุนจริง/หน่วย', 2.6, fmt: ArFmt.money),
              ArCol(e ? 'Planned value' : 'มูลค่าตามแผน', 3, fmt: ArFmt.money),
              ArCol(e ? 'Actual value' : 'มูลค่าจริง', 3, fmt: ArFmt.money),
              ArCol(e ? 'Qty variance' : 'ผลต่างจำนวน', 3, fmt: ArFmt.money),
              ArCol(e ? 'Price variance' : 'ผลต่างราคา', 3, fmt: ArFmt.money),
            ]
          : [
              ArCol(e ? 'MO / cost element' : 'ใบสั่งผลิต / องค์ประกอบ', 14),
              ArCol(e ? 'Planned' : 'ตามแผน', 3.4, fmt: ArFmt.money),
              ArCol(e ? 'Actual' : 'จริง', 3.4, fmt: ArFmt.money),
              ArCol(e ? 'Variance' : 'ผลต่าง', 3.4, fmt: ArFmt.money),
              const ArCol('%', 2.2, fmt: ArFmt.pct),
            ],
      rows: rows,
      title: title,
      fileTh: 'ต้นทุนการผลิต_ผลต่าง',
      fileEn: 'MoCostVariance',
      condition: _runCond,
      summary: e ? 'actual ${arMoney.format(act)} · plan ${arMoney.format(plan)} · variance ${arMoney.format(act - plan)}' : 'จริง ${arMoney.format(act)} · แผน ${arMoney.format(plan)} · ผลต่าง ${arMoney.format(act - plan)}',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No manufacturing orders' : 'ไม่มีใบสั่งผลิต',
      onCustomer: (code, name) {
        final id = int.tryParse(code);
        if (id != null) showMoDocView(context, id: id, docNo: name, isEnglish: e);
      },
    );
  }
}
