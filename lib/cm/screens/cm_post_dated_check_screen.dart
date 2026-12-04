// lib/cm/screens/cm_post_dated_check_screen.dart — เช็คลงวันที่ล่วงหน้า แบบ B ของ IM (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 2)
//   ซ้าย: การ์ดเช็คพร้อมป้ายกำหนด (อีก N วัน / เลยกำหนด) กรองรับ/จ่าย + หลายสถานะ
//   ขวา: ตัวเลขสรุป (ถือไว้ ถึงกำหนดใน 7 วัน เลยกำหนดยังไม่นำฝาก นำฝากรอเคลียร์ เช็คคืนเดือนนี้) + ขั้นสถานะ + ข้อมูลเช็ค + ประวัติ
//   ใหม่: นำฝากหลายใบ (POST /cm_post_dated_check/bulk_deposit), เลือกสกุลเงิน, ธนาคารผู้สั่งจ่าย, เอกสารรับชำระที่ผูก,
//         รับเช็คใหม่แทนเมื่อเช็คคืน (POST /:id/replace — ใบเดิมเก็บเลขเช็คใหม่, ถอยสถานะใบเดิมไม่ได้จนกว่าจะยกเลิกใบใหม่)
//   ทะเบียนนี้ไม่มีรายการบัญชี (สถานะอย่างเดียว) — ถอยสถานะ/ยกเลิก/ลบ ต้องมีเหตุผล บันทึกที่ sa_document_reverse_log
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../cd/models/cd_bank.dart';
import '../../cd/models/cd_currency.dart';
import '../../cd/services/cd_bank_service.dart';
import '../../cd/services/cd_currency_service.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../utils/date_utils.dart';
import '../models/cm_bank_account.dart';
import '../services/cm_bank_account_service.dart';
import '../services/cm_period_service.dart';

final _money = NumberFormat('#,##0.00', 'en_US');
final _dmy = DateFormat('dd/MM/yyyy');
double _num(dynamic v) => v is num ? v.toDouble() : (double.tryParse(v?.toString() ?? '') ?? 0);
DateTime get _today {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

const _kStatuses = ['Holding', 'Deposited', 'Cleared', 'Returned', 'Cancelled'];

String pdcStatusName(String s, bool e) => switch (s) {
      'Holding' => e ? 'Holding' : 'ถือไว้',
      'Deposited' => e ? 'Deposited' : 'นำฝากแล้ว',
      'Cleared' => e ? 'Cleared' : 'เคลียร์แล้ว',
      'Returned' => e ? 'Returned' : 'คืนแล้ว',
      'Cancelled' => e ? 'Cancelled' : 'ยกเลิก',
      'Deleted' => e ? 'Deleted' : 'ลบแล้ว',
      _ => s,
    };

Widget _statusChip(String s, bool e) => switch (s) {
      'Holding' => ImKit.chip(pdcStatusName(s, e), ImKit.blueSoft, ImKit.blue),
      'Deposited' => ImKit.chip(pdcStatusName(s, e), ImKit.goldSoft, ImKit.amber),
      'Cleared' => ImKit.chip(pdcStatusName(s, e), ImKit.okSoft, ImKit.ok),
      'Returned' => ImKit.chip(pdcStatusName(s, e), ImKit.purSoft, ImKit.pur),
      _ => ImKit.chip(pdcStatusName(s, e), ImKit.ro, ImKit.ink2),
    };

class CmPostDatedCheckScreen extends StatefulWidget {
  const CmPostDatedCheckScreen({super.key});
  @override
  State<CmPostDatedCheckScreen> createState() => _CmPostDatedCheckScreenState();
}

enum _Mode { none, view, edit, add }

class _CmPostDatedCheckScreenState extends State<CmPostDatedCheckScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => _mode == _Mode.view || _mode == _Mode.none;

  // รายการ
  final _search = TextEditingController();
  String _dir = ''; // '' = ทั้งหมด / RECEIVED / ISSUED
  final Set<String> _statuses = {'Holding', 'Deposited'};
  String? _due; // null / week / overdue / returnedMonth — กรองจากตัวเลขสรุป
  List<Map<String, dynamic>> _all = [];
  bool _loading = false;

  // ข้อมูลอ้างอิง
  List<CmBankAccount> _accounts = [];
  List<Bank> _banks = [];
  List<Currency> _currencies = [];

  // รายละเอียด
  _Mode _mode = _Mode.none;
  Map<String, dynamic>? _sel;
  bool _busy = false;
  String _fDir = 'RECEIVED';
  DateTime? _fDate = DateTime.now();
  int? _fBankId;
  int? _fOurId;
  String _fCur = CurrencyService.baseCode;
  final _noCtrl = TextEditingController();
  final _payeeCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _snapshot = '';

  @override
  void initState() {
    super.initState();
    _loadRefs();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_search, _noCtrl, _payeeCtrl, _amountCtrl, _notesCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  // ─── API ─────────────────────────────────────────────────────────────────
  Future<dynamic> _api(String method, String path, [Map<String, dynamic>? body]) async {
    final h = {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};
    final uri = Uri.parse('${AppConfig.apiCm}/$path');
    final b = body == null ? null : json.encode(body);
    final r = switch (method) {
      'POST' => await http.post(uri, headers: h, body: b),
      'PUT' => await http.put(uri, headers: h, body: b),
      'DELETE' => await http.delete(uri, headers: h, body: b),
      _ => await http.get(uri, headers: h),
    };
    final d = r.body.isEmpty ? null : json.decode(r.body);
    if (r.statusCode >= 200 && r.statusCode < 300) return d;
    throw (d is Map ? d['error']?.toString() : null) ?? r.body;
  }

  Future<void> _loadRefs() async {
    try {
      final a = await CmBankAccountService().fetchRows();
      if (mounted) setState(() => _accounts = a.where((x) => x.cmType == 'BANK').toList()..sort((x, y) => x.accountCode.compareTo(y.accountCode)));
    } catch (_) {}
    try {
      final b = await BankService().fetchActiveRows();
      if (mounted) setState(() => _banks = b);
    } catch (_) {}
    try {
      final c = await CurrencyService().fetchActiveRows();
      if (mounted) setState(() => _currencies = c);
    } catch (_) {}
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final d = await _api('GET', 'cm_post_dated_check');
      if (mounted) setState(() => _all = [for (final x in (d as List? ?? const [])) Map<String, dynamic>.from(x as Map)]);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(int id) async {
    try {
      final d = await _api('GET', 'cm_post_dated_check/$id');
      if (!mounted) return;
      setState(() {
        _sel = Map<String, dynamic>.from(d as Map);
        _mode = _Mode.view;
      });
      _apply(_sel);
      kScrollTop();
    } catch (ex) {
      _err('$ex');
    }
  }

  void _ok(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: Colors.green.shade700));
  }

  void _err(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m.replaceFirst('Exception: ', '')), backgroundColor: Colors.red.shade700));
  }

  // ─── ฟอร์ม ───────────────────────────────────────────────────────────────
  void _apply(Map<String, dynamic>? r) {
    _fDir = '${r?['direction'] ?? 'RECEIVED'}';
    _fDate = parseLocalDateNullable(r?['check_date']) ?? DateTime.now();
    _fBankId = r?['bank_id'] as int?;
    _fOurId = r?['our_bank_account_id'] as int?;
    _fCur = '${r?['currency_code'] ?? CurrencyService.baseCode}';
    _noCtrl.text = '${r?['check_no'] ?? ''}';
    _payeeCtrl.text = '${r?['payee_payer_name'] ?? ''}';
    _amountCtrl.text = r == null ? '' : _money.format(_num(r['amount']));
    _notesCtrl.text = '${r?['notes'] ?? ''}';
    _snapshot = _fp();
  }

  String _fp() => [_fDir, _fDate, _fBankId, _fOurId, _fCur, _noCtrl.text, _payeeCtrl.text, _amountCtrl.text, _notesCtrl.text].join('|');
  bool get _dirty => (_mode == _Mode.add || _mode == _Mode.edit) && _fp() != _snapshot;

  Future<bool> _leave() async => !_dirty || await confirmDiscardChanges(context, _isEnglish);

  Future<void> _onTap(Map<String, dynamic> r) async {
    if (_sel?['id'] == r['id'] && _mode == _Mode.view) return;
    if (!await _leave()) return;
    _open(r['id'] as int);
  }

  Future<void> _onAdd() async {
    if (!await _leave()) return;
    setState(() {
      _sel = null;
      _mode = _Mode.add;
    });
    _apply(null);
    if (_dir.isNotEmpty) _fDir = _dir;
    _snapshot = _fp();
    kScrollTop();
  }

  Future<void> _onCancel() async {
    if (!await _leave()) return;
    if (_mode == _Mode.add) {
      setState(() => _mode = _Mode.none);
    } else {
      setState(() => _mode = _Mode.view);
      _apply(_sel);
    }
  }

  Future<void> _onClose() async {
    if (!await _leave()) return;
    setState(() {
      _sel = null;
      _mode = _Mode.none;
    });
  }

  Future<void> _save() async {
    final e = _isEnglish;
    final amount = double.tryParse(_amountCtrl.text.replaceAll(',', '').trim()) ?? 0;
    String? err;
    if (_noCtrl.text.trim().isEmpty) err = e ? 'Please enter the cheque number' : 'กรุณากรอกเลขที่เช็ค';
    if (_fDate == null) err ??= e ? 'Please enter the cheque date' : 'กรุณาระบุวันที่บนเช็ค';
    if (amount <= 0) err ??= e ? 'Please enter the amount' : 'กรุณาระบุจำนวนเงิน';
    if (_fOurId == null) err ??= e ? 'Please select our bank account' : 'กรุณาเลือกบัญชีธนาคารของเรา';
    if (err != null) return _err(err);
    if (_mode == _Mode.add && !await CmPeriodService.canPost(context, _fDate!)) return;
    setState(() => _busy = true);
    try {
      final body = {
        'direction': _fDir,
        'check_no': _noCtrl.text.trim(),
        'check_date': formatLocalDate(_fDate!),
        'bank_id': _fBankId,
        'payee_payer_name': _payeeCtrl.text.trim(),
        'amount': amount,
        'currency_code': _fCur,
        'our_bank_account_id': _fOurId,
        'notes': _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      };
      final d = _mode == _Mode.add ? await _api('POST', 'cm_post_dated_check', body) : await _api('PUT', 'cm_post_dated_check/${_sel!['id']}', body);
      _ok(e ? 'Saved' : 'บันทึกแล้ว');
      _snapshot = _fp();
      await _load();
      await _open((d as Map)['id'] as int);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  // ─── การเปลี่ยนสถานะ ───────────────────────────────────────────────────────
  Future<DateTime?> _askDate(String title, String message) async {
    DateTime d = DateTime.now();
    final e = _isEnglish;
    return showDialog<DateTime>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(title),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(message),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.event, size: 18),
              label: Text('${e ? 'Date' : 'วันที่'} ${_dmy.format(d)}'),
              onPressed: () async {
                final p = await showDatePicker(context: ctx, initialDate: d, firstDate: DateTime(2000), lastDate: DateTime(2100));
                if (p != null) set(() => d = p);
              },
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, d), child: Text(title)),
          ],
        ),
      ),
    );
  }

  Future<void> _step(String action) async {
    final r = _sel;
    if (r == null) return;
    final e = _isEnglish;
    final (label, dateKey) = switch (action) {
      'present' => (e ? 'Deposit' : 'นำฝาก', 'deposit_date'),
      'clear' => (e ? 'Clear' : 'เคลียร์', 'cleared_date'),
      _ => (e ? 'Return' : 'คืนเช็ค', 'returned_date'),
    };
    final d = await _askDate(label, e ? 'Cheque ${r['check_no']}' : 'เช็คเลขที่ ${r['check_no']}');
    if (d == null) return;
    setState(() => _busy = true);
    try {
      await _api('PUT', 'cm_post_dated_check/${r['id']}/$action', {dateKey: formatLocalDate(d)});
      _ok(e ? '$label done' : '$labelแล้ว');
      await _load();
      await _open(r['id'] as int);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _withReason(String kind) async {
    final r = _sel;
    if (r == null) return;
    final e = _isEnglish;
    final to = '${r['revert_to'] ?? ''}';
    final (title, msg, path, method) = switch (kind) {
      'cancel' => (e ? 'Cancel cheque' : 'ยกเลิกเช็ค', e ? 'Cancel cheque ${r['check_no']}?' : 'ยกเลิกเช็คเลขที่ ${r['check_no']}?', 'cm_post_dated_check/${r['id']}/cancel', 'PUT'),
      'delete' => (
          e ? 'Delete cheque' : 'ลบเช็ค',
          e ? 'Cheque ${r['check_no']} is kept for audit (status Deleted).' : 'เช็คเลขที่ ${r['check_no']} จะถูกเก็บไว้เพื่อตรวจสอบ (สถานะ ลบแล้ว)',
          'cm_post_dated_check/${r['id']}',
          'DELETE'
        ),
      _ => (
          e ? 'Revert status' : 'ถอยสถานะ',
          e ? 'Cheque ${r['check_no']} goes back to "${pdcStatusName(to, e)}".' : 'เช็คเลขที่ ${r['check_no']} จะกลับเป็น "${pdcStatusName(to, e)}"',
          'cm_post_dated_check/${r['id']}/revert',
          'PUT'
        ),
    };
    final reason = await showDocReasonDialog(context,
        isEnglish: e, title: title, message: msg, confirmLabel: title, confirmColor: kind == 'revert' ? Colors.orange : Colors.red);
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      await _api(method, path, {'reason': reason});
      _ok(e ? 'Done' : 'เรียบร้อย');
      await _load();
      if (kind == 'delete') {
        setState(() {
          _sel = null;
          _mode = _Mode.none;
        });
      } else {
        await _open(r['id'] as int);
      }
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  // รับเช็คใหม่แทนเช็คที่คืน
  Future<void> _replace() async {
    final r = _sel;
    if (r == null) return;
    final e = _isEnglish;
    final no = TextEditingController();
    final amt = TextEditingController(text: _money.format(_num(r['amount'])));
    DateTime d = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(e ? 'Receive a replacement cheque' : 'รับเช็คใหม่แทน'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e ? 'Replaces returned cheque ${r['check_no']} · same payer and account' : 'แทนเช็ค ${r['check_no']} ที่คืน · ผู้สั่งจ่ายและบัญชีเดิม',
                  style: const TextStyle(color: ImKit.ink2)),
              const SizedBox(height: 12),
              TextField(controller: no, decoration: InputDecoration(labelText: e ? 'New cheque no. *' : 'เลขที่เช็คใหม่ *', border: const OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 10),
              TextField(
                  controller: amt,
                  textAlign: TextAlign.right,
                  decoration: InputDecoration(labelText: e ? 'Amount *' : 'จำนวนเงิน *', border: const OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                icon: const Icon(Icons.event, size: 18),
                label: Text('${e ? 'Cheque date' : 'วันที่บนเช็ค'} ${_dmy.format(d)}'),
                onPressed: () async {
                  final p = await showDatePicker(context: ctx, initialDate: d, firstDate: DateTime(2000), lastDate: DateTime(2100));
                  if (p != null) set(() => d = p);
                },
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Create' : 'สร้างเช็คใหม่')),
          ],
        ),
      ),
    );
    final checkNo = no.text.trim();
    final amount = double.tryParse(amt.text.replaceAll(',', '').trim()) ?? 0;
    no.dispose();
    amt.dispose();
    if (ok != true) return;
    if (checkNo.isEmpty || amount <= 0) return _err(e ? 'Please enter the cheque number and amount' : 'กรุณาระบุเลขที่เช็คและจำนวนเงิน');
    setState(() => _busy = true);
    try {
      final n = await _api('POST', 'cm_post_dated_check/${r['id']}/replace', {'check_no': checkNo, 'check_date': formatLocalDate(d), 'amount': amount});
      _ok(e ? 'Replacement cheque created' : 'สร้างเช็คใหม่แทนแล้ว');
      await _load();
      await _open((n as Map)['id'] as int);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  // นำฝากหลายใบ: เช็ครับที่ถือไว้ เลือกได้ทีละหลายใบ
  Future<void> _bulkDeposit() async {
    if (!await _leave()) return;
    final e = _isEnglish;
    final cands = _all.where((r) => r['status'] == 'Holding' && r['direction'] == 'RECEIVED').toList()
      ..sort((a, b) => '${a['check_date']}'.compareTo('${b['check_date']}'));
    if (cands.isEmpty) return _err(e ? 'No received cheques on hold' : 'ไม่มีเช็ครับที่ถือไว้');
    final sel = <int>{for (final r in cands) if (!(parseLocalDateNullable(r['check_date']) ?? _today).isAfter(_today)) r['id'] as int};
    DateTime d = DateTime.now();
    int? acc;
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final total = cands.where((r) => sel.contains(r['id'])).fold<double>(0, (s, r) => s + _num(r['amount']));
        return AlertDialog(
          title: Text(e ? 'Deposit several cheques' : 'นำฝากหลายใบ'),
          content: SizedBox(
            width: 620,
            height: 440,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.event, size: 18),
                  label: Text('${e ? 'Deposit date' : 'วันที่นำฝาก'} ${_dmy.format(d)}'),
                  onPressed: () async {
                    final p = await showDatePicker(context: ctx, initialDate: d, firstDate: DateTime(2000), lastDate: DateTime(2100));
                    if (p != null) set(() => d = p);
                  },
                ),
                SizedBox(
                  width: 300,
                  child: DropdownButtonFormField<int?>(
                    value: acc,
                    isExpanded: true,
                    isDense: true,
                    decoration: InputDecoration(labelText: e ? 'Deposit into' : 'นำฝากเข้าบัญชี', border: const OutlineInputBorder(), isDense: true),
                    items: [
                      DropdownMenuItem<int?>(value: null, child: Text(e ? 'Account on each cheque' : 'ตามบัญชีของเช็คแต่ละใบ')),
                      for (final a in _accounts) DropdownMenuItem<int?>(value: a.id, child: Text('${a.accountCode} ${a.name(e)}', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => set(() => acc = v),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              Text(e ? 'Due cheques are ticked' : 'ติ๊กเช็คที่ถึงกำหนดแล้วไว้ให้', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
              const Divider(),
              Expanded(
                child: ListView(children: [
                  for (final r in cands)
                    CheckboxListTile(
                      dense: true,
                      value: sel.contains(r['id']),
                      onChanged: (v) => set(() => v == true ? sel.add(r['id'] as int) : sel.remove(r['id'])),
                      title: Text('${r['check_no']}  ${r['payee_payer_name'] ?? ''}'),
                      subtitle: Text('${_dmy.format(parseLocalDate(r['check_date']))} · ${r['bank_short_name'] ?? ''}'),
                      secondary: Text('${_money.format(_num(r['amount']))} ${r['currency_code'] ?? ''}'),
                    ),
                ]),
              ),
              const Divider(),
              Text(e ? '${sel.length} cheques · ${_money.format(total)}' : '${sel.length} ใบ · ${_money.format(total)}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: sel.isEmpty ? null : () => Navigator.pop(ctx, true), child: Text(e ? 'Deposit ${sel.length}' : 'นำฝาก ${sel.length} ใบ')),
          ],
        );
      }),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final d2 = await _api('POST', 'cm_post_dated_check/bulk_deposit', {'ids': sel.toList(), 'deposit_date': formatLocalDate(d), 'our_bank_account_id': acc});
      _ok(e ? 'Deposited ${(d2 as Map)['count']} cheques' : 'นำฝากแล้ว ${(d2 as Map)['count']} ใบ');
      await _load();
      if (_sel != null) await _open(_sel!['id'] as int);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  // ─── ตัวช่วยแสดงผล ───────────────────────────────────────────────────────
  int? _daysTo(Map<String, dynamic> r) {
    final d = parseLocalDateNullable(r['check_date']);
    return d?.difference(_today).inDays;
  }

  bool _open2(Map<String, dynamic> r) => r['status'] == 'Holding' || r['status'] == 'Deposited';

  Widget? _dueChip(Map<String, dynamic> r, bool e) {
    if (!_open2(r)) return null;
    final n = _daysTo(r);
    if (n == null) return null;
    if (n < 0) return ImKit.chip(e ? '${-n}d overdue' : 'เลยกำหนด ${-n} วัน', ImKit.redSoft, ImKit.red);
    if (n == 0) return ImKit.chip(e ? 'Due today' : 'ครบกำหนดวันนี้', ImKit.goldSoft, ImKit.amber);
    if (n <= 7) return ImKit.chip(e ? 'in $n days' : 'อีก $n วัน', ImKit.goldSoft, ImKit.amber);
    return ImKit.chip(e ? 'in $n days' : 'อีก $n วัน', ImKit.ro, ImKit.ink2);
  }

  bool _match(Map<String, dynamic> r) {
    final q = _search.text.trim().toLowerCase();
    if (q.isNotEmpty && !'${r['check_no']} ${r['payee_payer_name'] ?? ''}'.toLowerCase().contains(q)) return false;
    if (_dir.isNotEmpty && r['direction'] != _dir) return false;
    final n = _daysTo(r) ?? 999;
    switch (_due) {
      case 'week':
        return r['status'] == 'Holding' && n >= 0 && n <= 7;
      case 'overdue':
        return r['status'] == 'Holding' && n < 0;
      case 'returned':
        final rd = parseLocalDateNullable(r['returned_date']);
        return r['status'] == 'Returned' && rd != null && rd.year == _today.year && rd.month == _today.month;
    }
    return _statuses.isEmpty || _statuses.contains(r['status']);
  }

  Widget _list(bool e) {
    final base = _all.where((r) => _dir.isEmpty || r['direction'] == _dir).toList();
    final shown = _all.where(_match).toList()..sort((a, b) => '${a['check_date']}${a['check_no']}'.compareTo('${b['check_date']}${b['check_no']}'));
    int n(String s) => base.where((r) => r['status'] == s).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search cheque no. / name' : 'ค้นหาเลขที่เช็ค / ชื่อ',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} cheque(s)' : '${shown.length} ใบ'),
        filters: [
          for (final d in const ['', 'RECEIVED', 'ISSUED'])
            ImMasterFilterChip(
                label: d.isEmpty ? (e ? 'All' : 'ทั้งหมด') : (d == 'RECEIVED' ? (e ? 'Received' : 'เช็ครับ') : (e ? 'Issued' : 'เช็คจ่าย')),
                on: _dir == d,
                onTap: () => setState(() => _dir = d)),
          const SizedBox(width: double.infinity, height: 0),
          for (final s in _kStatuses)
            ImMasterFilterChip(
                label: '${pdcStatusName(s, e)} ${n(s)}',
                on: _due == null && _statuses.contains(s),
                onTap: () => setState(() {
                      _due = null;
                      _statuses.contains(s) ? _statuses.remove(s) : _statuses.add(s);
                    })),
          if (_due != null)
            ImMasterFilterChip(
                label: '${switch (_due) { 'week' => e ? 'Due in 7 days' : 'ถึงกำหนดใน 7 วัน', 'overdue' => e ? 'Overdue' : 'เลยกำหนด', _ => e ? 'Returned this month' : 'คืนเดือนนี้' }}  x',
                on: true,
                onTap: () => setState(() => _due = null)),
        ],
      ),
      Expanded(
        child: _loading && _all.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(child: Text(e ? 'No cheques' : 'ไม่มีเช็ค', style: const TextStyle(color: ImKit.ink2))))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final r = shown[i];
                      final due = _dueChip(r, e);
                      return ImMasterListCard(
                        code: r['check_no'] ?? '',
                        chips: [
                          ImKit.chip(r['direction'] == 'RECEIVED' ? (e ? 'In' : 'รับ') : (e ? 'Out' : 'จ่าย'), ImKit.ro, ImKit.ink2),
                          if (due != null) due else _statusChip('${r['status']}', e),
                        ],
                        name: '${r['payee_payer_name'] ?? ''}',
                        meta: TextSpan(
                            text:
                                '${_dmy.format(parseLocalDate(r['check_date']))} · ${r['bank_short_name'] ?? r['our_bank_name'] ?? ''} · ${_money.format(_num(r['amount']))}${r['currency_code'] != CurrencyService.baseCode ? ' ${r['currency_code']}' : ''} · ${pdcStatusName('${r['status']}', e)}'),
                        selected: _sel?['id'] == r['id'],
                        active: r['status'] != 'Cancelled',
                        onTap: () => _onTap(r),
                      );
                    },
                  ),
      ),
    ]);
  }

  Widget _kpis(bool e) {
    final base = CurrencyService.baseCode;
    final rec = _all.where((r) => r['direction'] == 'RECEIVED' && (r['currency_code'] ?? base) == base);
    double sum(Iterable<Map<String, dynamic>> x) => x.fold(0.0, (s, r) => s + _num(r['amount']));
    final hold = rec.where((r) => r['status'] == 'Holding');
    final week = hold.where((r) => (_daysTo(r) ?? 99) >= 0 && (_daysTo(r) ?? 99) <= 7);
    final over = hold.where((r) => (_daysTo(r) ?? 0) < 0);
    final dep = rec.where((r) => r['status'] == 'Deposited');
    final ret = _all.where((r) {
      final rd = parseLocalDateNullable(r['returned_date']);
      return r['status'] == 'Returned' && rd != null && rd.year == _today.year && rd.month == _today.month;
    });
    final other = _all.where((r) => (r['currency_code'] ?? base) != base && _open2(r)).length;
    void f(String k) => setState(() => _due = _due == k ? null : k);
    return kKpis([
      ImKpi(e ? 'Received, on hold' : 'เช็ครับถือไว้', _money.format(sum(hold)),
          '${e ? '${hold.length} cheques' : '${hold.length} ใบ'}${other > 0 ? (e ? ' · +$other foreign' : ' · สกุลอื่น $other ใบ') : ''}'),
      ImKpi(e ? 'Due in 7 days' : 'ถึงกำหนดใน 7 วัน', _money.format(sum(week)), e ? '${week.length} cheques · tap to filter' : '${week.length} ใบ · กดเพื่อกรอง',
          onTap: () => f('week')),
      ImKpi(e ? 'Past due, not deposited' : 'เลยกำหนดยังไม่นำฝาก', _money.format(sum(over)), e ? '${over.length} cheques' : '${over.length} ใบ',
          warn: over.isNotEmpty, onTap: () => f('overdue')),
      ImKpi(e ? 'Deposited, not cleared' : 'นำฝากรอเคลียร์', _money.format(sum(dep)), e ? '${dep.length} cheques' : '${dep.length} ใบ', onTap: () => setState(() {
            _due = null;
            _statuses
              ..clear()
              ..add('Deposited');
          })),
      ImKpi(e ? 'Returned this month' : 'เช็คคืนเดือนนี้', '${ret.length}', _money.format(sum(ret)), warn: ret.isNotEmpty, onTap: () => f('returned')),
    ], loading: _loading);
  }

  Widget _timeline(bool e) {
    final r = _sel!;
    final st = '${r['status']}';
    DateTime? d(String k) => parseLocalDateNullable(r[k]);
    final created = DateTime.tryParse('${r['created_at'] ?? ''}')?.toLocal();
    final end = switch (st) {
      'Returned' => (e ? 'Returned' : 'คืน', d('returned_date')),
      'Cancelled' => (e ? 'Cancelled' : 'ยกเลิก', d('cancelled_date')),
      _ => (e ? 'Cleared' : 'เคลียร์', d('cleared_date')),
    };
    final steps = <(String, String, bool, bool)>[
      (r['direction'] == 'RECEIVED' ? (e ? 'Received' : 'รับเช็ค') : (e ? 'Issued' : 'ออกเช็ค'), created == null ? '' : _dmy.format(created), true, false),
      (e ? 'Holding' : 'ถือไว้', '${e ? 'due' : 'ครบกำหนด'} ${_dmy.format(parseLocalDate(r['check_date']))}', st != 'Holding', st == 'Holding'),
      (e ? 'Deposited' : 'นำฝาก', d('deposit_date') == null ? '' : _dmy.format(d('deposit_date')!), d('deposit_date') != null && st != 'Deposited', st == 'Deposited'),
      (end.$1, end.$2 == null ? '' : _dmy.format(end.$2!), false, ['Cleared', 'Returned', 'Cancelled'].contains(st)),
    ];
    Color c(bool done, bool now) => now ? (st == 'Returned' || st == 'Cancelled' ? ImKit.red : ImKit.gold) : (done ? ImKit.ok : const Color(0xFFD5DBE0));
    return kCard(
      title: e ? 'Cheque status' : 'สถานะเช็ค',
      count: e ? 'Date of each step' : 'วันที่ของแต่ละขั้น',
      child: Row(children: [
        for (var i = 0; i < steps.length; i++)
          Expanded(
            child: Column(children: [
              Row(children: [
                Expanded(child: Container(height: 2, color: i == 0 ? Colors.transparent : c(steps[i].$3 || steps[i].$4, false))),
                Container(width: 18, height: 18, decoration: BoxDecoration(color: c(steps[i].$3, steps[i].$4), shape: BoxShape.circle)),
                Expanded(child: Container(height: 2, color: i == steps.length - 1 ? Colors.transparent : c(steps[i + 1].$3 || steps[i + 1].$4, false))),
              ]),
              const SizedBox(height: 4),
              Text(steps[i].$1, style: TextStyle(fontSize: 12.5, fontWeight: steps[i].$4 ? FontWeight.w600 : FontWeight.normal)),
              Text(steps[i].$2, style: const TextStyle(fontSize: 11.5, color: ImKit.ink3), textAlign: TextAlign.center),
            ]),
          ),
      ]),
    );
  }

  Widget _form(bool e) {
    final add = _mode == _Mode.add;
    final ro = kitReadOnly;
    final r = _sel;
    final cur = {CurrencyService.baseCode, _fCur, for (final c in _currencies) c.currencyCode}.toList();
    return kCard(
      title: add ? (e ? 'New post-dated cheque' : 'เช็คลงวันที่ล่วงหน้าใบใหม่') : (e ? 'Cheque details' : 'ข้อมูลเช็ค'),
      count: add ? null : (ro ? (e ? 'Editable while on hold' : 'แก้ไขได้เมื่อสถานะ "ถือไว้"') : (e ? 'Editing' : 'กำลังแก้ไข')),
      child: kGroups([
        kGroup(1, e ? 'Cheque' : 'เช็ค', ImKit.gDoc, [
          kRow([
            kDd<String>(e ? 'Direction *' : 'ทิศทาง *', _fDir, [
              DropdownMenuItem(value: 'RECEIVED', child: Text(e ? 'Received' : 'เช็ครับ')),
              DropdownMenuItem(value: 'ISSUED', child: Text(e ? 'Issued' : 'เช็คจ่าย')),
            ], add ? (v) => setState(() => _fDir = v ?? 'RECEIVED') : null, auto: false),
            kTxt(e ? 'Cheque no. *' : 'เลขที่เช็ค *', _noCtrl, editable: add),
          ]),
          kRow([
            kDate(e ? 'Cheque date *' : 'วันที่บนเช็ค *', _fDate, add ? (d) => setState(() => _fDate = d) : null),
            kDd<int?>(e ? "Drawer's bank" : 'ธนาคารผู้สั่งจ่าย', _fBankId, [
              DropdownMenuItem<int?>(value: null, child: Text(e ? '(not specified)' : '(ไม่ระบุ)')),
              for (final b in _banks) DropdownMenuItem<int?>(value: b.id, child: Text('${b.shortName ?? b.bankCode} ${e ? b.bankNameEng : b.bankNameThai}', overflow: TextOverflow.ellipsis)),
            ], ro ? null : (v) => setState(() => _fBankId = v), auto: false),
          ]),
          kTxt(_fDir == 'RECEIVED' ? (e ? 'Drawer' : 'ผู้สั่งจ่าย') : (e ? 'Payee' : 'ผู้รับเงิน'), _payeeCtrl),
        ]),
        kGroup(2, e ? 'Amount and account' : 'จำนวนเงินและบัญชี', ImKit.gFin, [
          kRow([
            kTxt(e ? 'Amount *' : 'จำนวนเงิน *', _amountCtrl, numeric: true),
            kDd<String>(e ? 'Currency' : 'สกุลเงิน', _fCur, [for (final c in cur) DropdownMenuItem(value: c, child: Text(c))],
                ro ? null : (v) => setState(() => _fCur = v ?? CurrencyService.baseCode), auto: false),
          ], [3, 2]),
          kDd<int?>(_fDir == 'RECEIVED' ? (e ? 'Deposit into *' : 'นำฝากเข้าบัญชี *') : (e ? 'Paid from *' : 'จ่ายจากบัญชี *'), _fOurId, [
            for (final a in _accounts) DropdownMenuItem<int?>(value: a.id, child: Text('${a.accountCode} ${a.name(e)}', overflow: TextOverflow.ellipsis)),
          ], ro ? null : (v) => setState(() => _fOurId = v), auto: false),
          kTxt(e ? 'Note' : 'หมายเหตุ', _notesCtrl),
          if (r != null && '${r['linked_receipt_doc_no'] ?? ''}'.isNotEmpty)
            kNote('${e ? 'Linked receipt' : 'เอกสารรับชำระที่ผูก'}: ${r['linked_receipt_doc_no']}', color: ImKit.blue),
          if (r != null && '${r['replacement_check_no'] ?? ''}'.isNotEmpty)
            kNote(
                '${e ? 'Replaced by cheque' : 'รับเช็คใหม่แทนแล้ว'}: ${r['replacement_check_no']}${r['replacement_check_date'] == null ? '' : ' (${_dmy.format(parseLocalDate(r['replacement_check_date']))})'}',
                color: ImKit.pur),
          if (r != null && r['replaces_check_id'] != null) kNote(e ? 'This cheque replaces a returned cheque' : 'เช็คใบนี้รับมาแทนเช็คที่คืน', color: ImKit.pur),
        ]),
      ]),
    );
  }

  Widget _history(bool e) => kCard(
        title: e ? 'Status change history' : 'ประวัติการเปลี่ยนสถานะ',
        child: DocReverseHistoryPanel(
          history: DocReverseLog.listFromJson(_sel?['reverse_history']),
          isDeleted: _sel?['status'] == 'Deleted',
          isEnglish: e,
          margin: EdgeInsets.zero,
          title: '',
        ),
      );

  List<DocBarAction> _acts(bool e) {
    final perm = MenuScope.of(context);
    final canEdit = perm?.canEdit ?? true;
    final r = _sel;
    if (_mode == _Mode.add || _mode == _Mode.edit) {
      return kStdActs(saving: _busy, onClose: _onClose, onCancel: _onCancel, onSave: _save);
    }
    if (r == null) return const [];
    final st = '${r['status']}';
    final revertTo = r['revert_to'];
    final block = r['revert_block'] == null ? null : '${r['revert_block_message'] ?? (e ? 'Cannot revert this status' : 'ถอยสถานะนี้ไม่ได้')}';
    final replaced = '${r['replacement_check_no'] ?? ''}'.isNotEmpty;
    return [
      if (canEdit && revertTo != null)
        DocBarAction(e ? 'Revert status' : 'ถอยสถานะ', block == null ? () => _withReason('revert') : null, fg: ImKit.amber, tooltip: block),
      if (canEdit && ['Holding', 'Deposited', 'Returned'].contains(st)) DocBarAction(e ? 'Cancel cheque' : 'ยกเลิก', () => _withReason('cancel'), fg: ImKit.red),
      if ((perm?.canDelete ?? true) && st == 'Holding') DocBarAction(e ? 'Delete' : 'ลบ', () => _withReason('delete'), fg: ImKit.red),
      DocBarAction(e ? 'Close' : 'ปิด', _onClose, fg: kInk),
      if (canEdit && st == 'Holding') DocBarAction(e ? 'Edit' : 'แก้ไข', () => setState(() => _mode = _Mode.edit), fg: kInk),
      if (canEdit && (st == 'Holding' || st == 'Deposited')) DocBarAction(e ? 'Return' : 'คืน', () => _step('return'), fg: kInk),
      if (canEdit && st == 'Holding') DocBarAction(e ? 'Clear' : 'เคลียร์', () => _step('clear'), fg: kInk),
      if (canEdit && st == 'Holding') DocBarAction(e ? 'Deposit' : 'นำฝาก', () => _step('present'), fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
      if (canEdit && st == 'Deposited') DocBarAction(e ? 'Clear' : 'เคลียร์', () => _step('clear'), fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
      if (canEdit && st == 'Returned' && !replaced)
        DocBarAction(e ? 'Receive replacement' : 'รับเช็คใหม่แทน', _replace, fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
    ];
  }

  Widget _detail(bool e) {
    if (_mode == _Mode.none) {
      return Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(14, 14, 14, 0), child: _kpis(e)),
        Expanded(child: kPlaceholder(Icons.receipt_long_outlined, e ? 'Select a cheque on the left, or press "Add cheque"' : 'เลือกเช็คจากรายการด้านซ้าย หรือกด "เพิ่มเช็ค"')),
      ]);
    }
    final r = _sel;
    final due = r == null ? null : _dueChip(r, e);
    return kPage(
      header: kHeaderBar(
        code: r == null ? null : '${r['direction'] == 'RECEIVED' ? (e ? 'Received' : 'เช็ครับ') : (e ? 'Issued' : 'เช็คจ่าย')} ${r['check_no']}',
        title: r == null ? (e ? 'New cheque' : 'เพิ่มเช็ค') : '${r['payee_payer_name'] ?? ''}',
        badges: [
          if (r != null) _statusChip('${r['status']}', e),
          if (due != null) due,
          if (_mode == _Mode.edit || _mode == _Mode.add) kEditingBadge(),
        ],
        busy: _busy,
        acts: _acts(e),
      ),
      top: _kpis(e),
      sections: [
        if (r != null) (0, e ? 'Status' : 'สถานะ', _timeline(e)),
        (1, e ? 'Cheque' : 'ข้อมูลเช็ค', _form(e)),
        if (r != null) (2, e ? 'History' : 'ประวัติสถานะ', _history(e)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final perm = MenuScope.of(context);
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 320,
      barActions: [
        if (perm?.canEdit ?? true) ImKit.barButton(context, e ? 'Deposit several' : 'นำฝากหลายใบ', Icons.playlist_add_check, _bulkDeposit),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: () async {
            if (!await _leave()) return;
            await _load();
            if (_sel != null) await _open(_sel!['id'] as int);
          },
        ),
        if (perm?.canCreate ?? true) ImKit.barButton(context, e ? 'Add cheque' : 'เพิ่มเช็ค', Icons.add, _onAdd, primary: true),
      ],
      list: _list(e),
      detail: _detail(e),
    );
  }
}
