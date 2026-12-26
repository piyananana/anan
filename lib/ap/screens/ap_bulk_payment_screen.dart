// lib/ap/screens/ap_bulk_payment_screen.dart — จ่ายชำระทีละหลายราย แบบ IM design B (user 2026-12-02, project_ap_redesign_parts ส่วนที่ 2)
//   ซ้าย: ชุดจ่าย (ค้นหา กรองสถานะ) · ขวา: สร้างชุดใหม่ = หน้าเลือกใบตั้งหนี้ (ตัวกรองผู้ขายมาตรฐาน + ครบกำหนดไม่เกิน,
//   จัดกลุ่มตามผู้ขาย ติ๊กทั้งผู้ขาย แก้ยอดจ่ายได้) / ชุดเดิม = รายละเอียด + แท็บ รายการ / การอนุมัติ / รายการบัญชี
//   ใบที่อยู่ในใบขออนุมัติจ่ายหรือชุดจ่ายอื่นที่ยังไม่จ่ายแสดงป้ายและเลือกไม่ได้ (backend กันซ้ำทั้งสองทาง — utils/apPayGuard.js)
//   ขั้นตอนเดิม: สร้างชุด → ส่งขออนุมัติทันที → อนุมัติ → จ่าย (ดูรายการบัญชีก่อนยืนยัน) · ถอยเป็นร่าง / ลบร่าง
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:provider/provider.dart';
import '../../cm/services/cm_period_service.dart';
import '../../config/app_config.dart';
import '../../gl/widgets/gl_journal_preview.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_doc_approval.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_doc_approval_panel.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/ap_report_kit.dart';

class ApBulkPaymentScreen extends StatefulWidget {
  const ApBulkPaymentScreen({super.key});
  @override
  State<ApBulkPaymentScreen> createState() => _ApBulkPaymentScreenState();
}

class _ApBulkPaymentScreenState extends State<ApBulkPaymentScreen> with ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  // รายการชุดจ่าย
  final _search = TextEditingController();
  String _filter = 'all';
  List<Map<String, dynamic>> _batches = [];
  bool _loadingList = true, _busy = false;

  // ชุดที่เลือก
  int? _selId;
  Map<String, dynamic>? _b;
  int _tab = 0;
  List<GlJournalLine>? _journal;
  String? _journalErr;

  // สร้างชุดใหม่
  bool _creating = false;
  final _f = ApFilter();
  DateTime _payDate = DateTime.now();
  DateTime? _dueTo = DateTime.now().add(const Duration(days: 7));
  int? _bankId;
  String _method = 'TRANSFER';
  List<Map<String, dynamic>> _bankAccounts = [];
  List<Map<String, dynamic>> _invoices = [];
  final Map<int, TextEditingController> _amt = {}; // ใบที่เลือก → ยอดจ่าย
  bool _loadingInv = false, _searched = false;
  final Set<String> _collapsed = {};

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _search.dispose();
    _f.dispose();
    for (final c in _amt.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<Map<String, String>> _headers() async => {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};

  String _errMsg(String body) {
    try {
      final m = json.decode(body) as Map<String, dynamic>;
      return (m['message'] ?? m['error'] ?? body).toString();
    } catch (_) {
      return body;
    }
  }

  void _snack(String m, {bool err = false}) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m.replaceFirst('Exception: ', '')), backgroundColor: err ? Colors.red : ImKit.ok));
  }

  Future<void> _init() async {
    try {
      await ApFilter.loadLookups();
      final r = await http.get(Uri.parse('${AppConfig.apiCm}/cm_bank_account'), headers: await _headers());
      if (r.statusCode == 200) _bankAccounts = (json.decode(r.body) as List).cast<Map<String, dynamic>>();
    } catch (_) {}
    await _loadBatches();
  }

  Future<void> _loadBatches() async {
    setState(() => _loadingList = true);
    try {
      final r = await http.get(Uri.parse('${AppConfig.apiAp}/ap_bulk_payment/batches'), headers: await _headers());
      if (r.statusCode == 200) _batches = (json.decode(r.body) as List).cast<Map<String, dynamic>>();
    } catch (e) {
      _snack('$e', err: true);
    }
    if (mounted) setState(() => _loadingList = false);
  }

  String get _base => '${AppConfig.apiAp}/ap_bulk_payment/batches/$_selId';

  Future<void> _open(int id) async {
    setState(() {
      _selId = id;
      _creating = false;
      _b = null;
      _tab = 0;
      _journal = null;
      _journalErr = null;
    });
    kScrollTop();
    try {
      final r = await http.get(Uri.parse(_base), headers: await _headers());
      if (r.statusCode == 200 && mounted && _selId == id) setState(() => _b = json.decode(r.body) as Map<String, dynamic>);
    } catch (e) {
      _snack('$e', err: true);
    }
  }

  Future<void> _loadJournal() async {
    setState(() {
      _journal = null;
      _journalErr = null;
    });
    try {
      final r = await http.post(Uri.parse('$_base/preview'), headers: await _headers());
      if (r.statusCode != 200) throw Exception(_errMsg(r.body));
      final j = GlJournalLine.listFromJson((json.decode(r.body) as Map<String, dynamic>)['journal']);
      if (mounted) setState(() => _journal = j);
    } catch (e) {
      if (mounted) setState(() => _journalErr = '$e'.replaceFirst('Exception: ', ''));
    }
  }

  // ── การทำงานกับชุดที่เลือก ──
  Future<void> _send(String method, String path, [Map<String, dynamic>? body]) async {
    final uri = Uri.parse(path.isEmpty ? _base : '$_base/$path');
    final payload = json.encode(body ?? {});
    final r = method == 'DELETE' ? await http.delete(uri, headers: await _headers(), body: payload) : await http.put(uri, headers: await _headers(), body: payload);
    if (r.statusCode != 200) throw Exception(_errMsg(r.body));
  }

  Future<void> _run(Future<void> Function() f, String ok, {bool reopen = true}) async {
    setState(() => _busy = true);
    try {
      await f();
      _snack(ok);
      await _loadBatches();
      if (reopen && _selId != null && _batches.any((b) => b['id'] == _selId)) {
        await _open(_selId!);
      } else if (mounted) {
        setState(() => _selId = null);
      }
    } catch (e) {
      _snack('$e', err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String msg) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(title: Text(title), content: Text(msg), actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_isEnglish ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(_isEnglish ? 'Confirm' : 'ยืนยัน')),
        ]),
      ) ==
      true;

  Future<void> _reverse() async {
    final e = _isEnglish;
    final why = await showDocReasonDialog(context,
        isEnglish: e,
        title: e ? 'Reverse to draft' : 'ถอยเป็นร่าง',
        message: e ? 'Pending approvals are skipped; the batch must be submitted again.' : 'ผู้อนุมัติที่ยังไม่ตัดสินจะถูกข้าม ต้องส่งขออนุมัติใหม่',
        confirmLabel: e ? 'Reverse' : 'ถอยเป็นร่าง',
        confirmColor: Colors.orange.shade800);
    if (why != null) await _run(() => _send('PUT', 'reverse', {'reason': why}), e ? 'Reversed to draft' : 'ถอยเป็นร่างแล้ว');
  }

  Future<void> _pay() async {
    final e = _isEnglish;
    final payDate = DateTime.tryParse('${_b!['payment_date'] ?? ''}');
    if (payDate != null && !await CmPeriodService.canPost(context, payDate)) return;
    if (!mounted) return;
    setState(() => _busy = true);
    List<GlJournalLine> journal;
    try {
      final r = await http.post(Uri.parse('$_base/preview'), headers: await _headers());
      if (r.statusCode != 200) throw Exception(_errMsg(r.body));
      journal = GlJournalLine.listFromJson((json.decode(r.body) as Map<String, dynamic>)['journal']);
    } catch (ex) {
      _snack('$ex', err: true);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Confirm payment ${_b!['batch_no']}' : 'ยืนยันการจ่ายชุด ${_b!['batch_no']}'),
        content: SizedBox(
          width: (MediaQuery.of(context).size.width * 0.8).clamp(320.0, 900.0),
          child: SingleChildScrollView(child: GlJournalPreview(lines: journal, isEnglish: e, note: _journalNote(e))),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Pay' : 'จ่าย')),
        ],
      ),
    );
    if (ok == true) await _run(() => _send('PUT', 'pay'), e ? 'Paid' : 'จ่ายแล้ว');
  }

  String _journalNote(bool e) => e
      ? '* AP accounts from the vendor (or the AP payment GL setup), bank account from the selected bank; deferred VAT is recognized pro rata to the amount paid'
      : '* บัญชีเจ้าหนี้จากผู้ขาย (หรือการตั้งค่าบัญชีของเอกสารจ่ายชำระ AP) บัญชีธนาคารจากบัญชีที่เลือก และรับรู้ VAT รอตัดบัญชีตามสัดส่วนที่จ่าย';

  // ── สร้างชุดใหม่ ──
  // เลิกใช้ปุ่มสร้างชุดจ่ายใหม่แล้ว (เฟส 2 การจ่ายชำระใหม่ 2026-12-25) — backend ปฏิเสธการสร้างชุดใหม่อยู่แล้ว
  // ignore: unused_element
  void _startNew() {
    setState(() {
      _creating = true;
      _selId = null;
      _b = null;
      _invoices = [];
      _searched = false;
      for (final c in _amt.values) {
        c.dispose();
      }
      _amt.clear();
    });
    kScrollTop();
  }

  Future<void> _loadInvoices() async {
    setState(() => _loadingInv = true);
    try {
      final params = {..._f.params(), if (_dueTo != null) 'due_date_to': arYmd.format(_dueTo!)};
      final r = await http.get(Uri.parse('${AppConfig.apiAp}/ap_bulk_payment/eligible').replace(queryParameters: params), headers: await _headers());
      if (r.statusCode != 200) throw Exception(_errMsg(r.body));
      final l = (json.decode(r.body) as List).cast<Map<String, dynamic>>();
      if (!mounted) return;
      setState(() {
        _invoices = l;
        _searched = true;
        _amt.removeWhere((id, c) => !l.any((x) => x['id'] == id && _free(x)));
        _collapsed.clear();
      });
    } catch (e) {
      _snack('$e', err: true);
    } finally {
      if (mounted) setState(() => _loadingInv = false);
    }
  }

  bool _free(Map<String, dynamic> x) => '${x['in_run_no'] ?? ''}'.isEmpty && '${x['in_bulk_no'] ?? ''}'.isEmpty;
  double _amtOf(int id) => double.tryParse(_amt[id]?.text.replaceAll(',', '') ?? '') ?? 0;

  void _toggle(Map<String, dynamic> x, bool on) {
    final id = x['id'] as int;
    if (on) {
      _amt[id] ??= TextEditingController(text: arNum(x['remaining_amount']).toStringAsFixed(2));
    } else {
      _amt.remove(id)?.dispose();
    }
  }

  Future<void> _create() async {
    final e = _isEnglish;
    if (_bankId == null) return _snack(e ? 'Please select a bank account' : 'กรุณาเลือกบัญชีธนาคาร', err: true);
    final items = [
      for (final x in _invoices)
        if (_amt.containsKey(x['id'])) {'ap_document_id': x['id'], 'amount': _amtOf(x['id'] as int)},
    ];
    if (items.isEmpty) return _snack(e ? 'Please select at least 1 bill' : 'กรุณาเลือกใบตั้งหนี้อย่างน้อย 1 ใบ', err: true);
    final over = _invoices.where((x) => _amt.containsKey(x['id']) && (_amtOf(x['id'] as int) <= 0 || _amtOf(x['id'] as int) > arNum(x['remaining_amount']) + 0.005));
    if (over.isNotEmpty) return _snack(e ? 'Amount must be > 0 and not over the outstanding balance (${over.first['doc_no']})' : 'ยอดจ่ายต้องมากกว่า 0 และไม่เกินยอดค้าง (${over.first['doc_no']})', err: true);
    if (!await CmPeriodService.canPost(context, _payDate)) return;
    if (!mounted) return;
    final body = json.encode({'bank_account_id': _bankId, 'payment_date': arYmd.format(_payDate), 'payment_method': _method, 'items': items});
    setState(() => _busy = true);
    List<GlJournalLine> journal;
    try {
      final r = await http.post(Uri.parse('${AppConfig.apiAp}/ap_bulk_payment/preview'), headers: await _headers(), body: body);
      if (r.statusCode != 200) throw Exception(_errMsg(r.body));
      journal = GlJournalLine.listFromJson((json.decode(r.body) as Map<String, dynamic>)['journal']);
    } catch (ex) {
      _snack('$ex', err: true);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final total = items.fold(0.0, (s, x) => s + (x['amount'] as double));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Create batch and request approval' : 'สร้างชุดจ่ายและส่งขออนุมัติ'),
        content: SizedBox(
          width: (MediaQuery.of(context).size.width * 0.8).clamp(320.0, 900.0),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e ? '${items.length} bills · ${arMoney.format(total)} ${ApFilter.baseCurrency} · pay on ${arDmy.format(_payDate)}' : '${items.length} ใบ · ${arMoney.format(total)} ${ApFilter.baseCurrency} · จ่ายวันที่ ${arDmy.format(_payDate)}'),
              Text(e ? 'The batch is paid only after it is approved.' : 'ระบบจะจ่ายได้หลังชุดได้รับอนุมัติแล้วเท่านั้น', style: TextStyle(fontSize: 12, color: Colors.orange[800])),
              const SizedBox(height: 12),
              GlJournalPreview(lines: journal, isEnglish: e, note: _journalNote(e)),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Confirm' : 'ยืนยัน')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final menuId = MenuScope.of(context)?.id;
    setState(() => _busy = true);
    try {
      final r = await http.post(Uri.parse('${AppConfig.apiAp}/ap_bulk_payment/batches'), headers: await _headers(), body: body);
      if (r.statusCode != 201) throw Exception(_errMsg(r.body));
      final created = json.decode(r.body) as Map<String, dynamic>;
      // ส่งขออนุมัติต่อทันที — ถ้าไม่ผ่าน ชุดยังอยู่เป็นร่างให้แก้แล้วส่งใหม่
      final s = await http.put(Uri.parse('${AppConfig.apiAp}/ap_bulk_payment/batches/${created['id']}/submit'), headers: await _headers(), body: json.encode({'menu_id': menuId}));
      await _loadBatches();
      await _open(created['id'] as int);
      s.statusCode == 200
          ? _snack(e ? 'Batch ${created['batch_no']} created and submitted for approval' : 'สร้างชุด ${created['batch_no']} และส่งขออนุมัติแล้ว')
          : _snack(e ? 'Batch ${created['batch_no']} saved as draft but could not be submitted: ${_errMsg(s.body)}' : 'บันทึกชุด ${created['batch_no']} เป็นร่างแล้ว แต่ส่งขออนุมัติไม่ได้: ${_errMsg(s.body)}', err: true);
    } catch (ex) {
      _snack('$ex', err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── ป้าย ──
  String _stName(String s, bool e) =>
      e ? s : (const {'Draft': 'ร่าง', 'Submitted': 'รออนุมัติ', 'Approved': 'อนุมัติแล้ว', 'Paid': 'จ่ายแล้ว', 'Deleted': 'ลบแล้ว'}[s] ?? s);
  Widget _stChip(String s, bool e) => switch (s) {
        'Paid' => ImKit.chip(_stName(s, e), ImKit.okSoft, ImKit.ok),
        'Approved' => ImKit.chip(_stName(s, e), ImKit.blueSoft, ImKit.blue),
        'Submitted' => ImKit.chip(_stName(s, e), ImKit.goldSoft, ImKit.amber),
        'Draft' => ImKit.chip(_stName(s, e), const Color(0xFFEEF1F4), ImKit.ink2),
        _ => ImKit.chip(_stName(s, e), ImKit.redSoft, ImKit.red),
      };
  String _vName(Map<String, dynamic> x) => _isEnglish && '${x['vendor_name_en'] ?? ''}'.trim().isNotEmpty ? '${x['vendor_name_en']}' : '${x['vendor_name_th'] ?? ''}';
  String _bankName(Map<String, dynamic> b) =>
      '${b['bank_account_code'] ?? ''} ${(_isEnglish && '${b['bank_account_name_en'] ?? ''}'.isNotEmpty ? b['bank_account_name_en'] : b['bank_account_name_th']) ?? ''}'.trim();
  String _methodName(String m, bool e) => switch (m) {
        'CHECK' => e ? 'Cheque' : 'เช็ค',
        'CASH' => e ? 'Cash' : 'เงินสด',
        _ => e ? 'Transfer' : 'โอนเงิน',
      };

  Widget _list(bool e) {
    final q = _search.text.trim().toLowerCase();
    final l = _batches.where((b) => (_filter == 'all' || b['status'] == _filter) && (q.isEmpty || '${b['batch_no']} ${b['description'] ?? ''}'.toLowerCase().contains(q))).toList();
    int n(String s) => _batches.where((b) => b['status'] == s).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search batch no.' : 'ค้นหาเลขที่ชุด',
        onSearch: (_) => setState(() {}),
        filters: [
          ImMasterFilterChip(label: '${e ? 'All' : 'ทั้งหมด'} ${_batches.length}', on: _filter == 'all', onTap: () => setState(() => _filter = 'all')),
          for (final s in const ['Draft', 'Submitted', 'Approved', 'Paid'])
            if (n(s) > 0) ImMasterFilterChip(label: '${_stName(s, e)} ${n(s)}', on: _filter == s, onTap: () => setState(() => _filter = s)),
        ],
        countText: e ? '${l.length} batches' : '${l.length} ชุด',
      ),
      Expanded(
        child: _loadingList
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                if (_creating) ImMasterListCard(code: e ? 'New batch (not saved)' : 'สร้างชุดใหม่ (ยังไม่บันทึก)', name: e ? 'select bills on the right' : 'เลือกใบตั้งหนี้ด้านขวา', selected: true, onTap: () {}),
                for (final b in l)
                  ImMasterListCard(
                    code: '${b['batch_no'] ?? ''}',
                    chips: [_stChip('${b['status']}', e)],
                    name: '${arDate(b['payment_date'])} · ${_methodName('${b['payment_method'] ?? ''}', e)} · ${b['bank_account_code'] ?? ''}',
                    meta: TextSpan(text: e ? '${b['item_count'] ?? 0} bills · ${arMoney.format(arNum(b['total_amount_lc']))}' : '${b['item_count'] ?? 0} ใบ · ${arMoney.format(arNum(b['total_amount_lc']))}'),
                    selected: !_creating && _selId == b['id'],
                    active: b['status'] != 'Deleted',
                    onTap: () => _open(b['id'] as int),
                  ),
              ]),
      ),
    ]);
  }

  // ── หน้าเลือกใบตั้งหนี้ ──
  Widget _newPage(bool e) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final x in _invoices) {
      groups.putIfAbsent('${x['vendor_code']}', () => []).add(x);
    }
    final selDocs = _invoices.where((x) => _amt.containsKey(x['id'])).toList();
    final total = selDocs.fold(0.0, (s, x) => s + _amtOf(x['id'] as int));
    final vendors = {for (final x in selDocs) x['vendor_code']}.length;
    final blocked = _invoices.where((x) => !_free(x)).length;
    final noBank = {for (final x in selDocs) if (x['has_bank_account'] == false) x['vendor_code']};
    final partial = selDocs.where((x) => _amtOf(x['id'] as int) < arNum(x['remaining_amount']) - 0.005).length;
    final rows = <List<Widget>>[];
    final taps = <VoidCallback?>[];
    final colors = <Color?>[];
    for (final g in groups.entries) {
      final f = g.value.first;
      final free = g.value.where(_free).toList();
      final allOn = free.isNotEmpty && free.every((x) => _amt.containsKey(x['id']));
      final col = _collapsed.contains(g.key);
      rows.add([
        Row(mainAxisSize: MainAxisSize.min, children: [
          Checkbox(
              value: allOn,
              onChanged: free.isEmpty
                  ? null
                  : (v) => setState(() {
                        for (final x in free) {
                          _toggle(x, v == true);
                        }
                      })),
          Icon(col ? Icons.chevron_right : Icons.expand_more, size: 16, color: ImKit.ink3),
          Flexible(child: kCell('${g.key}  ${_vName(f)}  (${g.value.length})', bold: true)),
          if (f['has_bank_account'] == false && _method == 'TRANSFER') ...[const SizedBox(width: 6), ImKit.chip(e ? 'no bank account' : 'ไม่มีบัญชีธนาคาร', ImKit.redSoft, ImKit.red)],
        ]),
        kCell(''),
        kCell(arMoney.format(g.value.fold(0.0, (s, x) => s + arNum(x['remaining_amount']))), mono: true, bold: true),
        kCell(arMoney.format(g.value.where((x) => _amt.containsKey(x['id'])).fold(0.0, (s, x) => s + _amtOf(x['id'] as int))), mono: true, bold: true),
        kCell(''),
      ]);
      taps.add(() => setState(() => col ? _collapsed.remove(g.key) : _collapsed.add(g.key)));
      colors.add(const Color(0xFFF3F5F6));
      if (col) continue;
      for (final x in g.value) {
        final id = x['id'] as int;
        final on = _amt.containsKey(id);
        final ref = '${x['in_run_no'] ?? x['in_bulk_no'] ?? ''}';
        final over = DateTime.tryParse('${x['due_date'] ?? ''}')?.isBefore(DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day)) ?? false;
        rows.add([
          Padding(
            padding: const EdgeInsets.only(left: 22),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Checkbox(value: on, onChanged: ref.isNotEmpty ? null : (v) => setState(() => _toggle(x, v == true))),
              Flexible(child: kCell('${x['doc_no'] ?? ''}${'${x['currency_code'] ?? ''}' != ApFilter.baseCurrency && '${x['currency_code'] ?? ''}'.isNotEmpty ? '  ${x['currency_code']}' : ''}')),
            ]),
          ),
          Row(mainAxisSize: MainAxisSize.min, children: [kCell(arDate(x['due_date'])), if (over) ...[const SizedBox(width: 4), ImKit.chip(e ? 'overdue' : 'เกิน', ImKit.redSoft, ImKit.red)]]),
          kCell(arMoney.format(arNum(x['remaining_amount'])), mono: true),
          on
              ? SizedBox(
                  width: 130,
                  child: TextField(
                    controller: _amt[id],
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 12.5),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 7)),
                  ),
                )
              : kCell(''),
          ref.isNotEmpty
              ? ImKit.chip(e ? 'in $ref' : 'อยู่ใน $ref', ImKit.goldSoft, ImKit.amber)
              : (on && _amtOf(id) < arNum(x['remaining_amount']) - 0.005 ? ImKit.chip(e ? 'partial' : 'บางส่วน', ImKit.goldSoft, ImKit.amber) : kCell('')),
        ]);
        taps.add(null);
        colors.add(on ? kTheme.soft : null);
      }
    }
    final canCreate = MenuScope.of(context)?.canCreate ?? true;
    return kPage(
      header: kHeaderBar(
        title: e ? 'New payment batch' : 'สร้างชุดจ่ายใหม่',
        badges: [Text(e ? '${selDocs.length} bills · $vendors vendors' : 'เลือก ${selDocs.length} ใบ · $vendors ผู้ขาย', style: const TextStyle(color: Colors.white, fontSize: 12))],
        acts: [
          DocBarAction(e ? 'Cancel' : 'ยกเลิก', () => setState(() => _creating = false), fg: kInk),
          DocBarAction(e ? 'Create and request approval' : 'สร้างชุดจ่ายและส่งขออนุมัติ', _busy || selDocs.isEmpty || !canCreate ? null : _create,
              fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
        ],
        busy: _busy,
      ),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kCard(
          title: e ? 'Payment' : 'การจ่าย',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            kRow([
              kDate(e ? 'Payment date *' : 'วันที่จ่าย *', _payDate, (d) => setState(() => _payDate = d ?? _payDate)),
              DropdownButtonFormField<int>(
                value: _bankAccounts.any((b) => b['id'] == _bankId) ? _bankId : null,
                isExpanded: true,
                decoration: kDec(e ? 'Bank account *' : 'บัญชีธนาคาร *'),
                items: [
                  for (final b in _bankAccounts)
                    DropdownMenuItem(
                        value: b['id'] as int,
                        child: Text('${b['account_code'] ?? ''} ${(e && '${b['account_name_en'] ?? ''}'.isNotEmpty ? b['account_name_en'] : b['account_name_th']) ?? ''}', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _bankId = v),
              ),
              DropdownButtonFormField<String>(
                value: _method,
                isExpanded: true,
                decoration: kDec(e ? 'Method' : 'วิธีจ่าย'),
                items: [for (final m in const ['TRANSFER', 'CHECK', 'CASH']) DropdownMenuItem(value: m, child: Text(_methodName(m, e)))],
                onChanged: (v) => setState(() => _method = v ?? _method),
              ),
              kDate(e ? 'Due on/before' : 'ครบกำหนดไม่เกิน', _dueTo, (d) => setState(() => _dueTo = d)),
            ]),
          ]),
        ),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: ApFilterCard(filter: _f, no: 1, isEnglish: e, onChanged: () => setState(() {}))),
          const SizedBox(width: 12),
          FilledButton.icon(onPressed: _loadingInv ? null : _loadInvoices, icon: const Icon(Icons.search, size: 16), label: Text(e ? 'Find bills' : 'ค้นหาใบตั้งหนี้')),
        ]),
        if (_searched) ...[
          const SizedBox(height: 12),
          kKpis([
            ImKpi(e ? 'Selected' : 'ใบที่เลือก', '${selDocs.length} / ${_invoices.length - blocked}', e ? '$vendors vendors' : '$vendors ผู้ขาย'),
            ImKpi(e ? 'Amount to pay' : 'ยอดจ่าย', arMoney.format(total), partial > 0 ? (e ? '$partial partial' : 'จ่ายบางส่วน $partial ใบ') : ApFilter.baseCurrency),
            ImKpi(e ? 'Already in a run / batch' : 'อยู่ในใบขออนุมัติจ่าย/ชุดอื่นแล้ว', '$blocked', e ? 'cannot be selected again' : 'เลือกซ้ำไม่ได้'),
            if (_method == 'TRANSFER') ImKpi(e ? 'No bank account' : 'ไม่มีบัญชีธนาคาร', '${noBank.length}', e ? 'selected vendors · cannot transfer' : 'ผู้ขายที่เลือก · โอนไม่ได้', warn: noBank.isNotEmpty),
          ]),
        ],
      ]),
      sections: !_searched
          ? const []
          : [
              (0, '', kCard(
                title: e ? 'Bills due' : 'ใบตั้งหนี้ที่ถึงกำหนด',
                count: e ? 'Tick a vendor row to select all its bills · amounts can be edited' : 'ติ๊กหัวกลุ่ม = ทั้งผู้ขาย · แก้ยอดจ่ายได้',
                padding: EdgeInsets.zero,
                child: _loadingInv
                    ? const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
                    : kTable([
                        KCol(e ? 'Vendor / bill' : 'ผู้ขาย / ใบตั้งหนี้', 7),
                        KCol(e ? 'Due' : 'ครบกำหนด', 3),
                        KCol(e ? 'Outstanding' : 'คงค้าง', 3, num: true),
                        KCol(e ? 'Amount to pay' : 'ยอดจ่าย', 3, num: true),
                        KCol(e ? 'Note' : 'หมายเหตุ', 3),
                      ], rows, onTap: taps, rowColors: colors, minWidth: 980, rowMinHeight: 40, empty: e ? 'No bills due' : 'ไม่มีใบตั้งหนี้ที่ถึงกำหนด'),
              )),
            ],
    );
  }

  // ── ชุดที่เลือก ──
  Widget _viewPage(bool e) {
    final b = _b;
    if (b == null) return const Center(child: CircularProgressIndicator());
    final status = '${b['status']}';
    final menu = MenuScope.of(context);
    final items = (b['items'] as List? ?? const []).cast<Map<String, dynamic>>();
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final x in items) {
      groups.putIfAbsent('${x['vendor_code']}', () => []).add(x);
    }
    final rows = <List<Widget>>[];
    final colors = <Color?>[];
    for (final g in groups.entries) {
      rows.add([
        kCell('${g.key}  ${_vName(g.value.first)}  (${g.value.length})', bold: true),
        kCell(''),
        kCell(arMoney.format(g.value.fold(0.0, (s, x) => s + arNum(x['amount_lc']))), mono: true, bold: true),
      ]);
      colors.add(const Color(0xFFF3F5F6));
      for (final x in g.value) {
        rows.add([
          Padding(padding: const EdgeInsets.only(left: 20), child: kCell('${x['doc_no'] ?? ''}')),
          kCell(arDate(x['due_date'])),
          kCell(arMoney.format(arNum(x['amount_lc'])), mono: true),
        ]);
        colors.add(null);
      }
    }
    final acts = <DocBarAction>[
      if (status == 'Draft' && (menu?.canDelete ?? true))
        DocBarAction(e ? 'Delete' : 'ลบ', _busy
            ? null
            : () async {
                if (await _confirm(e ? 'Delete batch' : 'ลบชุดจ่าย', e ? 'Delete ${b['batch_no']}? Its bills become available again.' : 'ลบชุด ${b['batch_no']}? ใบตั้งหนี้ในชุดจะกลับไปเลือกจ่ายได้อีก')) {
                  await _run(() => _send('DELETE', ''), e ? 'Deleted' : 'ลบแล้ว', reopen: false);
                }
              }, fg: ImKit.red),
      if ((status == 'Submitted' || status == 'Approved') && (menu?.canDelete ?? true)) DocBarAction(e ? 'Reverse to draft' : 'ถอยเป็นร่าง', _busy ? null : _reverse, fg: kInk),
      if (status == 'Draft' && (menu?.canCreate ?? true))
        DocBarAction(e ? 'Request approval' : 'ขออนุมัติ', _busy
            ? null
            : () async {
                final menuId = menu?.id;
                if (await _confirm(e ? 'Submit for approval' : 'ส่งขออนุมัติ', e ? 'Submit ${b['batch_no']} for approval?' : 'ส่งขออนุมัติชุด ${b['batch_no']}?')) {
                  await _run(() => _send('PUT', 'submit', {'menu_id': menuId}), e ? 'Submitted for approval' : 'ส่งขออนุมัติแล้ว');
                }
              }, fg: Colors.white, bg: kInk, primary: true),
      if (status == 'Approved' && (menu?.canCreate ?? true))
        DocBarAction(e ? 'Pay' : 'จ่าย', _busy ? null : _pay, fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
    ];
    final vendors = groups.length;
    return kPage(
      header: kHeaderBar(
        code: '${b['batch_no'] ?? ''}',
        title: '${arDate(b['payment_date'])} · ${_methodName('${b['payment_method'] ?? ''}', e)}',
        badges: [_stChip(status, e), if ('${b['gl_doc_no'] ?? ''}'.isNotEmpty) Text('GL ${b['gl_doc_no']}', style: const TextStyle(color: Colors.white, fontSize: 12))],
        acts: acts,
        busy: _busy,
      ),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kKpis([
          ImKpi(e ? 'Total' : 'ยอดจ่ายรวม', arMoney.format(arNum(b['total_amount_lc'])), e ? '$vendors vendors · ${items.length} bills' : '$vendors ผู้ขาย · ${items.length} ใบ'),
          ImKpi(e ? 'Paid from' : 'บัญชีที่จ่าย', _bankName(b), _methodName('${b['payment_method'] ?? ''}', e)),
          ImKpi(e ? 'Status' : 'สถานะ', _stName(status, e), status == 'Approved' ? (e ? 'ready to pay' : 'พร้อมจ่าย') : (status == 'Submitted' ? (e ? 'awaiting approval' : 'รออนุมัติ') : '')),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (i, t) in [(0, '${e ? 'Bills' : 'รายการ'} ${items.length}'), (1, e ? 'Approval' : 'การอนุมัติ'), if (status != 'Paid') (2, e ? 'Journal (preview)' : 'รายการบัญชี (ตัวอย่าง)')])
            ReportChip(t, _tab == i, () {
              setState(() => _tab = i);
              if (i == 2 && _journal == null) _loadJournal();
            }),
        ]),
      ]),
      sections: [
        (0, '', switch (_tab) {
          1 => kCard(
              title: e ? 'Approval' : 'การอนุมัติ',
              child: DocApprovalPanel(
                docNo: '${b['batch_no'] ?? ''}',
                approvals: DocApprovalStep.listFromJson(b['approvals']),
                approvalMode: b['approval_mode'],
                awaiting: status == 'Submitted',
                onApprove: (r) => _send('PUT', 'approve', {'remarks': r}),
                onReject: (r) => _send('PUT', 'reject', {'remarks': r}),
                onDone: () async {
                  await _loadBatches();
                  await _open(_selId!);
                },
              )),
          2 => kCard(
              title: e ? 'Journal' : 'รายการบัญชี',
              child: _journalErr != null
                  ? kNote(_journalErr!, color: ImKit.red)
                  : (_journal == null ? const Center(child: CircularProgressIndicator()) : GlJournalPreview(lines: _journal!, isEnglish: e, note: _journalNote(e)))),
          _ => kCard(
              title: e ? 'Bills' : 'ใบตั้งหนี้ที่จ่าย',
              padding: EdgeInsets.zero,
              child: kTable([
                KCol(e ? 'Vendor / bill' : 'ผู้ขาย / ใบตั้งหนี้', 7),
                KCol(e ? 'Due' : 'ครบกำหนด', 3),
                KCol(e ? 'Amount' : 'ยอดจ่าย', 3, num: true),
              ], rows, rowColors: colors, minWidth: 640, empty: e ? 'No bills' : 'ไม่มีรายการ')),
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    final e = _isEnglish;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 300,
      barActions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: _busy ? null : _loadBatches),
        // เลิกสร้างชุดจ่ายใหม่ — ยุบเข้าใบขออนุมัติจ่าย (เฟส 2 การจ่ายชำระใหม่ 2026-12-25); ชุดเดิมดำเนินการต่อ/ดูย้อนหลังได้
        ImKit.barButton(context, e ? 'Use Payment Run' : 'ไปข้อมูลขออนุมัติจ่าย', Icons.open_in_new,
            () => ImKit.openMenu(context, 'ApPaymentRunScreen', 'ข้อมูลขออนุมัติจ่าย', 'Payment Approval Information', e), primary: true),
      ],
      list: _list(e),
      detail: _creating
          ? _newPage(e)
          : _selId == null
              ? kPlaceholder(Icons.payments_outlined,
                  e
                      ? 'New batches are no longer created here. Use Payment Run (it handles withholding tax and deposits). Existing batches can still be approved, paid, reversed and viewed.'
                      : 'เลิกสร้างชุดจ่ายใหม่แล้ว ให้ใช้เมนู "ข้อมูลขออนุมัติจ่าย" แทน (รองรับหัก ณ ที่จ่ายและหักมัดจำ) ชุดจ่ายเดิมยังอนุมัติ จ่าย ถอย และดูย้อนหลังได้')
              : _viewPage(e),
    );
  }
}
