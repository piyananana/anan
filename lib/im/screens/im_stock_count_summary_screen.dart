// lib/im/screens/im_stock_count_summary_screen.dart — สรุปผลและอนุมัติการตรวจนับ แบบ B (user 2026-12-03, IM ส่วนที่ 2 ข้อ 15-17)
//   ซ้าย: การ์ดใบตรวจนับ (กำลังนับ / รออนุมัติ / อนุมัติแล้ว / ปิดแล้ว) พร้อมความคืบหน้าและผลต่างสุทธิ
//   ขวา: ตัวเลขสรุป (รายการ ตรงระบบ เกิน ขาด สุทธิ) + ขั้นตอน + ตรวจก่อนส่งขออนุมัติ (แดง = ส่งไม่ได้, เหลือง = เตือน)
//        + ผลต่างตามกลุ่มสินค้า + ตัวอย่างรายการบัญชีของใบปรับยอด + รายการที่มีผลต่าง (เลือกส่งนับซ้ำ, เน้นผลต่างสูง)
//        + การอนุมัติ (คิวผู้อนุมัติของเมนู) + ประวัติถอย/ยกเลิก
//   ปุ่มตามสถานะ: กำลังนับ = ส่งนับซ้ำ / ส่งขออนุมัติ · รออนุมัติ = อนุมัติ/ไม่อนุมัติ (แผงอนุมัติ) หรือถอนคำขอ
//                อนุมัติแล้ว = บันทึกปรับยอด / ถอย · ปิดแล้ว = ถอยการปรับยอด / ยกเลิก (ผู้มีสิทธิ์อนุมัติ)
//   เกณฑ์ผลต่างสูง: ตั้งที่หน้าตั้งค่าบัญชี IM (ค่าเริ่มต้น 1,000 บาท หรือ 20%)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_doc_approval.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_doc_approval_panel.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../models/im_transaction.dart' show ImDocBlock;
import '../widgets/im_master_kit.dart';
import '../widgets/im_stock_count_kit.dart';

class ImStockCountSummaryScreen extends StatefulWidget {
  // เปิดใบตรวจนับนี้ทันที (เช่น จากกระดิ่งรายการรออนุมัติ)
  final int? initialCountId;
  const ImStockCountSummaryScreen({super.key, this.initialCountId});

  @override
  State<ImStockCountSummaryScreen> createState() => _State();
}

class _State extends State<ImStockCountSummaryScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  final _search = TextEditingController();
  final Set<String> _statuses = {'Posted', 'Submitted', 'Approved'};
  List<Map<String, dynamic>> _all = [];
  bool _loading = false;

  int? _selId;
  Map<String, dynamic>? _d;
  Map<String, dynamic>? _s;
  bool _busy = false;
  final Set<int> _recount = {};
  bool _highOnly = false;

  @override
  void initState() {
    super.initState();
    _load();
    final id = widget.initialCountId;
    if (id != null) WidgetsBinding.instance.addPostFrameCallback((_) => _open(id));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red : null));
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await scFetchCounts(statuses: const ['Posted', 'Submitted', 'Approved', 'Closed']);
      if (mounted) setState(() => _all = rows);
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _shown {
    final q = _search.text.trim().toLowerCase();
    return _all
        .where((r) => _statuses.contains('${r['status']}'))
        .where((r) => q.isEmpty || '${r['count_no']} ${r['warehouse_code']} ${r['warehouse_name_th']} ${r['warehouse_name_en']}'.toLowerCase().contains(q))
        .toList();
  }

  Future<void> _open(int id) async {
    setState(() {
      _selId = id;
      _d = null;
      _s = null;
      _recount.clear();
      _highOnly = false;
    });
    kScrollTop();
    await _reload();
  }

  Future<void> _reload() async {
    final id = _selId;
    if (id == null) return;
    try {
      // สรุปก่อน (คำนวณยอดระบบใหม่ระหว่างนับ) แล้วค่อยโหลดหัวเอกสาร
      final s = scMap(await scApi('GET', 'im_stock_count/$id/summary'));
      final d = scMap(await scApi('GET', 'im_stock_count/$id'));
      if (mounted && _selId == id) {
        setState(() {
          _s = s;
          _d = d;
        });
      }
    } catch (err) {
      _snack('$err', error: true);
    }
  }

  Future<void> _run(Future<dynamic> Function() call, String okTh, String okEn) async {
    setState(() => _busy = true);
    try {
      await call();
      _snack(_isEnglish ? okEn : okTh);
      _recount.clear();
      await _reload();
      _load();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body, String ok, {Color? color}) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SizedBox(width: 460, child: Text(body)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_isEnglish ? 'Cancel' : 'ยกเลิก')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: color == null ? null : ElevatedButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
              child: Text(ok),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _submit() async {
    final e = _isEnglish;
    final menuId = MenuScope.of(context)?.id;
    if (menuId == null) return;
    final high = (_s?['high_ids'] as List?)?.length ?? 0;
    if (!await _confirm(
        e ? 'Submit for approval' : 'ส่งขออนุมัติ',
        e
            ? 'The system quantities are fixed at submission and counts cannot be changed while waiting.${high > 0 ? ' $high lines have a high variance — consider sending them for a recount first.' : ''}'
            : 'ยอดระบบจะคงที่ตั้งแต่ส่งขออนุมัติ และแก้ยอดนับไม่ได้ระหว่างรออนุมัติ${high > 0 ? ' มี $high รายการผลต่างสูง ควรพิจารณาส่งนับซ้ำก่อน' : ''}',
        e ? 'Submit' : 'ส่งขออนุมัติ')) {
      return;
    }
    await _run(() => scApi('PUT', 'im_stock_count/$_selId/submit', body: {'menu_id': menuId}), 'ส่งขออนุมัติแล้ว', 'Submitted for approval');
  }

  Future<void> _sendRecount() async {
    final e = _isEnglish;
    final n = _recount.length;
    if (!await _confirm(
        e ? 'Send for recount' : 'ส่งนับซ้ำ',
        e
            ? '$n lines are cleared for counting again. The first count is kept for comparison. Print "only lines not counted yet" for the recount sheet.'
            : 'ล้างยอดนับ $n รายการให้นับใหม่ โดยเก็บยอดนับครั้งแรกไว้ดูเทียบ — พิมพ์ใบนับซ้ำได้ที่หน้าพิมพ์ใบตรวจนับ (เลือก "เฉพาะรายการที่ยังไม่ได้นับ")',
        e ? 'Send for recount' : 'ส่งนับซ้ำ')) {
      return;
    }
    await _run(() => scApi('PUT', 'im_stock_count/$_selId/recount', body: {'line_ids': _recount.toList()}), 'ส่งนับซ้ำ $n รายการแล้ว', '$n lines sent for recount');
  }

  Future<void> _close() async {
    final e = _isEnglish;
    final s = _s;
    if (!await _confirm(
        e ? 'Post adjustment' : 'บันทึกปรับยอด',
        e
            ? 'A stock adjustment (AJS) dated ${scDmy(_d?['count_date'])} is posted for the ${(s?['lines'] as List?)?.length ?? 0} variance lines. Only the difference (counted - system) is added to or removed from the current balance, so documents after the count date are kept.'
            : 'สร้างและ Post ใบปรับยอด (AJS) ลงวันที่ ${scDmy(_d?['count_date'])} สำหรับ ${(s?['lines'] as List?)?.length ?? 0} รายการที่มีผลต่าง โดยบวก/ลบเฉพาะผลต่าง (ยอดนับ - ยอดระบบ) จากยอดปัจจุบัน เอกสารที่เกิดหลังวันนับจึงไม่หาย',
        e ? 'Post adjustment' : 'บันทึกปรับยอด',
        color: Colors.green[700])) {
      return;
    }
    await _run(() => scApi('PUT', 'im_stock_count/$_selId/close'), 'บันทึกปรับยอดแล้ว — ปิดใบตรวจนับ', 'Adjustment posted — count sheet closed');
  }

  Future<void> _reverse() async {
    final e = _isEnglish;
    final st = '${_d?['status']}';
    final reason = await showDocReasonDialog(context,
        isEnglish: e,
        title: st == 'Submitted' ? (e ? 'Withdraw request' : 'ถอนคำขออนุมัติ') : (st == 'Closed' ? (e ? 'Reverse adjustment' : 'ถอยการปรับยอด') : (e ? 'Reverse approval' : 'ถอยการอนุมัติ')),
        message: st == 'Closed'
            ? (e
                ? 'The adjustment (AJS) is removed with its stock and journal entry, and the sheet returns to counting. The same adjustment number is reused when posted again.'
                : 'ใบปรับยอด (AJS) จะถูกลบ พร้อมย้อนสต็อกและรายการบัญชี ใบตรวจนับกลับเป็นกำลังนับ เมื่อบันทึกปรับยอดใหม่จะใช้เลขที่เดิม')
            : (e ? 'The sheet returns to counting; counts can be changed and submitted again.' : 'ใบตรวจนับกลับเป็นกำลังนับ แก้ยอดนับแล้วส่งขออนุมัติใหม่ได้'),
        confirmLabel: e ? 'Reverse' : 'ยืนยันถอย',
        confirmColor: Colors.orange[800]!);
    if (reason == null) return;
    await _run(() => scApi('PUT', 'im_stock_count/$_selId/reverse', body: {'reason': reason}), 'ถอยแล้ว', 'Reversed');
  }

  Future<void> _void() async {
    final e = _isEnglish;
    final reason = await showDocReasonDialog(context,
        isEnglish: e,
        title: e ? 'Void count sheet' : 'ยกเลิกใบตรวจนับ',
        message: e
            ? 'A closed sheet: its adjustment is voided with a reversing entry dated today.'
            : 'ใบที่ปิดแล้ว: ใบปรับยอดจะถูกยกเลิกด้วยรายการกลับลงวันที่วันนี้',
        confirmLabel: e ? 'Void' : 'ยืนยันยกเลิก');
    if (reason == null) return;
    await _run(() => scApi('PUT', 'im_stock_count/$_selId/void', body: {'reason': reason}), 'ยกเลิกแล้ว', 'Voided');
  }

  // ── ส่วนแสดงผล ──
  Widget _kpis(bool e) {
    final t = scMap(_s!['totals']);
    final lines = (t['lines'] as num).toInt(), counted = (t['counted'] as num).toInt(), matched = (t['matched'] as num).toInt();
    return kKpis([
      ImKpi(e ? 'Lines' : 'รายการ', '$lines', counted >= lines ? (e ? 'all counted' : 'นับครบทุกรายการ') : (e ? '${lines - counted} not counted' : 'ยังไม่นับ ${lines - counted}'),
          warn: counted < lines),
      ImKpi(e ? 'Match system' : 'ตรงระบบ', '$matched', counted == 0 ? '' : '${(matched * 100 / counted).toStringAsFixed(1)}%'),
      ImKpi(e ? 'Over' : 'เกิน', scSigned(scNum(t['over_value'])), e ? '${t['over_count']} lines' : '${t['over_count']} รายการ', onTap: () => kJumpTo(4)),
      ImKpi(e ? 'Short' : 'ขาด', scMoney(t['short_value']), e ? '${t['short_count']} lines' : '${t['short_count']} รายการ',
          warn: (t['short_count'] as num) > 0, onTap: () => kJumpTo(4)),
      ImKpi(e ? 'Net variance' : 'ผลต่างสุทธิ', scSigned(scNum(t['net_value'])), e ? 'to the stock variance account' : 'ลงบัญชีผลต่างสินค้า',
          warn: scNum(t['net_value']) < 0),
    ]);
  }

  Widget _check(int sev, String text, {String? go, VoidCallback? onGo}) {
    final c = switch (sev) { 2 => ImKit.red, 1 => ImKit.gold, _ => ImKit.ok };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
      child: Row(children: [
        Container(width: 9, height: 9, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5))),
        if (go != null && onGo != null) InkWell(onTap: onGo, child: Text('$go ›', style: const TextStyle(fontSize: 12, color: ImKit.blue))),
      ]),
    );
  }

  Widget _checks(bool e) {
    final s = _s!;
    final t = scMap(s['totals']);
    final thr = scMap(s['thresholds']);
    final lines = (t['lines'] as num).toInt(), counted = (t['counted'] as num).toInt();
    final missing = (s['missing_cost_ids'] as List).length;
    final high = (s['high_ids'] as List).length;
    final later = (scMap(s['later_docs'])['total'] as num?)?.toInt() ?? 0;
    final period = s['period'] as Map?;
    final periodOpen = period != null && period['gl_status'] == 'OPEN' && period['im_status'] == 'OPEN';
    final empty = scList(s['empty_bins']);
    final overlaps = scList(s['overlaps']);
    final jErr = (s['journal'] as Map?)?['error'];
    final posted = _d?['status'] == 'Posted';
    return kCard(
      title: posted ? (e ? 'Checks before submitting' : 'ตรวจก่อนส่งขออนุมัติ') : (e ? 'Checks' : 'การตรวจ'),
      count: e ? 'red = cannot submit · yellow = warning' : 'แดง = ส่งไม่ได้ · เหลือง = เตือน',
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        counted >= lines
            ? _check(0, e ? 'All lines counted ($counted/$lines)' : 'นับครบทุกรายการ ($counted/$lines)')
            : _check(2, e ? '${lines - counted} lines not counted yet' : 'ยังไม่นับ ${lines - counted} รายการ',
                go: e ? 'Record counts' : 'ไปบันทึกผล',
                onGo: () => ImKit.openMenu(context, 'ImStockCountRecordScreen', 'บันทึกผลตรวจนับ', 'Record count results', e)),
        missing == 0
            ? _check(0, e ? 'Lines that need a unit cost have one' : 'รายการที่ต้องใช้ต้นทุนมีต้นทุนครบ')
            : _check(2, e ? '$missing lines counted above system have no unit cost' : 'นับได้มากกว่าระบบแต่ยังไม่มีต้นทุน $missing รายการ',
                go: e ? 'Record counts' : 'ไปบันทึกผล',
                onGo: () => ImKit.openMenu(context, 'ImStockCountRecordScreen', 'บันทึกผลตรวจนับ', 'Record count results', e)),
        if (high > 0)
          _check(
              1,
              e
                  ? 'Variance over ${scMoney(thr['value'])} or ${scQty(thr['pct'])}%: $high lines — consider a recount'
                  : 'ผลต่างเกิน ${scMoney(thr['value'])} บาท หรือ ${scQty(thr['pct'])}% จำนวน $high รายการ — พิจารณาส่งนับซ้ำ',
              go: e ? 'Show lines' : 'ดูรายการ',
              onGo: () {
                setState(() => _highOnly = true);
                kJumpTo(4);
              })
        else
          _check(0, e ? 'No high variance (over ${scMoney(thr['value'])} or ${scQty(thr['pct'])}%)' : 'ไม่มีผลต่างสูง (เกิน ${scMoney(thr['value'])} บาท หรือ ${scQty(thr['pct'])}%)'),
        if (later > 0)
          _check(1,
              e
                  ? '$later documents of this warehouse are dated after the count date (no effect — only the difference is adjusted)'
                  : 'มีเอกสารเคลื่อนไหวของคลังนี้ลงวันที่หลังวันตรวจนับ $later ใบ (ไม่กระทบผลต่าง ระบบปรับเฉพาะผลต่าง)',
              go: e ? 'Show documents' : 'ดูเอกสาร',
              onGo: () => kJumpTo(6)),
        periodOpen
            ? _check(0, e ? 'Period ${period['period_name']} is open (adjustment dated ${scDmy(_d?['count_date'])})' : 'งวด ${period['period_name']} ของ GL และ IM ยังเปิด (บันทึกปรับยอดลงวันที่ ${scDmy(_d?['count_date'])})')
            : _check(2, e ? 'The GL/IM period of the count date is not open' : 'งวดบัญชี/งวด IM ของวันที่ตรวจนับยังไม่เปิด'),
        if (jErr != null) _check(2, '${e ? 'Journal' : 'รายการบัญชี'}: $jErr'),
        if (overlaps.isNotEmpty)
          _check(1, '${e ? 'Overlapping open sheets' : 'มีใบที่ทับซ้อน'}: ${overlaps.map((o) => o['count_no']).join(', ')}'),
        if (empty.isNotEmpty)
          _check(0,
              '${e ? 'Locations without lines' : 'ตำแหน่งที่ไม่มีรายการ'} ${empty.length} ${e ? '' : 'ตำแหน่ง'} (${empty.take(6).map((b) => b['location_code']).join(', ')}${empty.length > 6 ? ', ...' : ''}) — ${e ? 'information only' : 'ข้อมูลเท่านั้น'}'),
      ]),
    );
  }

  Widget _byCategory(bool e) {
    final cats = scList(_s!['by_category']);
    double o = 0, sh = 0;
    var n = 0;
    for (final c in cats) {
      o += scNum(c['over_value']);
      sh += scNum(c['short_value']);
      n += (c['lines'] as num).toInt();
    }
    return kCard(
      title: e ? 'Variance by category' : 'ผลต่างตามกลุ่มสินค้า',
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Category' : 'กลุ่มสินค้า', 5), KCol(e ? 'Lines' : 'รายการ', 2, num: true), KCol(e ? 'Over' : 'เกิน', 3, num: true),
          KCol(e ? 'Short' : 'ขาด', 3, num: true), KCol(e ? 'Net' : 'สุทธิ', 3, num: true)],
        [
          for (final c in cats)
            [
              kCell(c['category_code'] == null ? (e ? '(no category)' : '(ไม่ระบุกลุ่ม)') : '${c['category_code']}  ${scName(c, 'category_name_th', 'category_name_en', e)}'),
              kCell('${c['lines']}', mono: true),
              kCell(scMoney(c['over_value']), mono: true),
              kCell(scMoney(c['short_value']), mono: true, color: scNum(c['short_value']) < 0 ? ImKit.red : null),
              kCell(scMoney(c['net_value']), mono: true, bold: true, color: scVarColor(scNum(c['net_value']))),
            ],
          if (cats.isNotEmpty)
            [
              kCell(e ? 'Total' : 'รวม', bold: true),
              kCell('$n', mono: true, bold: true),
              kCell(scMoney(o), mono: true, bold: true),
              kCell(scMoney(sh), mono: true, bold: true),
              kCell(scMoney(o + sh), mono: true, bold: true),
            ],
        ],
        minWidth: 420,
        empty: e ? 'No variance' : 'ไม่มีผลต่าง',
      ),
    );
  }

  Widget _journal(bool e) {
    final j = scMap(_s!['journal']);
    final lines = scList(j['lines']);
    double dr = 0, cr = 0;
    for (final l in lines) {
      dr += scNum(l['debit']);
      cr += scNum(l['credit']);
    }
    final closed = _d?['status'] == 'Closed';
    return kCard(
      title: closed ? (e ? 'Adjustment journal' : 'รายการบัญชีของใบปรับยอด') : (e ? 'Journal preview of the adjustment' : 'ตัวอย่างรายการบัญชีเมื่อปรับยอด'),
      count: '${j['doc_code'] ?? 'AJS'} ${e ? 'dated' : 'ลงวันที่'} ${scDmy(_d?['count_date'])}${closed && _d?['im_transaction_doc_no'] != null ? ' · ${_d!['im_transaction_doc_no']}' : ''}',
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (j['error'] != null)
          Padding(padding: const EdgeInsets.all(12), child: Text('${j['error']}', style: const TextStyle(color: ImKit.red, fontSize: 12.5))),
        kTable(
          [KCol(e ? 'Account' : 'บัญชี', 6), KCol(e ? 'Debit' : 'เดบิต', 3, num: true), KCol(e ? 'Credit' : 'เครดิต', 3, num: true)],
          [
            for (final l in lines)
              [
                kCell('${l['account_code'] ?? ''}  ${scName(l, 'account_name_thai', 'account_name_eng', e)}'),
                kCell(scNum(l['debit']) == 0 ? '' : scMoney(l['debit']), mono: true),
                kCell(scNum(l['credit']) == 0 ? '' : scMoney(l['credit']), mono: true),
              ],
            if (lines.isNotEmpty) [kCell(e ? 'Total' : 'รวม', bold: true), kCell(scMoney(dr), mono: true, bold: true), kCell(scMoney(cr), mono: true, bold: true)],
          ],
          minWidth: 420,
          empty: e ? 'No variance — no adjustment needed' : 'ไม่มีผลต่าง ไม่ต้องปรับยอด',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          child: Text(
              e
                  ? 'Estimated with the unit costs on the sheet — decreases are posted at the actual stock cost.'
                  : 'ประมาณการจากต้นทุน/หน่วยในใบ — รายการปรับลดบันทึกด้วยต้นทุนจริงของสต็อก',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ),
      ]),
    );
  }

  Widget _varLines(bool e) {
    final high = {for (final x in (_s!['high_ids'] as List)) x as int};
    var lines = scList(_s!['lines']);
    if (_highOnly) lines = lines.where((l) => high.contains(l['id'])).toList();
    final canRecount = _d?['status'] == 'Posted' && (MenuScope.of(context)?.canEdit ?? true);
    return kCard(
      title: e ? 'Lines with variance' : 'รายการที่มีผลต่าง',
      count: '${lines.length} ${e ? 'lines' : 'รายการ'}${canRecount ? (e ? ' · tick lines to send for recount' : ' · ติ๊กรายการที่จะส่งนับซ้ำ') : ''}',
      trailing: Wrap(spacing: 4, children: [
        ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: !_highOnly, onTap: () => setState(() => _highOnly = false)),
        ImMasterFilterChip(label: e ? 'High variance ${high.length}' : 'ผลต่างสูง ${high.length}', on: _highOnly, onTap: () => setState(() => _highOnly = true)),
        if (canRecount && high.isNotEmpty)
          ImMasterFilterChip(label: e ? 'Tick high' : 'เลือกผลต่างสูง', on: false, onTap: () => setState(() => _recount.addAll(high))),
      ]),
      padding: EdgeInsets.zero,
      child: kTable(
        [
          if (canRecount) const KCol('', 1),
          KCol(e ? 'Item' : 'สินค้า', 7),
          KCol(e ? 'Location' : 'ตำแหน่ง', 2),
          KCol(e ? 'Lot / Serial' : 'ล็อต / Serial', 3),
          KCol(e ? 'System' : 'ยอดระบบ', 2, num: true),
          KCol(e ? 'Counted' : 'ยอดนับ', 3, num: true),
          KCol(e ? 'Variance' : 'ผลต่าง', 2, num: true),
          const KCol('%', 2, num: true),
          KCol(e ? 'Unit cost' : 'ต้นทุน', 2, num: true),
          KCol(e ? 'Value' : 'มูลค่า', 3, num: true),
        ],
        [
          for (final l in lines)
            () {
              final v = scNum(l['variance']);
              final sys = scNum(l['system_qty']);
              final isHigh = high.contains(l['id']);
              return [
                if (canRecount)
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: _recount.contains(l['id']),
                      visualDensity: VisualDensity.compact,
                      onChanged: (x) => setState(() => x == true ? _recount.add(l['id'] as int) : _recount.remove(l['id'])),
                    ),
                  ),
                Row(children: [
                  Flexible(child: kCell('${l['item_code']}  ${scItemName(l, e)}')),
                  if (l['is_added'] == true) ...[const SizedBox(width: 4), ImKit.chip(e ? 'found' : 'พบเพิ่ม', ImKit.goldSoft, ImKit.amber)],
                  if (isHigh) ...[const SizedBox(width: 4), ImKit.chip(e ? 'high' : 'สูง', ImKit.redSoft, ImKit.red)],
                ]),
                kCell('${l['location_code'] ?? ''}'),
                kCell(scLotSerial(l)),
                kCell(scQty(sys), mono: true),
                kCell(l['first_counted_qty'] != null ? '${scQty(l['counted_qty'])} (${e ? '1st' : 'ครั้งแรก'} ${scQty(l['first_counted_qty'])})' : scQty(l['counted_qty']),
                    mono: true),
                kCell(scQty(v), mono: true, color: scVarColor(v)),
                kCell(sys == 0 ? '' : (v / sys * 100).toStringAsFixed(1), mono: true),
                kCell(l['unit_cost'] == null ? '' : scMoney(l['unit_cost']), mono: true, color: l['unit_cost'] == null && v > 0 ? ImKit.red : null),
                kCell(scMoney(l['variance_value']), mono: true, color: scVarColor(scNum(l['variance_value']))),
              ];
            }(),
        ],
        rowColors: [for (final l in lines) high.contains(l['id']) ? const Color(0xFFFFF8F7) : null],
        minWidth: 1000,
        empty: e ? 'No variance' : 'ไม่มีผลต่าง',
      ),
    );
  }

  Widget _laterDocs(bool e) {
    final ld = scMap(_s!['later_docs']);
    final rows = scList(ld['rows']);
    return kCard(
      title: e ? 'Documents after the count date' : 'เอกสารหลังวันตรวจนับ',
      count: e ? '${ld['total']} · no effect on the variance' : '${ld['total']} ใบ · ไม่กระทบผลต่าง',
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Date' : 'วันที่', 2), KCol(e ? 'Document no.' : 'เลขที่', 3), KCol(e ? 'Type' : 'ประเภท', 5)],
        [
          for (final r in rows)
            [kCell(scDmy(r['doc_date'])), kCell('${r['doc_no'] ?? ''}', mono: true), kCell('${r['doc_code']}  ${scName(r, 'doc_name_thai', 'doc_name_eng', e)}')],
        ],
        minWidth: 480,
        empty: e ? 'None' : 'ไม่มี',
      ),
    );
  }

  Widget _approval(bool e) {
    final d = _d!;
    final approvals = DocApprovalStep.listFromJson(d['approvals']);
    final st = '${d['status']}';
    return kCard(
      title: e ? 'Approval' : 'การอนุมัติ',
      count: e ? 'approver queue of this menu' : 'คิวผู้อนุมัติของเมนูนี้',
      child: approvals.isEmpty
          ? kNote(st == 'Posted'
              ? (e ? 'Not submitted yet' : 'ยังไม่ได้ส่งขออนุมัติ')
              : (e ? 'No approver queue (approved by the menu setting)' : 'ไม่มีคิวผู้อนุมัติ (ผ่านตามการตั้งค่าเมนู)'))
          : DocApprovalPanel(
              docNo: '${d['count_no']}',
              approvals: approvals,
              approvalMode: d['approval_mode'] as String?,
              awaiting: st == 'Submitted',
              onApprove: (r) => scApi('PUT', 'im_stock_count/$_selId/approve', body: {'remarks': r}),
              onReject: (r) => scApi('PUT', 'im_stock_count/$_selId/reject', body: {'remarks': r}),
              onDone: () async {
                await _reload();
                _load();
              },
            ),
    );
  }

  Widget _detail(bool e) {
    if (_selId == null) return kPlaceholder(Icons.fact_check_outlined, e ? 'Select a count sheet' : 'เลือกใบตรวจนับ');
    final d = _d, s = _s;
    if (d == null || s == null) return const Center(child: CircularProgressIndicator());
    final st = '${d['status']}';
    final perm = MenuScope.of(context);
    final canEdit = perm?.canEdit ?? true;
    final canApprove = perm?.canApprove ?? false;
    final rb = ImDocBlock.fromJson(d['reverse_block']);
    final vb = ImDocBlock.fromJson(d['void_block']);
    final ink = kInk;
    final hist = DocReverseLog.listFromJson(d['reverse_history']);
    final acts = <DocBarAction>[
      if (st == 'Posted' && canEdit)
        DocBarAction(e ? 'Send for recount (${_recount.length})' : 'ส่งนับซ้ำ (${_recount.length})', _busy || _recount.isEmpty ? null : _sendRecount, fg: ink),
      if (st == 'Posted' && canEdit) DocBarAction(e ? 'Submit for approval' : 'ส่งขออนุมัติ', _busy ? null : _submit, fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
      if (st == 'Submitted') DocBarAction(e ? 'Withdraw request' : 'ถอนคำขอ', _busy || rb != null ? null : _reverse, fg: Colors.orange[800]!, tooltip: rb?.text(e)),
      if (st == 'Approved' && canApprove) DocBarAction(e ? 'Reverse' : 'ถอย', _busy || rb != null ? null : _reverse, fg: Colors.orange[800]!, tooltip: rb?.text(e)),
      if (st == 'Approved' && canEdit) DocBarAction(e ? 'Post adjustment' : 'บันทึกปรับยอด', _busy ? null : _close, fg: Colors.white, bg: Colors.green[700]!, primary: true),
      if (st == 'Closed' && canApprove)
        DocBarAction(e ? 'Reverse adjustment' : 'ถอยการปรับยอด', _busy || rb != null ? null : _reverse, fg: Colors.orange[800]!, tooltip: rb?.text(e)),
      if (st == 'Closed' && canApprove) DocBarAction(e ? 'Void' : 'ยกเลิก', _busy || vb != null ? null : _void, fg: ImKit.red, tooltip: vb?.text(e)),
    ];
    return kPage(
      header: kHeaderBar(code: '${d['count_no']}', title: scWhName(d, e), badges: [scStatusChip(st, e)], acts: acts, busy: _busy),
      top: _kpis(e),
      sections: [
        (0, e ? 'Steps' : 'ขั้นตอน', kCard(title: e ? 'Steps' : 'ขั้นตอน', count: '${scDmy(d['count_date'])} · ${scScopeText(d, e)}', child: ScSteps(scStepsOf(d, e)))),
        (1, e ? 'Checks' : 'ตรวจก่อนส่ง', _checks(e)),
        (2, e ? 'By category' : 'ตามกลุ่มสินค้า', _byCategory(e)),
        (3, e ? 'Journal' : 'รายการบัญชี', _journal(e)),
        (4, e ? 'Variance lines' : 'รายการผลต่าง', _varLines(e)),
        (5, e ? 'Approval' : 'การอนุมัติ', _approval(e)),
        if ((scMap(s['later_docs'])['total'] as num? ?? 0) > 0) (6, e ? 'After count date' : 'เอกสารหลังวันนับ', _laterDocs(e)),
        if (hist.isNotEmpty)
          (7, e ? 'Reverse history' : 'ประวัติถอย/ยกเลิก', DocReverseHistoryPanel(history: hist, isDeleted: false, isEnglish: e, margin: EdgeInsets.zero)),
      ],
    );
  }

  Widget _list(bool e) {
    final shown = _shown;
    int cnt(String s) => _all.where((r) => r['status'] == s).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search number / warehouse' : 'ค้นหาเลขที่ / คลัง',
        onSearch: (_) => setState(() {}),
        filters: [
          for (final s in ['Posted', 'Submitted', 'Approved', 'Closed'])
            ImMasterFilterChip(
              label: '${scStatusName(s, e)} ${cnt(s)}',
              on: _statuses.contains(s),
              onTap: () => setState(() => _statuses.contains(s) ? _statuses.remove(s) : _statuses.add(s)),
            ),
        ],
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} sheets' : '${shown.length} ใบ'),
      ),
      Expanded(
        child: ListView(children: [
          for (final r in shown)
            ScCountCard(
              row: r,
              selected: r['id'] == _selId,
              isEnglish: e,
              onTap: () => _open(r['id'] as int),
              extra: [
                r['warehouse_code'],
                if (r['status'] == 'Posted')
                  (r['counted_count'] ?? 0) >= (r['line_count'] ?? 0)
                      ? (e ? 'all counted' : 'นับครบ')
                      : '${e ? 'counted' : 'นับแล้ว'} ${(r['line_count'] ?? 0) == 0 ? 0 : ((r['counted_count'] as num) * 100 ~/ (r['line_count'] as num))}%',
                '${e ? 'variance' : 'ผลต่าง'} ${scSigned(scNum(r['variance_value']))}',
              ].join(' · '),
            ),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 320,
      barActions: [
        IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: e ? 'Refresh' : 'รีเฟรช',
            onPressed: () {
              _load();
              _reload();
            }),
      ],
      list: _list(e),
      detail: _detail(e),
    );
  }
}
