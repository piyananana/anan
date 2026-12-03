// lib/po/screens/po_bulk_close_screen.dart — ปิดใบสั่งซื้อหลายใบ แบบรายงาน (user 2026-12-04, project_po_redesign ข้อ 9-11)
//   ซ้าย: วันที่ใบสั่งซื้อ/ครบกำหนด · ผู้ขาย (ตัวกรองมาตรฐาน AP) · คลัง · สถานะ (อนุมัติ/รับบางส่วน/รับครบ) · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (รับครบ ค้างรับ มีใบรับร่าง เลือกแล้ว มูลค่าที่จะไม่รับ) + ตารางเลือกใบ
//        - ใบที่มีใบรับสินค้าร่างอ้างอิงเลือกไม่ได้ (แสดงเลขที่ใบรับร่าง) — โพสต์หรือลบใบรับก่อน (ข้อ 10)
//        - เลือกใบที่ยังค้างรับ ต้องใส่เหตุผล (ใช้กับทุกใบที่ค้างรับ บันทึกในประวัติเอกสาร) ใบรับครบไม่ต้อง (ข้อ 9)
//        - ปิดในคำสั่งเดียว (POST /po_transaction/bulk_close) แล้วแสดงผลรายใบ (ข้อ 11) + ประวัติการปิดล่าสุด
//   ใบที่ปิดแล้วเปิดใหม่ได้ที่หน้าใบสั่งซื้อ (ถอยการปิด)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/po_report_kit.dart';

class PoBulkCloseScreen extends StatefulWidget {
  const PoBulkCloseScreen({super.key});

  @override
  State<PoBulkCloseScreen> createState() => _PoBulkCloseScreenState();
}

class _Po {
  final Map<String, dynamic> j;
  bool sel = false;
  _Po(this.j);
  int get id => (j['po_id'] as num).toInt();
  String get docNo => '${j['po_doc_no'] ?? ''}';
  double get ordered => arNum(j['qty_ordered']);
  double get received => arNum(j['qty_received']);
  bool get outstanding => ordered - received > 0.0000001;
  String get draftGr => '${j['draft_gr_docs'] ?? ''}';
  bool get blocked => draftGr.isNotEmpty;
  double get valueLc => arNum(j['outstanding_value_lc']);
  String get cur => '${j['currency_code'] ?? ''}';
  int get pct => ordered > 0 ? (received / ordered * 100).floor() : 0;
}

const _closable = ['Approved', 'PartiallyReceived', 'FullyReceived'];

class _PoBulkCloseScreenState extends State<PoBulkCloseScreen> {
  final _ap = ApFilter();
  final Set<int> _wh = {};
  final Set<String> _st = {};
  final _reason = TextEditingController();
  bool _loading = true, _generating = false, _generated = false, _closing = false, _confirming = false;
  String? _error;
  bool _isEnglish = false;

  DateTime? _poTo = DateTime.now(), _dueTo;
  DateTime? _poFrom, _dueFrom;
  String _show = 'all'; // all / full / open / draft

  List<_Po> _rows = [];
  List<Map<String, dynamic>> _results = [];
  List<Map<String, dynamic>> _log = [];
  String _runCond = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ap.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      await Future.wait([ApFilter.loadLookups(), ImFilter.loadLookups()]);
      await _loadLog();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadLog() async {
    try {
      final j = await poGet('po_transaction/close_log', {'limit': '30'});
      _log = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    } catch (_) {}
  }

  Future<void> _generate({bool keepResults = false}) async {
    setState(() => _generating = true);
    try {
      final j = await poGet('po_transaction/closable_list', {
        if (_poFrom != null) 'po_date_from': arYmd.format(_poFrom!),
        if (_poTo != null) 'po_date_to': arYmd.format(_poTo!),
        if (_dueFrom != null) 'due_date_from': arYmd.format(_dueFrom!),
        if (_dueTo != null) 'due_date_to': arYmd.format(_dueTo!),
        if (_st.isNotEmpty) 'statuses': _st.join(','),
        ..._ap.params(type: false),
        if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
      });
      if (!mounted) return;
      final e = _isEnglish;
      String range(String label, DateTime? a, DateTime? b) => a == null && b == null ? '' : '$label ${a == null ? '...' : arDmy.format(a)} - ${b == null ? '...' : arDmy.format(b)}';
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) _Po(Map<String, dynamic>.from(x as Map))];
        _generated = true;
        _confirming = false;
        if (!keepResults) _results = [];
        _runCond = [
          range(e ? 'PO date' : 'วันที่ใบสั่งซื้อ', _poFrom, _poTo),
          range(e ? 'Due' : 'ครบกำหนด', _dueFrom, _dueTo),
          if (_st.isNotEmpty) '${e ? 'Status' : 'สถานะ'}: ${_st.map((s) => poStatusName(s, e)).join(', ')}',
          _ap.label(e),
          PoWarehouseCard.label2(_wh, e),
        ].where((s) => s.isNotEmpty).join('  |  ');
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  List<_Po> get _selected => _rows.where((r) => r.sel && !r.blocked).toList();
  bool get _needReason => _selected.any((r) => r.outstanding);
  bool get _reasonOk => !_needReason || _reason.text.trim().isNotEmpty;

  Future<void> _close() async {
    final ids = [for (final r in _selected) r.id];
    if (ids.isEmpty || !_reasonOk) return;
    setState(() => _closing = true);
    try {
      final j = await poPost('po_transaction/bulk_close', {'ids': ids, 'reason': _reason.text.trim()});
      final res = [for (final x in ((j as Map)['results'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      await _loadLog();
      if (!mounted) return;
      setState(() {
        _results = res;
        _confirming = false;
        if (res.every((r) => r['ok'] == true)) _reason.clear();
      });
      await _generate(keepResults: true);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _closing = false);
    }
  }

  Map<String, dynamic> _presetNow() => {'ap': _ap.toPreset(), 'wh': _wh.toList(), 'st': _st.toList()};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['ap'] is Map) _ap.applyPreset(Map<String, dynamic>.from(p['ap'] as Map));
      _wh
        ..clear()
        ..addAll(((p['wh'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _st
        ..clear()
        ..addAll(((p['st'] as List?) ?? const []).map((x) => '$x'));
    });
    _generate();
  }

  Widget _datePair(DateTime? a, DateTime? b, void Function(DateTime?) onA, void Function(DateTime?) onB, bool e) => Row(children: [
        Expanded(child: ArDateField(e ? 'From' : 'ตั้งแต่', a, onA, clearable: true)),
        const SizedBox(width: 6),
        Expanded(child: ArDateField(e ? 'To' : 'ถึง', b, onB, clearable: true)),
      ]);

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Dates' : 'วันที่', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'PO date' : 'วันที่ใบสั่งซื้อ'),
          _datePair(_poFrom, _poTo, (d) => setState(() => _poFrom = d), (d) => setState(() => _poTo = d), e),
          ReportLabel(e ? 'Due date' : 'วันครบกำหนด'),
          _datePair(_dueFrom, _dueTo, (d) => setState(() => _dueFrom = d), (d) => setState(() => _dueTo = d), e),
          ReportLabel(e ? 'Status' : 'สถานะ'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            ReportChip(e ? 'All' : 'ทั้งหมด', _st.isEmpty, () => setState(_st.clear)),
            for (final s in _closable)
              ReportChip(poStatusName(s, e), _st.contains(s), () => setState(() {
                    _st.contains(s) ? _st.remove(s) : _st.add(s);
                    if (_st.length == _closable.length) _st.clear();
                  })),
          ]),
        ]),
        ApFilterCard(filter: _ap, no: 2, isEnglish: e, onChanged: () => setState(() {}), showType: false),
        PoWarehouseCard(no: 3, isEnglish: e, selected: _wh, onChanged: () => setState(() {})),
        ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'po_bulk_close', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final canEdit = menu?.canEdit ?? true;
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Bulk Close Purchase Orders' : 'ปิดใบสั่งซื้อหลายใบ'));
    final n = _selected.length;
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
                  actions: [
                    if (canEdit && _generated)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: ImKit.gold, foregroundColor: const Color(0xFF0B3A2A)),
                        onPressed: n == 0 || _closing ? null : () => setState(() => _confirming = true),
                        icon: const Icon(Icons.lock_outline, size: 16),
                        label: Text(e ? 'Close $n POs' : 'ปิด $n ใบ'),
                      ),
                  ],
                  body: !_generated
                      ? Column(children: [
                          Expanded(child: Center(child: Text(e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))),
                          if (_log.isNotEmpty) Padding(padding: const EdgeInsets.all(14), child: SizedBox(height: 260, child: _history(e))),
                        ])
                      : _body(e),
                ),
    );
  }

  Widget _box(Widget child, Color bg, Color border) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, border: Border.all(color: border), borderRadius: BorderRadius.circular(9)),
      child: child);

  Widget _body(bool e) {
    final base = ApFilter.baseCurrency;
    final full = _rows.where((r) => !r.outstanding && !r.blocked).length;
    final open = _rows.where((r) => r.outstanding && !r.blocked).length;
    final draft = _rows.where((r) => r.blocked).length;
    final sel = _selected;
    final selOpen = sel.where((r) => r.outstanding).toList();
    final lost = selOpen.fold(0.0, (s, r) => s + r.valueLc);
    final shown = _rows.where((r) => switch (_show) {
          'full' => !r.outstanding && !r.blocked,
          'open' => r.outstanding && !r.blocked,
          'draft' => r.blocked,
          _ => true,
        }).toList();
    ImKpi k(String label, String v, String sub, String key, {bool warn = false}) =>
        ImKpi(label, v, sub, warn: warn, onTap: () => setState(() => _show = _show == key ? 'all' : key));
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          k(e ? 'Fully received' : 'รับครบ', '$full', e ? 'click to show only' : 'กดเพื่อกรอง', 'full'),
          k(e ? 'Pending receipt' : 'ค้างรับ', '$open', e ? 'needs a reason to close' : 'ปิดต้องใส่เหตุผล', 'open'),
          k(e ? 'With draft receipt' : 'มีใบรับร่าง', '$draft', e ? 'cannot be selected' : 'เลือกไม่ได้', 'draft', warn: draft > 0),
          ImKpi(e ? 'Selected' : 'เลือกปิด', '${sel.length}', e ? '${selOpen.length} still pending' : 'ค้างรับ ${selOpen.length} ใบ'),
          ImKpi(e ? 'Value not received' : 'มูลค่าที่จะไม่รับ', '${arMoney.format(lost)} $base', e ? 'cancelled by closing' : 'ยกเลิกด้วยการปิด', warn: lost > 0),
        ]),
        if (_needReason || _confirming) ...[
          const SizedBox(height: 10),
          _box(
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (_needReason) ...[
                  Text(
                      e
                          ? 'Reason for closing (applies to the ${selOpen.length} POs still pending; kept in each document history)'
                          : 'เหตุผลการปิด (ใช้กับ ${selOpen.length} ใบที่ยังค้างรับ · บันทึกในประวัติเอกสาร)',
                      style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _reason,
                    maxLength: 500,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      isDense: true,
                      border: const OutlineInputBorder(),
                      counterText: '',
                      hintText: e ? 'e.g. vendor out of stock, cancel the remaining quantity' : 'เช่น ผู้ขายแจ้งของหมด ยกเลิกยอดคงเหลือ',
                      errorText: _confirming && !_reasonOk ? (e ? 'Reason required' : 'ต้องระบุเหตุผล') : null,
                    ),
                  ),
                ],
                if (_confirming) ...[
                  const SizedBox(height: 8),
                  Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
                    Text(
                        e
                            ? 'Close ${sel.length} POs${selOpen.isEmpty ? '' : ' (${selOpen.length} pending, ${arMoney.format(lost)} $base will not be received)'}?'
                            : 'ปิดใบสั่งซื้อ ${sel.length} ใบ${selOpen.isEmpty ? '' : ' (ค้างรับ ${selOpen.length} ใบ มูลค่า ${arMoney.format(lost)} $base จะไม่รับ)'} ใช่หรือไม่?',
                        style: const TextStyle(color: ImKit.amber, fontWeight: FontWeight.w600)),
                    TextButton(onPressed: _closing ? null : () => setState(() => _confirming = false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
                    ElevatedButton(
                      onPressed: _closing || !_reasonOk ? null : _close,
                      style: ElevatedButton.styleFrom(backgroundColor: ImKit.ok, foregroundColor: Colors.white),
                      child: Text(_closing ? (e ? 'Closing...' : 'กำลังปิด...') : (e ? 'Confirm close' : 'ยืนยันปิด')),
                    ),
                  ]),
                ],
              ]),
              ImKit.goldSoft,
              const Color(0xFFF1D58F)),
        ],
        if (_results.isNotEmpty) ...[
          const SizedBox(height: 10),
          _resultBox(e),
        ],
        const SizedBox(height: 10),
        Expanded(
          flex: 3,
          child: Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: shown.isEmpty
                ? Center(child: Text(e ? 'No purchase orders to close' : 'ไม่มีใบสั่งซื้อที่ปิดได้', style: const TextStyle(color: ImKit.ink2)))
                : _table(e, shown),
          ),
        ),
        if (_log.isNotEmpty) ...[
          const SizedBox(height: 10),
          Expanded(flex: 2, child: _history(e)),
        ],
      ]),
    );
  }

  Widget _resultBox(bool e) {
    final ok = _results.where((r) => r['ok'] == true).toList();
    final bad = _results.where((r) => r['ok'] != true).toList();
    String why(Map<String, dynamic> r) => switch ('${r['code']}') {
          'DRAFT_GR' => e ? 'draft receipt ${r['ref'] ?? ''}' : 'มีใบรับร่าง ${r['ref'] ?? ''}',
          'REASON_REQUIRED' => e ? 'pending receipt, reason required' : 'ค้างรับ ต้องใส่เหตุผล',
          'STATUS' => e ? 'status changed' : 'สถานะเปลี่ยนแล้ว',
          'NOT_FOUND' => e ? 'not found' : 'ไม่พบเอกสาร',
          _ => '${r['message'] ?? ''}',
        };
    return _box(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e ? 'Closed ${ok.length} POs${bad.isEmpty ? '' : ', ${bad.length} skipped'}' : 'ปิดแล้ว ${ok.length} ใบ${bad.isEmpty ? '' : ' · ข้าม ${bad.length} ใบ'}',
              style: TextStyle(color: bad.isEmpty ? ImKit.ok : ImKit.amber, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Wrap(spacing: 14, runSpacing: 4, children: [
            for (final r in ok) Text('${r['doc_no']}', style: const TextStyle(fontSize: 12.5)),
            for (final r in bad) Text('${r['doc_no'] ?? r['id']}: ${why(r)}', style: const TextStyle(fontSize: 12.5, color: ImKit.red)),
          ]),
        ]),
        bad.isEmpty ? ImKit.okSoft : ImKit.goldSoft,
        bad.isEmpty ? const Color(0xFFBFE0C9) : const Color(0xFFF1D58F));
  }

  Widget _table(bool e, List<_Po> rows) {
    final th = ScreenTheme.of(context);
    const w = <double>[36, 120, 92, 92, 260, 70, 110, 120, 210];
    final total = w.fold<double>(0, (s, x) => s + x) + 28;
    Widget cell(int i, Widget c) => SizedBox(width: w[i], child: c);
    Text t(String s, {bool b = false, bool right = false, Color? c}) => Text(s,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: right ? TextAlign.right : TextAlign.left,
        style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null, color: c, fontFeatures: right ? const [FontFeature.tabularFigures()] : null));
    final selectable = rows.where((r) => !r.blocked).toList();
    final all = selectable.isNotEmpty && selectable.every((r) => r.sel);
    final some = selectable.any((r) => r.sel);
    return ReportScroll2D(
      minWidth: total,
      builder: (v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: const Color(0xFFF6F8FA),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(children: [
            cell(0, Checkbox(
                value: all ? true : (some ? null : false),
                tristate: true,
                visualDensity: VisualDensity.compact,
                onChanged: (_) => setState(() {
                      for (final r in selectable) {
                        r.sel = !all;
                      }
                    }))),
            cell(1, t(e ? 'PO' : 'ใบสั่งซื้อ', b: true)),
            cell(2, t(e ? 'PO date' : 'วันที่', b: true)),
            cell(3, t(e ? 'Due' : 'ครบกำหนด', b: true)),
            cell(4, t(e ? 'Vendor' : 'ผู้ขาย', b: true)),
            cell(5, t(e ? 'Whse' : 'คลัง', b: true)),
            cell(6, t(e ? 'Received' : 'รับแล้ว', b: true)),
            cell(7, t(e ? 'Pending value' : 'มูลค่าค้าง', b: true, right: true)),
            cell(8, t(e ? 'Note' : 'หมายเหตุ', b: true)),
          ]),
        ),
        const Divider(height: 1, color: Color(0xFFDDE3EA)),
        Expanded(
          child: ListView.builder(
            controller: v,
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              final vendor = '${r.j['vendor_code'] ?? ''}  ${imName(r.j, 'vendor_name_th', 'vendor_name_en', e)}';
              final chip = r.blocked
                  ? (e ? 'Draft receipt' : 'มีใบรับร่าง', ImKit.red)
                  : r.outstanding
                      ? ('${e ? 'Pending' : 'ค้าง'} ${100 - r.pct}%', ImKit.amber)
                      : (e ? 'Fully received' : 'รับครบ', ImKit.ok);
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                decoration: BoxDecoration(
                    color: r.blocked ? const Color(0xFFFBFBFB) : null, border: const Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                child: Row(children: [
                  cell(0, Tooltip(
                    message: r.blocked ? (e ? 'Post or delete the draft receipt ${r.draftGr} first' : 'โพสต์หรือลบใบรับร่าง ${r.draftGr} ก่อน') : '',
                    child: Checkbox(value: r.sel && !r.blocked, visualDensity: VisualDensity.compact, onChanged: r.blocked ? null : (x) => setState(() => r.sel = x == true)),
                  )),
                  cell(1, PoDocLink(r.docNo, () => showPoDocView(context, kind: 'PO', id: r.id, docNo: r.docNo, isEnglish: e))),
                  cell(2, t(arDate(r.j['po_doc_date']))),
                  cell(3, t(arDate(r.j['due_date']))),
                  cell(4, t(vendor)),
                  cell(5, t('${r.j['warehouse_code'] ?? ''}')),
                  cell(6, Row(children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: chip.$2.withOpacity(0.1), borderRadius: BorderRadius.circular(999)),
                      child: Text(chip.$1, style: TextStyle(fontSize: 11.5, color: chip.$2, fontWeight: FontWeight.w600)),
                    ),
                  ])),
                  cell(7, t(r.outstanding ? '${arMoney.format(arNum(r.j['outstanding_value_fc']))}${r.cur.isNotEmpty && r.cur != ApFilter.baseCurrency ? ' ${r.cur}' : ''}' : '',
                      right: true, c: r.outstanding ? th.ink : null)),
                  cell(8, Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: t(r.blocked
                        ? '${r.draftGr} (${e ? 'draft' : 'ร่าง'})'
                        : (r.j['last_receipt_date'] != null ? '${e ? 'last receipt' : 'รับล่าสุด'} ${arDate(r.j['last_receipt_date'])}' : ''),
                        c: r.blocked ? ImKit.red : ImKit.ink3),
                  )),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _history(bool e) {
    Text t(String s, {bool b = false, Color? c}) =>
        Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null, color: c));
    Widget row(List<Widget> c, {Color? bg}) => Container(
          color: bg,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(children: [
            SizedBox(width: 130, child: c[0]),
            SizedBox(width: 120, child: c[1]),
            SizedBox(width: 150, child: c[2]),
            SizedBox(width: 130, child: c[3]),
            Expanded(child: c[4]),
          ]),
        );
    return Container(
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Text(e ? 'Recent closes (reopen from the purchase order screen)' : 'ประวัติการปิดล่าสุด (เปิดใหม่ได้ที่หน้าใบสั่งซื้อ)',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ),
        row([t(e ? 'PO' : 'ใบสั่งซื้อ', b: true), t(e ? 'From status' : 'สถานะเดิม', b: true), t(e ? 'Closed by' : 'ผู้ปิด', b: true), t(e ? 'When' : 'เวลา', b: true), t(e ? 'Reason' : 'เหตุผล', b: true)],
            bg: const Color(0xFFF6F8FA)),
        Expanded(
          child: ListView(children: [
            for (final l in _log)
              row([
                PoDocLink('${l['doc_no'] ?? ''}', l['po_id'] == null ? null : () => showPoDocView(context, kind: 'PO', id: (l['po_id'] as num).toInt(), docNo: '${l['doc_no']}', isEnglish: e)),
                t(poStatusName('${l['from_status'] ?? ''}', e)),
                t('${l['created_by_name'] ?? ''}'),
                t(_when(l['created_at'])),
                t('${l['reason'] ?? ''}${l['current_status'] != null && l['current_status'] != 'Closed' ? '  (${e ? 'now' : 'ปัจจุบัน'} ${poStatusName('${l['current_status']}', e)})' : ''}',
                    c: l['current_status'] != null && l['current_status'] != 'Closed' ? ImKit.ink3 : null),
              ]),
          ]),
        ),
      ]),
    );
  }

  String _when(dynamic v) {
    final d = DateTime.tryParse('${v ?? ''}')?.toLocal();
    if (d == null) return '';
    String p(int n) => n.toString().padLeft(2, '0');
    return '${arDmy.format(d)} ${p(d.hour)}:${p(d.minute)}';
  }
}
