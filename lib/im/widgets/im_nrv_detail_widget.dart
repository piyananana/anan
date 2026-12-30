// lib/im/widgets/im_nrv_detail_widget.dart — รายละเอียดใบทบทวนค่าเผื่อสินค้าลดมูลค่า (ต้นทุน B4)
// รูปแบบเดียวกับหน้ารายละเอียดเอกสารมาตรฐาน (ใบขอซื้อ / ใบปรับมูลค่าสินค้า im_cost_adj_detail_widget.dart):
//   การ์ดข้อมูลเอกสาร 4 กลุ่มสี (fix ด้านบน ย่อได้) · การ์ดรายการแบบตารางกริด (ช่อง 36) · แผงอนุมัติ · ประวัติ · การ์ดสรุปยอด
//   ปุ่มของเอกสารอยู่บน AppBar ของหน้าจอแม่ (DocAppBarActions) · คลังเลือกด้วยหน้าค้นหาคลัง (ImWarehouseListWidget.search)
//   เพิ่มสินค้าเองด้วยหน้าค้นหาสินค้ามาตรฐาน (ImItemListWidget.search) นอกเหนือจากที่ระบบเสนอ
// ปุ่ม "คำนวณข้อเสนอ": ระบบอ่านคงเหลือ ณ วันที่เอกสาร ราคาขาย และอายุสินค้า แล้วเสนอค่าเผื่อต่อสินค้า — แก้ราคาขาย/ค่าเผื่อ/เหตุผลได้
// ค่าเผื่อเดิม = ใบที่โพสต์ล่าสุดของคลังเดียวกัน · ลงบัญชีเฉพาะส่วนเปลี่ยนแปลง (เพิ่ม: Dr ขาดทุนจากการลดมูลค่า / Cr ค่าเผื่อ)
// backend: controllers/im/imNrvController.js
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
import '../models/im_warehouse.dart';
import '../services/im_cost_adj_service.dart' show imCostAdjStatusLabel;
import '../services/im_nrv_service.dart';
import '../services/im_transaction_service.dart';
import '../services/im_warehouse_service.dart';
import 'im_item_list_widget.dart';
import 'im_warehouse_list_widget.dart';

import '../models/im_uom.dart';
class ImNrvDetailWidget extends StatefulWidget {
  final int? transactionId;
  final bool viewOnly;
  final int resetKey;
  final VoidCallback onSaveSuccess;
  final VoidCallback onCancel;
  final bool canDelete;
  final DocAppBarActions? actions;

  const ImNrvDetailWidget({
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
  State<ImNrvDetailWidget> createState() => _State();
}

double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
double? _nn(dynamic v) => v == null ? null : _n(v);
String _numText(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toString();
double _r2(double v) => (v * 100).roundToDouble() / 100;

class _Line {
  int itemId;
  String code, name, costing;
  String? uom;
  double qty, costValue;
  String? priceSource; // SALES / PRICE_LIST / MANUAL / null
  String? lastReceipt, lastSale;
  int? ageDays;
  double prev;
  // โพสต์แล้ว: ค่าที่บันทึก
  double? postedChange, postedAgePct, postedNrvUnit, postedShortfall, postedProposed;
  bool allowanceTouched = false;
  final TextEditingController priceCtrl, allowanceCtrl, reasonCtrl;
  _Line({required this.itemId, required this.code, required this.name, required this.costing, this.uom, this.qty = 0, this.costValue = 0, double? sellPrice, this.priceSource,
      this.lastReceipt, this.lastSale, this.ageDays, double? allowance, this.prev = 0, String? reason})
      : priceCtrl = TextEditingController(text: sellPrice == null ? '' : _numText(sellPrice)),
        allowanceCtrl = TextEditingController(text: allowance == null ? '' : _numText(allowance)),
        reasonCtrl = TextEditingController(text: reason ?? '');
  void dispose() {
    priceCtrl.dispose();
    allowanceCtrl.dispose();
    reasonCtrl.dispose();
  }

  double? get sellPrice => double.tryParse(priceCtrl.text.replaceAll(',', ''));
  double get allowance => double.tryParse(allowanceCtrl.text.replaceAll(',', '')) ?? 0;
  double get unitCost => qty > 0 ? costValue / qty : 0;
  double get change => postedChange ?? _r2(allowance - prev);
}

class _State extends State<ImNrvDetailWidget> implements DocAppBarActionsHost {
  final _service = ImNrvService();
  final _fmt = NumberFormat('#,##0.00');
  final _fmt4 = NumberFormat('#,##0.####');
  final _dateFmt = DateFormat('dd/MM/yyyy');
  bool _isEnglish = false;
  bool _isLoading = false, _isSaving = false, _isProposing = false;
  bool _headerExpanded = true;
  bool _onlyWithAllowance = false;

  int? _id;
  String _docNo = 'AUTO';
  DateTime _docDate = DateTime.now();
  String _status = 'Draft';
  String? _voidReason, _voidDate, _glDocNo, _voidGlDocNo;
  ImWarehouse? _warehouse;
  int? _branchId;
  final _descCtrl = TextEditingController();
  // เกณฑ์ข้อเสนอ
  final _sellCostCtrl = TextEditingController(text: '5');
  final _monthsCtrl = TextEditingController(text: '6');
  final _age1DaysCtrl = TextEditingController(text: '180');
  final _age1PctCtrl = TextEditingController(text: '50');
  final _age2DaysCtrl = TextEditingController(text: '365');
  final _age2PctCtrl = TextEditingController(text: '100');
  List<_Line> _lines = [];
  Map<String, dynamic>? _prevDoc; // ใบที่โพสต์ล่าสุดของคลัง (ค่าเผื่อเดิม)
  int _missingPrev = 0;
  List<DocApprovalStep> _approvals = [];
  String? _approvalMode;
  DocBlock? _reverseBlock, _voidBlock, _deleteBlock;
  List<DocReverseLog> _history = [];
  List<GlJournalLine>? _journal, _voidJournal;
  String? _journalErr;

  static const _sysDocType = '77';
  List<ModuleDocument> _docTypes = [];
  ModuleDocument? _docType;
  List<Branch> _branches = [];
  ImWarehouse? _mainWarehouse;
  bool _whLoaded = false;

  bool get _isReadOnly => widget.viewOnly || _status != 'Draft';
  bool get _posted => _status == 'Posted' || _status == 'Void';

  double _p(TextEditingController c, double d) => double.tryParse(c.text.replaceAll(',', '')) ?? d;
  double get _sellCostPct => _p(_sellCostCtrl, 5).clamp(0, 100).toDouble();
  int get _age1Days => _p(_age1DaysCtrl, 180).round();
  int get _age2Days => _p(_age2DaysCtrl, 365).round();
  double get _age1Pct => _p(_age1PctCtrl, 50).clamp(0, 100).toDouble();
  double get _age2Pct => _p(_age2PctCtrl, 100).clamp(0, 100).toDouble();

  // ข้อเสนอฝั่งหน้าจอ (สูตรเดียวกับ backend proposeLines) — คิดใหม่เมื่อแก้ราคาขายหรือเกณฑ์
  double? _nrvUnit(_Line l) => _posted ? l.postedNrvUnit : (l.sellPrice == null ? null : l.sellPrice! * (1 - _sellCostPct / 100));
  double? _shortfall(_Line l) {
    if (_posted) return l.postedShortfall;
    final u = _nrvUnit(l);
    return u == null ? null : _r2((l.costValue - l.qty * u).clamp(0, double.infinity).toDouble());
  }

  double _agePct(_Line l) {
    if (_posted) return l.postedAgePct ?? 0;
    final a = l.ageDays;
    if (a == null) return 0;
    if (_age2Days > 0 && a >= _age2Days) return _age2Pct;
    if (_age1Days > 0 && a >= _age1Days) return _age1Pct;
    return 0;
  }

  double _proposed(_Line l) {
    if (_posted) return l.postedProposed ?? 0;
    final v = [_shortfall(l) ?? 0, l.costValue * _agePct(l) / 100].reduce((a, b) => a > b ? a : b);
    return _r2(v > l.costValue ? l.costValue : v);
  }

  void _recalc([_Line? only]) {
    for (final l in only == null ? _lines : [only]) {
      if (!l.allowanceTouched) l.allowanceCtrl.text = _numText(_proposed(l));
    }
  }

  @override
  void initState() {
    super.initState();
    widget.actions?.attach(this);
    _load();
  }

  @override
  void didUpdateWidget(covariant ImNrvDetailWidget old) {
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
    for (final c in [_descCtrl, _sellCostCtrl, _monthsCtrl, _age1DaysCtrl, _age1PctCtrl, _age2DaysCtrl, _age2PctCtrl]) {
      c.dispose();
    }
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

  String _itemName(Map<String, dynamic> l) => ((_isEnglish && '${l['item_name_en'] ?? ''}'.trim().isNotEmpty ? l['item_name_en'] : l['item_name_th']) ?? '').toString();

  _Line _lineFromJson(Map<String, dynamic> l, {bool posted = false, bool fromProposal = false}) {
    final x = _Line(
      itemId: l['item_id'] as int,
      code: '${l['item_code'] ?? ''}',
      name: _itemName(l),
      costing: '${l['costing_method'] ?? ''}',
      uom: uomNameOf(l, _isEnglish),
      qty: _n(l['qty']),
      costValue: _n(l['cost_value']),
      sellPrice: _nn(l['sell_price']),
      priceSource: l['price_source'] as String?,
      lastReceipt: l['last_receipt_date'] as String?,
      lastSale: l['last_sale_date'] as String?,
      ageDays: l['age_days'] == null ? null : _n(l['age_days']).round(),
      allowance: _nn(l['allowance']),
      prev: _n(l['prev_allowance']),
      reason: l['reason'] as String?,
    );
    // บันทึกไว้แล้ว: ค่าเผื่อที่ต่างจากข้อเสนอถือว่าผู้ใช้กำหนดเอง (ไม่ทับเมื่อแก้เกณฑ์)
    if (!fromProposal) x.allowanceTouched = (_n(l['allowance']) - _n(l['proposed'])).abs() >= 0.005;
    if (posted) {
      x.postedChange = _nn(l['change']);
      x.postedAgePct = _nn(l['age_pct']);
      x.postedNrvUnit = _nn(l['nrv_unit']);
      x.postedShortfall = _nn(l['shortfall']);
      x.postedProposed = _nn(l['proposed']);
    }
    return x;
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
      if (!_whLoaded) {
        try {
          _mainWarehouse = (await ImWarehouseService().fetchActiveRows()).where((w) => w.isDefault).firstOrNull;
        } catch (_) {}
        _whLoaded = true;
      }
      _journal = null;
      _voidJournal = null;
      _journalErr = null;
      if (widget.transactionId == null) {
        _id = null;
        _docType = _docTypes.isNotEmpty ? _docTypes.first : null;
        _docNo = 'AUTO';
        // ทบทวนสิ้นงวด: ค่าตั้งต้น = วันสิ้นเดือนก่อน
        final now = DateTime.now();
        _docDate = DateTime(now.year, now.month, 0);
        _status = 'Draft';
        _voidReason = _voidDate = _glDocNo = _voidGlDocNo = null;
        _warehouse = _mainWarehouse;
        _branchId = defaultDocBranchId(warehouseBranchId: _mainWarehouse?.branchId);
        _descCtrl.clear();
        _sellCostCtrl.text = '5';
        _monthsCtrl.text = '6';
        _age1DaysCtrl.text = '180';
        _age1PctCtrl.text = '50';
        _age2DaysCtrl.text = '365';
        _age2PctCtrl.text = '100';
        _approvals = [];
        _approvalMode = null;
        _reverseBlock = _voidBlock = _deleteBlock = null;
        _history = [];
        _prevDoc = null;
        _missingPrev = 0;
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
        _glDocNo = d['gl_doc_no'] as String?;
        _voidGlDocNo = d['void_gl_doc_no'] as String?;
        _warehouse = ImWarehouse(id: d['warehouse_id'] as int, warehouseCode: '${d['warehouse_code'] ?? ''}', warehouseNameTh: '${d['warehouse_name_th'] ?? ''}', warehouseNameEn: d['warehouse_name_en'] as String?);
        _branchId = d['branch_id'] as int?;
        _descCtrl.text = '${d['description'] ?? ''}';
        _sellCostCtrl.text = _numText(_n(d['sell_cost_pct']));
        _monthsCtrl.text = '${d['price_months'] ?? 6}';
        _age1DaysCtrl.text = '${d['age1_days'] ?? 180}';
        _age1PctCtrl.text = _numText(_n(d['age1_pct']));
        _age2DaysCtrl.text = '${d['age2_days'] ?? 365}';
        _age2PctCtrl.text = _numText(_n(d['age2_pct']));
        _approvals = DocApprovalStep.listFromJson(d['approvals']);
        _approvalMode = d['approval_mode'] as String?;
        _reverseBlock = DocBlock.fromJson(d['reverse_block']);
        _voidBlock = DocBlock.fromJson(d['void_block']);
        _deleteBlock = DocBlock.fromJson(d['delete_block']);
        _history = DocReverseLog.listFromJson(d['reverse_history']);
        _prevDoc = d['prev_doc'] as Map<String, dynamic>?;
        _missingPrev = (d['missing_prev'] as int?) ?? 0;
        final posted = _status == 'Posted' || _status == 'Void';
        _disposeLines();
        _lines = [for (final l in (d['lines'] as List).cast<Map<String, dynamic>>()) _lineFromJson(l, posted: posted)];
        _onlyWithAllowance = _lines.length > 30;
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

  Map<String, dynamic> _criteria() => {
        'sell_cost_pct': _sellCostPct,
        'price_months': _p(_monthsCtrl, 6).round(),
        'age1_days': _age1Days,
        'age1_pct': _age1Pct,
        'age2_days': _age2Days,
        'age2_pct': _age2Pct,
      };

  // คำนวณข้อเสนอใหม่ทั้งใบ (คงเหลือ ณ วันที่เอกสาร) — ค่าเผื่อ/ราคา/เหตุผลที่ผู้ใช้แก้ไว้ถูกแทนที่
  Future<void> _propose() async {
    final e = _isEnglish;
    if (_warehouse == null) return _warn(e ? 'Please select a warehouse first' : 'กรุณาเลือกคลังสินค้าก่อน');
    if (_lines.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(e ? 'Recalculate proposal' : 'คำนวณข้อเสนอใหม่'),
          content: Text(e
              ? 'Replace all lines with a new proposal for stock on hand at ${_dateFmt.format(_docDate)}? Prices, allowances and reasons you entered are replaced.'
              : 'แทนที่รายการทั้งหมดด้วยข้อเสนอใหม่ของคงเหลือ ณ วันที่ ${_dateFmt.format(_docDate)}? ราคาขาย ค่าเผื่อ และเหตุผลที่แก้ไว้จะถูกแทนที่'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Recalculate' : 'คำนวณใหม่')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _isProposing = true);
    try {
      final r = await _service.propose({'warehouse_id': _warehouse!.id, 'doc_date': DateFormat('yyyy-MM-dd').format(_docDate), 'id': _id, ..._criteria()});
      if (!mounted) return;
      setState(() {
        _disposeLines();
        _lines = [for (final l in (r['lines'] as List).cast<Map<String, dynamic>>()) _lineFromJson(l, fromProposal: true)];
        _prevDoc = r['prev_doc'] as Map<String, dynamic>?;
        _missingPrev = 0;
        _onlyWithAllowance = _lines.length > 30;
      });
      if (_lines.isEmpty) _warn(e ? 'No stock on hand in this warehouse at this date' : 'ไม่มีสินค้าคงเหลือในคลังนี้ ณ วันที่นี้');
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _isProposing = false);
    }
  }

  // เพิ่มสินค้าเอง (เช่น สินค้าชำรุดที่ระบบไม่เสนอ) — อ่านคงเหลือของสินค้านั้นจากข้อเสนอ
  void _addLine() {
    final e = _isEnglish;
    if (_warehouse == null) return _warn(e ? 'Please select a warehouse first' : 'กรุณาเลือกคลังสินค้าก่อน');
    if (_lines.isEmpty) return _warn(e ? 'Calculate the proposal first' : 'กรุณากดคำนวณข้อเสนอก่อน');
    ImItemListWidget.search(context, itemTypeFilter: 'STOCK', onSelected: (ImItem item) async {
      if (item.id == null) return;
      final hit = _lines.where((l) => l.itemId == item.id).firstOrNull;
      if (hit != null) {
        setState(() => _onlyWithAllowance = false);
        return _warn(e ? '${item.itemCode} is already in the list' : '${item.itemCode} มีอยู่ในรายการแล้ว');
      }
      _warn(e ? '${item.itemCode} has no stock in this warehouse at this date' : '${item.itemCode} ไม่มีคงเหลือในคลังนี้ ณ วันที่เอกสาร');
    });
  }

  // ── บันทึก ─────────────────────────────────────────────────────
  Map<String, dynamic> _savePayload() => {
        'doc_id': _docType?.id,
        'doc_date': DateFormat('yyyy-MM-dd').format(_docDate),
        'warehouse_id': _warehouse?.id,
        'branch_id': _branchId,
        'description': _descCtrl.text.trim(),
        ..._criteria(),
        'lines': [
          for (final l in _lines)
            {
              'item_id': l.itemId,
              'item_code': l.code,
              'qty': l.qty,
              'cost_value': l.costValue,
              'sell_price': l.sellPrice,
              'price_source': l.priceSource,
              'nrv_unit': _nrvUnit(l),
              'shortfall': _shortfall(l),
              'last_receipt_date': l.lastReceipt,
              'last_sale_date': l.lastSale,
              'age_days': l.ageDays,
              'age_pct': _agePct(l),
              'proposed': _proposed(l),
              'allowance': l.allowance,
              'prev_allowance': l.prev,
              'reason': l.reasonCtrl.text.trim(),
            }
        ],
      };

  bool _validate() {
    final e = _isEnglish;
    if (_docType == null) {
      _warn(e ? 'Please select a document type' : 'กรุณาเลือกประเภทเอกสาร');
      return false;
    }
    if (_warehouse == null) {
      _warn(e ? 'Please select a warehouse' : 'กรุณาเลือกคลังสินค้า');
      return false;
    }
    if (_lines.isEmpty) {
      _warn(e ? 'Calculate the proposal first' : 'กรุณากดคำนวณข้อเสนอก่อน');
      return false;
    }
    for (final l in _lines) {
      if (l.allowance < 0 || l.allowance > l.costValue + 0.005) {
        setState(() => _onlyWithAllowance = false);
        _warn(e ? '${l.code}: allowance must be between 0 and the cost value' : '${l.code}: ค่าเผื่อต้องอยู่ระหว่าง 0 ถึงมูลค่าทุน');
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
    Map<String, dynamic> pv;
    try {
      pv = await _service.preview(_id!);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      return;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
    if (!mounted) return;
    final j = GlJournalLine.listFromJson(pv['journal']);
    final prev = pv['prev_doc'] as Map<String, dynamic>?;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Post $_docNo' : 'โพสต์ $_docNo'),
        content: SizedBox(
          width: (MediaQuery.of(context).size.width * 0.7).clamp(320.0, 820.0),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(e
                  ? 'This document becomes the allowance of the warehouse. Only the change from ${prev == null ? 'zero (no earlier review)' : 'review ${prev['doc_no']}'} is posted; item costs do not change.'
                  : 'ใบนี้จะเป็นยอดค่าเผื่อของคลัง ลงบัญชีเฉพาะส่วนเปลี่ยนแปลงจาก${prev == null ? 'ศูนย์ (ยังไม่เคยทบทวน)' : 'ใบ ${prev['doc_no']}'} · ต้นทุนสินค้าไม่เปลี่ยน'),
              const SizedBox(height: 12),
              if (j.isEmpty) Text(e ? 'No change — no journal' : 'ไม่มีส่วนเปลี่ยนแปลง — ไม่มีรายการบัญชี', style: const TextStyle(fontWeight: FontWeight.w600)) else GlJournalPreview(lines: j, isEnglish: e),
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
      if (mounted) await autoOpenPrintSetAfterPost(context, module: 'NRV', recordId: _id); // D6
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
              ? 'Remove the journal; the allowance of the warehouse goes back to the previous review. You can edit and post again with the same number.'
              : 'ลบรายการบัญชี ค่าเผื่อของคลังกลับเป็นของใบก่อนหน้า แก้ไขแล้วโพสต์ใหม่ได้ด้วยเลขที่เดิม')
          : (e ? 'Reverse to draft? Pending approvals are skipped; submit again after editing.' : 'ถอยเป็นร่าง? ผู้อนุมัติที่ยังไม่ตัดสินจะถูกข้าม แก้ไขแล้วส่งอนุมัติใหม่'),
      confirmLabel: e ? 'Reverse to Draft' : 'ถอยเป็นร่าง',
      color: Colors.orange[800]!,
      action: (r) => _service.reverse(_id!, r),
    );
  }

  void _voidDoc() {
    final e = _isEnglish;
    _reasonAction(
      title: e ? 'Void Write-down Review' : 'ยกเลิกใบทบทวนค่าเผื่อ',
      message: e
          ? 'Post a reversing journal today; the allowance of the warehouse goes back to the previous review?'
          : 'กลับรายการบัญชี ณ วันนี้ ค่าเผื่อของคลังกลับเป็นของใบก่อนหน้า?',
      confirmLabel: e ? 'Void' : 'ยกเลิกเอกสาร',
      color: Colors.red[700]!,
      action: (r) => _service.voidDoc(_id!, r),
    );
  }

  void _deleteDoc() {
    final e = _isEnglish;
    _reasonAction(
      title: e ? 'Delete' : 'ลบใบทบทวนค่าเผื่อ',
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
    final busy = _isSaving || _isProposing;
    VoidCallback? guard(DocBlock? b, VoidCallback f) => b != null || busy ? null : f;
    final editable = _status == 'Draft' && !widget.viewOnly;
    final a = <DocBarAction>[];
    // ชุดพิมพ์ (user 2026-12-30): ใบสำคัญ GL ของเอกสาร — มีหลังโพสต์เท่านั้น
    if (_id != null && (_status == 'Posted' || _status == 'Void') && (perm?.canPrint ?? true)) {
      a.add(DocBarAction.secondary(en ? 'Print' : 'พิมพ์', () => showImPrintSetDialog(context, module: 'NRV', recordId: _id!), DocBarColors.save));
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

  // ── ช่องในตาราง ───────────────────────────────────────────────
  Widget _numInput(TextEditingController c, {required ValueChanged<String> onChanged, String? hint, Key? key}) => TextFormField(
        key: key,
        controller: c,
        textAlign: TextAlign.right,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        style: _numStyle,
        decoration: _cDec(fill: Colors.white, hint: hint),
        onChanged: onChanged,
      );

  String _srcLabel(String? s) => switch (s) {
        'SALES' => _isEnglish ? 'Average selling price (recent sales)' : 'ราคาขายเฉลี่ยจากการขายช่วงที่ผ่านมา',
        'PRICE_LIST' => _isEnglish ? 'Lowest price in the active sales price lists' : 'ราคาต่ำสุดในรายการราคาขายที่ใช้อยู่',
        'MANUAL' => _isEnglish ? 'Entered by user' : 'ผู้ใช้กรอกเอง',
        _ => _isEnglish ? 'No selling price found' : 'ไม่พบราคาขาย',
      };

  Widget _priceCell(_Line l) {
    if (_isReadOnly) return _cBox(l.sellPrice == null ? '—' : _fmt4.format(l.sellPrice), tip: _srcLabel(l.priceSource));
    return Tooltip(
      message: _srcLabel(l.priceSource),
      child: _numInput(l.priceCtrl,
          key: ValueKey('p_${l.itemId}'),
          hint: _isEnglish ? 'no price' : 'ไม่มีราคา',
          onChanged: (_) => setState(() {
                l.priceSource = l.priceCtrl.text.trim().isEmpty ? null : 'MANUAL';
                _recalc(l);
              })),
    );
  }

  Widget _allowanceCell(_Line l) {
    if (_isReadOnly) return _cBox(_fmt.format(l.allowance), bold: true, fill: _hAuto);
    return Tooltip(
      message: _isEnglish ? 'Allowance to keep (0 to the cost value). Blank the field to go back to the proposal.' : 'ค่าเผื่อที่ตั้ง (0 ถึงมูลค่าทุน) · ลบให้ว่างเพื่อกลับไปใช้ข้อเสนอ',
      child: _numInput(l.allowanceCtrl,
          key: ValueKey('a_${l.itemId}'),
          onChanged: (v) => setState(() {
                l.allowanceTouched = v.trim().isNotEmpty;
                if (!l.allowanceTouched) _recalc(l);
              })),
    );
  }

  // ── การ์ดข้อมูลเอกสาร ─────────────────────────────────────────
  String _whName(ImWarehouse w) => _isEnglish && (w.warehouseNameEn ?? '').isNotEmpty ? w.warehouseNameEn! : w.warehouseNameTh;
  String _docTypeLabel(ModuleDocument d) => _isEnglish && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai;

  Widget _critField(String label, TextEditingController c, {String? tip}) {
    final f = TextFormField(
      controller: c,
      readOnly: _isReadOnly,
      textAlign: TextAlign.right,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      decoration: _hDec(label),
      onChanged: (_) => setState(() => _recalc()),
    );
    return tip == null ? f : Tooltip(message: tip, child: f);
  }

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
        Tooltip(
          message: e ? 'Review date = stock on hand as of this date (usually the period end)' : 'วันที่ทบทวน = ยอดคงเหลือ ณ วันที่นี้ (ปกติคือวันสิ้นงวด)',
          child: InkWell(
            onTap: _isReadOnly
                ? null
                : () async {
                    final p = await showDatePicker(context: context, initialDate: _docDate, firstDate: DateTime(2000), lastDate: DateTime(2100));
                    if (p != null) setState(() => _docDate = p);
                  },
            child: InputDecorator(
              decoration: _hDec(e ? 'As of date' : 'ณ วันที่', req: true, auto: true, suffixIcon: _isReadOnly ? null : _calIcon),
              child: Text(_dateFmt.format(_docDate), maxLines: 1),
            ),
          ),
        ),
      ]),
    ]);

    final g2 = docFilterGroup(2, e ? 'Warehouse' : 'คลังสินค้า', color: _gParty, [
      _pickBox(
        e ? 'Warehouse' : 'คลังสินค้า',
        req: true,
        auto: true,
        code: _warehouse?.warehouseCode,
        name: _warehouse == null ? null : _whName(_warehouse!),
        emptyText: e ? '— Select a warehouse —' : '— เลือกคลังสินค้า —',
        onTap: () => ImWarehouseListWidget.search(context, onSelected: (w) async {
          if (w.id == _warehouse?.id) return;
          if (_lines.isNotEmpty) {
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                content: Text(e ? 'Changing the warehouse clears the lines. Continue?' : 'เปลี่ยนคลังจะล้างรายการทั้งหมด ดำเนินการต่อ?'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
                  ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Continue' : 'ดำเนินการต่อ')),
                ],
              ),
            );
            if (ok != true) return;
          }
          setState(() {
            _warehouse = w;
            _branchId ??= w.branchId;
            _disposeLines();
            _lines = [];
            _prevDoc = null;
          });
        }),
      ),
      Text(
          _prevDoc == null
              ? (e ? 'Previous allowance: none (first review of this warehouse)' : 'ค่าเผื่อเดิม: ไม่มี (ทบทวนครั้งแรกของคลังนี้)')
              : (e ? 'Previous allowance from ${_prevDoc!['doc_no']} (${_prevDoc!['doc_date']})' : 'ค่าเผื่อเดิมจากใบ ${_prevDoc!['doc_no']} (${_prevDoc!['doc_date']})'),
          style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade600)),
    ]);

    final g3 = docFilterGroup(3, e ? 'Proposal criteria' : 'เกณฑ์ข้อเสนอ', color: _gFin, [
      _hRow([
        _critField(e ? 'Selling cost %' : 'ค่าใช้จ่ายในการขาย %', _sellCostCtrl, tip: e ? 'NRV per unit = selling price x (1 - this %)' : 'NRV ต่อหน่วย = ราคาขาย x (1 - % นี้)'),
        _critField(e ? 'Price from last (months)' : 'ราคาขายย้อนหลัง (เดือน)', _monthsCtrl,
            tip: e ? 'Average net selling price over this many months; press Calculate again after changing' : 'ราคาขายสุทธิเฉลี่ยย้อนหลังกี่เดือน · แก้แล้วกดคำนวณข้อเสนอใหม่'),
      ]),
      _hRow([
        _critField(e ? 'Age from (days)' : 'อายุตั้งแต่ (วัน)', _age1DaysCtrl),
        _critField(e ? 'Allowance %' : 'ค่าเผื่อ %', _age1PctCtrl),
        _critField(e ? 'Age from (days)' : 'อายุตั้งแต่ (วัน)', _age2DaysCtrl),
        _critField(e ? 'Allowance %' : 'ค่าเผื่อ %', _age2PctCtrl),
      ]),
    ]);

    final g4 = docFilterGroup(4, e ? 'More' : 'เพิ่มเติม', color: _gMore, [
      _pickBox(
        e ? 'Branch' : 'สาขา',
        code: branch?.branchCode,
        name: branch == null ? null : (e && branch.branchNameEng.isNotEmpty ? branch.branchNameEng : branch.branchNameThai),
        emptyText: e ? '— Not specified —' : '— ไม่ระบุสาขา —',
        auto: true,
        onTap: () async {
          final r = await showUserBranchPicker(context, branches: _branches, selectedId: _branchId, isEnglish: e);
          if (r != null && mounted) setState(() => _branchId = r.$2?.id);
        },
      ),
      TextFormField(controller: _descCtrl, readOnly: _isReadOnly, decoration: _hDec(e ? 'Description' : 'คำอธิบาย'), onChanged: (_) => setState(() {})),
    ]);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          titleRow,
          const SizedBox(height: 10),
          if (_headerExpanded) _groupLayout([g1, g2, g3, g4], const [10, 11, 14, 10]) else _headerSummary(e),
        ]),
      ),
    );
  }

  double get _totalAllowance => _lines.fold<double>(0, (s, l) => s + l.allowance);
  double get _totalPrev => _lines.fold<double>(0, (s, l) => s + l.prev);
  double get _totalCost => _lines.fold<double>(0, (s, l) => s + l.costValue);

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
        item(_gDoc, e ? 'As of' : 'ณ วันที่', _dateFmt.format(_docDate)),
        if (_warehouse != null) item(_gParty, e ? 'Warehouse' : 'คลัง', '${_warehouse!.warehouseCode} ${_whName(_warehouse!)}'),
        item(_gFin, e ? 'Allowance' : 'ค่าเผื่อ', _fmt.format(_totalAllowance)),
        if (_descCtrl.text.trim().isNotEmpty) item(_gMore, e ? 'Description' : 'คำอธิบาย', _descCtrl.text.trim()),
      ]),
    );
  }

  // ── การ์ดรายการ ───────────────────────────────────────────────
  Widget _buildLinesSection() {
    final e = _isEnglish;
    final cols = <(String, double, int, bool)>[
      ('#', 28, 0, false),
      (e ? 'Item' : 'สินค้า', 0, 1, false),
      (e ? 'Qty' : 'คงเหลือ', 86, 1, true),
      (e ? 'Cost value' : 'มูลค่าทุน', 104, 1, true),
      (e ? 'Cost/unit' : 'ทุน/หน่วย', 84, 1, true),
      (e ? 'Selling price' : 'ราคาขาย', 96, 2, true),
      (e ? 'NRV/unit' : 'NRV/หน่วย', 84, 2, true),
      (e ? 'Below cost' : 'ต่ำกว่าทุน', 96, 2, true),
      (e ? 'Age (days)' : 'อายุ (วัน)', 76, 3, true),
      (e ? 'Last sold' : 'ขายล่าสุด', 86, 3, false),
      (e ? 'Age %' : '% ตามอายุ', 64, 3, true),
      (e ? 'Proposed' : 'ข้อเสนอ', 96, 4, true),
      (e ? 'Allowance *' : 'ค่าเผื่อ *', 104, 4, true),
      (e ? 'Previous' : 'ค่าเผื่อเดิม', 96, 4, true),
      (e ? 'Change' : 'เปลี่ยนแปลง', 96, 4, true),
      (e ? 'Reason' : 'เหตุผล', 170, 4, false),
    ];
    final shown = [
      for (final l in _lines)
        if (!_onlyWithAllowance || l.allowance > 0 || l.prev > 0 || _proposed(l) > 0) l
    ];
    final rows = <List<Widget>>[];
    for (var i = 0; i < shown.length; i++) {
      final l = shown[i];
      final nrv = _nrvUnit(l), short = _shortfall(l), ap = _agePct(l), ch = l.change;
      rows.add([
        Text('${i + 1}.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey.shade700)),
        _itemBox(l),
        _cBox(_fmt4.format(l.qty), tip: l.uom),
        _cBox(_fmt.format(l.costValue)),
        _cBox(_fmt4.format(l.unitCost)),
        _priceCell(l),
        _cBox(nrv == null ? '—' : _fmt4.format(nrv), color: nrv != null && nrv < l.unitCost ? _errRed : null),
        _cBox(short == null ? '—' : _fmt.format(short), color: (short ?? 0) > 0 ? _errRed : null),
        _cBox(l.ageDays == null ? '—' : '${l.ageDays}', tip: l.lastReceipt == null ? null : '${e ? 'Last received' : 'รับเข้าล่าสุด'} ${_dateFmt.format(parseLocalDate(l.lastReceipt))}'),
        _cBox(l.lastSale == null ? '—' : _dateFmt.format(parseLocalDate(l.lastSale)), right: false),
        _cBox(ap == 0 ? '—' : '${_numText(ap)}%'),
        _cBox(_fmt.format(_proposed(l)), fill: _hAuto),
        _allowanceCell(l),
        _cBox(l.prev == 0 ? '—' : _fmt.format(l.prev)),
        _cBox(_fmt.format(ch), bold: true, fill: _hAuto, color: ch < 0 ? _errRed : null),
        _isReadOnly ? _cBox(l.reasonCtrl.text, right: false) : TextFormField(controller: l.reasonCtrl, style: _numStyle, decoration: _cDec(fill: Colors.white), onChanged: (_) => setState(() {})),
      ]);
    }
    double sum(double Function(_Line) f) => shown.fold<double>(0, (s, l) => s + f(l));
    Widget tot(double v, {Color? color}) =>
        Padding(padding: const EdgeInsets.only(right: 7), child: Text(_fmt.format(v), style: _numStyle.copyWith(fontWeight: FontWeight.bold, color: color)));
    final footer = <Widget>[for (final _ in cols) const SizedBox.shrink()];
    footer[1] = Padding(padding: const EdgeInsets.only(left: 4), child: Text(e ? 'Total ${shown.length} items' : 'รวม ${shown.length} รายการ', style: const TextStyle(fontWeight: FontWeight.bold)));
    footer[3] = tot(sum((l) => l.costValue));
    footer[7] = tot(sum((l) => _shortfall(l) ?? 0));
    footer[11] = tot(sum(_proposed));
    footer[12] = tot(sum((l) => l.allowance));
    footer[13] = tot(sum((l) => l.prev));
    final chSum = sum((l) => l.change);
    footer[14] = tot(chSum, color: chSum < 0 ? _errRed : null);

    final hidden = _lines.length - shown.length;
    return _card(
      e ? 'Items' : 'รายการสินค้า',
      chips: [
        _chip(e ? '${_lines.length} items' : '${_lines.length} รายการ', const Color(0xFF1E4F8F), _hAuto),
        if (_lines.isNotEmpty)
          InkWell(
            onTap: () => setState(() => _onlyWithAllowance = !_onlyWithAllowance),
            borderRadius: BorderRadius.circular(12),
            child: _chip(
                _onlyWithAllowance
                    ? (e ? 'Showing items with allowance${hidden > 0 ? ' (+$hidden hidden)' : ''} - show all' : 'แสดงเฉพาะที่มีค่าเผื่อ${hidden > 0 ? ' (ซ่อน $hidden)' : ''} - แสดงทั้งหมด')
                    : (e ? 'Showing all - only items with allowance' : 'แสดงทั้งหมด - เฉพาะที่มีค่าเผื่อ'),
                const Color(0xFF8A4B00),
                const Color(0xFFFFF0D9)),
          ),
        if (_missingPrev > 0)
          _chip(e ? '$_missingPrev earlier allowances not in this list will be reversed' : 'ค่าเผื่อเดิม $_missingPrev รายการที่ไม่อยู่ในใบนี้จะกลับรายการ', _errRed, const Color(0xFFFDECEA)),
      ],
      actions: [
        if (!_isReadOnly) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact, foregroundColor: ScreenTheme.of(context).bar, side: BorderSide(color: ScreenTheme.of(context).bar)),
            icon: _isProposing ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.calculate_outlined, size: 16),
            label: Text(e ? 'Calculate proposal' : 'คำนวณข้อเสนอ', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            onPressed: _isProposing ? null : _propose,
          ),
          IconButton(
            tooltip: e ? 'Find an item in the list' : 'ค้นหาสินค้าในรายการ',
            icon: Icon(Icons.search, size: 18, color: ScreenTheme.of(context).bar),
            onPressed: _addLine,
          ),
        ],
      ],
      [
        _gridTable(
          cols: cols,
          groupTitle: (g) => switch (g) {
            1 => e ? 'Stock at cost' : 'คงเหลือตามราคาทุน',
            2 => e ? 'Net realisable value' : 'มูลค่าสุทธิที่จะได้รับ',
            3 => e ? 'Stock age' : 'อายุสินค้า',
            _ => e ? 'Allowance' : 'ค่าเผื่อ',
          },
          rows: rows,
          footer: footer,
          empty: Text(e ? 'No items — press Calculate proposal' : 'ไม่มีรายการ — กดคำนวณข้อเสนอ', style: const TextStyle(color: Colors.grey)),
        ),
      ],
    );
  }

  // ── การ์ดสรุปยอด + รายการบัญชี ─────────────────────────────────
  Widget _buildTotalsSection() {
    final e = _isEnglish;
    final change = _lines.fold<double>(0, (s, l) => s + l.change);
    Widget row(String label, double v, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF33404D)))),
            Text(_fmt.format(v), style: _numStyle.copyWith(fontWeight: FontWeight.w600, color: color)),
          ]),
        );
    final figures = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      row(e ? 'Stock at cost' : 'สินค้าคงเหลือตามราคาทุน', _totalCost),
      row(e ? 'Allowance (this review)' : 'ค่าเผื่อ (ใบนี้)', _totalAllowance),
      row(e ? 'Previous allowance' : 'ค่าเผื่อเดิม', _totalPrev),
      row(e ? 'Stock at lower of cost and NRV' : 'สินค้าคงเหลือสุทธิ (ทุนหรือ NRV ที่ต่ำกว่า)', _totalCost - _totalAllowance),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: ScreenTheme.of(context).soft, borderRadius: BorderRadius.circular(6)),
        child: Row(children: [
          Expanded(
              child: Text(change >= 0 ? (e ? 'Write-down loss (THB)' : 'ขาดทุนจากการลดมูลค่า (บาท)') : (e ? 'Reversal of write-down (THB)' : 'กลับรายการค่าเผื่อ (บาท)'),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: ScreenTheme.of(context).ink))),
          Text(_fmt.format(change.abs()), style: _numStyle.copyWith(fontSize: 17, fontWeight: FontWeight.bold, color: change < 0 ? _errRed : ScreenTheme.of(context).ink)),
        ]),
      ),
    ]);
    final hint = Text(
      e
          ? 'Proposal per item = the higher of (cost value - qty x NRV per unit) and (cost value x age %), up to the cost value. NRV per unit = selling price x (1 - selling cost %). '
              'Selling price = average net selling price over the chosen months, else the lowest active sales price list price. Age = days since the last receipt into this warehouse (transfers in not counted). '
              'Posting books only the change from the previous review: increase Dr write-down loss (variance account of the document type) / Cr allowance account (inventory accounting mode screen); decrease the reverse. Item costs do not change.'
          : 'ข้อเสนอต่อสินค้า = ค่าที่สูงกว่าระหว่าง (มูลค่าทุน - จำนวน x NRV ต่อหน่วย) กับ (มูลค่าทุน x % ตามอายุ) ไม่เกินมูลค่าทุน · NRV ต่อหน่วย = ราคาขาย x (1 - % ค่าใช้จ่ายในการขาย) · '
              'ราคาขาย = ราคาขายสุทธิเฉลี่ยย้อนหลังตามจำนวนเดือน ไม่มีขายใช้ราคาต่ำสุดในรายการราคาขาย · อายุ = จำนวนวันนับจากรับเข้าคลังนี้ครั้งล่าสุด (ไม่นับรับโอน) · '
              'ลงบัญชีเฉพาะส่วนเปลี่ยนแปลงจากใบก่อน: เพิ่ม Dr ขาดทุนจากการลดมูลค่า (บัญชีผลต่างของประเภทเอกสาร) / Cr ค่าเผื่อ (หน้าโหมดบัญชีสินค้าคงคลัง) ลดกลับทิศ · ต้นทุนสินค้าไม่เปลี่ยน',
      style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade600),
    );
    return _card(e ? 'Summary' : 'สรุปยอด', [
      LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 700
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: hint), const SizedBox(width: 24), SizedBox(width: 420, child: figures)])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [figures, const SizedBox(height: 10), hint]),
      ),
      if (_id != null && _status != 'Draft' && _status != 'Deleted') ...[
        const SizedBox(height: 14),
        Row(children: [
          Text(_posted ? '${e ? 'Journal' : 'รายการบัญชี'} ${_glDocNo ?? ''}' : (e ? 'Journal preview' : 'ตัวอย่างรายการบัญชี'), style: const TextStyle(fontWeight: FontWeight.bold)),
          const Spacer(),
          if (!_posted) TextButton.icon(onPressed: _loadJournal, icon: const Icon(Icons.receipt_long_outlined, size: 16), label: Text(e ? 'Show' : 'แสดง')),
        ]),
        if (_journalErr != null) Text(_journalErr!, style: const TextStyle(color: _errRed, fontSize: 12.5)),
        if (_journal != null) _journal!.isEmpty ? Text(e ? 'No change - no journal' : 'ไม่มีส่วนเปลี่ยนแปลง - ไม่มีรายการบัญชี') : GlJournalPreview(lines: _journal!, isEnglish: e),
        if (_voidJournal != null) ...[
          const SizedBox(height: 10),
          Text('${e ? 'Reversal' : 'กลับรายการ'} ${_voidGlDocNo ?? ''}${_voidDate == null ? '' : '  ·  $_voidDate'}', style: const TextStyle(fontWeight: FontWeight.bold)),
          GlJournalPreview(lines: _voidJournal!, isEnglish: e),
        ],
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
                          Text(e ? 'No document type with system type 77 is assigned to you — set it up at Document Types and user rights' : 'ยังไม่มีประเภทเอกสารระบบ 77 ที่ผู้ใช้มีสิทธิ์ — ตั้งที่หน้าประเภทเอกสารและสิทธิ์ผู้ใช้',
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
