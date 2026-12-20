// lib/po/screens/po_purchase_abc_screen.dart — ABC ผู้ขายและสินค้าแหล่งเดียว บนชุดรายงานกลาง
// (user 2026-12-20 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 1 รายงานที่ 5; ข้อมูลจาก v_purchase_line)
//   คำถาม: ผู้ขายหรือสินค้ากลุ่มไหนครองยอดซื้อ 80% · สินค้าใดซื้อจากผู้ขายรายเดียว (ถ้าผู้ขายส่งไม่ได้จะกระทบอะไร)
//   ซ้าย: ช่วงวันที่ · ผู้ขาย · ประเภทธุรกิจ · สินค้า · คลัง · จัดอันดับ (มิติ รายการ แหล่งข้อมูล) · เงื่อนไขที่บันทึกไว้
//   ขวา: การ์ดกลุ่ม A/B/C + แหล่งเดียว + กราฟสัดส่วนสะสม (Pareto) + ตารางแยกกลุ่ม
//        จัดอันดับสินค้า: จำนวนผู้ขาย · ผู้ขายหลักและสัดส่วน · "แหล่งเดียว" · กรองเฉพาะสินค้าแหล่งเดียว
//        จัดอันดับผู้ขาย: จำนวนสินค้าที่ซื้อจากผู้ขายนี้รายเดียว (ความเสี่ยงถ้าผู้ขายรายนี้ส่งไม่ได้)
//        กติกา ABC เหมือนรายงานขาย: เรียงมากไปน้อย รายการที่สะสม "ก่อนเพิ่มตัวเอง" ยังไม่ถึงเกณฑ์ A = A
//   backend: GET /po/purchase_analysis (col_dim=none และ แถวสินค้า × คอลัมน์ผู้ขาย) — ไม่มี API แยก · กดแถว = บรรทัดซื้อ
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../cd/services/cd_business_type_service.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/po_purchase_lines_dialog.dart';
import '../widgets/po_report_kit.dart';

const _rowDims = ['vendor', 'item', 'category', 'brand', 'vendor_group', 'expense_account'];
const _classBg = {'A': Color(0xFFE2F2E5), 'B': Color(0xFFFFF1D6), 'C': Color(0xFFF1F3F5)};
const _singleBg = Color(0xFFFBE3E1);
const _bandB = Color(0xFFF3F5F6);

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

String _measureName(String m, bool e) => switch (m) {
      'qty' => e ? 'Quantity (base unit)' : 'จำนวน (หน่วยหลัก)',
      _ => e ? 'Net purchases' : 'ยอดซื้อสุทธิ',
    };

class _R {
  final Map<String, dynamic> r;
  final String label;
  _R(this.r, this.label);
  String? get rk => r['rk']?.toString();
  String get code => '${r['rcode'] ?? ''}';
  double get net => arNum(r['net']);
  double get qty => arNum(r['qty']);
  double get poNet => arNum(r['po_net']);
  int get docs => arNum(r['docs']).toInt();
  double v(String m) => m == 'qty' ? qty : net;
  // คำนวณตอนจัดกลุ่ม
  int rank = 0;
  double share = 0, cum = 0;
  String cls = '-';
  // สินค้า: ผู้ขายที่มียอด (รหัส → ยอด) · ผู้ขาย: จำนวนสินค้าที่ซื้อจากผู้ขายนี้รายเดียว
  Map<String, double> vendorNet = {};
  int soleItems = 0;
  double soleNet = 0;
  int get nVendors => vendorNet.length;
  bool get single => nVendors == 1;
  String get topVendor => vendorNet.isEmpty ? '' : (vendorNet.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  double get topShare {
    final s = vendorNet.values.fold(0.0, (a, b) => a + b);
    return s <= 0 ? 0 : vendorNet[topVendor]! / s * 100;
  }
}

class PoPurchaseAbcScreen extends StatefulWidget {
  const PoPurchaseAbcScreen({super.key});
  @override
  State<PoPurchaseAbcScreen> createState() => _State();
}

class _State extends State<PoPurchaseAbcScreen> {
  final _ap = ApFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {};
  static List<ArLookup> _btList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year - 1, DateTime.now().month, DateTime.now().day + 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _rowDim = 'vendor', _measure = 'net', _show = 'all', _kind = 'all';
  int _cutA = 80, _cutB = 95;
  bool _srcIm = true, _srcAp = true, _srcRecv = true;

  List<Map<String, dynamic>> _rows = [], _iv = [];
  DateTime _runFrom = DateTime.now(), _runTo = DateTime.now();
  String _runRow = 'vendor', _runCond = '';
  Map<String, String> _runParams = {};
  int _version = 0;
  List<_R?> _shown = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ap.dispose();
    _im.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await Future.wait([ApFilter.loadLookups(), ImFilter.loadLookups()]);
      if (_btList.isEmpty) {
        try {
          _btList = [
            for (final b in await BusinessTypeService().fetchRows())
              if (b.id != null) ArLookup(b.id!, b.businessTypeCode, b.businessTypeNameThai, b.businessTypeNameEng)
          ];
        } catch (_) {}
      }
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Map<String, String> _params() => {
        ..._ap.params(),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_bt.isNotEmpty) 'business_type_ids': _bt.join(','),
        'sources': [if (_srcIm) 'IM', if (_srcAp) 'AP', if (_srcRecv) 'IM_RECV'].join(','),
        if (_kind != 'all') 'line_kind': _kind,
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
      };

  String _kindName(String k, bool e) => switch (k) {
        'item' => e ? 'Items only' : 'เฉพาะสินค้า',
        'expense' => e ? 'Expenses only' : 'เฉพาะค่าใช้จ่าย',
        _ => e ? 'Items and expenses' : 'สินค้าและค่าใช้จ่าย',
      };

  Future<void> _generate() async {
    final e = _isEnglish;
    if (!_srcIm && !_srcAp && !_srcRecv) {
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
      final needIv = _rowDim == 'item' || _rowDim == 'vendor';
      final res = await Future.wait([
        poGet('purchase_analysis', {...p, 'row_dim': _rowDim, 'col_dim': 'none'}),
        if (needIv) poGet('purchase_analysis', {...p, 'line_kind': 'item', 'row_dim': 'item', 'col_dim': 'vendor'}),
      ]);
      if (!mounted) return;
      List<Map<String, dynamic>> rowsOf(dynamic j) => [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      setState(() {
        _rows = rowsOf(res[0]);
        _iv = needIv ? rowsOf(res[1]).where((r) => r['g_row'] == 0 && r['g_col'] == 0).toList() : [];
        _runFrom = _from;
        _runTo = _to;
        _runRow = _rowDim;
        _runParams = p;
        _generated = true;
        if (_measure == 'qty' && _rowDim != 'item') _measure = 'net';
        if (_show == 'single' && !needIv) _show = 'all';
        _runCond = [
          '${e ? 'Date' : 'วันที่'} ${_ymd(_from, e)} - ${_ymd(_to, e)}',
          '${e ? 'Ranked by' : 'จัดอันดับ'}: ${purchaseDimName(_rowDim, e)}',
          _ap.label(e),
          _bt.isEmpty ? '' : '${e ? 'Business type' : 'ประเภทธุรกิจ'}: ${_btList.where((x) => _bt.contains(x.id)).map((x) => x.code).join(', ')}',
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          if (_kind != 'all') _kindName(_kind, e),
          if (!(_srcIm && _srcAp && _srcRecv))
            '${e ? 'Source' : 'แหล่งข้อมูล'}: ${[
              if (_srcIm) e ? 'stock purchases billed' : 'ซื้อสินค้าที่ตั้งหนี้แล้ว',
              if (_srcAp) e ? 'entered in AP' : 'บันทึกใน AP',
              if (_srcRecv) e ? 'received, not billed' : 'รับของรอใบแจ้งหนี้',
            ].join(', ')}',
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
        'ap': _ap.toPreset(),
        'im': _im.toPreset(),
        'wh': _wh.toList(),
        'bt': _bt.toList(),
        'r': _rowDim,
        'm': _measure,
        'k': _kind,
        'a': _cutA,
        'b': _cutB,
        'src': [_srcIm, _srcAp, _srcRecv],
      };
  void _applyPreset(Map<String, dynamic> p) {
    Set<int> ints(Object? v) => {...((v as List?) ?? const []).map((x) => (x as num).toInt())};
    setState(() {
      if (p['ap'] is Map) _ap.applyPreset(Map<String, dynamic>.from(p['ap'] as Map));
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(ints(p['wh']));
      _bt
        ..clear()
        ..addAll(ints(p['bt']));
      _rowDim = _rowDims.contains(p['r']) ? '${p['r']}' : 'vendor';
      _measure = const ['net', 'qty'].contains(p['m']) ? '${p['m']}' : 'net';
      _kind = '${p['k'] ?? 'all'}';
      _cutA = const [70, 80, 90].contains(p['a']) ? p['a'] as int : 80;
      _cutB = const [95, 97].contains(p['b']) ? p['b'] as int : 95;
      final src = (p['src'] as List?) ?? const [true, true, true];
      _srcIm = src.isNotEmpty && src[0] == true;
      _srcAp = src.length > 1 && src[1] == true;
      _srcRecv = src.length > 2 && src[2] == true;
    });
    _generate();
  }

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
      ReportLabel(e ? 'Bill / credit note date (receipt date if not billed)' : 'วันที่ตั้งหนี้ / ลดหนี้ (ยังไม่ตั้งหนี้ใช้วันที่รับของ)'),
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
        ApFilterCard(filter: _ap, no: 2, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 3, title: e ? 'Vendor classification' : 'จำแนกผู้ขาย', color: ImKit.gParty, children: [
          ReportLabel(e ? 'Business type' : 'ประเภทธุรกิจ'),
          _btList.isEmpty
              ? Text(e ? '(none set up)' : '(ยังไม่ได้ตั้งค่า)', style: const TextStyle(fontSize: 12, color: ImKit.ink3))
              : Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final x in _btList) ReportChip(x.label(e), _bt.contains(x.id), () => setState(() => _bt.contains(x.id) ? _bt.remove(x.id) : _bt.add(x.id))),
                ]),
        ]),
        ImItemFilterCard(filter: _im, no: 4, isEnglish: e, onChanged: () => setState(() {}), showCosting: false, showBrand: true),
        PoWarehouseCard(no: 5, isEnglish: e, selected: _wh, onChanged: () => setState(() {}), label: e ? 'Warehouse (stock purchases only)' : 'คลัง (เฉพาะซื้อสินค้า)'),
        ReportFilterCard(no: 6, title: e ? 'Ranking' : 'จัดอันดับ', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Rank' : 'จัดอันดับ'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in _rowDims) ReportChip(purchaseDimName(d, e), _rowDim == d, () => setState(() => _rowDim = d)),
          ]),
          ReportLabel(e ? 'Lines' : 'รายการ'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in const ['all', 'item', 'expense']) ReportChip(_kindName(k, e), _kind == k, () => setState(() => _kind = k)),
          ]),
          ReportLabel(e ? 'Data sources' : 'แหล่งข้อมูล'),
          ReportCheck(e ? 'Stock purchases billed (IM)' : 'ซื้อสินค้าที่ตั้งหนี้แล้ว (IM)', _srcIm, (v) => setState(() => _srcIm = v)),
          ReportCheck(e ? 'Bills entered in AP' : 'ใบตั้งหนี้/ลดหนี้ที่บันทึกใน AP', _srcAp, (v) => setState(() => _srcAp = v)),
          ReportCheck(e ? 'Received, not yet billed' : 'รับของแล้วรอใบแจ้งหนี้', _srcRecv, (v) => setState(() => _srcRecv = v)),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'po_purchase_abc', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Vendor ABC & Single-source Items' : 'ABC ผู้ขายและสินค้าแหล่งเดียว'));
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

  String _clsName(String c, bool e) => c == '-' ? (e ? 'No purchases / negative' : 'ไม่มียอด / ติดลบ') : '${e ? 'Class' : 'กลุ่ม'} $c';

  Widget _toolbar(bool e, List<_R> ranked, Color line, Map<String, int> counts, int singles) {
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
            dimName: purchaseDimName(_runRow, e),
          ),
        ),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Measure:' : 'ตัววัด:', style: label),
        for (final m in ['net', if (_runRow == 'item') 'qty']) ReportChip(_measureName(m, e), _measure == m, () => _set(() => _measure = m)),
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
        if (_runRow == 'item') ReportChip('${e ? 'Single-source items' : 'สินค้าแหล่งเดียว'} ($singles)', _show == 'single', () => _set(() => _show = 'single')),
        if (_runRow == 'vendor') ReportChip('${e ? 'Sole source of some items' : 'เป็นแหล่งเดียวของสินค้า'} ($singles)', _show == 'single', () => _set(() => _show = 'single')),
      ]),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    final m = _measure;
    final all = [
      for (final r in _rows)
        if (r['g_row'] == 0) _R(r, _rowLabel(r, e))
    ];
    // สินค้า × ผู้ขาย: ผู้ขายที่มียอดบวกของแต่ละสินค้า
    final ivByItem = <String, Map<String, double>>{};
    for (final c in _iv) {
      final net = arNum(c['net']);
      if (net <= 0.005) continue;
      (ivByItem['${c['rk']}'] ??= {})['${c['ck'] ?? ''}'] = net;
    }
    if (_runRow == 'item') {
      for (final r in all) {
        r.vendorNet = ivByItem[r.rk ?? ''] ?? {};
      }
    } else if (_runRow == 'vendor') {
      // ผู้ขายแต่ละรายเป็นแหล่งเดียวของสินค้ากี่ตัว
      final sole = <String, (int, double)>{};
      for (final vs in ivByItem.values) {
        if (vs.length != 1) continue;
        final k = vs.keys.first;
        final cur = sole[k] ?? (0, 0.0);
        sole[k] = (cur.$1 + 1, cur.$2 + vs.values.first);
      }
      for (final r in all) {
        final s = sole[r.code];
        if (s != null) {
          r.soleItems = s.$1;
          r.soleNet = s.$2;
        }
      }
    }
    bool isFlag(_R r) => _runRow == 'item' ? r.single : (_runRow == 'vendor' && r.soleItems > 0);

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
    final singles = ranked.where(isFlag).length;

    final fmt = m == 'qty' ? ArFmt.qty : ArFmt.money;
    final cols = [
      ArCol(e ? 'Rank / Class' : 'อันดับ / กลุ่ม', 2.6),
      ArCol(purchaseDimName(_runRow, e), 9),
      ArCol(_measureName(m, e), 3.2, fmt: fmt),
      ArCol(e ? 'Share' : 'สัดส่วน', 1.8, fmt: ArFmt.pct),
      ArCol(e ? 'Cumulative' : 'สะสม', 1.8, fmt: ArFmt.pct),
      ArCol(e ? 'Net purchases' : 'ยอดซื้อสุทธิ', 3, fmt: ArFmt.money),
      ArCol(e ? '% via PO' : '% ผ่าน PO', 1.8, fmt: ArFmt.pct),
      ArCol(e ? 'Docs' : 'เอกสาร', 1.6, fmt: ArFmt.int),
      if (_runRow == 'item') ...[
        ArCol(e ? 'Vendors' : 'ผู้ขาย', 1.6, fmt: ArFmt.int),
        ArCol(e ? 'Main vendor' : 'ผู้ขายหลัก', 2.4),
        ArCol(e ? 'Main share' : 'สัดส่วนผู้ขายหลัก', 2.0, fmt: ArFmt.pct),
      ] else if (_runRow == 'vendor') ...[
        ArCol(e ? 'Sole-source items' : 'สินค้าที่ซื้อจากรายนี้รายเดียว', 2.6, fmt: ArFmt.int),
        ArCol(e ? 'Their purchases' : 'ยอดซื้อสินค้าเหล่านั้น', 2.8, fmt: ArFmt.money),
      ] else
        ArCol(e ? 'Vendors' : 'ผู้ขาย', 1.6, fmt: ArFmt.int),
    ];
    List<Object?> extra(_R r) => _runRow == 'item'
        ? [r.nVendors, r.topVendor, r.nVendors == 0 ? null : r.topShare]
        : _runRow == 'vendor'
            ? [r.soleItems == 0 ? null : r.soleItems, r.soleItems == 0 ? null : r.soleNet]
            : [arNum(r.r['vendors'])];
    List<Object?> sumCells(String label, List<_R> rs) {
      final net = rs.fold(0.0, (a, r) => a + r.net), po = rs.fold(0.0, (a, r) => a + r.poNet), v = rs.fold(0.0, (a, r) => a + r.v(m));
      return [
        label,
        '${rs.length} ${e ? 'rows' : 'รายการ'}',
        v,
        total <= 0 ? null : v / total * 100,
        null,
        net,
        net.abs() < 0.005 ? null : po / net * 100,
        null,
        if (_runRow == 'item') ...[rs.where((r) => r.single).isEmpty ? null : '${rs.where((r) => r.single).length} ${e ? 'single' : 'แหล่งเดียว'}', '', null]
        else if (_runRow == 'vendor') ...[null, null]
        else null,
      ];
    }

    final rows = <ArRow>[];
    final shown = <_R?>[];
    for (final c in const ['A', 'B', 'C', '-']) {
      if (_show != 'all' && _show != 'single' && _show != c) continue;
      final rs = ranked.where((r) => r.cls == c && (_show != 'single' || isFlag(r))).toList();
      if (rs.isEmpty) continue;
      rows.add(ArRow(ArRowKind.group, sumCells(_clsName(c, e), rs)));
      shown.add(null);
      for (final r in rs) {
        rows.add(ArRow(
            ArRowKind.detail,
            [
              r.rank == 0 ? c : '${r.rank}   $c',
              _runRow == 'item' && r.single ? '${r.label}  ${e ? '[single source]' : '[แหล่งเดียว]'}' : r.label,
              r.v(m),
              r.cls == '-' ? null : r.share * 100,
              r.cls == '-' ? null : r.cum * 100,
              r.net,
              r.net.abs() < 0.005 ? null : r.poNet / r.net * 100,
              r.docs,
              ...extra(r),
            ],
            indent: 1,
            customerCode: 'K:${r.rk ?? ''}',
            customerName: r.label));
        shown.add(r);
      }
    }
    final visible = shown.whereType<_R>().toList();
    if (rows.isNotEmpty) {
      rows.add(ArRow(ArRowKind.total, sumCells(e ? 'Grand total' : 'รวมทั้งสิ้น', visible)));
      shown.add(null);
    }
    _shown = shown;

    ImKpi clsKpi(String c) {
      final rs = ranked.where((r) => r.cls == c).toList();
      final v = rs.fold(0.0, (a, r) => a + r.v(m));
      final n = pos.isEmpty ? 0.0 : rs.length / pos.length * 100;
      return ImKpi('${_clsName(c, e)}${c == 'A' ? ' (≤ $_cutA%)' : (c == 'B' ? ' (≤ $_cutB%)' : '')}', '${rs.length} ${e ? 'rows' : 'รายการ'}',
          '${n.toStringAsFixed(0)}% ${e ? 'of rows' : 'ของรายการ'} = ${total <= 0 ? '-' : '${(v / total * 100).toStringAsFixed(1)}%'} ${e ? 'of the total' : 'ของยอดรวม'}',
          onTap: rs.isEmpty ? null : () => _set(() => _show = c));
    }

    final singleNet = _runRow == 'item' ? ranked.where((r) => r.single).fold(0.0, (a, r) => a + r.net) : ranked.fold(0.0, (a, r) => a + r.soleNet);
    final singleA = ranked.where((r) => r.cls == 'A' && isFlag(r)).length;
    final kpis = [
      ImKpi(_measureName(m, e), m == 'qty' ? arFmt(total, const ArCol('', 1, fmt: ArFmt.qty)) : '${arMoney.format(total)} $base', '${pos.length} ${e ? 'rows with a positive value' : 'รายการที่มียอดเป็นบวก'}'),
      clsKpi('A'),
      clsKpi('B'),
      clsKpi('C'),
      if (_runRow == 'item')
        ImKpi(e ? 'Single-source items' : 'สินค้าแหล่งเดียว', '$singles', '${e ? 'in class A' : 'อยู่ในกลุ่ม A'} $singleA · ${arMoney.format(singleNet)} $base', warn: singleA > 0, onTap: singles == 0 ? null : () => _set(() => _show = 'single'))
      else if (_runRow == 'vendor')
        ImKpi(e ? 'Vendors that are a sole source' : 'ผู้ขายที่เป็นแหล่งเดียวของสินค้า', '$singles', '${e ? 'items bought only from them' : 'ยอดสินค้าที่ซื้อจากรายเดียว'} ${arMoney.format(singleNet)} $base', warn: singleA > 0, onTap: singles == 0 ? null : () => _set(() => _show = 'single'))
      else
        ImKpi(_clsName('-', e), '${counts['-'] ?? 0}', e ? 'not ranked' : 'ไม่จัดอันดับ', warn: (counts['-'] ?? 0) > 0, onTap: (counts['-'] ?? 0) == 0 ? null : () => _set(() => _show = '-')),
    ];

    return ArReportResult(
      key: const ValueKey('popurchaseabc'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ABC ผู้ขาย',
      fileEn: 'PurchaseABC',
      condition: '$_runCond  |  ${_measureName(m, e)} · A ≤ $_cutA% · B ≤ $_cutB%${_show == 'single' ? (e ? ' · single source only' : ' · เฉพาะแหล่งเดียว') : ''}',
      summary: [
        '${e ? 'A' : 'กลุ่ม A'} ${counts['A'] ?? 0}',
        '${e ? 'B' : 'กลุ่ม B'} ${counts['B'] ?? 0}',
        '${e ? 'C' : 'กลุ่ม C'} ${counts['C'] ?? 0}',
        if (_runRow == 'item') '${e ? 'single source' : 'แหล่งเดียว'} $singles',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, ranked, ScreenTheme.of(context).bar, counts, singles),
      emptyText: e ? 'No purchases match the conditions' : 'ไม่มียอดซื้อตามเงื่อนไข',
      cellBg: (ri, ci) {
        if (ri >= _shown.length || _shown[ri] == null) return null;
        final r = _shown[ri]!;
        if (ci == 0) return _classBg[r.cls];
        if (ci == 1 && isFlag(r)) return _singleBg;
        return null;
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
    showPurchaseLines(context,
        params: {..._runParams, 'drill_dim': _runRow, 'drill_key': r.rk ?? ''}, title: '${purchaseDimName(_runRow, e)}: ${r.label}  ·  ${_ymd(_runFrom, e)} - ${_ymd(_runTo, e)}', isEnglish: e);
  }
}

/// เส้นสัดส่วนสะสม (Pareto) — แกน x = อันดับ, แกน y = สัดส่วนสะสมของตัววัด · แถบพื้นหลังแบ่ง A / B / C · ชี้เพื่อดูรายการ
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
              ? '$nA of $n ${widget.dimName.toLowerCase()} rows (${(nA / n * 100).toStringAsFixed(0)}%) make ${(aShare * 100).toStringAsFixed(1)}% of purchases'
              : '${widget.dimName} $nA จาก $n รายการ (${(nA / n * 100).toStringAsFixed(0)}%) ครองยอดซื้อ ${(aShare * 100).toStringAsFixed(1)}%',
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
              CustomPaint(size: Size(c.maxWidth, 150), painter: _ParetoPainter(widget.cum, nA, nAB, widget.color, left, bottom, hv)),
              if (hv != null)
                Positioned(
                  left: (left + (hv + 0.5) / n * w + 8).clamp(0.0, c.maxWidth - 260),
                  top: 4,
                  child: Container(
                    width: 250,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(color: const Color(0xFF1B2420), borderRadius: BorderRadius.circular(6)),
                    child: Text('#${hv + 1}  ${widget.labels[hv]}\n${e ? 'cumulative' : 'สะสม'} ${(widget.cum[hv] * 100).toStringAsFixed(1)}%  ·  ${hv < nA ? 'A' : (hv < nAB ? 'B' : 'C')}',
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11.5)),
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
  _ParetoPainter(this.cum, this.nA, this.nAB, this.color, this.left, this.bottom, this.hover);

  @override
  void paint(Canvas canvas, Size size) {
    final n = cum.length;
    final w = size.width - left - 6, h = size.height - bottom - 6;
    const top = 6.0;
    double x(double i) => left + i / n * w;
    double y(double f) => top + h * (1 - f);
    final grid = Paint()..color = const Color(0xFFE6E9E7);
    final txt = TextPainter(textDirection: TextDirection.ltr);
    void label(String s, Offset o, {TextAlign align = TextAlign.left, Color c = ImKit.ink3, FontWeight? fw}) {
      txt.text = TextSpan(text: s, style: TextStyle(fontSize: 10.5, color: c, fontWeight: fw));
      txt.layout();
      final dx = align == TextAlign.right ? o.dx - txt.width : (align == TextAlign.center ? o.dx - txt.width / 2 : o.dx);
      txt.paint(canvas, Offset(dx, o.dy - txt.height / 2));
    }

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

    final path = Path()..moveTo(x(0), y(0));
    for (var i = 0; i < n; i++) {
      path.lineTo(x(i + 1.0), y(cum[i]));
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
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
