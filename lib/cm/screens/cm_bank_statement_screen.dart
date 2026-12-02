// lib/cm/screens/cm_bank_statement_screen.dart — Bank Statement แบบ B ของ IM (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 3)
//   ซ้าย: เลือกบัญชี + กรองสถานะ, การ์ด Statement (จำนวนรายการ ยอดปิด กระทบยอดแล้วกี่รายการ)
//   ขวา: ตัวเลขสรุป (ยกมา เทียบยอดปิดงวดก่อน / ฝาก / ถอน / ยอดปิด / ผลต่าง / กระทบยอดแล้ว) + ข้อมูล Statement + รายการ
//        (คอลัมน์ "จับคู่กับ" = เอกสารที่จับคู่ในหน้ากระทบยอด) + ประวัติ
//   ยืนยันได้เมื่อ ยกมา + ฝาก − ถอน = ยอดปิด และช่วงวันที่ไม่ซ้อนกับ Statement ที่ยืนยันแล้ว (backend ตรวจ — เดิมยืนยันได้เสมอ)
//   นำเข้าไฟล์ใช้หน้านำเข้า Bank Statement (CmBankStatementImportScreen) ชุดเดียว — หน้าต่างนำเข้าเดิมของหน้านี้ถูกลบแล้ว
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../utils/date_utils.dart';
import '../models/cm_bank_account.dart';
import '../models/cm_bank_statement.dart';
import '../services/cm_bank_account_service.dart';
import '../services/cm_bank_statement_service.dart';

final _money = NumberFormat('#,##0.00', 'en_US');
final _dmy = DateFormat('dd/MM/yyyy');
final _dm = DateFormat('dd/MM');
double _num(String s) => double.tryParse(s.replaceAll(',', '').trim()) ?? 0;

Widget _statusChip(String s, bool e) => switch (s) {
      'Draft' => ImKit.chip(cmStmtStatusLabel(s, e), ImKit.goldSoft, ImKit.amber),
      'Confirmed' => ImKit.chip(cmStmtStatusLabel(s, e), ImKit.okSoft, ImKit.ok),
      _ => ImKit.chip(cmStmtStatusLabel(s, e), ImKit.ro, ImKit.ink2),
    };

class CmBankStatementScreen extends StatefulWidget {
  const CmBankStatementScreen({super.key});
  @override
  State<CmBankStatementScreen> createState() => _CmBankStatementScreenState();
}

enum _Mode { none, view, edit, add }

class _CmBankStatementScreenState extends State<CmBankStatementScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => _mode == _Mode.view || _mode == _Mode.none;

  final _svc = CmBankStatementService();

  // รายการ
  final _search = TextEditingController();
  List<CmBankAccount> _accounts = [];
  int? _accId; // null = ทุกบัญชี
  String _status = ''; // '' = ทั้งหมด (ไม่รวมลบแล้ว)
  List<CmBankStatement> _all = [];
  bool _loading = false;

  // รายละเอียด
  _Mode _mode = _Mode.none;
  CmBankStatement? _sel;
  List<CmBankStatementLine> _lines = [];
  bool _busy = false;
  int? _fAccId;
  DateTime? _fFrom, _fTo;
  final _openCtrl = TextEditingController();
  final _closeCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _snapshot = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    for (final c in [_search, _openCtrl, _closeCtrl, _notesCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final acc = await CmBankAccountService().fetchRows();
      _accounts = acc.where((a) => a.cmType == 'BANK').toList()..sort((a, b) => a.accountCode.compareTo(b.accountCode));
      final active = _accounts.where((a) => a.isActive).toList();
      if (active.length == 1) _accId = active.first.id;
    } catch (ex) {
      _err('$ex');
    }
    await _load();
  }

  void _err(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  void _ok(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: Colors.green.shade700));
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await _svc.fetchStatements(bankAccountId: _accId);
      if (mounted) setState(() => _all = rows);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(int id) async {
    setState(() => _busy = true);
    try {
      final s = await _svc.fetchStatement(id);
      final lines = await _svc.fetchLines(id);
      if (!mounted) return;
      setState(() {
        _sel = s;
        _lines = lines;
        _mode = _Mode.view;
      });
      _apply(s);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  // ─── ฟอร์ม ───────────────────────────────────────────────────────────────
  void _apply(CmBankStatement? s) {
    _fAccId = s?.bankAccountId;
    _fFrom = s?.statementDateFrom;
    _fTo = s?.statementDateTo;
    _openCtrl.text = s == null ? '' : _money.format(s.openingBalance);
    _closeCtrl.text = s == null ? '' : _money.format(s.closingBalance);
    _notesCtrl.text = s?.notes ?? '';
    _snapshot = _fp();
  }

  String _fp() => [_fAccId, _fFrom, _fTo, _openCtrl.text, _closeCtrl.text, _notesCtrl.text].join('|');
  bool get _dirty => (_mode == _Mode.add || _mode == _Mode.edit) && _fp() != _snapshot;
  Future<bool> _leave() async => !_dirty || await confirmDiscardChanges(context, _isEnglish);

  Future<void> _onTap(CmBankStatement s) async {
    if (_sel?.id == s.id && _mode == _Mode.view) return;
    if (!await _leave()) return;
    _open(s.id);
  }

  Future<void> _onAdd() async {
    if (!await _leave()) return;
    setState(() {
      _sel = null;
      _lines = [];
      _mode = _Mode.add;
    });
    _apply(null);
    // ค่าเริ่มต้น: ต่อจาก Statement ที่ยืนยันแล้วล่าสุดของบัญชี (วันเริ่ม = วันถัดไป, ยกมา = ยอดปิด)
    _fAccId = _accId ?? _accounts.where((a) => a.isActive).firstOrNull?.id;
    _prefillFromLast();
    _snapshot = _fp();
    kScrollTop();
  }

  void _prefillFromLast() {
    final last = _all.where((s) => s.bankAccountId == _fAccId && s.isConfirmed).fold<CmBankStatement?>(
        null, (m, s) => m == null || s.statementDateTo.isAfter(m.statementDateTo) ? s : m);
    final now = DateTime.now();
    if (last != null) {
      final f = last.statementDateTo.add(const Duration(days: 1));
      _fFrom = f;
      _fTo = DateTime(f.year, f.month + 1, 0);
      _openCtrl.text = _money.format(last.closingBalance);
    } else {
      _fFrom = DateTime(now.year, now.month, 1);
      _fTo = DateTime(now.year, now.month + 1, 0);
      _openCtrl.text = '';
    }
    setState(() {});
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
      _lines = [];
      _mode = _Mode.none;
    });
  }

  Future<void> _save() async {
    final e = _isEnglish;
    String? err;
    if (_fAccId == null) err = e ? 'Please select a bank account' : 'กรุณาเลือกบัญชีธนาคาร';
    if (_fFrom == null || _fTo == null) err ??= e ? 'Please enter the statement period' : 'กรุณาระบุช่วงวันที่ของ Statement';
    if (_fFrom != null && _fTo != null && _fTo!.isBefore(_fFrom!)) err ??= e ? 'The end date is before the start date' : 'วันที่สิ้นสุดก่อนวันที่เริ่ม';
    if (err != null) return _err(err);
    setState(() => _busy = true);
    try {
      final body = {
        'bank_account_id': _fAccId,
        'statement_date_from': formatLocalDate(_fFrom!),
        'statement_date_to': formatLocalDate(_fTo!),
        'opening_balance': _num(_openCtrl.text),
        'closing_balance': _num(_closeCtrl.text),
        'notes': _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      };
      final s = _mode == _Mode.add ? await _svc.createStatement(body) : await _svc.updateStatement(_sel!.id, body);
      _ok(e ? 'Saved' : 'บันทึกแล้ว');
      _snapshot = _fp();
      await _load();
      await _open(s.id);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  // ─── การเปลี่ยนสถานะ ───────────────────────────────────────────────────────
  Future<void> _confirm() async {
    final s = _sel;
    if (s == null) return;
    final e = _isEnglish;
    if (s.openingMismatch) {
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(e ? 'Opening balance differs' : 'ยอดยกมาไม่ตรงงวดก่อน'),
          content: Text(e
              ? 'The opening balance ${_money.format(s.openingBalance)} does not match the closing balance of the previous statement (${_money.format(s.prevClosingBalance!)}). Confirm anyway?'
              : 'ยอดยกมา ${_money.format(s.openingBalance)} ไม่ตรงกับยอดปิดของ Statement ก่อนหน้า (${_money.format(s.prevClosingBalance!)}) ต้องการยืนยันต่อหรือไม่?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(e ? 'Confirm' : 'ยืนยัน')),
          ],
        ),
      );
      if (go != true) return;
    }
    setState(() => _busy = true);
    try {
      await _svc.confirmStatement(s.id);
      _ok(e ? 'Statement confirmed' : 'ยืนยัน Statement แล้ว');
      await _load();
      await _open(s.id);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _withReason(String kind) async {
    final s = _sel;
    if (s == null) return;
    final e = _isEnglish;
    final name = '${s.bankAccountCode ?? ''} ${_dmy.format(s.statementDateFrom)} - ${_dmy.format(s.statementDateTo)}';
    final (title, msg) = switch (kind) {
      'reverse' => (e ? 'Revert to draft' : 'ถอยเป็นร่าง', e ? 'Statement $name goes back to draft.' : 'Statement $name จะกลับเป็นร่าง'),
      'void' => (e ? 'Void statement' : 'ยกเลิก Statement', e ? 'Void statement $name?' : 'ยกเลิก Statement $name?'),
      _ => (e ? 'Delete statement' : 'ลบ Statement', e ? 'Statement $name is kept for audit (status Deleted).' : 'Statement $name จะถูกเก็บไว้เพื่อตรวจสอบ (สถานะ ลบแล้ว)'),
    };
    final reason = await showDocReasonDialog(context,
        isEnglish: e, title: title, message: msg, confirmLabel: title, confirmColor: kind == 'reverse' ? Colors.orange : Colors.red);
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      switch (kind) {
        case 'reverse':
          await _svc.reverseStatement(s.id, reason);
        case 'void':
          await _svc.voidStatement(s.id, reason);
        default:
          await _svc.deleteStatement(s.id, reason);
      }
      _ok(e ? 'Done' : 'เรียบร้อย');
      await _load();
      if (kind == 'delete') {
        setState(() {
          _sel = null;
          _lines = [];
          _mode = _Mode.none;
        });
      } else {
        await _open(s.id);
      }
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _busy = false);
  }

  // ─── บรรทัดรายการ (ร่างเท่านั้น) ───────────────────────────────────────────────
  Future<void> _editLine([CmBankStatementLine? l]) async {
    final s = _sel;
    if (s == null || !s.isDraft) return;
    final e = _isEnglish;
    var d = l?.lineDate ?? (_lines.isNotEmpty ? _lines.last.lineDate : s.statementDateFrom);
    final desc = TextEditingController(text: l?.description ?? '');
    final ref = TextEditingController(text: l?.reference ?? '');
    final wd = TextEditingController(text: l == null || l.withdrawalAmount == 0 ? '' : _money.format(l.withdrawalAmount));
    final dep = TextEditingController(text: l == null || l.depositAmount == 0 ? '' : _money.format(l.depositAmount));
    final prevBal = _lines.isEmpty ? s.openingBalance : _lines.last.balance;
    final bal = TextEditingController(text: l == null ? '' : _money.format(l.balance));
    InputDecoration dec(String t) => InputDecoration(labelText: t, isDense: true, border: const OutlineInputBorder());
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(l == null ? (e ? 'Add line' : 'เพิ่มรายการ') : (e ? 'Edit line' : 'แก้ไขรายการ')),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.event, size: 18),
                label: Text('${e ? 'Date' : 'วันที่'} ${_dmy.format(d)}'),
                onPressed: () async {
                  final p = await showDatePicker(context: ctx, initialDate: d, firstDate: DateTime(2000), lastDate: DateTime(2100));
                  if (p != null) set(() => d = p);
                },
              ),
              const SizedBox(height: 10),
              TextField(controller: desc, decoration: dec(e ? 'Description' : 'คำอธิบาย')),
              const SizedBox(height: 10),
              TextField(controller: ref, decoration: dec(e ? 'Reference' : 'เลขอ้างอิง')),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: TextField(controller: wd, textAlign: TextAlign.right, decoration: dec(e ? 'Withdrawal' : 'ถอน'), onChanged: (_) => set(() {}))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: dep, textAlign: TextAlign.right, decoration: dec(e ? 'Deposit' : 'ฝาก'), onChanged: (_) => set(() {}))),
              ]),
              const SizedBox(height: 10),
              TextField(
                controller: bal,
                textAlign: TextAlign.right,
                decoration: dec(e ? 'Balance' : 'คงเหลือ').copyWith(
                    helperText: l == null
                        ? '${e ? 'Expected' : 'ควรเป็น'} ${_money.format(prevBal + _num(dep.text) - _num(wd.text))}'
                        : null),
              ),
            ]),
          ),
          actions: [
            if (l != null) TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: Text(e ? 'Delete' : 'ลบ', style: const TextStyle(color: Colors.red))),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: Text(e ? 'Save' : 'บันทึก')),
          ],
        ),
      ),
    );
    if (res == null) return;
    final w = _num(wd.text), p = _num(dep.text);
    if (res == 'save' && ((w == 0 && p == 0) || (w != 0 && p != 0))) {
      return _err(e ? 'Enter either a withdrawal or a deposit' : 'กรุณาระบุยอดถอนหรือฝากอย่างใดอย่างหนึ่ง');
    }
    setState(() => _busy = true);
    try {
      if (res == 'delete') {
        await _svc.deleteLine(l!.id);
      } else {
        final body = {
          'line_date': formatLocalDate(d),
          'description': desc.text.trim(),
          'reference': ref.text.trim().isEmpty ? null : ref.text.trim(),
          'withdrawal_amount': w.abs(),
          'deposit_amount': p.abs(),
          'balance': bal.text.trim().isEmpty ? prevBal + p.abs() - w.abs() : _num(bal.text),
        };
        if (l == null) {
          await _svc.addLine(s.id, body);
        } else {
          await _svc.updateLine(l.id, body);
        }
      }
      await _load();
      await _open(s.id);
    } catch (ex) {
      _err('$ex');
    }
    for (final c in [desc, ref, wd, dep, bal]) {
      c.dispose();
    }
    if (mounted) setState(() => _busy = false);
  }

  // ─── รายการซ้าย ─────────────────────────────────────────────────────────────
  bool _match(CmBankStatement s) {
    if (_status.isNotEmpty && s.status != _status) return false;
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    return '${s.bankAccountCode} ${s.bankAccountName} ${s.fileName ?? ''} ${s.notes ?? ''} ${_dmy.format(s.statementDateFrom)}'.toLowerCase().contains(q);
  }

  Widget _list(bool e) {
    final shown = _all.where(_match).toList();
    int n(String st) => _all.where((s) => s.status == st).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
        child: DropdownButtonFormField<int?>(
          value: _accId,
          isExpanded: true,
          isDense: true,
          decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, filled: true, fillColor: Colors.white),
          items: [
            DropdownMenuItem<int?>(value: null, child: Text(e ? 'All bank accounts' : 'ทุกบัญชีธนาคาร', style: const TextStyle(fontSize: 13))),
            for (final a in _accounts)
              DropdownMenuItem<int?>(value: a.id, child: Text('${a.accountCode} ${a.name(e)}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
          ],
          onChanged: (v) async {
            if (!await _leave()) return;
            setState(() => _accId = v);
            _load();
          },
        ),
      ),
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search account / file / note' : 'ค้นหาบัญชี / ไฟล์ / หมายเหตุ',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} statement(s)' : '${shown.length} ฉบับ'),
        filters: [
          ImMasterFilterChip(label: '${e ? 'All' : 'ทั้งหมด'} ${_all.length}', on: _status.isEmpty, onTap: () => setState(() => _status = '')),
          for (final st in const ['Draft', 'Confirmed', 'Voided'])
            ImMasterFilterChip(label: '${cmStmtStatusLabel(st, e)} ${n(st)}', on: _status == st, onTap: () => setState(() => _status = _status == st ? '' : st)),
        ],
      ),
      Expanded(
        child: _loading && _all.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Padding(padding: const EdgeInsets.all(16), child: Center(child: Text(e ? 'No statements' : 'ไม่มี Statement', style: const TextStyle(color: ImKit.ink2))))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final s = shown[i];
                      final full = s.lineCount > 0 && s.reconciledCount == s.lineCount;
                      return ImMasterListCard(
                        code: '${_dm.format(s.statementDateFrom)} - ${_dmy.format(s.statementDateTo)}',
                        chips: [_statusChip(s.status, e)],
                        name: _accId == null ? '${s.bankAccountCode ?? ''} ${s.accountName(e)}' : (s.fileName ?? s.notes ?? ''),
                        meta: TextSpan(children: [
                          TextSpan(text: '${e ? '${s.lineCount} lines' : '${s.lineCount} รายการ'} · ${e ? 'closing' : 'ปิด'} ${_money.format(s.closingBalance)}'),
                          if (s.isConfirmed)
                            TextSpan(
                                text: full
                                    ? (e ? ' · fully reconciled' : ' · กระทบยอดครบ')
                                    : (e ? ' · reconciled ${s.reconciledCount} / ${s.lineCount}' : ' · กระทบยอดแล้ว ${s.reconciledCount} / ${s.lineCount}'),
                                style: TextStyle(color: full ? ImKit.ok : ImKit.amber)),
                        ]),
                        selected: _sel?.id == s.id,
                        active: !s.isVoided,
                        onTap: () => _onTap(s),
                      );
                    },
                  ),
      ),
    ]);
  }

  // ─── รายละเอียด ─────────────────────────────────────────────────────────────
  void _openReconcile() => ImKit.openMenu(context, 'CmBankReconcileScreen', 'กระทบยอดเงินฝากธนาคาร', 'Bank Reconciliation', _isEnglish);

  Widget _kpis(bool e) {
    final s = _sel;
    if (s == null) return const SizedBox.shrink();
    final diff = s.difference;
    return kKpis([
      ImKpi(
          e ? 'Opening' : 'ยอดยกมา',
          _money.format(s.openingBalance),
          s.prevClosingBalance == null
              ? (e ? 'no previous statement' : 'ไม่มี Statement ก่อนหน้า')
              : s.openingMismatch
                  ? (e ? 'previous closing ${_money.format(s.prevClosingBalance!)}' : 'ยอดปิดงวดก่อน ${_money.format(s.prevClosingBalance!)}')
                  : (e ? 'matches previous closing' : 'ตรงกับยอดปิดงวดก่อน'),
          warn: s.openingMismatch),
      ImKpi(e ? 'Deposits' : 'ฝาก', _money.format(s.totalDeposit), e ? '${_lines.where((l) => l.isDeposit).length} lines' : '${_lines.where((l) => l.isDeposit).length} รายการ'),
      ImKpi(e ? 'Withdrawals' : 'ถอน', _money.format(s.totalWithdrawal), e ? '${_lines.where((l) => !l.isDeposit).length} lines' : '${_lines.where((l) => !l.isDeposit).length} รายการ'),
      ImKpi(e ? 'Closing' : 'ยอดปิด', _money.format(s.closingBalance), e ? 'per bank' : 'ตามธนาคาร'),
      ImKpi(e ? 'Difference' : 'ผลต่าง', _money.format(diff), e ? 'opening + deposits - withdrawals - closing' : 'ยกมา + ฝาก − ถอน − ยอดปิด', warn: diff.abs() >= 0.005),
      ImKpi(e ? 'Reconciled' : 'กระทบยอดแล้ว', '${s.reconciledCount} / ${s.lineCount}',
          s.isConfirmed ? (e ? 'tap to open reconciliation' : 'กดเพื่อไปหน้ากระทบยอด') : (e ? 'after confirming' : 'หลังยืนยัน'),
          onTap: s.isConfirmed ? _openReconcile : null),
    ], loading: _busy);
  }

  String _blockText(CmBankStatement s, bool e) => switch (s.confirmBlock) {
        'DIFFERENCE' => e
            ? 'Cannot confirm: opening + deposits - withdrawals does not equal the closing balance (difference ${s.confirmBlockRef})'
            : 'ยืนยันไม่ได้: ยอดยกมา + ฝาก − ถอน ไม่เท่ากับยอดปิด (ผลต่าง ${s.confirmBlockRef})',
        'OVERLAP' => e
            ? 'Cannot confirm: the period overlaps a confirmed statement (${s.confirmBlockRef})'
            : 'ยืนยันไม่ได้: ช่วงวันที่ซ้อนกับ Statement ที่ยืนยันแล้ว (${s.confirmBlockRef})',
        'NO_LINES' => e ? 'Cannot confirm: the statement has no lines' : 'ยืนยันไม่ได้: Statement ยังไม่มีรายการ',
        _ => '',
      };

  Widget _form(bool e) {
    final add = _mode == _Mode.add;
    final ro = kitReadOnly;
    final s = _sel;
    return kCard(
      title: add ? (e ? 'New statement' : 'Statement ใหม่') : (e ? 'Statement details' : 'ข้อมูล Statement'),
      count: add ? null : (ro ? (s?.isDraft == true ? (e ? 'Editable while draft' : 'แก้ไขได้เมื่อเป็นร่าง') : null) : (e ? 'Editing' : 'กำลังแก้ไข')),
      child: kGroups([
        kGroup(1, e ? 'Account and period' : 'บัญชีและช่วงวันที่', ImKit.gDoc, [
          kDd<int?>(e ? 'Bank account *' : 'บัญชีธนาคาร *', _fAccId, [
            for (final a in _accounts.where((a) => a.isActive || a.id == _fAccId))
              DropdownMenuItem<int?>(value: a.id, child: Text('${a.accountCode} ${a.name(e)}', overflow: TextOverflow.ellipsis)),
          ], add ? (v) {
            _fAccId = v;
            _prefillFromLast();
          } : null, auto: false),
          kRow([
            kDate(e ? 'From *' : 'ตั้งแต่ *', _fFrom, ro ? null : (d) => setState(() => _fFrom = d)),
            kDate(e ? 'To *' : 'ถึง *', _fTo, ro ? null : (d) => setState(() => _fTo = d)),
          ]),
          if (!add && (s?.fileName ?? '').isNotEmpty) kNote('${e ? 'Imported from' : 'นำเข้าจากไฟล์'}: ${s!.fileName}'),
        ]),
        kGroup(2, e ? 'Balances' : 'ยอดเงิน', ImKit.gFin, [
          kRow([
            kTxt(e ? 'Opening balance' : 'ยอดยกมา', _openCtrl, numeric: true),
            kTxt(e ? 'Closing balance' : 'ยอดปิด', _closeCtrl, numeric: true),
          ]),
          kTxt(e ? 'Note' : 'หมายเหตุ', _notesCtrl),
          if (s != null && s.overlaps != null && s.isDraft)
            kNote('${e ? 'Overlaps confirmed statement(s)' : 'ช่วงวันที่ซ้อนกับ Statement ที่ยืนยันแล้ว'}: ${s.overlaps}', color: ImKit.red),
        ]),
      ]),
    );
  }

  Widget _linesCard(bool e) {
    final s = _sel!;
    final canEdit = (MenuScope.of(context)?.canEdit ?? true) && s.isDraft;
    return kCard(
      title: e ? 'Statement lines' : 'รายการใน Statement',
      count: canEdit ? (e ? 'Tap a row to edit' : 'กดแถวเพื่อแก้ไข') : '${_lines.length} ${e ? 'lines' : 'รายการ'}',
      trailing: canEdit ? TextButton.icon(onPressed: () => _editLine(), icon: const Icon(Icons.add, size: 16), label: Text(e ? 'Add line' : 'เพิ่มรายการ')) : null,
      padding: EdgeInsets.zero,
      child: kTable(
        [
          KCol(e ? 'Date' : 'วันที่', 10),
          KCol(e ? 'Description' : 'คำอธิบาย', 22),
          KCol(e ? 'Reference' : 'เลขอ้างอิง', 12),
          KCol(e ? 'Withdrawal' : 'ถอน', 11, num: true),
          KCol(e ? 'Deposit' : 'ฝาก', 11, num: true),
          KCol(e ? 'Balance' : 'คงเหลือ', 12, num: true),
          KCol(e ? 'Matched with' : 'จับคู่กับ', 16),
        ],
        [
          for (final l in _lines)
            [
              kCell(_dmy.format(l.lineDate)),
              kCell(l.description ?? ''),
              kCell(l.reference ?? '', mono: true),
              kCell(l.withdrawalAmount == 0 ? '' : _money.format(l.withdrawalAmount)),
              kCell(l.depositAmount == 0 ? '' : _money.format(l.depositAmount)),
              kCell(_money.format(l.balance)),
              s.isConfirmed
                  ? (l.isReconciled
                      ? kCell(l.matchedDocs.map((m) => m.label).join(', '), color: ImKit.ok)
                      : kCell(l.hasLiveFee ? '${e ? 'draft' : 'ร่าง'} ${l.feeDocNo ?? ''}' : (e ? 'Not matched' : 'ยังไม่จับคู่'), color: ImKit.amber))
                  : kCell(''),
            ],
        ],
        minWidth: 900,
        onTap: canEdit ? [for (final l in _lines) () => _editLine(l)] : null,
        empty: e ? 'No lines — add lines or import a file' : 'ยังไม่มีรายการ — เพิ่มรายการหรือนำเข้าไฟล์',
      ),
    );
  }

  Widget _history(bool e) => kCard(
        title: e ? 'Status change history' : 'ประวัติการเปลี่ยนสถานะ',
        child: DocReverseHistoryPanel(
          history: _sel?.reverseHistory ?? const [],
          isDeleted: _sel?.isDeleted ?? false,
          isEnglish: e,
          margin: EdgeInsets.zero,
          title: '',
        ),
      );

  List<DocBarAction> _acts(bool e) {
    final perm = MenuScope.of(context);
    final canEdit = perm?.canEdit ?? true;
    final s = _sel;
    if (_mode == _Mode.add || _mode == _Mode.edit) {
      return kStdActs(saving: _busy, onClose: _onClose, onCancel: _onCancel, onSave: _save);
    }
    if (s == null) return const [];
    const g = (fg: Color(0xFF0B3A2A), bg: ImKit.gold);
    return [
      if ((perm?.canDelete ?? true) && s.isDraft) DocBarAction(e ? 'Delete' : 'ลบ', s.deleteBlock == null ? () => _withReason('delete') : null, fg: ImKit.red),
      if (canEdit && s.isConfirmed)
        DocBarAction(e ? 'Revert to draft' : 'ถอยเป็นร่าง', s.reverseBlock == null ? () => _withReason('reverse') : null,
            fg: ImKit.amber, tooltip: s.reverseBlock == 'RECONCILED' ? (e ? 'Unmatch the reconciled lines first' : 'ยกเลิกการกระทบยอดก่อน') : null),
      if (canEdit && s.isConfirmed)
        DocBarAction(e ? 'Void' : 'ยกเลิก', s.voidBlock == null ? () => _withReason('void') : null,
            fg: ImKit.red, tooltip: s.voidBlock == 'RECONCILED' ? (e ? 'Unmatch the reconciled lines first' : 'ยกเลิกการกระทบยอดก่อน') : null),
      DocBarAction(e ? 'Close' : 'ปิด', _onClose, fg: kInk),
      if (canEdit && s.isDraft) DocBarAction(e ? 'Edit' : 'แก้ไข', () => setState(() => _mode = _Mode.edit), fg: kInk),
      if (canEdit && s.isDraft) DocBarAction(e ? '+ Add line' : '+ เพิ่มรายการ', () => _editLine(), fg: kInk),
      if (canEdit && s.isDraft)
        DocBarAction(e ? 'Confirm' : 'ยืนยัน', s.confirmBlock == null ? _confirm : null,
            fg: g.fg, bg: g.bg, primary: true, tooltip: s.confirmBlock == null ? null : _blockText(s, e)),
      if (s.isConfirmed) DocBarAction(e ? 'Reconcile' : 'กระทบยอด', _openReconcile, fg: g.fg, bg: g.bg, primary: true),
    ];
  }

  Widget _detail(bool e) {
    if (_mode == _Mode.none) {
      return kPlaceholder(Icons.account_balance_outlined, e ? 'Select a statement on the left, or press "Create statement"' : 'เลือก Statement จากรายการด้านซ้าย หรือกด "สร้าง Statement"');
    }
    final s = _sel;
    return kPage(
      header: kHeaderBar(
        code: s == null ? null : '${s.bankAccountCode ?? ''} · ${_dm.format(s.statementDateFrom)} - ${_dmy.format(s.statementDateTo)}',
        title: s == null ? (e ? 'New statement' : 'สร้าง Statement') : s.accountName(e),
        badges: [
          if (s != null) _statusChip(s.status, e),
          if (_mode == _Mode.edit || _mode == _Mode.add) kEditingBadge(),
        ],
        busy: _busy,
        acts: _acts(e),
      ),
      top: s == null
          ? null
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _kpis(e),
              if (s.isDraft && s.confirmBlock != null && s.confirmBlock != 'NOT_DRAFT_CONFIRM')
                Padding(padding: const EdgeInsets.only(top: 8), child: kNote(_blockText(s, e), color: ImKit.red)),
            ]),
      sections: [
        (0, e ? 'Statement' : 'ข้อมูล Statement', _form(e)),
        if (s != null) (1, e ? 'Lines' : 'รายการ', _linesCard(e)),
        if (s != null) (2, e ? 'History' : 'ประวัติ', _history(e)),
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
        if (perm?.canCreate ?? true)
          ImKit.barButton(context, e ? 'Import file' : 'นำเข้าไฟล์', Icons.upload_file,
              () => ImKit.openMenu(context, 'CmBankStatementImportScreen', 'นำเข้า Bank Statement', 'Import Bank Statement', e)),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: () async {
            if (!await _leave()) return;
            await _load();
            if (_sel != null) await _open(_sel!.id);
          },
        ),
        if (perm?.canCreate ?? true) ImKit.barButton(context, e ? 'Create statement' : 'สร้าง Statement', Icons.add, _onAdd, primary: true),
      ],
      list: _list(e),
      detail: _detail(e),
    );
  }
}
