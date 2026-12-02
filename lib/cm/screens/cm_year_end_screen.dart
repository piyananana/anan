// lib/cm/screens/cm_year_end_screen.dart — ปิดสิ้นปี CM แบบ IM design B (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 4)
//   ซ้าย: ปีบัญชี (จากผังปีบัญชี GL — เดิมใช้ 1 ม.ค.-31 ธ.ค.) กรองปิดแล้ว/ยังไม่ปิด
//   ขวา: ขั้นตอน + ตัวเลขสรุป + รายการตรวจ ณ วันสิ้นปี (ชุดเดียวกับตรวจสอบก่อนปิดงวด) + ยอดสิ้นปีที่เก็บ + ประวัติ
//   ปิดปีไม่ได้เมื่อยังมีข้อผิดพลาด (backend ตรวจซ้ำ) · การปิดปีไม่ปิดงวด CM (user 2026-12-02 ข้อ 13)
//   เปิดปีอีกครั้งต้องมีเหตุผล (cm_year_end_log)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../ar/widgets/ar_report_kit.dart' show ArFilter;
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../utils/date_utils.dart';
import '../widgets/cm_close_check_kit.dart';
import '../widgets/cm_report_kit.dart';

class CmYearEndScreen extends StatefulWidget {
  const CmYearEndScreen({super.key});
  @override
  State<CmYearEndScreen> createState() => _State();
}

class _State extends State<CmYearEndScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  final _search = TextEditingController();
  String _filter = '';
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true, _busy = false;
  int? _selId; // fiscal_year_id
  Map<String, dynamic>? _ready;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _err(Object m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$m'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  void _ok(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: ImKit.ok));
  }

  Future<void> _init() async {
    try {
      await ArFilter.loadLookups();
    } catch (_) {}
    await _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _rows = cmMaps(await cmCloseApi('GET', 'cm_year_end'));
    } catch (e) {
      _err(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(int fyId) async {
    setState(() {
      _selId = fyId;
      _busy = true;
      _ready = null;
    });
    kScrollTop();
    try {
      final d = await cmCloseApi('GET', 'cm_year_end/readiness?fiscal_year_id=$fyId');
      if (mounted && _selId == fyId) setState(() => _ready = Map<String, dynamic>.from(d as Map));
    } catch (e) {
      _err(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Map<String, dynamic>? get _row => _rows.where((r) => r['fiscal_year_id'] == _selId).firstOrNull;

  Future<void> _close() async {
    final e = _isEnglish;
    final r = _row;
    if (r == null) return;
    final notes = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(e ? 'Close CM fiscal year ${r['fy_code']}' : 'ปิดปี CM ${r['fy_code']}'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e
                ? 'The year-end balances of every account are kept. CM periods are not closed by this step (close them on the period screen).'
                : 'ระบบเก็บยอดคงเหลือสิ้นปีของทุกบัญชีไว้ ขั้นตอนนี้ไม่ปิดงวด CM (ปิดงวดที่หน้างวดบัญชี)'),
            const SizedBox(height: 12),
            TextField(controller: notes, decoration: InputDecoration(labelText: e ? 'Note' : 'หมายเหตุ', border: const OutlineInputBorder(), isDense: true)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(e ? 'Close year' : 'ปิดปี')),
        ],
      ),
    );
    final note = notes.text.trim();
    notes.dispose();
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await cmCloseApi('POST', 'cm_year_end/close', {'fiscal_year_id': r['fiscal_year_id'], if (note.isNotEmpty) 'notes': note});
      _ok(e ? 'CM fiscal year ${r['fy_code']} closed' : 'ปิดปี CM ${r['fy_code']} แล้ว');
      await _load();
      await _open(r['fiscal_year_id'] as int);
    } catch (ex) {
      _err(ex);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _reopen() async {
    final e = _isEnglish;
    final r = _row;
    if (r == null || r['id'] == null) return;
    final why = await showDocReasonDialog(context,
        isEnglish: e,
        title: e ? 'Reopen CM fiscal year' : 'เปิดปี CM อีกครั้ง',
        message: e ? 'Reopen fiscal year ${r['fy_code']}? The kept year-end balances are recalculated when it is closed again.' : 'เปิดปีบัญชี ${r['fy_code']} อีกครั้ง? ยอดสิ้นปีจะคำนวณใหม่เมื่อปิดปีอีกครั้ง',
        confirmLabel: e ? 'Reopen' : 'เปิดอีกครั้ง',
        confirmColor: Colors.orange);
    if (why == null) return;
    setState(() => _busy = true);
    try {
      await cmCloseApi('PUT', 'cm_year_end/${r['id']}/reopen', {'reason': why});
      _ok(e ? 'Reopened' : 'เปิดปีอีกครั้งแล้ว');
      await _load();
      await _open(r['fiscal_year_id'] as int);
    } catch (ex) {
      _err(ex);
    }
    if (mounted) setState(() => _busy = false);
  }

  // ── รายการซ้าย ──
  Widget _list(bool e) {
    final q = _search.text.trim().toLowerCase();
    final shown = _rows.where((r) {
      if (_filter == 'Closed' && r['status'] != 'Closed') return false;
      if (_filter == 'Open' && r['status'] == 'Closed') return false;
      return q.isEmpty || '${r['fy_code']}'.toLowerCase().contains(q);
    }).toList();
    final closed = _rows.where((r) => r['status'] == 'Closed').length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search fiscal year' : 'ค้นหาปีบัญชี',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} year(s)' : '${shown.length} ปี'),
        filters: [
          ImMasterFilterChip(label: '${e ? 'All' : 'ทั้งหมด'} ${_rows.length}', on: _filter.isEmpty, onTap: () => setState(() => _filter = '')),
          ImMasterFilterChip(label: '${e ? 'Closed' : 'ปิดแล้ว'} $closed', on: _filter == 'Closed', onTap: () => setState(() => _filter = _filter == 'Closed' ? '' : 'Closed')),
          ImMasterFilterChip(label: '${e ? 'Not closed' : 'ยังไม่ปิด'} ${_rows.length - closed}', on: _filter == 'Open', onTap: () => setState(() => _filter = _filter == 'Open' ? '' : 'Open')),
        ],
      ),
      Expanded(
        child: _loading && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Padding(padding: const EdgeInsets.all(16), child: Center(child: Text(e ? 'No fiscal years' : 'ไม่มีปีบัญชี', style: const TextStyle(color: ImKit.ink2))))
                : ListView(padding: const EdgeInsets.only(top: 2, bottom: 12), children: [
                    for (final r in shown)
                      ImMasterListCard(
                        code: 'FY${r['fy_code']}',
                        chips: [
                          r['status'] == 'Closed'
                              ? ImKit.chip(e ? 'Closed' : 'ปิดแล้ว', ImKit.okSoft, ImKit.ok)
                              : ImKit.chip(e ? 'Not closed' : 'ยังไม่ปิด', ImKit.goldSoft, ImKit.amber),
                        ],
                        name: '${arDate(r['year_start_date'])} - ${arDate(r['year_end_date'])}',
                        meta: TextSpan(
                            text: r['status'] == 'Closed'
                                ? '${e ? 'closed' : 'ปิด'} ${r['closed_at'] == null ? '' : arDmy.format(DateTime.parse('${r['closed_at']}').toLocal())}${r['closed_by'] == null ? '' : ' ${e ? 'by' : 'โดย'} ${r['closed_by']}'} · ${r['account_count']} ${e ? 'accounts' : 'บัญชี'}'
                                : '${e ? 'CM periods open' : 'งวด CM ที่เปิด'} ${r['open_cm_periods']}'),
                        selected: _selId == r['fiscal_year_id'],
                        onTap: () => _open(r['fiscal_year_id'] as int),
                      ),
                  ]),
      ),
    ]);
  }

  // ── รายละเอียด ──
  Widget _steps(bool e, bool closed, int errors, int accounts) {
    Widget box(int i, String t, String s, {required bool done, required bool now}) => Expanded(
          child: Container(
            margin: EdgeInsets.only(left: i == 0 ? 0 : 6),
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
            decoration: BoxDecoration(
              color: done ? ImKit.okSoft : (now ? ImKit.goldSoft : Colors.white),
              border: Border.all(color: done ? const Color(0xFFB7DCC4) : (now ? ImKit.gold : ImKit.line)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${i + 1} $t', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: done ? ImKit.ok : (now ? ImKit.amber : ImKit.ink2))),
              Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
            ]),
          ),
        );
    return Row(children: [
      box(0, e ? 'Readiness' : 'ตรวจความพร้อม', errors > 0 ? (e ? '$errors to fix' : 'ต้องแก้ $errors ข้อ') : (e ? 'ready' : 'พร้อม'), done: closed || errors == 0, now: !closed && errors > 0),
      box(1, e ? 'Year-end balances' : 'ยอดคงเหลือสิ้นปี', e ? '$accounts accounts' : '$accounts บัญชี', done: closed, now: !closed && errors == 0),
      box(2, e ? 'Close year' : 'ปิดปี', closed ? (e ? 'closed' : 'ปิดแล้ว') : (e ? 'keep balances' : 'เก็บยอดสิ้นปี'), done: closed, now: false),
    ]);
  }

  Widget _historyCard(bool e, List<Map<String, dynamic>> h) => kCard(
        title: e ? 'Close / reopen history' : 'ประวัติการปิด/เปิดปี',
        count: e ? 'Reopening needs a reason' : 'เปิดปีอีกครั้งต้องมีเหตุผล',
        padding: EdgeInsets.zero,
        child: kTable([
          KCol(e ? 'When' : 'เมื่อ', 4),
          KCol(e ? 'By' : 'โดย', 3),
          KCol(e ? 'Action' : 'การกระทำ', 3),
          KCol(e ? 'Reason / note' : 'เหตุผล / หมายเหตุ', 8),
        ], [
          for (final x in h)
            [
              kCell(DateTime.tryParse('${x['created_at'] ?? ''}') == null ? '' : DateTime.parse('${x['created_at']}').toLocal().toString().substring(0, 16)),
              kCell('${x['user_name'] ?? ''}'),
              kCell(x['action'] == 'CLOSE' ? (e ? 'Closed' : 'ปิดปี') : (e ? 'Reopened' : 'เปิดอีกครั้ง'), color: x['action'] == 'CLOSE' ? ImKit.ok : ImKit.amber),
              kCell('${x['reason'] ?? ''}'),
            ],
        ], minWidth: 640, empty: e ? 'Not closed yet' : 'ยังไม่เคยปิดปี'),
      );

  Widget _detail(bool e) {
    final r = _row;
    if (r == null) return kPlaceholder(Icons.event_available_outlined, e ? 'Select a fiscal year on the left' : 'เลือกปีบัญชีจากรายการด้านซ้าย');
    final d = _ready;
    final closed = r['status'] == 'Closed';
    final perm = MenuScope.of(context);
    final checks = d == null ? <Map<String, dynamic>>[] : cmMaps((d['checks'] as Map?)?['checks']);
    final errors = d == null ? 0 : ((d['checks'] as Map?)?['error_count'] as num? ?? 0).toInt();
    final balances = d == null ? <Map<String, dynamic>>[] : cmMaps(d['balances']);
    final history = d == null ? <Map<String, dynamic>>[] : cmMaps(d['history']);
    final bank = balances.where((b) => b['cm_type'] != 'PETTY_CASH').fold<double>(0, (s, b) => s + arNum(b['balance'] ?? b['cm_balance']));
    final petty = balances.where((b) => b['cm_type'] == 'PETTY_CASH');
    final yearEnd = parseLocalDate(r['year_end_date']);
    final acts = <DocBarAction>[
      DocBarAction(e ? 'Check again' : 'ตรวจอีกครั้ง', _busy ? null : () => _open(r['fiscal_year_id'] as int), fg: kInk),
      if (closed && (perm?.canEdit ?? true)) DocBarAction(e ? 'Reopen year' : 'เปิดปีอีกครั้ง', _busy ? null : _reopen, fg: ImKit.amber),
      if (!closed && (perm?.canEdit ?? true))
        DocBarAction(e ? 'Close CM year' : 'ปิดปี CM', _busy || d == null || errors > 0 ? null : _close,
            fg: const Color(0xFF0B3A2A),
            bg: ImKit.gold,
            primary: true,
            tooltip: errors > 0 ? (e ? 'Fix the $errors error(s) first' : 'แก้ข้อผิดพลาด $errors ข้อก่อน') : null),
    ];
    return kPage(
      header: kHeaderBar(
        code: 'FY${r['fy_code']}',
        title: '${arDate(r['year_start_date'])} - ${arDate(r['year_end_date'])}',
        badges: [closed ? ImKit.chip(e ? 'Closed' : 'ปิดแล้ว', ImKit.okSoft, ImKit.ok) : ImKit.chip(e ? 'Not closed' : 'ยังไม่ปิด', ImKit.goldSoft, ImKit.amber)],
        busy: _busy,
        acts: acts,
      ),
      top: d == null
          ? const SizedBox(height: 60, child: Center(child: CircularProgressIndicator()))
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _steps(e, closed, errors, balances.length),
              const SizedBox(height: 10),
              kKpis([
                ImKpi(e ? 'Must fix before closing' : 'ต้องแก้ก่อนปิด', '$errors',
                    errors > 0 ? (e ? 'the close button is locked' : 'ปุ่มปิดปีใช้ไม่ได้จนกว่าจะแก้') : (e ? 'none' : 'ไม่มี'), warn: errors > 0),
                ImKpi('${e ? 'Bank balances' : 'ยอดเงินฝากรวม'} (${ArFilter.baseCurrency})', arMoney.format(bank), '${e ? 'as of' : 'ณ'} ${arDmy.format(yearEnd)}'),
                ImKpi(e ? 'Petty cash' : 'เงินสดย่อย', arMoney.format(petty.fold<double>(0, (s, b) => s + arNum(b['balance'] ?? b['cm_balance']))),
                    e ? '${petty.length} funds' : '${petty.length} กอง'),
                ImKpi(e ? 'CM periods open' : 'งวด CM ที่ยังเปิด', '${r['open_cm_periods'] ?? 0}',
                    e ? 'closing the year does not close periods' : 'ปิดปีไม่ปิดงวด CM'),
              ]),
              if (closed && '${r['notes'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: kNote('${e ? 'Note' : 'หมายเหตุ'}: ${r['notes']}')),
            ]),
      sections: d == null
          ? const []
          : [
              (0, e ? 'Readiness' : 'ความพร้อม', kCard(
                  title: e ? 'Checks as of year end' : 'ตรวจความพร้อม ณ วันสิ้นปี',
                  count: e ? 'Same checks as the pre-close check' : 'ชุดตรวจเดียวกับหน้าตรวจสอบก่อนปิดงวด',
                  padding: EdgeInsets.zero,
                  child: CmCheckList(checks: checks, isEnglish: e))),
              (1, e ? 'Balances' : 'ยอดสิ้นปี', kCard(
                  title: closed ? (e ? 'Year-end balances kept' : 'ยอดคงเหลือสิ้นปีที่เก็บไว้') : (e ? 'Year-end balances to keep' : 'ยอดคงเหลือสิ้นปีที่จะเก็บไว้'),
                  count: e ? 'Bank and petty cash, account currency and GL' : 'ธนาคารและเงินสดย่อย ยอดสกุลเงินของบัญชี และยอด GL',
                  padding: EdgeInsets.zero,
                  child: CmAccountReconTable(
                      accounts: balances,
                      isEnglish: e,
                      asOf: yearEnd,
                      from: parseLocalDate(r['year_start_date']),
                      showFc: true,
                      baseCurrency: ArFilter.baseCurrency))),
              (2, e ? 'History' : 'ประวัติ', _historyCard(e, history)),
            ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 300,
      barActions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: _busy
              ? null
              : () async {
                  await _load();
                  if (_selId != null) await _open(_selId!);
                },
        ),
      ],
      list: _list(e),
      detail: _detail(e),
    );
  }
}
