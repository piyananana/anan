// lib/po/screens/po_purchase_daily_screen.dart — รายวันซื้อและประวัติการซื้อ บนชุดรายงานกลาง
// (user 2026-12-20 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 1 รายงานที่ 3; ข้อมูลจาก v_purchase_line ชุดเดียวกับตารางไขว้)
//   ทดแทนรายงานระบบเดิม: ยอดซื้อเรียงตามรหัสเจ้าหนี้/รหัสสินค้า · ประวัติการซื้อสินค้าตามรหัสสินค้า/ชื่อสินค้า/รหัสเจ้าหนี้
//   ซ้าย: ช่วงวันที่ · ผู้ขาย · ประเภทธุรกิจ · สินค้า · คลัง · รายการ/ใบสั่งซื้อ/แหล่งข้อมูล · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + แถบรูปแบบ (เปลี่ยนได้โดยไม่ต้องประมวลผลใหม่):
//        รายวัน (วันที่ > บรรทัดซื้อ) · ตามเอกสาร (วันที่ > ใบละแถว) · ตามสินค้า (สินค้า > บรรทัด + ราคาเทียบครั้งก่อน)
//        · ตามผู้ขาย (ผู้ขาย > บรรทัด) · ของแถม รวม/ไม่รวม/เฉพาะของแถม · ค้นหาเลขที่เอกสาร/PO/ผู้ขาย/สินค้า
//   ราคาต่อหน่วย = ยอดก่อนส่วนลด ÷ จำนวนตามหน่วยในเอกสาร · แถวรวมกลุ่มแสดงจำนวน/ราคาเฉลี่ยเมื่อทุกบรรทัดใช้หน่วยเดียวกัน
//   backend: GET /po/purchase_daily (บรรทัดซื้อทั้งหมด สูงสุด 20,000 บรรทัด)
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
import '../widgets/po_report_kit.dart';
import '../../utils/date_utils.dart';

import '../../im/models/im_uom.dart';
const _layouts = ['day', 'doc', 'item', 'vendor'];
const _thDays = ['จ.', 'อ.', 'พ.', 'พฤ.', 'ศ.', 'ส.', 'อา.'];
const _enDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _freeColor = Color(0xFF8A5A00);
const _returnColor = Color(0xFFB3261E);
const _unbilledColor = Color(0xFF5F6B76);

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

String _layoutName(String l, bool e) => switch (l) {
      'doc' => e ? 'By document' : 'ตามเอกสาร',
      'item' => e ? 'Purchase history by item' : 'ประวัติตามสินค้า',
      'vendor' => e ? 'Purchase history by vendor' : 'ประวัติตามผู้ขาย',
      _ => e ? 'Daily (line detail)' : 'รายวัน (รายบรรทัด)',
    };

/// บรรทัดซื้อหนึ่งบรรทัดจาก API
class _L {
  final Map<String, dynamic> r;
  _L(this.r);
  DateTime get date => parseLocalDateNullable(r['doc_date']) ?? DateTime(2000);
  String get dateKey => '${r['doc_date']}';
  String get docKey => '${r['doc_key']}';
  String get docNo => '${r['doc_no'] ?? ''}';
  String get apDocNo => '${r['ap_doc_no'] ?? ''}';
  String get docNoFull => apDocNo.isNotEmpty && apDocNo != docNo ? '$docNo / $apDocNo' : docNo;
  String get poNo => '${r['po_doc_no'] ?? ''}';
  String get vendCode => '${r['vendor_code'] ?? ''}';
  String vendName(bool e) {
    final en = '${r['vendor_name_en'] ?? ''}'.trim();
    return e && en.isNotEmpty ? en : '${r['vendor_name_th'] ?? ''}';
  }

  String vend(bool e) => [vendCode, vendName(e)].where((s) => s.isNotEmpty).join('  ');
  String get itemCode => '${r['item_code'] ?? ''}';
  String itemName(bool e) {
    final en = '${r['item_name_en'] ?? ''}'.trim();
    return e && en.isNotEmpty ? en : '${r['item_name'] ?? ''}';
  }

  String item(bool e) => [itemCode, itemName(e), if (free) (e ? '[free]' : '[แถม]')].where((s) => s.isNotEmpty).join('  ');
  String get itemKey => itemCode.isNotEmpty ? 'c:$itemCode' : 'n:${r['item_name'] ?? ''}';
  bool get free => r['is_free'] == true;
  bool get billed => r['is_billed'] != false;
  String get unit => '${r['unit_code'] ?? ''}';
  String unitName(bool e) => uomNameOf(r, e, 'unit');
  double get qty => arNum(r['qty']);
  double get gross => arNum(r['gross']);
  double get discount => arNum(r['discount']);
  double get net => arNum(r['net']);
  double get vat => arNum(r['vat']);
  double? get price => qty.abs() > 0.0000001 && gross.abs() >= 0.005 ? (gross / qty).abs() : null;
  bool get isReturn => net < 0;
  String docType(bool e) {
    final en = '${r['doc_name_en'] ?? ''}'.trim();
    return '${r['doc_code'] ?? ''}  ${e && en.isNotEmpty ? en : (r['doc_name'] ?? '')}'.trim();
  }

  bool matches(String q) {
    if (q.isEmpty) return true;
    for (final s in [docNo, apDocNo, poNo, vendCode, '${r['vendor_name_th'] ?? ''}', '${r['vendor_name_en'] ?? ''}', itemCode, '${r['item_name'] ?? ''}', '${r['item_name_en'] ?? ''}']) {
      if (s.toLowerCase().contains(q)) return true;
    }
    return false;
  }
}

/// ยอดรวมของกลุ่มบรรทัด
class _Sum {
  double qty = 0, gross = 0, discount = 0, net = 0, vat = 0;
  final Set<String> units = {};
  _L? first;
  int n = 0;
  void add(_L l) {
    qty += l.qty;
    gross += l.gross;
    discount += l.discount;
    net += l.net;
    vat += l.vat;
    units.add(l.unit);
    first ??= l;
    n++;
  }

  bool get oneUnit => units.length == 1;
  double? get price => oneUnit && qty.abs() > 0.0000001 && gross.abs() >= 0.005 ? gross / qty : null;
}

class PoPurchaseDailyScreen extends StatefulWidget {
  const PoPurchaseDailyScreen({super.key});
  @override
  State<PoPurchaseDailyScreen> createState() => _State();
}

class _State extends State<PoPurchaseDailyScreen> {
  final _ap = ApFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {}, _bt = {};
  static List<ArLookup> _btList = [];
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _layout = 'day', _free = 'all', _kind = 'all', _po = 'all';
  bool _srcIm = true, _srcAp = true, _srcRecv = true;
  final _search = TextEditingController();

  // ผลที่ประมวลผลแล้ว
  List<_L> _lines = [];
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
    _ap.dispose();
    _im.dispose();
    _search.dispose();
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
        if (_po != 'all') 'po_link': _po,
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
      };

  String _kindName(String k, bool e) => switch (k) {
        'item' => e ? 'Items only' : 'เฉพาะสินค้า',
        'expense' => e ? 'Expenses only' : 'เฉพาะค่าใช้จ่าย',
        _ => e ? 'Items and expenses' : 'สินค้าและค่าใช้จ่าย',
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
      final j = await poGet('purchase_daily', _params());
      if (!mounted) return;
      setState(() {
        _lines = [for (final x in (j['rows'] as List? ?? const [])) _L(Map<String, dynamic>.from(x as Map))];
        _truncated = j['truncated'] == true;
        _limit = arNum(j['limit']).toInt();
        _generated = true;
        _runCond = [
          '${e ? 'Date' : 'วันที่'} ${_ymd(_from, e)} - ${_ymd(_to, e)}',
          _ap.label(e),
          _bt.isEmpty ? '' : '${e ? 'Business type' : 'ประเภทธุรกิจ'}: ${_btList.where((x) => _bt.contains(x.id)).map((x) => x.code).join(', ')}',
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
          if (_kind != 'all') _kindName(_kind, e),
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
      if (_truncated) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e ? 'Showing the first $_limit lines only — narrow the date range or filters' : 'แสดงเพียง $_limit บรรทัดแรก — กรุณาลดช่วงวันที่หรือเพิ่มเงื่อนไข'),
            backgroundColor: Colors.orange.shade800));
      }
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
        'l': _layout,
        'f': _free,
        'k': _kind,
        'po': _po,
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
      _layout = _layouts.contains(p['l']) ? '${p['l']}' : 'day';
      _free = const ['all', 'none', 'only'].contains(p['f']) ? '${p['f']}' : 'all';
      _kind = '${p['k'] ?? 'all'}';
      _po = '${p['po'] ?? 'all'}';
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
      (e ? 'Today' : 'วันนี้', today, today),
      (e ? 'Yesterday' : 'เมื่อวาน', today.subtract(const Duration(days: 1)), today.subtract(const Duration(days: 1))),
      (e ? 'This week' : 'สัปดาห์นี้', today.subtract(Duration(days: today.weekday - 1)), today),
      (e ? 'Month to date' : 'ต้นเดือนถึงวันนี้', DateTime(n.year, n.month, 1), today),
      (e ? 'Last month' : 'เดือนก่อน', DateTime(n.year, n.month - 1, 1), DateTime(n.year, n.month, 0)),
      (e ? 'Year to date' : 'ต้นปีถึงวันนี้', DateTime(n.year, 1, 1), today),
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
        ReportFilterCard(no: 6, title: e ? 'Lines and sources' : 'รายการและแหล่งข้อมูล', color: ImKit.gMore, children: [
          ReportLabel(e ? 'Lines' : 'รายการ'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in const ['all', 'item', 'expense']) ReportChip(_kindName(k, e), _kind == k, () => setState(() => _kind = k)),
          ]),
          ReportLabel(e ? 'Purchase order' : 'ใบสั่งซื้อ'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in const ['all', 'with', 'without']) ReportChip(_poName(k, e), _po == k, () => setState(() => _po = k)),
          ]),
          ReportLabel(e ? 'Data sources' : 'แหล่งข้อมูล'),
          ReportCheck(e ? 'Stock purchases billed (IM)' : 'ซื้อสินค้าที่ตั้งหนี้แล้ว (IM)', _srcIm, (v) => setState(() => _srcIm = v)),
          ReportCheck(e ? 'Bills entered in AP' : 'ใบตั้งหนี้/ลดหนี้ที่บันทึกใน AP', _srcAp, (v) => setState(() => _srcAp = v), hint: e ? 'expenses, services, consignment settlement' : 'ค่าใช้จ่าย งานบริการ ตัดฝากขาย'),
          ReportCheck(e ? 'Received, not yet billed' : 'รับของแล้วรอใบแจ้งหนี้', _srcRecv, (v) => setState(() => _srcRecv = v), hint: e ? 'shown in grey; valued at the receipt price' : 'แสดงตัวอักษรสีเทา มูลค่าตามราคาตอนรับ'),
        ]),
        ReportFilterCard(no: 7, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'po_purchase_daily', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Daily Purchases & Purchase History' : 'รายวันซื้อและประวัติการซื้อ'));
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
        SizedBox(
          width: 280,
          height: 34,
          child: TextField(
            controller: _search,
            onChanged: (_) => _set(() {}),
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              isDense: true,
              hintText: e ? 'Search doc no. / PO / vendor / item' : 'ค้นหาเลขที่ / PO / ผู้ขาย / สินค้า',
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: _search.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => _set(_search.clear)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
            ),
          ),
        ),
      ]);

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    final q = _search.text.trim().toLowerCase();
    final lines = _lines.where((l) => (_free == 'all' || (_free == 'only') == l.free) && l.matches(q)).toList();

    // ── คอลัมน์ตามรูปแบบ ──
    final qtyCols = [
      ArCol(e ? 'Qty' : 'จำนวน', 2.2, fmt: ArFmt.qty),
      ArCol(e ? 'Unit' : 'หน่วย', 1.6),
      ArCol(e ? 'Unit price' : 'ราคา/หน่วย', 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Discount' : 'ส่วนลด', 2.4, fmt: ArFmt.money),
      ArCol(e ? 'Net purchases' : 'ยอดซื้อสุทธิ', 3, fmt: ArFmt.money),
    ];
    final poCol = ArCol(e ? 'PO' : 'ใบสั่งซื้อ', 2.6);
    List<Object?> qtyCells(_Sum s) => [s.oneUnit ? s.qty : null, s.oneUnit ? s.first!.unitName(e) : '', s.price, s.discount, s.net];
    _Sum one(_L l) => _Sum()..add(l);
    Color? colorOf(_L l) => l.isReturn ? _returnColor : (l.free ? _freeColor : (!l.billed ? _unbilledColor : null));

    final cols = <ArCol>[];
    final rows = <ArRow>[];
    final total = _Sum();
    for (final l in lines) {
      total.add(l);
    }

    String dayLabel(DateTime d, int n) => '${_ymd(d, e)} ${e ? _enDays[d.weekday - 1] : _thDays[d.weekday - 1]}  ($n ${e ? 'lines' : 'บรรทัด'})';

    Map<String, List<_L>> groupBy(Iterable<_L> src, String Function(_L) key) {
      final m = <String, List<_L>>{};
      for (final l in src) {
        (m[key(l)] ??= []).add(l);
      }
      return m;
    }

    var priceUps = 0;
    switch (_layout) {
      case 'doc':
        cols.addAll([
          ArCol(e ? 'Date / Doc no.' : 'วันที่ / เลขที่เอกสาร', 5),
          ArCol(e ? 'Doc type' : 'ประเภทเอกสาร', 4),
          ArCol(e ? 'Vendor' : 'ผู้ขาย', 8),
          ArCol(e ? 'Lines' : 'บรรทัด', 1.4, fmt: ArFmt.int),
          ArCol(e ? 'Before discount' : 'ก่อนส่วนลด', 3, fmt: ArFmt.money),
          ArCol(e ? 'Discount' : 'ส่วนลด', 2.4, fmt: ArFmt.money),
          ArCol(e ? 'Net purchases' : 'ยอดซื้อสุทธิ', 3, fmt: ArFmt.money),
          ArCol(e ? 'Input VAT' : 'ภาษีซื้อ', 2.4, fmt: ArFmt.money),
          ArCol(e ? 'Total' : 'รวมเงิน', 3, fmt: ArFmt.money),
          poCol,
        ]);
        List<Object?> docCells(Object first, String type, String vend, _Sum s, String po) => [first, type, vend, s.n, s.gross, s.discount, s.net, s.vat, s.net + s.vat, po];
        final days = groupBy(lines, (l) => l.dateKey);
        for (final d in days.entries) {
          final ds = _Sum();
          for (final l in d.value) {
            ds.add(l);
          }
          final docs = groupBy(d.value, (l) => l.docKey);
          final d0 = d.value.first.date;
          rows.add(ArRow(ArRowKind.group, [
            '${_ymd(d0, e)} ${e ? _enDays[d0.weekday - 1] : _thDays[d0.weekday - 1]}  (${docs.length} ${e ? 'docs' : 'ใบ'})',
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
            final pos = doc.map((l) => l.poNo).where((x) => x.isNotEmpty).toSet().join(', ');
            rows.add(ArRow(ArRowKind.detail, docCells(f.docNoFull, f.docType(e), f.vend(e), s, pos),
                indent: 1, customerCode: 'DOC:${f.docNo}', customerName: f.docNoFull, color: s.net < 0 ? _returnColor : (!f.billed ? _unbilledColor : null)));
          }
        }
        if (rows.isNotEmpty) rows.add(ArRow(ArRowKind.total, docCells(e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', total, '')));
        break;
      case 'item':
      case 'vendor':
        final byItem = _layout == 'item';
        cols.addAll([
          ArCol(byItem ? (e ? 'Item / Date' : 'สินค้า / วันที่') : (e ? 'Vendor / Date' : 'ผู้ขาย / วันที่'), 5),
          ArCol(e ? 'Doc no.' : 'เลขที่เอกสาร', 3.6),
          ArCol(byItem ? (e ? 'Vendor' : 'ผู้ขาย') : (e ? 'Item' : 'สินค้า'), 8),
          ...qtyCols,
          if (byItem) ArCol(e ? 'vs previous' : 'เทียบครั้งก่อน', 2.2, fmt: ArFmt.pct),
          poCol,
        ]);
        final groups = groupBy(lines, (l) => byItem ? l.itemKey : '${l.r['vendor_id']}');
        final keys = groups.keys.toList()
          ..sort((a, b) {
            final la = groups[a]!.first, lb = groups[b]!.first;
            return byItem ? la.item(e).compareTo(lb.item(e)) : la.vendCode.compareTo(lb.vendCode);
          });
        for (final k in keys) {
          final g = groups[k]!;
          final s = _Sum();
          for (final l in g) {
            s.add(l);
          }
          final f = g.first;
          final label = byItem ? [f.itemCode, f.itemName(e)].where((x) => x.isNotEmpty).join('  ') : f.vend(e);
          rows.add(ArRow(ArRowKind.group, ['$label  (${g.length})', '', '', ...qtyCells(s), if (byItem) null, '']));
          // ราคาเทียบครั้งก่อน: บรรทัดซื้อก่อนหน้าของสินค้าเดียวกัน หน่วยเดียวกัน (ไม่นับส่งคืน/ของแถม/บรรทัดไม่มีราคา)
          final lastPrice = <String, double>{};
          for (final l in g) {
            double? chg;
            final p = l.price;
            if (byItem && p != null && !l.free && !l.isReturn) {
              final prev = lastPrice[l.unit];
              if (prev != null && prev > 0) {
                chg = (p / prev - 1) * 100;
                if (chg >= 0.05) priceUps++;
              }
              lastPrice[l.unit] = p;
            }
            rows.add(ArRow(ArRowKind.detail, [_ymd(l.date, e), l.docNoFull, byItem ? l.vend(e) : l.item(e), ...qtyCells(one(l)), if (byItem) chg, l.poNo],
                indent: 1, color: colorOf(l)));
          }
        }
        if (rows.isNotEmpty) rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', ...qtyCells(total), if (byItem) null, '']));
        break;
      default: // day
        cols.addAll([
          ArCol(e ? 'Date / Doc no.' : 'วันที่ / เลขที่เอกสาร', 5),
          ArCol(e ? 'Vendor' : 'ผู้ขาย', 7),
          ArCol(e ? 'Item / description' : 'สินค้า / รายการ', 7.5),
          ...qtyCols,
          poCol,
        ]);
        final days = groupBy(lines, (l) => l.dateKey);
        for (final d in days.values) {
          final s = _Sum();
          for (final l in d) {
            s.add(l);
          }
          rows.add(ArRow(ArRowKind.group, [dayLabel(d.first.date, d.length), '', '', ...qtyCells(s), '']));
          String? prevDoc;
          for (final l in d) {
            final first = l.docKey != prevDoc;
            prevDoc = l.docKey;
            rows.add(ArRow(ArRowKind.detail, [first ? l.docNoFull : '', first ? l.vend(e) : '', l.item(e), ...qtyCells(one(l)), l.poNo], indent: 1, color: colorOf(l)));
          }
        }
        if (rows.isNotEmpty) rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', ...qtyCells(total), '']));
    }

    // ── ตัวเลขสรุป (ตามบรรทัดที่แสดง) ──
    final docs = lines.map((l) => l.docKey).toSet().length;
    final vendors = lines.map((l) => l.r['vendor_id']).toSet().length;
    final returns = lines.where((l) => l.net < 0).fold(0.0, (a, l) => a + l.net);
    final unbilled = lines.where((l) => !l.billed).fold(0.0, (a, l) => a + l.net);
    final noPo = lines.where((l) => l.poNo.isEmpty).fold(0.0, (a, l) => a + l.net);
    final days = lines.map((l) => l.dateKey).toSet().length;
    final kpis = [
      ImKpi(e ? 'Net purchases' : 'ยอดซื้อสุทธิ', '${arMoney.format(total.net)} $base', '${e ? 'input VAT' : 'ภาษีซื้อ'} ${arMoney.format(total.vat)}'),
      ImKpi(e ? 'Documents / lines' : 'เอกสาร / บรรทัด', '$docs / ${lines.length}',
          '$days ${e ? 'days with purchases' : 'วันที่มีซื้อ'}${days > 0 ? ' · ${e ? 'avg' : 'เฉลี่ย'} ${arMoney.format(total.net / days)}/${e ? 'day' : 'วัน'}' : ''}'),
      ImKpi(e ? 'Vendors' : 'ผู้ขาย', '$vendors', docs > 0 ? '${e ? 'avg' : 'เฉลี่ย'} ${arMoney.format(total.net / docs)}/${e ? 'doc' : 'ใบ'}' : ''),
      ImKpi(e ? 'Without PO' : 'ไม่ผ่านใบสั่งซื้อ', arMoney.format(noPo), total.net.abs() < 0.005 ? '' : '${(noPo / total.net * 100).toStringAsFixed(1)}% ${e ? 'of purchases' : 'ของยอดซื้อ'}'),
      ImKpi(e ? 'Received, not billed' : 'รับของรอใบแจ้งหนี้', arMoney.format(unbilled), '${e ? 'returns / credit notes' : 'ส่งคืน / ลดหนี้'} ${arMoney.format(-returns)}'),
      if (_layout == 'item') ImKpi(e ? 'Price rises vs previous' : 'ราคาสูงกว่าครั้งก่อน', '$priceUps ${e ? 'lines' : 'บรรทัด'}', e ? 'same item and unit, within the period' : 'สินค้าและหน่วยเดียวกัน ภายในช่วงที่เลือก', warn: priceUps > 0),
    ];

    return ArReportResult(
      key: const ValueKey('popurchasedaily'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: '$title · ${_layoutName(_layout, e)}',
      fileTh: 'รายวันซื้อ',
      fileEn: 'DailyPurchases',
      condition: [
        _runCond,
        if (_free != 'all') _free == 'only' ? (e ? 'free goods only' : 'เฉพาะของแถม') : (e ? 'excl. free goods' : 'ไม่รวมของแถม'),
        if (q.isNotEmpty) '${e ? 'search' : 'ค้นหา'}: ${_search.text.trim()}',
      ].join('  |  '),
      summary: [
        '${lines.length} ${e ? 'lines' : 'บรรทัด'} · $docs ${e ? 'documents' : 'เอกสาร'}',
        '${e ? 'net' : 'ยอดสุทธิ'} ${arMoney.format(total.net)}',
        if (_truncated) e ? 'first $_limit lines only' : 'แสดงเพียง $_limit บรรทัดแรก',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No purchases match the conditions' : 'ไม่มีรายการซื้อตามเงื่อนไข',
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
