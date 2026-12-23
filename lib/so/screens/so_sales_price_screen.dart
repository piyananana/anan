// lib/so/screens/so_sales_price_screen.dart — ขายตรงตามรายการราคาหรือไม่ บนชุดรายงานกลาง
// (user 2026-12-19 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 2 รายงานที่ 1)
//   ทดแทนรายงานระบบเดิม: การเปลี่ยนแปลงราคาขาย
//   คำถาม: ราคาที่ขายจริงต่างจากตารางราคาของลูกค้าเท่าไร ใครให้ราคาต่ำบ่อย
//   ซ้าย: ช่วงวันที่ · ลูกค้า/พนักงานขาย · ประเภทธุรกิจ/เขตการขาย · สินค้า · คลัง · ตัวเลือก · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + แถบเครื่องมือ (เปลี่ยนได้โดยไม่ประมวลผลใหม่):
//        จัดกลุ่ม พนักงานขาย / สินค้า / ลูกค้า / รายบรรทัด · เทียบราคาก่อนส่วนลด หรือหลังส่วนลด · สถานะ ต่ำกว่า/สูงกว่า/ตรง/ไม่มีราคาในตาราง
//        แถวกลุ่ม: กดชื่อ = ดูรายบรรทัดของกลุ่มนั้น
//   ราคาตามตาราง = ราคาที่ระบบจะเสนอ ณ วันที่เอกสาร (ตารางของลูกค้า > ตาราง default, โปรโมชั่น, ขั้นจำนวน, หน่วย, รวม/ไม่รวม VAT)
//   ผลต่างมูลค่า = (ราคาจริง - ราคาตามตาราง) × จำนวน เป็นเงินบาทไม่รวม VAT — ติดลบ = ขายต่ำกว่าตาราง
//   backend: GET /so/sales_price_check (เฉพาะบรรทัดขายสินค้าใน IM ไม่รวมของแถม/คืน/ลดหนี้)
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
import '../../im/models/im_uom.dart';

const _layouts = ['salesperson', 'item', 'customer', 'lines'];
const _belowBg = Color(0xFFFBE3E1), _aboveBg = Color(0xFFE2F2E5), _noListBg = Color(0xFFF1F3F5);

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

String _layoutName(String l, bool e) => switch (l) {
      'item' => e ? 'By item' : 'ตามสินค้า',
      'customer' => e ? 'By customer' : 'ตามลูกค้า',
      'lines' => e ? 'Line detail' : 'รายบรรทัด',
      _ => e ? 'By salesperson' : 'ตามพนักงานขาย',
    };

enum _St { below, above, equal, noList }

/// บรรทัดขาย (แถวละพนักงานขายหนึ่งคน)
class _L {
  final Map<String, dynamic> r;
  _L(this.r);
  String get lineKey => '${r['im_detail_id']}';
  double get share => r['share_factor'] == null ? 1 : arNum(r['share_factor']);
  double get qty => arNum(r['uom_qty']);
  double get price => arNum(r['price']);
  double get netPrice => arNum(r['net_price']);
  double? get list => r['list_price'] == null ? null : arNum(r['list_price']);
  double get netLc => arNum(r['net_lc']);
  double get rate => r['exchange_rate'] == null ? 1 : arNum(r['exchange_rate']);
  double get vatDiv => r['doc_incl'] == true && arNum(r['vat_rate']) > 0 ? 1 + arNum(r['vat_rate']) / 100 : 1;
  double actual(bool net) => net ? netPrice : price;
  _St st(bool net) {
    final l = list;
    if (l == null) return _St.noList;
    final d = actual(net) - l;
    if (d.abs() < 0.005) return _St.equal;
    return d < 0 ? _St.below : _St.above;
  }

  double? diffPct(bool net) {
    final l = list;
    return l == null || l.abs() < 0.0001 ? null : (actual(net) - l) / l * 100;
  }

  /// ผลต่างมูลค่า (บาท ไม่รวม VAT) ทั้งบรรทัด
  double variance(bool net) {
    final l = list;
    return l == null ? 0 : (actual(net) - l) * qty * rate / vatDiv;
  }

  String name(String th, String en, bool e) {
    final x = '${r[en] ?? ''}'.trim();
    return e && x.isNotEmpty ? x : '${r[th] ?? ''}';
  }

  String cust(bool e) => '${r['customer_code'] ?? ''}  ${name('customer_name_th', 'customer_name_en', e)}'.trim();
  String item(bool e) => '${r['item_code'] ?? ''}  ${name('item_name', 'item_name_en', e)}'.trim();
  String sp(bool e) => r['salesperson_id'] == null ? (e ? '(no salesperson)' : '(ไม่ระบุพนักงานขาย)') : '${r['salesperson_code'] ?? ''}  ${name('salesperson_name', 'salesperson_name_en', e)}'.trim();
  String key(String layout) => switch (layout) {
        'item' => '${r['item_id']}',
        'customer' => '${r['customer_id']}',
        _ => '${r['salesperson_id'] ?? ''}',
      };
  String label(String layout, bool e) => switch (layout) { 'item' => item(e), 'customer' => cust(e), _ => sp(e) };
}

class _G {
  final String key, label;
  int lines = 0, checked = 0, below = 0, above = 0, noList = 0;
  double net = 0, varBelow = 0, varAbove = 0;
  _G(this.key, this.label);
  double? get belowPct => checked == 0 ? null : below / checked * 100;
}

class SoSalesPriceScreen extends StatefulWidget {
  const SoSalesPriceScreen({super.key});
  @override
  State<SoSalesPriceScreen> createState() => _State();
}

class _State extends State<SoSalesPriceScreen> {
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
  String _layout = 'salesperson', _status = 'all', _sort = 'below';
  bool _net = true, _ship = true;
  (String, String, String)? _focus; // (layout, key, label) เมื่อกดแถวกลุ่มแล้วดูรายบรรทัด

  List<_L> _rows = [];
  bool _truncated = false;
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
        'sources': _ship ? 'IM,IM_SHIP' : 'IM',
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
      };

  String _lookupLabel(String th, String en, List<ArLookup> list, Set<int> sel, bool e) => sel.isEmpty ? '' : '${e ? en : th}: ${list.where((x) => sel.contains(x.id)).map((x) => x.code).join(', ')}';

  Future<void> _generate() async {
    final e = _isEnglish;
    if (_to.isBefore(_from)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'The start date is after the end date' : 'วันที่เริ่มต้องไม่เกินวันที่สิ้นสุด'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final j = await soGet('sales_price_check', _params());
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) _L(Map<String, dynamic>.from(x as Map))];
        _truncated = j['truncated'] == true;
        _limit = arNum(j['limit']).toInt();
        _generated = true;
        _focus = null;
        _runCond = [
          '${e ? 'Date' : 'วันที่'} ${_ymd(_from, e)} - ${_ymd(_to, e)}',
          _ar.label(e, currency: false),
          _lookupLabel('ประเภทธุรกิจ', 'Business type', _btList, _bt, e),
          _lookupLabel('เขตการขาย', 'Territory', _trList, _tr, e),
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          if (!_ship) e ? 'invoiced only' : 'เฉพาะที่ออกใบแจ้งหนี้แล้ว',
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
      if (_truncated) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e ? 'Showing the first $_limit rows only — narrow the date range or filters' : 'แสดงเพียง $_limit แถวแรก — กรุณาลดช่วงวันที่หรือเพิ่มเงื่อนไข'), backgroundColor: Colors.orange.shade800));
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
        'net': _net,
        'ship': _ship,
        's': _sort,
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
      _layout = _layouts.contains(p['l']) ? '${p['l']}' : 'salesperson';
      _net = p['net'] != false;
      _ship = p['ship'] != false;
      _sort = const ['below', 'variance', 'net', 'code'].contains(p['s']) ? '${p['s']}' : 'below';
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
    ];
    return ReportFilterCard(no: 1, title: e ? 'Period' : 'ช่วงเวลา', color: ImKit.gDoc, children: [
      ReportLabel(e ? 'Sales document date' : 'วันที่เอกสารขาย'),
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
        ArFilterCard(filter: _ar, no: 2, isEnglish: e, onChanged: () => setState(() {}), showCurrency: false, salespersonLabel: e ? 'Salesperson' : 'พนักงานขาย'),
        ReportFilterCard(no: 3, title: e ? 'Customer classification' : 'จำแนกลูกค้า', color: ImKit.gParty, children: [
          ReportLabel(e ? 'Business type' : 'ประเภทธุรกิจ'),
          _chips(_btList, _bt, e),
          ReportLabel(e ? 'Sales territory (includes sub-territories)' : 'เขตการขาย (รวมเขตย่อย)'),
          _chips(_trList, _tr, e),
        ]),
        ImItemFilterCard(filter: _im, no: 4, isEnglish: e, onChanged: () => setState(() {}), showCosting: false, showBrand: true),
        PoWarehouseCard(no: 5, isEnglish: e, selected: _wh, onChanged: () => setState(() {}), label: e ? 'Warehouse' : 'คลัง'),
        ReportFilterCard(no: 6, title: e ? 'Options' : 'ตัวเลือก', color: ImKit.gMore, children: [
          ReportCheck(e ? 'Include delivered, not yet invoiced' : 'รวมใบส่งของที่ยังไม่ออกใบแจ้งหนี้', _ship, (v) => setState(() => _ship = v)),
          Text(e ? 'Checks stock sales lines in IM only; free goods, returns and services entered in AR are excluded' : 'ตรวจเฉพาะบรรทัดขายสินค้าใน IM ไม่รวมของแถม รับคืน/ลดหนี้ และงานบริการที่บันทึกใน AR',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_sales_price', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Selling Price vs Price List' : 'ขายตรงตามรายการราคาหรือไม่'));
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

  String _stName(_St s, bool e) => switch (s) {
        _St.below => e ? 'Below list' : 'ต่ำกว่าตาราง',
        _St.above => e ? 'Above list' : 'สูงกว่าตาราง',
        _St.equal => e ? 'At list' : 'ตรงตาราง',
        _St.noList => e ? 'No list price' : 'ไม่มีราคาในตาราง',
      };

  Widget _toolbar(bool e, Map<String, int> counts) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Group:' : 'จัดกลุ่ม:', style: label),
        for (final l in _layouts) ReportChip(_layoutName(l, e), _layout == l && _focus == null, () => _set(() {
              _layout = l;
              _focus = null;
            })),
        const SizedBox(width: 12),
        Text(e ? 'Compare:' : 'เทียบ:', style: label),
        ReportChip(e ? 'Price after discounts' : 'ราคาหลังส่วนลด', _net, () => _set(() => _net = true)),
        ReportChip(e ? 'Price before discount' : 'ราคาก่อนส่วนลด', !_net, () => _set(() => _net = false)),
        if (_layout != 'lines' || _focus != null) ...[
          const SizedBox(width: 12),
          Text(e ? 'Sort:' : 'เรียง:', style: label),
          for (final s in const ['below', 'variance', 'net', 'code'])
            ReportChip(
                switch (s) {
                  'variance' => e ? 'Largest shortfall' : 'ขาดจากตารางมากไปน้อย',
                  'net' => e ? 'Sales' : 'ยอดขายมากไปน้อย',
                  'code' => e ? 'By code' : 'ตามรหัส',
                  _ => e ? 'Most often below' : 'ต่ำกว่าตารางบ่อยสุด',
                },
                _sort == s,
                () => _set(() => _sort = s)),
        ],
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Lines:' : 'บรรทัด:', style: label),
        ReportChip('${e ? 'All' : 'ทั้งหมด'} (${counts['all'] ?? 0})', _status == 'all', () => _set(() => _status = 'all')),
        for (final s in _St.values) ReportChip('${_stName(s, e)} (${counts[s.name] ?? 0})', _status == s.name, () => _set(() => _status = s.name)),
        if (_focus != null) ...[
          const SizedBox(width: 12),
          InputChip(
            label: Text('${_layoutName(_focus!.$1, e)}: ${_focus!.$3}', style: const TextStyle(fontSize: 12)),
            onDeleted: () => _set(() {
              _layout = _focus!.$1;
              _focus = null;
            }),
          ),
        ],
      ]),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final net = _net;
    // แถวต่อบรรทัด (ไม่แยกพนักงานขาย) — ใช้กับสินค้า/ลูกค้า/รายบรรทัดและตัวเลขสรุป
    final seen = <String>{};
    final uniq = [for (final l in _rows) if (seen.add(l.lineKey)) l];
    bool stOk(_L l) => _status == 'all' || l.st(net).name == _status;
    final counts = <String, int>{'all': uniq.length};
    for (final l in uniq) {
      counts[l.st(net).name] = (counts[l.st(net).name] ?? 0) + 1;
    }

    final cols = <ArCol>[];
    final rows = <ArRow>[];
    final showLines = _layout == 'lines' || _focus != null;
    if (showLines) {
      final src = _focus == null ? uniq : (_focus!.$1 == 'salesperson' ? _rows : uniq).where((l) => l.key(_focus!.$1) == _focus!.$2).toList();
      final list = src.where(stOk).toList();
      cols.addAll([
        ArCol(e ? 'Date' : 'วันที่', 2.6),
        ArCol(e ? 'Document' : 'เอกสาร', 3.4),
        ArCol(e ? 'Customer' : 'ลูกค้า', 6.5),
        ArCol(e ? 'Item' : 'สินค้า', 6.5),
        ArCol(e ? 'Qty' : 'จำนวน', 2, fmt: ArFmt.qty),
        ArCol(e ? 'Unit' : 'หน่วย', 1.5),
        ArCol(e ? 'Price list' : 'ตารางราคา', 2.6),
        ArCol(e ? 'List price' : 'ราคาตามตาราง', 2.6, fmt: ArFmt.money),
        ArCol(e ? 'Price' : 'ราคาขาย', 2.6, fmt: ArFmt.money),
        ArCol(e ? 'After discount' : 'หลังส่วนลด', 2.6, fmt: ArFmt.money),
        ArCol(e ? 'Diff %' : 'ต่าง %', 1.8, fmt: ArFmt.pct, blankZero: false),
        ArCol('${e ? 'Variance' : 'ผลต่าง'} ($base)', 2.8, fmt: ArFmt.money),
        ArCol(e ? 'Salesperson' : 'พนักงานขาย', 3.2),
        ArCol(e ? 'Status' : 'สถานะ', 2.6),
      ]);
      double tVar = 0;
      for (final l in list) {
        final s = l.st(net);
        final f = _focus?.$1 == 'salesperson' ? l.share : 1.0;
        tVar += l.variance(net) * f;
        final pl = '${l.r['price_list_code'] ?? ''}${l.r['price_type'] == 'PROMOTION' ? (e ? ' promo' : ' โปร') : ''}${l.r['from_so'] == true ? (e ? ' (SO)' : ' (SO)') : ''}';
        rows.add(ArRow(ArRowKind.detail, [
          arDate(l.r['doc_date']),
          '${l.r['doc_no'] ?? ''}',
          l.cust(e),
          l.item(e),
          l.qty,
          uomNameOf(l.r, e),
          pl,
          l.list,
          l.price,
          l.netPrice,
          l.diffPct(net),
          l.list == null ? null : l.variance(net) * f,
          l.sp(e),
          _stName(s, e),
        ], color: s == _St.below ? ImKit.red : null));
      }
      if (rows.isNotEmpty) {
        rows.add(ArRow(ArRowKind.total, [e ? 'Total' : 'รวม', '${list.length} ${e ? 'lines' : 'บรรทัด'}', '', '', null, '', '', null, null, null, null, tVar, '', '']));
      }
    } else {
      final src = _layout == 'salesperson' ? _rows : uniq;
      final groups = <String, _G>{};
      for (final l in src) {
        final g = groups.putIfAbsent(l.key(_layout), () => _G(l.key(_layout), l.label(_layout, e)));
        final f = _layout == 'salesperson' ? l.share : 1.0;
        final s = l.st(net);
        g.lines++;
        g.net += l.netLc * f;
        if (s == _St.noList) {
          g.noList++;
        } else {
          g.checked++;
          final v = l.variance(net) * f;
          if (s == _St.below) {
            g.below++;
            g.varBelow += v;
          } else if (s == _St.above) {
            g.above++;
            g.varAbove += v;
          }
        }
      }
      var list = groups.values.where((g) => switch (_status) {
            'below' => g.below > 0,
            'above' => g.above > 0,
            'noList' => g.noList > 0,
            'equal' => g.checked - g.below - g.above > 0,
            _ => true,
          }).toList();
      list.sort((a, b) => switch (_sort) {
            'variance' => a.varBelow.compareTo(b.varBelow),
            'net' => b.net.compareTo(a.net),
            'code' => a.label.compareTo(b.label),
            _ => b.below != a.below ? b.below.compareTo(a.below) : a.varBelow.compareTo(b.varBelow),
          });
      cols.addAll([
        ArCol(_layoutName(_layout, e).replaceFirst(e ? 'By ' : 'ตาม', ''), 8),
        ArCol(e ? 'Lines' : 'บรรทัด', 1.6, fmt: ArFmt.int),
        ArCol(e ? 'With list price' : 'มีราคาในตาราง', 2, fmt: ArFmt.int),
        ArCol(e ? 'Below list' : 'ต่ำกว่าตาราง', 2, fmt: ArFmt.int),
        ArCol(e ? '% below' : '% ต่ำกว่า', 1.8, fmt: ArFmt.pct),
        ArCol(e ? 'Above list' : 'สูงกว่าตาราง', 2, fmt: ArFmt.int),
        ArCol(e ? 'No list price' : 'ไม่มีราคาในตาราง', 2.2, fmt: ArFmt.int),
        ArCol('${e ? 'Net sales' : 'ยอดขายสุทธิ'} ($base)', 3, fmt: ArFmt.money),
        ArCol(e ? 'Shortfall vs list' : 'ขาดจากตาราง', 3, fmt: ArFmt.money),
        ArCol(e ? 'Over list' : 'เกินตาราง', 3, fmt: ArFmt.money),
        ArCol(e ? 'Net variance' : 'ผลต่างสุทธิ', 3, fmt: ArFmt.money),
      ]);
      final t = _G('', e ? 'Grand total' : 'รวมทั้งสิ้น');
      for (final g in list) {
        rows.add(ArRow(ArRowKind.detail, [g.label, g.lines, g.checked, g.below, g.belowPct, g.above, g.noList, g.net, g.varBelow, g.varAbove, g.varBelow + g.varAbove],
            customerCode: 'G:${g.key}', customerName: g.label, color: g.below > 0 ? ImKit.red : null));
        t
          ..lines += g.lines
          ..checked += g.checked
          ..below += g.below
          ..above += g.above
          ..noList += g.noList
          ..net += g.net
          ..varBelow += g.varBelow
          ..varAbove += g.varAbove;
      }
      if (rows.isNotEmpty) {
        rows.add(ArRow(ArRowKind.total, [t.label, t.lines, t.checked, t.below, t.belowPct, t.above, t.noList, t.net, t.varBelow, t.varAbove, t.varBelow + t.varAbove]));
      }
    }

    // ตัวเลขสรุป (ทุกบรรทัด ไม่ขึ้นกับตัวกรองสถานะ)
    final checked = uniq.where((l) => l.list != null).toList();
    final below = checked.where((l) => l.st(net) == _St.below).toList();
    final above = checked.where((l) => l.st(net) == _St.above).toList();
    final belowVar = below.fold(0.0, (a, l) => a + l.variance(net)), aboveVar = above.fold(0.0, (a, l) => a + l.variance(net));
    final noList = uniq.length - checked.length;
    final atList = checked.length - below.length - above.length;
    final spBelow = <String>{for (final l in _rows) if (l.st(net) == _St.below) l.key('salesperson')};
    final kpis = [
      ImKpi(e ? 'Lines checked' : 'บรรทัดที่ตรวจ', '${checked.length} / ${uniq.length}', checked.isEmpty ? '' : '${(atList / checked.length * 100).toStringAsFixed(1)}% ${e ? 'at list price' : 'ตรงตาราง'}'),
      ImKpi(e ? 'Below list' : 'ต่ำกว่าตาราง', '${below.length}', '${arMoney.format(belowVar)} $base', warn: below.isNotEmpty, onTap: below.isEmpty ? null : () => _set(() => _status = 'below')),
      ImKpi(e ? 'Above list' : 'สูงกว่าตาราง', '${above.length}', '+${arMoney.format(aboveVar)}', onTap: above.isEmpty ? null : () => _set(() => _status = 'above')),
      ImKpi(e ? 'No list price' : 'ไม่มีราคาในตาราง', '$noList', e ? 'cannot be checked' : 'ตรวจไม่ได้', warn: noList > 0, onTap: noList == 0 ? null : () => _set(() => _status = 'noList')),
      ImKpi(e ? 'Salespeople below list' : 'พนักงานขายที่ให้ราคาต่ำ', '${spBelow.length}', e ? 'click to group by salesperson' : 'กดเพื่อดูตามพนักงานขาย',
          onTap: () => _set(() {
                _layout = 'salesperson';
                _focus = null;
                _status = 'below';
              })),
    ];

    return ArReportResult(
      key: const ValueKey('sosalesprice'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: '$title · ${_focus != null ? '${_layoutName(_focus!.$1, e)}: ${_focus!.$3}' : _layoutName(_layout, e)}',
      fileTh: 'ราคาขายเทียบตารางราคา',
      fileEn: 'PriceCompliance',
      condition: [
        _runCond,
        net ? (e ? 'compare price after discounts' : 'เทียบราคาหลังส่วนลด') : (e ? 'compare price before discount' : 'เทียบราคาก่อนส่วนลด'),
        if (_status != 'all') '${e ? 'lines' : 'บรรทัด'}: ${_stName(_St.values.byName(_status), e)}',
      ].join('  |  '),
      summary: [
        '${checked.length} ${e ? 'lines checked' : 'บรรทัดที่ตรวจ'}',
        '${e ? 'below list' : 'ต่ำกว่าตาราง'} ${below.length} (${arMoney.format(belowVar)})',
        '${e ? 'above list' : 'สูงกว่าตาราง'} ${above.length}',
        '${e ? 'no list price' : 'ไม่มีราคาในตาราง'} $noList',
        if (_truncated) e ? 'first $_limit rows only' : 'แสดงเพียง $_limit แถวแรก',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, counts),
      emptyText: e ? 'No stock sales lines match the conditions' : 'ไม่มีบรรทัดขายสินค้าตามเงื่อนไข',
      cellBg: showLines
          ? (ri, ci) {
              if (ci != 10 || ri >= rows.length || rows[ri].kind != ArRowKind.detail) return null;
              final st = rows[ri].cells[13];
              if (st == _stName(_St.below, e)) return _belowBg;
              if (st == _stName(_St.above, e)) return _aboveBg;
              if (st == _stName(_St.noList, e)) return _noListBg;
              return null;
            }
          : (ri, ci) => ci == 3 && ri < rows.length && rows[ri].kind == ArRowKind.detail && arNum(rows[ri].cells[3]) > 0 ? _belowBg : null,
      onCustomer: (code, name) {
        if (!code.startsWith('G:')) return;
        _set(() => _focus = (_layout, code.substring(2), name));
      },
    );
  }
}
