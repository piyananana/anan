// lib/so/screens/so_sales_monthly_screen.dart — ยอดขายรายเดือน 12 เดือน บนชุดรายงานกลาง
// (user 2026-12-18 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 1 รายงานที่ 2; ข้อมูลจาก v_sales_line ชุดเดียวกับรายงานตารางไขว้)
//   ซ้าย: เดือนสุดท้าย (12 เดือนย้อนหลังถึงเดือนนี้) · ลูกค้า · ประเภทธุรกิจ/เขตการขาย · สินค้า · คลัง · แถวตาม/ตัววัด/แหล่งข้อมูล
//   ขวา: ตัวเลขสรุป + กราฟแท่งยอดรวมรายเดือน + ตาราง แถว × 12 เดือน · รวม · เฉลี่ยต่อเดือน · เดือนที่มียอด · 3 เดือนล่าสุดเทียบค่าเฉลี่ย
//        ช่องที่ต่ำกว่าครึ่งหนึ่งของค่าเฉลี่ยของแถว (นับตั้งแต่เดือนแรกที่มียอด) ระบายสีแดงอ่อน = "เดือนที่ตก"
//        กดชื่อแถว = บรรทัดขายทั้ง 12 เดือน · กดช่องเดือน = บรรทัดขายของเดือนนั้น
//   backend: GET /so/sales_analysis (col_dim=month) และ /so/sales_analysis/lines — ไม่มี API แยก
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
import '../widgets/so_sales_lines_dialog.dart';

const _rowDims = ['customer', 'item', 'salesperson', 'category', 'brand', 'customer_group', 'business_type', 'territory', 'province', 'branch', 'warehouse'];
const _thMonths = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _dropBg = Color(0xFFFBE3E1); // ช่องที่ต่ำกว่าครึ่งหนึ่งของค่าเฉลี่ย

String _measureName(String m, bool e) => switch (m) {
      'qty' => e ? 'Quantity (base unit)' : 'จำนวน (หน่วยหลัก)',
      'gp' => e ? 'Gross profit' : 'กำไรขั้นต้น',
      _ => e ? 'Net sales' : 'ยอดขายสุทธิ',
    };

double _v(Map<String, dynamic>? r, String m) {
  if (r == null) return 0;
  return switch (m) {
    'qty' => arNum(r['qty']),
    'gp' => arNum(r['net']) - arNum(r['cost']),
    _ => arNum(r['net']),
  };
}

/// ชื่อเดือนสั้น: ไทย = พ.ศ. 2 หลัก, อังกฤษ = ค.ศ. 2 หลัก
String _monthLabel(DateTime m, bool e) => '${e ? _enMonths[m.month - 1] : _thMonths[m.month - 1]} ${((e ? m.year : m.year + 543) % 100).toString().padLeft(2, '0')}';

class SoSalesMonthlyScreen extends StatefulWidget {
  const SoSalesMonthlyScreen({super.key});
  @override
  State<SoSalesMonthlyScreen> createState() => _State();
}

class _Line {
  final String? rk;
  final String label;
  final List<double> m;
  final double total, avg, trend; // trend = % 3 เดือนล่าสุดเทียบค่าเฉลี่ย 12 เดือน (null-safe: 0 เมื่อค่าเฉลี่ย 0)
  final int sold, first; // จำนวนเดือนที่มียอด, index เดือนแรกที่มียอด
  _Line(this.rk, this.label, this.m, this.total, this.avg, this.trend, this.sold, this.first);
}

class _State extends State<SoSalesMonthlyScreen> {
  final _ar = ArFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {}, _tr = {};
  static List<ArLookup> _btList = [], _trList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _end = DateTime(DateTime.now().year, DateTime.now().month, 1); // เดือนสุดท้าย (วันที่ 1)
  String _rowDim = 'customer', _measure = 'net', _sort = 'total';
  bool _srcIm = true, _srcAr = true, _srcShip = false, _free = true, _hideZero = true;

  // ผลที่ประมวลผลแล้ว
  List<Map<String, dynamic>> _rows = [];
  List<DateTime> _months = [];
  String _runRow = 'customer', _runCond = '';
  Map<String, String> _runParams = {};
  bool _bySp = false;
  int _version = 0;

  // แถวในตารางล่าสุด (index ตรงกับ rows ของ ArReportResult) — ใช้ระบายสีและกดดูบรรทัด
  List<_Line?> _shown = [];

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

  DateTime get _start => DateTime(_end.year, _end.month - 11, 1);

  Map<String, String> _params() => {
        'date_from': arYmd.format(_start),
        'date_to': arYmd.format(DateTime(_end.year, _end.month + 1, 0)),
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
      final j = await soGet('sales_analysis', {...p, 'row_dim': _rowDim, 'col_dim': 'month'});
      if (!mounted) return;
      final e = _isEnglish;
      final start = _start;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _bySp = j['by_salesperson'] == true;
        _months = [for (var i = 0; i < 12; i++) DateTime(start.year, start.month + i, 1)];
        _runRow = _rowDim;
        _runParams = p;
        _generated = true;
        _runCond = [
          '${_monthLabel(_months.first, e)} - ${_monthLabel(_months.last, e)}',
          '${e ? 'Rows' : 'แถว'}: ${salesDimName(_rowDim, e)}',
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
        'm': _measure,
        's': _sort,
        'src': [_srcIm, _srcAr, _srcShip],
        'free': _free,
        'hz': _hideZero,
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
      _measure = const ['net', 'qty', 'gp'].contains(p['m']) ? '${p['m']}' : 'net';
      _sort = const ['total', 'code', 'trend'].contains(p['s']) ? '${p['s']}' : 'total';
      final src = (p['src'] as List?) ?? const [true, true, false];
      _srcIm = src.isNotEmpty && src[0] == true;
      _srcAr = src.length > 1 && src[1] == true;
      _srcShip = src.length > 2 && src[2] == true;
      _free = p['free'] != false;
      _hideZero = p['hz'] != false;
    });
    _generate();
  }

  Widget _chips(List<ArLookup> list, Set<int> sel, bool e) => list.isEmpty
      ? Text(e ? '(none set up)' : '(ยังไม่ได้ตั้งค่า)', style: const TextStyle(fontSize: 12, color: ImKit.ink3))
      : Wrap(spacing: 6, runSpacing: 6, children: [
          for (final x in list) ReportChip(x.label(e), sel.contains(x.id), () => setState(() => sel.contains(x.id) ? sel.remove(x.id) : sel.add(x.id))),
        ]);

  Widget _periodCard(bool e) {
    final now = DateTime.now();
    final thisM = DateTime(now.year, now.month, 1);
    final presets = <(String, DateTime)>[
      (e ? 'To this month' : 'ถึงเดือนนี้', thisM),
      (e ? 'To last month' : 'ถึงเดือนก่อน', DateTime(now.year, now.month - 1, 1)),
      (e ? 'This year (Jan-Dec)' : 'ปีนี้ (ม.ค.-ธ.ค.)', DateTime(now.year, 12, 1)),
      (e ? 'Last year (Jan-Dec)' : 'ปีก่อน (ม.ค.-ธ.ค.)', DateTime(now.year - 1, 12, 1)),
    ];
    final years = [for (var y = now.year + 1; y >= now.year - 6; y--) y];
    InputDecoration deco(String l) => InputDecoration(labelText: l, isDense: true, border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10));
    return ReportFilterCard(no: 1, title: e ? 'Period (12 months)' : 'ช่วงเวลา (12 เดือน)', color: ImKit.gDoc, children: [
      ReportLabel(e ? 'Last month of the 12 (by invoice / credit note date)' : 'เดือนสุดท้ายของ 12 เดือน (ตามวันที่ใบแจ้งหนี้ / ใบลดหนี้)'),
      Row(children: [
        Expanded(
          flex: 3,
          child: DropdownButtonFormField<int>(
            value: _end.month,
            isExpanded: true,
            decoration: deco(e ? 'Month' : 'เดือน'),
            items: [for (var m = 1; m <= 12; m++) DropdownMenuItem(value: m, child: Text(e ? _enMonths[m - 1] : _thMonths[m - 1], style: const TextStyle(fontSize: 13)))],
            onChanged: (m) => setState(() => _end = DateTime(_end.year, m ?? _end.month, 1)),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          flex: 3,
          child: DropdownButtonFormField<int>(
            value: years.contains(_end.year) ? _end.year : null,
            isExpanded: true,
            decoration: deco(e ? 'Year' : 'ปี'),
            items: [for (final y in years) DropdownMenuItem(value: y, child: Text(e ? '$y' : '${y + 543}', style: const TextStyle(fontSize: 13)))],
            onChanged: (y) => setState(() => _end = DateTime(y ?? _end.year, _end.month, 1)),
          ),
        ),
      ]),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final p in presets) ReportChip(p.$1, _end == p.$2, () => setState(() => _end = p.$2)),
      ]),
      Text('${e ? 'Covers' : 'ครอบคลุม'} ${_monthLabel(_start, e)} - ${_monthLabel(_end, e)}', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
    ]);
  }

  List<Widget> _filters(bool e) => [
        // key ตามเดือน: DropdownButtonFormField จำค่าแรกไว้ — กดปุ่มลัดแล้วต้องสร้างใหม่
        KeyedSubtree(key: ValueKey('p${_end.year}-${_end.month}'), child: _periodCard(e)),
        ArFilterCard(filter: _ar, no: 2, isEnglish: e, onChanged: () => setState(() {}), showCurrency: false, salespersonLabel: e ? 'Salesperson (by share of the document)' : 'พนักงานขาย (ตามสัดส่วนในเอกสาร)'),
        ReportFilterCard(no: 3, title: e ? 'Customer classification' : 'จำแนกลูกค้า', color: ImKit.gParty, children: [
          ReportLabel(e ? 'Business type' : 'ประเภทธุรกิจ'),
          _chips(_btList, _bt, e),
          ReportLabel(e ? 'Sales territory (includes sub-territories)' : 'เขตการขาย (รวมเขตย่อย)'),
          _chips(_trList, _tr, e),
        ]),
        ImItemFilterCard(filter: _im, no: 4, isEnglish: e, onChanged: () => setState(() {}), showCosting: false, showBrand: true),
        PoWarehouseCard(no: 5, isEnglish: e, selected: _wh, onChanged: () => setState(() {}), label: e ? 'Warehouse (stock sales only)' : 'คลัง (เฉพาะขายสินค้า)'),
        ReportFilterCard(no: 6, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Rows by' : 'แถวตาม'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in _rowDims) ReportChip(salesDimName(d, e), _rowDim == d, () => setState(() => _rowDim = d)),
          ]),
          ReportLabel(e ? 'Data sources' : 'แหล่งข้อมูล'),
          ReportCheck(e ? 'Stock sales (IM, with cost)' : 'ขายสินค้า (IM มีต้นทุน)', _srcIm, (v) => setState(() => _srcIm = v)),
          ReportCheck(e ? 'AR invoices / notes entered in AR' : 'ใบแจ้งหนี้/เพิ่มหนี้/ลดหนี้ที่บันทึกใน AR', _srcAr, (v) => setState(() => _srcAr = v), hint: e ? 'services and billing of delivery notes — no cost' : 'งานบริการ และวางบิลจากใบส่งของ — ไม่มีต้นทุน'),
          ReportCheck(e ? 'Shipped, not yet invoiced (cost only)' : 'ส่งของแล้วยังไม่วางบิล (มีแต่ต้นทุน)', _srcShip, (v) => setState(() => _srcShip = v), hint: e ? 'tick to match cost of sales in GL' : 'เลือกเมื่อต้องการให้ต้นทุนตรงกับต้นทุนขายใน GL'),
          ReportCheck(e ? 'Include free goods' : 'รวมของแถม', _free, (v) => setState(() => _free = v)),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_sales_monthly', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Monthly Sales (12 Months)' : 'ยอดขายรายเดือน 12 เดือน'));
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
    return code.isEmpty ? name : (name.isEmpty || name == code ? code : '$code  $name');
  }

  String _ym(DateTime m) => '${m.year}-${m.month.toString().padLeft(2, '0')}';

  _Line _line(String? rk, String label, List<double> m) {
    final total = m.fold<double>(0, (a, b) => a + b);
    final avg = total / 12;
    final first = m.indexWhere((x) => x.abs() >= 0.005);
    final last3 = (m[9] + m[10] + m[11]) / 3;
    final trend = avg.abs() < 0.005 ? 0.0 : (last3 / avg - 1) * 100;
    return _Line(rk, label, m, total, avg, trend, m.where((x) => x.abs() >= 0.005).length, first < 0 ? 12 : first);
  }

  Widget _toolbar(bool e, List<double> monthTotals, Color bar) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _MonthBars(values: monthTotals, labels: [for (final m in _months) _monthLabel(m, e)], color: bar, fmt: (v) => _measure == 'qty' ? arFmt(v, const ArCol('', 1, fmt: ArFmt.qty)) : arMoney.format(v)),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(e ? 'Show:' : 'แสดง:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
          for (final m in const ['net', 'qty', 'gp'])
            ReportChip(
                _measureName(m, e),
                _measure == m,
                () => setState(() {
                      _measure = m;
                      _version++;
                    })),
          const SizedBox(width: 12),
          Text(e ? 'Sort:' : 'เรียง:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
          for (final s in const ['total', 'trend', 'code'])
            ReportChip(
                switch (s) { 'trend' => e ? 'Biggest drop first' : 'ลดลงมากก่อน', 'code' => e ? 'By code' : 'ตามรหัส', _ => e ? 'Highest total' : 'ยอดรวมมากไปน้อย' },
                _sort == s,
                () => setState(() {
                      _sort = s;
                      _version++;
                    })),
          const SizedBox(width: 12),
          ReportChip(
              e ? 'Hide rows with no sales' : 'ซ่อนแถวที่ไม่มียอด',
              _hideZero,
              () => setState(() {
                    _hideZero = !_hideZero;
                    _version++;
                  })),
          const SizedBox(width: 12),
          Container(width: 14, height: 14, decoration: BoxDecoration(color: _dropBg, border: Border.all(color: const Color(0xFFE4A9A3)), borderRadius: BorderRadius.circular(3))),
          Text(e ? 'below half the row\'s monthly average' : 'ต่ำกว่าครึ่งหนึ่งของค่าเฉลี่ยต่อเดือนของแถว', style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
        ]),
      ]);

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final m = _measure;
    final keys = [for (final d in _months) _ym(d)];
    final cells = <String, Map<String, dynamic>>{
      for (final r in _rows)
        if (r['g_row'] == 0 && r['g_col'] == 0) '${r['rk']}\u0001${r['ck']}': r,
    };
    final colTot = {
      for (final r in _rows)
        if (r['g_row'] == 1 && r['g_col'] == 0) '${r['ck']}': r
    };
    final total = _rows.firstWhere((r) => r['g_row'] == 1 && r['g_col'] == 1, orElse: () => const {});
    final lines = <_Line>[
      for (final r in _rows)
        if (r['g_row'] == 0 && r['g_col'] == 1) _line(r['rk'] == null ? null : '${r['rk']}', _rowLabel(r, e), [for (final k in keys) _v(cells['${r['rk']}\u0001$k'], m)]),
    ];
    if (_hideZero) lines.removeWhere((l) => l.sold == 0);
    lines.sort((a, b) => switch (_sort) {
          'code' => a.label.compareTo(b.label),
          'trend' => a.trend.compareTo(b.trend),
          _ => b.total.compareTo(a.total),
        });
    final tot = _line(null, e ? 'Grand total' : 'รวมทั้งสิ้น', [for (final k in keys) _v(colTot[k], m)]);

    final fmt = m == 'qty' ? ArFmt.qty : ArFmt.money;
    final cols = [
      ArCol(salesDimName(_runRow, e), 8),
      for (final d in _months) ArCol(_monthLabel(d, e), 2.6, fmt: fmt),
      ArCol(e ? 'Total' : 'รวม 12 เดือน', 3.0, fmt: fmt),
      ArCol(e ? 'Avg / month' : 'เฉลี่ย/เดือน', 2.7, fmt: fmt),
      ArCol(e ? 'Months sold' : 'เดือนที่มียอด', 1.9, fmt: ArFmt.int),
      ArCol(e ? 'Last 3 vs avg' : '3 เดือนล่าสุด เทียบเฉลี่ย', 2.4, fmt: ArFmt.pct),
    ];
    List<Object?> cellsOf(_Line l) => [l.label, ...l.m, l.total, l.avg, l.sold, l.avg.abs() < 0.005 ? null : l.trend];
    final rows = <ArRow>[
      for (final l in lines) ArRow(ArRowKind.detail, cellsOf(l), customerCode: 'K:${l.rk ?? ''}', customerName: l.label, color: l.total < 0 ? ImKit.red : null),
      if (lines.isNotEmpty) ArRow(ArRowKind.total, cellsOf(tot)),
    ];
    _shown = [...lines, if (lines.isNotEmpty) null];

    // ตัวเลขสรุป
    final tNet = arNum(total['net']), tCost = arNum(total['cost']);
    final active = [for (var i = 0; i < 12; i++) (i, tot.m[i])];
    final best = active.reduce((a, b) => b.$2 > a.$2 ? b : a);
    final worst = active.where((x) => x.$1 >= tot.first).fold<(int, double)?>(null, (a, b) => a == null || b.$2 < a.$2 ? b : a);
    String fv(double v) => m == 'qty' ? arFmt(v, const ArCol('', 1, fmt: ArFmt.qty)) : arMoney.format(v);
    final declining = lines.where((l) => l.avg > 0.005 && l.trend <= -30).length;
    final kpis = [
      ImKpi('${_measureName(m, e)} ${e ? '12 months' : '12 เดือน'}', m == 'qty' ? fv(tot.total) : '${fv(tot.total)} $base', m == 'net' ? '${e ? 'GP' : 'กำไรขั้นต้น'} ${arMoney.format(tNet - tCost)}' : '${e ? 'net' : 'สุทธิ'} ${arMoney.format(tNet)}'),
      ImKpi(e ? 'Average per month' : 'เฉลี่ยต่อเดือน', fv(tot.avg), '${e ? 'last 3 months' : '3 เดือนล่าสุด'} ${tot.avg.abs() < 0.005 ? '-' : '${tot.trend >= 0 ? '+' : ''}${tot.trend.toStringAsFixed(1)}%'}', warn: tot.trend < -10),
      ImKpi(e ? 'Best month' : 'เดือนที่ขายได้สูงสุด', _monthLabel(_months[best.$1], e), fv(best.$2)),
      ImKpi(e ? 'Lowest month' : 'เดือนที่ขายได้ต่ำสุด', worst == null ? '-' : _monthLabel(_months[worst.$1], e), worst == null ? '' : fv(worst.$2), warn: worst != null && tot.avg > 0 && worst.$2 < tot.avg / 2),
      ImKpi('${salesDimName(_runRow, e)} ${e ? 'with sales' : 'ที่มียอด'}', '${lines.where((l) => l.sold > 0).length}', '${e ? 'down 30%+ in last 3 months' : 'ลดลง 30% ขึ้นไปใน 3 เดือนล่าสุด'}: $declining', warn: declining > 0),
    ];

    return ArReportResult(
      key: const ValueKey('sosalesmonthly'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ยอดขายรายเดือน12เดือน',
      fileEn: 'MonthlySales12',
      condition: _runCond,
      summary: [
        '${_measureName(m, e)} ${fv(tot.total)}${m == 'qty' ? '' : ' $base'}',
        '${e ? 'avg' : 'เฉลี่ย'} ${fv(tot.avg)} ${e ? 'per month' : 'ต่อเดือน'}',
        '${lines.length} ${e ? 'rows' : 'แถว'}',
        if (_bySp) e ? 'split by salesperson share' : 'แบ่งยอดตามสัดส่วนพนักงานขาย',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, tot.m, ScreenTheme.of(context).bar),
      emptyText: e ? 'No sales in these 12 months' : 'ไม่มียอดขายใน 12 เดือนนี้',
      cellBg: (ri, ci) {
        if (ci < 1 || ci > 12 || ri >= _shown.length) return null;
        final l = _shown[ri];
        if (l == null || l.avg <= 0.005 || ci - 1 < l.first) return null;
        return l.m[ci - 1] < l.avg / 2 ? _dropBg : null;
      },
      onCell: (ri, ci) {
        if (ri >= _shown.length || _shown[ri] == null) return;
        final l = _shown[ri]!;
        if (ci >= 1 && ci <= 12) {
          final d = _months[ci - 1];
          _drill(l, e, DateTime(d.year, d.month, 1), DateTime(d.year, d.month + 1, 0), _monthLabel(d, e));
        } else {
          _drill(l, e, null, null, null);
        }
      },
      onCustomer: (code, name) {
        final l = lines.firstWhere((x) => 'K:${x.rk ?? ''}' == code, orElse: () => _line(code.replaceFirst('K:', ''), name, List.filled(12, 0)));
        _drill(l, e, null, null, null);
      },
    );
  }

  void _drill(_Line l, bool e, DateTime? from, DateTime? to, String? monthLabel) {
    showSalesLines(context,
        params: {
          ..._runParams,
          if (from != null) 'date_from': arYmd.format(from),
          if (to != null) 'date_to': arYmd.format(to),
          'drill_dim': _runRow,
          'drill_key': l.rk ?? '',
        },
        title: '${salesDimName(_runRow, e)}: ${l.label}${monthLabel == null ? '' : '  ·  $monthLabel'}',
        isEnglish: e);
  }
}

/// กราฟแท่งยอดรวมรายเดือน (ชุดเดียว สีเดียว) — ชี้แท่งเพื่อดูค่า; ค่าติดลบวาดเป็นแท่งสีแดงอ่อนจากฐาน
class _MonthBars extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  final Color color;
  final String Function(double) fmt;
  const _MonthBars({required this.values, required this.labels, required this.color, required this.fmt});

  @override
  Widget build(BuildContext context) {
    final maxV = values.fold<double>(0, (a, b) => b > a ? b : a);
    final avg = values.fold<double>(0, (a, b) => a + b) / (values.isEmpty ? 1 : values.length);
    const h = 84.0;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: Tooltip(
              message: '${labels[i]}: ${fmt(values[i])}',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    height: h,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        height: maxV <= 0 ? 0 : (values[i].abs() / maxV * h).clamp(values[i] == 0 ? 0.0 : 2.0, h),
                        decoration: BoxDecoration(
                          color: values[i] < 0 ? const Color(0xFFE4A9A3) : (avg > 0 && values[i] < avg / 2 ? color.withOpacity(0.45) : color),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                        ),
                      ),
                    ),
                  ),
                  Container(height: 1, color: ImKit.ink3),
                  const SizedBox(height: 3),
                  Text(labels[i], maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 10.5, color: ImKit.ink2)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}
