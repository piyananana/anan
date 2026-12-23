// lib/so/screens/so_sales_daily_screen.dart — รายวันขายและประวัติการขาย บนชุดรายงานกลาง
// (user 2026-12-19 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 1 รายงานที่ 4; ข้อมูลจาก v_sales_line ชุดเดียวกับรายงานตารางไขว้)
//   ทดแทนรายงานระบบเดิม: รายวันขาย 3 แบบ · ประวัติการขายสินค้าตามสินค้า/ตามลูกค้า · รายวันขายแสดงของแถม
//   ซ้าย: ช่วงวันที่ · ลูกค้า · ประเภทธุรกิจ/เขตการขาย · สินค้า · คลัง · แหล่งข้อมูล · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + แถบรูปแบบ (เปลี่ยนได้โดยไม่ต้องประมวลผลใหม่):
//        รายวัน (วันที่ > บรรทัดขาย) · ตามเอกสาร (วันที่ > ใบละแถว) · ตามสินค้า (สินค้า > บรรทัด) · ตามลูกค้า (ลูกค้า > บรรทัด)
//        ของแถม รวม/ไม่รวม/เฉพาะของแถม · แสดงต้นทุนและกำไร · ค้นหาเลขที่เอกสาร/ลูกค้า/สินค้า
//   ราคาต่อหน่วย = ยอดก่อนส่วนลด ÷ จำนวนตามหน่วยในเอกสาร · แถวรวมกลุ่มแสดงจำนวน/ราคาเฉลี่ยเมื่อทุกบรรทัดใช้หน่วยเดียวกัน
//   backend: GET /so/sales_daily (บรรทัดขายทั้งหมด สูงสุด 20,000 บรรทัด)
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
import '../../utils/date_utils.dart';

import '../../im/models/im_uom.dart';
const _layouts = ['day', 'doc', 'item', 'customer'];
const _thDays = ['จ.', 'อ.', 'พ.', 'พฤ.', 'ศ.', 'ส.', 'อา.'];
const _enDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _freeColor = Color(0xFF8A5A00);
const _returnColor = Color(0xFFB3261E);

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

String _layoutName(String l, bool e) => switch (l) {
      'doc' => e ? 'By document' : 'ตามเอกสาร',
      'item' => e ? 'Sales history by item' : 'ประวัติตามสินค้า',
      'customer' => e ? 'Sales history by customer' : 'ประวัติตามลูกค้า',
      _ => e ? 'Daily (line detail)' : 'รายวัน (รายบรรทัด)',
    };

/// บรรทัดขายหนึ่งบรรทัดจาก API
class _L {
  final Map<String, dynamic> r;
  _L(this.r);
  DateTime get date => parseLocalDateNullable(r['doc_date']) ?? DateTime(2000);
  String get dateKey => '${r['doc_date']}';
  String get docKey => '${r['doc_key']}';
  String get docNo => '${r['doc_no'] ?? ''}';
  String get arDocNo => '${r['ar_doc_no'] ?? ''}';
  String get custCode => '${r['customer_code'] ?? ''}';
  String custName(bool e) {
    final en = '${r['customer_name_en'] ?? ''}'.trim();
    return e && en.isNotEmpty ? en : '${r['customer_name_th'] ?? ''}';
  }

  String cust(bool e) => [custCode, custName(e)].where((s) => s.isNotEmpty).join('  ');
  String get itemCode => '${r['item_code'] ?? ''}';
  String itemName(bool e) {
    final en = '${r['item_name_en'] ?? ''}'.trim();
    return e && en.isNotEmpty ? en : '${r['item_name'] ?? ''}';
  }

  String item(bool e) => [itemCode, itemName(e), if (free) (e ? '[free]' : '[แถม]')].where((s) => s.isNotEmpty).join('  ');
  String get itemKey => itemCode.isNotEmpty ? 'c:$itemCode' : 'n:${r['item_name'] ?? ''}';
  bool get free => r['is_free'] == true;
  String get unit => '${r['unit_code'] ?? ''}';
  String unitName(bool e) => uomNameOf(r, e, 'unit');
  double get qty => arNum(r['qty']);
  double get gross => arNum(r['gross']);
  double get discount => arNum(r['discount']);
  double get net => arNum(r['net']);
  double get vat => arNum(r['vat']);
  double get cost => arNum(r['cost']);
  bool get isReturn => r['sys_doc_type'] == '35' || r['sys_doc_type'] == '40' || r['sys_doc_type'] == '50' || r['sys_doc_type'] == '55' || net < 0;
  String get sp => '${r['salesperson'] ?? ''}';
  String docType(bool e) {
    final en = '${r['doc_name_en'] ?? ''}'.trim();
    return '${r['doc_code'] ?? ''}  ${e && en.isNotEmpty ? en : (r['doc_name'] ?? '')}'.trim();
  }

  bool matches(String q) {
    if (q.isEmpty) return true;
    for (final s in [docNo, arDocNo, custCode, '${r['customer_name_th'] ?? ''}', '${r['customer_name_en'] ?? ''}', itemCode, '${r['item_name'] ?? ''}', '${r['item_name_en'] ?? ''}', sp]) {
      if (s.toLowerCase().contains(q)) return true;
    }
    return false;
  }
}

/// ยอดรวมของกลุ่มบรรทัด
class _Sum {
  double qty = 0, gross = 0, discount = 0, net = 0, vat = 0, cost = 0;
  final Set<String> units = {};
  _L? first;
  int n = 0;
  void add(_L l) {
    qty += l.qty;
    gross += l.gross;
    discount += l.discount;
    net += l.net;
    vat += l.vat;
    cost += l.cost;
    units.add(l.unit);
    first ??= l;
    n++;
  }

  bool get oneUnit => units.length == 1;
  double get gp => net - cost;
  double? get gpPct => net.abs() < 0.005 ? null : gp / net * 100;
  double? get price => oneUnit && qty.abs() > 0.0000001 && gross.abs() >= 0.005 ? gross / qty : null;
}

class SoSalesDailyScreen extends StatefulWidget {
  const SoSalesDailyScreen({super.key});
  @override
  State<SoSalesDailyScreen> createState() => _State();
}

class _State extends State<SoSalesDailyScreen> {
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
  String _layout = 'day', _free = 'all';
  bool _srcIm = true, _srcAr = true, _srcShip = false, _showCost = false;
  final _search = TextEditingController();

  // ผลที่ประมวลผลแล้ว
  List<_L> _lines = [];
  bool _truncated = false, _bySp = false;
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
    _ar.dispose();
    _im.dispose();
    _search.dispose();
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
      final j = await soGet('sales_daily', _params());
      if (!mounted) return;
      setState(() {
        _lines = [for (final x in (j['rows'] as List? ?? const [])) _L(Map<String, dynamic>.from(x as Map))];
        _truncated = j['truncated'] == true;
        _limit = arNum(j['limit']).toInt();
        _bySp = j['by_salesperson'] == true;
        _generated = true;
        _runCond = [
          '${e ? 'Date' : 'วันที่'} ${_ymd(_from, e)} - ${_ymd(_to, e)}',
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
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
      if (_truncated) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e ? 'Showing the first $_limit lines only — narrow the date range or filters' : 'แสดงเพียง $_limit บรรทัดแรก — กรุณาลดช่วงวันที่หรือเพิ่มเงื่อนไข'), backgroundColor: Colors.orange.shade800));
      }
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
        'l': _layout,
        'f': _free,
        'cost': _showCost,
        'src': [_srcIm, _srcAr, _srcShip],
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
      _layout = _layouts.contains(p['l']) ? '${p['l']}' : 'day';
      _free = const ['all', 'none', 'only'].contains(p['f']) ? '${p['f']}' : 'all';
      _showCost = p['cost'] == true;
      final src = (p['src'] as List?) ?? const [true, true, false];
      _srcIm = src.isNotEmpty && src[0] == true;
      _srcAr = src.length > 1 && src[1] == true;
      _srcShip = src.length > 2 && src[2] == true;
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
      (e ? 'Today' : 'วันนี้', today, today),
      (e ? 'Yesterday' : 'เมื่อวาน', today.subtract(const Duration(days: 1)), today.subtract(const Duration(days: 1))),
      (e ? 'This week' : 'สัปดาห์นี้', today.subtract(Duration(days: today.weekday - 1)), today),
      (e ? 'Month to date' : 'ต้นเดือนถึงวันนี้', DateTime(n.year, n.month, 1), today),
      (e ? 'Last month' : 'เดือนก่อน', DateTime(n.year, n.month - 1, 1), DateTime(n.year, n.month, 0)),
      (e ? 'Year to date' : 'ต้นปีถึงวันนี้', DateTime(n.year, 1, 1), today),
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
        ReportFilterCard(no: 6, title: e ? 'Data sources' : 'แหล่งข้อมูล', color: ImKit.gMore, children: [
          ReportCheck(e ? 'Stock sales (IM, with cost)' : 'ขายสินค้า (IM มีต้นทุน)', _srcIm, (v) => setState(() => _srcIm = v)),
          ReportCheck(e ? 'AR invoices / notes entered in AR' : 'ใบแจ้งหนี้/เพิ่มหนี้/ลดหนี้ที่บันทึกใน AR', _srcAr, (v) => setState(() => _srcAr = v), hint: e ? 'services and billing of delivery notes — no cost' : 'งานบริการ และวางบิลจากใบส่งของ — ไม่มีต้นทุน'),
          ReportCheck(e ? 'Shipped, not yet invoiced (cost only)' : 'ส่งของแล้วยังไม่วางบิล (มีแต่ต้นทุน)', _srcShip, (v) => setState(() => _srcShip = v), hint: e ? 'shows deliveries still waiting for an invoice' : 'แสดงใบส่งของที่ยังรอออกใบแจ้งหนี้'),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_sales_daily', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Daily Sales & Sales History' : 'รายวันขายและประวัติการขาย'));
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

  void _set(VoidCallback f) => setState(() {
        f();
        _version++;
      });

  Widget _toolbar(bool e) => Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Layout:' : 'รูปแบบ:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
        for (final l in _layouts) ReportChip(_layoutName(l, e), _layout == l, () => _set(() => _layout = l)),
        const SizedBox(width: 12),
        Text(e ? 'Free goods:' : 'ของแถม:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
        for (final f in const ['all', 'none', 'only'])
          ReportChip(
              switch (f) {
                'none' => e ? 'Exclude' : 'ไม่รวม',
                'only' => e ? 'Free goods only' : 'เฉพาะของแถม',
                _ => e ? 'Include' : 'รวม',
              },
              _free == f,
              () => _set(() => _free = f)),
        const SizedBox(width: 12),
        ReportChip(e ? 'Show cost & gross profit' : 'แสดงต้นทุนและกำไร', _showCost, () => _set(() => _showCost = !_showCost)),
        const SizedBox(width: 12),
        SizedBox(
          width: 260,
          height: 34,
          child: TextField(
            controller: _search,
            onChanged: (_) => _set(() {}),
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              isDense: true,
              hintText: e ? 'Search doc no. / customer / item' : 'ค้นหาเลขที่ / ลูกค้า / สินค้า',
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: _search.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => _set(_search.clear)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
            ),
          ),
        ),
      ]);

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final q = _search.text.trim().toLowerCase();
    final lines = _lines.where((l) => (_free == 'all' || (_free == 'only') == l.free) && l.matches(q)).toList();
    final cost = _showCost;

    // ── คอลัมน์ตามรูปแบบ ──
    final qtyCols = [
      ArCol(e ? 'Qty' : 'จำนวน', 2.2, fmt: ArFmt.qty),
      ArCol(e ? 'Unit' : 'หน่วย', 1.6),
      ArCol(e ? 'Unit price' : 'ราคา/หน่วย', 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Discount' : 'ส่วนลด', 2.4, fmt: ArFmt.money),
      ArCol(e ? 'Net sales' : 'ยอดขายสุทธิ', 3, fmt: ArFmt.money),
    ];
    final costCols = [
      if (cost) ArCol(e ? 'Cost' : 'ต้นทุน', 2.8, fmt: ArFmt.money),
      if (cost) ArCol(e ? 'Gross profit' : 'กำไรขั้นต้น', 2.8, fmt: ArFmt.money),
      if (cost) const ArCol('%', 1.6, fmt: ArFmt.pct),
    ];
    final spCol = ArCol(e ? 'Salesperson' : 'พนักงานขาย', 2.4);
    List<Object?> costCells(_Sum s) => [if (cost) s.cost, if (cost) s.gp, if (cost) s.gpPct];
    List<Object?> qtyCells(_Sum s) => [s.oneUnit ? s.qty : null, s.oneUnit ? s.first!.unitName(e) : '', s.price, s.discount, s.net];
    _Sum one(_L l) => _Sum()..add(l);
    Color? colorOf(_L l) => l.isReturn ? _returnColor : (l.free ? _freeColor : null);

    final cols = <ArCol>[];
    final rows = <ArRow>[];
    final total = _Sum();
    for (final l in lines) {
      total.add(l);
    }

    String dayLabel(DateTime d, int n) => '${_ymd(d, e)} ${e ? _enDays[d.weekday - 1] : _thDays[d.weekday - 1]}  ($n ${e ? 'lines' : 'บรรทัด'})';

    // กลุ่มตามคีย์ รักษาลำดับ
    Map<String, List<_L>> groupBy(Iterable<_L> src, String Function(_L) key) {
      final m = <String, List<_L>>{};
      for (final l in src) {
        (m[key(l)] ??= []).add(l);
      }
      return m;
    }

    switch (_layout) {
      case 'doc':
        cols.addAll([
          ArCol(e ? 'Date / Doc no.' : 'วันที่ / เลขที่เอกสาร', 5),
          ArCol(e ? 'Doc type' : 'ประเภทเอกสาร', 4),
          ArCol(e ? 'Customer' : 'ลูกค้า', 8),
          ArCol(e ? 'Lines' : 'บรรทัด', 1.4, fmt: ArFmt.int),
          ArCol(e ? 'Before discount' : 'ก่อนส่วนลด', 3, fmt: ArFmt.money),
          ArCol(e ? 'Discount' : 'ส่วนลด', 2.4, fmt: ArFmt.money),
          ArCol(e ? 'Net sales' : 'ยอดขายสุทธิ', 3, fmt: ArFmt.money),
          ArCol(e ? 'VAT' : 'ภาษีขาย', 2.4, fmt: ArFmt.money),
          ArCol(e ? 'Total' : 'รวมเงิน', 3, fmt: ArFmt.money),
          ...costCols,
          spCol,
        ]);
        List<Object?> docCells(Object first, String type, String cust, _Sum s, String sp) =>
            [first, type, cust, s.n, s.gross, s.discount, s.net, s.vat, s.net + s.vat, ...costCells(s), sp];
        final days = groupBy(lines, (l) => l.dateKey);
        for (final d in days.entries) {
          final ds = _Sum();
          for (final l in d.value) {
            ds.add(l);
          }
          final docs = groupBy(d.value, (l) => l.docKey);
          rows.add(ArRow(ArRowKind.group, [
            '${_ymd(d.value.first.date, e)} ${e ? _enDays[d.value.first.date.weekday - 1] : _thDays[d.value.first.date.weekday - 1]}  (${docs.length} ${e ? 'docs' : 'ใบ'})',
            '',
            '',
            ...docCells('', '', '', ds, '').skip(3),
          ]));
          for (final doc in docs.values) {
            final s = _Sum();
            for (final l in doc) {
              s.add(l);
            }
            final f = doc.first;
            final no = f.arDocNo.isNotEmpty && f.arDocNo != f.docNo ? '${f.docNo} / ${f.arDocNo}' : f.docNo;
            rows.add(ArRow(ArRowKind.detail, docCells(no, f.docType(e), f.cust(e), s, f.sp), indent: 1, customerCode: 'DOC:${f.docNo}', customerName: no, color: s.net < 0 ? _returnColor : null));
          }
        }
        if (rows.isNotEmpty) rows.add(ArRow(ArRowKind.total, docCells(e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', total, '')));
        break;
      case 'item':
      case 'customer':
        final byItem = _layout == 'item';
        cols.addAll([
          ArCol(byItem ? (e ? 'Item / Date' : 'สินค้า / วันที่') : (e ? 'Customer / Date' : 'ลูกค้า / วันที่'), 5),
          ArCol(e ? 'Doc no.' : 'เลขที่เอกสาร', 3.6),
          ArCol(byItem ? (e ? 'Customer' : 'ลูกค้า') : (e ? 'Item' : 'สินค้า'), 8),
          ...qtyCols,
          ...costCols,
          spCol,
        ]);
        final groups = groupBy(lines, (l) => byItem ? l.itemKey : '${l.r['customer_id']}');
        final keys = groups.keys.toList()
          ..sort((a, b) {
            final la = groups[a]!.first, lb = groups[b]!.first;
            return byItem ? la.item(e).compareTo(lb.item(e)) : la.custCode.compareTo(lb.custCode);
          });
        for (final k in keys) {
          final g = groups[k]!;
          final s = _Sum();
          for (final l in g) {
            s.add(l);
          }
          final f = g.first;
          final label = byItem ? [f.itemCode, f.itemName(e)].where((x) => x.isNotEmpty).join('  ') : f.cust(e);
          rows.add(ArRow(ArRowKind.group, ['$label  (${g.length})', '', '', ...qtyCells(s), ...costCells(s), '']));
          for (final l in g) {
            rows.add(ArRow(ArRowKind.detail, [_ymd(l.date, e), l.docNo, byItem ? l.cust(e) : l.item(e), ...qtyCells(one(l)), ...costCells(one(l)), l.sp], indent: 1, color: colorOf(l)));
          }
        }
        if (rows.isNotEmpty) rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', ...qtyCells(total), ...costCells(total), '']));
        break;
      default: // day
        cols.addAll([
          ArCol(e ? 'Date / Doc no.' : 'วันที่ / เลขที่เอกสาร', 5),
          ArCol(e ? 'Customer' : 'ลูกค้า', 7),
          ArCol(e ? 'Item' : 'สินค้า', 7.5),
          ...qtyCols,
          ...costCols,
          spCol,
        ]);
        final days = groupBy(lines, (l) => l.dateKey);
        for (final d in days.values) {
          final s = _Sum();
          for (final l in d) {
            s.add(l);
          }
          rows.add(ArRow(ArRowKind.group, [dayLabel(d.first.date, d.length), '', '', ...qtyCells(s), ...costCells(s), '']));
          String? prevDoc;
          for (final l in d) {
            final first = l.docKey != prevDoc;
            prevDoc = l.docKey;
            rows.add(ArRow(ArRowKind.detail, [first ? l.docNo : '', first ? l.cust(e) : '', l.item(e), ...qtyCells(one(l)), ...costCells(one(l)), first ? l.sp : ''], indent: 1, color: colorOf(l)));
          }
        }
        if (rows.isNotEmpty) rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', ...qtyCells(total), ...costCells(total), '']));
    }

    // ── ตัวเลขสรุป (ตามบรรทัดที่แสดง) ──
    final docs = lines.map((l) => l.docKey).toSet().length;
    final custs = lines.map((l) => l.r['customer_id']).toSet().length;
    final freeLines = lines.where((l) => l.free).toList();
    final freeCost = freeLines.fold(0.0, (a, l) => a + l.cost);
    final returns = lines.where((l) => l.net < 0).fold(0.0, (a, l) => a + l.net);
    final days = lines.map((l) => l.dateKey).toSet().length;
    final kpis = [
      ImKpi(e ? 'Net sales' : 'ยอดขายสุทธิ', '${arMoney.format(total.net)} $base', '${e ? 'VAT' : 'ภาษีขาย'} ${arMoney.format(total.vat)}'),
      ImKpi(e ? 'Documents / lines' : 'เอกสาร / บรรทัด', '$docs / ${lines.length}', '$days ${e ? 'days with sales' : 'วันที่มีขาย'}${days > 0 ? ' · ${e ? 'avg' : 'เฉลี่ย'} ${arMoney.format(total.net / days)}/${e ? 'day' : 'วัน'}' : ''}'),
      ImKpi(e ? 'Customers' : 'ลูกค้า', '$custs', docs > 0 ? '${e ? 'avg' : 'เฉลี่ย'} ${arMoney.format(total.net / docs)}/${e ? 'doc' : 'ใบ'}' : ''),
      ImKpi(e ? 'Discount' : 'ส่วนลด', arMoney.format(total.discount), total.gross.abs() < 0.005 ? '' : '${(total.discount / total.gross * 100).toStringAsFixed(1)}% ${e ? 'of gross' : 'ของยอดก่อนส่วนลด'}'),
      ImKpi(e ? 'Free goods' : 'ของแถม', '${freeLines.length} ${e ? 'lines' : 'บรรทัด'}', '${e ? 'cost' : 'ต้นทุน'} ${arMoney.format(freeCost)}', onTap: freeLines.isEmpty ? null : () => _set(() => _free = 'only')),
      if (cost)
        ImKpi(e ? 'Gross profit' : 'กำไรขั้นต้น', arMoney.format(total.gp), total.gpPct == null ? '' : '${total.gpPct!.toStringAsFixed(1)}%', warn: total.gp < 0)
      else
        ImKpi(e ? 'Returns / credit notes' : 'รับคืน / ลดหนี้', arMoney.format(-returns), '', warn: returns < 0),
    ];

    return ArReportResult(
      key: const ValueKey('sosalesdaily'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: '$title · ${_layoutName(_layout, e)}',
      fileTh: 'รายวันขาย',
      fileEn: 'DailySales',
      condition: [
        _runCond,
        if (_free != 'all') _free == 'only' ? (e ? 'free goods only' : 'เฉพาะของแถม') : (e ? 'excl. free goods' : 'ไม่รวมของแถม'),
        if (q.isNotEmpty) '${e ? 'search' : 'ค้นหา'}: ${_search.text.trim()}',
      ].join('  |  '),
      summary: [
        '${lines.length} ${e ? 'lines' : 'บรรทัด'} · $docs ${e ? 'documents' : 'เอกสาร'}',
        '${e ? 'net' : 'ยอดสุทธิ'} ${arMoney.format(total.net)}',
        if (cost) '${e ? 'gross profit' : 'กำไรขั้นต้น'} ${arMoney.format(total.gp)}',
        if (_bySp) e ? 'split by salesperson share' : 'แบ่งยอดตามสัดส่วนพนักงานขาย',
        if (_truncated) e ? 'first $_limit lines only' : 'แสดงเพียง $_limit บรรทัดแรก',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No sales match the conditions' : 'ไม่มีรายการขายตามเงื่อนไข',
      // ตามเอกสาร: กดเลขที่ = ดูบรรทัดของเอกสารนั้นในรูปแบบรายวัน
      onCustomer: (code, name) {
        if (!code.startsWith('DOC:')) return;
        _set(() {
          _layout = 'day';
          _search.text = code.substring(4);
        });
      },
    );
  }
}
