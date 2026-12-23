// lib/po/screens/po_purchase_price_screen.dart — แนวโน้มราคาซื้อและเทียบผู้ขาย บนชุดรายงานกลาง
// (user 2026-12-20 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 1 รายงานที่ 4; ข้อมูลจาก v_purchase_line)
//   ราคาต่อหน่วยหลัก = ยอดสุทธิ (หลังส่วนลด ก่อน VAT บาท) ÷ จำนวนหน่วยหลัก · เฉพาะเอกสารซื้อ ไม่รวมส่งคืน/ลดหนี้/เพิ่มหนี้/ของแถม
//   ซ้าย: ช่วงวันที่ · ผู้ขาย · ประเภทธุรกิจ · สินค้า · คลัง · ใบสั่งซื้อ/แหล่งข้อมูล · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + ตาราง สินค้า (แถวกลุ่ม) > ผู้ขาย: ครั้ง จำนวน ราคาเฉลี่ย ต่ำสุด สูงสุด ล่าสุด เทียบครั้งก่อน
//        เทียบต้นทุนมาตรฐาน เทียบผู้ขายที่ถูกที่สุด จ่ายมากกว่าผู้ขายที่ถูกที่สุด
//        เกณฑ์ % (3/5/10) ระบายสีช่องที่เกินเกณฑ์ · กรอง ราคาขึ้น/สูงกว่าต้นทุนมาตรฐาน/มีหลายผู้ขาย · กดชื่อสินค้า = ราคาเฉลี่ยรายเดือน
//   backend: GET /po/purchase_price, /po/purchase_analysis/lines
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
import '../../im/models/im_uom.dart';

const _warnBg = Color(0xFFFBE3E1);
const _bestColor = Color(0xFF1B6E3A);

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

double? _pct(double? a, double? b) => a == null || b == null || b.abs() < 0.000001 ? null : (a / b - 1) * 100;
double? _numOrNull(Object? v) => v == null ? null : arNum(v);

/// สินค้าหนึ่งตัว + ผู้ขายของสินค้านั้น
class _Item {
  final Map<String, dynamic> r;
  final List<Map<String, dynamic>> vendors;
  _Item(this.r, this.vendors);
  String get id => '${r['item_id']}';
  String get code => '${r['item_code'] ?? ''}';
  String name(bool e) {
    final en = '${r['item_name_en'] ?? ''}'.trim();
    return e && en.isNotEmpty ? en : '${r['item_name_th'] ?? ''}';
  }

  String label(bool e) => [code, name(e)].where((s) => s.isNotEmpty).join('  ');
  String unit(bool e) => uomNameText(r['base_uom_name_th']?.toString(), r['base_uom_name_en']?.toString(), e, r['base_uom']?.toString());
  double get net => arNum(r['net']);
  double? get avg => _numOrNull(r['avg_price']);
  double? get last => _numOrNull(r['last_price']);
  double? get prev => _numOrNull(r['prev_price']);
  double? get std => (arNum(r['standard_cost']) > 0) ? arNum(r['standard_cost']) : null;
  double? get chg => _pct(last, prev);
  double? get vsStd => _pct(last, std);
  int get nVendors => vendors.length;
  // ผู้ขายที่ราคาเฉลี่ยต่ำสุด (ต้องมีอย่างน้อย 2 ราย จึงเทียบได้)
  double? get bestAvg => nVendors < 2 ? null : vendors.map((v) => arNum(v['avg_price'])).reduce((a, b) => a < b ? a : b);
  String get bestVendor => nVendors < 2 ? '' : '${vendors.firstWhere((v) => arNum(v['avg_price']) == bestAvg)['vendor_code'] ?? ''}';
  double extraOf(Map<String, dynamic> v) => bestAvg == null ? 0 : (arNum(v['avg_price']) - bestAvg!) * arNum(v['qty']);
  double get extra => vendors.fold(0.0, (a, v) => a + extraOf(v));
}

class PoPurchasePriceScreen extends StatefulWidget {
  const PoPurchasePriceScreen({super.key});
  @override
  State<PoPurchasePriceScreen> createState() => _State();
}

class _State extends State<PoPurchasePriceScreen> {
  final _ap = ApFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {};
  static List<ArLookup> _btList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, 1, 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _po = 'all', _show = 'all', _sort = 'spend';
  double _thr = 5;
  bool _srcIm = true, _srcAp = true, _srcRecv = true;

  // ผลที่ประมวลผลแล้ว
  List<_Item> _items = [];
  Map<String, List<Map<String, dynamic>>> _months = {};
  Map<String, String> _runParams = {};
  String _runCond = '';
  int _version = 0;
  // แถวในตาราง: (สินค้า, ผู้ขาย หรือ null = แถวสินค้า) — ใช้ระบายสีช่อง
  List<(_Item, Map<String, dynamic>?)?> _shown = [];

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
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        ..._ap.params(),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
        if (_bt.isNotEmpty) 'business_type_ids': _bt.join(','),
        'sources': [if (_srcIm) 'IM', if (_srcAp) 'AP', if (_srcRecv) 'IM_RECV'].join(','),
        if (_po != 'all') 'po_link': _po,
      };

  String _poName(String k, bool e) => switch (k) {
        'with' => e ? 'With PO' : 'ผ่านใบสั่งซื้อ',
        'without' => e ? 'Without PO' : 'ไม่ผ่านใบสั่งซื้อ',
        _ => e ? 'All' : 'ทั้งหมด',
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
      final j = await poGet('purchase_price', p);
      if (!mounted) return;
      final byItem = <String, List<Map<String, dynamic>>>{};
      for (final x in (j['pairs'] as List? ?? const [])) {
        final m = Map<String, dynamic>.from(x as Map);
        (byItem['${m['item_id']}'] ??= []).add(m);
      }
      final months = <String, List<Map<String, dynamic>>>{};
      for (final x in (j['months'] as List? ?? const [])) {
        final m = Map<String, dynamic>.from(x as Map);
        (months['${m['item_id']}'] ??= []).add(m);
      }
      setState(() {
        _items = [
          for (final x in (j['items'] as List? ?? const []))
            () {
              final r = Map<String, dynamic>.from(x as Map);
              final vs = byItem['${r['item_id']}'] ?? [];
              vs.sort((a, b) => arNum(a['avg_price']).compareTo(arNum(b['avg_price'])));
              return _Item(r, vs);
            }()
        ];
        _months = months;
        _runParams = p;
        _generated = true;
        _runCond = [
          '${e ? 'Date' : 'วันที่'} ${_ymd(_from, e)} - ${_ymd(_to, e)}',
          _ap.label(e),
          _bt.isEmpty ? '' : '${e ? 'Business type' : 'ประเภทธุรกิจ'}: ${_btList.where((x) => _bt.contains(x.id)).map((x) => x.code).join(', ')}',
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          if (_po != 'all') _poName(_po, e),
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
        'po': _po,
        'thr': _thr,
        'show': _show,
        's': _sort,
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
      _po = '${p['po'] ?? 'all'}';
      _thr = (p['thr'] as num?)?.toDouble() ?? 5;
      _show = const ['all', 'up', 'std', 'multi'].contains(p['show']) ? '${p['show']}' : 'all';
      _sort = const ['spend', 'chg', 'extra', 'code'].contains(p['s']) ? '${p['s']}' : 'spend';
      final src = (p['src'] as List?) ?? const [true, true, true];
      _srcIm = src.isNotEmpty && src[0] == true;
      _srcAp = src.length > 1 && src[1] == true;
      _srcRecv = src.length > 2 && src[2] == true;
    });
    _generate();
  }

  List<Widget> _filters(bool e) => [
        ArDateRangeCard(
            no: 1,
            isEnglish: e,
            label: e ? 'Purchase date (bill date; receipt date if not billed)' : 'วันที่ซื้อ (วันที่ตั้งหนี้ ยังไม่ตั้งหนี้ใช้วันที่รับของ)',
            from: _from,
            to: _to,
            onChanged: (a, b) => setState(() {
                  _from = a;
                  _to = b;
                })),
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
        PoWarehouseCard(no: 5, isEnglish: e, selected: _wh, onChanged: () => setState(() {})),
        ReportFilterCard(no: 6, title: e ? 'Purchase order and sources' : 'ใบสั่งซื้อและแหล่งข้อมูล', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Purchase order' : 'ใบสั่งซื้อ'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in const ['all', 'with', 'without']) ReportChip(_poName(k, e), _po == k, () => setState(() => _po = k)),
          ]),
          ReportLabel(e ? 'Data sources' : 'แหล่งข้อมูล'),
          ReportCheck(e ? 'Stock purchases billed (IM)' : 'ซื้อสินค้าที่ตั้งหนี้แล้ว (IM)', _srcIm, (v) => setState(() => _srcIm = v)),
          ReportCheck(e ? 'Bills entered in AP (with item code)' : 'ใบตั้งหนี้ที่บันทึกใน AP (มีรหัสสินค้า)', _srcAp, (v) => setState(() => _srcAp = v)),
          ReportCheck(e ? 'Received, not yet billed' : 'รับของแล้วรอใบแจ้งหนี้', _srcRecv, (v) => setState(() => _srcRecv = v), hint: e ? 'price entered on receipt' : 'ราคาที่กรอกตอนรับ'),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'po_purchase_price', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Purchase Price Trend & Vendor Comparison' : 'แนวโน้มราคาซื้อและเทียบผู้ขาย'));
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

  void _set(VoidCallback f) => setState(() {
        f();
        _version++;
      });

  Widget _toolbar(bool e) => Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(e ? 'Flag above:' : 'เกณฑ์เตือน:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
        for (final t in const [3.0, 5.0, 10.0]) ReportChip('${t.toStringAsFixed(0)}%', _thr == t, () => _set(() => _thr = t)),
        const SizedBox(width: 12),
        Text(e ? 'Show:' : 'แสดง:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
        for (final s in const ['all', 'up', 'std', 'multi'])
          ReportChip(
              switch (s) {
                'up' => e ? 'Price up vs previous' : 'ราคาขึ้นจากครั้งก่อน',
                'std' => e ? 'Above standard cost' : 'สูงกว่าต้นทุนมาตรฐาน',
                'multi' => e ? 'Several vendors' : 'มีหลายผู้ขาย',
                _ => e ? 'All items' : 'ทุกสินค้า',
              },
              _show == s,
              () => _set(() => _show = s)),
        const SizedBox(width: 12),
        Text(e ? 'Sort:' : 'เรียง:', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
        for (final s in const ['spend', 'chg', 'extra', 'code'])
          ReportChip(
              switch (s) {
                'chg' => e ? 'Biggest price rise' : 'ราคาขึ้นมากก่อน',
                'extra' => e ? 'Most paid over best vendor' : 'จ่ายเกินผู้ขายที่ถูกที่สุดมากก่อน',
                'code' => e ? 'By code' : 'ตามรหัส',
                _ => e ? 'Highest spend' : 'ยอดซื้อมากก่อน',
              },
              _sort == s,
              () => _set(() => _sort = s)),
        const SizedBox(width: 12),
        Container(width: 14, height: 14, decoration: BoxDecoration(color: _warnBg, border: Border.all(color: const Color(0xFFE4A9A3)), borderRadius: BorderRadius.circular(3))),
        Text(e ? 'above the flag %' : 'เกินเกณฑ์เตือน', style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
      ]);

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    bool over(double? p) => p != null && p > _thr;
    final items = _items.where((it) => switch (_show) {
          'up' => over(it.chg),
          'std' => over(it.vsStd),
          'multi' => it.nVendors > 1,
          _ => true,
        }).toList()
      ..sort((a, b) => switch (_sort) {
            'chg' => (b.chg ?? -1e9).compareTo(a.chg ?? -1e9),
            'extra' => b.extra.compareTo(a.extra),
            'code' => a.code.compareTo(b.code),
            _ => b.net.compareTo(a.net),
          });

    final cols = [
      ArCol(e ? 'Item / vendor' : 'สินค้า / ผู้ขาย', 8),
      ArCol(e ? 'Buys' : 'ครั้ง', 1.4, fmt: ArFmt.int),
      ArCol(e ? 'Qty (base)' : 'จำนวน (หน่วยหลัก)', 2.4, fmt: ArFmt.qty),
      ArCol(e ? 'Unit' : 'หน่วย', 1.4),
      ArCol(e ? 'Net purchases' : 'ยอดซื้อสุทธิ', 2.8, fmt: ArFmt.money),
      ArCol(e ? 'Avg price' : 'ราคาเฉลี่ย', 2.4, fmt: ArFmt.money),
      ArCol(e ? 'Lowest' : 'ต่ำสุด', 2.2, fmt: ArFmt.money),
      ArCol(e ? 'Highest' : 'สูงสุด', 2.2, fmt: ArFmt.money),
      ArCol(e ? 'Last price' : 'ราคาล่าสุด', 2.4, fmt: ArFmt.money),
      ArCol(e ? 'Last bought' : 'ซื้อล่าสุด', 2.2),
      ArCol(e ? 'vs previous' : 'เทียบครั้งก่อน', 2.0, fmt: ArFmt.pct),
      ArCol(e ? 'Std cost' : 'ต้นทุนมาตรฐาน', 2.2, fmt: ArFmt.money),
      ArCol(e ? 'vs std' : 'เทียบมาตรฐาน', 2.0, fmt: ArFmt.pct),
      ArCol(e ? 'vs best vendor' : 'เทียบผู้ขายถูกสุด', 2.0, fmt: ArFmt.pct),
      ArCol(e ? 'Paid over best' : 'จ่ายเกินผู้ขายถูกสุด', 2.6, fmt: ArFmt.money),
    ];
    String dt(Object? s) {
      final d = DateTime.tryParse('${s ?? ''}');
      return d == null ? '' : _ymd(d, e);
    }

    final rows = <ArRow>[];
    final shown = <(_Item, Map<String, dynamic>?)?>[];
    for (final it in items) {
      rows.add(ArRow(
          ArRowKind.group,
          [
            '${it.label(e)}  (${it.nVendors} ${e ? 'vendors' : 'ผู้ขาย'})',
            arNum(it.r['n']),
            arNum(it.r['qty']),
            it.unit(e),
            it.net,
            it.avg,
            it.vendors.map((v) => arNum(v['min_price'])).fold<double?>(null, (a, b) => a == null || b < a ? b : a),
            it.vendors.map((v) => arNum(v['max_price'])).fold<double?>(null, (a, b) => a == null || b > a ? b : a),
            it.last,
            dt(it.r['last_date']),
            it.chg,
            it.std,
            it.vsStd,
            null,
            it.nVendors < 2 ? null : it.extra,
          ],
          customerCode: 'I:${it.id}',
          customerName: it.label(e)));
      shown.add((it, null));
      for (final v in it.vendors) {
        final vend = [v['vendor_code'], imName(v, 'vendor_name_th', 'vendor_name_en', e)].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');
        final avg = arNum(v['avg_price']);
        final isBest = it.nVendors > 1 && avg == it.bestAvg;
        rows.add(ArRow(
            ArRowKind.detail,
            [
              isBest ? '$vend  ${e ? '(lowest)' : '(ถูกสุด)'}' : vend,
              arNum(v['n']),
              arNum(v['qty']),
              it.unit(e),
              arNum(v['net']),
              avg,
              arNum(v['min_price']),
              arNum(v['max_price']),
              arNum(v['last_price']),
              dt(v['last_date']),
              _pct(_numOrNull(v['last_price']), _numOrNull(v['first_price'])),
              null,
              _pct(_numOrNull(v['last_price']), it.std),
              it.nVendors < 2 ? null : _pct(avg, it.bestAvg),
              it.nVendors < 2 ? null : it.extraOf(v),
            ],
            indent: 1,
            customerCode: 'V:${it.id}:${v['vendor_id']}',
            customerName: '${it.code} · $vend',
            color: isBest ? _bestColor : null));
        shown.add((it, v));
      }
    }
    _shown = shown;

    // ตัวเลขสรุป (ทุกสินค้าในผลลัพธ์ ไม่ขึ้นกับตัวกรองแสดง)
    final all = _items;
    final spend = all.fold(0.0, (a, it) => a + it.net);
    final multi = all.where((it) => it.nVendors > 1).length;
    final ups = all.where((it) => over(it.chg)).length;
    final aboveStd = all.where((it) => over(it.vsStd)).length;
    final withStd = all.where((it) => it.std != null).length;
    final extra = all.fold(0.0, (a, it) => a + it.extra);
    final kpis = [
      ImKpi(e ? 'Items bought' : 'สินค้าที่ซื้อ', '${all.length}', '${e ? 'spend' : 'ยอดซื้อ'} ${arMoney.format(spend)} $base'),
      ImKpi(e ? 'Bought from several vendors' : 'ซื้อจากหลายผู้ขาย', '$multi', e ? 'can be compared' : 'เทียบราคาผู้ขายได้'),
      ImKpi(e ? 'Last price up vs previous' : 'ราคาล่าสุดขึ้นจากครั้งก่อน', '$ups', '${e ? 'more than' : 'เกิน'} ${_thr.toStringAsFixed(0)}%', warn: ups > 0, onTap: ups == 0 ? null : () => _set(() => _show = 'up')),
      ImKpi(e ? 'Above standard cost' : 'สูงกว่าต้นทุนมาตรฐาน', '$aboveStd', '${e ? 'of' : 'จาก'} $withStd ${e ? 'items with a standard cost' : 'สินค้าที่มีต้นทุนมาตรฐาน'}', warn: aboveStd > 0, onTap: aboveStd == 0 ? null : () => _set(() => _show = 'std')),
      ImKpi(e ? 'Paid over the lowest vendor' : 'จ่ายเกินผู้ขายที่ถูกที่สุด', arMoney.format(extra), e ? 'if all bought at the lowest average' : 'ถ้าซื้อทั้งหมดที่ราคาเฉลี่ยของผู้ขายที่ถูกที่สุด', onTap: multi == 0 ? null : () => _set(() => _show = 'multi')),
    ];

    return ArReportResult(
      key: const ValueKey('popurchaseprice'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'แนวโน้มราคาซื้อ',
      fileEn: 'PurchasePrice',
      condition: _runCond,
      summary: [
        '${items.length} ${e ? 'items' : 'สินค้า'}',
        '${e ? 'flag above' : 'เกณฑ์เตือน'} ${_thr.toStringAsFixed(0)}%',
        e ? 'price = net before VAT ÷ base qty' : 'ราคา = ยอดสุทธิก่อน VAT ÷ จำนวนหน่วยหลัก',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No item purchases in this period' : 'ไม่มีการซื้อสินค้าในช่วงนี้',
      cellBg: (ri, ci) {
        if (ri >= _shown.length || _shown[ri] == null) return null;
        final row = rows[ri].cells;
        if (ci == 10 || ci == 12 || ci == 13) {
          final v = row[ci];
          return v is double && v > _thr ? _warnBg : null;
        }
        return null;
      },
      onCustomer: (code, name) {
        if (code.startsWith('I:')) {
          final it = _items.firstWhere((x) => 'I:${x.id}' == code);
          _showTrend(it, e);
        } else if (code.startsWith('V:')) {
          final parts = code.split(':');
          showPurchaseLines(context, params: {..._runParams, 'line_kind': 'item', 'item_ids': parts[1], 'vendor_ids': parts[2], 'drill_dim': 'item', 'drill_key': parts[1]}, title: name, isEnglish: e);
        }
      },
    );
  }

  /// ราคาเฉลี่ยรายเดือนของสินค้า + ปุ่มดูบรรทัดซื้อ
  Future<void> _showTrend(_Item it, bool e) async {
    final ms = _months[it.id] ?? const [];
    final th = ScreenTheme.of(context);
    final maxP = ms.fold<double>(0, (a, m) => arNum(m['avg_price']) > a ? arNum(m['avg_price']) : a);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        titlePadding: EdgeInsets.zero,
        title: Container(
          color: th.bar,
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(children: [
            Expanded(child: Text('${e ? 'Monthly average price' : 'ราคาเฉลี่ยรายเดือน'}: ${it.label(e)}', style: const TextStyle(color: Colors.white, fontSize: 15))),
            IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, color: Colors.white)),
          ]),
        ),
        content: SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${e ? 'Per' : 'ต่อ'} ${it.unit(e)}${it.std == null ? '' : ' · ${e ? 'standard cost' : 'ต้นทุนมาตรฐาน'} ${arMoney.format(it.std)}'}', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
            const SizedBox(height: 8),
            for (var i = 0; i < ms.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  SizedBox(width: 70, child: Text('${ms[i]['ym']}', style: const TextStyle(fontSize: 12.5))),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (_, c) => Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                            height: 12,
                            width: maxP <= 0 ? 0 : c.maxWidth * arNum(ms[i]['avg_price']) / maxP,
                            decoration: BoxDecoration(color: th.bar, borderRadius: const BorderRadius.horizontal(right: Radius.circular(3)))),
                      ),
                    ),
                  ),
                  SizedBox(width: 90, child: Text(arMoney.format(arNum(ms[i]['avg_price'])), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()]))),
                  SizedBox(
                    width: 70,
                    child: Text(
                      i == 0 ? '' : () {
                        final p = _pct(arNum(ms[i]['avg_price']), arNum(ms[i - 1]['avg_price']));
                        return p == null ? '' : '${p >= 0 ? '+' : ''}${p.toStringAsFixed(1)}%';
                      }(),
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 12, color: ImKit.ink2),
                    ),
                  ),
                ]),
              ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              showPurchaseLines(context, params: {..._runParams, 'line_kind': 'item', 'drill_dim': 'item', 'drill_key': it.id}, title: it.label(e), isEnglish: e);
            },
            child: Text(e ? 'Purchase lines' : 'ดูบรรทัดซื้อ'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Close' : 'ปิด')),
        ],
      ),
    );
  }
}
