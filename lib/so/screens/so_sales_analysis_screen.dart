// lib/so/screens/so_sales_analysis_screen.dart — วิเคราะห์การขาย (ตารางไขว้) บนชุดรายงานกลาง
// (user 2026-12-18 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 1 รายงานที่ 1; ข้อมูลจาก v_sales_line ชุดเดียว ไม่นับซ้ำ IM/AR)
//   ซ้าย: ช่วงวันที่ · ลูกค้า (ตัวกรองมาตรฐาน AR) · ประเภทธุรกิจ/เขตการขาย · สินค้า · คลัง
//         · รูปแบบ: แถวตาม 12 มิติ × คอลัมน์ (ไม่แยก/เดือน/ไตรมาส/ปี/ประเภทเอกสาร/สาขา) · แหล่งข้อมูล · ของแถม
//   ขวา: ตัวเลขสรุป (ยอดขายสุทธิ กำไรขั้นต้น เอกสาร/ลูกค้า รับคืน/ลดหนี้ ของแถม) + ตาราง/PDF/Excel
//        คอลัมน์ "ไม่แยก" = ตัววัดครบชุด · แยกคอลัมน์ = ตัววัดที่เลือก 1 ตัวต่อช่อง + รวม · กดแถวเพื่อดูบรรทัดขาย
//   backend: GET /so/sales_analysis, /so/sales_analysis/lines (controllers/so/soSalesAnalysisController.js)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ar/widgets/ar_report_kit.dart';
import '../../cd/services/cd_business_type_service.dart';
import '../../cd/services/cd_sales_territory_service.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/so_report_kit.dart';

/// มิติของแถว (ต้องตรงกับ DIMS ใน soSalesAnalysisController.js)
const _rowDims = ['customer', 'customer_group', 'business_type', 'territory', 'province', 'salesperson', 'item', 'category', 'branch', 'warehouse', 'doc_type', 'month'];
String _dimName(String d, bool e) => switch (d) {
      'customer' => e ? 'Customer' : 'ลูกค้า',
      'customer_group' => e ? 'Customer group' : 'กลุ่มลูกค้า',
      'business_type' => e ? 'Business type' : 'ประเภทธุรกิจ',
      'territory' => e ? 'Sales territory' : 'เขตการขาย',
      'province' => e ? 'Province' : 'จังหวัด',
      'salesperson' => e ? 'Salesperson' : 'พนักงานขาย',
      'item' => e ? 'Item' : 'สินค้า',
      'category' => e ? 'Item category' : 'หมวดสินค้า',
      'branch' => e ? 'Branch' : 'สาขา',
      'warehouse' => e ? 'Warehouse' : 'คลัง',
      'doc_type' => e ? 'Document type' : 'ประเภทเอกสาร',
      'month' => e ? 'Month' : 'เดือน',
      _ => d,
    };
String _colName(String d, bool e) => switch (d) {
      'none' => e ? 'None' : 'ไม่แยก',
      'month' => e ? 'Month' : 'เดือน',
      'quarter' => e ? 'Quarter' : 'ไตรมาส',
      'year' => e ? 'Year' : 'ปี',
      'doc_type' => e ? 'Doc type' : 'ประเภทเอกสาร',
      'branch' => e ? 'Branch' : 'สาขา',
      _ => d,
    };
String _measureName(String m, bool e) => switch (m) {
      'net' => e ? 'Net sales' : 'ยอดขายสุทธิ',
      'qty' => e ? 'Quantity' : 'จำนวน',
      'gross' => e ? 'Gross sales' : 'ยอดขายก่อนส่วนลด',
      'gp' => e ? 'Gross profit' : 'กำไรขั้นต้น',
      'gp_pct' => e ? 'GP %' : '% กำไรขั้นต้น',
      'docs' => e ? 'Documents' : 'จำนวนเอกสาร',
      _ => m,
    };

double _v(Map<String, dynamic> r, String m) {
  final net = arNum(r['net']), cost = arNum(r['cost']);
  return switch (m) {
    'qty' => arNum(r['qty']),
    'gross' => arNum(r['gross']),
    'gp' => net - cost,
    'gp_pct' => net.abs() < 0.005 ? 0 : (net - cost) / net * 100,
    'docs' => arNum(r['docs']),
    _ => net,
  };
}

class SoSalesAnalysisScreen extends StatefulWidget {
  const SoSalesAnalysisScreen({super.key});
  @override
  State<SoSalesAnalysisScreen> createState() => _State();
}

class _State extends State<SoSalesAnalysisScreen> {
  final _ar = ArFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {}, _tr = {};
  static List<ArLookup> _btList = [], _trList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, 1, 1), _to = DateTime.now();
  String _rowDim = 'customer', _colDim = 'none', _measure = 'net', _sort = 'value';
  bool _srcIm = true, _srcAr = true, _srcShip = false, _free = true;

  // ผลที่ประมวลผลแล้ว (มิติ/คอลัมน์ ณ ตอนกด — เปลี่ยนตัวเลือกแล้วยังไม่กดไม่กระทบตาราง)
  List<Map<String, dynamic>> _rows = [];
  String _runRow = 'customer', _runCol = 'none', _runCond = '';
  Map<String, String> _runParams = {};
  bool _bySp = false;
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ar.dispose();
    _im.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await Future.wait([ArFilter.loadLookups(), ImFilter.loadLookups()]);
      if (_btList.isEmpty) {
        try {
          _btList = [
            for (final b in await BusinessTypeService().fetchRows())
              if (b.id != null) ArLookup(b.id!, b.businessTypeCode, b.businessTypeNameThai, b.businessTypeNameEng)
          ];
        } catch (_) {}
      }
      if (_trList.isEmpty) {
        try {
          _trList = [
            for (final t in await SalesTerritoryService().fetchRows())
              if (t.id != null) ArLookup(t.id!, t.territoryCode, t.territoryNameThai, t.territoryNameEng ?? '')
          ];
        } catch (_) {}
      }
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Map<String, String> _params() => {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        ..._ar.params(),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_bt.isNotEmpty) 'business_type_ids': _bt.join(','),
        if (_tr.isNotEmpty) 'territory_ids': _tr.join(','),
        'sources': [if (_srcIm) 'IM', if (_srcAr) 'AR', if (_srcShip) 'IM_SHIP'].join(','),
        if (!_free) 'include_free': '0',
      };

  String _lookupLabel(String th, String en, List<ArLookup> list, Set<int> sel, bool e) => sel.isEmpty ? '' : '${e ? en : th}: ${list.where((x) => sel.contains(x.id)).map((x) => x.code).join(', ')}';

  Future<void> _generate() async {
    if (!_srcIm && !_srcAr && !_srcShip) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_isEnglish ? 'Choose at least one data source' : 'เลือกแหล่งข้อมูลอย่างน้อย 1 แหล่ง'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final p = _params();
      final j = await soGet('sales_analysis', {...p, 'row_dim': _rowDim, 'col_dim': _colDim});
      if (!mounted) return;
      final e = _isEnglish;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _bySp = j['by_salesperson'] == true;
        _runRow = _rowDim;
        _runCol = _colDim;
        _runParams = p;
        _generated = true;
        _runCond = [
          '${e ? 'Date' : 'วันที่'} ${arDmy.format(_from)} - ${arDmy.format(_to)}',
          '${e ? 'Rows' : 'แถว'}: ${_dimName(_rowDim, e)}${_colDim == 'none' ? '' : ' × ${_colName(_colDim, e)}'}',
          _ar.label(e, currency: false),
          _lookupLabel('ประเภทธุรกิจ', 'Business type', _btList, _bt, e),
          _lookupLabel('เขตการขาย', 'Territory', _trList, _tr, e),
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          if (!(_srcIm && _srcAr) || _srcShip)
            '${e ? 'Source' : 'แหล่งข้อมูล'}: ${[
              if (_srcIm) e ? 'stock sales' : 'ขายสินค้า',
              if (_srcAr) e ? 'AR invoices' : 'ใบแจ้งหนี้ AR',
              if (_srcShip) e ? 'shipped not invoiced' : 'ส่งของยังไม่วางบิล',
            ].join(', ')}',
          if (!_free) e ? 'excl. free goods' : 'ไม่รวมของแถม',
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {
        'ar': _ar.toPreset(),
        'im': _im.toPreset(),
        'wh': _wh.toList(),
        'bt': _bt.toList(),
        'tr': _tr.toList(),
        'r': _rowDim,
        'c': _colDim,
        'm': _measure,
        'src': [_srcIm, _srcAr, _srcShip],
        'free': _free,
      };
  void _applyPreset(Map<String, dynamic> p) {
    Set<int> ints(Object? v) => {...((v as List?) ?? const []).map((x) => (x as num).toInt())};
    setState(() {
      if (p['ar'] is Map) _ar.applyPreset(Map<String, dynamic>.from(p['ar'] as Map));
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(ints(p['wh']));
      _bt
        ..clear()
        ..addAll(ints(p['bt']));
      _tr
        ..clear()
        ..addAll(ints(p['tr']));
      _rowDim = _rowDims.contains(p['r']) ? '${p['r']}' : 'customer';
      _colDim = '${p['c'] ?? 'none'}';
      _measure = '${p['m'] ?? 'net'}';
      final src = (p['src'] as List?) ?? const [true, true, false];
      _srcIm = src.isNotEmpty && src[0] == true;
      _srcAr = src.length > 1 && src[1] == true;
      _srcShip = src.length > 2 && src[2] == true;
      _free = p['free'] != false;
    });
    _generate();
  }

  Widget _chips(List<ArLookup> list, Set<int> sel, bool e) => list.isEmpty
      ? Text(e ? '(none set up)' : '(ยังไม่ได้ตั้งค่า)', style: const TextStyle(fontSize: 12, color: ImKit.ink3))
      : Wrap(spacing: 6, runSpacing: 6, children: [
          for (final x in list) ReportChip(x.label(e), sel.contains(x.id), () => setState(() => sel.contains(x.id) ? sel.remove(x.id) : sel.add(x.id))),
        ]);

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Sales date (invoice / credit note date)' : 'วันที่ขาย (วันที่ใบแจ้งหนี้ / ใบลดหนี้)',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
        ArFilterCard(filter: _ar, no: 2, isEnglish: e, onChanged: () => setState(() {}), showCurrency: false, salespersonLabel: e ? 'Salesperson (by share of the document)' : 'พนักงานขาย (ตามสัดส่วนในเอกสาร)'),
        ReportFilterCard(no: 3, title: e ? 'Customer classification' : 'จำแนกลูกค้า', color: ImKit.gParty, children: [
          ReportLabel(e ? 'Business type' : 'ประเภทธุรกิจ'),
          _chips(_btList, _bt, e),
          ReportLabel(e ? 'Sales territory (includes sub-territories)' : 'เขตการขาย (รวมเขตย่อย)'),
          _chips(_trList, _tr, e),
        ]),
        ImItemFilterCard(filter: _im, no: 4, isEnglish: e, onChanged: () => setState(() {}), showCosting: false),
        PoWarehouseCard(no: 5, isEnglish: e, selected: _wh, onChanged: () => setState(() {}), label: e ? 'Warehouse (stock sales only)' : 'คลัง (เฉพาะขายสินค้า)'),
        ReportFilterCard(no: 6, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Rows by' : 'แถวตาม'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in _rowDims) ReportChip(_dimName(d, e), _rowDim == d, () => setState(() => _rowDim = d)),
          ]),
          ReportLabel(e ? 'Columns by' : 'คอลัมน์ตาม'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in const ['none', 'month', 'quarter', 'year', 'doc_type', 'branch']) ReportChip(_colName(d, e), _colDim == d, () => setState(() => _colDim = d)),
          ]),
          ReportLabel(e ? 'Data sources' : 'แหล่งข้อมูล'),
          ReportCheck(e ? 'Stock sales (IM, with cost)' : 'ขายสินค้า (IM มีต้นทุน)', _srcIm, (v) => setState(() => _srcIm = v)),
          ReportCheck(e ? 'AR invoices / notes entered in AR' : 'ใบแจ้งหนี้/เพิ่มหนี้/ลดหนี้ที่บันทึกใน AR', _srcAr, (v) => setState(() => _srcAr = v), hint: e ? 'services and billing of delivery notes — no cost' : 'งานบริการ และวางบิลจากใบส่งของ — ไม่มีต้นทุน'),
          ReportCheck(e ? 'Shipped, not yet invoiced (cost only)' : 'ส่งของแล้วยังไม่วางบิล (มีแต่ต้นทุน)', _srcShip, (v) => setState(() => _srcShip = v), hint: e ? 'tick to match cost of sales in GL' : 'เลือกเมื่อต้องการให้ต้นทุนตรงกับต้นทุนขายใน GL'),
          ReportCheck(e ? 'Include free goods' : 'รวมของแถม', _free, (v) => setState(() => _free = v)),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_sales_analysis', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Sales Analysis' : 'วิเคราะห์การขาย'));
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
                  body: !_generated ? Center(child: Text(e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2))) : _result(e, title, menu?.canPrint ?? true, menu?.canExport ?? true),
                ),
    );
  }

  String _rowLabel(Map<String, dynamic> r, bool e) {
    if (r['rk'] == null) return e ? '(not specified)' : '(ไม่ระบุ)';
    final code = '${r['rcode'] ?? ''}'.trim();
    final th = '${r['rname'] ?? ''}'.trim(), en = '${r['rname_en'] ?? ''}'.trim();
    final name = e && en.isNotEmpty ? en : th;
    if (_runRow == 'month') return code;
    return code.isEmpty ? name : (name.isEmpty || name == code ? code : '$code  $name');
  }

  Widget _toolbar(bool e) => Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (_runCol != 'none') ...[
          Text(e ? 'Show:' : 'แสดง:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
          for (final m in const ['net', 'qty', 'gp', 'gp_pct', 'gross', 'docs'])
            ReportChip(
                _measureName(m, e),
                _measure == m,
                () => setState(() {
                      _measure = m;
                      _version++;
                    })),
          const SizedBox(width: 12),
        ],
        Text(e ? 'Sort:' : 'เรียง:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
        ReportChip(
            e ? 'Highest first' : 'มากไปน้อย',
            _sort == 'value',
            () => setState(() {
                  _sort = 'value';
                  _version++;
                })),
        ReportChip(
            e ? 'By code' : 'ตามรหัส',
            _sort == 'code',
            () => setState(() {
                  _sort = 'code';
                  _version++;
                })),
      ]);

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final total = _rows.firstWhere((r) => r['g_row'] == 1 && r['g_col'] == 1, orElse: () => const {});
    final rowTot = [
      for (final r in _rows)
        if (r['g_row'] == 0 && r['g_col'] == 1) r
    ];
    final cols = _runCol == 'none'
        ? <String>[]
        : ([
            for (final r in _rows)
              if (r['g_row'] == 1 && r['g_col'] == 0) '${r['ck'] ?? ''}'
          ]..sort());
    final cells = <String, Map<String, dynamic>>{
      for (final r in _rows)
        if (r['g_row'] == 0 && r['g_col'] == 0) '${r['rk']}\u0001${r['ck']}': r,
    };
    final colTot = {
      for (final r in _rows)
        if (r['g_row'] == 1 && r['g_col'] == 0) '${r['ck']}': r
    };
    final sortM = _runCol == 'none' ? 'net' : (_measure == 'gp_pct' ? 'gp' : _measure);
    rowTot.sort((a, b) => _sort == 'code' ? _rowLabel(a, e).compareTo(_rowLabel(b, e)) : _v(b, sortM).compareTo(_v(a, sortM)));
    if (_runRow == 'month' && _sort == 'code') rowTot.sort((a, b) => '${a['rk']}'.compareTo('${b['rk']}'));

    final tNet = arNum(total['net']), tCost = arNum(total['cost']);
    final tGp = tNet - tCost;
    final rows = <ArRow>[];
    final List<ArCol> arCols;
    if (_runCol == 'none') {
      arCols = [
        ArCol(_dimName(_runRow, e), 9),
        ArCol(e ? 'Qty (base unit)' : 'จำนวน (หน่วยหลัก)', 2.8, fmt: ArFmt.qty),
        ArCol(e ? 'Gross' : 'ก่อนส่วนลด', 3.3, fmt: ArFmt.money),
        ArCol(e ? 'Discount' : 'ส่วนลด', 2.8, fmt: ArFmt.money),
        ArCol('${e ? 'Net sales' : 'ยอดขายสุทธิ'} $base', 3.4, fmt: ArFmt.money),
        ArCol(e ? 'Cost' : 'ต้นทุน', 3.2, fmt: ArFmt.money),
        ArCol(e ? 'Gross profit' : 'กำไรขั้นต้น', 3.2, fmt: ArFmt.money),
        const ArCol('GP %', 2, fmt: ArFmt.pct),
        ArCol(e ? '% of sales' : '% ของยอดขาย', 2.2, fmt: ArFmt.pct),
        ArCol(e ? 'Docs' : 'เอกสาร', 1.8, fmt: ArFmt.int),
        ArCol(e ? 'Customers' : 'ลูกค้า', 1.8, fmt: ArFmt.int),
      ];
      List<Object?> line(String label, Map<String, dynamic> r) {
        final net = arNum(r['net']), cost = arNum(r['cost']);
        return [
          label,
          arNum(r['qty']),
          arNum(r['gross']),
          arNum(r['discount']),
          net,
          cost,
          net - cost,
          net.abs() < 0.005 ? null : (net - cost) / net * 100,
          tNet.abs() < 0.005 ? null : net / tNet * 100,
          arNum(r['docs']),
          arNum(r['customers']),
        ];
      }

      for (final r in rowTot) {
        final gp = arNum(r['net']) - arNum(r['cost']);
        rows.add(ArRow(ArRowKind.detail, line(_rowLabel(r, e), r), customerCode: 'K:${r['rk'] ?? ''}', customerName: _rowLabel(r, e), color: gp < 0 ? ImKit.red : null));
      }
      rows.add(ArRow(ArRowKind.total, line(e ? 'Grand total' : 'รวมทั้งสิ้น', total)));
    } else {
      final m = _measure;
      final fmt = switch (m) { 'qty' => ArFmt.qty, 'gp_pct' => ArFmt.pct, 'docs' => ArFmt.int, _ => ArFmt.money };
      arCols = [
        ArCol(_dimName(_runRow, e), 8),
        for (final c in cols) ArCol(c.isEmpty ? (e ? '(n/a)' : '(ไม่ระบุ)') : c, 2.9, fmt: fmt),
        ArCol(e ? 'Total' : 'รวม', 3.3, fmt: fmt),
      ];
      for (final r in rowTot) {
        rows.add(ArRow(
            ArRowKind.detail,
            [
              _rowLabel(r, e),
              for (final c in cols) cells['${r['rk']}\u0001$c'] == null ? null : _v(cells['${r['rk']}\u0001$c']!, m),
              _v(r, m),
            ],
            customerCode: 'K:${r['rk'] ?? ''}',
            customerName: _rowLabel(r, e)));
      }
      rows.add(ArRow(ArRowKind.total, [
        e ? 'Grand total' : 'รวมทั้งสิ้น',
        for (final c in cols) colTot[c] == null ? null : _v(colTot[c]!, m),
        _v(total, m),
      ]));
    }

    final ret = arNum(total['return_net']), freeCost = arNum(total['free_cost']);
    final docs = arNum(total['docs']).toInt(), custs = arNum(total['customers']).toInt();
    final kpis = [
      ImKpi(e ? 'Net sales' : 'ยอดขายสุทธิ', '${arMoney.format(tNet)} $base', e ? 'before VAT, after discounts and returns' : 'ก่อน VAT หลังหักส่วนลดและรับคืน'),
      ImKpi(e ? 'Gross profit' : 'กำไรขั้นต้น', arMoney.format(tGp), tNet.abs() < 0.005 ? '' : '${(tGp / tNet * 100).toStringAsFixed(1)}%', warn: tGp < 0),
      ImKpi(e ? 'Documents / customers' : 'เอกสาร / ลูกค้า', '$docs / $custs', docs == 0 ? '' : '${e ? 'avg' : 'เฉลี่ย'} ${arMoney.format((tNet - ret) / docs)} ${e ? 'per doc' : 'ต่อใบ'}'),
      ImKpi(e ? 'Returns / credit notes' : 'รับคืน / ลดหนี้', arMoney.format(-ret), tNet - ret == 0 ? '' : '${(-ret / (tNet - ret) * 100).toStringAsFixed(1)}% ${e ? 'of sales' : 'ของยอดขาย'}', warn: ret < 0),
      ImKpi(e ? 'Free goods (cost)' : 'ของแถม (ต้นทุน)', arMoney.format(freeCost), _free ? (e ? 'included in cost' : 'รวมในต้นทุนแล้ว') : (e ? 'excluded' : 'ไม่รวม')),
    ];
    return ArReportResult(
      key: const ValueKey('sosalesanalysis'),
      kpis: kpis,
      cols: arCols,
      rows: rows,
      title: title,
      fileTh: 'วิเคราะห์การขาย',
      fileEn: 'SalesAnalysis',
      condition: _runCond,
      summary: [
        '${e ? 'net' : 'สุทธิ'} ${arMoney.format(tNet)} $base',
        '${e ? 'GP' : 'กำไรขั้นต้น'} ${arMoney.format(tGp)}',
        if (_runCol != 'none') '${e ? 'cells' : 'ในช่อง'}: ${_measureName(_measure, e)}',
        if (_bySp) e ? 'split by salesperson share' : 'แบ่งยอดตามสัดส่วนพนักงานขาย',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No sales in this period' : 'ไม่มียอดขายในช่วงนี้',
      onCustomer: (code, name) => _showLines(code.replaceFirst('K:', ''), name, e),
    );
  }

  // บรรทัดขายของแถวที่กด — ตัวกรองชุดเดียวกับที่ประมวลผล
  Future<void> _showLines(String key, String label, bool e) async {
    List<Map<String, dynamic>>? lines;
    String? err;
    try {
      final j = await soGet('sales_analysis/lines', {..._runParams, 'drill_dim': _runRow, 'drill_key': key});
      lines = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    } catch (ex) {
      err = ex.toString().replaceFirst('Exception: ', '');
    }
    if (!mounted) return;
    final th = ScreenTheme.of(context);
    String srcName(Map<String, dynamic> r) => switch ('${r['source']}') {
          'IM_SHIP' => e ? 'shipped' : 'ส่งของ',
          'AR' => 'AR',
          _ => 'IM',
        };
    const w = [80.0, 120.0, 46.0, 200.0, 230.0, 80.0, 100.0, 90.0, 100.0, 100.0];
    final heads = [
      e ? 'Date' : 'วันที่',
      e ? 'Document' : 'เอกสาร',
      e ? 'Src' : 'ที่มา',
      e ? 'Customer' : 'ลูกค้า',
      e ? 'Item' : 'สินค้า',
      e ? 'Qty' : 'จำนวน',
      e ? 'Net' : 'สุทธิ',
      e ? 'Discount' : 'ส่วนลด',
      e ? 'Cost' : 'ต้นทุน',
      e ? 'Gross profit' : 'กำไรขั้นต้น',
    ];
    Widget cell(String s, double width, {bool right = false, bool bold = false, Color? color}) => SizedBox(width: width, child: Text(s, textAlign: right ? TextAlign.right : TextAlign.left, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w600 : null, color: color, fontFeatures: right ? const [FontFeature.tabularFigures()] : null)));
    String money(dynamic v) {
      final d = arNum(v);
      return d < 0 ? '(${arMoney.format(-d)})' : arMoney.format(d);
    }

    double sNet = 0, sCost = 0;
    final ls = lines ?? const <Map<String, dynamic>>[];
    for (final r in ls) {
      sNet += arNum(r['net']);
      sCost += arNum(r['cost']);
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        titlePadding: EdgeInsets.zero,
        title: Container(
          color: th.bar,
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(children: [
            Expanded(child: Text('${_dimName(_runRow, e)}: $label', style: const TextStyle(color: Colors.white, fontSize: 15))),
            IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, color: Colors.white)),
          ]),
        ),
        // ขนาดตามจอ (ไม่เกิน 1100 x 640) — เนื้อหาเลื่อนได้ทั้งสองแนว มีแถบเลื่อนให้เห็นเสมอ
        content: SizedBox(
          width: (MediaQuery.sizeOf(ctx).width - 56).clamp(280.0, 1100.0),
          height: (MediaQuery.sizeOf(ctx).height - 140).clamp(200.0, 640.0),
          child: err != null
              ? Center(child: Text(err, style: const TextStyle(color: ImKit.red)))
              : ls.isEmpty
                  ? Center(child: Text(e ? 'No lines' : 'ไม่มีรายการ'))
                  : ReportScroll2D(
                      minWidth: w.fold<double>(0, (a, b) => a + b) + 32,
                      builder: (vc) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Container(
                          color: const Color(0xFFF6F8FA),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Row(children: [for (var i = 0; i < w.length; i++) cell(heads[i], w[i], right: i >= 5, bold: true)]),
                        ),
                        Expanded(
                          child: ListView.builder(
                            controller: vc,
                            padding: const EdgeInsets.only(right: 12),
                            itemCount: ls.length,
                            itemBuilder: (_, i) {
                              final r = ls[i];
                              final net = arNum(r['net']), cost = arNum(r['cost']);
                              final cust = '${r['customer_code'] ?? ''}  ${imName(r, 'customer_name_th', 'customer_name_en', e)}';
                              final item = '${r['item_code'] ?? ''}  ${e && '${r['item_name_en'] ?? ''}'.trim().isNotEmpty ? r['item_name_en'] : r['item_name'] ?? ''}'
                                  '${r['is_free'] == true ? (e ? '  [free]' : '  [แถม]') : ''}';
                              final doc = '${r['doc_no'] ?? ''}${r['ar_doc_no'] != null && r['ar_doc_no'] != r['doc_no'] ? ' / ${r['ar_doc_no']}' : ''}';
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: ImKit.line))),
                                child: Row(children: [
                                  cell(arDate(r['doc_date']), w[0]),
                                  cell(doc, w[1]),
                                  cell(srcName(r), w[2]),
                                  cell(cust.trim(), w[3]),
                                  cell(item.trim(), w[4]),
                                  cell(arFmt(arNum(r['qty']), const ArCol('', 1, fmt: ArFmt.qty)), w[5], right: true),
                                  cell(money(net), w[6], right: true),
                                  cell(arNum(r['discount']) == 0 ? '' : money(r['discount']), w[7], right: true),
                                  cell(money(cost), w[8], right: true),
                                  cell(money(net - cost), w[9], right: true, color: net - cost < 0 ? ImKit.red : null),
                                ]),
                              );
                            },
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: const BoxDecoration(border: Border(top: BorderSide(color: ImKit.ink3))),
                          child: Row(children: [
                            cell('${e ? 'Total' : 'รวม'} ${ls.length} ${e ? 'lines' : 'บรรทัด'}${ls.length >= 2000 ? (e ? ' (first 2,000)' : ' (แสดง 2,000 บรรทัดแรก)') : ''}', w[0] + w[1] + w[2] + w[3] + w[4] + w[5], bold: true),
                            cell(money(sNet), w[6], right: true, bold: true),
                            cell('', w[7]),
                            cell(money(sCost), w[8], right: true, bold: true),
                            cell(money(sNet - sCost), w[9], right: true, bold: true),
                          ]),
                        ),
                        const SizedBox(height: 12), // เว้นที่ให้แถบเลื่อนแนวนอน
                      ]),
                    ),
        ),
      ),
    );
  }
}
