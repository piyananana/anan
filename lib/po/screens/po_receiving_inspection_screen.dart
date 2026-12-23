// lib/po/screens/po_receiving_inspection_screen.dart — ผลการตรวจรับสินค้า บนชุดรายงานกลาง
// (user 2026-12-21 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 3 ขั้นที่ 3)
//   คำถาม: ของที่ผู้ขายส่งมาผ่านการตรวจรับแค่ไหน ปฏิเสธไม่รับไปเท่าไร เพราะอะไร
//   ซ้าย: ช่วงวันที่รับสินค้า · ผู้ขาย · สินค้า · คลัง · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + ตาราง จัดกลุ่มตามผู้ขาย/สินค้า/หมวดสินค้า/เดือนที่รับ/เหตุผลที่ไม่ผ่าน (แสดงรายบรรทัดรับได้)
//   นับใบรับสินค้าจากผู้ขาย '10'/'11'/'12'/'14' ที่ Post/รับแล้ว · ผลต่อเอกสาร: ผ่าน / ผ่านบางส่วน / ไม่ผ่าน / ยังไม่ได้ตรวจ
//   % ผ่าน = ใบที่ผ่าน ÷ ใบที่ตรวจแล้ว · % ไม่ผ่าน (มูลค่า) = มูลค่าไม่ผ่าน ÷ (มูลค่ารับ + มูลค่าไม่ผ่าน)
//   มูลค่า = จำนวนหน่วยหลัก × ต้นทุนต่อหน่วยของบรรทัด (บาท) · จำนวนแสดงเฉพาะเมื่อจัดกลุ่มตามสินค้า (หน่วยต่างกันรวมกันไม่ได้)
//   backend: GET /po/receiving_inspection (controllers/po/poReceivingInspectionController.js)
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../im/widgets/im_transaction_detail_widget.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/po_inspection.dart';
import '../widgets/po_report_kit.dart';
import '../../im/models/im_uom.dart';

const _warnBg = Color(0xFFFBE3E1);
const _groups = ['vendor', 'item', 'category', 'month', 'reason'];

String _ymd(DateTime d, bool e) => e ? arDmy.format(d) : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year + 543}';

String _groupName(String g, bool e) => switch (g) {
      'item' => e ? 'Item' : 'สินค้า',
      'category' => e ? 'Item category' : 'หมวดสินค้า',
      'month' => e ? 'Receipt month' : 'เดือนที่รับ',
      'reason' => e ? 'Reject reason' : 'เหตุผลที่ไม่ผ่าน',
      _ => e ? 'Vendor' : 'ผู้ขาย',
    };

/// บรรทัดรับสินค้าหนึ่งบรรทัดจาก API
class _L {
  final Map<String, dynamic> r;
  _L(this.r);
  int get doc => arNum(r['im_id']).toInt();
  String? get result => r['inspection_result'] as String?;
  double get qty => arNum(r['qty_base']);
  double get rej => arNum(r['rejected_base']);
  double get cost => arNum(r['unit_cost_lc']);
  double get recVal => qty * cost;
  double get rejVal => rej * cost;
  bool get rejected => rej > 0.000001;
  String vend(bool e) => [r['vendor_code'], imName(r, 'vendor_name_th', 'vendor_name_en', e)].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');
  String item(bool e) => [r['item_code'], e && '${r['item_name_en'] ?? ''}'.trim().isNotEmpty ? r['item_name_en'] : r['item_name']].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');
  String cat(bool e) => r['category_id'] == null
      ? (e ? '(no category)' : '(ไม่มีหมวด)')
      : [r['category_code'], imName(r, 'category_name_th', 'category_name_en', e)].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');
  String reason(bool e) => !rejected
      ? (e ? '(nothing rejected)' : '(ไม่มีของไม่ผ่าน)')
      : r['reason_id'] == null
          ? (e ? '(no reason given)' : '(ไม่ได้ระบุเหตุผล)')
          : [r['reason_code'], imName(r, 'reason_name', 'reason_name_en', e)].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');
}

/// ยอดรวมของกลุ่ม — นับเอกสารไม่ซ้ำ
class _G {
  final Map<int, String?> docs = {};
  int lines = 0, rejLines = 0;
  double qty = 0, rej = 0, recVal = 0, rejVal = 0;
  void add(_L l) {
    docs[l.doc] = l.result;
    lines++;
    qty += l.qty;
    rej += l.rej;
    recVal += l.recVal;
    rejVal += l.rejVal;
    if (l.rejected) rejLines++;
  }

  int count(String? r) => docs.values.where((x) => x == r).length;
  int get inspected => docs.values.where((x) => x != null).length;
  double? get inspectedPct => docs.isEmpty ? null : inspected / docs.length * 100;
  double? get passPct => inspected == 0 ? null : count('pass') / inspected * 100;
  double? get rejPct => recVal + rejVal <= 0.005 ? null : rejVal / (recVal + rejVal) * 100;
  double? get rejQtyPct => qty + rej <= 0.000001 ? null : rej / (qty + rej) * 100;
}

class PoReceivingInspectionScreen extends StatefulWidget {
  const PoReceivingInspectionScreen({super.key});
  @override
  State<PoReceivingInspectionScreen> createState() => _State();
}

class _State extends State<PoReceivingInspectionScreen> {
  final _ap = ApFilter();
  final _im = ImFilter()..types.clear();
  final Set<int> _wh = {};
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;

  DateTime _from = DateTime(DateTime.now().year - 1, DateTime.now().month, DateTime.now().day + 1), _to = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  String _group = 'vendor', _sort = 'rejval', _show = 'all';
  double _thr = 2;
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
      final j = await poGet('receiving_inspection', _params());
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j['rows'] as List? ?? const [])) _L(Map<String, dynamic>.from(x as Map))];
        _truncated = j['truncated'] == true;
        _limit = arNum(j['limit']).toInt();
        _generated = true;
        _runCond = [
          '${e ? 'Receipt date' : 'วันที่รับสินค้า'} ${_ymd(_from, e)} - ${_ymd(_to, e)}',
          _ap.label(e),
          _im.label(e, warehouse: false),
          PoWarehouseCard.label2(_wh, e),
        ].where((s) => s.isNotEmpty).join('  |  ');
        _version++;
      });
      if (_truncated) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e ? 'Showing the first $_limit receipt lines only — narrow the date range or filters' : 'แสดงเพียง $_limit บรรทัดแรก — กรุณาลดช่วงวันที่หรือเพิ่มเงื่อนไข'),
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
      _group = _groups.contains(p['g']) ? '${p['g']}' : 'vendor';
      _thr = const [1.0, 2.0, 5.0].contains((p['thr'] as num?)?.toDouble()) ? (p['thr'] as num).toDouble() : 2;
      _lines = p['l'] == true;
      _sort = const ['rejval', 'rejpct', 'pass', 'code'].contains(p['s']) ? '${p['s']}' : 'rejval';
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
      ReportLabel(e ? 'Receipt date (posted vendor receipts)' : 'วันที่รับสินค้า (ใบรับจากผู้ขายที่ Post แล้ว)'),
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
        PoWarehouseCard(no: 4, isEnglish: e, selected: _wh, onChanged: () => setState(() {}), label: e ? 'Receiving warehouse' : 'คลังที่รับสินค้า'),
        ReportFilterCard(no: 5, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'po_receiving_inspection', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Receiving Inspection' : 'ผลการตรวจรับสินค้า'));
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
      for (final g in _groups) ReportChip(_groupName(g, e), _group == g, () => _set(() => _group = g)),
      ReportChip(e ? 'Show receipt lines' : 'แสดงรายบรรทัดรับ', _lines, () => _set(() => _lines = !_lines)),
      const SizedBox(width: 12),
      Text(e ? 'Flag rejected over:' : 'เตือนไม่ผ่านเกิน:', style: label),
      for (final t in const [1.0, 2.0, 5.0]) ReportChip('${t.toStringAsFixed(0)}%', _thr == t, () => _set(() => _thr = t)),
      const SizedBox(width: 12),
      Text(e ? 'Receipts:' : 'ใบรับ:', style: label),
      for (final s in const ['all', 'rejected', 'none'])
        ReportChip(
            switch (s) {
              'rejected' => e ? 'With rejections' : 'มีของไม่ผ่าน',
              'none' => e ? 'Not inspected' : 'ยังไม่ได้ตรวจ',
              _ => e ? 'All' : 'ทั้งหมด',
            },
            _show == s,
            () => _set(() => _show = s)),
      const SizedBox(width: 12),
      Text(e ? 'Sort:' : 'เรียง:', style: label),
      for (final s in const ['rejval', 'rejpct', 'pass', 'code'])
        ReportChip(
            switch (s) {
              'rejpct' => e ? 'Highest reject %' : '% ไม่ผ่านมากก่อน',
              'pass' => e ? 'Lowest pass %' : '% ผ่านน้อยก่อน',
              'code' => e ? 'By code' : 'ตามรหัส',
              _ => e ? 'Highest rejected value' : 'มูลค่าไม่ผ่านมากก่อน',
            },
            _sort == s,
            () => _set(() => _sort = s)),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    final byItem = _group == 'item';
    // ตัวกรองใบรับ: มีของไม่ผ่าน = ใบที่มีอย่างน้อยหนึ่งบรรทัดไม่ผ่าน (แสดงทุกบรรทัดของใบนั้น)
    final rejDocs = {for (final l in _rows) if (l.rejected) l.doc};
    final lines = _rows.where((l) => switch (_show) { 'rejected' => rejDocs.contains(l.doc), 'none' => l.result == null, _ => true }).toList();
    String keyOf(_L l) => switch (_group) {
          'item' => '${l.r['item_id'] ?? l.r['item_code']}',
          'category' => '${l.r['category_id']}',
          'month' => '${l.r['doc_date']}'.substring(0, 7),
          'reason' => l.rejected ? 'R${l.r['reason_id']}' : '-',
          _ => '${l.r['vendor_id']}',
        };
    String labelOf(_L l) => switch (_group) {
          'item' => l.item(e),
          'category' => l.cat(e),
          'month' => '${l.r['doc_date']}'.substring(0, 7),
          'reason' => l.reason(e),
          _ => l.vend(e),
        };
    final groups = <String, List<_L>>{};
    for (final l in lines) {
      (groups[keyOf(l)] ??= []).add(l);
    }
    final gs = <String, _G>{};
    for (final k in groups.keys) {
      final g = _G();
      for (final l in groups[k]!) {
        g.add(l);
      }
      gs[k] = g;
    }
    final keys = groups.keys.toList()
      ..sort((a, b) {
        if (_group == 'reason' && (a == '-' || b == '-')) return a == '-' ? 1 : -1; // แถวไม่มีของไม่ผ่านไว้ท้าย
        return switch (_sort) {
          'rejpct' => (gs[b]!.rejPct ?? -1).compareTo(gs[a]!.rejPct ?? -1),
          'pass' => (gs[a]!.passPct ?? 101).compareTo(gs[b]!.passPct ?? 101),
          'code' => _group == 'month' ? a.compareTo(b) : labelOf(groups[a]!.first).compareTo(labelOf(groups[b]!.first)),
          _ => gs[b]!.rejVal.compareTo(gs[a]!.rejVal),
        };
      });
    final total = _G();
    for (final l in lines) {
      total.add(l);
    }

    final cols = [
      ArCol('${_groupName(_group, e)} / ${e ? 'receipt line' : 'บรรทัดรับ'}', 8),
      ArCol(e ? 'Receipts' : 'ใบรับ', 1.5, fmt: ArFmt.int),
      ArCol(e ? 'Inspected' : 'ตรวจแล้ว', 1.6, fmt: ArFmt.int),
      ArCol(e ? '% inspected' : '% ที่ตรวจ', 1.7, fmt: ArFmt.pct),
      ArCol(e ? 'Passed' : 'ผ่าน', 1.4, fmt: ArFmt.int),
      ArCol(e ? 'Partly' : 'บางส่วน', 1.5, fmt: ArFmt.int),
      ArCol(e ? 'Failed' : 'ไม่ผ่าน', 1.4, fmt: ArFmt.int),
      ArCol(e ? '% passed' : '% ผ่าน', 1.6, fmt: ArFmt.pct),
      ArCol(e ? 'Rejected lines' : 'บรรทัดไม่ผ่าน', 1.8, fmt: ArFmt.int),
      if (byItem) ArCol(e ? 'Qty received' : 'จำนวนรับ', 2.0, fmt: ArFmt.qty),
      if (byItem) ArCol(e ? 'Qty rejected' : 'จำนวนไม่ผ่าน', 2.0, fmt: ArFmt.qty),
      ArCol('${e ? 'Received' : 'มูลค่ารับ'} $base', 2.8, fmt: ArFmt.money),
      ArCol(e ? 'Rejected value' : 'มูลค่าไม่ผ่าน', 2.6, fmt: ArFmt.money),
      ArCol(e ? '% rejected' : '% ไม่ผ่าน', 1.7, fmt: ArFmt.pct),
    ];
    final pctCol = cols.length - 1;
    List<Object?> gCells(String label, _G g) => [
          label,
          g.docs.length,
          g.inspected,
          g.inspectedPct,
          g.count('pass') == 0 ? null : g.count('pass'),
          g.count('partial') == 0 ? null : g.count('partial'),
          g.count('fail') == 0 ? null : g.count('fail'),
          g.passPct,
          g.rejLines == 0 ? null : g.rejLines,
          if (byItem) g.qty,
          if (byItem) g.rej == 0 ? null : g.rej,
          g.recVal,
          g.rejVal == 0 ? null : g.rejVal,
          g.rejPct,
        ];
    final rows = <ArRow>[];
    final isLine = <bool>[];
    for (final k in keys) {
      final g = gs[k]!;
      rows.add(ArRow(_lines ? ArRowKind.group : ArRowKind.detail, gCells(labelOf(groups[k]!.first), g)));
      isLine.add(false);
      if (_lines) {
        for (final l in groups[k]!) {
          final d = DateTime.tryParse('${l.r['doc_date']}');
          final other = _group == 'vendor' ? l.item(e) : l.vend(e);
          final rej = l.rejected ? '  ·  ${e ? 'rejected' : 'ไม่ผ่าน'} ${NumberFormat('#,##0.####').format(arNum(l.r['rejected_qty']))} ${uomNameOf(l.r, e)} ${l.r['reason_id'] == null ? '' : '(${l.r['reason_code']})'}' : '';
          rows.add(ArRow(
              ArRowKind.detail,
              [
                '${l.r['doc_no']}  ${d == null ? '' : _ymd(d, e)}  ·  $other  ·  ${inspectionResultName(l.result, e)}$rej',
                null,
                null,
                null,
                null,
                null,
                null,
                null,
                l.rejected ? 1 : null,
                if (byItem) l.qty,
                if (byItem) l.rejected ? l.rej : null,
                l.recVal,
                l.rejected ? l.rejVal : null,
                l.recVal + l.rejVal <= 0.005 ? null : l.rejVal / (l.recVal + l.rejVal) * 100,
              ],
              indent: 1,
              customerCode: 'IM:${l.r['im_id']}',
              customerName: '${l.r['doc_no']}',
              color: l.result == 'fail' || l.rejected ? ImKit.red : (l.result == null ? ImKit.ink2 : null)));
          isLine.add(true);
        }
      }
    }
    if (rows.isNotEmpty) {
      rows.add(ArRow(ArRowKind.total, gCells(e ? 'Grand total' : 'รวมทั้งสิ้น', total)));
      isLine.add(false);
    }

    // ตัวเลขสรุป (ทุกบรรทัด ไม่ขึ้นกับตัวกรองแสดง)
    final all = _G();
    for (final l in _rows) {
      all.add(l);
    }
    String pct(double? v) => v == null ? '-' : '${v.toStringAsFixed(1)}%';
    final notInsp = all.docs.length - all.inspected;
    final kpis = [
      ImKpi(e ? 'Vendor receipts' : 'ใบรับสินค้าจากผู้ขาย', '${all.docs.length}', '${e ? 'inspected' : 'ตรวจแล้ว'} ${all.inspected} (${pct(all.inspectedPct)})'),
      ImKpi(e ? 'Passed inspection' : 'ผ่านการตรวจรับ', pct(all.passPct),
          '${e ? 'partly' : 'บางส่วน'} ${all.count('partial')} · ${e ? 'failed' : 'ไม่ผ่าน'} ${all.count('fail')}', warn: (all.passPct ?? 100) < 95),
      ImKpi(e ? 'Rejected value' : 'มูลค่าที่ไม่ผ่าน', '${arMoney.format(all.rejVal)} $base', '${pct(all.rejPct)} ${e ? 'of value delivered' : 'ของมูลค่าที่ส่งมา'}',
          warn: (all.rejPct ?? 0) > _thr, onTap: all.rejLines == 0 ? null : () => _set(() => _show = 'rejected')),
      ImKpi(e ? 'Rejected lines' : 'บรรทัดที่ไม่ผ่าน', '${all.rejLines}', '${e ? 'of' : 'จาก'} ${all.lines} ${e ? 'lines' : 'บรรทัด'}'),
      ImKpi(e ? 'Not inspected' : 'ยังไม่ได้ตรวจ', '$notInsp', e ? 'receipts without a result' : 'ใบรับที่ยังไม่บันทึกผล', warn: notInsp > 0, onTap: notInsp == 0 ? null : () => _set(() => _show = 'none')),
    ];

    return ArReportResult(
      key: const ValueKey('poreceivinginspection'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ผลการตรวจรับสินค้า',
      fileEn: 'ReceivingInspection',
      condition: '$_runCond  |  ${e ? 'flag over' : 'เกณฑ์ไม่ผ่าน'} ${_thr.toStringAsFixed(0)}%'
          '${_show == 'all' ? '' : '  |  ${_show == 'none' ? (e ? 'not inspected' : 'ยังไม่ได้ตรวจ') : (e ? 'with rejections' : 'มีของไม่ผ่าน')}'}',
      summary: [
        '${total.docs.length} ${e ? 'receipts' : 'ใบรับ'}',
        '${e ? 'passed' : 'ผ่าน'} ${pct(total.passPct)}',
        '${e ? 'rejected' : 'ไม่ผ่าน'} ${arMoney.format(total.rejVal)} $base (${pct(total.rejPct)})',
        if (_truncated) e ? 'first $_limit lines only' : 'แสดงเพียง $_limit บรรทัดแรก',
      ].join(' · '),
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No vendor receipts in this period' : 'ไม่มีใบรับสินค้าจากผู้ขายในช่วงนี้',
      cellBg: (ri, ci) {
        if (ri >= rows.length || (ri < isLine.length && isLine[ri])) return null;
        final c = rows[ri].cells;
        if (ci == pctCol && c[pctCol] is double && (c[pctCol] as double) > _thr) return _warnBg;
        if (ci == 7 && c[7] is double && (c[7] as double) < 95) return _warnBg;
        return null;
      },
      onCustomer: (code, name) {
        if (!code.startsWith('IM:')) return;
        final th = ScreenTheme.of(context);
        Navigator.of(context).push(MaterialPageRoute(
          builder: (ctx) => Scaffold(
            appBar: AppBar(title: Text('${e ? 'Goods receipt' : 'ใบรับสินค้า'}  $name'), backgroundColor: th.bar, foregroundColor: Colors.white),
            body: ImTransactionDetailWidget(transactionId: int.parse(code.substring(3)), viewOnly: true, onSaveSuccess: () {}, onCancel: () => Navigator.pop(ctx), canDelete: false),
          ),
        ));
      },
    );
  }
}
