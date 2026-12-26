import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../utils/file_download.dart';
import '../services/ap_payment_release_service.dart';
import '../widgets/ap_bank_result_dialog.dart';

/// ศูนย์ปล่อยจ่าย — เฟส 3 การจ่ายชำระใหม่ (2026-12-26)
///   รอปล่อยจ่าย / ไฟล์โอนรอสร้าง / เช็ครอพิมพ์ / ไฟล์โอนที่สร้างแล้ว (ล็อก + ยกเลิก) / บัญชีผู้ขายรออนุมัติ / ระงับการจ่าย
///   เฟส 4: ผลการโอนของแต่ละไฟล์ (นำเข้าไฟล์ผลจากธนาคาร / บันทึกเอง) — widgets/ap_bank_result_dialog.dart
class ApPaymentReleaseScreen extends StatefulWidget {
  const ApPaymentReleaseScreen({super.key});

  @override
  State<ApPaymentReleaseScreen> createState() => _ApPaymentReleaseScreenState();
}

class _ApPaymentReleaseScreenState extends State<ApPaymentReleaseScreen> with ImMasterKit {
  final _svc = ApPaymentReleaseService();
  static final _money = NumberFormat('#,##0.00');
  static final _dFmt = DateFormat('dd/MM/yyyy');
  static final _dtFmt = DateFormat('dd/MM/yyyy HH:mm');

  bool _isEnglish = false;
  bool _loading = true;
  bool _busy = false;
  bool _canEdit = true; // สิทธิ์แก้ไขเมนู — ไม่มี = ดูอย่างเดียว
  Map<String, dynamic> _data = const {};

  // ระงับการจ่าย — ค้นหา
  final _holdCtrl = TextEditingController();
  Timer? _holdDebounce;
  Map<String, dynamic>? _holdResult;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _holdCtrl.dispose();
    _holdDebounce?.cancel();
    super.dispose();
  }

  List<Map<String, dynamic>> _list(String k) => [for (final x in (_data[k] as List? ?? const [])) x as Map<String, dynamic>];
  Map<String, dynamic> get _policy => (_data['policy'] as Map<String, dynamic>?) ?? const {};
  double _n(dynamic v) => double.tryParse('${v ?? 0}') ?? 0;
  String _d(dynamic v) {
    final t = v == null ? null : DateTime.tryParse('$v');
    return t == null ? '' : _dFmt.format(t.toLocal());
  }

  String _dt(dynamic v) {
    final t = v == null ? null : DateTime.tryParse('$v');
    return t == null ? '' : _dtFmt.format(t.toLocal());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final d = await _svc.fetchSummary();
      if (mounted) setState(() => _data = d);
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg.replaceFirst('Exception: ', '')), backgroundColor: error ? Colors.red : null, duration: Duration(seconds: error ? 6 : 3)));
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── ปล่อยจ่าย ────────────────────────────────────────────────────────────
  Future<void> _release(Map<String, dynamic> r) async {
    final e = _isEnglish;
    List<Map<String, dynamic>> types;
    try {
      types = await _svc.fetchDocTypes();
    } catch (err) {
      _snack('$err', error: true);
      return;
    }
    if (!mounted) return;
    if (types.isEmpty) {
      _snack(e ? 'No AP payment document type' : 'ไม่พบประเภทเอกสารจ่ายชำระ (AP 80)', error: true);
      return;
    }
    final picked = await showDialog<({int docId, bool post})>(
      context: context,
      builder: (ctx) => _ReleaseDialog(run: r, types: types, isEnglish: e),
    );
    if (picked == null) return;
    await _run(() async {
      final res = await _svc.releaseRun(r['id'] as int, docId: picked.docId, post: picked.post);
      final created = (res['created'] as List?) ?? const [];
      final errors = (res['errors'] as List?) ?? const [];
      await _load();
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(e ? 'Release result' : 'ผลการปล่อยจ่าย'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e ? 'Payments created: ${created.length}' : 'สร้างใบจ่ายชำระ ${created.length} ใบ'),
            for (final c in created) Text('- ${c['doc_no']}', style: const TextStyle(fontSize: 12.5)),
            if (errors.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(e ? 'Failed:' : 'ไม่สำเร็จ:', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              for (final x in errors) Text('- ${x['message']}', style: const TextStyle(color: Colors.red, fontSize: 12)),
            ],
          ]),
          actions: [ElevatedButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Close' : 'ปิด'))],
        ),
      );
    });
  }

  // ── ไฟล์โอน ──────────────────────────────────────────────────────────────
  Future<void> _createFile(Map<String, dynamic> f) => _run(() async {
        final e = _isEnglish;
        final res = await _svc.createRunFile(f['run_id'] as int);
        await downloadFile(utf8.encode('${res['content'] ?? ''}'), '${res['filename'] ?? 'payment.txt'}');
        _snack(e
            ? 'File ${res['filename']} created and locked (${res['row_count']} rows)'
            : 'สร้างไฟล์ ${res['filename']} แล้ว (${res['row_count']} รายการ) — ไฟล์ถูกล็อก');
        await _load();
      });

  Future<void> _downloadFile(Map<String, dynamic> f) => _run(() async {
        final e = _isEnglish;
        final r = await _svc.fetchFile(f['id'] as int);
        if (r['hash_ok'] == false) {
          _snack(e ? 'Warning: the stored file no longer matches its hash — do not send it to the bank' : 'คำเตือน: เนื้อไฟล์ไม่ตรงกับ hash ที่บันทึกไว้ อย่าส่งไฟล์นี้ให้ธนาคาร', error: true);
          return;
        }
        await downloadFile(utf8.encode('${r['content'] ?? ''}'), '${r['file_name'] ?? 'payment.txt'}');
      });

  Future<void> _cancelFile(Map<String, dynamic> f) async {
    final e = _isEnglish;
    final reason = await showDocReasonDialog(
      context,
      isEnglish: e,
      title: e ? 'Cancel bank file' : 'ยกเลิกไฟล์โอน',
      message: e
          ? 'Cancel ${f['file_name']} only when the bank has not processed it. Its payments can then be put in a new file or reversed.'
          : 'ยกเลิก ${f['file_name']} เฉพาะเมื่อธนาคารยังไม่ได้ดำเนินการ รายการในไฟล์จะสร้างไฟล์ใหม่หรือถอยใบจ่ายได้',
      confirmLabel: e ? 'Cancel file' : 'ยกเลิกไฟล์',
    );
    if (reason == null) return;
    await _run(() async {
      await _svc.cancelFile(f['id'] as int, reason);
      _snack(e ? 'File cancelled' : 'ยกเลิกไฟล์แล้ว');
      await _load();
    });
  }

  Future<void> _results(Map<String, dynamic> f) async {
    final canFile = _policy['require_releaser'] != true || _policy['is_releaser'] == true;
    final changed = await showBankResultDialog(context, fileId: f['id'] as int, isEnglish: _isEnglish, canEdit: _canEdit && canFile);
    if (changed == true) await _load();
  }

  // ── บัญชีผู้ขาย ──────────────────────────────────────────────────────────
  Future<void> _decide(Map<String, dynamic> c, bool approve) async {
    final e = _isEnglish;
    String? note;
    if (!approve) {
      note = await showDocReasonDialog(
        context,
        isEnglish: e,
        title: e ? 'Reject bank account change' : 'ไม่อนุมัติการเปลี่ยนบัญชี',
        message: e ? 'The vendor\'s previous bank accounts will be restored.' : 'ระบบจะคืนบัญชีเดิมให้ผู้ขาย',
        confirmLabel: e ? 'Reject' : 'ไม่อนุมัติ',
      );
      if (note == null) return;
    }
    await _run(() async {
      await _svc.decideBankChange(c['id'] as int, approve: approve, note: note);
      _snack(approve ? (e ? 'Approved' : 'อนุมัติแล้ว') : (e ? 'Rejected — old account restored' : 'ไม่อนุมัติ — คืนบัญชีเดิมแล้ว'));
      await _load();
    });
  }

  // ── ระงับการจ่าย ────────────────────────────────────────────────────────
  void _onHoldSearch(String v) {
    _holdDebounce?.cancel();
    _holdDebounce = Timer(const Duration(milliseconds: 350), () async {
      final q = v.trim();
      if (q.length < 2) {
        if (mounted) setState(() => _holdResult = null);
        return;
      }
      try {
        final r = await _svc.holdSearch(q);
        if (mounted && _holdCtrl.text.trim() == q) setState(() => _holdResult = r);
      } catch (err) {
        _snack('$err', error: true);
      }
    });
  }

  Future<void> _setHold({required bool vendor, required Map<String, dynamic> row, required bool hold}) async {
    final e = _isEnglish;
    String? reason;
    if (hold) {
      reason = await showDocReasonDialog(
        context,
        isEnglish: e,
        title: vendor ? (e ? 'Hold payments to vendor' : 'ระงับการจ่ายผู้ขาย') : (e ? 'Hold payment of bill' : 'ระงับการจ่ายใบตั้งหนี้'),
        message: vendor
            ? '${row['vendor_code']} ${row['vendor_name_th'] ?? ''}'
            : '${row['doc_no']} · ${row['vendor_code']}',
        confirmLabel: e ? 'Hold' : 'ระงับ',
      );
      if (reason == null) return;
    }
    await _run(() async {
      await _svc.setHold(vendor: vendor, id: row['id'] as int, hold: hold, reason: reason);
      _snack(hold ? (e ? 'On hold' : 'ระงับการจ่ายแล้ว') : (e ? 'Hold released' : 'ปลดระงับแล้ว'));
      await _load();
      if (_holdCtrl.text.trim().length >= 2) _onHoldSearch(_holdCtrl.text);
    });
  }

  // ── ส่วนแสดงผล ───────────────────────────────────────────────────────────
  String _vName(Map<String, dynamic> r) =>
      _isEnglish && '${r['vendor_name_en'] ?? ''}'.trim().isNotEmpty ? '${r['vendor_name_en']}' : '${r['vendor_name_th'] ?? ''}';

  Widget _btn(String label, IconData icon, VoidCallback? onTap, {Color? color}) => TextButton.icon(
        onPressed: _busy || !_canEdit ? null : onTap,
        icon: Icon(icon, size: 16, color: onTap == null ? null : color),
        label: Text(label, style: TextStyle(fontSize: 12.5, color: onTap == null ? null : color)),
        style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)),
      );

  Widget _runsCard(bool e) {
    final runs = _list('runs');
    return kCard(
      title: e ? 'Awaiting release' : 'รอปล่อยจ่าย',
      count: e ? '${runs.length} approved payment runs' : 'ใบขออนุมัติจ่ายที่อนุมัติแล้ว ${runs.length} ใบ',
      child: kTable(
        [
          KCol(e ? 'Run' : 'เลขที่', 3),
          KCol(e ? 'Pay date' : 'วันที่จ่าย', 2),
          KCol(e ? 'Method / bank' : 'วิธีจ่าย / บัญชี', 4),
          KCol(e ? 'Vendors' : 'ผู้ขาย', 1, num: true),
          KCol(e ? 'Net' : 'ยอดสุทธิ', 3, num: true),
          KCol(e ? 'Prepared / approved' : 'ผู้จัดทำ / ผู้อนุมัติ', 4),
          const KCol('', 5),
        ],
        [
          for (final r in runs)
            [
              kCell('${r['run_number'] ?? ''}', bold: true),
              kCell(_d(r['payment_date'] ?? r['run_date'])),
              kCell([r['method_name'], r['bank_account_code']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ')),
              kCell('${r['vendor_count'] ?? 0}', mono: true),
              kCell(_money.format(_n(r['net_amount_lc'])), mono: true, bold: true),
              kCell('${r['created_by'] ?? ''} / ${r['approved_by'] ?? '-'}'),
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (r['payable_block'] != null || r['release_block'] != null)
                  Flexible(
                    child: Tooltip(
                      message: [r['payable_block'], r['release_block']].where((x) => x != null).join('\n'),
                      child: ImKit.chip(r['payable_block'] != null ? (e ? 'blocked' : 'ติดเงื่อนไข') : (e ? 'not your role' : 'ไม่ใช่ผู้ปล่อยจ่าย'),
                          ImKit.goldSoft, ImKit.amber),
                    ),
                  ),
                _btn(e ? 'Release' : 'ปล่อยจ่าย', Icons.send,
                    r['payable_block'] == null && r['release_block'] == null ? () => _release(r) : null,
                    color: ImKit.ok),
              ]),
            ],
        ],
        minWidth: 980,
        empty: e ? 'Nothing to release' : 'ไม่มีใบรอปล่อยจ่าย',
      ),
    );
  }

  Widget _filesToCreateCard(bool e) {
    final rows = _list('files_to_create');
    return kCard(
      title: e ? 'Bank files to create' : 'ไฟล์โอนรอสร้าง',
      count: e ? 'transfers released but not yet in a file' : 'รายการโอนที่ปล่อยจ่ายแล้ว แต่ยังไม่อยู่ในไฟล์',
      child: kTable(
        [
          KCol(e ? 'Run' : 'เลขที่', 3),
          KCol(e ? 'Pay date' : 'วันที่จ่าย', 2),
          KCol(e ? 'From account' : 'จ่ายจากบัญชี', 3),
          KCol(e ? 'File format' : 'รูปแบบไฟล์', 3),
          KCol(e ? 'Rows' : 'รายการ', 1, num: true),
          KCol(e ? 'Amount' : 'ยอดเงิน', 3, num: true),
          const KCol('', 3),
        ],
        [
          for (final f in rows)
            [
              kCell('${f['run_number'] ?? ''}', bold: true),
              kCell(_d(f['payment_date'])),
              kCell('${f['bank_account_code'] ?? ''}'),
              f['format_id'] == null
                  ? ImKit.chip(e ? 'no format on run' : 'ใบยังไม่เลือกรูปแบบไฟล์', ImKit.redSoft, ImKit.red)
                  : kCell('${f['format_name'] ?? ''}'),
              kCell('${f['row_count'] ?? 0}', mono: true),
              kCell(_money.format(_n(f['total_amount'])), mono: true, bold: true),
              _btn(e ? 'Create file' : 'สร้างไฟล์', Icons.file_download_outlined, f['format_id'] == null ? null : () => _createFile(f),
                  color: ImKit.blue),
            ],
        ],
        minWidth: 900,
        empty: e ? 'No transfers waiting for a file' : 'ไม่มีรายการโอนรอสร้างไฟล์',
      ),
    );
  }

  Widget _chequesCard(bool e) {
    final rows = _list('cheques');
    return kCard(
      title: e ? 'Cheques to print' : 'เช็ครอพิมพ์',
      count: e ? '${rows.length} AP cheques never printed' : 'เช็คจากเจ้าหนี้ที่ยังไม่เคยพิมพ์ ${rows.length} ใบ',
      trailing: kGhost(e ? 'Open cheque printing' : 'ไปหน้าพิมพ์เช็ค', Icons.print_outlined,
          () => ImKit.openMenu(context, 'CmCheckPrintScreen', 'พิมพ์เช็ค', 'Cheque Printing', e)),
      child: kTable(
        [
          KCol(e ? 'Cheque no.' : 'เลขที่เช็ค', 2),
          KCol(e ? 'Cheque date' : 'วันที่เช็ค', 2),
          KCol(e ? 'Payee' : 'ผู้รับเงิน', 5),
          KCol(e ? 'Payment / run' : 'ใบจ่าย / รอบ', 4),
          KCol(e ? 'Account' : 'บัญชี', 2),
          KCol(e ? 'Amount' : 'ยอดเงิน', 3, num: true),
        ],
        [
          for (final c in rows)
            [
              (c['check_no'] ?? '').toString().isEmpty
                  ? ImKit.chip(e ? 'no number' : 'ยังไม่มีเลขเช็ค', ImKit.redSoft, ImKit.red)
                  : kCell('${c['check_no']}', mono: true),
              kCell(_d(c['check_date'] ?? c['payment_date'])),
              kCell('${c['payee_code'] ?? ''} ${c['payee_name_th'] ?? ''}'),
              kCell([c['ap_doc_no'], c['run_number']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ')),
              kCell('${c['bank_account_code'] ?? ''}'),
              kCell(_money.format(_n(c['amount_lc'])), mono: true, bold: true),
            ],
        ],
        minWidth: 860,
        empty: e ? 'No cheques waiting' : 'ไม่มีเช็ครอพิมพ์',
      ),
    );
  }

  Widget _filesCard(bool e) {
    final rows = _list('files');
    final canFile = _policy['require_releaser'] != true || _policy['is_releaser'] == true;
    return kCard(
      title: e ? 'Bank files (last 90 days)' : 'ไฟล์โอนที่สร้างแล้ว (90 วัน)',
      count: e
          ? 'active files are locked: their payments cannot be re-filed or reversed · record the bank\'s transfer results with "Results"'
          : 'ไฟล์ที่ใช้งานอยู่ถูกล็อก รายการในไฟล์สร้างซ้ำหรือถอยใบจ่ายไม่ได้ · บันทึกผลการโอนจากธนาคารที่ปุ่ม "ผลการโอน"',
      child: kTable(
        [
          KCol(e ? 'File' : 'ไฟล์', 4),
          KCol(e ? 'Run' : 'รอบ', 3),
          KCol(e ? 'Created' : 'สร้างเมื่อ', 3),
          KCol(e ? 'Rows' : 'รายการ', 1, num: true),
          KCol(e ? 'Amount' : 'ยอดเงิน', 3, num: true),
          KCol(e ? 'Cleared' : 'เคลียร์แล้ว', 2, num: true),
          KCol(e ? 'Bank result' : 'ผลการโอน', 3),
          KCol(e ? 'Status' : 'สถานะ', 2),
          const KCol('', 6),
        ],
        [
          for (final f in rows)
            [
              Tooltip(message: 'sha256 ${f['file_hash'] ?? '-'}', child: kCell('${f['file_name'] ?? ''}', mono: true)),
              kCell('${f['run_number'] ?? ''}'),
              kCell('${_dt(f['created_at'])} ${f['created_by'] ?? ''}'),
              kCell('${f['row_count'] ?? 0}', mono: true),
              kCell(_money.format(_n(f['total_amount'])), mono: true),
              kCell('${f['cleared_count'] ?? 0}/${f['row_count'] ?? 0}', mono: true),
              (f['success_count'] ?? 0) == 0 && (f['failed_count'] ?? 0) == 0
                  ? kCell('')
                  : Wrap(spacing: 4, children: [
                      if ((f['success_count'] ?? 0) > 0) ImKit.chip('${e ? 'OK' : 'สำเร็จ'} ${f['success_count']}', ImKit.okSoft, ImKit.ok),
                      if ((f['failed_count'] ?? 0) > 0)
                        Tooltip(
                          message: (f['failed_open_count'] ?? 0) > 0
                              ? (e ? '${f['failed_open_count']} failed row(s) still need action' : 'รายการไม่สำเร็จที่ยังไม่ได้จัดการ ${f['failed_open_count']} รายการ')
                              : '',
                          child: ImKit.chip('${e ? 'Failed' : 'ไม่สำเร็จ'} ${f['failed_count']}', ImKit.redSoft, ImKit.red),
                        ),
                    ]),
              f['status'] == 'Cancelled'
                  ? Tooltip(
                      message: '${f['cancel_reason'] ?? ''} (${f['cancelled_by'] ?? ''} ${_dt(f['cancelled_at'])})',
                      child: ImKit.chip(e ? 'Cancelled' : 'ยกเลิกแล้ว', ImKit.redSoft, ImKit.red))
                  : ((f['cleared_count'] ?? 0) >= (f['row_count'] ?? 0) && (f['row_count'] ?? 0) > 0
                      ? ImKit.chip(e ? 'Cleared' : 'เคลียร์ครบ', ImKit.okSoft, ImKit.ok)
                      : ImKit.chip(e ? 'Locked' : 'ล็อก รอธนาคาร', ImKit.blueSoft, ImKit.blue)),
              Row(mainAxisSize: MainAxisSize.min, children: [
                _btn(e ? 'Download' : 'ดาวน์โหลด', Icons.download, f['status'] == 'Active' ? () => _downloadFile(f) : null),
                if (f['status'] == 'Active') _btn(e ? 'Results' : 'ผลการโอน', Icons.fact_check_outlined, () => _results(f), color: ImKit.blue),
                if (f['status'] == 'Active' && (f['cleared_count'] ?? 0) == 0 && (f['success_count'] ?? 0) == 0)
                  _btn(e ? 'Cancel' : 'ยกเลิก', Icons.block, canFile ? () => _cancelFile(f) : null, color: ImKit.red),
              ]),
            ],
        ],
        minWidth: 1280,
        empty: e ? 'No bank files yet' : 'ยังไม่มีไฟล์โอน',
      ),
    );
  }

  String _accText(dynamic list) {
    final l = (list as List? ?? const []);
    if (l.isEmpty) return '-';
    return l.map((a) => '${a['bank_name'] ?? ''} ${a['account_number'] ?? ''}'.trim()).join(', ');
  }

  Widget _bankCard(bool e) {
    final rows = _list('bank_changes');
    final pending = rows.where((c) => c['status'] == 'Pending').length;
    final approvalOn = _policy['bank_change_approval'] == true;
    return kCard(
      title: e ? 'Vendor bank account changes' : 'การเปลี่ยนบัญชีรับเงินของผู้ขาย',
      count: approvalOn
          ? (e
              ? '$pending awaiting approval · transfers held ${_policy['bank_change_hold_days'] ?? 0} day(s) after approval'
              : 'รออนุมัติ $pending รายการ · หลังอนุมัติพักโอน ${_policy['bank_change_hold_days'] ?? 0} วัน')
          : (e ? 'Approval is off in Payment Policy — changes are logged only' : 'นโยบายไม่บังคับอนุมัติ — เก็บประวัติอย่างเดียว'),
      child: kTable(
        [
          KCol(e ? 'Vendor' : 'ผู้ขาย', 4),
          KCol(e ? 'Old account' : 'บัญชีเดิม', 4),
          KCol(e ? 'New account' : 'บัญชีใหม่', 4),
          KCol(e ? 'Changed by' : 'ผู้แก้', 3),
          KCol(e ? 'Status' : 'สถานะ', 3),
          const KCol('', 4),
        ],
        [
          for (final c in rows)
            [
              kCell('${c['vendor_code'] ?? ''} ${_vName(c)}', bold: true),
              kCell(_accText(c['old_accounts'])),
              kCell(_accText(c['new_accounts'])),
              kCell('${c['changed_by'] ?? ''} ${_dt(c['changed_at'])}'),
              switch ('${c['status']}') {
                'Pending' => ImKit.chip(e ? 'Awaiting approval' : 'รออนุมัติ', ImKit.goldSoft, ImKit.amber),
                'Approved' => c['in_hold'] == true
                    ? ImKit.chip('${e ? 'Hold until' : 'พักโอนถึง'} ${_dt(c['effective_at'])}', ImKit.blueSoft, ImKit.blue)
                    : Tooltip(
                        message: '${c['decided_by'] ?? ''} ${_dt(c['decided_at'])}',
                        child: ImKit.chip(e ? 'Approved' : 'อนุมัติแล้ว', ImKit.okSoft, ImKit.ok)),
                'Rejected' => Tooltip(
                    message: '${c['decide_note'] ?? ''} (${c['decided_by'] ?? ''})',
                    child: ImKit.chip(e ? 'Rejected' : 'ไม่อนุมัติ', ImKit.redSoft, ImKit.red)),
                _ => ImKit.chip(e ? 'Logged' : 'บันทึกประวัติ', const Color(0xFFF0F2F4), ImKit.ink2),
              },
              c['status'] == 'Pending'
                  ? (c['is_self'] == true
                      ? Text(e ? 'Changed by you — another user approves' : 'คุณเป็นผู้แก้ ให้ผู้อื่นอนุมัติ',
                          style: const TextStyle(fontSize: 12, color: ImKit.ink3))
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          _btn(e ? 'Approve' : 'อนุมัติ', Icons.check, () => _decide(c, true), color: ImKit.ok),
                          _btn(e ? 'Reject' : 'ไม่อนุมัติ', Icons.close, () => _decide(c, false), color: ImKit.red),
                        ]))
                  : const SizedBox.shrink(),
            ],
        ],
        minWidth: 1000,
        empty: e ? 'No bank account changes in the last 30 days' : 'ไม่มีการเปลี่ยนบัญชีใน 30 วันที่ผ่านมา',
      ),
    );
  }

  Widget _holdCard(bool e) {
    final hv = _list('hold_vendors');
    final hi = _list('hold_invoices');
    final res = _holdResult;
    final sv = [for (final x in (res?['vendors'] as List? ?? const [])) x as Map<String, dynamic>];
    final si = [for (final x in (res?['invoices'] as List? ?? const [])) x as Map<String, dynamic>];
    return kCard(
      title: e ? 'Payment holds' : 'ระงับการจ่าย',
      count: e ? '${hv.length} vendors · ${hi.length} bills on hold' : 'ระงับผู้ขาย ${hv.length} ราย · ใบตั้งหนี้ ${hi.length} ใบ',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kNote(
            e
                ? 'Held vendors and bills cannot be picked into a payment run, sent for payment or paid one by one until the hold is released.'
                : 'ผู้ขายหรือใบตั้งหนี้ที่ระงับ จะเลือกเข้าใบขออนุมัติจ่าย ส่งชำระ หรือจ่ายรายใบไม่ได้ จนกว่าจะปลดระงับ',
            color: ImKit.ink2),
        const SizedBox(height: 10),
        if (hv.isNotEmpty) ...[
          Text(e ? 'Vendors on hold' : 'ผู้ขายที่ระงับ', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
          kTable([
            KCol(e ? 'Vendor' : 'ผู้ขาย', 5),
            KCol(e ? 'Reason' : 'เหตุผล', 5),
            KCol(e ? 'By' : 'โดย', 3),
            KCol(e ? 'Open bills' : 'ยอดคงค้าง', 3, num: true),
            const KCol('', 2),
          ], [
            for (final v in hv)
              [
                kCell('${v['vendor_code']} ${_vName(v)}', bold: true),
                kCell('${v['payment_hold_reason'] ?? ''}'),
                kCell('${v['payment_hold_by'] ?? ''} ${_d(v['payment_hold_at'])}'),
                kCell(_money.format(_n(v['open_amount'])), mono: true),
                _btn(e ? 'Release' : 'ปลดระงับ', Icons.lock_open, () => _setHold(vendor: true, row: v, hold: false)),
              ],
          ], minWidth: 860),
          const SizedBox(height: 12),
        ],
        if (hi.isNotEmpty) ...[
          Text(e ? 'Bills on hold' : 'ใบตั้งหนี้ที่ระงับ', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
          kTable([
            KCol(e ? 'Bill' : 'ใบตั้งหนี้', 3),
            KCol(e ? 'Vendor' : 'ผู้ขาย', 4),
            KCol(e ? 'Due' : 'ครบกำหนด', 2),
            KCol(e ? 'Reason' : 'เหตุผล', 4),
            KCol(e ? 'Balance' : 'คงค้าง', 3, num: true),
            const KCol('', 2),
          ], [
            for (final t in hi)
              [
                kCell('${t['doc_no']}', bold: true),
                kCell('${t['vendor_code']} ${_vName(t)}'),
                kCell(_d(t['due_date'])),
                kCell('${t['payment_hold_reason'] ?? ''}'),
                kCell(_money.format(_n(t['balance_amount_lc'])), mono: true),
                _btn(e ? 'Release' : 'ปลดระงับ', Icons.lock_open, () => _setHold(vendor: false, row: t, hold: false)),
              ],
          ], minWidth: 900),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _holdCtrl,
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 20),
            border: const OutlineInputBorder(),
            hintText: e ? 'Find a vendor or bill to hold (code, name, bill no., vendor invoice no.)' : 'ค้นหาผู้ขายหรือใบตั้งหนี้เพื่อระงับ (รหัส ชื่อ เลขที่ใบ เลขที่ใบกำกับผู้ขาย)',
          ),
          onChanged: _onHoldSearch,
        ),
        if (res != null) ...[
          const SizedBox(height: 8),
          if (sv.isEmpty && si.isEmpty) kNote(e ? 'Nothing found' : 'ไม่พบข้อมูล'),
          for (final v in sv)
            _holdLine(
                '${v['vendor_code']} ${_vName(v)}', e ? 'vendor' : 'ผู้ขาย', v['payment_hold'] == true, () => _setHold(vendor: true, row: v, hold: v['payment_hold'] != true)),
          for (final t in si)
            _holdLine('${t['doc_no']} · ${t['vendor_code']} · ${_money.format(_n(t['balance_amount_lc']))}', e ? 'bill' : 'ใบตั้งหนี้',
                t['payment_hold'] == true, () => _setHold(vendor: false, row: t, hold: t['payment_hold'] != true)),
        ],
      ]),
    );
  }

  Widget _holdLine(String text, String kind, bool held, VoidCallback onTap) => Container(
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: ImKit.line))),
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          SizedBox(width: 80, child: Text(kind, style: const TextStyle(fontSize: 12, color: ImKit.ink3))),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5), overflow: TextOverflow.ellipsis)),
          if (held) ImKit.chip(_isEnglish ? 'on hold' : 'ระงับอยู่', ImKit.redSoft, ImKit.red),
          _btn(held ? (_isEnglish ? 'Release' : 'ปลดระงับ') : (_isEnglish ? 'Hold' : 'ระงับ'), held ? Icons.lock_open : Icons.lock_outline, onTap,
              color: held ? null : ImKit.red),
        ]),
      );

  Widget _kpis(bool e) {
    final runs = _list('runs');
    final ftc = _list('files_to_create');
    final files = _list('files').where((f) => f['status'] == 'Active' && (f['cleared_count'] ?? 0) < (f['row_count'] ?? 0)).toList();
    final failedOpen = _list('files').fold<int>(0, (s, f) => s + ((f['failed_open_count'] as num?)?.toInt() ?? 0));
    final pend = _list('bank_changes').where((c) => c['status'] == 'Pending').length;
    return kKpis([
      ImKpi(e ? 'Awaiting release' : 'รอปล่อยจ่าย', _money.format(runs.fold(0.0, (s, r) => s + _n(r['net_amount_lc']))),
          e ? '${runs.length} runs' : '${runs.length} ใบ', onTap: () => kJumpTo(0)),
      ImKpi(e ? 'Files to create' : 'ไฟล์โอนรอสร้าง', '${ftc.length}',
          _money.format(ftc.fold(0.0, (s, f) => s + _n(f['total_amount']))), warn: ftc.isNotEmpty, onTap: () => kJumpTo(1)),
      ImKpi(e ? 'Cheques to print' : 'เช็ครอพิมพ์', '${_list('cheques').length}', e ? 'never printed' : 'ยังไม่เคยพิมพ์', onTap: () => kJumpTo(2)),
      ImKpi(e ? 'Files at the bank' : 'ไฟล์รอธนาคาร', '${files.length}',
          failedOpen > 0 ? (e ? '$failedOpen failed transfer(s) to handle' : 'โอนไม่สำเร็จรอจัดการ $failedOpen') : (e ? 'locked, not fully cleared' : 'ล็อกแล้ว ยังเคลียร์ไม่ครบ'),
          warn: failedOpen > 0, onTap: () => kJumpTo(3)),
      ImKpi(e ? 'Bank changes pending' : 'บัญชีผู้ขายรออนุมัติ', '$pend', e ? 'transfers blocked' : 'โอนให้ผู้ขายนั้นไม่ได้', warn: pend > 0, onTap: () => kJumpTo(4)),
      ImKpi(e ? 'On hold' : 'ระงับการจ่าย', '${_list('hold_vendors').length + _list('hold_invoices').length}',
          e ? 'vendors + bills' : 'ผู้ขาย + ใบตั้งหนี้', onTap: () => kJumpTo(5)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final canEdit = MenuScope.of(context)?.canEdit ?? true;
    _canEdit = canEdit;
    final p = _policy;
    final releasers = [for (final r in (p['releasers'] as List? ?? const [])) '${r['user_name']}'];

    Widget body;
    if (_loading && _data.isEmpty) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = kPage(
          header: kHeaderBar(
            title: e ? 'Payment release center' : 'ศูนย์ปล่อยจ่าย',
            badges: [
              if (p['require_releaser'] == true)
                Tooltip(
                  message: '${e ? 'Releasers' : 'ผู้ปล่อยจ่าย'}: ${releasers.join(', ')}',
                  child: ImKit.chip(
                      p['is_releaser'] == true ? (e ? 'You are a releaser' : 'คุณเป็นผู้ปล่อยจ่าย') : (e ? 'Separate releaser required' : 'ต้องใช้ผู้ปล่อยจ่ายแยก'),
                      p['is_releaser'] == true ? ImKit.okSoft : ImKit.goldSoft,
                      p['is_releaser'] == true ? ImKit.ok : ImKit.amber),
                ),
              if (!canEdit) ImKit.chip(e ? 'View only' : 'ดูอย่างเดียว', const Color(0xFFF0F2F4), ImKit.ink2),
            ],
            acts: const <DocBarAction>[],
            busy: _busy || _loading,
          ),
          top: _kpis(e),
          sections: [
            (0, e ? 'Release' : 'ปล่อยจ่าย', _runsCard(e)),
            (1, e ? 'Files to create' : 'ไฟล์รอสร้าง', _filesToCreateCard(e)),
            (2, e ? 'Cheques' : 'เช็ค', _chequesCard(e)),
            (3, e ? 'Bank files' : 'ไฟล์โอน', _filesCard(e)),
            (4, e ? 'Vendor bank' : 'บัญชีผู้ขาย', _bankCard(e)),
            (5, e ? 'Holds' : 'ระงับจ่าย', _holdCard(e)),
          ],
        );
    }

    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: ScreenTheme.of(context).bar,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: _busy ? null : _load),
          const SizedBox(width: 4),
        ],
      ),
      body: body,
    );
  }
}

/// เลือกประเภทเอกสารจ่ายชำระ + บันทึกร่าง / Post
class _ReleaseDialog extends StatefulWidget {
  final Map<String, dynamic> run;
  final List<Map<String, dynamic>> types;
  final bool isEnglish;
  const _ReleaseDialog({required this.run, required this.types, required this.isEnglish});

  @override
  State<_ReleaseDialog> createState() => _ReleaseDialogState();
}

class _ReleaseDialogState extends State<_ReleaseDialog> {
  late int _docId = widget.types.first['id'] as int;
  static final _money = NumberFormat('#,##0.00');

  String _typeName(Map<String, dynamic> t) {
    final en = '${t['doc_name_eng'] ?? ''}'.trim();
    return '${t['doc_code']}  ${widget.isEnglish && en.isNotEmpty ? en : t['doc_name_thai'] ?? ''}';
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final r = widget.run;
    return AlertDialog(
      title: Text('${e ? 'Release' : 'ปล่อยจ่าย'} ${r['run_number'] ?? ''}'),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e ? 'Payment document type' : 'ประเภทเอกสารจ่ายชำระ', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
          DropdownButton<int>(
            isExpanded: true,
            value: _docId,
            items: [
              for (final t in widget.types)
                DropdownMenuItem(value: t['id'] as int, child: Text(_typeName(t), style: const TextStyle(fontSize: 13.5))),
            ],
            onChanged: (v) => setState(() => _docId = v ?? _docId),
          ),
          const SizedBox(height: 10),
          Text(
              e
                  ? 'Creates ${r['vendor_count']} payment(s), one per vendor · net ${_money.format(double.tryParse('${r['net_amount_lc']}') ?? 0)}'
                  : 'ระบบสร้างใบจ่ายชำระ ${r['vendor_count']} ใบ (1 ใบต่อผู้ขาย) · ยอดสุทธิ ${_money.format(double.tryParse('${r['net_amount_lc']}') ?? 0)}',
              style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 4),
          Text(
              e
                  ? 'Transfers then wait in "Bank files to create"; cheques appear in "Cheques to print".'
                  : 'รายการโอนจะไปรอที่ "ไฟล์โอนรอสร้าง" ส่วนเช็คไปที่ "เช็ครอพิมพ์"',
              style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(e ? 'Back' : 'กลับ')),
        OutlinedButton(onPressed: () => Navigator.pop(context, (docId: _docId, post: false)), child: Text(e ? 'Save as draft' : 'บันทึกร่าง')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.green[700]),
          onPressed: () => Navigator.pop(context, (docId: _docId, post: true)),
          child: Text(e ? 'Save & post' : 'บันทึกและ Post', style: const TextStyle(color: Colors.white)),
        ),
      ],
    );
  }
}
