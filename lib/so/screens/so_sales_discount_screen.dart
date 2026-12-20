// lib/so/screens/so_sales_discount_screen.dart — วิเคราะห์ส่วนลดและของแถม บนชุดรายงานกลาง
// (user 2026-12-19 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 2 รายงานที่ 2)
//   คำถาม: ส่วนลดแต่ละแบบกินกำไรไปเท่าไร ของแถมมีมูลค่าต้นทุนเท่าไร
//   ซ้าย: ช่วงวันที่ · ลูกค้า/พนักงานขาย · ประเภทธุรกิจ/เขตการขาย · สินค้า · คลัง · แถวตาม/แหล่งข้อมูล · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + กราฟแท่งซ้อนรายเดือนตามชนิด + ตาราง แถว × ก่อนส่วนลด · ส่วนลดบรรทัด · ท้ายบิล · เงินสด · ลดหนี้ภายหลัง ·
//        ต้นทุนของแถม · รวมที่ให้ไป · % ของยอดก่อนส่วนลด · ยอดสุทธิ · กำไรขั้นต้น · กำไรถ้าไม่ให้ · % กำไรที่เสียไป · เอกสารที่มีส่วนลด
//        ช่อง % ระบายเหลืองเมื่อสูงกว่าค่าเฉลี่ยทั้งหมด 1.5 เท่าขึ้นไป · กดชื่อแถว = บรรทัดขาย
//   backend: GET /so/sales_discount 2 ครั้ง (แถว, เดือน) · บรรทัดขายใช้ /so/sales_analysis/lines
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

const _rowDims = ['customer', 'customer_group', 'salesperson', 'item', 'category', 'brand', 'business_type', 'territory', 'branch', 'doc_type'];
const _thMonths = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _highBg = Color(0xFFFFF1D6);
// ชนิดสิ่งที่ให้ไป: สีตามลำดับคงที่ (ไม่หมุนเวียน)
const _kinds = ['line', 'bill', 'cash', 'allow', 'free'];
const _kindColor = {
  'line': Color(0xFF2A78D6),
  'bill': Color(0xFF13A39A),
  'cash': Color(0xFFE4A32B),
  'allow': Color(0xFF8E6BD8),
  'free': Color(0xFFD9577A),
};

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

String _kindName(String k, bool e) => switch (k) {
      'line' => e ? 'Line discount' : 'ส่วนลดบรรทัด',
      'bill' => e ? 'Bill discount' : 'ส่วนลดท้ายบิล',
      'cash' => e ? 'Cash discount' : 'ส่วนลดเงินสด',
      'allow' => e ? 'Credit notes (price)' : 'ลดหนี้ภายหลัง',
      _ => e ? 'Free goods cost' : 'ต้นทุนของแถม',
    };

class _R {
  final Map<String, dynamic> r;
  final String label;
  _R(this.r, this.label);
  String? get rk => r['rk']?.toString();
  double get gross => arNum(r['gross']);
  double get line => arNum(r['line_disc']);
  double get bill => arNum(r['bill_disc']);
  double get cash => arNum(r['cash_disc']);
  double get allow => -arNum(r['cn_allow']); // ลดหนี้ภายหลัง แสดงเป็นบวก
  double get free => arNum(r['free_cost']);
  double get disc => line + bill + cash;
  double get give => disc + allow + free;
  double get net => arNum(r['net']);
  double get cost => arNum(r['cost']);
  double get gp => net - cost;
  double get gpBefore => gp + give;
  double? get givePct => gross.abs() < 0.005 ? null : give / gross.abs() * 100;
  double? get lostPct => gpBefore.abs() < 0.005 ? null : give / gpBefore.abs() * 100;
  int get docs => arNum(r['docs']).toInt();
  int get discDocs => arNum(r['disc_docs']).toInt();
  int get freeLines => arNum(r['free_lines']).toInt();
  double kind(String k) => switch (k) { 'line' => line, 'bill' => bill, 'cash' => cash, 'allow' => allow, _ => free };
}

class SoSalesDiscountScreen extends StatefulWidget {
  const SoSalesDiscountScreen({super.key});
  @override
  State<SoSalesDiscountScreen> createState() => _State();
}

class _State extends State<SoSalesDiscountScreen> {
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
  String _rowDim = 'customer', _sort = 'give', _show = 'all';
  bool _srcIm = true, _srcAr = true;

  List<Map<String, dynamic>> _rows = [], _months = [];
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
      List<Map<String, dynamic>> rowsOf(dynamic j) => [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      final res = await Future.wait([
        soGet('sales_discount', {...p, 'row_dim': _rowDim}),
        soGet('sales_discount', {...p, 'row_dim': 'month'}),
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
          if (!(_srcIm && _srcAr)) '${e ? 'Source' : 'แหล่งข้อมูล'}: ${_srcIm ? (e ? 'stock sales' : 'ขายสินค้า') : (e ? 'AR invoices' : 'ใบแจ้งหนี้ AR')}',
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
        'src': [_srcIm, _srcAr],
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
      _sort = const ['give', 'pct', 'free', 'net', 'code'].contains(p['s']) ? '${p['s']}' : 'give';
      final src = (p['src'] as List?) ?? const [true, true];
      _srcIm = src.isNotEmpty && src[0] == true;
      _srcAr = src.length > 1 && src[1] == true;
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
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_sales_discount', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Discount & Free Goods Analysis' : 'วิเคราะห์ส่วนลดและของแถม'));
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

  Widget _toolbar(bool e, List<String> mLabels, List<_R?> mRows, int withGive, int all) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    Widget legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
        ]);
    final anyGive = mRows.any((r) => r != null && r.give.abs() >= 0.005);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (mLabels.length > 1 && mLabels.length <= 24 && anyGive)
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 14, runSpacing: 4, children: [for (final k in _kinds) legend(_kindColor[k]!, _kindName(k, e))]),
            const SizedBox(height: 6),
            _StackBars(labels: mLabels, rows: mRows, isEnglish: e),
          ]),
        ),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Sort:' : 'เรียง:', style: label),
        for (final s in const ['give', 'pct', 'free', 'net', 'code'])
          ReportChip(
              switch (s) {
                'pct' => e ? 'Highest % of sales' : '% ของยอดขายมากไปน้อย',
                'free' => e ? 'Free goods cost' : 'ต้นทุนของแถมมากไปน้อย',
                'net' => e ? 'Sales' : 'ยอดขายมากไปน้อย',
                'code' => e ? 'By code' : 'ตามรหัส',
                _ => e ? 'Most given away' : 'ให้ไปมากสุด',
              },
              _sort == s,
              () => _set(() => _sort = s)),
        const SizedBox(width: 12),
        Text(e ? 'Show:' : 'แสดง:', style: label),
        ReportChip('${e ? 'All' : 'ทั้งหมด'} ($all)', _show == 'all', () => _set(() => _show = 'all')),
        ReportChip('${e ? 'With discount / free goods' : 'มีส่วนลด/ของแถม'} ($withGive)', _show == 'give', () => _set(() => _show = 'give')),
        const SizedBox(width: 12),
        legend(_highBg, e ? '% at least 1.5x the overall rate' : '% สูงกว่าค่าเฉลี่ยรวม 1.5 เท่าขึ้นไป'),
      ]),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final all = [
      for (final r in _rows)
        if (r['g_row'] == 0) _R(r, _rowLabel(r, e))
    ];
    final tm = _rows.firstWhere((r) => r['g_row'] == 1, orElse: () => const {});
    final tot = _R(tm, e ? 'Grand total' : 'รวมทั้งสิ้น');
    final withGive = all.where((r) => r.give.abs() >= 0.005).length;
    final lines = _show == 'give' ? all.where((r) => r.give.abs() >= 0.005).toList() : [...all];
    lines.sort((a, b) => switch (_sort) {
          'pct' => (b.givePct ?? -1).compareTo(a.givePct ?? -1),
          'free' => b.free.compareTo(a.free),
          'net' => b.net.compareTo(a.net),
          'code' => a.label.compareTo(b.label),
          _ => b.give.compareTo(a.give),
        });

    // รายเดือน
    final months = <DateTime>[];
    for (var d = DateTime(_runFrom.year, _runFrom.month, 1); !d.isAfter(_runTo); d = DateTime(d.year, d.month + 1, 1)) {
      months.add(d);
    }
    String ym(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
    final mm = {for (final r in _months) if (r['g_row'] == 0) '${r['rk']}': r};
    final multiYear = _runFrom.year != _runTo.year;
    final mLabels = [for (final d in months) '${e ? _enMonths[d.month - 1] : _thMonths[d.month - 1]}${multiYear ? ' ${(e ? d.year : d.year + 543) % 100}' : ''}'];
    final mRows = [for (final d in months) mm[ym(d)] == null ? null : _R(mm[ym(d)]!, mLabels[months.indexOf(d)])];

    final cols = [
      ArCol(salesDimName(_runRow, e), 8),
      ArCol(e ? 'Before discount' : 'ก่อนส่วนลด', 3, fmt: ArFmt.money),
      ArCol(_kindName('line', e), 2.6, fmt: ArFmt.money),
      ArCol(_kindName('bill', e), 2.6, fmt: ArFmt.money),
      ArCol(_kindName('cash', e), 2.6, fmt: ArFmt.money),
      ArCol(_kindName('allow', e), 2.6, fmt: ArFmt.money),
      ArCol(_kindName('free', e), 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Total given' : 'รวมที่ให้ไป', 3, fmt: ArFmt.money),
      ArCol(e ? '% of gross' : '% ของก่อนส่วนลด', 2, fmt: ArFmt.pct),
      ArCol(e ? 'Net sales' : 'ยอดขายสุทธิ', 3, fmt: ArFmt.money),
      ArCol(e ? 'Gross profit' : 'กำไรขั้นต้น', 3, fmt: ArFmt.money),
      ArCol(e ? 'GP if none given' : 'กำไรถ้าไม่ให้', 3, fmt: ArFmt.money),
      ArCol(e ? '% of GP given' : '% กำไรที่เสียไป', 2, fmt: ArFmt.pct),
      ArCol(e ? 'Docs w/ discount' : 'ใบที่มีส่วนลด', 2.2),
    ];
    const pctCol = 8;
    List<Object?> cellsOf(_R r) => [
          r.label,
          r.gross,
          r.line,
          r.bill,
          r.cash,
          r.allow,
          r.free,
          r.give,
          r.givePct,
          r.net,
          r.gp,
          r.gpBefore,
          r.lostPct,
          r.docs == 0 ? '' : '${r.discDocs} / ${r.docs}',
        ];
    final rows = <ArRow>[
      for (final r in lines) ArRow(ArRowKind.detail, cellsOf(r), customerCode: 'K:${r.rk ?? ''}', customerName: r.label),
      if (lines.isNotEmpty) ArRow(ArRowKind.total, cellsOf(tot)),
    ];
    _shown = [...lines, if (lines.isNotEmpty) null];
    final avgPct = tot.givePct;

    final kpis = [
      ImKpi(e ? 'Total given away' : 'รวมที่ให้ไป', '${arMoney.format(tot.give)} $base', avgPct == null ? '' : '${avgPct.toStringAsFixed(1)}% ${e ? 'of gross sales' : 'ของยอดก่อนส่วนลด'}'),
      ImKpi(e ? 'Discounts' : 'ส่วนลด', arMoney.format(tot.disc),
          '${e ? 'line' : 'บรรทัด'} ${arMoney.format(tot.line)} · ${e ? 'bill' : 'ท้ายบิล'} ${arMoney.format(tot.bill)} · ${e ? 'cash' : 'เงินสด'} ${arMoney.format(tot.cash)}'),
      ImKpi(_kindName('allow', e), arMoney.format(tot.allow), e ? 'credit notes without goods returned' : 'ใบลดหนี้ที่ไม่มีรับคืนสินค้า'),
      ImKpi(_kindName('free', e), arMoney.format(tot.free), '${arNum(tm['free_lines']).toInt()} ${e ? 'lines' : 'บรรทัด'}'),
      ImKpi(e ? 'Gross profit given up' : 'กำไรที่เสียไป', tot.lostPct == null ? '-' : '${tot.lostPct!.toStringAsFixed(1)}%',
          '${e ? 'GP' : 'กำไร'} ${arMoney.format(tot.gp)} ${e ? 'of' : 'จาก'} ${arMoney.format(tot.gpBefore)}', warn: (tot.lostPct ?? 0) >= 50),
    ];

    return ArReportResult(
      key: const ValueKey('sosalesdiscount'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'วิเคราะห์ส่วนลดและของแถม',
      fileEn: 'DiscountAnalysis',
      condition: _runCond,
      summary: [
        '${e ? 'given away' : 'ให้ไป'} ${arMoney.format(tot.give)}${avgPct == null ? '' : ' (${avgPct.toStringAsFixed(1)}%)'}',
        '${e ? 'discounts' : 'ส่วนลด'} ${arMoney.format(tot.disc)}',
        '${e ? 'free goods cost' : 'ต้นทุนของแถม'} ${arMoney.format(tot.free)}',
        '${e ? 'net' : 'ยอดสุทธิ'} ${arMoney.format(tot.net)}',
        if (_bySp) e ? 'split by salesperson share' : 'แบ่งยอดตามสัดส่วนพนักงานขาย',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, mLabels, mRows, withGive, all.length),
      emptyText: e ? 'No sales match the conditions' : 'ไม่มียอดขายตามเงื่อนไข',
      cellBg: (ri, ci) {
        if (ci != pctCol || ri >= _shown.length || _shown[ri] == null || avgPct == null || avgPct <= 0) return null;
        final p = _shown[ri]!.givePct;
        return p != null && p >= avgPct * 1.5 ? _highBg : null;
      },
      onCell: (ri, ci) {
        if (ri < _shown.length && _shown[ri] != null) _drill(_shown[ri]!, e);
      },
      onCustomer: (code, name) {
        final r = lines.where((x) => 'K:${x.rk ?? ''}' == code).firstOrNull;
        if (r != null) _drill(r, e);
      },
    );
  }

  void _drill(_R r, bool e) {
    showSalesLines(context,
        params: {..._runParams, 'drill_dim': _runRow, 'drill_key': r.rk ?? ''}, title: '${salesDimName(_runRow, e)}: ${r.label}  ·  ${_ymd(_runFrom, e)} - ${_ymd(_runTo, e)}', isEnglish: e);
  }
}

/// แท่งซ้อนรายเดือนของสิ่งที่ให้ไปแต่ละชนิด (เว้นช่อง 1px ระหว่างชั้น) — ชี้แท่งเพื่อดูยอด
class _StackBars extends StatelessWidget {
  final List<String> labels;
  final List<_R?> rows;
  final bool isEnglish;
  const _StackBars({required this.labels, required this.rows, required this.isEnglish});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    double pos(_R? r) => r == null ? 0 : _kinds.fold(0.0, (a, k) => a + (r.kind(k) > 0 ? r.kind(k) : 0));
    final maxV = rows.fold<double>(0, (a, r) => pos(r) > a ? pos(r) : a);
    const h = 84.0;
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (var i = 0; i < labels.length; i++)
        Expanded(
          child: Tooltip(
            message: [
              labels[i],
              for (final k in _kinds) '${_kindName(k, e)}: ${arMoney.format(rows[i]?.kind(k) ?? 0)}',
              '${e ? 'Total' : 'รวม'}: ${arMoney.format(rows[i]?.give ?? 0)}',
            ].join('\n'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  height: h,
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    for (final k in _kinds.reversed)
                      if (rows[i] != null && rows[i]!.kind(k) > 0 && maxV > 0)
                        Container(
                          height: (rows[i]!.kind(k) / maxV * h - 1).clamp(1.0, h),
                          margin: const EdgeInsets.only(top: 1),
                          decoration: BoxDecoration(color: _kindColor[k], borderRadius: BorderRadius.circular(2)),
                        ),
                  ]),
                ),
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
