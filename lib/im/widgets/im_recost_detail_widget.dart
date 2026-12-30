// lib/im/widgets/im_recost_detail_widget.dart — รายละเอียดใบคำนวณต้นทุนใหม่ (ต้นทุน C2 ขั้นที่ 3)
// รูปแบบเดียวกับหน้ารายละเอียดเอกสารมาตรฐาน (ใบขอซื้อ / ใบปรับมูลค่าสินค้า im_cost_adj_detail_widget.dart):
//   การ์ดข้อมูลเอกสาร 4 กลุ่มสี (fix ด้านบน ย่อได้) · การ์ดรายการแบบตารางกริด (ช่อง 36) · แผงอนุมัติ · ประวัติ · การ์ดสรุปยอด
//   ปุ่มของเอกสารอยู่บน AppBar ของหน้าจอแม่ (DocAppBarActions) · บัญชีฝั่งตรงข้ามเลือกด้วยหน้าค้นหาบัญชีของบรรทัด (showGlLineAccountPicker)
// บรรทัดมาจากปุ่ม "คำนวณข้อเสนอ" (คิดต้นทุนจ่ายใหม่ตามลำดับวันที่ตั้งแต่วันที่เริ่มคำนวณ) ไม่เพิ่มเอง · บันทึก = backend คิดใหม่อีกครั้ง
// หลังโพสต์แสดงเอกสารสินค้า/รายการบัญชีต่อคลัง · backend: controllers/im/imRecostController.js
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../cd/models/cd_branch.dart';
import '../../cd/services/cd_branch_service.dart';
import '../../cd/widgets/cd_user_branch_picker.dart';
import '../../gl/models/gl_account.dart';
import '../../gl/services/gl_account_service.dart';
import '../../gl/widgets/gl_journal_preview.dart';
import '../../gl/widgets/gl_line_account_dims.dart';
import '../../sa/models/sa_doc_approval.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/models/sa_module_document.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import 'im_print_set_dialog.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_doc_approval_panel.dart';
import '../../sa/widgets/sa_doc_list_kit.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../utils/date_utils.dart';
import '../services/im_cost_adj_service.dart' show imCostAdjStatusLabel;
import '../services/im_recost_service.dart';
import '../services/im_transaction_service.dart';

class ImRecostDetailWidget extends StatefulWidget {
  final int? transactionId;
  final bool viewOnly;
  final int resetKey;
  final VoidCallback onSaveSuccess;
  final VoidCallback onCancel;
  final bool canDelete;
  final DocAppBarActions? actions;

  const ImRecostDetailWidget({
    super.key,
    required this.transactionId,
    this.viewOnly = false,
    this.resetKey = 0,
    required this.onSaveSuccess,
    required this.onCancel,
    this.canDelete = true,
    this.actions,
  });

  @override
  State<ImRecostDetailWidget> createState() => _State();
}

double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
// บรรทัดเอกสารสินค้าเดิมที่ต้นทุนเปลี่ยน — ค่าทั้งหมดมาจาก backend แก้ได้เฉพาะบัญชีฝั่งตรงข้าม
class _Line {
  final Map<String, dynamic> j;
  int? accountId;
  String? accountCode, accountName;
  _Line(this.j, bool en)
      : accountId = j['counter_account_id'] as int?,
        accountCode = j['account_code'] as String?,
        accountName = (en && '${j['account_name_eng'] ?? ''}'.isNotEmpty ? j['account_name_eng'] : j['account_name_thai']) as String?;
  String get key => '${j['src_detail_id']}|${j['side']}|${j['warehouse_id']}';
  String get code => '${j['item_code'] ?? ''}';
  String name(bool en) => '${(en && '${j['item_name_en'] ?? ''}'.trim().isNotEmpty ? j['item_name_en'] : j['item_name_th']) ?? ''}';
  bool get isTransfer => j['src_sys_doc_type'] == '70';
  bool get perpetual => j['gl_mode'] == 'PERPETUAL';
  double get diff => _n(j['diff']);
  void dispose() {}
}

class _State extends State<ImRecostDetailWidget> implements DocAppBarActionsHost {
  final _service = ImRecostService();
  final _fmt = NumberFormat('#,##0.00');
  final _fmt4 = NumberFormat('#,##0.####');
  final _dateFmt = DateFormat('dd/MM/yyyy');
  bool _isEnglish = false;
  bool _isLoading = false, _isSaving = false;
  bool _headerExpanded = true;

  int? _id;
  String _docNo = 'AUTO';
  DateTime _docDate = DateTime.now();
  DateTime _fromDate = DateTime(DateTime.now().year, DateTime.now().month, 1);
  bool _stale = false, _proposing = false;
  List<Map<String, dynamic>> _skipped = []; // กลุ่ม FIFO ที่ระบบไม่คิด (เหตุผล)
  List<Account> _accounts = [];
  String _status = 'Draft';
  String? _voidReason, _voidDate, _glDocNos, _imDocNos;
  int? _branchId;
  final _descCtrl = TextEditingController();
  List<_Line> _lines = [];
  List<Map<String, dynamic>> _warehouses = [];
  List<DocApprovalStep> _approvals = [];
  String? _approvalMode;
  DocBlock? _reverseBlock, _voidBlock, _deleteBlock;
  List<DocReverseLog> _history = [];
  List<GlJournalLine>? _journal, _voidJournal;
  String? _journalErr;

  static const _sysDocType = '79';
  List<ModuleDocument> _docTypes = [];
  ModuleDocument? _docType;
  List<Branch> _branches = [];

  bool get _isReadOnly => widget.viewOnly || _status != 'Draft';
  bool get _posted => _status == 'Posted' || _status == 'Void';

  @override
  void initState() {
    super.initState();
    widget.actions?.attach(this);
    _load();
  }

  @override
  void didUpdateWidget(covariant ImRecostDetailWidget old) {
    super.didUpdateWidget(old);
    if (widget.actions != old.actions) {
      old.actions?.detach(this);
      widget.actions?.attach(this);
    }
    if (widget.transactionId != old.transactionId || widget.resetKey != old.resetKey) _load();
  }

  @override
  void dispose() {
    widget.actions?.detach(this);
    _descCtrl.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  void _disposeLines() {
    final old = _lines;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final l in old) {
        l.dispose();
      }
    });
  }

  Future<void> _load() async {
    final e = _isEnglish;
    setState(() => _isLoading = true);
    try {
      if (_docTypes.isEmpty) {
        _docTypes = (await ImTransactionService().fetchDocTypesByUser()).where((d) => d.isDocType && d.sysDocType == _sysDocType).toList();
      }
      if (_branches.isEmpty) {
        try {
          _branches = await BranchService().fetchActiveRows();
        } catch (_) {}
      }
      _journal = null;
      _voidJournal = null;
      _journalErr = null;
      if (widget.transactionId == null) {
        _id = null;
        _docType = _docTypes.isNotEmpty ? _docTypes.first : null;
        _docNo = 'AUTO';
        _docDate = DateTime.now();
        _fromDate = DateTime(DateTime.now().year, DateTime.now().month, 1);
        _stale = false;
        _status = 'Draft';
        _voidReason = _voidDate = _glDocNos = _imDocNos = null;
        _branchId = defaultDocBranchId();
        _descCtrl.clear();
        _approvals = [];
        _approvalMode = null;
        _reverseBlock = _voidBlock = _deleteBlock = null;
        _history = [];
        _warehouses = [];
        _disposeLines();
        _lines = [];
      } else {
        final d = await _service.fetchRow(widget.transactionId!);
        _id = d['id'] as int;
        _docType = _docTypes.where((x) => x.id == d['doc_id']).firstOrNull ??
            ModuleDocument.fromJson({'id': d['doc_id'], 'doc_code': d['doc_code'], 'doc_name_thai': d['doc_name_thai'] ?? '', 'doc_name_eng': d['doc_name_eng'] ?? '', 'sys_doc_type': _sysDocType, 'is_doc_type': true});
        _docNo = '${d['doc_no']}';
        _docDate = parseLocalDate(d['doc_date_txt'] ?? d['doc_date']);
        _fromDate = parseLocalDate(d['from_date_txt'] ?? d['from_date']);
        _stale = d['stale'] == true;
        _skipped = ((d['skipped'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _status = '${d['status']}';
        _voidReason = d['void_reason'] as String?;
        _voidDate = d['void_date'] == null ? null : _dateFmt.format(parseLocalDate(d['void_date']));
        _glDocNos = d['gl_doc_nos'] as String?;
        _imDocNos = d['im_doc_nos'] as String?;
        _branchId = d['branch_id'] as int?;
        _descCtrl.text = '${d['description'] ?? ''}';
        _approvals = DocApprovalStep.listFromJson(d['approvals']);
        _approvalMode = d['approval_mode'] as String?;
        _reverseBlock = DocBlock.fromJson(d['reverse_block']);
        _voidBlock = DocBlock.fromJson(d['void_block']);
        _deleteBlock = DocBlock.fromJson(d['delete_block']);
        _history = DocReverseLog.listFromJson(d['reverse_history']);
        _warehouses = ((d['warehouses'] as List?) ?? const []).cast<Map<String, dynamic>>();
        final posted = _status == 'Posted' || _status == 'Void';
        _disposeLines();
        _lines = [for (final l in (d['lines'] as List).cast<Map<String, dynamic>>()) _Line(l, e)];
        if (posted) _loadJournal();
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Error: $ex' : 'เกิดข้อผิดพลาด: $ex')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
      _markClean();
    }
  }

  Future<void> _loadJournal() async {
    if (_id == null) return;
    try {
      final j = await _service.preview(_id!);
      if (!mounted) return;
      setState(() {
        _journal = GlJournalLine.listFromJson(j['journal']);
        _voidJournal = j['void_journal'] == null ? null : GlJournalLine.listFromJson(j['void_journal']);
        _journalErr = null;
      });
    } catch (ex) {
      if (mounted) setState(() => _journalErr = '$ex'.replaceFirst('Exception: ', ''));
    }
  }

  void _warn(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: Colors.orange));
  }

  String _ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  // คำนวณข้อเสนอ: คิดต้นทุนจ่ายใหม่ตั้งแต่วันที่เริ่มคำนวณ — เก็บบัญชีฝั่งตรงข้ามที่ผู้ใช้เลือกไว้ของบรรทัดเดิม
  Future<void> _propose() async {
    final e = _isEnglish;
    setState(() => _proposing = true);
    try {
      final r = await _service.propose(_ymd(_fromDate));
      if (!mounted) return;
      final keep = {for (final l in _lines) l.key: l};
      _disposeLines();
      setState(() {
        _lines = [
          for (final j in (r['lines'] as List).cast<Map<String, dynamic>>())
            () {
              final n = _Line(j, e);
              final old = keep[n.key];
              if (old != null) {
                n.accountId = old.accountId;
                n.accountCode = old.accountCode;
                n.accountName = old.accountName;
              }
              return n;
            }(),
        ];
        _stale = false;
        _skipped = ((r['skipped'] as List?) ?? const []).cast<Map<String, dynamic>>();
        // วันที่ลงรายการต้องไม่ก่อนเอกสารที่ปรับ
        for (final l in _lines) {
          final d = parseLocalDate(l.j['src_doc_date']);
          if (d.isAfter(_docDate)) _docDate = d;
        }
      });
      if (_lines.isEmpty) _warn(e ? 'No cost difference from this date' : 'ไม่พบผลต่างของต้นทุนตั้งแต่วันที่นี้');
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _proposing = false);
    }
  }

  // เอกสารลงย้อนวันที่ — ช่วยเลือกวันที่เริ่มคำนวณ
  Future<void> _showBackdated() async {
    final e = _isEnglish;
    List<Map<String, dynamic>> rows;
    try {
      rows = await _service.backdated();
    } catch (ex) {
      return _warn('$ex'.replaceFirst('Exception: ', ''));
    }
    if (!mounted) return;
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Back-dated documents (average-cost items)' : 'เอกสารลงย้อนวันที่ (สินค้าต้นทุนเฉลี่ย)'),
        content: SizedBox(
          width: 560,
          child: rows.isEmpty
              ? Text(e ? 'None found' : 'ไม่พบ')
              : SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (final r in rows)
                      ListTile(
                        dense: true,
                        title: Text('${r['doc_no']}  ${_dateFmt.format(parseLocalDate(r['doc_date']))}'),
                        subtitle: Text(e
                            ? 'Posted after ${r['later_count']} later-dated document(s)${r['backdate_confirmed_by'] == null ? '' : ' - confirmed by ${r['backdate_confirmed_by']}'}'
                            : 'โพสต์หลังเอกสารที่วันที่หลังกว่า ${r['later_count']} ใบ${r['backdate_confirmed_by'] == null ? '' : ' - ยืนยันโดย ${r['backdate_confirmed_by']}'}'),
                        trailing: TextButton(
                            onPressed: () => Navigator.pop(ctx, parseLocalDate(r['doc_date'])), child: Text(e ? 'Start from this date' : 'เริ่มจากวันนี้')),
                      ),
                  ]),
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Close' : 'ปิด'))],
      ),
    );
    if (picked != null && mounted) setState(() => _fromDate = picked);
  }

  Future<void> _pickLineAccount(_Line l) async {
    if (_isReadOnly || l.isTransfer) return;
    if (_accounts.isEmpty) {
      try {
        _accounts = await Provider.of<AccountService>(context, listen: false).fetchRows();
      } catch (_) {}
    }
    if (!mounted) return;
    final a = await showGlLineAccountPicker(context, _accounts);
    if (a == null) return;
    setState(() {
      l.accountId = a.id;
      l.accountCode = a.accountCode;
      l.accountName = _isEnglish && a.accountNameEng.isNotEmpty ? a.accountNameEng : a.accountNameThai;
    });
  }

  // ── บันทึก ─────────────────────────────────────────────────────
  Map<String, dynamic> _savePayload() => {
        'doc_id': _docType?.id,
        'doc_date': _ymd(_docDate),
        'from_date': _ymd(_fromDate),
        'branch_id': _branchId,
        'description': _descCtrl.text.trim(),
        'counters': {for (final l in _lines) if (!l.isTransfer) l.key: l.accountId},
      };

  bool _validate() {
    final e = _isEnglish;
    if (_docType == null) {
      _warn(e ? 'Please select a document type' : 'กรุณาเลือกประเภทเอกสาร');
      return false;
    }
    if (_fromDate.isAfter(_docDate)) {
      _warn(e ? 'The recost start date must not be after the posting date' : 'วันที่เริ่มคำนวณต้องไม่หลังวันที่ลงรายการ');
      return false;
    }
    if (_lines.isEmpty) {
      _warn(e ? 'Press Calculate first; there must be at least 1 line' : 'กด "คำนวณข้อเสนอ" ก่อน ต้องมีอย่างน้อย 1 บรรทัด');
      return false;
    }
    for (final l in _lines) {
      if (l.perpetual && !l.isTransfer && l.accountId == null) {
        _warn(e ? '${l.code} ${l.j['src_doc_no']}: choose the counter account' : '${l.code} ${l.j['src_doc_no']}: กรุณาเลือกบัญชีฝั่งตรงข้าม');
        return false;
      }
    }
    return true;
  }

  Future<int?> _persist() async {
    final p = _savePayload();
    final r = _id == null ? await _service.create(p) : await _service.update(_id!, p);
    return r['id'] as int?;
  }

  Future<void> _save() async {
    final e = _isEnglish;
    if (!_validate()) return;
    setState(() => _isSaving = true);
    try {
      await _persist();
      _markClean();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Saved' : 'บันทึกสำเร็จ')));
        widget.onSaveSuccess();
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${e ? 'Save failed' : 'บันทึกล้มเหลว'}: ${'$ex'.replaceFirst('Exception: ', '')}'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _submit() async {
    final e = _isEnglish;
    final menuId = MenuScope.of(context)?.id;
    if (!_validate()) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Confirm Submit for Approval' : 'ยืนยันการส่งอนุมัติ'),
        content: Text(e ? 'Submit $_docNo for approval?' : 'ส่งอนุมัติ $_docNo?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Submit' : 'ส่งอนุมัติ')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _isSaving = true);
    try {
      final id = isDirty || _id == null ? await _persist() : _id;
      await _service.submit(id!, menuId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Submitted for approval' : 'ส่งอนุมัติสำเร็จ')));
      if (_id == null) {
        widget.onSaveSuccess();
      } else {
        await _load();
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      if (_id != null) await _load();
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _post() async {
    final e = _isEnglish;
    setState(() => _isSaving = true);
    List<GlJournalLine> j;
    try {
      j = GlJournalLine.listFromJson((await _service.preview(_id!))['journal']);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      return;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Post $_docNo' : 'โพสต์ $_docNo'),
        content: SizedBox(
          width: (MediaQuery.of(context).size.width * 0.7).clamp(320.0, 820.0),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(e
                  ? 'Stock value of each item and warehouse changes by the total difference and its average cost is recalculated (one inventory document per warehouse). The original documents are not changed. The system recalculates again and stops if anything moved since saving.'
                  : 'มูลค่าคงเหลือของแต่ละสินค้า × คลังเปลี่ยนตามผลต่างรวม และคิดต้นทุนเฉลี่ยใหม่ (เอกสารสินค้าแยกต่อคลัง) ไม่แก้เอกสารเดิม · ระบบคำนวณอีกครั้งและหยุดถ้ามีการเคลื่อนไหวหลังบันทึก'),
              const SizedBox(height: 12),
              if (j.isEmpty) Text(e ? 'Periodic lines only — no journal' : 'มีเฉพาะบรรทัดแบบ Periodic — ไม่มีรายการบัญชี', style: const TextStyle(fontWeight: FontWeight.w600)) else GlJournalPreview(lines: j, isEnglish: e),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Post' : 'โพสต์')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _isSaving = true);
    try {
      await _service.post(_id!);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Posted' : 'โพสต์สำเร็จ')));
      await _load();
      if (mounted) await autoOpenPrintSetAfterPost(context, module: 'RCO', recordId: _id); // D6
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _reasonAction({required String title, required String message, required String confirmLabel, required Color color,
      required Future<void> Function(String reason) action, bool closeAfter = false}) async {
    final e = _isEnglish;
    final reason = await showDocReasonDialog(context, isEnglish: e, title: title, message: message, confirmLabel: confirmLabel, confirmColor: color);
    if (reason == null || !mounted) return;
    setState(() => _isSaving = true);
    try {
      await action(reason);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Done' : 'สำเร็จ')));
      closeAfter ? widget.onSaveSuccess() : await _load();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _reverse() {
    final e = _isEnglish;
    _reasonAction(
      title: e ? 'Reverse to Draft' : 'ถอยเป็นร่าง',
      message: _status == 'Posted'
          ? (e
              ? 'Restore the previous average costs exactly, and remove the inventory documents and journals? You can recalculate and post again with the same numbers.'
              : 'คืนต้นทุนเฉลี่ยเดิมตรงตัว และลบเอกสารสินค้าและรายการบัญชีที่สร้าง? คำนวณใหม่แล้วโพสต์อีกครั้งได้ด้วยเลขที่เดิม')
          : (e ? 'Reverse to draft? Pending approvals are skipped; submit again after editing.' : 'ถอยเป็นร่าง? ผู้อนุมัติที่ยังไม่ตัดสินจะถูกข้าม แก้ไขแล้วส่งอนุมัติใหม่'),
      confirmLabel: e ? 'Reverse to Draft' : 'ถอยเป็นร่าง',
      color: Colors.orange[800]!,
      action: (r) => _service.reverse(_id!, r),
    );
  }

  void _voidDoc() {
    final e = _isEnglish;
    _reasonAction(
      title: e ? 'Void Inventory Recost' : 'ยกเลิกใบคำนวณต้นทุนใหม่',
      message: e
          ? 'Take the differences back out of the stock now on hand today, with reversing journals?'
          : 'หักผลต่างคืนจากคงเหลือปัจจุบัน ณ วันนี้ และกลับรายการบัญชี?',
      confirmLabel: e ? 'Void' : 'ยกเลิกเอกสาร',
      color: Colors.red[700]!,
      action: (r) => _service.voidDoc(_id!, r),
    );
  }

  void _deleteDoc() {
    final e = _isEnglish;
    _reasonAction(
      title: e ? 'Delete' : 'ลบใบคำนวณต้นทุนใหม่',
      message: e ? 'Delete this draft? It is kept as Deleted for audit.' : 'ลบร่างนี้? ระบบเก็บไว้ด้วยสถานะ "ลบแล้ว" เพื่อตรวจสอบ',
      confirmLabel: e ? 'Delete' : 'ลบ',
      color: Colors.red[700]!,
      action: (r) => _service.delete(_id!, r),
      closeAfter: true,
    );
  }

  // ── ปุ่มบน AppBar ────────────────────────────────────────────
  List<DocBarAction> _barActions(BuildContext context, bool en) {
    final perm = MenuScope.of(context);
    final canCreate = perm?.canCreate ?? true;
    final busy = _isSaving;
    VoidCallback? guard(DocBlock? b, VoidCallback f) => b != null || busy ? null : f;
    final editable = _status == 'Draft' && !widget.viewOnly;
    final a = <DocBarAction>[];
    // ชุดพิมพ์ (user 2026-12-30): ใบสำคัญ GL ของเอกสาร — มีหลังโพสต์เท่านั้น
    if (_id != null && (_status == 'Posted' || _status == 'Void') && (perm?.canPrint ?? true)) {
      a.add(DocBarAction.secondary(en ? 'Print' : 'พิมพ์', () => showImPrintSetDialog(context, module: 'RCO', recordId: _id!), DocBarColors.save));
    }
    if (editable && _id != null && widget.canDelete) {
      a.add(DocBarAction.secondary(en ? 'Delete' : 'ลบ', guard(_deleteBlock, _deleteDoc), DocBarColors.delete, tooltip: _deleteBlock?.text(en)));
    }
    if (['Submitted', 'Approved', 'Posted'].contains(_status) && _id != null && !widget.viewOnly && widget.canDelete) {
      a.add(DocBarAction.secondary(en ? 'Reverse to Draft' : 'ถอยเป็นร่าง', guard(_reverseBlock, _reverse), DocBarColors.reverse, tooltip: _reverseBlock?.text(en)));
    }
    if (editable) {
      a.add(DocBarAction.secondary(en ? 'Save' : 'บันทึก', busy ? null : _save, DocBarColors.save));
      a.add(DocBarAction.primary(en ? 'Submit' : 'ส่งอนุมัติ', busy ? null : _submit, DocBarColors.submit));
    }
    if (_status == 'Approved' && canCreate && !widget.viewOnly) {
      a.add(DocBarAction.primary(en ? 'Post' : 'โพสต์', busy ? null : _post, DocBarColors.post));
    }
    if (_status == 'Posted' && !widget.viewOnly && widget.canDelete) {
      a.add(DocBarAction.primary(en ? 'Void' : 'ยกเลิก', guard(_voidBlock, _voidDoc), DocBarColors.voidBg, tooltip: _voidBlock?.text(en)));
    }
    return a;
  }

  @override
  Widget buildAppBarActions(BuildContext context, bool en) =>
      _isLoading ? const SizedBox.shrink() : buildDocBarActions(context, _barActions(context, en), busy: _isSaving, isEnglish: en);

  String? _cleanFingerprint;
  String _formFingerprint() => docFingerprint([_savePayload()]);
  void _markClean() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _cleanFingerprint = _formFingerprint();
      });

  @override
  bool get isDirty {
    if (_isLoading || _isSaving || widget.viewOnly || _status != 'Draft') return false;
    return _cleanFingerprint != null && _cleanFingerprint != _formFingerprint();
  }

  // ── รูปแบบช่อง (เหมือนหน้ารายละเอียดเอกสารมาตรฐาน) ─────────────
  static const _gDoc = Color(0xFF1E5AA8);
  static const _gParty = Color(0xFF1F7A4D);
  static const _gFin = Color(0xFFB45309);
  static const _gMore = Color(0xFF5B6B7C);
  static const _hAuto = Color(0xFFE3EEFA);
  static const _hRo = Color(0xFFEEF0F2);
  static const _errRed = Color(0xFFC62828);
  static const _ink2 = Color(0xFF4A5562);
  static const double _hFieldH = 40;
  static const double _cellH = 36;
  static const _numStyle = TextStyle(fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]);
  Icon get _calIcon => Icon(Icons.calendar_today, size: 16, color: ScreenTheme.of(context).bar);
  Icon get _searchIcon => Icon(Icons.search, size: 18, color: ScreenTheme.of(context).bar);

  InputDecoration _hDec(String label, {bool req = false, bool auto = false, bool forcedReadOnly = false, Widget? suffixIcon}) {
    final ro = _isReadOnly || forcedReadOnly;
    return InputDecoration(
      label: req ? Text.rich(TextSpan(text: label, children: const [TextSpan(text: ' *', style: TextStyle(color: _errRed))])) : Text(label),
      border: const OutlineInputBorder(),
      isDense: false,
      constraints: const BoxConstraints.tightFor(height: _hFieldH),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      suffixIcon: suffixIcon,
      suffixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 24, maxHeight: 24),
      filled: ro || auto,
      fillColor: ro ? _hRo : _hAuto,
      errorStyle: const TextStyle(height: 0, fontSize: 0),
    );
  }

  Widget _cBox(String text, {bool right = true, bool bold = false, Color? fill, Color? color, String? tip}) {
    final f = fill ?? _hRo;
    final box = Container(
      height: _cellH,
      alignment: right ? Alignment.centerRight : Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(color: f, border: Border.all(color: f == _hAuto ? const Color(0xFF8FB0D6) : const Color(0xFFC3C9D0)), borderRadius: BorderRadius.circular(4)),
      child: Text(text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _numStyle.copyWith(fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: color ?? (f == _hRo ? _ink2 : Colors.black87))),
    );
    return tip == null ? box : Tooltip(message: tip, child: box);
  }

  Widget _chip(String text, Color fg, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg), overflow: TextOverflow.ellipsis),
      );

  Widget _groupLabel(int no, String title, Color color) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 18,
          height: 18,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(9)),
          child: Text('$no', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(title, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)),
      ]);

  Widget _card(String title, List<Widget> children, {List<Widget> chips = const [], List<Widget> actions = const []}) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ...chips,
                ]),
              ),
              for (final a in actions) ...[const SizedBox(width: 8), a],
            ]),
            const SizedBox(height: 10),
            ...children,
          ]),
        ),
      );

  Widget _gridTable({required List<(String, double, int, bool)> cols, required String Function(int group) groupTitle, required List<List<Widget>> rows, List<Widget>? footer, Widget? empty}) {
    const gap = 6.0;
    return LayoutBuilder(builder: (context, cons) {
      final fixed = cols.fold<double>(0, (s, c) => s + c.$2) + gap * (cols.length - 1);
      final flexN = cols.where((c) => c.$2 == 0).length;
      final free = cons.maxWidth - fixed;
      final flexW = flexN == 0 ? 0.0 : (free / flexN > 160 ? free / flexN : 160.0);
      final tableW = fixed + flexW * flexN;
      double w((String, double, int, bool) c) => c.$2 == 0 ? flexW : c.$2;
      Widget cells(List<Widget> ws) => Row(children: [
            for (var i = 0; i < cols.length; i++) ...[
              if (i > 0) const SizedBox(width: gap),
              SizedBox(width: w(cols[i]), child: Align(alignment: cols[i].$4 ? Alignment.centerRight : Alignment.centerLeft, child: i < ws.length ? ws[i] : null)),
            ],
          ]);
      Color gc(int g) => g == 1 ? _gDoc : g == 2 ? _gParty : g == 3 ? _gFin : _gMore;
      final groupRow = <Widget>[];
      var i = 0;
      while (i < cols.length) {
        var j = i;
        var span = w(cols[i]);
        while (j + 1 < cols.length && cols[j + 1].$3 == cols[i].$3) {
          j++;
          span += gap + w(cols[j]);
        }
        if (i > 0) groupRow.add(const SizedBox(width: gap));
        final g = cols[i].$3;
        groupRow.add(SizedBox(
          width: span,
          child: g == 0
              ? null
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(height: 3, decoration: BoxDecoration(color: gc(g), borderRadius: BorderRadius.circular(2))),
                  const SizedBox(height: 3),
                  _groupLabel(g, groupTitle(g), gc(g)),
                ]),
        ));
        i = j + 1;
      }
      const hd = TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _ink2);
      Widget head((String, double, int, bool) c) {
        final req = c.$1.endsWith(' *');
        final t = req ? c.$1.substring(0, c.$1.length - 2) : c.$1;
        return Tooltip(
          message: t,
          child: Text.rich(TextSpan(text: t, children: [if (req) const TextSpan(text: ' *', style: TextStyle(color: _errRed))]),
              style: hd, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: c.$4 ? TextAlign.right : TextAlign.left),
        );
      }

      final table = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (cols.any((c) => c.$3 != 0)) Row(crossAxisAlignment: CrossAxisAlignment.start, children: groupRow),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFDDE3EA)))),
          child: cells([for (final c in cols) head(c)]),
        ),
        if (rows.isEmpty && empty != null) Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Center(child: empty)),
        for (final r in rows)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
            child: cells(r),
          ),
        if (footer != null && rows.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: const BoxDecoration(color: Color(0xFFF6F8FA), border: Border(top: BorderSide(color: Color(0xFFDDE3EA)))),
            child: cells(footer),
          ),
      ]);
      if (tableW <= cons.maxWidth + 0.5) return table;
      return _HScrollBox(width: tableW, child: table);
    });
  }

  Widget _groupLayout(List<Widget> groups, List<int> flexes) => LayoutBuilder(builder: (context, c) {
        Widget row(List<(Widget, int)> items) => IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < items.length; i++) ...[if (i > 0) const SizedBox(width: 10), Expanded(flex: items[i].$2, child: items[i].$1)],
              ]),
            );
        if (c.maxWidth >= 1150) return row([for (var i = 0; i < groups.length; i++) (groups[i], flexes[i])]);
        if (c.maxWidth >= 640) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < groups.length; i += 2) ...[
              if (i > 0) const SizedBox(height: 10),
              i + 1 < groups.length ? row([(groups[i], 1), (groups[i + 1], 1)]) : groups[i],
            ],
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < groups.length; i++) ...[if (i > 0) const SizedBox(height: 10), groups[i]],
        ]);
      });

  Widget _hRow(List<Widget> children) => Row(children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: children[i])],
      ]);

  Widget _pickBox(String label, {required String? code, required String? name, required String emptyText, VoidCallback? onTap, bool req = false, bool auto = false}) => InkWell(
        onTap: _isReadOnly ? null : onTap,
        child: InputDecorator(
          decoration: _hDec(label, req: req, auto: auto, suffixIcon: _isReadOnly || onTap == null ? null : _searchIcon),
          child: code == null
              ? Text(emptyText, style: TextStyle(color: Colors.grey.shade600), maxLines: 1, overflow: TextOverflow.ellipsis)
              : Text.rich(
                  TextSpan(children: [
                    TextSpan(text: code, style: const TextStyle(fontWeight: FontWeight.bold)),
                    TextSpan(text: '  ${name ?? ''}', style: const TextStyle(color: _ink2)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
        ),
      );

  Widget _itemBox(_Line l) => Tooltip(
        message: '${l.code}  ${l.name(_isEnglish)}  (${l.j['costing'] ?? 'AVG'})',
        child: Container(
          height: _cellH,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          decoration: BoxDecoration(color: _isReadOnly ? _hRo : Colors.white, border: Border.all(color: const Color(0xFFC3C9D0)), borderRadius: BorderRadius.circular(4)),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: l.code, style: const TextStyle(fontWeight: FontWeight.bold)),
              TextSpan(text: '  ${l.name(_isEnglish)}', style: const TextStyle(color: _ink2)),
            ]),
            style: const TextStyle(fontSize: 13),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );

  Widget _accountBox(_Line l) {
    final e = _isEnglish;
    if (l.isTransfer) return _cBox(e ? 'Inventory (both warehouses)' : 'สินค้าคงคลัง (สองคลัง)', right: false);
    if (!l.perpetual) return _cBox(e ? 'Periodic - no journal' : 'Periodic - ไม่ลงบัญชี', right: false);
    final text = l.accountCode == null ? (e ? '— choose —' : '— เลือก —') : '${l.accountCode}  ${l.accountName ?? ''}';
    return InkWell(
      onTap: _isReadOnly ? null : () => _pickLineAccount(l),
      child: Container(
        height: _cellH,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(
            color: _isReadOnly ? _hRo : Colors.white,
            border: Border.all(color: l.accountId == null && !_isReadOnly ? _errRed : const Color(0xFFC3C9D0)),
            borderRadius: BorderRadius.circular(4)),
        child: Row(children: [
          Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
          if (!_isReadOnly) _searchIcon,
        ]),
      ),
    );
  }

  // ── การ์ดข้อมูลเอกสาร ─────────────────────────────────────────
  String _docTypeLabel(ModuleDocument d) => _isEnglish && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai;
  double get _totalDelta => _lines.fold<double>(0, (s, l) => s + l.diff);

  Widget _buildHeaderSection() {
    final e = _isEnglish;
    final branch = findBranch(_branches, _branchId);
    final titleRow = Row(children: [
      Expanded(
        child: Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(e ? 'Document Header' : 'ข้อมูลเอกสาร', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          if (_docNo.isNotEmpty && _docNo != 'AUTO') Text(_docNo, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: ScreenTheme.of(context).ink)),
          docStatusBadge(_status, label: imCostAdjStatusLabel(_status, e)),
        ]),
      ),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10), foregroundColor: Colors.blueGrey.shade800),
        icon: Icon(_headerExpanded ? Icons.expand_less : Icons.expand_more, size: 18),
        label: Text(_headerExpanded ? (e ? 'Collapse' : 'ย่อ') : (e ? 'Expand' : 'ขยาย'), style: const TextStyle(fontSize: 12)),
        onPressed: () => setState(() => _headerExpanded = !_headerExpanded),
      ),
    ]);

    final g1 = docFilterGroup(1, e ? 'Document' : 'เอกสาร', color: _gDoc, [
      DropdownButtonFormField<int>(
        value: _docType?.id,
        isExpanded: true,
        isDense: true,
        decoration: _hDec(e ? 'Document Type' : 'ประเภทเอกสาร', req: true, forcedReadOnly: _id != null),
        items: [
          for (final d in {..._docTypes, if (_docType != null) _docType!}.toList())
            DropdownMenuItem(value: d.id, child: Text('${d.docCode} ${_docTypeLabel(d)}', overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (_isReadOnly || _id != null) ? null : (v) => setState(() => _docType = _docTypes.where((d) => d.id == v).firstOrNull),
      ),
      _hRow([
        InputDecorator(
          decoration: _hDec(e ? 'Doc No.' : 'เลขที่เอกสาร', auto: true, forcedReadOnly: _id != null),
          child: Text(_docNo == 'AUTO' ? (e ? 'Auto' : 'อัตโนมัติ') : _docNo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _docNo == 'AUTO' ? Colors.grey.shade600 : null)),
        ),
        InkWell(
          onTap: _isReadOnly
              ? null
              : () async {
                  final p = await showDatePicker(context: context, initialDate: _docDate, firstDate: DateTime(2000), lastDate: DateTime(2100));
                  if (p != null) setState(() => _docDate = p);
                },
          child: InputDecorator(
            decoration: _hDec(e ? 'Posting Date' : 'วันที่ลงรายการ', req: true, auto: true, suffixIcon: _isReadOnly ? null : _calIcon),
            child: Text(_dateFmt.format(_docDate), maxLines: 1),
          ),
        ),
      ]),
    ]);

    final g2 = docFilterGroup(2, e ? 'Recalculation' : 'การคำนวณ', color: _gParty, [
      _hRow([
        InkWell(
          onTap: _isReadOnly
              ? null
              : () async {
                  final p = await showDatePicker(context: context, initialDate: _fromDate, firstDate: DateTime(2000), lastDate: DateTime(2100));
                  if (p != null) setState(() => _fromDate = p);
                },
          child: InputDecorator(
            decoration: _hDec(e ? 'Recalculate from' : 'คำนวณตั้งแต่วันที่', req: true, auto: true, suffixIcon: _isReadOnly ? null : _calIcon),
            child: Text(_dateFmt.format(_fromDate), maxLines: 1),
          ),
        ),
        InputDecorator(
          decoration: _hDec(e ? 'Scope' : 'ขอบเขต', forcedReadOnly: true),
          child: Text(e ? 'AVG items, all wh.' : 'สินค้า AVG ทุกคลัง', maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ]),
      if (!_isReadOnly)
        Wrap(spacing: 8, runSpacing: 4, children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, backgroundColor: ScreenTheme.of(context).bar),
            icon: _proposing ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.calculate_outlined, size: 16),
            label: Text(e ? 'Calculate' : 'คำนวณข้อเสนอ', style: const TextStyle(fontSize: 12)),
            onPressed: _proposing ? null : _propose,
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
            icon: const Icon(Icons.history, size: 16),
            label: Text(e ? 'Back-dated documents' : 'เอกสารลงย้อนวันที่', style: const TextStyle(fontSize: 12)),
            onPressed: _showBackdated,
          ),
        ]),
    ]);

    final g3 = docFilterGroup(3, e ? 'Cost change' : 'ผลต่างต้นทุน', color: _gFin, [
      InputDecorator(
        decoration: _hDec(e ? 'Total stock value change (THB)' : 'มูลค่าสต็อกเปลี่ยนรวม (บาท)', forcedReadOnly: true),
        child: Text(_fmt.format(_totalDelta), textAlign: TextAlign.right, style: _numStyle.copyWith(fontWeight: FontWeight.bold, color: _totalDelta < 0 ? _errRed : null)),
      ),
      InputDecorator(decoration: _hDec(e ? 'Journals' : 'รายการบัญชี', forcedReadOnly: true), child: Text(_glDocNos ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis)),
    ]);

    final g4 = docFilterGroup(4, e ? 'More' : 'เพิ่มเติม', color: _gMore, [
      _pickBox(
        e ? 'Branch' : 'สาขา',
        code: branch?.branchCode,
        name: branch == null ? null : (e && branch.branchNameEng.isNotEmpty ? branch.branchNameEng : branch.branchNameThai),
        emptyText: e ? '— Branch of each warehouse —' : '— ตามสาขาของคลัง —',
        auto: true,
        onTap: () async {
          final r = await showUserBranchPicker(context, branches: _branches, selectedId: _branchId, isEnglish: e);
          if (r != null && mounted) setState(() => _branchId = r.$2?.id);
        },
      ),
      TextFormField(controller: _descCtrl, readOnly: _isReadOnly, decoration: _hDec(e ? 'Reason / Description' : 'เหตุผล / คำอธิบาย'), onChanged: (_) => setState(() {})),
    ]);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          titleRow,
          const SizedBox(height: 10),
          if (_headerExpanded) _groupLayout([g1, g2, g3, g4], const [10, 10, 10, 12]) else _headerSummary(e),
        ]),
      ),
    );
  }

  Widget _headerSummary(bool e) {
    Widget item(Color c, String label, String value) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4))),
          const SizedBox(width: 6),
          Text('$label ', style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade700)),
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: Text(value, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
        ]);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: const Color(0xFFF6F8FA), borderRadius: BorderRadius.circular(4)),
      child: Wrap(spacing: 22, runSpacing: 6, children: [
        if (_docType != null) item(_gDoc, e ? 'Type' : 'ประเภท', '${_docType!.docCode} ${_docTypeLabel(_docType!)}'),
        item(_gDoc, e ? 'Posting' : 'วันที่ลงรายการ', _dateFmt.format(_docDate)),
        item(_gParty, e ? 'From' : 'คำนวณตั้งแต่', _dateFmt.format(_fromDate)),
        item(_gFin, e ? 'Change' : 'ผลต่าง', _fmt.format(_totalDelta)),
        if (_descCtrl.text.trim().isNotEmpty) item(_gMore, e ? 'Reason' : 'เหตุผล', _descCtrl.text.trim()),
      ]),
    );
  }

  // ── การ์ดรายการ ───────────────────────────────────────────────
  Widget _buildLinesSection() {
    final e = _isEnglish;
    final cols = <(String, double, int, bool)>[
      ('#', 28, 0, false),
      (e ? 'Item' : 'สินค้า', 230, 1, false),
      (e ? 'Wh.' : 'คลัง', 64, 1, false),
      (e ? 'Document' : 'เอกสาร', 140, 2, false),
      (e ? 'Date' : 'วันที่', 86, 2, false),
      (e ? 'Qty' : 'จำนวน', 80, 2, true),
      (e ? 'Recorded unit' : 'ต้นทุนเดิม/หน่วย', 110, 3, true),
      (e ? 'New unit' : 'ต้นทุนใหม่/หน่วย', 110, 3, true),
      (e ? 'Recorded value' : 'มูลค่าเดิม', 110, 3, true),
      (e ? 'New value' : 'มูลค่าใหม่', 110, 3, true),
      (e ? 'Stock change' : 'สต็อกเปลี่ยน', 110, 3, true),
      (e ? 'Counter account' : 'บัญชีฝั่งตรงข้าม', 0, 4, false),
    ];
    final rows = <List<Widget>>[];
    double sum = 0;
    for (var i = 0; i < _lines.length; i++) {
      final l = _lines[i];
      final j = l.j;
      sum += l.diff;
      final side = j['side'] == 'IN' ? (e ? ' (in)' : ' (รับโอน)') : '';
      rows.add([
        Text('${i + 1}.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey.shade700)),
        _itemBox(l),
        _cBox('${j['warehouse_code'] ?? ''}', right: false),
        _cBox('${j['src_doc_no'] ?? ''}$side', right: false),
        _cBox(j['src_doc_date'] == null ? '' : _dateFmt.format(parseLocalDate(j['src_doc_date'])), right: false),
        _cBox(_fmt4.format(_n(j['qty']))),
        _cBox(j['book_unit'] == null ? '—' : _fmt4.format(_n(j['book_unit']))),
        _cBox(j['new_unit'] == null ? '—' : _fmt4.format(_n(j['new_unit'])), fill: _hAuto),
        _cBox(_fmt.format(_n(j['book_value']))),
        _cBox(_fmt.format(_n(j['new_value'])), fill: _hAuto),
        _cBox(_fmt.format(l.diff), bold: true, fill: _hAuto, color: l.diff < 0 ? _errRed : null),
        _accountBox(l),
      ]);
    }
    final footer = <Widget>[for (final _ in cols) const SizedBox.shrink()];
    footer[1] = Padding(padding: const EdgeInsets.only(left: 4), child: Text(e ? 'Total ${_lines.length} lines' : 'รวม ${_lines.length} บรรทัด', style: const TextStyle(fontWeight: FontWeight.bold)));
    footer[10] = Padding(padding: const EdgeInsets.only(right: 7), child: Text(_fmt.format(sum), style: _numStyle.copyWith(fontWeight: FontWeight.bold, color: sum < 0 ? _errRed : null)));

    return _card(
      e ? 'Documents with Changed Cost' : 'เอกสารที่ต้นทุนเปลี่ยน',
      chips: [
        _chip(e ? '${_lines.length} lines' : '${_lines.length} บรรทัด', const Color(0xFF1E4F8F), _hAuto),
        if (_stale && !_posted)
          _chip(e ? 'Stock moved since saving - Calculate and save again' : 'มีการเคลื่อนไหวหลังบันทึก - กดคำนวณข้อเสนอแล้วบันทึกใหม่', Colors.white, _errRed)
        else
          _chip(e ? 'Stock change: minus = issue cost was too low' : 'สต็อกเปลี่ยน: ติดลบ = ต้นทุนจ่ายเดิมต่ำไป', const Color(0xFF8A4B00), const Color(0xFFFFF0D9)),
      ],
      [
        _gridTable(
          cols: cols,
          groupTitle: (g) => switch (g) {
            1 => e ? 'Item' : 'สินค้า',
            2 => e ? 'Original document' : 'เอกสารเดิม',
            3 => e ? 'Cost by date order' : 'ต้นทุนตามลำดับวันที่',
            _ => e ? 'Journal' : 'การลงบัญชี',
          },
          rows: rows,
          footer: footer,
          empty: Text(e ? 'No lines - pick the start date and press Calculate' : 'ยังไม่มีบรรทัด - เลือกวันที่เริ่มคำนวณแล้วกด "คำนวณข้อเสนอ"', style: const TextStyle(color: Colors.grey)),
        ),
        if (_skipped.isNotEmpty && !_posted) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFFFF0D9), borderRadius: BorderRadius.circular(6)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e ? 'FIFO items not recalculated' : 'สินค้า FIFO ที่ไม่ได้คำนวณใหม่',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF8A4B00))),
              const SizedBox(height: 4),
              for (final s in _skipped)
                Text('- ${s['item_code'] ?? ''} @${s['warehouse_code'] ?? ''}: ${_skipReason('${s['reason']}', e)}', style: const TextStyle(fontSize: 12.5)),
            ]),
          ),
        ],
      ],
    );
  }

  String _skipReason(String r, bool e) => switch (r) {
        'TRANSFER' => e ? 'has transfers in the period' : 'มีการโอนในช่วงนี้',
        'CONSIGN_RETURN' => e ? 'has consignment returns in the period' : 'มีการคืนสินค้าฝากขายในช่วงนี้',
        'COST_ADJ' => e ? 'has value adjustments in the period' : 'มีใบปรับมูลค่าในช่วงนี้',
        'LANDED_COST' => e ? 'has landed cost allocations in the period' : 'มีใบปันต้นทุนแฝงในช่วงนี้',
        'SHORT_LAYERS' => e ? 'cost layers run short in date order' : 'ชั้นต้นทุนไม่พอเมื่อเรียงตามวันที่',
        'QTY_MISMATCH' => e ? 'replayed quantity does not match stock on hand' : 'จำนวนที่คำนวณไม่ตรงกับคงเหลือปัจจุบัน',
        'PRIOR_RECOST' => e ? 'a posted recost starts later - start from that date or earlier' : 'มีใบคำนวณใหม่ที่โพสต์แล้วเริ่มหลังวันนี้ - เริ่มคำนวณไม่หลังวันที่ของใบนั้น',
        _ => r,
      };

  // หลังโพสต์: เอกสารสินค้า + รายการบัญชีต่อคลัง
  Widget _buildWarehouseSection() {
    final e = _isEnglish;
    final cols = <(String, double, int, bool)>[
      (e ? 'Warehouse' : 'คลังสินค้า', 0, 1, false),
      (e ? 'Inventory doc' : 'เอกสารสินค้า', 150, 2, false),
      (e ? 'Journal' : 'รายการบัญชี', 150, 2, false),
      (e ? 'Stock change' : 'สต็อกเปลี่ยน', 130, 2, true),
      if (_status == 'Void') (e ? 'Reversal journal' : 'รายการกลับ', 150, 3, false),
    ];
    final rows = [
      for (final w in _warehouses)
        [
          _cBox('${w['warehouse_code'] ?? ''}  ${(e && '${w['warehouse_name_en'] ?? ''}'.isNotEmpty ? w['warehouse_name_en'] : w['warehouse_name_th']) ?? ''}', right: false),
          _cBox('${w['im_doc_no'] ?? '—'}', right: false),
          _cBox('${w['gl_doc_no'] ?? '—'}', right: false),
          _cBox(_fmt.format(_n(w['value_delta'])), bold: true, color: _n(w['value_delta']) < 0 ? _errRed : null),
          if (_status == 'Void') _cBox('${w['void_gl_doc_no'] ?? '—'}', right: false),
        ]
    ];
    return _card(e ? 'By Warehouse' : 'แยกตามคลัง', [
      _gridTable(
        cols: cols,
        groupTitle: (g) => switch (g) { 1 => e ? 'Warehouse' : 'คลัง', 2 => e ? 'Posting' : 'การโพสต์', _ => e ? 'Void' : 'ยกเลิก' },
        rows: rows,
        empty: Text(e ? 'No stock value changed' : 'ไม่มีมูลค่าสต็อกที่เปลี่ยน', style: const TextStyle(color: Colors.grey)),
      ),
    ]);
  }

  // ── การ์ดสรุปยอด + รายการบัญชี ─────────────────────────────────
  Widget _buildTotalsSection() {
    final e = _isEnglish;
    final total = _totalDelta;
    final up = _lines.fold<double>(0, (s, l) => s + (l.diff > 0 ? l.diff : 0));
    final down = _lines.fold<double>(0, (s, l) => s + (l.diff < 0 ? -l.diff : 0));
    Widget row(String label, double v, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF33404D)))),
            Text(_fmt.format(v), style: _numStyle.copyWith(fontWeight: FontWeight.w600, color: color)),
          ]),
        );
    final figures = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      row(e ? 'Stock increase (issue cost was too high)' : 'สต็อกเพิ่ม (ต้นทุนจ่ายเดิมสูงไป)', up),
      row(e ? 'Stock decrease (issue cost was too low)' : 'สต็อกลด (ต้นทุนจ่ายเดิมต่ำไป)', down, color: down > 0 ? _errRed : null),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: ScreenTheme.of(context).soft, borderRadius: BorderRadius.circular(6)),
        child: Row(children: [
          Expanded(child: Text(e ? 'Net stock value change (THB)' : 'มูลค่าสต็อกเปลี่ยนสุทธิ (บาท)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: ScreenTheme.of(context).ink))),
          Text(_fmt.format(total), style: _numStyle.copyWith(fontSize: 17, fontWeight: FontWeight.bold, color: total < 0 ? _errRed : ScreenTheme.of(context).ink)),
        ]),
      ),
    ]);
    final hint = Text(
      e
          ? 'Issue costs of average-cost items are worked out again in date order from the start date. Posting changes the stock value by the differences (new average cost per item and warehouse) without changing the original documents. '
              'Perpetual lines get a journal: stock decrease Dr counter account (e.g. COGS) / Cr Inventory, increase the reverse; transfers move value between the two warehouses. Periodic lines adjust stock only.'
          : 'คิดต้นทุนจ่ายของสินค้าต้นทุนเฉลี่ยใหม่ตามลำดับวันที่ตั้งแต่วันที่เริ่มคำนวณ · โพสต์แล้วมูลค่าสต็อกเปลี่ยนตามผลต่าง (ต้นทุนเฉลี่ยใหม่ต่อสินค้า × คลัง) ไม่แก้เอกสารเดิม · '
              'บรรทัดแบบ Perpetual ลงบัญชี: สต็อกลด Dr บัญชีฝั่งตรงข้าม (เช่น ต้นทุนขาย) / Cr สินค้าคงคลัง สต็อกเพิ่มกลับทิศ · การโอนย้ายมูลค่าระหว่างสองคลัง · บรรทัดแบบ Periodic ปรับเฉพาะสต็อก',
      style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade600),
    );
    return _card(e ? 'Summary' : 'สรุปยอด', [
      LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 700
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: hint), const SizedBox(width: 24), SizedBox(width: 380, child: figures)])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [figures, const SizedBox(height: 10), hint]),
      ),
      if (_id != null && _status != 'Draft' && _status != 'Deleted') ...[
        const SizedBox(height: 14),
        Row(children: [
          Text(_posted ? '${e ? 'Journal' : 'รายการบัญชี'} ${_glDocNos ?? ''}' : (e ? 'Journal preview' : 'ตัวอย่างรายการบัญชี'), style: const TextStyle(fontWeight: FontWeight.bold)),
          const Spacer(),
          if (!_posted) TextButton.icon(onPressed: _loadJournal, icon: const Icon(Icons.receipt_long_outlined, size: 16), label: Text(e ? 'Show' : 'แสดง')),
        ]),
        if (_journalErr != null) Text(_journalErr!, style: const TextStyle(color: _errRed, fontSize: 12.5)),
        if (_journal != null) _journal!.isEmpty ? Text(e ? 'Periodic lines only - no journal' : 'มีเฉพาะบรรทัดแบบ Periodic - ไม่มีรายการบัญชี') : GlJournalPreview(lines: _journal!, isEnglish: e),
        if (_voidJournal != null) ...[
          const SizedBox(height: 10),
          Text('${e ? 'Reversal' : 'กลับรายการ'}${_voidDate == null ? '' : '  ·  $_voidDate'}', style: const TextStyle(fontWeight: FontWeight.bold)),
          GlJournalPreview(lines: _voidJournal!, isEnglish: e),
        ],
        if (_imDocNos != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${e ? 'Inventory documents' : 'เอกสารสินค้า'}: $_imDocNos', style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade600))),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    widget.actions?.scheduleRefresh();
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    return docListTheme(
        context,
        LayoutBuilder(
            builder: (context, box) => Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: box.maxHeight.isFinite ? box.maxHeight * 0.6 : double.infinity),
                      child: SingleChildScrollView(child: _buildHeaderSection()),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (_docTypes.isEmpty && _id == null) ...[
                          Text(e ? 'No document type with system type 79 is assigned to you — set it up at Document Types and user rights' : 'ยังไม่มีประเภทเอกสารระบบ 79 ที่ผู้ใช้มีสิทธิ์ — ตั้งที่หน้าประเภทเอกสารและสิทธิ์ผู้ใช้',
                              style: const TextStyle(color: _errRed, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 12),
                        ],
                        if (_status == 'Void' && (_voidReason ?? '').isNotEmpty) ...[
                          Text('${e ? 'Void reason' : 'เหตุผลการยกเลิก'}: $_voidReason', style: TextStyle(color: Colors.red[700], fontWeight: FontWeight.w600)),
                          const SizedBox(height: 12),
                        ],
                        if (_approvals.isNotEmpty) ...[
                          DocApprovalPanel(
                            docNo: _docNo,
                            approvals: _approvals,
                            approvalMode: _approvalMode,
                            awaiting: _status == 'Submitted' && !widget.viewOnly,
                            onApprove: (r) => _service.approve(_id!, r),
                            onReject: (r) => _service.reject(_id!, r),
                            onDone: _load,
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (_history.isNotEmpty || _status == 'Deleted') ...[
                          DocReverseHistoryPanel(history: _history, isDeleted: _status == 'Deleted', isEnglish: e, margin: EdgeInsets.zero),
                          const SizedBox(height: 12),
                        ],
                        _buildLinesSection(),
                        if (_posted) ...[const SizedBox(height: 16), _buildWarehouseSection()],
                        const SizedBox(height: 16),
                        _buildTotalsSection(),
                      ]),
                    ),
                  ),
                ])));
  }
}

class _HScrollBox extends StatefulWidget {
  final double width;
  final Widget child;
  const _HScrollBox({required this.width, required this.child});
  @override
  State<_HScrollBox> createState() => _HScrollBoxState();
}

class _HScrollBoxState extends State<_HScrollBox> {
  final ScrollController _ctrl = ScrollController();
  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
        controller: _ctrl,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _ctrl,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(bottom: 12),
          child: SizedBox(width: widget.width, child: widget.child),
        ),
      );
}
