// lib/so/screens/so_sales_activity_screen.dart — ลูกค้าใหม่ ลูกค้าหยุดซื้อ สินค้าไม่เคลื่อนไหว บนชุดรายงานกลาง
// (user 2026-12-19 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 2 รายงานที่ 5)
//   คำถาม: ช่วงนี้ได้ลูกค้าใหม่กี่ราย ใครไม่ซื้อเกิน 90 วัน สินค้าไหนไม่มีขาย
//   ซ้าย: ช่วงเวลา · ลูกค้า/พนักงานขาย · ประเภทธุรกิจ/เขตการขาย · สินค้า · คลัง · แหล่งข้อมูล · เงื่อนไขที่บันทึกไว้
//   ขวา: การ์ดสรุป (กดเพื่อสลับมุมมอง) + มุมมอง 3 แบบ (สลับ/เปลี่ยนเกณฑ์วันได้โดยไม่ต้องประมวลผลใหม่)
//     ลูกค้าใหม่ = ซื้อครั้งแรกในช่วงเวลา (ดูประวัติทั้งหมด) · กราฟจำนวนลูกค้าใหม่รายเดือน 12 เดือนถึงวันที่สิ้นสุด
//     ลูกค้าหยุดซื้อ = ไม่ซื้อเกินเกณฑ์วัน นับถึงวันที่สิ้นสุด · ยอด 12 เดือนก่อนหยุด = ยอดต่อปีที่หายไป
//     สินค้าไม่เคลื่อนไหว = ไม่มีขายเกินเกณฑ์วัน หรือไม่เคยขาย · คงเหลือ = ยอดคงเหลือปัจจุบันตามคลังที่เลือก
//   จัดกลุ่มลูกค้าตามพนักงานขายประจำ/เขตการขาย สินค้าตามหมวด · กดชื่อ = บรรทัดขาย
//   backend: GET /so/sales_activity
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
import '../../utils/date_utils.dart';
import '../widgets/so_report_kit.dart';
import '../widgets/so_sales_lines_dialog.dart';
import '../../im/models/im_uom.dart';

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';
String _monLabel(DateTime m, bool e) {
  const th = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
  const en = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return e ? '${en[m.month - 1]} ${m.year % 100}' : '${th[m.month - 1]} ${(m.year + 543) % 100}';
}

String _name(Map r, String th, String en, bool e) {
  final x = '${r[en] ?? ''}'.trim();
  return e && x.isNotEmpty ? x : '${r[th] ?? ''}';
}

class _Cu {
  final Map<String, dynamic> r;
  final String label;
  _Cu(this.r, this.label);
  String get id => '${r['customer_id']}';
  DateTime? get first => parseLocalDateNullable(r['first_date']);
  DateTime? get last => parseLocalDateNullable(r['last_date']);
  int get days => arNum(r['days_since']).toInt();
  int get docsLife => arNum(r['docs_life']).toInt();
  int get docs => arNum(r['period_docs']).toInt();
  double get net => arNum(r['period_net']);
  double get cost => arNum(r['period_cost']);
  double get prev => arNum(r['prev_net']);
  double get before => arNum(r['net_before_last']);
  double get life => arNum(r['lifetime_net']);
}

class _It {
  final Map<String, dynamic> r;
  final String label;
  _It(this.r, this.label);
  String get id => '${r['item_id']}';
  DateTime? get last => parseLocalDateNullable(r['last_date']);
  DateTime? get created => parseLocalDateNullable(r['created_date']);
  int? get days => r['days_since'] == null ? null : arNum(r['days_since']).toInt();
  double get qty12 => arNum(r['qty_12m']);
  double get net12 => arNum(r['net_12m']);
  double get stockQty => arNum(r['stock_qty']);
  double get stockVal => arNum(r['stock_value']);
}

class SoSalesActivityScreen extends StatefulWidget {
  const SoSalesActivityScreen({super.key});
  @override
  State<SoSalesActivityScreen> createState() => _State();
}

class _State extends State<SoSalesActivityScreen> {
  final _ar = ArFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {}, _tr = {};
  static List<ArLookup> _btList = [], _trList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  late DateTime _from, _to;
  bool _srcIm = true, _srcAr = true;

  // มุมมอง (ไม่ต้องประมวลผลใหม่)
  String _view = 'new', _group = 'none', _sort = 'amt';
  int _days = 90;
  bool _stockOnly = false, _skipNewItems = true;

  List<_Cu> _cust = [];
  List<_It> _items = [];
  DateTime _runFrom = DateTime.now(), _runTo = DateTime.now();
  String _runCond = '';
  Map<String, String> _runParams = {};
  bool _bySp = false;
  int _version = 0;
  List<Object?> _shown = [];

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _from = DateTime(n.year, n.month, 1);
    _to = DateTime(n.year, n.month + 1, 0);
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
      };

  String _lookupLabel(String th, String en, List<ArLookup> list, Set<int> sel, bool e) => sel.isEmpty ? '' : '${e ? en : th}: ${list.where((x) => sel.contains(x.id)).map((x) => x.code).join(', ')}';

  Future<void> _generate() async {
    final e = _isEnglish;
    if (!_srcIm && !_srcAr) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Choose at least one data source' : 'เลือกแหล่งข้อมูลอย่างน้อย 1 แหล่ง'), backgroundColor: Colors.red));
      return;
    }
    if (_from.isAfter(_to)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Start date is after end date' : 'วันที่เริ่มต้องไม่เกินวันที่สิ้นสุด'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final p = _params();
      final j = await soGet('sales_activity', {...p, 'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to)});
      if (!mounted) return;
      setState(() {
        _cust = [
          for (final x in (j['customers'] as List? ?? const []))
            () {
              final m = Map<String, dynamic>.from(x as Map);
              return _Cu(m, '${m['customer_code'] ?? ''}  ${_name(m, 'customer_name_th', 'customer_name_en', e)}'.trim());
            }()
        ];
        _items = [
          for (final x in (j['items'] as List? ?? const []))
            () {
              final m = Map<String, dynamic>.from(x as Map);
              return _It(m, '${m['item_code'] ?? ''}  ${_name(m, 'item_name_th', 'item_name_en', e)}'.trim());
            }()
        ];
        _bySp = j['by_salesperson'] == true;
        _runFrom = _from;
        _runTo = _to;
        _runParams = p;
        _generated = true;
        _runCond = [
          '${e ? 'Period' : 'ช่วงเวลา'} ${_ymd(_from, e)} - ${_ymd(_to, e)}',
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
        'days': _days,
        'view': _view,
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
      _days = const [30, 60, 90, 180, 365].contains(p['days']) ? p['days'] as int : 90;
      _view = const ['new', 'lapsed', 'idle'].contains(p['view']) ? p['view'] as String : 'new';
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

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'New customers = first purchase in this period; "days since" counts to the end date' : 'ลูกค้าใหม่ = ซื้อครั้งแรกในช่วงนี้ · จำนวนวันที่ไม่ซื้อ/ไม่ขายนับถึงวันที่สิ้นสุด',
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
        ImItemFilterCard(filter: _im, no: 4, isEnglish: e, onChanged: () => setState(() {}), showCosting: false, showBrand: true),
        PoWarehouseCard(no: 5, isEnglish: e, selected: _wh, onChanged: () => setState(() {}), label: e ? 'Warehouse (stock sales and stock on hand)' : 'คลัง (ขายสินค้าและยอดคงเหลือ)'),
        ReportFilterCard(no: 6, title: e ? 'Data sources' : 'แหล่งข้อมูล', color: ImKit.gMore, children: [
          ReportCheck(e ? 'Stock sales (IM, with cost)' : 'ขายสินค้า (IM มีต้นทุน)', _srcIm, (v) => setState(() => _srcIm = v)),
          ReportCheck(e ? 'AR invoices / notes entered in AR' : 'ใบแจ้งหนี้/เพิ่มหนี้/ลดหนี้ที่บันทึกใน AR', _srcAr, (v) => setState(() => _srcAr = v), hint: e ? 'services and billing of delivery notes' : 'งานบริการ และวางบิลจากใบส่งของ'),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_sales_activity', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'New / Lapsed Customers and Idle Items' : 'ลูกค้าใหม่ ลูกค้าหยุดซื้อ สินค้าไม่เคลื่อนไหว'));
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

  // ---- ชุดข้อมูลตามเกณฑ์ปัจจุบัน ----
  List<_Cu> get _newCust => _cust.where((c) => c.first != null && !c.first!.isBefore(_runFrom)).toList();
  List<_Cu> get _lapsed => _cust.where((c) => c.days > _days).toList();
  bool _idle(_It i) {
    if (i.days != null && i.days! <= _days) return false;
    if (_stockOnly && i.stockQty <= 0) return false;
    // สินค้าที่เพิ่งสร้างภายในเกณฑ์วันและยังไม่เคยขาย ยังไม่นับว่าไม่เคลื่อนไหว
    if (_skipNewItems && i.last == null && i.created != null && _runTo.difference(i.created!).inDays <= _days) return false;
    return true;
  }

  List<_It> get _idleItems => _items.where(_idle).toList();

  String _groupKey(Object x, bool e) {
    if (x is _It) return '${x.r['category_code'] ?? ''}'.isEmpty ? (e ? '(no category)' : '(ไม่ระบุหมวด)') : '${x.r['category_code']}  ${_name(x.r, 'category_name_th', 'category_name_en', e)}';
    final c = x as _Cu;
    if (_group == 'territory') return '${c.r['territory_code'] ?? ''}'.isEmpty ? (e ? '(no territory)' : '(ไม่ระบุเขต)') : '${c.r['territory_code']}  ${_name(c.r, 'territory_name_th', 'territory_name_en', e)}';
    return '${c.r['salesperson_code'] ?? ''}'.isEmpty ? (e ? '(no salesperson)' : '(ไม่ระบุพนักงานขาย)') : '${c.r['salesperson_code']}  ${_name(c.r, 'salesperson_name_th', 'salesperson_name_en', e)}';
  }

  Widget _toolbar(bool e) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    final isItem = _view == 'idle';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_view == 'new') ...[_newChart(e), const SizedBox(height: 8)],
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (_view != 'new') ...[
          Text(isItem ? (e ? 'No sales for over:' : 'ไม่มีขายเกิน:') : (e ? 'No purchase for over:' : 'ไม่ซื้อเกิน:'), style: label),
          for (final d in const [30, 60, 90, 180, 365]) ReportChip('$d ${e ? 'days' : 'วัน'}', _days == d, () => _set(() => _days = d)),
          const SizedBox(width: 12),
        ],
        Text(e ? 'Group:' : 'จัดกลุ่ม:', style: label),
        ReportChip(e ? 'None' : 'ไม่จัดกลุ่ม', _group == 'none', () => _set(() => _group = 'none')),
        if (isItem)
          ReportChip(e ? 'Category' : 'หมวดสินค้า', _group != 'none', () => _set(() => _group = 'category'))
        else ...[
          ReportChip(e ? 'Salesperson' : 'พนักงานขายประจำ', _group == 'salesperson', () => _set(() => _group = 'salesperson')),
          ReportChip(e ? 'Territory' : 'เขตการขาย', _group == 'territory', () => _set(() => _group = 'territory')),
        ],
        const SizedBox(width: 12),
        Text(e ? 'Sort:' : 'เรียง:', style: label),
        ReportChip(
            switch (_view) {
              'new' => e ? 'Sales' : 'ยอดซื้อมากไปน้อย',
              'lapsed' => e ? '12 months before stopping' : 'ยอด 12 เดือนก่อนหยุดมากไปน้อย',
              _ => e ? 'Stock value' : 'มูลค่าคงเหลือมากไปน้อย',
            },
            _sort == 'amt',
            () => _set(() => _sort = 'amt')),
        if (_view != 'new') ReportChip(e ? 'Longest without sales' : 'นานที่สุด', _sort == 'days', () => _set(() => _sort = 'days')),
        if (_view == 'new') ReportChip(e ? 'First purchase date' : 'วันที่ซื้อครั้งแรก', _sort == 'days', () => _set(() => _sort = 'days')),
        ReportChip(e ? 'By code' : 'ตามรหัส', _sort == 'code', () => _set(() => _sort = 'code')),
        if (isItem) ...[
          const SizedBox(width: 12),
          ReportChip(e ? 'Only items with stock' : 'เฉพาะที่มีของคงเหลือ', _stockOnly, () => _set(() => _stockOnly = !_stockOnly)),
          ReportChip(e ? 'Skip items created within $_days days' : 'ไม่นับสินค้าที่สร้างภายใน $_days วัน', _skipNewItems, () => _set(() => _skipNewItems = !_skipNewItems)),
        ],
      ]),
    ]);
  }

  /// จำนวนลูกค้าใหม่รายเดือน 12 เดือนถึงเดือนของวันที่สิ้นสุด (ตามวันที่ซื้อครั้งแรก)
  Widget _newChart(bool e) {
    final months = [for (var i = 11; i >= 0; i--) DateTime(_runTo.year, _runTo.month - i, 1)];
    final counts = List<int>.filled(12, 0);
    for (final c in _cust) {
      final f = c.first;
      if (f == null || f.isAfter(_runTo)) continue;
      final idx = months.indexWhere((m) => m.year == f.year && m.month == f.month);
      if (idx >= 0) counts[idx]++;
    }
    final maxV = counts.fold<int>(0, (a, b) => b > a ? b : a);
    const h = 70.0, color = Color(0xFF2A78D6);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(e ? 'New customers per month (by first purchase date)' : 'ลูกค้าใหม่รายเดือน (ตามวันที่ซื้อครั้งแรก)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ImKit.ink2)),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < 12; i++)
            Expanded(
              child: Tooltip(
                message: '${_monLabel(months[i], e)}: ${counts[i]} ${e ? 'customers' : 'ราย'}',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(counts[i] == 0 ? '' : '${counts[i]}', style: const TextStyle(fontSize: 10.5, color: ImKit.ink2)),
                    SizedBox(
                      height: h,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          height: maxV == 0 ? 0 : (counts[i] / maxV * h).clamp(counts[i] == 0 ? 0.0 : 2.0, h),
                          decoration: const BoxDecoration(color: color, borderRadius: BorderRadius.vertical(top: Radius.circular(4))),
                        ),
                      ),
                    ),
                    Container(height: 1, color: ImKit.ink3),
                    const SizedBox(height: 3),
                    Text(_monLabel(months[i], e), maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 10.5, color: ImKit.ink2)),
                  ]),
                ),
              ),
            ),
        ]),
      ]),
    );
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    final newC = _newCust, lapsed = _lapsed, idle = _idleItems;
    final repeat = newC.where((c) => c.docsLife >= 2).length;
    final never = idle.where((i) => i.last == null).length;
    final idleStock = idle.fold<double>(0.0, (a, i) => a + i.stockVal);
    final totStock = _items.fold<double>(0.0, (a, i) => a + i.stockVal);
    final days = '$_days ${e ? 'days' : 'วัน'}';

    late List<ArCol> cols;
    late List<Object?> Function(String, List<Object>) sumCells;
    late List<Object?> Function(Object) cells;
    late List<Object> list;
    late int Function(Object, Object) cmp;

    switch (_view) {
      case 'new':
        list = newC;
        cols = [
          ArCol(e ? 'Customer' : 'ลูกค้า', 9),
          ArCol(e ? 'First purchase' : 'ซื้อครั้งแรก', 2.6),
          ArCol(e ? 'Last purchase' : 'ซื้อล่าสุด', 2.6),
          ArCol(e ? 'Docs in period' : 'ใบในช่วง', 1.8, fmt: ArFmt.int),
          ArCol(e ? 'Sales in period' : 'ยอดซื้อในช่วง', 3, fmt: ArFmt.money),
          ArCol(e ? 'Margin %' : '% กำไร', 1.8, fmt: ArFmt.pct),
          ArCol(e ? 'Repeat order' : 'ซื้อซ้ำแล้ว', 2),
          ArCol(e ? 'Salesperson' : 'พนักงานขาย', 2.2),
          ArCol(e ? 'Territory' : 'เขตการขาย', 2.2),
        ];
        sumCells = (l, xs) {
          final cs = xs.cast<_Cu>();
          final net = cs.fold<double>(0.0, (a, c) => a + c.net), cost = cs.fold<double>(0.0, (a, c) => a + c.cost);
          return [l, '', '', cs.fold<int>(0, (a, c) => a + c.docs), net, net.abs() < 0.005 ? null : (net - cost) / net.abs() * 100, '${cs.where((c) => c.docsLife >= 2).length}', '', ''];
        };
        cells = (x) {
          final c = x as _Cu;
          return [
            c.label,
            c.first == null ? '' : _ymd(c.first!, e),
            c.last == null ? '' : _ymd(c.last!, e),
            c.docs,
            c.net,
            c.net.abs() < 0.005 ? null : (c.net - c.cost) / c.net.abs() * 100,
            c.docsLife >= 2 ? (e ? 'Yes' : 'ใช่') : '',
            '${c.r['salesperson_code'] ?? ''}',
            '${c.r['territory_code'] ?? ''}',
          ];
        };
        cmp = (a, b) {
          final x = a as _Cu, y = b as _Cu;
          return switch (_sort) { 'days' => x.first!.compareTo(y.first!), 'code' => x.label.compareTo(y.label), _ => y.net.compareTo(x.net) };
        };
      case 'lapsed':
        list = lapsed;
        cols = [
          ArCol(e ? 'Customer' : 'ลูกค้า', 9),
          ArCol(e ? 'Last purchase' : 'ซื้อล่าสุด', 2.6),
          ArCol(e ? 'Days since' : 'ไม่ซื้อ (วัน)', 2, fmt: ArFmt.int, blankZero: false),
          ArCol(e ? 'First purchase' : 'ซื้อครั้งแรก', 2.6),
          ArCol(e ? '12 mo. before stopping' : 'ยอด 12 เดือนก่อนหยุด', 3, fmt: ArFmt.money),
          ArCol(e ? 'Same period last year' : 'ยอดช่วงเดียวกันปีก่อน', 3, fmt: ArFmt.money),
          ArCol(e ? 'Lifetime sales' : 'ยอดสะสม', 3, fmt: ArFmt.money),
          ArCol(e ? 'Salesperson' : 'พนักงานขาย', 2.2),
          ArCol(e ? 'Territory' : 'เขตการขาย', 2.2),
        ];
        sumCells = (l, xs) {
          final cs = xs.cast<_Cu>();
          return [l, '', null, '', cs.fold<double>(0.0, (a, c) => a + c.before), cs.fold<double>(0.0, (a, c) => a + c.prev), cs.fold<double>(0.0, (a, c) => a + c.life), '', ''];
        };
        cells = (x) {
          final c = x as _Cu;
          return [
            c.label,
            c.last == null ? '' : _ymd(c.last!, e),
            c.days,
            c.first == null ? '' : _ymd(c.first!, e),
            c.before,
            c.prev,
            c.life,
            '${c.r['salesperson_code'] ?? ''}',
            '${c.r['territory_code'] ?? ''}',
          ];
        };
        cmp = (a, b) {
          final x = a as _Cu, y = b as _Cu;
          return switch (_sort) { 'days' => y.days.compareTo(x.days), 'code' => x.label.compareTo(y.label), _ => y.before.compareTo(x.before) };
        };
      default:
        list = idle;
        cols = [
          ArCol(e ? 'Item' : 'สินค้า', 9),
          ArCol(e ? 'Unit' : 'หน่วย', 1.4),
          ArCol(e ? 'Last sale' : 'ขายล่าสุด', 2.6),
          ArCol(e ? 'Days since' : 'ไม่มีขาย (วัน)', 2, fmt: ArFmt.int),
          ArCol(e ? 'Qty 12 mo.' : 'จำนวนขาย 12 ด.', 2.2, fmt: ArFmt.qty),
          ArCol(e ? 'Sales 12 mo.' : 'ยอดขาย 12 ด.', 2.6, fmt: ArFmt.money),
          ArCol(e ? 'On hand' : 'คงเหลือ', 2.2, fmt: ArFmt.qty),
          ArCol(e ? 'Stock value' : 'มูลค่าคงเหลือ', 2.8, fmt: ArFmt.money),
          ArCol(e ? 'Created' : 'สร้างเมื่อ', 2.4),
        ];
        sumCells = (l, xs) {
          final its = xs.cast<_It>();
          return [l, '', '', null, null, its.fold<double>(0.0, (a, i) => a + i.net12), null, its.fold<double>(0.0, (a, i) => a + i.stockVal), ''];
        };
        cells = (x) {
          final i = x as _It;
          return [
            i.label,
            uomNameOf(i.r, e),
            i.last == null ? (e ? 'Never sold' : 'ไม่เคยขาย') : _ymd(i.last!, e),
            i.days,
            i.qty12,
            i.net12,
            i.stockQty,
            i.stockVal,
            i.created == null ? '' : _ymd(i.created!, e),
          ];
        };
        cmp = (a, b) {
          final x = a as _It, y = b as _It;
          return switch (_sort) {
            'days' => (y.days ?? 1 << 30).compareTo(x.days ?? 1 << 30),
            'code' => x.label.compareTo(y.label),
            _ => y.stockVal.compareTo(x.stockVal),
          };
        };
    }

    final rows = <ArRow>[];
    final shown = <Object?>[];
    void addDetail(Object x, int indent) {
      final isC = x is _Cu;
      rows.add(ArRow(ArRowKind.detail, cells(x),
          indent: indent,
          customerCode: isC ? 'C:${x.id}' : 'I:${(x as _It).id}',
          customerName: isC ? x.label : (x as _It).label));
      shown.add(x);
    }

    final sorted = [...list]..sort(cmp);
    if (_group == 'none') {
      for (final x in sorted) {
        addDetail(x, 0);
      }
    } else {
      final groups = <String, List<Object>>{};
      for (final x in sorted) {
        (groups[_groupKey(x, e)] ??= []).add(x);
      }
      final keys = groups.keys.toList()..sort();
      for (final k in keys) {
        rows.add(ArRow(ArRowKind.group, sumCells('$k  (${groups[k]!.length})', groups[k]!)));
        shown.add(null);
        for (final x in groups[k]!) {
          addDetail(x, 1);
        }
      }
    }
    if (rows.isNotEmpty) {
      rows.add(ArRow(ArRowKind.total, sumCells('${e ? 'Grand total' : 'รวมทั้งสิ้น'}  (${list.length})', list)));
      shown.add(null);
    }
    _shown = shown;

    final kpis = [
      ImKpi(e ? 'New customers' : 'ลูกค้าใหม่', '${newC.length}', '${e ? 'sales' : 'ยอดซื้อ'} ${arMoney.format(newC.fold<double>(0.0, (a, c) => a + c.net))} $base',
          onTap: () => _set(() {
                _view = 'new';
                _sort = 'amt';
                if (_group == 'category') _group = 'none';
              })),
      ImKpi(e ? 'New with a repeat order' : 'ลูกค้าใหม่ที่ซื้อซ้ำแล้ว', '$repeat', newC.isEmpty ? '' : '${(repeat / newC.length * 100).toStringAsFixed(0)}% ${e ? 'of new customers' : 'ของลูกค้าใหม่'}'),
      ImKpi(e ? 'Lapsed customers' : 'ลูกค้าหยุดซื้อ', '${lapsed.length}', e ? 'no purchase over $days · 12 mo. before ${arMoney.format(lapsed.fold<double>(0.0, (a, c) => a + c.before))}' : 'ไม่ซื้อเกิน $days · ยอด 12 ด. ก่อนหยุด ${arMoney.format(lapsed.fold<double>(0.0, (a, c) => a + c.before))}',
          warn: lapsed.isNotEmpty,
          onTap: () => _set(() {
                _view = 'lapsed';
                _sort = 'amt';
                if (_group == 'category') _group = 'none';
              })),
      ImKpi(e ? 'Active customers' : 'ลูกค้าที่ยังซื้ออยู่', '${_cust.length - lapsed.length}', e ? 'of ${_cust.length} who ever bought' : 'จาก ${_cust.length} รายที่เคยซื้อ'),
      ImKpi(e ? 'Idle items' : 'สินค้าไม่เคลื่อนไหว', '${idle.length}', e ? 'no sales over $days · never sold $never' : 'ไม่มีขายเกิน $days · ไม่เคยขาย $never',
          warn: idle.isNotEmpty,
          onTap: () => _set(() {
                _view = 'idle';
                _sort = 'amt';
                if (_group != 'none') _group = 'category';
              })),
      ImKpi(e ? 'Stock value of idle items' : 'มูลค่าคงเหลือสินค้าไม่เคลื่อนไหว', arMoney.format(idleStock), totStock.abs() < 0.005 ? '' : '${(idleStock / totStock * 100).toStringAsFixed(0)}% ${e ? 'of all stock' : 'ของสต็อกทั้งหมด'}', warn: idleStock > 0),
    ];

    final viewName = switch (_view) {
      'new' => e ? 'New customers' : 'ลูกค้าใหม่',
      'lapsed' => e ? 'Lapsed customers' : 'ลูกค้าหยุดซื้อ',
      _ => e ? 'Idle items' : 'สินค้าไม่เคลื่อนไหว',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Wrap(spacing: 6, runSpacing: 6, children: [
          for (final v in const ['new', 'lapsed', 'idle'])
            ChoiceChip(
              label: Text(switch (v) {
                'new' => '${e ? 'New customers' : 'ลูกค้าใหม่'} (${newC.length})',
                'lapsed' => '${e ? 'Lapsed customers' : 'ลูกค้าหยุดซื้อ'} (${lapsed.length})',
                _ => '${e ? 'Idle items' : 'สินค้าไม่เคลื่อนไหว'} (${idle.length})',
              }),
              selected: _view == v,
              onSelected: (_) => _set(() {
                _view = v;
                _sort = 'amt';
                if (v == 'idle' && _group != 'none') _group = 'category';
                if (v != 'idle' && _group == 'category') _group = 'none';
              }),
            ),
        ]),
      ),
      Expanded(
        child: ArReportResult(
          key: const ValueKey('sosalesactivity'),
          kpis: kpis,
          cols: cols,
          rows: rows,
          title: '$title - $viewName',
          fileTh: viewName,
          fileEn: switch (_view) { 'new' => 'NewCustomers', 'lapsed' => 'LapsedCustomers', _ => 'IdleItems' },
          condition: '$_runCond${_view == 'new' ? '' : '  |  ${_view == 'idle' ? (e ? 'no sales' : 'ไม่มีขาย') : (e ? 'no purchase' : 'ไม่ซื้อ')} > $days ${e ? 'to' : 'ถึง'} ${_ymd(_runTo, e)}'}',
          summary: [
            '$viewName ${list.length}',
            if (_view == 'idle') e ? 'on hand = current balance' : 'คงเหลือ = ยอดปัจจุบัน',
            if (_bySp && _view != 'idle') e ? 'split by salesperson share' : 'แบ่งยอดตามสัดส่วนพนักงานขาย',
          ].join(' · '),
          company: _company,
          userName: _userName,
          isEnglish: e,
          version: _version,
          canPrint: canPrint,
          canExport: canExport,
          toolbar: _toolbar(e),
          emptyText: switch (_view) {
            'new' => e ? 'No new customers in this period' : 'ไม่มีลูกค้าใหม่ในช่วงนี้',
            'lapsed' => e ? 'No customers without purchases over $days' : 'ไม่มีลูกค้าที่ไม่ซื้อเกิน $days',
            _ => e ? 'No idle items' : 'ไม่มีสินค้าไม่เคลื่อนไหว',
          },
          onCell: (ri, ci) {
            if (ri < _shown.length && _shown[ri] != null) _drill(_shown[ri]!, e);
          },
          onCustomer: (code, name) {
            final x = code.startsWith('C:') ? _cust.where((c) => 'C:${c.id}' == code).firstOrNull : _items.where((i) => 'I:${i.id}' == code).firstOrNull;
            if (x != null) _drill(x, e);
          },
        ),
      ),
    ]);
  }

  void _drill(Object x, bool e) {
    if (x is _Cu) {
      // ลูกค้าใหม่ = ช่วงที่เลือก · หยุดซื้อ = 12 เดือนจนถึงวันที่ซื้อล่าสุด
      final b = _view == 'lapsed' ? (x.last ?? _runTo) : _runTo;
      final a = _view == 'lapsed' ? DateTime(b.year - 1, b.month, b.day + 1) : _runFrom;
      showSalesLines(context,
          params: {..._runParams, 'date_from': arYmd.format(a), 'date_to': arYmd.format(b), 'drill_dim': 'customer', 'drill_key': x.id},
          title: '${x.label}  ·  ${_ymd(a, e)} - ${_ymd(b, e)}',
          isEnglish: e);
    } else if (x is _It) {
      if (x.last == null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'This item has never been sold' : 'สินค้านี้ยังไม่เคยขาย')));
        return;
      }
      final b = x.last!;
      final a = DateTime(b.year - 1, b.month, b.day + 1);
      showSalesLines(context,
          params: {..._runParams, 'date_from': arYmd.format(a), 'date_to': arYmd.format(b), 'drill_dim': 'item', 'drill_key': x.id},
          title: '${x.label}  ·  ${_ymd(a, e)} - ${_ymd(b, e)}',
          isEnglish: e);
    }
  }
}
