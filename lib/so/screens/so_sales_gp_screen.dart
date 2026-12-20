// lib/so/screens/so_sales_gp_screen.dart — กำไรขั้นต้น บนชุดรายงานกลาง
// (user 2026-12-19 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 1 รายงานที่ 5; ข้อมูลจาก v_sales_line ชุดเดียวกับรายงานตารางไขว้)
//   ทดแทนรายงานระบบเดิม: กำไร/ขาดทุนขั้นต้นตามยอดขาย / ตามสินค้า / ตามลูกค้า
//   ซ้าย: ช่วงวันที่ · ลูกค้า · ประเภทธุรกิจ/เขตการขาย · สินค้า · คลัง · แถวตาม/แหล่งข้อมูล · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + กราฟแท่งซ้อนรายเดือน (ต้นทุน + กำไร = ยอดขาย) + ตาราง
//        แถว × จำนวน · ยอดสุทธิ · ต้นทุน · กำไรขั้นต้น · % กำไร · ส่วนในกำไรรวม · บรรทัดต่ำกว่าทุน · ขาดทุนจากบรรทัดเหล่านั้น
//        สถานะ: ขาดทุน / กำไรต่ำกว่าเกณฑ์ (เลือก %) / ไม่มีต้นทุน (งานบริการใน AR) / มีบรรทัดต่ำกว่าทุน — กรอง/เรียงได้โดยไม่ประมวลผลใหม่
//        กดชื่อแถว = บรรทัดขายของแถว · กดช่องบรรทัดต่ำกว่าทุน = เฉพาะบรรทัดที่ขายต่ำกว่าทุน
//   บรรทัดต่ำกว่าทุน = บรรทัดขาย (ไม่ใช่คืน/ลดหนี้) ไม่ใช่ของแถม มีต้นทุนจาก IM และยอดสุทธิ < ต้นทุน (backend LOSS_SQL)
//   backend: GET /so/sales_analysis 2 ครั้ง (แถว, เดือน) และ /so/sales_analysis/lines (loss_only=1) — ไม่มี API แยก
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

const _rowDims = ['item', 'customer', 'salesperson', 'category', 'brand', 'customer_group', 'business_type', 'territory', 'province', 'branch', 'warehouse', 'doc_type'];
const _thMonths = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _thresholds = [0, 5, 10, 15, 20, 30];
const _lossBg = Color(0xFFFBE3E1), _lowBg = Color(0xFFFFF1D6);
const _costBar = Color(0xFFB0BEC5), _lossBar = Color(0xFFE4A9A3);

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

/// สถานะของแถว
enum _St { loss, low, noCost, ok }

class _Row {
  final String? rk;
  final String label;
  final double qty, net, cost, lossAmt;
  final int lossLines;
  _Row(this.rk, this.label, this.qty, this.net, this.cost, this.lossLines, this.lossAmt);
  factory _Row.of(Map<String, dynamic> r, String label) =>
      _Row(r['rk']?.toString(), label, arNum(r['qty']), arNum(r['net']), arNum(r['cost']), arNum(r['loss_lines']).toInt(), arNum(r['loss_amt']));
  double get gp => net - cost;
  double? get pct => net.abs() < 0.005 ? null : gp / net.abs() * 100;
  _St st(int threshold) {
    if (cost.abs() < 0.005 && net > 0.005) return _St.noCost;
    if (gp < -0.005) return _St.loss;
    final p = pct;
    if (p != null && p < threshold) return _St.low;
    return _St.ok;
  }
}

class SoSalesGpScreen extends StatefulWidget {
  const SoSalesGpScreen({super.key});
  @override
  State<SoSalesGpScreen> createState() => _State();
}

class _State extends State<SoSalesGpScreen> {
  final _ar = ArFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {}, _tr = {};
  static List<ArLookup> _btList = [], _trList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _rowDim = 'item', _sort = 'gp_up', _status = 'all';
  int _threshold = 10;
  bool _srcIm = true, _srcAr = true, _srcShip = false, _free = true;

  // ผลที่ประมวลผลแล้ว
  List<Map<String, dynamic>> _rows = [], _months = [];
  DateTime _runFrom = DateTime.now(), _runTo = DateTime.now();
  String _runRow = 'item', _runCond = '';
  Map<String, String> _runParams = {};
  bool _bySp = false;
  int _version = 0;
  List<_Row?> _shown = [];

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
        'sources': [if (_srcIm) 'IM', if (_srcAr) 'AR', if (_srcShip) 'IM_SHIP'].join(','),
        if (!_free) 'include_free': '0',
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
      };

  String _lookupLabel(String th, String en, List<ArLookup> list, Set<int> sel, bool e) => sel.isEmpty ? '' : '${e ? en : th}: ${list.where((x) => sel.contains(x.id)).map((x) => x.code).join(', ')}';

  Future<void> _generate() async {
    final e = _isEnglish;
    if (!_srcIm && !_srcAr && !_srcShip) {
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
      List<Map<String, dynamic>> rowsOf(dynamic j) => [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      final res = await Future.wait([
        soGet('sales_analysis', {...p, 'row_dim': _rowDim, 'col_dim': 'none'}),
        soGet('sales_analysis', {...p, 'row_dim': 'month', 'col_dim': 'none'}),
      ]);
      if (!mounted) return;
      setState(() {
        _rows = rowsOf(res[0]);
        _months = rowsOf(res[1]);
        _bySp = res[0]['by_salesperson'] == true;
        _runFrom = _from;
        _runTo = _to;
        _runRow = _rowDim;
        _runParams = p;
        _generated = true;
        _runCond = [
          '${e ? 'Date' : 'วันที่'} ${_ymd(_from, e)} - ${_ymd(_to, e)}',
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
        's': _sort,
        't': _threshold,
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
      _rowDim = _rowDims.contains(p['r']) ? '${p['r']}' : 'item';
      _sort = const ['gp_up', 'pct_up', 'gp_down', 'net', 'code'].contains(p['s']) ? '${p['s']}' : 'gp_up';
      _threshold = _thresholds.contains(p['t']) ? p['t'] as int : 10;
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
      (e ? 'Month to date' : 'ต้นเดือนถึงวันนี้', DateTime(n.year, n.month, 1), today),
      (e ? 'Last month' : 'เดือนก่อน', DateTime(n.year, n.month - 1, 1), DateTime(n.year, n.month, 0)),
      (e ? 'This quarter' : 'ไตรมาสนี้', DateTime(n.year, q, 1), DateTime(n.year, q + 3, 0)),
      (e ? 'Year to date' : 'ต้นปีถึงวันนี้', DateTime(n.year, 1, 1), today),
      (e ? 'Last full year' : 'ทั้งปีก่อน', DateTime(n.year - 1, 1, 1), DateTime(n.year - 1, 12, 31)),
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
        ReportFilterCard(no: 6, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Rows by' : 'แถวตาม'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in _rowDims) ReportChip(salesDimName(d, e), _rowDim == d, () => setState(() => _rowDim = d)),
          ]),
          ReportLabel(e ? 'Data sources' : 'แหล่งข้อมูล'),
          ReportCheck(e ? 'Stock sales (IM, with cost)' : 'ขายสินค้า (IM มีต้นทุน)', _srcIm, (v) => setState(() => _srcIm = v)),
          ReportCheck(e ? 'AR invoices / notes entered in AR' : 'ใบแจ้งหนี้/เพิ่มหนี้/ลดหนี้ที่บันทึกใน AR', _srcAr, (v) => setState(() => _srcAr = v), hint: e ? 'services and billing of delivery notes — no cost' : 'งานบริการ และวางบิลจากใบส่งของ — ไม่มีต้นทุน'),
          ReportCheck(e ? 'Shipped, not yet invoiced (cost only)' : 'ส่งของแล้วยังไม่วางบิล (มีแต่ต้นทุน)', _srcShip, (v) => setState(() => _srcShip = v), hint: e ? 'tick to match cost of sales in GL' : 'เลือกเมื่อต้องการให้ต้นทุนตรงกับต้นทุนขายใน GL'),
          ReportCheck(e ? 'Include free goods (their cost lowers profit)' : 'รวมของแถม (ต้นทุนของแถมลดกำไร)', _free, (v) => setState(() => _free = v)),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_sales_gp', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Gross Profit' : 'กำไรขั้นต้น'));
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
        _St.loss => e ? 'Loss' : 'ขาดทุน',
        _St.low => e ? 'Below $_threshold%' : 'ต่ำกว่า $_threshold%',
        _St.noCost => e ? 'No cost' : 'ไม่มีต้นทุน',
        _St.ok => '',
      };

  void _set(VoidCallback f) => setState(() {
        f();
        _version++;
      });

  Widget _toolbar(bool e, List<String> mLabels, List<double> mNet, List<double> mCost, Color bar, Map<String, int> counts) {
    Widget legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
        ]);
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (mLabels.length > 1 && mLabels.length <= 24)
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 14, children: [
              legend(_costBar, e ? 'Cost' : 'ต้นทุน'),
              legend(bar, e ? 'Gross profit' : 'กำไรขั้นต้น'),
              legend(_lossBar, e ? 'Loss' : 'ขาดทุน'),
              Text(e ? '(bar height = net sales; % above = margin)' : '(ความสูงแท่ง = ยอดขายสุทธิ · ตัวเลขบนแท่ง = % กำไร)', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
            ]),
            const SizedBox(height: 6),
            _GpBars(labels: mLabels, net: mNet, cost: mCost, color: bar, isEnglish: e),
          ]),
        ),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Margin threshold:' : 'เกณฑ์ % กำไร:', style: label),
        for (final t in _thresholds) ReportChip('$t%', _threshold == t, () => _set(() => _threshold = t)),
        const SizedBox(width: 12),
        Text(e ? 'Sort:' : 'เรียง:', style: label),
        for (final s in const ['gp_up', 'pct_up', 'gp_down', 'net', 'code'])
          ReportChip(
              switch (s) {
                'pct_up' => e ? 'Lowest margin %' : '% กำไรน้อยไปมาก',
                'gp_down' => e ? 'Highest profit' : 'กำไรมากไปน้อย',
                'net' => e ? 'Highest sales' : 'ยอดขายมากไปน้อย',
                'code' => e ? 'By code' : 'ตามรหัส',
                _ => e ? 'Lowest profit' : 'กำไรน้อยไปมาก',
              },
              _sort == s,
              () => _set(() => _sort = s)),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Show:' : 'แสดง:', style: label),
        ReportChip('${e ? 'All' : 'ทั้งหมด'} (${counts['all'] ?? 0})', _status == 'all', () => _set(() => _status = 'all')),
        ReportChip('${_stName(_St.loss, e)} (${counts['loss'] ?? 0})', _status == 'loss', () => _set(() => _status = 'loss')),
        ReportChip('${_stName(_St.low, e)} (${counts['low'] ?? 0})', _status == 'low', () => _set(() => _status = 'low')),
        ReportChip('${e ? 'Has lines below cost' : 'มีบรรทัดขายต่ำกว่าทุน'} (${counts['lossline'] ?? 0})', _status == 'lossline', () => _set(() => _status = 'lossline')),
        ReportChip('${_stName(_St.noCost, e)} (${counts['noCost'] ?? 0})', _status == 'noCost', () => _set(() => _status = 'noCost')),
        const SizedBox(width: 12),
        legend(_lossBg, e ? 'loss' : 'ขาดทุน'),
        legend(_lowBg, e ? 'below threshold' : 'ต่ำกว่าเกณฑ์'),
      ]),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final all = [
      for (final r in _rows)
        if (r['g_row'] == 0) _Row.of(r, _rowLabel(r, e))
    ];
    final t = _rows.firstWhere((r) => r['g_row'] == 1, orElse: () => const {});
    final tot = _Row(null, e ? 'Grand total' : 'รวมทั้งสิ้น', arNum(t['qty']), arNum(t['net']), arNum(t['cost']), arNum(t['loss_lines']).toInt(), arNum(t['loss_amt']));
    bool inStatus(_Row r) => switch (_status) {
          'loss' => r.st(_threshold) == _St.loss,
          'low' => r.st(_threshold) == _St.low,
          'noCost' => r.st(_threshold) == _St.noCost,
          'lossline' => r.lossLines > 0,
          _ => true,
        };
    final counts = {
      'all': all.length,
      'loss': all.where((r) => r.st(_threshold) == _St.loss).length,
      'low': all.where((r) => r.st(_threshold) == _St.low).length,
      'noCost': all.where((r) => r.st(_threshold) == _St.noCost).length,
      'lossline': all.where((r) => r.lossLines > 0).length,
    };
    final lines = all.where(inStatus).toList();
    lines.sort((a, b) => switch (_sort) {
          'pct_up' => (a.pct ?? double.infinity).compareTo(b.pct ?? double.infinity),
          'gp_down' => b.gp.compareTo(a.gp),
          'net' => b.net.compareTo(a.net),
          'code' => a.label.compareTo(b.label),
          _ => a.gp.compareTo(b.gp),
        });
    _Row sumOf(String label, Iterable<_Row> rs) => _Row(null, label, rs.fold(0.0, (a, r) => a + r.qty), rs.fold(0.0, (a, r) => a + r.net), rs.fold(0.0, (a, r) => a + r.cost), rs.fold(0, (a, r) => a + r.lossLines), rs.fold(0.0, (a, r) => a + r.lossAmt));
    final shownSum = sumOf(e ? 'Total of rows shown' : 'รวมแถวที่แสดง', lines);

    // รายเดือน
    final months = <DateTime>[];
    for (var d = DateTime(_runFrom.year, _runFrom.month, 1); !d.isAfter(_runTo); d = DateTime(d.year, d.month + 1, 1)) {
      months.add(d);
    }
    String ym(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
    final mm = {for (final r in _months) '${r['rk']}': r};
    final multiYear = _runFrom.year != _runTo.year;
    final mLabels = [for (final d in months) '${e ? _enMonths[d.month - 1] : _thMonths[d.month - 1]}${multiYear ? ' ${(e ? d.year : d.year + 543) % 100}' : ''}'];
    final mNet = [for (final d in months) arNum(mm[ym(d)]?['net'])];
    final mCost = [for (final d in months) arNum(mm[ym(d)]?['cost'])];

    final isItem = _runRow == 'item';
    final cols = [
      ArCol(salesDimName(_runRow, e), 9),
      if (isItem) ArCol(e ? 'Qty (base unit)' : 'จำนวน (หน่วยหลัก)', 2.4, fmt: ArFmt.qty),
      ArCol(e ? 'Net sales' : 'ยอดขายสุทธิ', 3.2, fmt: ArFmt.money),
      ArCol(e ? 'Cost' : 'ต้นทุน', 3.2, fmt: ArFmt.money),
      ArCol(e ? 'Gross profit' : 'กำไรขั้นต้น', 3.2, fmt: ArFmt.money),
      ArCol(e ? 'Margin %' : '% กำไร', 2, fmt: ArFmt.pct),
      ArCol(e ? 'Share of total GP' : 'ส่วนในกำไรรวม', 2.2, fmt: ArFmt.pct),
      if (isItem) ArCol(e ? 'Avg price / unit' : 'ราคาเฉลี่ย/หน่วย', 2.6, fmt: ArFmt.money),
      if (isItem) ArCol(e ? 'Avg cost / unit' : 'ทุนเฉลี่ย/หน่วย', 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Lines below cost' : 'บรรทัดต่ำกว่าทุน', 2, fmt: ArFmt.int),
      ArCol(e ? 'Loss on those lines' : 'ขาดทุนจากบรรทัดนั้น', 2.8, fmt: ArFmt.money),
      ArCol(e ? 'Status' : 'สถานะ', 2.2),
    ];
    final pctCol = isItem ? 5 : 4, lossCol = isItem ? 9 : 6;
    final totGp = tot.gp;
    List<Object?> cellsOf(_Row r, {bool status = true}) => [
          r.label,
          if (isItem) r.qty,
          r.net,
          r.cost,
          r.gp,
          r.pct,
          totGp.abs() < 0.005 ? null : r.gp / totGp.abs() * 100,
          if (isItem) r.qty.abs() > 0.0000001 ? r.net / r.qty : null,
          if (isItem) r.qty.abs() > 0.0000001 ? r.cost / r.qty : null,
          r.lossLines,
          r.lossAmt,
          status ? _stName(r.st(_threshold), e) : '',
        ];
    final rows = <ArRow>[
      for (final r in lines) ArRow(ArRowKind.detail, cellsOf(r), customerCode: 'K:${r.rk ?? ''}', customerName: r.label, color: r.gp < -0.005 ? ImKit.red : null),
      if (lines.isNotEmpty && _status != 'all') ArRow(ArRowKind.sub, cellsOf(shownSum, status: false)),
      if (lines.isNotEmpty) ArRow(ArRowKind.total, cellsOf(tot, status: false)),
    ];
    _shown = [...lines, if (lines.isNotEmpty && _status != 'all') null, if (lines.isNotEmpty) null];

    final lossRows = all.where((r) => r.st(_threshold) == _St.loss).toList();
    final freeCost = arNum(t['free_cost']);
    final noCostNet = all.where((r) => r.st(_threshold) == _St.noCost).fold(0.0, (a, r) => a + r.net);
    String pctTxt(double? p) => p == null ? '-' : '${p.toStringAsFixed(1)}%';
    final kpis = [
      ImKpi(e ? 'Net sales' : 'ยอดขายสุทธิ', '${arMoney.format(tot.net)} $base', '${e ? 'cost' : 'ต้นทุน'} ${arMoney.format(tot.cost)}'),
      ImKpi(e ? 'Gross profit' : 'กำไรขั้นต้น', arMoney.format(tot.gp), pctTxt(tot.pct), warn: tot.gp < 0),
      ImKpi(e ? '${salesDimName(_runRow, e)} at a loss' : '${salesDimName(_runRow, e)}ที่ขาดทุน', '${lossRows.length}', lossRows.isEmpty ? '' : arMoney.format(lossRows.fold(0.0, (a, r) => a + r.gp)),
          warn: lossRows.isNotEmpty, onTap: lossRows.isEmpty ? null : () => _set(() => _status = 'loss')),
      ImKpi(e ? 'Lines sold below cost' : 'บรรทัดขายต่ำกว่าทุน', '${tot.lossLines}', tot.lossLines == 0 ? '' : arMoney.format(tot.lossAmt),
          warn: tot.lossLines > 0, onTap: tot.lossLines == 0 ? null : () => _drillLoss(null, e)),
      ImKpi(e ? 'Free goods cost' : 'ต้นทุนของแถม', arMoney.format(freeCost), tot.net.abs() < 0.005 ? '' : '${(freeCost / tot.net * 100).toStringAsFixed(1)}% ${e ? 'of sales' : 'ของยอดขาย'}'),
      ImKpi(e ? 'Sales without cost' : 'ยอดขายที่ไม่มีต้นทุน', arMoney.format(noCostNet), '${counts['noCost']} ${e ? 'rows (services)' : 'แถว (งานบริการ)'}',
          onTap: (counts['noCost'] ?? 0) == 0 ? null : () => _set(() => _status = 'noCost')),
    ];

    return ArReportResult(
      key: const ValueKey('sosalesgp'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'กำไรขั้นต้น',
      fileEn: 'GrossProfit',
      condition: _runCond,
      summary: [
        '${e ? 'net' : 'ยอดสุทธิ'} ${arMoney.format(tot.net)}',
        '${e ? 'cost' : 'ต้นทุน'} ${arMoney.format(tot.cost)}',
        '${e ? 'gross profit' : 'กำไรขั้นต้น'} ${arMoney.format(tot.gp)} (${pctTxt(tot.pct)})',
        if (_status != 'all') '${e ? 'showing' : 'แสดง'}: ${_status == 'lossline' ? (e ? 'has lines below cost' : 'มีบรรทัดต่ำกว่าทุน') : _stName(_St.values.byName(_status), e)}',
        if (_bySp) e ? 'split by salesperson share' : 'แบ่งยอดตามสัดส่วนพนักงานขาย',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, mLabels, mNet, mCost, ScreenTheme.of(context).bar, counts),
      emptyText: e ? 'No sales match the conditions' : 'ไม่มียอดขายตามเงื่อนไข',
      cellBg: (ri, ci) {
        if (ri >= _shown.length || _shown[ri] == null) return null;
        final r = _shown[ri]!;
        if (ci == pctCol) {
          final s = r.st(_threshold);
          return s == _St.loss ? _lossBg : (s == _St.low ? _lowBg : null);
        }
        if (ci == lossCol && r.lossLines > 0) return _lowBg;
        return null;
      },
      onCell: (ri, ci) {
        if (ri >= _shown.length || _shown[ri] == null) return;
        final r = _shown[ri]!;
        if ((ci == lossCol || ci == lossCol + 1) && r.lossLines > 0) {
          _drillLoss(r, e);
        } else {
          _drill(r, e);
        }
      },
      onCustomer: (code, name) {
        final r = lines.firstWhere((x) => 'K:${x.rk ?? ''}' == code, orElse: () => _Row(code.replaceFirst('K:', ''), name, 0, 0, 0, 0, 0));
        _drill(r, e);
      },
    );
  }

  void _drill(_Row r, bool e) {
    showSalesLines(context,
        params: {..._runParams, 'drill_dim': _runRow, 'drill_key': r.rk ?? ''}, title: '${salesDimName(_runRow, e)}: ${r.label}  ·  ${_ymd(_runFrom, e)} - ${_ymd(_runTo, e)}', isEnglish: e);
  }

  /// บรรทัดขายต่ำกว่าทุน — r = null คือทุกแถว
  void _drillLoss(_Row? r, bool e) {
    showSalesLines(context,
        params: {..._runParams, 'loss_only': '1', if (r != null) 'drill_dim': _runRow, if (r != null) 'drill_key': r.rk ?? ''},
        title: '${e ? 'Lines sold below cost' : 'บรรทัดขายต่ำกว่าทุน'}${r == null ? '' : '  ·  ${salesDimName(_runRow, e)}: ${r.label}'}  ·  ${_ymd(_runFrom, e)} - ${_ymd(_runTo, e)}',
        isEnglish: e);
  }
}

/// กราฟแท่งซ้อนรายเดือน: ต้นทุน (เทา) + กำไร (สีธีม) = ยอดขายสุทธิ · เดือนที่ขาดทุนแสดงยอดขายเทา + ส่วนขาดทุนสีแดงอ่อน
class _GpBars extends StatelessWidget {
  final List<String> labels;
  final List<double> net, cost;
  final Color color;
  final bool isEnglish;
  const _GpBars({required this.labels, required this.net, required this.cost, required this.color, required this.isEnglish});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final maxV = [for (var i = 0; i < net.length; i++) net[i] > cost[i] ? net[i] : cost[i]].fold<double>(0, (a, b) => b > a ? b : a);
    const h = 84.0;
    double hh(double v) => maxV <= 0 || v <= 0 ? 0 : (v / maxV * h);
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (var i = 0; i < labels.length; i++)
        Expanded(
          child: Builder(builder: (_) {
            final n = net[i], c = cost[i], gp = n - c;
            final pct = n.abs() < 0.005 ? null : gp / n.abs() * 100;
            // กำไร: ฐาน = ต้นทุน ส่วนบน = กำไร · ขาดทุน: ฐาน = ยอดขาย ส่วนบน = ส่วนที่ต้นทุนเกินยอดขาย
            final baseH = hh(gp >= 0 ? c : n), topH = hh(gp >= 0 ? n : c) - baseH;
            return Tooltip(
              message: '${labels[i]}\n${e ? 'Net sales' : 'ยอดขายสุทธิ'}: ${arMoney.format(n)}\n${e ? 'Cost' : 'ต้นทุน'}: ${arMoney.format(c)}\n'
                  '${e ? 'Gross profit' : 'กำไรขั้นต้น'}: ${arMoney.format(gp)}${pct == null ? '' : ' (${pct.toStringAsFixed(1)}%)'}',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    height: h + 16,
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      if (pct != null)
                        Text('${pct.toStringAsFixed(0)}%', maxLines: 1, style: TextStyle(fontSize: 10, color: gp < 0 ? ImKit.red : ImKit.ink2)),
                      if (topH > 0)
                        Container(
                          height: topH,
                          decoration: BoxDecoration(color: gp >= 0 ? color : _lossBar, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
                        ),
                      if (baseH > 0)
                        Container(
                          height: baseH,
                          margin: EdgeInsets.only(top: topH > 0 ? 1 : 0),
                          decoration: BoxDecoration(color: _costBar, borderRadius: topH > 0 ? null : const BorderRadius.vertical(top: Radius.circular(4))),
                        ),
                    ]),
                  ),
                  Container(height: 1, color: ImKit.ink3),
                  const SizedBox(height: 3),
                  Text(labels[i], maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 10.5, color: ImKit.ink2)),
                ]),
              ),
            );
          }),
        ),
    ]);
  }
}
