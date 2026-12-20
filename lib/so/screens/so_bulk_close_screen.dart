// lib/so/screens/so_bulk_close_screen.dart — ปิดใบสั่งขาย / ใบเสนอราคาหมดอายุหลายใบ แบบรายงาน
// (user 2026-12-04, project_so_redesign ข้อ 7-9 — มิเรอร์ po_bulk_close_screen)
//   ซ้าย: เอกสารที่จะปิด (ใบสั่งขาย / ใบเสนอราคาหมดอายุ) · วันที่ · ลูกค้า (ตัวกรองมาตรฐาน AR รวมพนักงานขาย) · คลัง · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + ตารางเลือกใบ
//        ใบสั่งขาย: มีใบส่งสินค้าร่างอ้างอิง = เลือกไม่ได้ · ค้างส่งต้องใส่เหตุผล · มัดจำคงเหลือ = เตือนแต่ปิดได้ (คืน/ตัดภายหลัง)
//        ใบเสนอราคาหมดอายุ: เลยวันใช้ได้ถึงและยังสั่งไม่ครบ ปิดพร้อมเหตุผล
//   ปิดในคำสั่งเดียว (POST /so_transaction/bulk_close) แสดงผลรายใบ + ประวัติการปิดล่าสุด · เปิดใหม่ได้ที่หน้าเอกสาร
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ar/widgets/ar_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/so_report_kit.dart';
import '../widgets/so_return_reason.dart';

class SoBulkCloseScreen extends StatefulWidget {
  const SoBulkCloseScreen({super.key});

  @override
  State<SoBulkCloseScreen> createState() => _SoBulkCloseScreenState();
}

class _Doc {
  final Map<String, dynamic> j;
  final bool quote;
  bool sel = false;
  _Doc(this.j, this.quote);
  int get id => ((quote ? j['quote_id'] : j['so_id']) as num).toInt();
  String get docNo => '${(quote ? j['quote_doc_no'] : j['so_doc_no']) ?? ''}';
  double get ordered => arNum(j['qty_ordered']);
  double get delivered => arNum(j['qty_delivered']);
  bool get outstanding => quote ? arNum(j['open_value_lc']) > 0.005 : ordered - delivered > 0.0000001;
  String get draft => quote ? '' : '${j['draft_dln_docs'] ?? ''}';
  bool get blocked => draft.isNotEmpty;
  double get deposit => quote ? 0 : arNum(j['deposit_balance_lc']);
  double get valueLc => quote ? arNum(j['open_value_lc']) : arNum(j['outstanding_value_lc']);
  int get pct => ordered > 0 ? (delivered / ordered * 100).floor() : 0;
}

const _closable = ['Approved', 'PartiallyDelivered', 'FullyDelivered'];

class _SoBulkCloseScreenState extends State<SoBulkCloseScreen> {
  final _ar = ArFilter();
  final Set<int> _wh = {};
  final Set<String> _st = {};
  final _reason = TextEditingController();
  int? _lostId; // ใบเสนอราคาที่ยังสั่งไม่ครบ: เหตุผลที่ไม่ได้งาน (บังคับ) — ข้อความ _reason เป็นหมายเหตุ
  bool _loading = true, _generating = false, _generated = false, _closing = false, _confirming = false;
  String? _error;
  bool _isEnglish = false;

  String _mode = 'SO'; // SO / QUOTE
  DateTime _asOf = DateTime.now();
  DateTime? _from, _to = DateTime.now(), _dueFrom, _dueTo;
  String _show = 'all'; // all / full / open / draft / deposit

  List<_Doc> _rows = [];
  String _rowsMode = 'SO';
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
    _ar.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      await Future.wait([ArFilter.loadLookups(), ImFilter.loadLookups()]);
      await _loadLog();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadLog() async {
    try {
      final j = await soGet('so_transaction/close_log', {'limit': '30'});
      _log = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    } catch (_) {}
  }

  Future<void> _generate({bool keepResults = false}) async {
    setState(() => _generating = true);
    final quote = _mode == 'QUOTE';
    try {
      final j = quote
          ? await soGet('quote_transaction/expired_list', {
              'as_of': arYmd.format(_asOf),
              if (_from != null) 'quote_date_from': arYmd.format(_from!),
              if (_to != null) 'quote_date_to': arYmd.format(_to!),
              ..._ar.params(currency: false),
              if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
            })
          : await soGet('so_transaction/closable_list', {
              if (_from != null) 'so_date_from': arYmd.format(_from!),
              if (_to != null) 'so_date_to': arYmd.format(_to!),
              if (_dueFrom != null) 'due_date_from': arYmd.format(_dueFrom!),
              if (_dueTo != null) 'due_date_to': arYmd.format(_dueTo!),
              if (_st.isNotEmpty) 'statuses': _st.join(','),
              ..._ar.params(),
              if (_wh.isNotEmpty) 'warehouse_ids': _wh.join(','),
            });
      if (!mounted) return;
      final e = _isEnglish;
      String range(String label, DateTime? a, DateTime? b) => a == null && b == null ? '' : '$label ${a == null ? '...' : arDmy.format(a)} - ${b == null ? '...' : arDmy.format(b)}';
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) _Doc(Map<String, dynamic>.from(x as Map), quote)];
        _rowsMode = _mode;
        _generated = true;
        _confirming = false;
        _show = 'all';
        if (!keepResults) _results = [];
        _runCond = [
          quote ? '${e ? 'Quotes expired before' : 'ใบเสนอราคาหมดอายุก่อน'} ${arDmy.format(_asOf)}' : (e ? 'Sales orders' : 'ใบสั่งขาย'),
          range(quote ? (e ? 'Quote date' : 'วันที่ใบเสนอราคา') : (e ? 'SO date' : 'วันที่ใบสั่งขาย'), _from, _to),
          if (!quote) range(e ? 'Due' : 'ครบกำหนด', _dueFrom, _dueTo),
          if (!quote && _st.isNotEmpty) '${e ? 'Status' : 'สถานะ'}: ${_st.map((s) => soStatusName(s, e)).join(', ')}',
          _ar.label(e, currency: !quote),
          PoWarehouseCard.label2(_wh, e),
        ].where((s) => s.isNotEmpty).join('  |  ');
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  bool get _quoteRows => _rowsMode == 'QUOTE';
  List<_Doc> get _selected => _rows.where((r) => r.sel && !r.blocked).toList();
  bool get _needReason => _selected.any((r) => r.outstanding);
  bool get _reasonOk => !_needReason || (_quoteRows ? _lostId != null : _reason.text.trim().isNotEmpty);

  Future<void> _close() async {
    final ids = [for (final r in _selected) r.id];
    if (ids.isEmpty || !_reasonOk) return;
    setState(() => _closing = true);
    try {
      final j = await soPost('so_transaction/bulk_close', {'kind': _rowsMode, 'ids': ids, 'reason': _reason.text.trim(), if (_quoteRows && _lostId != null) 'lost_reason_id': _lostId});
      final res = [for (final x in ((j as Map)['results'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      await _loadLog();
      if (!mounted) return;
      setState(() {
        _results = res;
        _confirming = false;
        if (res.every((r) => r['ok'] == true)) {
          _reason.clear();
          _lostId = null;
        }
      });
      await _generate(keepResults: true);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _closing = false);
    }
  }

  Map<String, dynamic> _presetNow() => {'ar': _ar.toPreset(), 'wh': _wh.toList(), 'st': _st.toList(), 'mode': _mode};
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      if (p['ar'] is Map) _ar.applyPreset(Map<String, dynamic>.from(p['ar'] as Map));
      _wh
        ..clear()
        ..addAll(((p['wh'] as List?) ?? const []).map((x) => (x as num).toInt()));
      _st
        ..clear()
        ..addAll(((p['st'] as List?) ?? const []).map((x) => '$x'));
      _mode = p['mode'] == 'QUOTE' ? 'QUOTE' : 'SO';
    });
    _generate();
  }

  Widget _datePair(DateTime? a, DateTime? b, void Function(DateTime?) onA, void Function(DateTime?) onB, bool e) => Row(children: [
        Expanded(child: ArDateField(e ? 'From' : 'ตั้งแต่', a, onA, clearable: true)),
        const SizedBox(width: 6),
        Expanded(child: ArDateField(e ? 'To' : 'ถึง', b, onB, clearable: true)),
      ]);

  List<Widget> _filters(bool e) {
    final quote = _mode == 'QUOTE';
    return [
      ReportFilterCard(no: 1, title: e ? 'Documents to close' : 'เอกสารที่จะปิด', color: ImKit.gDoc, children: [
        ReportSeg<String>(
            options: [('SO', e ? 'Sales orders' : 'ใบสั่งขาย'), ('QUOTE', e ? 'Expired quotes' : 'ใบเสนอราคาหมดอายุ')],
            value: _mode,
            onChanged: (v) => setState(() => _mode = v)),
        if (quote) ...[
          ReportLabel(e ? 'Expired before (valid-until date passed)' : 'หมดอายุก่อนวันที่ (เลยวันใช้ได้ถึง)'),
          ArDateField('', _asOf, (d) => setState(() => _asOf = d ?? _asOf)),
        ],
        ReportLabel(quote ? (e ? 'Quote date' : 'วันที่ใบเสนอราคา') : (e ? 'SO date' : 'วันที่ใบสั่งขาย')),
        _datePair(_from, _to, (d) => setState(() => _from = d), (d) => setState(() => _to = d), e),
        if (!quote) ...[
          ReportLabel(e ? 'Due date' : 'วันครบกำหนดส่ง'),
          _datePair(_dueFrom, _dueTo, (d) => setState(() => _dueFrom = d), (d) => setState(() => _dueTo = d), e),
          ReportLabel(e ? 'Status' : 'สถานะ'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            ReportChip(e ? 'All' : 'ทั้งหมด', _st.isEmpty, () => setState(_st.clear)),
            for (final s in _closable)
              ReportChip(soStatusName(s, e), _st.contains(s), () => setState(() {
                    _st.contains(s) ? _st.remove(s) : _st.add(s);
                    if (_st.length == _closable.length) _st.clear();
                  })),
          ]),
        ],
      ]),
      ArFilterCard(filter: _ar, no: 2, isEnglish: e, onChanged: () => setState(() {}), showCurrency: !quote, salespersonLabel: e ? 'Salesperson of the document' : 'พนักงานขายของเอกสาร'),
      PoWarehouseCard(no: 3, isEnglish: e, selected: _wh, onChanged: () => setState(() {})),
      ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
        ReportPresetBar(reportKey: 'so_bulk_close', current: _presetNow, onApply: _applyPreset),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final canEdit = menu?.canEdit ?? true;
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Bulk Close Sales Orders' : 'ปิดใบสั่งขายหลายใบ'));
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
                        label: Text(_quoteRows ? (e ? 'Close $n quotes' : 'ปิดใบเสนอราคา $n ใบ') : (e ? 'Close $n SOs' : 'ปิด $n ใบ')),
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
    final base = ArFilter.baseCurrency;
    final q = _quoteRows;
    final full = _rows.where((r) => !r.outstanding && !r.blocked).length;
    final open = _rows.where((r) => r.outstanding && !r.blocked).length;
    final draft = _rows.where((r) => r.blocked).length;
    final depN = _rows.where((r) => r.deposit > 0.005).length;
    final sel = _selected;
    final selOpen = sel.where((r) => r.outstanding).toList();
    final lost = selOpen.fold(0.0, (s, r) => s + r.valueLc);
    final selDep = sel.fold(0.0, (s, r) => s + r.deposit);
    final shown = _rows.where((r) => switch (_show) {
          'full' => !r.outstanding && !r.blocked,
          'open' => r.outstanding && !r.blocked,
          'draft' => r.blocked,
          'deposit' => r.deposit > 0.005,
          _ => true,
        }).toList();
    ImKpi k(String label, String v, String sub, String key, {bool warn = false}) =>
        ImKpi(label, v, sub, warn: warn, onTap: () => setState(() => _show = _show == key ? 'all' : key));
    final kpis = q
        ? [
            ImKpi(e ? 'Expired quotes' : 'ใบเสนอราคาหมดอายุ', '${_rows.length}', e ? 'not fully ordered' : 'ยังสั่งไม่ครบ'),
            ImKpi(e ? 'Open value' : 'มูลค่าที่ยังไม่สั่ง', '${arMoney.format(_rows.fold(0.0, (s, r) => s + r.valueLc))} $base', ''),
            ImKpi(e ? 'Selected' : 'เลือกปิด', '${sel.length}', e ? 'reason required' : 'ต้องใส่เหตุผล'),
            ImKpi(e ? 'Value ended' : 'มูลค่าที่ยุติ', '${arMoney.format(lost)} $base', '', warn: lost > 0),
          ]
        : [
            k(e ? 'Fully delivered' : 'ส่งครบ', '$full', e ? 'click to show only' : 'กดเพื่อกรอง', 'full'),
            k(e ? 'Pending delivery' : 'ค้างส่ง', '$open', e ? 'needs a reason to close' : 'ปิดต้องใส่เหตุผล', 'open'),
            k(e ? 'With draft delivery' : 'มีใบส่งร่าง', '$draft', e ? 'cannot be selected' : 'เลือกไม่ได้', 'draft', warn: draft > 0),
            k(e ? 'Deposit not deducted' : 'มีมัดจำคงเหลือ', '$depN', e ? 'warned, can close' : 'เตือน ปิดได้', 'deposit', warn: depN > 0),
            ImKpi(e ? 'Value not delivered' : 'มูลค่าที่จะไม่ส่ง', '${arMoney.format(lost)} $base', e ? '${sel.length} selected' : 'เลือก ${sel.length} ใบ', warn: lost > 0),
          ];
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow(kpis),
        if (_needReason || _confirming) ...[
          const SizedBox(height: 10),
          _box(
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (_needReason) ...[
                  Text(
                      q
                          ? (e
                              ? 'Lost reason for quotes not fully ordered (applies to all selected; a note is optional and kept in each document history)'
                              : 'เหตุผลที่ไม่ได้งานของใบที่ยังสั่งไม่ครบ (ใช้กับทุกใบที่เลือก · หมายเหตุไม่บังคับ บันทึกในประวัติเอกสาร)')
                          : (e
                              ? 'Reason for closing (applies to the ${selOpen.length} SOs still pending; kept in each document history)'
                              : 'เหตุผลการปิด (ใช้กับ ${selOpen.length} ใบที่ยังค้างส่ง · บันทึกในประวัติเอกสาร)'),
                      style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
                  const SizedBox(height: 6),
                  if (q) ...[
                    ReturnReasonField(
                      kind: SoReasonKind.lost,
                      value: _lostId,
                      editable: true,
                      isEnglish: e,
                      decoration: InputDecoration(
                        isDense: true,
                        border: const OutlineInputBorder(),
                        labelText: e ? 'Lost reason *' : 'เหตุผลที่ไม่ได้งาน *',
                        errorText: _confirming && !_reasonOk ? (e ? 'Choose a lost reason' : 'ต้องเลือกเหตุผลที่ไม่ได้งาน') : null,
                      ),
                      onChanged: (v) => setState(() => _lostId = v),
                    ),
                    const SizedBox(height: 8),
                  ],
                  TextField(
                    controller: _reason,
                    maxLength: 500,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      isDense: true,
                      border: const OutlineInputBorder(),
                      counterText: '',
                      hintText: q
                          ? (e ? 'Note (optional), e.g. competitor 5% cheaper' : 'หมายเหตุ (ไม่บังคับ) เช่น คู่แข่งถูกกว่า 5%')
                          : (e ? 'e.g. customer cancelled the remaining quantity' : 'เช่น ลูกค้ายกเลิกยอดคงเหลือ'),
                      errorText: !q && _confirming && !_reasonOk ? (e ? 'Reason required' : 'ต้องระบุเหตุผล') : null,
                    ),
                  ),
                ],
                if (_confirming) ...[
                  const SizedBox(height: 8),
                  if (selDep > 0.005)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                          e
                              ? 'Deposits of ${arMoney.format(selDep)} $base are not yet deducted on the selected SOs - refund or apply them afterwards.'
                              : 'ใบที่เลือกมีมัดจำคงเหลือยังไม่ได้หัก ${arMoney.format(selDep)} $base — ต้องคืนหรือตัดใบมัดจำเองภายหลัง',
                          style: const TextStyle(color: ImKit.red, fontSize: 12.5)),
                    ),
                  Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
                    Text(
                        q
                            ? (e ? 'Close ${sel.length} quotes (${arMoney.format(lost)} $base not ordered)?' : 'ปิดใบเสนอราคา ${sel.length} ใบ (มูลค่าที่ยังไม่สั่ง ${arMoney.format(lost)} $base) ใช่หรือไม่?')
                            : (e
                                ? 'Close ${sel.length} SOs${selOpen.isEmpty ? '' : ' (${selOpen.length} pending, ${arMoney.format(lost)} $base will not be delivered)'}?'
                                : 'ปิดใบสั่งขาย ${sel.length} ใบ${selOpen.isEmpty ? '' : ' (ค้างส่ง ${selOpen.length} ใบ มูลค่า ${arMoney.format(lost)} $base จะไม่ส่ง)'} ใช่หรือไม่?'),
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
                ? Center(child: Text(q ? (e ? 'No expired quotes' : 'ไม่มีใบเสนอราคาหมดอายุ') : (e ? 'No sales orders to close' : 'ไม่มีใบสั่งขายที่ปิดได้'), style: const TextStyle(color: ImKit.ink2)))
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
    final base = ArFilter.baseCurrency;
    final ok = _results.where((r) => r['ok'] == true).toList();
    final bad = _results.where((r) => r['ok'] != true).toList();
    final dep = ok.where((r) => arNum(r['deposit_balance_lc']) > 0.005).toList();
    String why(Map<String, dynamic> r) => switch ('${r['code']}') {
          'DRAFT_DLN' => e ? 'draft delivery ${r['ref'] ?? ''}' : 'มีใบส่งร่าง ${r['ref'] ?? ''}',
          'REASON_REQUIRED' => e ? 'pending, reason required' : 'ยังค้าง ต้องใส่เหตุผล',
          'STATUS' => e ? 'status changed' : 'สถานะเปลี่ยนแล้ว',
          'NOT_FOUND' => e ? 'not found' : 'ไม่พบเอกสาร',
          _ => '${r['message'] ?? ''}',
        };
    return _box(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e ? 'Closed ${ok.length}${bad.isEmpty ? '' : ', ${bad.length} skipped'}' : 'ปิดแล้ว ${ok.length} ใบ${bad.isEmpty ? '' : ' · ข้าม ${bad.length} ใบ'}',
              style: TextStyle(color: bad.isEmpty ? ImKit.ok : ImKit.amber, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Wrap(spacing: 14, runSpacing: 4, children: [
            for (final r in ok) Text('${r['doc_no']}', style: const TextStyle(fontSize: 12.5)),
            for (final r in bad) Text('${r['doc_no'] ?? r['id']}: ${why(r)}', style: const TextStyle(fontSize: 12.5, color: ImKit.red)),
          ]),
          if (dep.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
                e
                    ? 'Deposits still to refund or apply: ${dep.map((r) => '${r['doc_no']} ${r['deposit_docs'] ?? ''} ${arMoney.format(arNum(r['deposit_balance_lc']))} $base').join(' · ')}'
                    : 'มัดจำที่ต้องคืน/ตัดต่อ: ${dep.map((r) => '${r['doc_no']} ${r['deposit_docs'] ?? ''} ${arMoney.format(arNum(r['deposit_balance_lc']))} $base').join(' · ')}',
                style: const TextStyle(fontSize: 12.5, color: ImKit.red)),
          ],
        ]),
        bad.isEmpty && dep.isEmpty ? ImKit.okSoft : ImKit.goldSoft,
        bad.isEmpty && dep.isEmpty ? const Color(0xFFBFE0C9) : const Color(0xFFF1D58F));
  }

  Widget _table(bool e, List<_Doc> rows) {
    final th = ScreenTheme.of(context);
    final q = _quoteRows;
    const w = <double>[36, 120, 92, 92, 260, 80, 110, 120, 240];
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
            cell(1, t(q ? (e ? 'Quote' : 'ใบเสนอราคา') : (e ? 'SO' : 'ใบสั่งขาย'), b: true)),
            cell(2, t(e ? 'Date' : 'วันที่', b: true)),
            cell(3, t(q ? (e ? 'Valid until' : 'ใช้ได้ถึง') : (e ? 'Due' : 'ครบกำหนด'), b: true)),
            cell(4, t(e ? 'Customer' : 'ลูกค้า', b: true)),
            cell(5, t(q ? '' : (e ? 'Whse' : 'คลัง'), b: true)),
            cell(6, t(q ? (e ? 'Expired' : 'หมดอายุ') : (e ? 'Delivered' : 'ส่งแล้ว'), b: true)),
            cell(7, t(q ? (e ? 'Not ordered' : 'ยังไม่สั่ง') : (e ? 'Pending value' : 'มูลค่าค้าง'), b: true, right: true)),
            cell(8, Padding(padding: const EdgeInsets.only(left: 10), child: t(e ? 'Note' : 'หมายเหตุ', b: true))),
          ]),
        ),
        const Divider(height: 1, color: Color(0xFFDDE3EA)),
        Expanded(
          child: ListView.builder(
            controller: v,
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              final cust = '${r.j['customer_code'] ?? ''}  ${imName(r.j, 'customer_name_th', 'customer_name_en', e)}';
              final chip = q
                  ? ('${r.j['expired_days'] ?? ''} ${e ? 'days' : 'วัน'}', ImKit.red)
                  : r.blocked
                      ? (e ? 'Draft delivery' : 'มีใบส่งร่าง', ImKit.red)
                      : r.outstanding
                          ? ('${e ? 'Pending' : 'ค้าง'} ${100 - r.pct}%', ImKit.amber)
                          : (e ? 'Fully delivered' : 'ส่งครบ', ImKit.ok);
              final cur = '${r.j['currency_code'] ?? ''}';
              final note = q
                  ? soStatusName('${r.j['status']}', e)
                  : r.blocked
                      ? '${r.draft} (${e ? 'draft' : 'ร่าง'})'
                      : [
                          if (r.deposit > 0.005) '${e ? 'deposit left' : 'มัดจำคงเหลือ'} ${r.j['deposit_docs'] ?? ''} ${arMoney.format(r.deposit)}',
                          if (r.j['credit_status'] == 'Pending') e ? 'credit approval pending' : 'รออนุมัติวงเงิน',
                          if (r.j['last_delivery_date'] != null) '${e ? 'last delivery' : 'ส่งล่าสุด'} ${arDate(r.j['last_delivery_date'])}',
                        ].join(' · ');
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                decoration: BoxDecoration(color: r.blocked ? const Color(0xFFFBFBFB) : null, border: const Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                child: Row(children: [
                  cell(0, Tooltip(
                    message: r.blocked ? (e ? 'Post or delete the draft delivery ${r.draft} first' : 'โพสต์หรือลบใบส่งร่าง ${r.draft} ก่อน') : '',
                    child: Checkbox(value: r.sel && !r.blocked, visualDensity: VisualDensity.compact, onChanged: r.blocked ? null : (x) => setState(() => r.sel = x == true)),
                  )),
                  cell(1, PoDocLink(r.docNo, () => showSoDocView(context, kind: q ? 'QUOTE' : 'SO', id: r.id, docNo: r.docNo, isEnglish: e))),
                  cell(2, t(arDate(q ? r.j['quote_doc_date'] : r.j['so_doc_date']))),
                  cell(3, t(arDate(q ? r.j['valid_until_date'] : r.j['due_date']))),
                  cell(4, t(cust)),
                  cell(5, t(q ? '' : '${r.j['warehouse_code'] ?? ''}')),
                  cell(6, Row(children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: chip.$2.withOpacity(0.1), borderRadius: BorderRadius.circular(999)),
                      child: Text(chip.$1, style: TextStyle(fontSize: 11.5, color: chip.$2, fontWeight: FontWeight.w600)),
                    ),
                  ])),
                  cell(7, t(
                      q
                          ? arMoney.format(r.valueLc)
                          : (r.outstanding ? '${arMoney.format(arNum(r.j['outstanding_value_fc']))}${cur.isNotEmpty && cur != ArFilter.baseCurrency ? ' $cur' : ''}' : ''),
                      right: true,
                      c: r.outstanding ? th.ink : null)),
                  cell(8, Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: t(note, c: r.blocked || r.deposit > 0.005 ? ImKit.red : ImKit.ink3),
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
          child: Text(e ? 'Recent closes (reopen from the document screen)' : 'ประวัติการปิดล่าสุด (เปิดใหม่ได้ที่หน้าเอกสาร)', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ),
        row([t(e ? 'Document' : 'เอกสาร', b: true), t(e ? 'From status' : 'สถานะเดิม', b: true), t(e ? 'Closed by' : 'ผู้ปิด', b: true), t(e ? 'When' : 'เวลา', b: true), t(e ? 'Reason' : 'เหตุผล', b: true)],
            bg: const Color(0xFFF6F8FA)),
        Expanded(
          child: ListView(children: [
            for (final l in _log)
              row([
                PoDocLink('${l['doc_no'] ?? ''}',
                    l['record_id'] == null ? null : () => showSoDocView(context, kind: '${l['kind']}', id: (l['record_id'] as num).toInt(), docNo: '${l['doc_no']}', isEnglish: e)),
                t(soStatusName('${l['from_status'] ?? ''}', e)),
                t('${l['created_by_name'] ?? ''}'),
                t(_when(l['created_at'])),
                t('${l['reason'] ?? ''}${l['current_status'] != null && l['current_status'] != 'Closed' ? '  (${e ? 'now' : 'ปัจจุบัน'} ${soStatusName('${l['current_status']}', e)})' : ''}',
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
