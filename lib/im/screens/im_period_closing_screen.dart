// ปิดงวดสต็อกสินค้า Periodic แบบปรับยอดให้ตรง — แบบ B (IM ส่วน 4, user-approved 2026-12-03)
//   ซ้าย: งวดของปีบัญชีพร้อมสถานะ (ยังไม่สิ้นงวด / ไม่ต้องปิด / รอปิด / ปิดแล้ว / ล็อกแล้ว)
//   ขวา: ตัวเลขสรุป, ข้อตรวจก่อนปิดงวด, กระทบยอดบัญชีสต็อก, รายการบัญชีที่จะโพสต์ (หรือที่โพสต์แล้ว), ประวัติถอย
//   โพสต์ปิดงวด → ห้ามบันทึก/ถอย/ยกเลิกเอกสาร IM ลงงวดนั้นจนกว่าจะถอยการปิดงวด (backend utils/imClosingLock.js)
//   ถอยการปิดงวด: ต้องมีเหตุผล งวด GL ยังเปิดและงวด IM ยังไม่ล็อก — ลบรายการบัญชี เก็บเลขที่ไว้ใช้ซ้ำ
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../gl/services/gl_period_service.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_stock_count_kit.dart';

class ImPeriodClosingScreen extends StatefulWidget {
  const ImPeriodClosingScreen({super.key});

  @override
  State<ImPeriodClosingScreen> createState() => _ImPeriodClosingScreenState();
}

class _ImPeriodClosingScreenState extends State<ImPeriodClosingScreen> with ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  bool _loadingList = true;
  bool _loadingDetail = false;
  bool _busy = false;
  List<Map<String, dynamic>> _years = [];
  int? _yearId;
  List<Map<String, dynamic>> _periods = [];
  String _filter = 'ALL';
  int? _selectedId;
  Map<String, dynamic>? _d;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _loadList();
  }

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? ImKit.red : null));
  }

  Future<void> _loadList({bool keepSelection = true}) async {
    setState(() => _loadingList = true);
    try {
      final r = scMap(await scApi('GET', 'im_period_closing/periods', query: {if (_yearId != null) 'fiscal_year_id': '$_yearId'}));
      _years = scList(r['years']);
      _yearId = r['fiscal_year_id'] as int?;
      _periods = scList(r['periods']);
      if (!keepSelection || !_periods.any((p) => p['id'] == _selectedId)) {
        // เลือกงวดที่รอปิดเก่าสุด ไม่มี = งวดล่าสุดที่สิ้นงวดแล้ว
        final pending = _periods.where((p) => p['status'] == 'PENDING').toList();
        final ended = _periods.where((p) => p['status'] != 'NOT_ENDED').toList();
        _selectedId = pending.isNotEmpty ? pending.last['id'] as int : (ended.isNotEmpty ? ended.first['id'] as int : null);
      }
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _loadingList = false);
    }
    if (_selectedId != null) await _loadDetail();
  }

  Future<void> _loadDetail() async {
    final id = _selectedId;
    if (id == null) return;
    if (_period?['status'] == 'NOT_ENDED') {
      setState(() => _d = const {});
      return;
    }
    final seq = ++_seq;
    setState(() => _loadingDetail = true);
    try {
      final r = scMap(await scApi('GET', 'im_period_closing/$id/preview'));
      if (seq != _seq || !mounted) return;
      _d = r;
      kScrollTop();
    } catch (e) {
      if (seq == _seq) {
        _d = null;
        _snack('$e', error: true);
      }
    } finally {
      if (seq == _seq && mounted) setState(() => _loadingDetail = false);
    }
  }

  Map<String, dynamic>? get _period => _periods.where((p) => p['id'] == _selectedId).firstOrNull;

  // ── สถานะ ──
  String _statusName(String s) => switch (s) {
        'NOT_ENDED' => _isEnglish ? 'Not ended' : 'ยังไม่สิ้นงวด',
        'NOT_NEEDED' => _isEnglish ? 'Not needed' : 'ไม่ต้องปิด',
        'PENDING' => _isEnglish ? 'To close' : 'รอปิด',
        'POSTED' => _isEnglish ? 'Closed' : 'ปิดแล้ว',
        'LOCKED' => _isEnglish ? 'Locked' : 'ล็อกแล้ว',
        _ => s,
      };

  Widget _statusChip(String s) => switch (s) {
        'PENDING' => ImKit.chip(_statusName(s), ImKit.goldSoft, ImKit.amber),
        'POSTED' => ImKit.chip(_statusName(s), ImKit.okSoft, ImKit.ok),
        'LOCKED' => ImKit.chip(_statusName(s), ImKit.blueSoft, ImKit.blue),
        _ => ImKit.chip(_statusName(s), ImKit.ro, ImKit.ink2),
      };

  // ── การกระทำ ──
  Future<void> _post() async {
    final p = _period;
    if (p == null) return;
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Post stock closing' : 'โพสต์ปิดงวดสต็อก'),
        content: SizedBox(
          width: 440,
          child: Text(e
              ? 'Post the closing journal for ${p['period_name']}? IM documents cannot be posted, reversed or voided in this period until the closing is undone.'
              : 'โพสต์รายการบัญชีปิดงวด ${p['period_name']}? หลังโพสต์จะบันทึก ถอย หรือยกเลิกเอกสาร IM ในงวดนี้ไม่ได้จนกว่าจะถอยการปิดงวด'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Post' : 'โพสต์')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = scMap(await scApi('POST', 'im_period_closing/${p['id']}/confirm', body: {'lang': e ? 'en' : 'th'}));
      _snack(e ? 'Closing posted ${r['doc_no'] ?? ''}' : 'โพสต์ปิดงวดแล้ว ${r['doc_no'] ?? ''}');
      await _loadList();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo() async {
    final p = _period;
    if (p == null) return;
    final e = _isEnglish;
    final reason = await showDocReasonDialog(
      context,
      isEnglish: e,
      title: e ? 'Undo stock closing' : 'ถอยการปิดงวดสต็อก',
      message: e
          ? 'The closing journal ${_d?['doc_no'] ?? ''} will be deleted (its number is kept for the next post) and IM documents can be posted in ${p['period_name']} again.'
          : 'ระบบจะลบรายการบัญชี ${_d?['doc_no'] ?? ''} (เก็บเลขที่ไว้ใช้เมื่อโพสต์ใหม่) และบันทึกเอกสาร IM ในงวด ${p['period_name']} ได้อีกครั้ง',
      confirmLabel: e ? 'Undo closing' : 'ถอยการปิดงวด',
    );
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      await scApi('POST', 'im_period_closing/${p['id']}/undo', body: {'reason': reason, 'lang': e ? 'en' : 'th'});
      _snack(e ? 'Closing undone' : 'ถอยการปิดงวดแล้ว');
      await _loadList();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _lockIm() async {
    final p = _period;
    if (p == null) return;
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Lock IM period' : 'ล็อกงวด IM'),
        content: SizedBox(
          width: 420,
          child: Text(e
              ? 'Lock ${p['period_name']} for IM? Unlock it on the posting period screen if needed.'
              : 'ล็อกงวด ${p['period_name']} สำหรับ IM? ปลดล็อกได้ที่หน้างวดบัญชี'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Lock' : 'ล็อก')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await PeriodService().updateStatusDetailRow(p['id'] as int, 'im', 'CLOSED');
      _snack(e ? 'IM period locked' : 'ล็อกงวด IM แล้ว');
      await _loadList();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── แผงซ้าย ──
  Widget _list() {
    final e = _isEnglish;
    int count(String s) => _periods.where((p) => p['status'] == s).length;
    final shown = _filter == 'ALL' ? _periods : _periods.where((p) => p['status'] == _filter).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
        child: DropdownButtonFormField<int>(
          value: _years.any((y) => y['id'] == _yearId) ? _yearId : null,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: e ? 'Fiscal year' : 'ปีบัญชี',
            filled: true,
            fillColor: Colors.white,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final y in _years)
              DropdownMenuItem(value: y['id'] as int, child: Text('${y['fy_code']}  ${y['description'] ?? ''}', style: const TextStyle(fontSize: 13))),
          ],
          onChanged: (v) {
            if (v == null) return;
            setState(() => _yearId = v);
            _loadList(keepSelection: false);
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
        child: Wrap(spacing: 4, runSpacing: 4, children: [
          for (final f in ['ALL', 'PENDING', 'POSTED', 'NOT_NEEDED'])
            ImMasterFilterChip(
              label: f == 'ALL' ? (e ? 'All ${_periods.length}' : 'ทั้งหมด ${_periods.length}') : '${_statusName(f)} ${count(f)}',
              on: _filter == f,
              onTap: () => setState(() => _filter = f),
            ),
        ]),
      ),
      Expanded(
        child: _loadingList && _periods.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                for (final p in shown) _periodCard(p),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(e ? 'No periods' : 'ไม่มีงวด', style: const TextStyle(color: ImKit.ink3)),
                  ),
              ]),
      ),
    ]);
  }

  Widget _periodCard(Map<String, dynamic> p) {
    final e = _isEnglish;
    final s = '${p['status']}';
    final meta = switch (s) {
      'POSTED' => [
          if (p['doc_no'] != null) '${p['doc_no']}',
          '${e ? 'COGS' : 'ต้นทุนขาย'} ${scMoney(p['cogs_value'])}',
          if (p['im_status'] == 'CLOSED') (e ? 'IM locked' : 'ล็อกงวด IM แล้ว'),
        ].join(' · '),
      'NOT_ENDED' => '${scDmy(p['start_date'])} – ${scDmy(p['end_date'])}',
      _ => [
          '${e ? 'Posted docs' : 'เอกสาร'} ${p['posted_docs']}',
          if ((p['draft_docs'] ?? 0) > 0) '${e ? 'drafts' : 'ร่าง'} ${p['draft_docs']}',
          if ((p['reverse_count'] ?? 0) > 0) '${e ? 'undone' : 'ถอยแล้ว'} ${p['reverse_count']}',
        ].join(' · '),
    };
    return ImMasterListCard(
      code: '${p['period_name']}',
      chips: [_statusChip(s)],
      name: '${scDmy(p['start_date'])} – ${scDmy(p['end_date'])}',
      meta: TextSpan(text: meta),
      selected: p['id'] == _selectedId,
      active: s != 'NOT_ENDED',
      onTap: () {
        setState(() => _selectedId = p['id'] as int);
        _loadDetail();
      },
    );
  }

  // ── แผงขวา ──
  Widget _detail() {
    final e = _isEnglish;
    final p = _period;
    if (p == null) return kPlaceholder(Icons.event_available_outlined, e ? 'Select a period' : 'เลือกงวด');
    final d = _d;
    final s = '${p['status']}';
    final posted = s == 'POSTED';
    final errors = scList(d?['checks']).where((c) => c['level'] == 'error').length;
    final undoBlock = d?['undo_block'] is Map ? scMap(d!['undo_block']) : null;
    final acts = <DocBarAction>[
      if (!posted) ...[
        DocBarAction.secondary(e ? 'Recalculate' : 'คำนวณใหม่', _busy ? null : _loadDetail, kInk),
        if (s == 'PENDING' || s == 'NOT_NEEDED')
          DocBarAction.primary(e ? 'Post closing' : 'โพสต์ปิดงวด', _busy || d == null || errors > 0 ? null : _post, ImKit.ok,
              tooltip: errors > 0 ? (e ? 'Fix the red checks first' : 'แก้ข้อตรวจสีแดงก่อน') : null),
      ] else ...[
        if (p['im_status'] != 'CLOSED') DocBarAction.secondary(e ? 'Lock IM period' : 'ล็อกงวด IM', _busy ? null : _lockIm, kInk),
        DocBarAction.primary(e ? 'Undo closing' : 'ถอยการปิดงวด', _busy || undoBlock != null ? null : _undo, ImKit.red,
            tooltip: undoBlock == null ? null : '${undoBlock[e ? 'en' : 'th']}'),
      ],
    ];
    final header = kHeaderBar(
      code: '${p['period_name']}',
      title: '${scDmy(p['start_date'])} – ${scDmy(p['end_date'])}',
      badges: [_statusChip(s), if (posted && d?['doc_no'] != null) ImKit.chip('${d!['doc_no']}', Colors.white, kInk)],
      acts: acts,
      busy: _busy,
    );
    if (d == null) {
      return Column(children: [
        header,
        Expanded(child: _loadingDetail ? const Center(child: CircularProgressIndicator()) : const SizedBox.shrink()),
      ]);
    }
    if (s == 'NOT_ENDED') {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        header,
        Expanded(child: kPlaceholder(Icons.hourglass_empty, e ? 'The period has not ended yet — it can be closed after its end date' : 'งวดยังไม่สิ้นสุด — ปิดงวดได้หลังวันสิ้นงวด')),
      ]);
    }
    final checks = scList(d['checks']);
    final recon = scList(d['reconciliation']);
    final journal = scList(d['journal']);
    final history = [for (final h in scList(d['history'])) DocReverseLog.fromJson(h)];
    final glDate = scDmy(posted ? d['doc_date'] : p['end_date']);
    final top = Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: kKpis([
        ImKpi(e ? 'Inventory GL before close' : 'ยอดบัญชีสต็อกก่อนปิด', scMoney(d['beginning_value']), 'GL ${e ? 'at' : 'ณ'} ${scDmy(p['end_date'])}'),
        ImKpi(e ? 'Net purchases in period' : 'ซื้อสุทธิในงวด', scMoney(d['purchases_value']),
            e ? '${d['purchases_accounts'] ?? 0} purchases account(s)' : '${d['purchases_accounts'] ?? 0} บัญชีซื้อ'),
        ImKpi(e ? 'Stock value at period end' : 'มูลค่าสต็อก ณ สิ้นงวด', scMoney(d['ending_value']),
            e ? 'From movements as of ${scDmy(p['end_date'])}' : 'จากประวัติเคลื่อนไหว ณ ${scDmy(p['end_date'])}'),
        ImKpi(e ? 'COGS' : 'ต้นทุนขาย', scMoney(d['cogs_value']),
            e ? 'Subledger ${scMoney(d['subledger_cogs'])} · residual ${scMoney(d['residual_cogs'])}'
              : 'ตาม subledger ${scMoney(d['subledger_cogs'])} · ส่วนต่าง ${scMoney(d['residual_cogs'])}'),
      ]),
    );
    final sections = <(int, String, Widget)>[
      if (checks.isNotEmpty) (0, e ? 'Checks' : 'ตรวจก่อนปิดงวด', _checksCard(checks, posted)),
      (1, e ? 'Reconciliation' : 'กระทบยอด', _reconCard(recon)),
      (2, e ? 'Journal' : 'รายการบัญชี', _journalCard(journal, posted, glDate)),
      (3, e ? 'Notes' : 'หมายเหตุ', _notesCard(posted, history)),
    ];
    return kPage(header: header, top: top, sections: [
      for (final x in sections) (x.$1, x.$2, Padding(padding: const EdgeInsets.only(bottom: 12), child: x.$3)),
    ]);
  }

  Widget _checksCard(List<Map<String, dynamic>> checks, bool posted) {
    final e = _isEnglish;
    final err = checks.where((c) => c['level'] == 'error').length;
    final warn = checks.where((c) => c['level'] == 'warn').length;
    return kCard(
      title: e ? 'Pre-close checks' : 'ตรวจก่อนปิดงวด',
      count: posted
          ? (e ? 'As at posting' : 'ณ ตอนโพสต์')
          : (e ? 'Red = cannot close · amber = warning' : 'แดง = ปิดไม่ได้ · เหลือง = เตือน'),
      trailing: err + warn == 0 ? ImKit.chip(e ? 'All passed' : 'ผ่านทั้งหมด', ImKit.okSoft, ImKit.ok) : null,
      padding: EdgeInsets.zero,
      child: Column(children: [
        for (final c in checks)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
            child: Row(children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c['level'] == 'error' ? ImKit.red : (c['level'] == 'warn' ? ImKit.gold : ImKit.ok),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text('${c[e ? 'en' : 'th'] ?? c['th']}', style: const TextStyle(fontSize: 12.5))),
              if (c['menu'] != null && c['level'] != 'ok')
                TextButton(
                  onPressed: () => ImKit.openMenu(context, '${c['menu']}', 'ที่เกี่ยวข้อง', 'related', e),
                  child: Text(e ? 'Open ›' : 'เปิด ›', style: const TextStyle(fontSize: 12)),
                ),
            ]),
          ),
      ]),
    );
  }

  Widget _reconCard(List<Map<String, dynamic>> recon) {
    final e = _isEnglish;
    String name(Map<String, dynamic> r) =>
        e && '${r['account_name_en'] ?? ''}'.isNotEmpty ? '${r['account_name_en']}' : '${r['account_name_th'] ?? ''}';
    return kCard(
      title: e ? 'Inventory account reconciliation' : 'กระทบยอดบัญชีสต็อก',
      count: e ? 'GL vs stock value at period end' : 'GL เทียบมูลค่าสต็อก ณ วันสิ้นงวด',
      padding: EdgeInsets.zero,
      child: kTable(
        [
          KCol(e ? 'Account' : 'บัญชี', 4),
          const KCol('GL', 2, num: true),
          KCol(e ? 'Stock' : 'สต็อก', 2, num: true),
          KCol(e ? 'Adjust' : 'ปรับ', 2, num: true),
        ],
        [
          for (final r in recon)
            [
              kCell('${r['account_code']} ${name(r)}'),
              kCell(scMoney(r['gl_balance']), mono: true),
              kCell(scMoney(r['stock_value']), mono: true),
              r['adjusted'] == true
                  ? kCell(scMoney(r['difference']), mono: true, bold: true)
                  : kCell(
                      '${e ? 'Not adjusted (Perpetual)' : 'ไม่ปรับ (Perpetual)'}'
                      '${scNum(r['difference']).abs() >= 0.005 ? ' · ${e ? 'diff' : 'ต่าง'} ${scMoney(r['difference'])}' : ''}',
                      color: scNum(r['difference']).abs() >= 0.005 ? ImKit.amber : ImKit.ink3),
            ],
        ],
        minWidth: 620,
        empty: e ? 'No inventory accounts' : 'ไม่มีบัญชีสต็อก',
      ),
    );
  }

  Widget _journalCard(List<Map<String, dynamic>> journal, bool posted, String glDate) {
    final e = _isEnglish;
    String name(Map<String, dynamic> r) =>
        e && '${r['account_name_en'] ?? ''}'.isNotEmpty ? '${r['account_name_en']}' : '${r['account_name_th'] ?? ''}';
    final dr = journal.fold<double>(0, (s, r) => s + scNum(r['debit']));
    final cr = journal.fold<double>(0, (s, r) => s + scNum(r['credit']));
    return kCard(
      title: posted ? (e ? 'Posted journal' : 'รายการบัญชีที่โพสต์') : (e ? 'Journal to post' : 'รายการบัญชีที่จะโพสต์'),
      count: e ? 'Dated $glDate' : 'ลงวันที่ $glDate',
      padding: EdgeInsets.zero,
      child: kTable(
        [
          KCol(e ? 'Account' : 'บัญชี', 5),
          KCol(e ? 'Branch' : 'สาขา', 1),
          KCol(e ? 'Debit' : 'เดบิต', 2, num: true),
          KCol(e ? 'Credit' : 'เครดิต', 2, num: true),
        ],
        [
          for (final r in journal)
            [
              kCell('${r['account_code']} ${name(r)}'),
              kCell('${r['branch_code'] ?? ''}'),
              kCell(scNum(r['debit']) == 0 ? '' : scMoney(r['debit']), mono: true),
              kCell(scNum(r['credit']) == 0 ? '' : scMoney(r['credit']), mono: true),
            ],
          if (journal.isNotEmpty)
            [
              kCell(e ? 'Total' : 'รวม', bold: true),
              const SizedBox.shrink(),
              kCell(scMoney(dr), mono: true, bold: true),
              kCell(scMoney(cr), mono: true, bold: true),
            ],
        ],
        minWidth: 620,
        empty: e ? 'Nothing to adjust — posting records the closing without a journal' : 'ไม่มียอดต้องปรับ — โพสต์แล้วจะบันทึกการปิดงวดโดยไม่มีรายการบัญชี',
      ),
    );
  }

  Widget _notesCard(bool posted, List<DocReverseLog> history) {
    final e = _isEnglish;
    final d = _d ?? const {};
    return kCard(
      title: e ? 'Notes' : 'หมายเหตุ',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (posted) ...[
          kNote(e
              ? 'Posted ${scDmyHm(d['posted_at'])} by ${d['posted_by'] ?? '-'}'
              : 'โพสต์เมื่อ ${scDmyHm(d['posted_at'])} โดย ${d['posted_by'] ?? '-'}', color: ImKit.ink2),
          const SizedBox(height: 6),
        ],
        kNote(e
            ? 'After posting, IM documents cannot be posted, reversed or voided in this period until the closing is undone. Locking the IM period is a separate step on the posting period screen.'
            : 'หลังโพสต์ปิดงวด ห้ามบันทึก ถอย หรือยกเลิกเอกสาร IM ลงงวดนี้จนกว่าจะถอยการปิดงวด (ล็อกงวด IM ยังทำแยกที่หน้างวดบัญชีได้)'),
        const SizedBox(height: 4),
        kNote(e
            ? 'Undo needs a reason, an open GL period and an unlocked IM period. The journal is deleted and its number is reused on the next post.'
            : 'ถอยการปิดงวดต้องระบุเหตุผล งวด GL ยังเปิดและงวด IM ยังไม่ล็อก — ลบรายการบัญชีและเก็บเลขที่ไว้ใช้ซ้ำ'),
        if (history.isNotEmpty) ...[
          const SizedBox(height: 10),
          DocReverseHistoryPanel(history: history, isDeleted: false, isEnglish: e, margin: EdgeInsets.zero,
              title: e ? 'Undo history' : 'ประวัติการถอยการปิดงวด'),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    return ImMasterShell(
      isEnglish: isEnglish,
      initialListWidth: 290,
      barActions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: isEnglish ? 'Refresh' : 'รีเฟรช',
          onPressed: _busy ? null : () => _loadList(),
        ),
      ],
      list: _list(),
      detail: _detail(),
    );
  }
}
