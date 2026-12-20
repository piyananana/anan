// lib/so/screens/so_sales_yoy_screen.dart — เทียบยอดขายปีนี้กับปีก่อน (ช่วงวันที่เดียวกัน) บนชุดรายงานกลาง
// (user 2026-12-19 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 1 รายงานที่ 3; ข้อมูลจาก v_sales_line ชุดเดียวกับรายงานตารางไขว้)
//   ซ้าย: ช่วงวันที่ปีนี้ (ปีก่อน = วันที่เดียวกันย้อน 1 ปี) · ลูกค้า · ประเภทธุรกิจ/เขตการขาย · สินค้า · คลัง · แถวตาม/แหล่งข้อมูล
//   ขวา: ตัวเลขสรุป + กราฟแท่งรายเดือน ปีก่อน/ปีนี้ + ตาราง แถว × ปีก่อน · ปีนี้ · ผลต่าง · % เปลี่ยนแปลง · ส่วนในการเปลี่ยนแปลงรวม · สถานะ
//        สถานะ: ใหม่ (ปีก่อนไม่มียอด) / หายไป (ปีนี้ไม่มียอด) / โต / ลด — กรองสถานะและเปลี่ยนตัววัดได้โดยไม่ต้องประมวลผลใหม่
//        กดชื่อแถว = บรรทัดขายปีนี้ · กดช่องปีก่อน/ปีนี้ = บรรทัดขายของช่วงนั้น
//   backend: GET /so/sales_analysis 4 ครั้ง (แถว × 2 ช่วง, เดือน × 2 ช่วง) และ /so/sales_analysis/lines — ไม่มี API แยก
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

const _rowDims = ['customer', 'item', 'salesperson', 'category', 'brand', 'customer_group', 'business_type', 'territory', 'province', 'branch', 'warehouse', 'doc_type'];
const _thMonths = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _upBg = Color(0xFFE2F2E5), _downBg = Color(0xFFFBE3E1); // % เปลี่ยนแปลง ≥ +10% / ≤ -10%
const _lastYearBar = Color(0xFFB0BEC5);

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

/// วันที่เดียวกันของปีก่อน (29 ก.พ. → 28 ก.พ.)
DateTime _lastYear(DateTime d) {
  final last = DateTime(d.year - 1, d.month + 1, 0).day;
  return DateTime(d.year - 1, d.month, d.day > last ? last : d.day);
}

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';
String _yearLabel(int y, bool e) => e ? '$y' : '${y + 543}';

/// สถานะของแถว
enum _St { grow, down, newRow, lost, flat }

class SoSalesYoyScreen extends StatefulWidget {
  const SoSalesYoyScreen({super.key});
  @override
  State<SoSalesYoyScreen> createState() => _State();
}

class _Line {
  final String? rk;
  final String label;
  final double last, cur;
  _Line(this.rk, this.label, this.last, this.cur);
  double get diff => cur - last;
  double? get pct => last.abs() < 0.005 ? null : diff / last.abs() * 100;
  _St get st {
    final l = last.abs() >= 0.005, c = cur.abs() >= 0.005;
    if (!l && c) return _St.newRow;
    if (l && !c) return _St.lost;
    if (diff.abs() < 0.005) return _St.flat;
    return diff > 0 ? _St.grow : _St.down;
  }
}

class _State extends State<SoSalesYoyScreen> {
  final _ar = ArFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {}, _tr = {};
  static List<ArLookup> _btList = [], _trList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, 1, 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _rowDim = 'customer', _measure = 'net', _sort = 'diff_down', _status = 'all';
  bool _srcIm = true, _srcAr = true, _srcShip = false, _free = true;

  // ผลที่ประมวลผลแล้ว
  List<Map<String, dynamic>> _cur = [], _prev = [], _curM = [], _prevM = [];
  DateTime _runFrom = DateTime.now(), _runTo = DateTime.now();
  String _runRow = 'customer', _runCond = '';
  Map<String, String> _runParams = {};
  bool _bySp = false;
  int _version = 0;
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

  /// ตัวกรองร่วม (ไม่รวมช่วงวันที่)
  Map<String, String> _params() => {
        ..._ar.params(),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_bt.isNotEmpty) 'business_type_ids': _bt.join(','),
        if (_tr.isNotEmpty) 'territory_ids': _tr.join(','),
        'sources': [if (_srcIm) 'IM', if (_srcAr) 'AR', if (_srcShip) 'IM_SHIP'].join(','),
        if (!_free) 'include_free': '0',
      };

  Map<String, String> _range(DateTime a, DateTime b) => {'date_from': arYmd.format(a), 'date_to': arYmd.format(b)};

  String _lookupLabel(String th, String en, List<ArLookup> list, Set<int> sel, bool e) => sel.isEmpty ? '' : '${e ? en : th}: ${list.where((x) => sel.contains(x.id)).map((x) => x.code).join(', ')}';

  Future<void> _generate() async {
    final e = _isEnglish;
    if (!_srcIm && !_srcAr && !_srcShip) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Choose at least one data source' : 'เลือกแหล่งข้อมูลอย่างน้อย 1 แหล่ง'), backgroundColor: Colors.red));
      return;
    }
    if (_to.isBefore(_from) || _to.difference(_from).inDays > 366) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'The period must be 1 day to 1 year' : 'ช่วงวันที่ต้องไม่เกิน 1 ปี และวันที่เริ่มต้องไม่เกินวันที่สิ้นสุด'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final p = _params();
      final cur = _range(_from, _to), prev = _range(_lastYear(_from), _lastYear(_to));
      List<Map<String, dynamic>> rowsOf(dynamic j) => [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      final res = await Future.wait([
        soGet('sales_analysis', {...p, ...cur, 'row_dim': _rowDim, 'col_dim': 'none'}),
        soGet('sales_analysis', {...p, ...prev, 'row_dim': _rowDim, 'col_dim': 'none'}),
        soGet('sales_analysis', {...p, ...cur, 'row_dim': 'month', 'col_dim': 'none'}),
        soGet('sales_analysis', {...p, ...prev, 'row_dim': 'month', 'col_dim': 'none'}),
      ]);
      if (!mounted) return;
      setState(() {
        _cur = rowsOf(res[0]);
        _prev = rowsOf(res[1]);
        _curM = rowsOf(res[2]);
        _prevM = rowsOf(res[3]);
        _bySp = res[0]['by_salesperson'] == true;
        _runFrom = _from;
        _runTo = _to;
        _runRow = _rowDim;
        _runParams = p;
        _generated = true;
        _runCond = [
          '${e ? 'This year' : 'ปีนี้'} ${_ymd(_from, e)} - ${_ymd(_to, e)}  ${e ? 'vs' : 'เทียบ'}  ${_ymd(_lastYear(_from), e)} - ${_ymd(_lastYear(_to), e)}',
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
      _sort = const ['diff_down', 'diff_up', 'cur', 'code'].contains(p['s']) ? '${p['s']}' : 'diff_down';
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

  Widget _periodCard(bool e) {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final q = ((n.month - 1) ~/ 3) * 3 + 1;
    final presets = <(String, DateTime, DateTime)>[
      (e ? 'Year to date' : 'ต้นปีถึงวันนี้', DateTime(n.year, 1, 1), today),
      (e ? 'Month to date' : 'ต้นเดือนถึงวันนี้', DateTime(n.year, n.month, 1), today),
      (e ? 'Last month' : 'เดือนก่อน', DateTime(n.year, n.month - 1, 1), DateTime(n.year, n.month, 0)),
      (e ? 'This quarter' : 'ไตรมาสนี้', DateTime(n.year, q, 1), DateTime(n.year, q + 3, 0)),
      (e ? 'Last full year' : 'ทั้งปีก่อน', DateTime(n.year - 1, 1, 1), DateTime(n.year - 1, 12, 31)),
    ];
    return ReportFilterCard(no: 1, title: e ? 'Period' : 'ช่วงเวลา', color: ImKit.gDoc, children: [
      ReportLabel(e ? 'This year (invoice / credit note date)' : 'ปีนี้ (วันที่ใบแจ้งหนี้ / ใบลดหนี้)'),
      Row(children: [
        Expanded(child: ArDateField(e ? 'From' : 'ตั้งแต่', _from, (d) => setState(() => _from = d ?? _from))),
        const SizedBox(width: 6),
        Expanded(child: ArDateField(e ? 'To' : 'ถึง', _to, (d) => setState(() => _to = d ?? _to))),
      ]),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final p in presets)
          ReportChip(
              p.$1,
              _from == p.$2 && _to == p.$3,
              () => setState(() {
                    _from = p.$2;
                    _to = p.$3;
                  })),
      ]),
      Text('${e ? 'Compared with' : 'เทียบกับ'} ${_ymd(_lastYear(_from), e)} - ${_ymd(_lastYear(_to), e)}', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
    ]);
  }

  List<Widget> _filters(bool e) => [
        _periodCard(e),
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
          ReportPresetBar(reportKey: 'so_sales_yoy', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Sales: This Year vs Last Year' : 'เทียบยอดขายปีนี้กับปีก่อน'));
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

  String _stName(_St s, bool e) => switch (s) {
        _St.newRow => e ? 'New' : 'ใหม่',
        _St.lost => e ? 'Lost' : 'หายไป',
        _St.grow => e ? 'Up' : 'โต',
        _St.down => e ? 'Down' : 'ลด',
        _St.flat => e ? 'Same' : 'เท่าเดิม',
      };

  String _fv(double v) => _measure == 'qty' ? arFmt(v, const ArCol('', 1, fmt: ArFmt.qty)) : arMoney.format(v);

  Widget _toolbar(bool e, List<String> mLabels, List<double> mPrev, List<double> mCur, Color bar, Map<_St, int> counts) {
    Widget legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
        ]);
    void set(VoidCallback f) => setState(() {
          f();
          _version++;
        });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 14, children: [
            legend(_lastYearBar, '${e ? 'Last year' : 'ปีก่อน'} ${_yearLabel(_runFrom.year - 1, e)}'),
            legend(bar, '${e ? 'This year' : 'ปีนี้'} ${_yearLabel(_runFrom.year, e)}'),
          ]),
          const SizedBox(height: 6),
          _PairBars(labels: mLabels, prev: mPrev, cur: mCur, color: bar, fmt: _fv, prevName: e ? 'Last year' : 'ปีก่อน', curName: e ? 'This year' : 'ปีนี้'),
        ]),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Show:' : 'แสดง:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
        for (final m in const ['net', 'qty', 'gp']) ReportChip(_measureName(m, e), _measure == m, () => set(() => _measure = m)),
        const SizedBox(width: 12),
        Text(e ? 'Sort:' : 'เรียง:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
        for (final s in const ['diff_down', 'diff_up', 'cur', 'code'])
          ReportChip(
              switch (s) {
                'diff_up' => e ? 'Biggest gain' : 'เพิ่มขึ้นมากก่อน',
                'cur' => e ? 'This year highest' : 'ยอดปีนี้มากไปน้อย',
                'code' => e ? 'By code' : 'ตามรหัส',
                _ => e ? 'Biggest drop' : 'ลดลงมากก่อน',
              },
              _sort == s,
              () => set(() => _sort = s)),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Status:' : 'สถานะ:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
        ReportChip('${e ? 'All' : 'ทั้งหมด'} (${counts.values.fold<int>(0, (a, b) => a + b)})', _status == 'all', () => set(() => _status = 'all')),
        for (final s in const [_St.grow, _St.down, _St.newRow, _St.lost]) ReportChip('${_stName(s, e)} (${counts[s] ?? 0})', _status == s.name, () => set(() => _status = s.name)),
        const SizedBox(width: 12),
        legend(_upBg, e ? 'up 10% or more' : 'เพิ่ม 10% ขึ้นไป'),
        legend(_downBg, e ? 'down 10% or more / lost' : 'ลด 10% ขึ้นไป / หายไป'),
      ]),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final m = _measure;
    // รวมแถวสองช่วงตามคีย์
    final keys = <String?>{};
    final cur = <String?, Map<String, dynamic>>{}, prev = <String?, Map<String, dynamic>>{};
    for (final r in _cur) {
      if (r['g_row'] == 0) cur[r['rk']?.toString()] = r;
    }
    for (final r in _prev) {
      if (r['g_row'] == 0) prev[r['rk']?.toString()] = r;
    }
    keys
      ..addAll(cur.keys)
      ..addAll(prev.keys);
    final all = [for (final k in keys) _Line(k, _rowLabel(cur[k] ?? prev[k]!, e), _v(prev[k], m), _v(cur[k], m))]..removeWhere((l) => l.st == _St.flat && l.cur.abs() < 0.005);
    final counts = <_St, int>{};
    for (final l in all) {
      counts[l.st] = (counts[l.st] ?? 0) + 1;
    }
    final lines = _status == 'all' ? [...all] : all.where((l) => l.st.name == _status).toList();
    lines.sort((a, b) => switch (_sort) {
          'diff_up' => b.diff.compareTo(a.diff),
          'cur' => b.cur.compareTo(a.cur),
          'code' => a.label.compareTo(b.label),
          _ => a.diff.compareTo(b.diff),
        });
    final tCur = _cur.firstWhere((r) => r['g_row'] == 1, orElse: () => const {}), tPrev = _prev.firstWhere((r) => r['g_row'] == 1, orElse: () => const {});
    final tot = _Line(null, e ? 'Grand total' : 'รวมทั้งสิ้น', _v(tPrev, m), _v(tCur, m));
    final shown = _Line(null, e ? 'Total of rows shown' : 'รวมแถวที่แสดง', lines.fold(0.0, (a, l) => a + l.last), lines.fold(0.0, (a, l) => a + l.cur));

    // รายเดือน: เดือนของช่วงปีนี้ เทียบเดือนเดียวกันของปีก่อน
    final months = <DateTime>[];
    for (var d = DateTime(_runFrom.year, _runFrom.month, 1); !d.isAfter(_runTo); d = DateTime(d.year, d.month + 1, 1)) {
      months.add(d);
    }
    String ym(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
    final cm = {for (final r in _curM) '${r['rk']}': r}, pm = {for (final r in _prevM) '${r['rk']}': r};
    final mLabels = [for (final d in months) e ? _enMonths[d.month - 1] : _thMonths[d.month - 1]];
    final mCur = [for (final d in months) _v(cm[ym(d)], m)];
    final mPrev = [for (final d in months) _v(pm[ym(DateTime(d.year - 1, d.month, 1))], m)];

    final fmt = m == 'qty' ? ArFmt.qty : ArFmt.money;
    final yPrev = _yearLabel(_runFrom.year - 1, e), yCur = _yearLabel(_runFrom.year, e);
    final cols = [
      ArCol(salesDimName(_runRow, e), 9),
      ArCol('${e ? 'Last year' : 'ปีก่อน'} $yPrev', 3.2, fmt: fmt),
      ArCol('${e ? 'This year' : 'ปีนี้'} $yCur', 3.2, fmt: fmt),
      ArCol(e ? 'Change' : 'ผลต่าง', 3.2, fmt: fmt),
      ArCol(e ? '% change' : '% เปลี่ยนแปลง', 2.2, fmt: ArFmt.pct),
      ArCol(e ? 'Share of total change' : 'ส่วนในผลต่างรวม', 2.4, fmt: ArFmt.pct),
      ArCol(e ? 'Status' : 'สถานะ', 1.8),
    ];
    final totDiff = tot.diff;
    List<Object?> cellsOf(_Line l, {bool status = true}) => [
          l.label,
          l.last,
          l.cur,
          l.diff,
          l.pct,
          totDiff.abs() < 0.005 ? null : l.diff / totDiff.abs() * 100,
          status ? _stName(l.st, e) : '',
        ];
    final rows = <ArRow>[
      for (final l in lines) ArRow(ArRowKind.detail, cellsOf(l), customerCode: 'K:${l.rk ?? ''}', customerName: l.label),
      if (lines.isNotEmpty && _status != 'all') ArRow(ArRowKind.sub, cellsOf(shown, status: false)),
      if (lines.isNotEmpty) ArRow(ArRowKind.total, cellsOf(tot, status: false)),
    ];
    _shown = [...lines, if (lines.isNotEmpty && _status != 'all') null, if (lines.isNotEmpty) null];

    final tNet = arNum(tCur['net']), pNet = arNum(tPrev['net']);
    final custCur = arNum(tCur['customers']).toInt(), custPrev = arNum(tPrev['customers']).toInt();
    final newSum = all.where((l) => l.st == _St.newRow).fold(0.0, (a, l) => a + l.cur), lostSum = all.where((l) => l.st == _St.lost).fold(0.0, (a, l) => a + l.last);
    String pctTxt(double? p) => p == null ? '-' : '${p >= 0 ? '+' : ''}${p.toStringAsFixed(1)}%';
    final kpis = [
      ImKpi('${_measureName(m, e)} ${e ? 'this year' : 'ปีนี้'}', m == 'qty' ? _fv(tot.cur) : '${_fv(tot.cur)} $base', '${e ? 'last year' : 'ปีก่อน'} ${_fv(tot.last)}'),
      ImKpi(e ? 'Change' : 'ผลต่าง', '${tot.diff >= 0 ? '+' : ''}${_fv(tot.diff)}', pctTxt(tot.pct), warn: tot.diff < 0),
      ImKpi(e ? 'New ${salesDimName(_runRow, e).toLowerCase()}' : '${salesDimName(_runRow, e)}ใหม่', '${counts[_St.newRow] ?? 0}', '+${_fv(newSum)}'),
      ImKpi(e ? 'Lost ${salesDimName(_runRow, e).toLowerCase()}' : '${salesDimName(_runRow, e)}ที่หายไป', '${counts[_St.lost] ?? 0}', '-${_fv(lostSum)}', warn: (counts[_St.lost] ?? 0) > 0),
      ImKpi(e ? 'Customers buying' : 'ลูกค้าที่ซื้อ', '$custCur', '${e ? 'last year' : 'ปีก่อน'} $custPrev${m == 'net' ? '' : ' · ${e ? 'net' : 'สุทธิ'} ${pctTxt(pNet.abs() < 0.005 ? null : (tNet - pNet) / pNet.abs() * 100)}'}'),
    ];

    return ArReportResult(
      key: const ValueKey('sosalesyoy'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'เทียบยอดขายปีก่อน',
      fileEn: 'SalesYoY',
      condition: _runCond,
      summary: [
        '${_measureName(m, e)} $yCur ${_fv(tot.cur)} ${e ? 'vs' : 'เทียบ'} $yPrev ${_fv(tot.last)}',
        '${e ? 'change' : 'ผลต่าง'} ${tot.diff >= 0 ? '+' : ''}${_fv(tot.diff)} (${pctTxt(tot.pct)})',
        if (_status != 'all') '${e ? 'status' : 'สถานะ'}: ${_stName(_St.values.byName(_status), e)}',
        if (_bySp) e ? 'split by salesperson share' : 'แบ่งยอดตามสัดส่วนพนักงานขาย',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, mLabels, mPrev, mCur, ScreenTheme.of(context).bar, counts),
      emptyText: e ? 'No sales in either period' : 'ไม่มียอดขายในทั้งสองช่วง',
      cellBg: (ri, ci) {
        if (ci != 4 || ri >= _shown.length) return null;
        final l = _shown[ri];
        if (l == null) return null;
        if (l.st == _St.lost) return _downBg;
        final p = l.pct;
        if (p == null) return null;
        return p >= 10 ? _upBg : (p <= -10 ? _downBg : null);
      },
      onCell: (ri, ci) {
        if (ri >= _shown.length || _shown[ri] == null) return;
        _drill(_shown[ri]!, e, lastYear: ci == 1);
      },
      onCustomer: (code, name) {
        final l = lines.firstWhere((x) => 'K:${x.rk ?? ''}' == code, orElse: () => _Line(code.replaceFirst('K:', ''), name, 0, 0));
        _drill(l, e, lastYear: false);
      },
    );
  }

  void _drill(_Line l, bool e, {required bool lastYear}) {
    final a = lastYear ? _lastYear(_runFrom) : _runFrom, b = lastYear ? _lastYear(_runTo) : _runTo;
    showSalesLines(context, params: {..._runParams, ..._range(a, b), 'drill_dim': _runRow, 'drill_key': l.rk ?? ''}, title: '${salesDimName(_runRow, e)}: ${l.label}  ·  ${_ymd(a, e)} - ${_ymd(b, e)}', isEnglish: e);
  }
}

/// กราฟแท่งคู่รายเดือน ปีก่อน (เทา) / ปีนี้ (สีธีม) — ชี้กลุ่มแท่งเพื่อดูค่า
class _PairBars extends StatelessWidget {
  final List<String> labels;
  final List<double> prev, cur;
  final Color color;
  final String Function(double) fmt;
  final String prevName, curName;
  const _PairBars({required this.labels, required this.prev, required this.cur, required this.color, required this.fmt, required this.prevName, required this.curName});

  @override
  Widget build(BuildContext context) {
    final maxV = [...prev, ...cur].fold<double>(0, (a, b) => b.abs() > a ? b.abs() : a);
    const h = 80.0;
    Widget bar(double v, Color c) => Expanded(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 1),
              height: maxV <= 0 ? 0 : (v.abs() / maxV * h).clamp(v == 0 ? 0.0 : 2.0, h),
              decoration: BoxDecoration(color: v < 0 ? const Color(0xFFE4A9A3) : c, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
            ),
          ),
        );
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (var i = 0; i < labels.length; i++)
        Expanded(
          child: Tooltip(
            message: '${labels[i]}\n$prevName: ${fmt(prev[i])}\n$curName: ${fmt(cur[i])}',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(height: h, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [bar(prev[i], _lastYearBar), bar(cur[i], color)])),
                Container(height: 1, color: ImKit.ink3),
                const SizedBox(height: 3),
                Text(labels[i], maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 10.5, color: ImKit.ink2)),
              ]),
            ),
          ),
        ),
    ]);
  }
}
