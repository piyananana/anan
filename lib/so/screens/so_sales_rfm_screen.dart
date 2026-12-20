// lib/so/screens/so_sales_rfm_screen.dart — กลุ่มลูกค้าตามพฤติกรรม (RFM) บนชุดรายงานกลาง
// (user 2026-12-19 — ข้อเสนอรายงานวิเคราะห์การขาย ระยะ 2 รายงานที่ 4)
//   คำถาม: ใครเป็นลูกค้าประจำ ใครเริ่มห่าง ใครหายไป
//   ซ้าย: วันที่ประเมิน + ช่วงคิดคะแนน (เดือน) · ลูกค้า/พนักงานขาย · ประเภทธุรกิจ/เขตการขาย · สินค้า · คลัง · แหล่งข้อมูล · เงื่อนไขที่บันทึกไว้
//   ขวา: การ์ดกลุ่ม + ตารางสรุปกลุ่มพร้อมสิ่งที่ควรทำ (กดเพื่อกรอง) + ตารางลูกค้าแยกตามกลุ่ม
//   คะแนน 1-5 (ควินไทล์ในกลุ่มลูกค้าที่ได้): R = ซื้อล่าสุดกี่วัน (น้อย = ดี) · F = จำนวนเอกสารขายในช่วง · M = ยอดสุทธิในช่วง
//   กลุ่ม (ตามลำดับ): หยุดซื้อ (ไม่ซื้อเกินเกณฑ์หยุด) · เริ่มห่าง (เกินเกณฑ์ห่าง) · ใหม่ (ซื้อครั้งแรกภายในเกณฑ์ห่าง)
//        · หลัก (F ≥ 4 และ M ≥ 4) · ประจำ (F ≥ 3 หรือ M ≥ 4) · ซื้อนาน ๆ ครั้ง (ที่เหลือ)
//   ลูกค้าสำคัญ = ยอดสะสมทั้งประวัติอยู่ใน 40% บน — ถ้าเริ่มห่าง/หยุดซื้อ ตัวอักษรแดง
//   เกณฑ์วันเปลี่ยนได้โดยไม่ต้องประมวลผลใหม่ · กดชื่อลูกค้า = บรรทัดขายในช่วงคิดคะแนน
//   backend: GET /so/sales_rfm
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

const _segs = ['champion', 'loyal', 'new', 'occasional', 'risk', 'lost'];
// สีตามลำดับคงที่ (ตรวจด้วย validate_palette แล้ว) — ทุกที่ที่ใช้สีมีชื่อกลุ่มกำกับ
const _segColor = {
  'champion': Color(0xFF2A78D6),
  'loyal': Color(0xFF13A39A),
  'new': Color(0xFF8E6BD8),
  'occasional': Color(0xFF7C9A3A),
  'risk': Color(0xFFE4A32B),
  'lost': Color(0xFFD9577A),
};

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

String _segName(String s, bool e) => switch (s) {
      'champion' => e ? 'Key customers' : 'ลูกค้าหลัก',
      'loyal' => e ? 'Regulars' : 'ลูกค้าประจำ',
      'new' => e ? 'New' : 'ลูกค้าใหม่',
      'occasional' => e ? 'Occasional' : 'ซื้อนาน ๆ ครั้ง',
      'risk' => e ? 'Drifting away' : 'เริ่มห่าง',
      _ => e ? 'Stopped buying' : 'หยุดซื้อ',
    };

String _segAction(String s, bool e) => switch (s) {
      'champion' => e ? 'Keep them: credit and special prices' : 'รักษาไว้ เครดิตและราคาพิเศษ',
      'loyal' => e ? 'Offer more items' : 'เสนอสินค้าเพิ่ม',
      'new' => e ? 'Follow up for the second order' : 'ติดตามคำสั่งซื้อครั้งที่ 2',
      'occasional' => e ? 'Encourage with promotions' : 'กระตุ้นด้วยโปรโมชั่น',
      'risk' => e ? 'Salesperson to call' : 'พนักงานขายติดต่อ',
      _ => e ? 'Find out why' : 'ตรวจสาเหตุ',
    };

class _C {
  final Map<String, dynamic> r;
  final String label;
  _C(this.r, this.label);
  String get id => '${r['customer_id']}';
  int get days => arNum(r['days_since']).toInt();
  int get docs => arNum(r['docs']).toInt();
  double get net => arNum(r['net']);
  double get cost => arNum(r['cost']);
  double get life => arNum(r['lifetime_net']);
  DateTime? get first => parseLocalDateNullable(r['first_date']);
  DateTime? get last => parseLocalDateNullable(r['last_date']);
  int rs = 1, fs = 1, ms = 1;
  bool important = false;
  String seg = 'occasional';
}

/// คะแนน 1-5 ตามอันดับ (ค่าเท่ากันได้คะแนนเท่ากัน) — higherBetter = ค่ามากได้คะแนนมาก
void _score(List<_C> cs, double Function(_C) v, void Function(_C, int) set, {bool higherBetter = true}) {
  final n = cs.length;
  if (n == 0) return;
  final sorted = [...cs]..sort((a, b) => higherBetter ? v(a).compareTo(v(b)) : v(b).compareTo(v(a)));
  var i = 0;
  while (i < n) {
    var j = i;
    while (j + 1 < n && v(sorted[j + 1]) == v(sorted[i])) {
      j++;
    }
    // อันดับกลางของกลุ่มค่าเท่ากัน → ควินไทล์
    final s = (((i + j) / 2 + 0.5) / n * 5).ceil().clamp(1, 5);
    for (var k = i; k <= j; k++) {
      set(sorted[k], s);
    }
    i = j + 1;
  }
}

class SoSalesRfmScreen extends StatefulWidget {
  const SoSalesRfmScreen({super.key});
  @override
  State<SoSalesRfmScreen> createState() => _State();
}

class _State extends State<SoSalesRfmScreen> {
  final _ar = ArFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {}, _tr = {};
  static List<ArLookup> _btList = [], _trList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _asOf = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  int _months = 12, _riskDays = 60, _lostDays = 90;
  String _show = 'all', _sort = 'net';
  bool _srcIm = true, _srcAr = true;

  List<_C> _rows = [];
  DateTime _runAsOf = DateTime.now();
  int _runMonths = 12;
  String _runCond = '';
  Map<String, String> _runParams = {};
  bool _bySp = false;
  int _version = 0;
  List<_C?> _shown = [];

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
      };

  String _lookupLabel(String th, String en, List<ArLookup> list, Set<int> sel, bool e) => sel.isEmpty ? '' : '${e ? en : th}: ${list.where((x) => sel.contains(x.id)).map((x) => x.code).join(', ')}';

  DateTime get _windowFrom => DateTime(_runAsOf.year, _runAsOf.month - _runMonths, _runAsOf.day + 1);

  Future<void> _generate() async {
    final e = _isEnglish;
    if (!_srcIm && !_srcAr) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Choose at least one data source' : 'เลือกแหล่งข้อมูลอย่างน้อย 1 แหล่ง'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final p = _params();
      final j = await soGet('sales_rfm', {...p, 'as_of': arYmd.format(_asOf), 'months': '$_months'});
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final x in (j['rows'] as List? ?? const []))
            () {
              final m = Map<String, dynamic>.from(x as Map);
              final en = '${m['customer_name_en'] ?? ''}'.trim();
              return _C(m, '${m['customer_code'] ?? ''}  ${e && en.isNotEmpty ? en : (m['customer_name_th'] ?? '')}'.trim());
            }()
        ];
        _bySp = j['by_salesperson'] == true;
        _runAsOf = _asOf;
        _runMonths = _months;
        _runParams = p;
        _generated = true;
        _show = 'all';
        _runCond = [
          '${e ? 'As of' : 'ณ วันที่'} ${_ymd(_asOf, e)} · ${e ? 'scoring window' : 'ช่วงคิดคะแนน'} $_months ${e ? 'months' : 'เดือน'}',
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
        'mo': _months,
        'rd': _riskDays,
        'ld': _lostDays,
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
      _months = const [3, 6, 12, 24].contains(p['mo']) ? p['mo'] as int : 12;
      _riskDays = const [30, 60, 90].contains(p['rd']) ? p['rd'] as int : 60;
      _lostDays = const [90, 180, 365].contains(p['ld']) ? p['ld'] as int : 90;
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
        ReportFilterCard(no: 1, title: e ? 'Assessment' : 'การประเมิน', color: ImKit.gDoc, children: [
          ArDateField(e ? 'As of' : 'ณ วันที่', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
          ReportLabel(e ? 'Scoring window (frequency and sales)' : 'ช่วงคิดคะแนน (ความถี่และยอดซื้อ)'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final m in const [3, 6, 12, 24]) ReportChip('$m ${e ? 'months' : 'เดือน'}', _months == m, () => setState(() => _months = m)),
          ]),
          Text(e ? 'Recency counts from the last purchase in the whole history' : 'ซื้อล่าสุดนับจากประวัติทั้งหมดจนถึงวันที่ประเมิน', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
        ]),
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
          ReportCheck(e ? 'AR invoices / notes entered in AR' : 'ใบแจ้งหนี้/เพิ่มหนี้/ลดหนี้ที่บันทึกใน AR', _srcAr, (v) => setState(() => _srcAr = v), hint: e ? 'services and billing of delivery notes' : 'งานบริการ และวางบิลจากใบส่งของ'),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'so_sales_rfm', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Customer Segments (RFM)' : 'กลุ่มลูกค้าตามพฤติกรรม (RFM)'));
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

  /// คิดคะแนนและกลุ่มตามเกณฑ์ปัจจุบัน
  void _classify() {
    final cs = _rows;
    _score(cs, (c) => c.days.toDouble(), (c, s) => c.rs = s, higherBetter: false);
    _score(cs, (c) => c.docs.toDouble(), (c, s) => c.fs = s);
    _score(cs, (c) => c.net, (c, s) => c.ms = s);
    final lifeSorted = [...cs]..sort((a, b) => b.life.compareTo(a.life));
    final topN = (cs.length * 0.4).ceil();
    final imp = {for (final c in lifeSorted.take(topN)) if (c.life > 0) c.id};
    for (final c in cs) {
      c.important = imp.contains(c.id);
      final sinceFirst = c.first == null ? 99999 : _runAsOf.difference(c.first!).inDays;
      c.seg = c.days > _lostDays
          ? 'lost'
          : c.days > _riskDays
              ? 'risk'
              : sinceFirst <= _riskDays
                  ? 'new'
                  : (c.fs >= 4 && c.ms >= 4)
                      ? 'champion'
                      : (c.fs >= 3 || c.ms >= 4)
                          ? 'loyal'
                          : 'occasional';
    }
  }

  Widget _toolbar(bool e, Map<String, List<_C>> bySeg, double totNet, int totCust) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    Widget cell(String s, double w, {bool right = false, bool bold = false, Color? color}) => SizedBox(
        width: w,
        child: Text(s,
            textAlign: right ? TextAlign.right : TextAlign.left,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w600 : null, color: color, fontFeatures: right ? const [FontFeature.tabularFigures()] : null)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              cell(e ? 'Segment' : 'กลุ่ม', 170, bold: true, color: ImKit.ink2),
              cell(e ? 'Customers' : 'ลูกค้า', 70, right: true, bold: true, color: ImKit.ink2),
              cell('%', 56, right: true, bold: true, color: ImKit.ink2),
              cell('${e ? 'Sales' : 'ยอดซื้อ'} $_runMonths ${e ? 'mo.' : 'ด.'}', 120, right: true, bold: true, color: ImKit.ink2),
              cell('%', 56, right: true, bold: true, color: ImKit.ink2),
              const SizedBox(width: 16),
              cell(e ? 'What to do' : 'สิ่งที่ควรทำ', 260, bold: true, color: ImKit.ink2),
            ]),
            const Divider(height: 8),
            for (final s in _segs)
              InkWell(
                onTap: (bySeg[s] ?? const []).isEmpty ? null : () => _set(() => _show = _show == s ? 'all' : s),
                child: Container(
                  color: _show == s ? const Color(0xFFF3F5F6) : null,
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    SizedBox(
                      width: 170,
                      child: Row(children: [
                        Container(width: 10, height: 10, decoration: BoxDecoration(color: _segColor[s], borderRadius: BorderRadius.circular(3))),
                        const SizedBox(width: 6),
                        Flexible(child: Text(_segName(s, e), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                      ]),
                    ),
                    cell('${(bySeg[s] ?? const []).length}', 70, right: true),
                    cell(totCust == 0 ? '' : '${((bySeg[s] ?? const []).length / totCust * 100).toStringAsFixed(0)}%', 56, right: true, color: ImKit.ink2),
                    cell(arMoney.format((bySeg[s] ?? const []).fold(0.0, (a, c) => a + c.net)), 120, right: true),
                    cell(totNet.abs() < 0.005 ? '' : '${((bySeg[s] ?? const []).fold(0.0, (a, c) => a + c.net) / totNet * 100).toStringAsFixed(0)}%', 56, right: true, color: ImKit.ink2),
                    const SizedBox(width: 16),
                    cell(_segAction(s, e), 260, color: ImKit.ink2),
                  ]),
                ),
              ),
          ]),
        ),
      ),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Drifting after:' : 'เริ่มห่างเมื่อไม่ซื้อเกิน:', style: label),
        for (final d in const [30, 60, 90]) ReportChip('$d ${e ? 'days' : 'วัน'}', _riskDays == d, () => _set(() => _riskDays = d)),
        const SizedBox(width: 8),
        Text(e ? 'Stopped after:' : 'หยุดซื้อเมื่อไม่ซื้อเกิน:', style: label),
        for (final d in const [90, 180, 365]) ReportChip('$d ${e ? 'days' : 'วัน'}', _lostDays == d, () => _set(() => _lostDays = d < _riskDays ? _riskDays : d)),
        const SizedBox(width: 12),
        Text(e ? 'Sort:' : 'เรียง:', style: label),
        for (final s in const ['net', 'days', 'life', 'code'])
          ReportChip(
              switch (s) {
                'days' => e ? 'Longest since purchase' : 'ไม่ซื้อนานสุด',
                'life' => e ? 'Lifetime sales' : 'ยอดสะสมมากไปน้อย',
                'code' => e ? 'By code' : 'ตามรหัส',
                _ => e ? 'Sales in window' : 'ยอดซื้อในช่วงมากไปน้อย',
              },
              _sort == s,
              () => _set(() => _sort = s)),
      ]),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ArFilter.baseCurrency;
    _classify();
    final bySeg = <String, List<_C>>{};
    for (final c in _rows) {
      (bySeg[c.seg] ??= []).add(c);
    }
    final totNet = _rows.fold(0.0, (a, c) => a + c.net);
    int cmp(_C a, _C b) => switch (_sort) {
          'days' => b.days.compareTo(a.days),
          'life' => b.life.compareTo(a.life),
          'code' => a.label.compareTo(b.label),
          _ => b.net.compareTo(a.net),
        };

    final cols = [
      ArCol(e ? 'Customer' : 'ลูกค้า', 9),
      const ArCol('R-F-M', 1.8),
      ArCol(e ? 'Last purchase' : 'ซื้อล่าสุด', 2.6),
      ArCol(e ? 'Days ago' : 'ผ่านมา (วัน)', 2, fmt: ArFmt.int, blankZero: false),
      ArCol(e ? 'First purchase' : 'ซื้อครั้งแรก', 2.6),
      ArCol('${e ? 'Docs' : 'ใบ'} $_runMonths ${e ? 'mo.' : 'ด.'}', 1.8, fmt: ArFmt.int),
      ArCol('${e ? 'Sales' : 'ยอดซื้อ'} $_runMonths ${e ? 'mo.' : 'ด.'}', 3, fmt: ArFmt.money),
      ArCol(e ? 'Avg / doc' : 'เฉลี่ย/ใบ', 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Margin %' : '% กำไร', 1.8, fmt: ArFmt.pct),
      ArCol(e ? 'Lifetime sales' : 'ยอดสะสม', 3, fmt: ArFmt.money),
      ArCol(e ? 'Key customer' : 'ลูกค้าสำคัญ', 2),
      ArCol(e ? 'Salesperson' : 'พนักงานขาย', 2.2),
    ];
    List<Object?> sumCells(String label, List<_C> cs) {
      final net = cs.fold<double>(0.0, (a, c) => a + c.net), docs = cs.fold<int>(0, (a, c) => a + c.docs), cost = cs.fold<double>(0.0, (a, c) => a + c.cost);
      return [label, '', '', null, '', docs, net, docs == 0 ? null : net / docs, net.abs() < 0.005 ? null : (net - cost) / net.abs() * 100, cs.fold<double>(0.0, (a, c) => a + c.life), '', ''];
    }

    final rows = <ArRow>[];
    final shown = <_C?>[];
    for (final s in _segs) {
      if (_show != 'all' && _show != s) continue;
      final cs = [...(bySeg[s] ?? const <_C>[])]..sort(cmp);
      if (cs.isEmpty) continue;
      rows.add(ArRow(ArRowKind.group, sumCells('${_segName(s, e)}  (${cs.length})', cs)));
      shown.add(null);
      for (final c in cs) {
        final warn = c.important && (s == 'risk' || s == 'lost');
        rows.add(ArRow(
            ArRowKind.detail,
            [
              c.label,
              '${c.rs}-${c.fs}-${c.ms}',
              c.last == null ? '' : _ymd(c.last!, e),
              c.days,
              c.first == null ? '' : _ymd(c.first!, e),
              c.docs,
              c.net,
              c.docs == 0 ? null : c.net / c.docs,
              c.net.abs() < 0.005 ? null : (c.net - c.cost) / c.net.abs() * 100,
              c.life,
              c.important ? (e ? 'Yes' : 'ใช่') : '',
              '${c.r['salesperson_code'] ?? ''}',
            ],
            indent: 1,
            customerCode: 'C:${c.id}',
            customerName: c.label,
            color: warn ? ImKit.red : null));
        shown.add(c);
      }
    }
    if (rows.isNotEmpty) {
      rows.add(ArRow(ArRowKind.total, sumCells(e ? 'Grand total' : 'รวมทั้งสิ้น', _show == 'all' ? _rows : (bySeg[_show] ?? const []))));
      shown.add(null);
    }
    _shown = shown;

    final atRiskKey = _rows.where((c) => c.important && (c.seg == 'risk' || c.seg == 'lost')).toList();
    int n(String s) => (bySeg[s] ?? const []).length;
    double amt(String s) => (bySeg[s] ?? const []).fold(0.0, (a, c) => a + c.net);
    final kpis = [
      ImKpi(e ? 'Customers who bought' : 'ลูกค้าที่เคยซื้อ', '${_rows.length}', '${e ? 'sales' : 'ยอดซื้อ'} $_runMonths ${e ? 'mo.' : 'ด.'} ${arMoney.format(totNet)} $base'),
      ImKpi(_segName('champion', e), '${n('champion')}', totNet.abs() < 0.005 ? '' : '${(amt('champion') / totNet * 100).toStringAsFixed(0)}% ${e ? 'of sales' : 'ของยอดซื้อ'}',
          onTap: n('champion') == 0 ? null : () => _set(() => _show = 'champion')),
      ImKpi(_segName('new', e), '${n('new')}', e ? 'first purchase within $_riskDays days' : 'ซื้อครั้งแรกภายใน $_riskDays วัน', onTap: n('new') == 0 ? null : () => _set(() => _show = 'new')),
      ImKpi(_segName('risk', e), '${n('risk')}', e ? 'no purchase $_riskDays-$_lostDays days' : 'ไม่ซื้อ $_riskDays-$_lostDays วัน', warn: n('risk') > 0, onTap: n('risk') == 0 ? null : () => _set(() => _show = 'risk')),
      ImKpi(_segName('lost', e), '${n('lost')}', e ? 'no purchase over $_lostDays days' : 'ไม่ซื้อเกิน $_lostDays วัน', warn: n('lost') > 0, onTap: n('lost') == 0 ? null : () => _set(() => _show = 'lost')),
      ImKpi(e ? 'Key customers slipping' : 'ลูกค้าสำคัญที่เริ่มห่าง/หยุดซื้อ', '${atRiskKey.length}',
          atRiskKey.isEmpty ? '' : '${e ? 'lifetime' : 'ยอดสะสม'} ${arMoney.format(atRiskKey.fold(0.0, (a, c) => a + c.life))}', warn: atRiskKey.isNotEmpty),
    ];

    return ArReportResult(
      key: const ValueKey('sosalesrfm'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'กลุ่มลูกค้า RFM',
      fileEn: 'CustomerRFM',
      condition: '$_runCond  |  ${e ? 'drifting' : 'เริ่มห่าง'} > $_riskDays ${e ? 'days' : 'วัน'} · ${e ? 'stopped' : 'หยุดซื้อ'} > $_lostDays ${e ? 'days' : 'วัน'}',
      summary: [for (final s in _segs) if (n(s) > 0) '${_segName(s, e)} ${n(s)}', if (_bySp) e ? 'split by salesperson share' : 'แบ่งยอดตามสัดส่วนพนักงานขาย'].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e, bySeg, totNet, _rows.length),
      emptyText: e ? 'No customers with purchases' : 'ไม่มีลูกค้าที่เคยซื้อตามเงื่อนไข',
      cellBg: (ri, ci) {
        if (ci != 1 || ri >= _shown.length || _shown[ri] == null) return null;
        return _segColor[_shown[ri]!.seg]!.withOpacity(0.18);
      },
      onCell: (ri, ci) {
        if (ri < _shown.length && _shown[ri] != null) _drill(_shown[ri]!, e);
      },
      onCustomer: (code, name) {
        final c = _rows.where((x) => 'C:${x.id}' == code).firstOrNull;
        if (c != null) _drill(c, e);
      },
    );
  }

  void _drill(_C c, bool e) {
    final a = _windowFrom, b = _runAsOf;
    showSalesLines(context,
        params: {..._runParams, 'date_from': arYmd.format(a), 'date_to': arYmd.format(b), 'drill_dim': 'customer', 'drill_key': c.id},
        title: '${c.label}  ·  ${_ymd(a, e)} - ${_ymd(b, e)}',
        isEnglish: e);
  }
}
