// lib/so/screens/so_sales_abc_screen.dart — ABC / Pareto บนชุดรายงานกลาง
// (user 2026-12-19 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 2 รายงานที่ 3)
//   คำถาม: ลูกค้าหรือสินค้ากลุ่มไหนสร้างยอดขาย 80% ควรดูแลใครก่อน
//   ซ้าย: ช่วงวันที่ · ลูกค้า/พนักงานขาย · ประเภทธุรกิจ/เขตการขาย · สินค้า · คลัง · จัดอันดับ (มิติ แหล่งข้อมูล) · เงื่อนไขที่บันทึกไว้
//   ขวา: การ์ดกลุ่ม A/B/C + กราฟสัดส่วนสะสม (Pareto) + ตารางแยกกลุ่ม (ย่อ/ขยายได้)
//        อันดับ · รายการ · ตัววัด · สัดส่วน · สะสม · ยอดสุทธิ · กำไร · % กำไร · เอกสาร
//        ตัววัด (ยอดสุทธิ / กำไรขั้นต้น / จำนวน) และเกณฑ์ A (70/80/90%) B (95/97%) เปลี่ยนได้โดยไม่ต้องประมวลผลใหม่
//        กติกา: เรียงจากมากไปน้อย รายการที่สัดส่วนสะสม "ก่อนเพิ่มตัวเอง" ยังไม่ถึงเกณฑ์ A = A (รายการที่ทำให้ข้ามเกณฑ์นับเป็น A)
//               แถวที่ตัววัดเป็น 0 หรือติดลบ = กลุ่ม "-" ไม่นับในสัดส่วน
//   backend: GET /so/sales_analysis (col_dim=none) — ไม่มี API แยก · กดแถว = บรรทัดขาย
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

const _rowDims = ['customer', 'item', 'category', 'brand', 'customer_group', 'salesperson', 'territory', 'business_type'];
const _classBg = {'A': Color(0xFFE2F2E5), 'B': Color(0xFFFFF1D6), 'C': Color(0xFFF1F3F5)};
const _bandB = Color(0xFFF3F5F6);

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

String _measureName(String m, bool e) => switch (m) {
      'gp' => e ? 'Gross profit' : 'กำไรขั้นต้น',
      'qty' => e ? 'Quantity (base unit)' : 'จำนวน (หน่วยหลัก)',
      _ => e ? 'Net sales' : 'ยอดขายสุทธิ',
    };

class _R {
  final Map<String, dynamic> r;
  final String label;
  _R(this.r, this.label);
  String? get rk => r['rk']?.toString();
  double get net => arNum(r['net']);
  double get cost => arNum(r['cost']);
  double get gp => net - cost;
  double get qty => arNum(r['qty']);
  int get docs => arNum(r['docs']).toInt();
  int get customers => arNum(r['customers']).toInt();
  double v(String m) => switch (m) { 'gp' => gp, 'qty' => qty, _ => net };
  // คำนวณตอนจัดกลุ่ม
  int rank = 0;
  double share = 0, cum = 0;
  String cls = '-';
}

class SoSalesAbcScreen extends StatefulWidget {
  const SoSalesAbcScreen({super.key});
  @override
  State<SoSalesAbcScreen> createState() => _State();
}

class _State extends State<SoSalesAbcScreen> {
  final _ar = ArFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {}, _tr = {};
  static List<ArLookup> _btList = [], _trList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year - 1, DateTime.now().month, DateTime.now().day + 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _rowDim = 'customer', _measure = 'net', _show = 'all';
  int _cutA = 80, _cutB = 95;
  bool _srcIm = true, _srcAr = true, _free = true;

  List<Map<String, dynamic>> _rows = [];
  DateTime _runFrom = DateTime.now(), _runTo = DateTime.now();
  String _runRow = 'customer', _runCond = '';
  Map<String, String> _runParams = {};
  bool _bySp = false;
  int _version = 0;
  List<_R?> _shown = [];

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
        ..._ar.params(),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_bt.isNotEmpty) 'business_type_ids': _bt.join(','),
        if (_tr.isNotEmpty) 'territory_ids': _tr.join(','),
        'sources': [if (_srcIm) 'IM', if (_srcAr) 'AR'].join(','),
        if (!_free) 'include_free': '0',
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
      };

  String _lookupLabel(String th, String en, List<ArLookup> list, Set<int> sel, bool e) => sel.isEmpty ? '' : '${e ? en : th}: ${list.where((x) => sel.contains(x.id)).map((x) => x.code).join(', ')}';

  Future<void> _generate() async {
    final e = _isEnglish;
    if (!_srcIm && !_srcAr) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Choose at least one data source' : 'เลือกแหล่งข้อมูลอย่างน้อย 1 แหล่ง'), backgroundColor: Colors.red));
      return;
    }
    if (_to.isBefore(_from)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'The start date is after the end date' : 'วันที่เริ่มต้องไม่เกินวันที่สิ้นสุด'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final p = _params();
      final j = await soGet('sales_analysis', {...p, 'row_dim': _rowDim, 'col_dim': 'none'});
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _bySp = j['by_salesperson'] == true;
        _runFrom = _from;
        _runTo = _to;
        _runRow = _rowDim;
        _runParams = p;
        _generated = true;
        if (_measure == 'qty' && _rowDim != 'item') _measure = 'net';
        _runCond = [
          '${e ? 'Date' : 'วันที่'} ${_ymd(_from, e)} - ${_ymd(_to, e)}',
          '${e ? 'Ranked by' : 'จัดอันดับ'}: ${salesDimName(_rowDim, e)}',
          _ar.label(e, currency: false),
          _lookupLabel('ประเภทธุรกิจ', 'Business type', _btList, _bt, e),
          _lookupLabel('เขตการขาย', 'Territory', _trList, _tr, e),
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          if (!(_srcIm && _srcAr)) '${e ? 'Source' : 'แหล่งข้อมูล'}: ${_srcIm ? (e ? 'stock sales' : 'ขายสินค้า') : (e ? 'AR invoices' : 'ใบแจ้งหนี้ AR')}',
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
        'a': _cutA,
        'b': _cutB,
        'src': [_srcIm, _srcAr],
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
      _measure = const ['net', 'gp', 'qty'].contains(p['m']) ? '${p['m']}' : 'net';
      _cutA = const [70, 80, 90].contains(p['a']) ? p['a'] as int : 80;
      _cutB = const [95, 97].contains(p['b']) ? p['b'] as int : 95;
      final src = (p['src'] as List?) ?? const [true, true];
      _srcIm = src.isNotEmpty && src[0] == true;
      _srcAr = src.length > 1 && src[1] == true;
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
    final presets = <(String, DateTime, DateTime)>[
      (e ? 'Last 12 months' : '12 เดือนล่าสุด', DateTime(n.year - 1, n.month, n.day + 1), today),
      (e ? 'Year to date' : 'ต้นปีถึงวันนี้', DateTime(n.year, 1, 1), today),
      (e ? 'Last full year' : 'ทั้งปีก่อน', DateTime(n.year - 1, 1, 1), DateTime(n.year - 1, 12, 31)),
      (e ? 'Last 3 months' : '3 เดือนล่าสุด', DateTime(n.year, n.month - 3, n.day + 1), today),
    ];
    return ReportFilterCard(no: 1, title: e ? 'Period' : 'ช่วงเวลา', color: ImKit.gDoc, children: [
      ReportLabel(e ? 'Invoice / credit note date' : 'วันที่ใบแจ้งหนี้ / ใบลดหนี้'),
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
        ReportFilterCard(no: 6, title: e ? 'Ranking' : 'จัดอันดับ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Rank' : 'จัดอันดับ'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in _rowDims) ReportChip(salesDimName(d, e), _rowDim == d, () => setState(() => _rowDim = d)),
          ]),
          ReportLabel(e ? 'Data sources' : 'แหล่งข้อมูล'),
          ReportCheck(e ? 'Stock sales (IM, with cost)' : 'ขายสินค้า (IM มีต้นทุน)', _srcIm, (v) => setState(() => _srcIm = v)),
          ReportCheck(e ? 'AR invoices / notes entered in AR' : 'ใบแจ้งหนี้/เพิ่มหนี้/ลดหนี้ที่บันทึกใน AR', _srcAr, (v) => setState(() => _srcAr = v), hint: e ? 'services and billing of delivery notes — no cost' : 'งานบริการ และวางบิลจากใบส่งของ — ไม่มีต้นทุน'),
          ReportCheck(e ? 'Include free goods' : 'รวมของแถม', _free, (v) => setState(() => _free = v)),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_sales_abc', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'ABC / Pareto Analysis' : 'ABC / Pareto'));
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

  void _set(VoidCallback f) => setState(() {
        f();
        _version++;
      });

  String _clsName(String c, bool e) => c == '-' ? (e ? 'No sales / negative' : 'ไม่มียอด / ติดลบ') : '${e ? 'Class' : 'กลุ่ม'} $c';

  Widget _toolbar(bool e, List<_R> ranked, Color line, Map<String, int> counts) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    final pos = ranked.where((r) => r.cls != '-').toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (pos.length > 1)
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
          child: _ParetoChart(
            cum: [for (final r in pos) r.cum],
            labels: [for (final r in pos) r.label],
            cutA: _cutA / 100,
            cutB: _cutB / 100,
            color: line,
            isEnglish: e,
            dimName: salesDimName(_runRow, e),
          ),
        ),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Measure:' : 'ตัววัด:', style: label),
        for (final m in ['net', 'gp', if (_runRow == 'item') 'qty']) ReportChip(_measureName(m, e), _measure == m, () => _set(() => _measure = m)),
        const SizedBox(width: 12),
        Text(e ? 'Class A up to:' : 'กลุ่ม A ถึง:', style: label),
        for (final a in const [70, 80, 90]) ReportChip('$a%', _cutA == a, () => _set(() => _cutA = a)),
        const SizedBox(width: 8),
        Text(e ? 'B up to:' : 'B ถึง:', style: label),
        for (final b in const [95, 97]) ReportChip('$b%', _cutB == b, () => _set(() => _cutB = b)),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Show:' : 'แสดง:', style: label),
        ReportChip('${e ? 'All' : 'ทั้งหมด'} (${ranked.length})', _show == 'all', () => _set(() => _show = 'all')),
        for (final c in const ['A', 'B', 'C', '-'])
          if ((counts[c] ?? 0) > 0 || c != '-') ReportChip('${_clsName(c, e)} (${counts[c] ?? 0})', _show == c, () => _set(() => _show = c)),
      ]),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final m = _measure;
    final all = [
      for (final r in _rows)
        if (r['g_row'] == 0) _R(r, _rowLabel(r, e))
    ];
    // จัดอันดับและกลุ่ม
    final pos = all.where((r) => r.v(m) > 0.000001).toList()..sort((a, b) => b.v(m).compareTo(a.v(m)));
    final rest = all.where((r) => r.v(m) <= 0.000001).toList()..sort((a, b) => b.v(m).compareTo(a.v(m)));
    final total = pos.fold(0.0, (a, r) => a + r.v(m));
    var cum = 0.0;
    for (var i = 0; i < pos.length; i++) {
      final r = pos[i];
      final before = total <= 0 ? 0.0 : cum / total;
      cum += r.v(m);
      r
        ..rank = i + 1
        ..share = total <= 0 ? 0 : r.v(m) / total
        ..cum = total <= 0 ? 0 : cum / total
        ..cls = before < _cutA / 100 ? 'A' : (before < _cutB / 100 ? 'B' : 'C');
    }
    for (final r in rest) {
      r
        ..rank = 0
        ..share = 0
        ..cum = 0
        ..cls = '-';
    }
    final ranked = [...pos, ...rest];
    final counts = <String, int>{};
    for (final r in ranked) {
      counts[r.cls] = (counts[r.cls] ?? 0) + 1;
    }

    final fmt = m == 'qty' ? ArFmt.qty : ArFmt.money;
    final cols = [
      ArCol(e ? 'Rank / Class' : 'อันดับ / กลุ่ม', 2.6),
      ArCol(salesDimName(_runRow, e), 9),
      ArCol(_measureName(m, e), 3.2, fmt: fmt),
      ArCol(e ? 'Share' : 'สัดส่วน', 1.8, fmt: ArFmt.pct),
      ArCol(e ? 'Cumulative' : 'สะสม', 1.8, fmt: ArFmt.pct),
      ArCol(e ? 'Net sales' : 'ยอดขายสุทธิ', 3, fmt: ArFmt.money),
      ArCol(e ? 'Gross profit' : 'กำไรขั้นต้น', 3, fmt: ArFmt.money),
      ArCol(e ? 'Margin %' : '% กำไร', 1.8, fmt: ArFmt.pct),
      ArCol(e ? 'Docs' : 'เอกสาร', 1.6, fmt: ArFmt.int),
      ArCol(_runRow == 'customer' ? (e ? 'Customers' : 'ลูกค้า') : (e ? 'Customers' : 'ลูกค้าที่ซื้อ'), 1.8, fmt: ArFmt.int),
    ];
    List<Object?> sumCells(String label, List<_R> rs) {
      final net = rs.fold(0.0, (a, r) => a + r.net), gp = rs.fold(0.0, (a, r) => a + r.gp), v = rs.fold(0.0, (a, r) => a + r.v(m));
      return [label, '${rs.length} ${e ? 'rows' : 'รายการ'}', v, total <= 0 ? null : v / total * 100, null, net, gp, net.abs() < 0.005 ? null : gp / net.abs() * 100, null, null];
    }

    final rows = <ArRow>[];
    final shown = <_R?>[];
    for (final c in const ['A', 'B', 'C', '-']) {
      if (_show != 'all' && _show != c) continue;
      final rs = ranked.where((r) => r.cls == c).toList();
      if (rs.isEmpty) continue;
      rows.add(ArRow(ArRowKind.group, sumCells(_clsName(c, e), rs)));
      shown.add(null);
      for (final r in rs) {
        rows.add(ArRow(ArRowKind.detail, [
          r.rank == 0 ? c : '${r.rank}   $c',
          r.label,
          r.v(m),
          r.cls == '-' ? null : r.share * 100,
          r.cls == '-' ? null : r.cum * 100,
          r.net,
          r.gp,
          r.net.abs() < 0.005 ? null : r.gp / r.net.abs() * 100,
          r.docs,
          r.customers,
        ], indent: 1, customerCode: 'K:${r.rk ?? ''}', customerName: r.label));
        shown.add(r);
      }
    }
    if (rows.isNotEmpty) {
      rows.add(ArRow(ArRowKind.total, sumCells(e ? 'Grand total' : 'รวมทั้งสิ้น', _show == 'all' ? ranked : ranked.where((r) => r.cls == _show).toList())));
      shown.add(null);
    }
    _shown = shown;

    ImKpi clsKpi(String c) {
      final rs = ranked.where((r) => r.cls == c).toList();
      final v = rs.fold(0.0, (a, r) => a + r.v(m));
      final n = pos.isEmpty ? 0.0 : rs.length / pos.length * 100;
      return ImKpi(
          '${_clsName(c, e)}${c == 'A' ? ' (≤ $_cutA%)' : (c == 'B' ? ' (≤ $_cutB%)' : '')}',
          '${rs.length} ${e ? 'rows' : 'รายการ'}',
          '${n.toStringAsFixed(0)}% ${e ? 'of rows' : 'ของรายการ'} = ${total <= 0 ? '-' : '${(v / total * 100).toStringAsFixed(1)}%'} ${e ? 'of the total' : 'ของยอดรวม'}',
          onTap: rs.isEmpty ? null : () => _set(() => _show = c));
    }

    final kpis = [
      ImKpi(_measureName(m, e), m == 'qty' ? arFmt(total, const ArCol('', 1, fmt: ArFmt.qty)) : '${arMoney.format(total)} $base', '${pos.length} ${e ? 'rows with a positive value' : 'รายการที่มียอดเป็นบวก'}'),
      clsKpi('A'),
      clsKpi('B'),
      clsKpi('C'),
      ImKpi(_clsName('-', e), '${counts['-'] ?? 0}', e ? 'not ranked' : 'ไม่จัดอันดับ', warn: (counts['-'] ?? 0) > 0, onTap: (counts['-'] ?? 0) == 0 ? null : () => _set(() => _show = '-')),
    ];

    return ArReportResult(
      key: const ValueKey('sosalesabc'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ABC Pareto',
      fileEn: 'ABCPareto',
      condition: '$_runCond  |  ${_measureName(m, e)} · A ≤ $_cutA% · B ≤ $_cutB%',
      summary: [
        '${e ? 'A' : 'กลุ่ม A'} ${counts['A'] ?? 0}',
        '${e ? 'B' : 'กลุ่ม B'} ${counts['B'] ?? 0}',
        '${e ? 'C' : 'กลุ่ม C'} ${counts['C'] ?? 0}',
        if ((counts['-'] ?? 0) > 0) '${_clsName('-', e)} ${counts['-']}',
        if (_bySp) e ? 'split by salesperson share' : 'แบ่งยอดตามสัดส่วนพนักงานขาย',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, ranked, ScreenTheme.of(context).bar, counts),
      emptyText: e ? 'No sales match the conditions' : 'ไม่มียอดขายตามเงื่อนไข',
      cellBg: (ri, ci) {
        if (ci != 0 || ri >= _shown.length || _shown[ri] == null) return null;
        return _classBg[_shown[ri]!.cls];
      },
      onCell: (ri, ci) {
        if (ri < _shown.length && _shown[ri] != null) _drill(_shown[ri]!, e);
      },
      onCustomer: (code, name) {
        final r = ranked.where((x) => 'K:${x.rk ?? ''}' == code).firstOrNull;
        if (r != null) _drill(r, e);
      },
    );
  }

  void _drill(_R r, bool e) {
    showSalesLines(context,
        params: {..._runParams, 'drill_dim': _runRow, 'drill_key': r.rk ?? ''}, title: '${salesDimName(_runRow, e)}: ${r.label}  ·  ${_ymd(_runFrom, e)} - ${_ymd(_runTo, e)}', isEnglish: e);
  }
}

/// เส้นสัดส่วนสะสม (Pareto) — แกน x = อันดับ (สัดส่วนของจำนวนรายการ), แกน y = สัดส่วนสะสมของตัววัด
/// แถบพื้นหลังแบ่ง A / B / C ตามจุดที่สะสมข้ามเกณฑ์ · ชี้ที่กราฟเพื่อดูรายการ ณ อันดับนั้น
class _ParetoChart extends StatefulWidget {
  final List<double> cum;
  final List<String> labels;
  final double cutA, cutB;
  final Color color;
  final bool isEnglish;
  final String dimName;
  const _ParetoChart({required this.cum, required this.labels, required this.cutA, required this.cutB, required this.color, required this.isEnglish, required this.dimName});
  @override
  State<_ParetoChart> createState() => _ParetoChartState();
}

class _ParetoChartState extends State<_ParetoChart> {
  int? _hover;

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final n = widget.cum.length;
    // จำนวนรายการในกลุ่ม A / A+B ตามกติกาเดียวกับตาราง (ก่อนเพิ่มตัวเองยังไม่ถึงเกณฑ์)
    int upTo(double cut) {
      var k = 0;
      for (var i = 0; i < n; i++) {
        final before = i == 0 ? 0.0 : widget.cum[i - 1];
        if (before < cut) k = i + 1;
      }
      return k;
    }

    final nA = upTo(widget.cutA), nAB = upTo(widget.cutB);
    final aShare = nA == 0 ? 0.0 : widget.cum[nA - 1];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          e
              ? '$nA of $n ${widget.dimName.toLowerCase()} rows (${(nA / n * 100).toStringAsFixed(0)}%) make ${(aShare * 100).toStringAsFixed(1)}% of the total'
              : '${widget.dimName} $nA จาก $n รายการ (${(nA / n * 100).toStringAsFixed(0)}%) สร้างยอด ${(aShare * 100).toStringAsFixed(1)}% ของทั้งหมด',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ImKit.ink2)),
      const SizedBox(height: 6),
      SizedBox(
        height: 150,
        child: LayoutBuilder(builder: (_, c) {
          const left = 36.0, bottom = 18.0;
          final w = c.maxWidth - left - 6;
          int idxAt(double x) => ((x - left) / w * n).floor().clamp(0, n - 1);
          final hv = _hover;
          return MouseRegion(
            onHover: (ev) => setState(() => _hover = idxAt(ev.localPosition.dx)),
            onExit: (_) => setState(() => _hover = null),
            child: Stack(children: [
              CustomPaint(size: Size(c.maxWidth, 150), painter: _ParetoPainter(widget.cum, nA, nAB, widget.color, left, bottom, hv, e)),
              if (hv != null)
                Positioned(
                  left: (left + (hv + 0.5) / n * w + 8).clamp(0.0, c.maxWidth - 260),
                  top: 4,
                  child: Container(
                    width: 250,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(color: const Color(0xFF1B2420), borderRadius: BorderRadius.circular(6)),
                    child: Text(
                        '#${hv + 1}  ${widget.labels[hv]}\n${e ? 'cumulative' : 'สะสม'} ${(widget.cum[hv] * 100).toStringAsFixed(1)}%  ·  ${hv < nA ? 'A' : (hv < nAB ? 'B' : 'C')}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 11.5)),
                  ),
                ),
            ]),
          );
        }),
      ),
    ]);
  }
}

class _ParetoPainter extends CustomPainter {
  final List<double> cum;
  final int nA, nAB;
  final Color color;
  final double left, bottom;
  final int? hover;
  final bool e;
  _ParetoPainter(this.cum, this.nA, this.nAB, this.color, this.left, this.bottom, this.hover, this.e);

  @override
  void paint(Canvas canvas, Size size) {
    final n = cum.length;
    final w = size.width - left - 6, h = size.height - bottom - 6;
    const top = 6.0;
    double x(double i) => left + i / n * w; // i = จำนวนรายการสะสม
    double y(double f) => top + h * (1 - f);
    final grid = Paint()..color = const Color(0xFFE6E9E7);
    final txt = TextPainter(textDirection: TextDirection.ltr);
    void label(String s, Offset o, {TextAlign align = TextAlign.left, Color c = ImKit.ink3, FontWeight? fw}) {
      txt.text = TextSpan(text: s, style: TextStyle(fontSize: 10.5, color: c, fontWeight: fw));
      txt.layout();
      final dx = align == TextAlign.right ? o.dx - txt.width : (align == TextAlign.center ? o.dx - txt.width / 2 : o.dx);
      txt.paint(canvas, Offset(dx, o.dy - txt.height / 2));
    }

    // แถบกลุ่ม B
    canvas.drawRect(Rect.fromLTRB(x(nA.toDouble()), top, x(nAB.toDouble()), top + h), Paint()..color = _bandB);
    for (final g in const [0.0, 0.25, 0.5, 0.75, 1.0]) {
      canvas.drawLine(Offset(left, y(g)), Offset(left + w, y(g)), grid);
      label('${(g * 100).round()}%', Offset(left - 4, y(g)), align: TextAlign.right);
    }
    label('A', Offset((x(0) + x(nA.toDouble())) / 2, top + 8), align: TextAlign.center, c: ImKit.ink2, fw: FontWeight.w600);
    if (nAB > nA) label('B', Offset((x(nA.toDouble()) + x(nAB.toDouble())) / 2, top + 8), align: TextAlign.center, c: ImKit.ink2, fw: FontWeight.w600);
    if (n > nAB) label('C', Offset((x(nAB.toDouble()) + x(n.toDouble())) / 2, top + 8), align: TextAlign.center, c: ImKit.ink2, fw: FontWeight.w600);
    label('1', Offset(left, size.height - bottom / 2));
    label('$n', Offset(left + w, size.height - bottom / 2), align: TextAlign.right);

    // เส้นสะสม เริ่มที่ (0, 0)
    final path = Path()..moveTo(x(0), y(0));
    for (var i = 0; i < n; i++) {
      path.lineTo(x(i + 1.0), y(cum[i]));
    }
    canvas.drawPath(path, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
    // จุดที่จบกลุ่ม A
    if (nA > 0) {
      final p = Offset(x(nA.toDouble()), y(cum[nA - 1]));
      canvas.drawCircle(p, 6, Paint()..color = Colors.white);
      canvas.drawCircle(p, 4.5, Paint()..color = color);
    }
    if (hover != null) {
      final hx = x(hover! + 1.0);
      final dash = Paint()
        ..color = ImKit.ink3
        ..strokeWidth = 1;
      for (var yy = top; yy < top + h; yy += 6) {
        canvas.drawLine(Offset(hx, yy), Offset(hx, (yy + 3).clamp(top, top + h)), dash);
      }
      canvas.drawCircle(Offset(hx, y(cum[hover!])), 6, Paint()..color = Colors.white);
      canvas.drawCircle(Offset(hx, y(cum[hover!])), 4, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _ParetoPainter old) => old.cum != cum || old.nA != nA || old.nAB != nAB || old.hover != hover || old.color != color;
}
