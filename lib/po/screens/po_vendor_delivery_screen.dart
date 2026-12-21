// lib/po/screens/po_vendor_delivery_screen.dart — การส่งมอบของผู้ขาย บนชุดรายงานกลาง
// (user 2026-12-20 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 1 รายงานที่ 6)
//   คำถาม: ผู้ขายส่งครบตามจำนวนที่สั่งไหม ใช้กี่วันจากวันที่ PO ถึงรับของ
//   ซ้าย: ช่วงวันที่ PO · ผู้ขาย · สินค้า · คลัง · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + ตาราง จัดกลุ่มตามผู้ขาย/สินค้า/เดือนที่สั่ง (แสดงรายบรรทัด PO ได้)
//   สถานะบรรทัด PO: รับครบ · รับเกิน · ปิดก่อนครบ (PO ปิดแล้วรับไม่ครบ) · รับบางส่วน (ยังเปิด) · รอรับ (ยังไม่รับเลย)
//   บรรทัดที่ "จบแล้ว" = รับครบ / รับเกิน / ปิดก่อนครบ — อัตรารับครบและ fill rate คิดเฉพาะบรรทัดที่จบแล้ว
//   เกณฑ์จำนวนวัน (7/14/30) เตือนรับช้าและรอนาน
//   ระยะ 3 (2026-12-21): กำหนดส่งของบรรทัด PO (บรรทัด > หัว) → ส่งครบตรงเวลา (OTIF) = รับครบภายในกำหนดส่ง
//     วัดได้เมื่อมีกำหนดส่ง และบรรทัดจบแล้วหรือเลยกำหนดแล้ว · ช้า = วันรับครบ (หรือวันนี้ถ้ายังไม่ครบ) − กำหนดส่ง
//   backend: GET /po/vendor_delivery (controllers/po/poVendorDeliveryController.js)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ap/widgets/ap_report_kit.dart';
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

const _warnBg = Color(0xFFFBE3E1);
const _okColor = Color(0xFF1B6E3A);

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

String _statusName(String s, bool e) => switch (s) {
      'full' => e ? 'Received in full' : 'รับครบ',
      'over' => e ? 'Over-received' : 'รับเกิน',
      'short' => e ? 'Closed short' : 'ปิดก่อนครบ',
      'partial' => e ? 'Partly received' : 'รับบางส่วน',
      'open' => e ? 'Waiting' : 'รอรับ',
      _ => s,
    };

/// บรรทัด PO หนึ่งบรรทัดจาก API
class _L {
  final Map<String, dynamic> r;
  _L(this.r);
  double get ord => arNum(r['qty_ordered']);
  double get rec => arNum(r['qty_received']);
  double get price => arNum(r['unit_price_lc']);
  double get ordVal => ord * price;
  double get recVal => (rec < ord ? rec : ord) * price; // รับเกินไม่นับเกินจำนวนสั่ง
  bool get closed => r['po_status'] == 'Closed';
  int? get daysFirst => r['days_first'] == null ? null : arNum(r['days_first']).toInt();
  int? get daysLast => r['days_last'] == null ? null : arNum(r['days_last']).toInt();
  int get age => arNum(r['age_days']).toInt();
  int get receipts => arNum(r['receipts']).toInt();
  DateTime? get promised => r['promised_date'] == null ? null : DateTime.tryParse('${r['promised_date']}');
  double get qtyOnTime => arNum(r['qty_on_time']);
  // วัดตรงเวลาได้: มีกำหนดส่ง และบรรทัดจบแล้ว หรือเลยกำหนดส่งแล้ว (ยังเปิดอยู่ก่อนถึงกำหนด = ยังไม่นับ)
  bool get otdMeasurable {
    final p = promised;
    if (p == null) return false;
    final n = DateTime.now();
    return done || DateTime(n.year, n.month, n.day).isAfter(p);
  }

  bool get onTime => qtyOnTime >= ord - 0.000001;
  // วันที่ช้ากว่ากำหนด: รับครบแล้ว = วันรับครั้งสุดท้าย − กำหนดส่ง, ยังไม่ครบ = วันนี้ − กำหนดส่ง (0 = ไม่ช้า)
  int get lateDays {
    final p = promised;
    if (p == null) return 0;
    final n = DateTime.now();
    final end = complete ? (DateTime.tryParse('${r['last_date']}') ?? p) : (closed ? (DateTime.tryParse('${r['last_date']}') ?? p) : DateTime(n.year, n.month, n.day));
    final d = end.difference(p).inDays;
    return d > 0 ? d : 0;
  }
  String get status {
    const eps = 0.000001;
    if (rec > ord + eps) return 'over';
    if (rec >= ord - eps) return 'full';
    if (closed) return 'short';
    return rec > eps ? 'partial' : 'open';
  }

  bool get done => const ['full', 'over', 'short'].contains(status);
  bool get complete => status == 'full' || status == 'over';
  String vend(bool e) => [r['vendor_code'], imName(r, 'vendor_name_th', 'vendor_name_en', e)].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');
  String item(bool e) => [r['item_code'], e && '${r['item_name_en'] ?? ''}'.trim().isNotEmpty ? r['item_name_en'] : r['item_name']].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');
}

/// ยอดรวมของกลุ่ม
class _G {
  int n = 0, done = 0, complete = 0, over = 0, short = 0, partial = 0, open = 0, slow = 0, waitLong = 0, receipts = 0, received = 0;
  int otdN = 0, otdOk = 0, lateN = 0, lateSum = 0, noPromise = 0;
  double ordVal = 0, recVal = 0, doneOrd = 0, doneRec = 0;
  int sumFirst = 0, nFirst = 0, sumLast = 0, nLast = 0, maxFirst = 0;
  void add(_L l, int thr) {
    n++;
    ordVal += l.ordVal;
    recVal += l.recVal;
    switch (l.status) {
      case 'over':
        over++;
      case 'short':
        short++;
      case 'partial':
        partial++;
      case 'open':
        open++;
    }
    if (l.done) {
      done++;
      doneOrd += l.ordVal;
      doneRec += l.recVal;
    }
    if (l.complete) complete++;
    if (l.daysFirst != null) {
      received++;
      receipts += l.receipts;
      sumFirst += l.daysFirst!;
      nFirst++;
      if (l.daysFirst! > maxFirst) maxFirst = l.daysFirst!;
      if (l.daysFirst! > thr) slow++;
    }
    if (l.complete && l.daysLast != null) {
      sumLast += l.daysLast!;
      nLast++;
    }
    if (!l.done && l.age > thr) waitLong++;
    if (l.promised == null) noPromise++;
    if (l.otdMeasurable) {
      otdN++;
      if (l.onTime) {
        otdOk++;
      } else if (l.lateDays > 0) {
        lateN++;
        lateSum += l.lateDays;
      }
    }
  }

  double? get otdPct => otdN == 0 ? null : otdOk / otdN * 100;
  double? get avgLate => lateN == 0 ? null : lateSum / lateN;

  double? get completePct => done == 0 ? null : complete / done * 100;
  double? get fillPct => doneOrd <= 0.005 ? null : doneRec / doneOrd * 100;
  double? get avgFirst => nFirst == 0 ? null : sumFirst / nFirst;
  double? get avgLast => nLast == 0 ? null : sumLast / nLast;
  double? get receiptsPerLine => received == 0 ? null : receipts / received;
}

class PoVendorDeliveryScreen extends StatefulWidget {
  const PoVendorDeliveryScreen({super.key});
  @override
  State<PoVendorDeliveryScreen> createState() => _State();
}

class _State extends State<PoVendorDeliveryScreen> {
  final _ap = ApFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {};
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year - 1, DateTime.now().month, DateTime.now().day + 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _group = 'vendor', _sort = 'value', _show = 'all';
  int _thr = 14;
  bool _lines = false;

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
    _ap.dispose();
    _im.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await Future.wait([ApFilter.loadLookups(), ImFilter.loadLookups()]);
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Map<String, String> _params() => {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        ..._ap.params(type: false),
        ..._im.params(branch: false, uom: false, warehouse: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
      };

  Future<void> _generate() async {
    final e = _isEnglish;
    if (_to.isBefore(_from)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'The start date is after the end date' : 'วันที่เริ่มต้องไม่เกินวันที่สิ้นสุด'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _generating = true);
    try {
      final j = await poGet('vendor_delivery', _params());
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) _L(Map<String, dynamic>.from(x as Map))];
        _truncated = j['truncated'] == true;
        _limit = arNum(j['limit']).toInt();
        _generated = true;
        _runCond = [
          '${e ? 'PO date' : 'วันที่ใบสั่งซื้อ'} ${_ymd(_from, e)} - ${_ymd(_to, e)}',
          _ap.label(e),
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
      if (_truncated) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e ? 'Showing the first $_limit PO lines only — narrow the date range or filters' : 'แสดงเพียง $_limit บรรทัดแรก — กรุณาลดช่วงวันที่หรือเพิ่มเงื่อนไข'),
            backgroundColor: Colors.orange.shade800));
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Map<String, dynamic> _presetNow() => {'ap': _ap.toPreset(), 'im': _im.toPreset(), 'wh': _wh.toList(), 'g': _group, 'thr': _thr, 'l': _lines, 's': _sort};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['ap'] is Map) _ap.applyPreset(Map<String, dynamic>.from(p['ap'] as Map));
      if (p['im'] is Map) _im.applyPreset(Map<String, dynamic>.from(p['im'] as Map));
      _wh
        ..clear()
        ..addAll(((p['wh'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _group = const ['vendor', 'item', 'month'].contains(p['g']) ? '${p['g']}' : 'vendor';
      _thr = const [7, 14, 30].contains(p['thr']) ? p['thr'] as int : 14;
      _lines = p['l'] == true;
      _sort = const ['value', 'complete', 'days', 'code'].contains(p['s']) ? '${p['s']}' : 'value';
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
      ReportLabel(e ? 'Purchase order date (approved POs)' : 'วันที่ใบสั่งซื้อ (PO ที่อนุมัติแล้ว)'),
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
        ApFilterCard(filter: _ap, no: 2, isEnglish: e, onChanged: () => setState(() {}), showType: false),
        ImItemFilterCard(filter: _im, no: 3, isEnglish: e, onChanged: () => setState(() {}), showCosting: false, showBrand: true),
        PoWarehouseCard(no: 4, isEnglish: e, selected: _wh, onChanged: () => setState(() {}), label: e ? 'Warehouse of the PO' : 'คลังของใบสั่งซื้อ'),
        ReportFilterCard(no: 5, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'po_vendor_delivery', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Vendor Delivery Performance' : 'การส่งมอบของผู้ขาย'));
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

  Widget _toolbar(bool e) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(e ? 'Group by:' : 'จัดกลุ่ม:', style: label),
      for (final g in const ['vendor', 'item', 'month'])
        ReportChip(
            switch (g) { 'item' => e ? 'Item' : 'สินค้า', 'month' => e ? 'PO month' : 'เดือนที่สั่ง', _ => e ? 'Vendor' : 'ผู้ขาย' }, _group == g, () => _set(() => _group = g)),
      ReportChip(e ? 'Show PO lines' : 'แสดงรายบรรทัด PO', _lines, () => _set(() => _lines = !_lines)),
      const SizedBox(width: 12),
      Text(e ? 'Slow if over:' : 'เกณฑ์ช้า:', style: label),
      for (final t in const [7, 14, 30]) ReportChip('$t ${e ? 'days' : 'วัน'}', _thr == t, () => _set(() => _thr = t)),
      const SizedBox(width: 12),
      Text(e ? 'Lines:' : 'บรรทัด:', style: label),
      for (final s in const ['all', 'problem', 'open'])
        ReportChip(
            switch (s) {
              'problem' => e ? 'Short / over / slow' : 'ไม่ครบ / เกิน / ช้า',
              'open' => e ? 'Still open' : 'ยังไม่จบ',
              _ => e ? 'All' : 'ทั้งหมด',
            },
            _show == s,
            () => _set(() => _show = s)),
      const SizedBox(width: 12),
      Text(e ? 'Sort:' : 'เรียง:', style: label),
      for (final s in const ['value', 'complete', 'days', 'code'])
        ReportChip(
            switch (s) {
              'complete' => e ? 'Lowest completion' : 'รับครบน้อยก่อน',
              'days' => e ? 'Slowest' : 'ช้าที่สุดก่อน',
              'code' => e ? 'By code' : 'ตามรหัส',
              _ => e ? 'Highest order value' : 'มูลค่าสั่งมากก่อน',
            },
            _sort == s,
            () => _set(() => _sort = s)),
    ]);
  }

  bool _problem(_L l) =>
      l.status == 'short' || l.status == 'over' || (l.daysFirst != null && l.daysFirst! > _thr) || (!l.done && l.age > _thr) || (l.otdMeasurable && !l.onTime);

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    final lines = _rows.where((l) => switch (_show) { 'problem' => _problem(l), 'open' => !l.done, _ => true }).toList();
    String keyOf(_L l) => switch (_group) { 'item' => '${l.r['item_id'] ?? l.r['item_code']}', 'month' => '${l.r['po_date']}'.substring(0, 7), _ => '${l.r['vendor_id']}' };
    String labelOf(_L l) => switch (_group) { 'item' => l.item(e), 'month' => '${l.r['po_date']}'.substring(0, 7), _ => l.vend(e) };
    final groups = <String, List<_L>>{};
    for (final l in lines) {
      (groups[keyOf(l)] ??= []).add(l);
    }
    final gs = <String, _G>{};
    for (final k in groups.keys) {
      final g = _G();
      for (final l in groups[k]!) {
        g.add(l, _thr);
      }
      gs[k] = g;
    }
    final keys = groups.keys.toList()
      ..sort((a, b) => switch (_sort) {
            'complete' => (gs[a]!.completePct ?? 101).compareTo(gs[b]!.completePct ?? 101),
            'days' => (gs[b]!.avgFirst ?? -1).compareTo(gs[a]!.avgFirst ?? -1),
            'code' => _group == 'month' ? a.compareTo(b) : labelOf(groups[a]!.first).compareTo(labelOf(groups[b]!.first)),
            _ => gs[b]!.ordVal.compareTo(gs[a]!.ordVal),
          });
    final total = _G();
    for (final l in lines) {
      total.add(l, _thr);
    }

    final cols = [
      ArCol(switch (_group) { 'item' => e ? 'Item / PO line' : 'สินค้า / บรรทัด PO', 'month' => e ? 'PO month / PO line' : 'เดือนที่สั่ง / บรรทัด PO', _ => e ? 'Vendor / PO line' : 'ผู้ขาย / บรรทัด PO' }, 8),
      ArCol(e ? 'PO lines' : 'บรรทัด PO', 1.6, fmt: ArFmt.int),
      ArCol(e ? 'Done' : 'จบแล้ว', 1.5, fmt: ArFmt.int),
      ArCol(e ? '% in full' : '% รับครบ', 1.8, fmt: ArFmt.pct),
      ArCol(e ? '% on time in full' : '% ครบตรงเวลา', 2.0, fmt: ArFmt.pct),
      ArCol(e ? 'Avg days late' : 'ช้าเฉลี่ย (วัน)', 1.8, fmt: ArFmt.qty),
      ArCol(e ? 'Fill rate (value)' : 'รับได้ตามมูลค่า', 2.0, fmt: ArFmt.pct),
      ArCol(e ? 'Closed short' : 'ปิดก่อนครบ', 1.7, fmt: ArFmt.int),
      ArCol(e ? 'Over' : 'รับเกิน', 1.5, fmt: ArFmt.int),
      ArCol(e ? 'Open' : 'ยังไม่จบ', 1.6, fmt: ArFmt.int),
      ArCol(e ? 'Days to 1st receipt' : 'วันถึงรับครั้งแรก', 2.0, fmt: ArFmt.qty),
      ArCol(e ? 'Days to complete' : 'วันถึงรับครบ', 2.0, fmt: ArFmt.qty),
      ArCol(e ? 'Longest' : 'นานสุด', 1.5, fmt: ArFmt.int),
      ArCol(e ? 'Receipts / line' : 'ครั้งที่รับ/บรรทัด', 1.8, fmt: ArFmt.qty),
      ArCol('${e ? 'Ordered' : 'มูลค่าสั่ง'} $base', 2.8, fmt: ArFmt.money),
      ArCol(e ? 'Received' : 'มูลค่ารับ', 2.8, fmt: ArFmt.money),
    ];
    List<Object?> gCells(String label, _G g) => [
          label,
          g.n,
          g.done,
          g.completePct,
          g.otdPct,
          g.avgLate,
          g.fillPct,
          g.short == 0 ? null : g.short,
          g.over == 0 ? null : g.over,
          g.n - g.done == 0 ? null : g.n - g.done,
          g.avgFirst,
          g.avgLast,
          g.nFirst == 0 ? null : g.maxFirst,
          g.receiptsPerLine,
          g.ordVal,
          g.recVal,
        ];
    final rows = <ArRow>[];
    final shownLines = <_L?>[];
    for (final k in keys) {
      final g = gs[k]!;
      final first = groups[k]!.first;
      rows.add(ArRow(_lines ? ArRowKind.group : ArRowKind.detail, gCells(labelOf(first), g),
          color: g.completePct != null && g.completePct! >= 99.99 && g.slow == 0 ? _okColor : null));
      shownLines.add(null);
      if (_lines) {
        for (final l in groups[k]!) {
          final st = '${_statusName(l.status, e)}${l.done ? '' : ' ${e ? '' : 'รอ'}${l.age} ${e ? 'days waiting' : 'วัน'}'}';
          final other = _group == 'vendor' ? l.item(e) : l.vend(e);
          final pd = DateTime.tryParse('${l.r['po_date']}');
          final pr = l.promised;
          final prTxt = pr == null ? '' : '  ·  ${e ? 'due' : 'กำหนดส่ง'} ${_ymd(pr, e)}';
          rows.add(ArRow(
              ArRowKind.detail,
              [
                '${l.r['po_doc_no']}  ${pd == null ? '' : _ymd(pd, e)}  ·  $other  ·  $st$prTxt',
                1,
                l.done ? 1 : null,
                null,
                l.otdMeasurable ? (l.onTime ? 100.0 : 0.0) : null,
                l.lateDays > 0 ? l.lateDays : null,
                l.ordVal <= 0.005 ? null : l.recVal / l.ordVal * 100,
                null,
                null,
                null,
                l.daysFirst,
                l.complete ? l.daysLast : null,
                null,
                l.receipts == 0 ? null : l.receipts,
                l.ordVal,
                l.recVal,
              ],
              indent: 1,
              customerCode: 'PO:${l.r['po_id']}',
              customerName: '${l.r['po_doc_no']}',
              color: l.status == 'short' || (l.otdMeasurable && !l.onTime) ? ImKit.red : null));
          shownLines.add(l);
        }
      }
    }
    if (rows.isNotEmpty) {
      rows.add(ArRow(ArRowKind.total, gCells(e ? 'Grand total' : 'รวมทั้งสิ้น', total)));
      shownLines.add(null);
    }

    // ตัวเลขสรุป (ทุกบรรทัด ไม่ขึ้นกับตัวกรองแสดง)
    final all = _G();
    for (final l in _rows) {
      all.add(l, _thr);
    }
    String pct(double? v) => v == null ? '-' : '${v.toStringAsFixed(1)}%';
    String days(double? v) => v == null ? '-' : '${v.toStringAsFixed(1)} ${e ? 'days' : 'วัน'}';
    final kpis = [
      ImKpi(e ? 'PO lines' : 'บรรทัดใบสั่งซื้อ', '${all.n}', '${e ? 'done' : 'จบแล้ว'} ${all.done} · ${e ? 'open' : 'ยังไม่จบ'} ${all.n - all.done}'),
      ImKpi(e ? 'Received in full' : 'รับครบ', pct(all.completePct), '${e ? 'of done lines' : 'ของบรรทัดที่จบแล้ว'} · ${e ? 'closed short' : 'ปิดก่อนครบ'} ${all.short}', warn: (all.completePct ?? 100) < 95),
      ImKpi(e ? 'On time in full' : 'ส่งครบตรงเวลา', pct(all.otdPct),
          all.otdN == 0
              ? (e ? 'no delivery dates on POs yet' : 'PO ยังไม่ระบุกำหนดส่ง')
              : '${e ? 'of' : 'จาก'} ${all.otdN} ${e ? 'lines' : 'บรรทัด'} · ${e ? 'late avg' : 'ช้าเฉลี่ย'} ${days(all.avgLate)}${all.noPromise > 0 ? ' · ${e ? 'no date' : 'ไม่มีกำหนดส่ง'} ${all.noPromise}' : ''}',
          warn: (all.otdPct ?? 100) < 95),
      ImKpi(e ? 'Fill rate (value)' : 'รับได้ตามมูลค่า', pct(all.fillPct), '${arMoney.format(all.doneRec)} / ${arMoney.format(all.doneOrd)}', warn: (all.fillPct ?? 100) < 95),
      ImKpi(e ? 'PO to first receipt' : 'จาก PO ถึงรับครั้งแรก', days(all.avgFirst), '${e ? 'to complete' : 'ถึงรับครบ'} ${days(all.avgLast)} · ${e ? 'slowest' : 'นานสุด'} ${all.nFirst == 0 ? '-' : all.maxFirst}'),
      ImKpi(e ? 'Slow / waiting long' : 'รับช้า / รอนาน', '${all.slow} / ${all.waitLong}', '${e ? 'over' : 'เกิน'} $_thr ${e ? 'days' : 'วัน'}', warn: all.slow + all.waitLong > 0, onTap: all.slow + all.waitLong == 0 ? null : () => _set(() => _show = 'problem')),
    ];

    return ArReportResult(
      key: const ValueKey('povendordelivery'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'การส่งมอบของผู้ขาย',
      fileEn: 'VendorDelivery',
      condition: '$_runCond  |  ${e ? 'slow if over' : 'เกณฑ์ช้า'} $_thr ${e ? 'days' : 'วัน'}${_show == 'all' ? '' : '  |  ${_show == 'open' ? (e ? 'open lines' : 'บรรทัดที่ยังไม่จบ') : (e ? 'problem lines' : 'บรรทัดที่มีปัญหา')}'}',
      summary: [
        '${lines.length} ${e ? 'PO lines' : 'บรรทัด PO'}',
        '${e ? 'in full' : 'รับครบ'} ${pct(total.completePct)}',
        '${e ? 'on time' : 'ครบตรงเวลา'} ${pct(total.otdPct)}',
        '${e ? 'avg' : 'เฉลี่ย'} ${days(total.avgFirst)}',
        if (_truncated) e ? 'first $_limit lines only' : 'แสดงเพียง $_limit บรรทัดแรก',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No approved PO lines in this period' : 'ไม่มีบรรทัดใบสั่งซื้อที่อนุมัติในช่วงนี้',
      cellBg: (ri, ci) {
        if (ri >= rows.length) return null;
        final c = rows[ri].cells;
        final l = ri < shownLines.length ? shownLines[ri] : null;
        if (ci == 3 && l == null && c[3] is double && (c[3] as double) < 95) return _warnBg;
        if (ci == 4 && c[4] is double && (c[4] as double) < 95) return _warnBg;
        if (ci == 10 && c[10] is num && (c[10] as num) > _thr) return _warnBg;
        if (ci == 0 && l != null && !l.done && l.age > _thr) return _warnBg;
        return null;
      },
      onCustomer: (code, name) {
        if (!code.startsWith('PO:')) return;
        showPoDocView(context, kind: 'PO', id: int.parse(code.substring(3)), docNo: name, isEnglish: e);
      },
    );
  }
}
