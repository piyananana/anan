// lib/mo/screens/mo_bom_cost_report_screen.dart — ต้นทุนตามสูตรการผลิต บนชุดรายงานกลาง
// (user 2026-12-04, project_mo_redesign_parts ส่วนที่ 1 ข้อ 7-8)
//   ซ้าย: ต้นทุนวัตถุดิบจาก (มาตรฐาน / เฉลี่ยของคงเหลือ / ราคาซื้อล่าสุด) · สินค้าผลิต · เฉพาะสูตรที่ใช้งาน / เฉพาะที่ไม่มีต้นทุน
//         · % ที่ยอมให้ต่างจากต้นทุนมาตรฐาน · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (สูตร ส่วนประกอบไม่มีต้นทุน ต่างจากมาตรฐานเกินเกณฑ์) + ตาราง/PDF/Excel จัดกลุ่มตามสูตร
//     ต้นทุนตามสูตรต่อหน่วยหลักเทียบต้นทุนมาตรฐานที่ตั้งไว้ของสินค้าผลิต · สินค้าย่อยคิดจากสูตรย่อย (>>)
//   backend: GET /mo_bom/report/cost_rollup (controllers/mo/moReportController.js)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/mo_report_kit.dart';

class MoBomCostReportScreen extends StatefulWidget {
  const MoBomCostReportScreen({super.key});
  @override
  State<MoBomCostReportScreen> createState() => _State();
}

class _State extends State<MoBomCostReportScreen> {
  final _im = ImFilter()..types.clear();
  final _tolCtrl = TextEditingController(text: '5');
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  String _basis = 'standard'; // standard / average / last_purchase
  bool _activeOnly = true, _missingOnly = false;

  List<Map<String, dynamic>> _rows = [];
  double _tol = 5;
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
    _tolCtrl.dispose();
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

  String _basisName(String b, bool e) => switch (b) {
        'average' => e ? 'Average cost of stock' : 'ต้นทุนเฉลี่ยของคงเหลือ',
        'last_purchase' => e ? 'Last purchase price' : 'ราคาซื้อล่าสุด',
        _ => e ? 'Standard cost' : 'ต้นทุนมาตรฐาน',
      };

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final j = await moGet('mo_bom/report/cost_rollup', {
        'cost_basis': _basis,
        'tolerance_pct': _tolCtrl.text.trim().isEmpty ? '5' : _tolCtrl.text.trim(),
        if (!_activeOnly) 'active_only': '0',
        if (_missingOnly) 'missing_only': '1',
        ..._im.params(branch: false, uom: false, warehouse: false),
      }) as Map;
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _tol = arNum(j['tolerance_pct']);
        _generated = true;
        _runCond = [
          '${e ? 'Material cost' : 'ต้นทุนวัตถุดิบ'}: ${_basisName(_basis, e)}',
          _im.label(e, warehouse: false),
          if (_activeOnly) e ? 'active BOMs' : 'เฉพาะสูตรที่ใช้งาน',
          if (_missingOnly) e ? 'missing cost only' : 'เฉพาะที่ไม่มีต้นทุน',
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {'im': _im.toPreset(), 'b': _basis, 'a': _activeOnly, 'm': _missingOnly, 't': _tolCtrl.text};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _basis = ['average', 'last_purchase'].contains(p['b']) ? '${p['b']}' : 'standard';
      _activeOnly = p['a'] != false;
      _missingOnly = p['m'] == true;
      _tolCtrl.text = '${p['t'] ?? '5'}';
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Material cost from' : 'ต้นทุนวัตถุดิบจาก', color: ImKit.gDoc, children: [
          for (final b in const ['standard', 'average', 'last_purchase'])
            RadioListTile<String>(
              dense: true,
              contentPadding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              value: b,
              groupValue: _basis,
              onChanged: (v) => setState(() => _basis = v ?? _basis),
              title: Text(_basisName(b, e), style: const TextStyle(fontSize: 12.5)),
            ),
          Text(
              e
                  ? 'Average = stock value / quantity on hand (all warehouses). Last purchase = unit cost of the latest goods receipt.'
                  : 'เฉลี่ย = มูลค่าคงเหลือ ÷ จำนวนคงเหลือ (ทุกคลัง) · ราคาซื้อล่าสุด = ต้นทุนต่อหน่วยของใบรับสินค้าล่าสุด',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        ImItemFilterCard(filter: _im, no: 2, isEnglish: e, onChanged: () => setState(() {}), showType: false, showCosting: false),
        ReportFilterCard(no: 3, title: e ? 'Options' : 'ตัวเลือก', color: ImKit.gMore, children: [
          ReportCheck(e ? 'Active BOMs only' : 'เฉพาะสูตรที่ใช้งาน', _activeOnly, (v) => setState(() => _activeOnly = v)),
          ReportCheck(e ? 'Only BOMs with missing cost' : 'เฉพาะสูตรที่มีส่วนประกอบไม่มีต้นทุน', _missingOnly, (v) => setState(() => _missingOnly = v)),
          ReportLabel(e ? 'Warn when different from the standard cost by more than (%)' : 'เตือนเมื่อต่างจากต้นทุนมาตรฐานเกิน (%)'),
          TextField(
            controller: _tolCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 12.5),
            decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
          ),
          const SizedBox(height: 8),
          ReportPresetBar(reportKey: 'mo_bom_cost', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'BOM Cost Report' : 'รายงานต้นทุนตามสูตรการผลิต'));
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
    final rows = <ArRow>[];
    var missingBoms = 0, missingLines = 0, outTol = 0, errors = 0;
    for (final r in _rows) {
      if (r['error'] != null) {
        errors++;
        rows.add(ArRow(ArRowKind.group, ['${e ? 'BOM' : 'สูตร'} #${r['bomHeaderId']}: ${r['error']}', '', null, null, ''], color: ImKit.red));
        continue;
      }
      final miss = (r['missingCost'] as num?)?.toInt() ?? 0;
      if (miss > 0) {
        missingBoms++;
        missingLines += miss;
      }
      final std = arNum(r['parentStandardCost']);
      final diff = r['diffPct'] == null ? null : arNum(r['diffPct']);
      final out = r['outOfTolerance'] == true;
      if (out) outTol++;
      final name = e && '${r['parentItemNameEn'] ?? ''}'.trim().isNotEmpty ? r['parentItemNameEn'] : r['parentItemNameTh'] ?? '';
      rows.add(ArRow(ArRowKind.group, [
        '${r['parentItemCode'] ?? ''}  $name · ${e ? 'version' : 'สูตร'} ${r['bomVersion'] ?? ''} · ${e ? 'per' : 'ต่อ'} ${imQty(r['bomQty'])}',
        std > 0
            ? '${e ? 'base unit' : 'ต่อหน่วยหลัก'} ${arMoney.format(arNum(r['baseUnitCost']))} · ${e ? 'std' : 'มาตรฐาน'} ${arMoney.format(std)}${diff == null ? '' : ' (${diff >= 0 ? '+' : ''}${diff.toStringAsFixed(1)}%)'}'
            : (e ? 'no standard cost set' : 'ยังไม่ได้ตั้งต้นทุนมาตรฐาน'),
        null,
        arNum(r['totalCost']),
        miss > 0 ? (e ? '$miss without cost' : 'ไม่มีต้นทุน $miss รายการ') : '',
      ], color: out || miss > 0 ? ImKit.red : null));
      for (final b in (r['breakdown'] as List? ?? const [])) {
        final m = Map<String, dynamic>.from(b as Map);
        final cname = e && '${m['component_item_name_en'] ?? ''}'.trim().isNotEmpty ? m['component_item_name_en'] : m['component_item_name_th'] ?? '';
        final scrap = arNum(m['scrap_percent']);
        rows.add(ArRow(ArRowKind.detail, [
          '${m['is_sub_assembly'] == true ? '>> ' : ''}${m['component_item_code'] ?? ''}  $cname',
          '${imQty(m['quantity_per'])}${scrap > 0 ? ' (+${scrap.toStringAsFixed(scrap == scrap.roundToDouble() ? 0 : 2)}%)' : ''}',
          arNum(m['unit_cost']),
          arNum(m['line_total']),
          m['missing_cost'] == true ? (e ? 'no cost' : 'ไม่มีต้นทุน') : (m['is_sub_assembly'] == true ? (e ? 'from sub-BOM' : 'คิดจากสูตรย่อย') : ''),
        ], indent: 1, color: m['missing_cost'] == true ? ImKit.red : null));
      }
      final conv = arNum(r['conversionCost']);
      if (conv.abs() > 0.005) {
        rows.add(ArRow(ArRowKind.detail, [
          r['costingMode'] == 'ROUTING' ? (e ? 'Conversion (labor + machine + overhead)' : 'ค่าแปลงสภาพ (แรงงาน + เครื่องจักร + โสหุ้ย)') : '${e ? 'Overhead' : 'โสหุ้ย'} ${arNum(r['overheadPercent'])}%',
          '',
          null,
          conv,
          '',
        ], indent: 1));
      }
    }
    final kpis = [
      ImKpi(e ? 'BOMs' : 'สูตรการผลิต', '${_rows.length}', _basisName(_basis, e)),
      ImKpi(e ? 'Components without cost' : 'ส่วนประกอบไม่มีต้นทุน', '$missingLines', e ? 'in $missingBoms BOMs - counted as 0' : 'ใน $missingBoms สูตร — คิดเป็น 0', warn: missingLines > 0),
      ImKpi(e ? 'Different from standard' : 'ต่างจากต้นทุนมาตรฐาน', '$outTol', '${e ? 'over' : 'เกิน'} ±${_tol.toStringAsFixed(_tol == _tol.roundToDouble() ? 0 : 1)}%${e ? ' or not set' : ' หรือยังไม่ตั้ง'}', warn: outTol > 0),
      if (errors > 0) ImKpi(e ? 'Errors' : 'คำนวณไม่ได้', '$errors', e ? 'e.g. circular BOM' : 'เช่น สูตรอ้างอิงกันเป็นวง', warn: true),
    ];
    return ArReportResult(
      key: const ValueKey('mobomcost'),
      kpis: kpis,
      cols: [
        ArCol(e ? 'BOM / component' : 'สูตร / ส่วนประกอบ', 11),
        ArCol(e ? 'Qty per (+scrap)' : 'ต่อหน่วย (+สูญเสีย)', 7),
        ArCol(e ? 'Unit cost' : 'ต้นทุน/หน่วย', 3, fmt: ArFmt.money),
        ArCol(e ? 'Total' : 'รวม', 3.2, fmt: ArFmt.money),
        ArCol(e ? 'Note' : 'หมายเหตุ', 4),
      ],
      rows: rows,
      title: title,
      fileTh: 'ต้นทุนตามสูตรการผลิต',
      fileEn: 'MoBomCost',
      condition: _runCond,
      summary: e ? '${_rows.length} BOMs · $missingLines components without cost' : 'สูตร ${_rows.length} · ส่วนประกอบไม่มีต้นทุน $missingLines',
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: e ? 'No BOMs' : 'ไม่มีสูตรการผลิต',
    );
  }
}
