// lib/im/widgets/im_std_cost_detail_widget.dart — รายละเอียดใบปรับต้นทุนมาตรฐาน (ต้นทุน B5)
// รูปแบบเดียวกับหน้ารายละเอียดเอกสารมาตรฐาน (ใบขอซื้อ / ใบปรับมูลค่าสินค้า im_cost_adj_detail_widget.dart):
//   การ์ดข้อมูลเอกสาร 4 กลุ่มสี (fix ด้านบน ย่อได้) · การ์ดรายการแบบตารางกริด (ช่อง 36) · แผงอนุมัติ · ประวัติ · การ์ดสรุปยอด
//   ปุ่มของเอกสารอยู่บน AppBar ของหน้าจอแม่ (DocAppBarActions) · เพิ่มสินค้าด้วยหน้าค้นหาสินค้ามาตรฐาน (ImItemListWidget.search)
// ไม่ผูกคลัง: ตีมูลค่าคงเหลือทุกคลังของสินค้าเป็นต้นทุนมาตรฐานใหม่ · หลังโพสต์แสดงเอกสารสินค้า/รายการบัญชีต่อคลัง
// backend: controllers/im/imStdCostController.js
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../cd/models/cd_branch.dart';
import '../../cd/services/cd_branch_service.dart';
import '../../cd/widgets/cd_user_branch_picker.dart';
import '../../gl/widgets/gl_journal_preview.dart';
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
import '../models/im_item.dart';
import '../services/im_cost_adj_service.dart' show imCostAdjStatusLabel;
import '../services/im_std_cost_service.dart';
import '../services/im_transaction_service.dart';
import 'im_item_list_widget.dart';

import '../models/im_uom.dart';
class ImStdCostDetailWidget extends StatefulWidget {
  final int? transactionId;
  final bool viewOnly;
  final int resetKey;
  final VoidCallback onSaveSuccess;
  final VoidCallback onCancel;
  final bool canDelete;
  final DocAppBarActions? actions;

  const ImStdCostDetailWidget({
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
  State<ImStdCostDetailWidget> createState() => _State();
}

double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
double? _nn(dynamic v) => v == null ? null : _n(v);
String _numText(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

class _Line {
  int itemId;
  String code, name, costing;
  String? uom;
  final TextEditingController costCtrl, reasonCtrl;
  double? qty, value, curStd; // ร่าง: ปัจจุบัน · โพสต์แล้ว: ค่าตอนโพสต์
  double? postedDelta;
  String? calcError;
  _Line({required this.itemId, required this.code, required this.name, required this.costing, this.uom, double? newCost, String? reason})
      : costCtrl = TextEditingController(text: newCost == null ? '' : _numText(newCost)),
        reasonCtrl = TextEditingController(text: reason ?? '');
  void dispose() {
    costCtrl.dispose();
    reasonCtrl.dispose();
  }

  double? get newCost => double.tryParse(costCtrl.text.replaceAll(',', ''));
  double? get delta {
    if (postedDelta != null) return postedDelta;
    if (qty == null || value == null || newCost == null) return null;
    return ((qty! * newCost! - value!) * 100).roundToDouble() / 100;
  }
}

class _State extends State<ImStdCostDetailWidget> implements DocAppBarActionsHost {
  final _service = ImStdCostService();
  final _fmt = NumberFormat('#,##0.00');
  final _fmt4 = NumberFormat('#,##0.####');
  final _dateFmt = DateFormat('dd/MM/yyyy');
  bool _isEnglish = false;
  bool _isLoading = false, _isSaving = false;
  bool _headerExpanded = true;

  int? _id;
  String _docNo = 'AUTO';
  DateTime _docDate = DateTime.now();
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

  static const _sysDocType = '78';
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
  void didUpdateWidget(covariant ImStdCostDetailWidget old) {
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
        _lines = [
          for (final l in (d['lines'] as List).cast<Map<String, dynamic>>())
            _Line(
              itemId: l['item_id'] as int,
              code: '${l['item_code']}',
              name: (e && '${l['item_name_en'] ?? ''}'.trim().isNotEmpty ? l['item_name_en'] : l['item_name_th']) ?? '',
              costing: '${l['costing_method'] ?? ''}',
              uom: uomNameOf(l, e),
              newCost: _nn(l['new_cost']),
              reason: l['reason'] as String?,
            )
              ..qty = _nn(posted ? l['qty'] : l['cur_qty'])
              ..value = _nn(posted ? l['value_before'] : l['cur_value'])
              ..curStd = _nn(posted ? l['old_cost'] : l['cur_std'])
              ..postedDelta = posted ? _nn(l['value_delta']) : null
              ..calcError = l['calc_error'] as String?,
        ];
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

  Future<void> _refreshInfo(List<_Line> list) async {
    if (list.isEmpty || _isReadOnly) return;
    try {
      final r = await _service.itemInfo(list.map((l) => l.itemId).toList());
      if (!mounted) return;
      setState(() {
        for (final l in list) {
          final x = r.where((c) => c['item_id'] == l.itemId).firstOrNull;
          l.qty = _nn(x?['qty']);
          l.value = _nn(x?['value']);
          l.curStd = _nn(x?['standard_cost']);
        }
      });
    } catch (_) {}
  }

  void _addLine() {
    final e = _isEnglish;
    ImItemListWidget.search(context, itemTypeFilter: 'STOCK', onSelected: (ImItem item) async {
      if (item.id == null) return;
      if (item.costingMethod != 'STANDARD') {
        return _warn(e ? '${item.itemCode}: not a standard-cost item (use the inventory value adjustment)' : '${item.itemCode}: ไม่ใช่สินค้าต้นทุนมาตรฐาน (ใช้ใบปรับมูลค่าสินค้าแทน)');
      }
      if (_lines.any((l) => l.itemId == item.id)) return _warn(e ? '${item.itemCode} is already in this document' : '${item.itemCode} มีอยู่ในใบนี้แล้ว');
      final l = _Line(itemId: item.id!, code: item.itemCode, name: e && (item.itemNameEn ?? '').isNotEmpty ? item.itemNameEn! : item.itemNameTh, costing: item.costingMethod);
      setState(() => _lines.add(l));
      await _refreshInfo([l]);
    });
  }

  // ── บันทึก ─────────────────────────────────────────────────────
  Map<String, dynamic> _savePayload() => {
        'doc_id': _docType?.id,
        'doc_date': DateFormat('yyyy-MM-dd').format(_docDate),
        'branch_id': _branchId,
        'description': _descCtrl.text.trim(),
        'lines': [for (final l in _lines) {'item_id': l.itemId, 'new_cost': l.newCost, 'reason': l.reasonCtrl.text.trim()}],
      };

  bool _validate() {
    final e = _isEnglish;
    if (_docType == null) {
      _warn(e ? 'Please select a document type' : 'กรุณาเลือกประเภทเอกสาร');
      return false;
    }
    if (_lines.isEmpty) {
      _warn(e ? 'At least 1 line is required' : 'ต้องมีรายการอย่างน้อย 1 รายการ');
      return false;
    }
    for (final l in _lines) {
      if (l.newCost == null || l.newCost! < 0) {
        _warn(e ? '${l.code}: enter the new standard cost' : '${l.code}: กรุณากรอกต้นทุนมาตรฐานใหม่');
        return false;
      }
      if (l.curStd != null && (l.newCost! - l.curStd!).abs() < 0.00005) {
        _warn(e ? '${l.code}: the new standard cost equals the current one' : '${l.code}: ต้นทุนมาตรฐานใหม่เท่ากับปัจจุบัน');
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
                  ? 'The standard cost of each item changes now and stock on hand in every warehouse is revalued (one inventory document and journal per warehouse). Stock on hand is read again at posting.'
                  : 'ต้นทุนมาตรฐานของสินค้าเปลี่ยนทันที และตีมูลค่าคงเหลือทุกคลังใหม่ (เอกสารสินค้าและรายการบัญชีแยกต่อคลัง) · ระบบอ่านคงเหลืออีกครั้งตอนโพสต์'),
              const SizedBox(height: 12),
              if (j.isEmpty) Text(e ? 'No stock on hand — only the standard cost changes' : 'ไม่มีคงเหลือ — เปลี่ยนเฉพาะต้นทุนมาตรฐาน', style: const TextStyle(fontWeight: FontWeight.w600)) else GlJournalPreview(lines: j, isEnglish: e),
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
      if (mounted) await autoOpenPrintSetAfterPost(context, module: 'STC', recordId: _id); // D6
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
              ? 'Restore the previous standard costs and stock values exactly, and remove the inventory documents and journals? You can edit it and post again with the same numbers.'
              : 'คืนต้นทุนมาตรฐานและมูลค่าคงเหลือเดิมตรงตัว และลบเอกสารสินค้าและรายการบัญชีที่สร้าง? แก้ไขแล้วโพสต์ใหม่ได้ด้วยเลขที่เดิม')
          : (e ? 'Reverse to draft? Pending approvals are skipped; submit again after editing.' : 'ถอยเป็นร่าง? ผู้อนุมัติที่ยังไม่ตัดสินจะถูกข้าม แก้ไขแล้วส่งอนุมัติใหม่'),
      confirmLabel: e ? 'Reverse to Draft' : 'ถอยเป็นร่าง',
      color: Colors.orange[800]!,
      action: (r) => _service.reverse(_id!, r),
    );
  }

  void _voidDoc() {
    final e = _isEnglish;
    _reasonAction(
      title: e ? 'Void Standard Cost Revision' : 'ยกเลิกใบปรับต้นทุนมาตรฐาน',
      message: e
          ? 'Go back to the previous standard costs today and revalue the stock now on hand, with reversing journals?'
          : 'กลับไปใช้ต้นทุนมาตรฐานเดิม ณ วันนี้ ตีมูลค่าคงเหลือปัจจุบันใหม่ และกลับรายการบัญชี?',
      confirmLabel: e ? 'Void' : 'ยกเลิกเอกสาร',
      color: Colors.red[700]!,
      action: (r) => _service.voidDoc(_id!, r),
    );
  }

  void _deleteDoc() {
    final e = _isEnglish;
    _reasonAction(
      title: e ? 'Delete' : 'ลบใบปรับต้นทุนมาตรฐาน',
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
      a.add(DocBarAction.secondary(en ? 'Print' : 'พิมพ์', () => showImPrintSetDialog(context, module: 'STC', recordId: _id!), DocBarColors.save));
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

  InputDecoration _cDec({Color? fill, String? hint}) => InputDecoration(
        isDense: false,
        constraints: const BoxConstraints.tightFor(height: _cellH),
        contentPadding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        border: const OutlineInputBorder(),
        filled: fill != null,
        fillColor: fill,
        hintText: hint,
        hintStyle: TextStyle(fontSize: 13, color: Colors.grey.shade500),
      );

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

  Widget _addButton(String label, VoidCallback? onPressed) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact, foregroundColor: ScreenTheme.of(context).bar, side: BorderSide(color: ScreenTheme.of(context).bar)),
        icon: const Icon(Icons.add, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        onPressed: onPressed,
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
        message: '${l.code}  ${l.name}  (${l.costing})',
        child: Container(
          height: _cellH,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          decoration: BoxDecoration(color: _isReadOnly ? _hRo : Colors.white, border: Border.all(color: const Color(0xFFC3C9D0)), borderRadius: BorderRadius.circular(4)),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: l.code, style: const TextStyle(fontWeight: FontWeight.bold)),
              TextSpan(text: '  ${l.name}', style: const TextStyle(color: _ink2)),
            ]),
            style: const TextStyle(fontSize: 13),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );

  Widget _costInput(_Line l) {
    if (_isReadOnly) return _cBox(l.newCost == null ? '' : _fmt4.format(l.newCost), bold: true);
    return TextFormField(
      key: ValueKey('c_${l.itemId}'),
      controller: l.costCtrl,
      textAlign: TextAlign.right,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      style: _numStyle,
      decoration: _cDec(fill: Colors.white, hint: _isEnglish ? 'new cost' : 'ทุนใหม่'),
      onChanged: (_) => setState(() {}),
    );
  }

  // ── การ์ดข้อมูลเอกสาร ─────────────────────────────────────────
  String _docTypeLabel(ModuleDocument d) => _isEnglish && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai;
  double get _totalDelta => _lines.fold<double>(0, (s, l) => s + (l.delta ?? 0));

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
            decoration: _hDec(e ? 'Effective Date' : 'วันที่มีผล', req: true, auto: true, suffixIcon: _isReadOnly ? null : _calIcon),
            child: Text(_dateFmt.format(_docDate), maxLines: 1),
          ),
        ),
      ]),
    ]);

    final whCount = _warehouses.length;
    final g2 = docFilterGroup(2, e ? 'Scope' : 'ขอบเขต', color: _gParty, [
      InputDecorator(
        decoration: _hDec(e ? 'Warehouses' : 'คลังสินค้า', forcedReadOnly: true),
        child: Text(_posted ? (e ? '$whCount warehouses revalued' : 'ตีมูลค่า $whCount คลัง') : (e ? 'All warehouses with stock' : 'ทุกคลังที่มีคงเหลือ'), maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      Text(e ? 'Standard cost is per item; stock on hand in every warehouse is revalued at the new cost' : 'ต้นทุนมาตรฐานเป็นของสินค้า · คงเหลือทุกคลังถูกตีมูลค่าเป็นต้นทุนใหม่',
          style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade600)),
    ]);

    final g3 = docFilterGroup(3, e ? 'Revaluation' : 'ผลต่างมูลค่า', color: _gFin, [
      InputDecorator(
        decoration: _hDec(e ? 'Total revaluation (THB)' : 'ผลต่างมูลค่ารวม (บาท)', forcedReadOnly: true),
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
        item(_gDoc, e ? 'Effective' : 'วันที่มีผล', _dateFmt.format(_docDate)),
        item(_gFin, e ? 'Revaluation' : 'ผลต่างมูลค่า', _fmt.format(_totalDelta)),
        if (_descCtrl.text.trim().isNotEmpty) item(_gMore, e ? 'Reason' : 'เหตุผล', _descCtrl.text.trim()),
      ]),
    );
  }

  // ── การ์ดรายการ ───────────────────────────────────────────────
  Widget _buildLinesSection() {
    final e = _isEnglish;
    final cols = <(String, double, int, bool)>[
      ('#', 28, 0, false),
      (e ? 'Item *' : 'สินค้า *', 0, 1, false),
      (e ? 'Qty on hand (all)' : 'คงเหลือทุกคลัง', 110, 2, true),
      (e ? 'Current standard' : 'ต้นทุนมาตรฐานเดิม', 120, 2, true),
      (e ? 'Stock value' : 'มูลค่าคงเหลือ', 120, 2, true),
      (e ? 'New standard *' : 'ต้นทุนมาตรฐานใหม่ *', 130, 3, true),
      (e ? 'Change %' : 'เปลี่ยน %', 80, 3, true),
      (e ? 'Revaluation' : 'ผลต่างมูลค่า', 120, 3, true),
      (e ? 'Reason' : 'เหตุผล', 200, 4, false),
      if (!_isReadOnly) ('', 36, 0, false),
    ];
    final rows = <List<Widget>>[];
    double sumValue = 0, sumDelta = 0;
    for (var i = 0; i < _lines.length; i++) {
      final l = _lines[i];
      final d = l.delta;
      sumValue += l.value ?? 0;
      sumDelta += d ?? 0;
      final pct = (l.curStd ?? 0) > 0 && l.newCost != null ? (l.newCost! / l.curStd! - 1) * 100 : null;
      rows.add([
        Text('${i + 1}.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey.shade700)),
        _itemBox(l),
        _cBox(l.qty == null ? '—' : _fmt4.format(l.qty), tip: l.calcError ?? l.uom),
        _cBox(l.curStd == null ? '—' : _fmt4.format(l.curStd)),
        _cBox(l.value == null ? '—' : _fmt.format(l.value)),
        _costInput(l),
        _cBox(pct == null ? '—' : '${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(1)}%', fill: _hAuto, color: (pct ?? 0) < 0 ? _errRed : null),
        _cBox(d == null ? '—' : _fmt.format(d), bold: true, fill: _hAuto, color: (d ?? 0) < 0 ? _errRed : null),
        _isReadOnly ? _cBox(l.reasonCtrl.text, right: false) : TextFormField(controller: l.reasonCtrl, style: _numStyle, decoration: _cDec(fill: Colors.white), onChanged: (_) => setState(() {})),
        if (!_isReadOnly)
          IconButton(
            tooltip: e ? 'Delete line' : 'ลบรายการ',
            icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            onPressed: () => setState(() {
              final removed = _lines.removeAt(i);
              WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
            }),
          ),
      ]);
    }
    final footer = <Widget>[for (final _ in cols) const SizedBox.shrink()];
    footer[1] = Padding(padding: const EdgeInsets.only(left: 4), child: Text(e ? 'Total ${_lines.length} items' : 'รวม ${_lines.length} รายการ', style: const TextStyle(fontWeight: FontWeight.bold)));
    footer[4] = Padding(padding: const EdgeInsets.only(right: 7), child: Text(_fmt.format(sumValue), style: _numStyle.copyWith(fontWeight: FontWeight.bold)));
    footer[7] = Padding(padding: const EdgeInsets.only(right: 7), child: Text(_fmt.format(sumDelta), style: _numStyle.copyWith(fontWeight: FontWeight.bold, color: sumDelta < 0 ? _errRed : null)));

    return _card(
      e ? 'Items to Revise' : 'รายการปรับต้นทุนมาตรฐาน',
      chips: [
        _chip(e ? '${_lines.length} lines' : '${_lines.length} รายการ', const Color(0xFF1E4F8F), _hAuto),
        _chip(_posted ? (e ? 'Values at posting' : 'ค่าตอนโพสต์') : (e ? 'Current stock — read again at posting' : 'คงเหลือปัจจุบัน — อ่านใหม่ตอนโพสต์'), const Color(0xFF8A4B00), const Color(0xFFFFF0D9)),
      ],
      actions: [if (!_isReadOnly) _addButton(e ? 'Add Item' : 'เพิ่มสินค้า', _addLine)],
      [
        _gridTable(
          cols: cols,
          groupTitle: (g) => switch (g) {
            1 => e ? 'Item' : 'สินค้า',
            2 => _posted ? (e ? 'Before (at posting)' : 'ก่อนปรับ (ตอนโพสต์)') : (e ? 'Current' : 'ปัจจุบัน'),
            3 => e ? 'New standard cost' : 'ต้นทุนมาตรฐานใหม่',
            _ => e ? 'Reason' : 'เหตุผล',
          },
          rows: rows,
          footer: footer,
          empty: Text(e ? 'No items — click Add Item (standard-cost items only)' : 'ไม่มีรายการ — กดเพิ่มสินค้า (เฉพาะสินค้าต้นทุนมาตรฐาน)', style: const TextStyle(color: Colors.grey)),
        ),
      ],
    );
  }

  // หลังโพสต์: เอกสารสินค้า + รายการบัญชีต่อคลัง
  Widget _buildWarehouseSection() {
    final e = _isEnglish;
    final cols = <(String, double, int, bool)>[
      (e ? 'Warehouse' : 'คลังสินค้า', 0, 1, false),
      (e ? 'Inventory doc' : 'เอกสารสินค้า', 150, 2, false),
      (e ? 'Journal' : 'รายการบัญชี', 150, 2, false),
      (e ? 'Revaluation' : 'ผลต่างมูลค่า', 130, 2, true),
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
        empty: Text(e ? 'No stock on hand was revalued' : 'ไม่มีคงเหลือที่ถูกตีมูลค่า', style: const TextStyle(color: Colors.grey)),
      ),
    ]);
  }

  // ── การ์ดสรุปยอด + รายการบัญชี ─────────────────────────────────
  Widget _buildTotalsSection() {
    final e = _isEnglish;
    final total = _totalDelta;
    final up = _lines.fold<double>(0, (s, l) => s + ((l.delta ?? 0) > 0 ? l.delta! : 0));
    final down = _lines.fold<double>(0, (s, l) => s + ((l.delta ?? 0) < 0 ? -l.delta! : 0));
    Widget row(String label, double v, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF33404D)))),
            Text(_fmt.format(v), style: _numStyle.copyWith(fontWeight: FontWeight.w600, color: color)),
          ]),
        );
    final figures = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      row(e ? 'Value increase' : 'มูลค่าเพิ่ม', up),
      row(e ? 'Value decrease' : 'มูลค่าลด', down, color: down > 0 ? _errRed : null),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: ScreenTheme.of(context).soft, borderRadius: BorderRadius.circular(6)),
        child: Row(children: [
          Expanded(child: Text(e ? 'Net revaluation (THB)' : 'ผลต่างมูลค่าสุทธิ (บาท)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: ScreenTheme.of(context).ink))),
          Text(_fmt.format(total), style: _numStyle.copyWith(fontSize: 17, fontWeight: FontWeight.bold, color: total < 0 ? _errRed : ScreenTheme.of(context).ink)),
        ]),
      ),
    ]);
    final hint = Text(
      e
          ? 'Posting sets the new standard cost of each item and revalues stock on hand in every warehouse: increase Dr Inventory / Cr the variance account of the document type, decrease the reverse; one inventory document and journal per warehouse. '
              'Standard cost of an item with stock on hand can no longer be changed on the item screen.'
          : 'โพสต์แล้วต้นทุนมาตรฐานของสินค้าเปลี่ยน และตีมูลค่าคงเหลือทุกคลังใหม่: มูลค่าเพิ่ม Dr สินค้าคงคลัง / Cr บัญชีผลต่างของประเภทเอกสาร มูลค่าลดกลับทิศ · เอกสารสินค้าและรายการบัญชีแยกต่อคลัง · '
              'สินค้าที่มีคงเหลือแก้ต้นทุนมาตรฐานที่หน้าสินค้าไม่ได้แล้ว',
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
        if (_journal != null) _journal!.isEmpty ? Text(e ? 'No stock on hand - no journal' : 'ไม่มีคงเหลือ - ไม่มีรายการบัญชี') : GlJournalPreview(lines: _journal!, isEnglish: e),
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
                          Text(e ? 'No document type with system type 78 is assigned to you — set it up at Document Types and user rights' : 'ยังไม่มีประเภทเอกสารระบบ 78 ที่ผู้ใช้มีสิทธิ์ — ตั้งที่หน้าประเภทเอกสารและสิทธิ์ผู้ใช้',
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
