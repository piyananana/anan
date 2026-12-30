// lib/im/widgets/im_landed_cost_detail_widget.dart — รายละเอียดใบปันต้นทุนแฝง (ต้นทุน B2)
// รูปแบบเดียวกับหน้ารายละเอียดเอกสารมาตรฐาน (ใบขอซื้อ / ใบปรับมูลค่าสินค้า): การ์ดข้อมูลเอกสาร 4 กลุ่มสี · ตารางกริด · แผงอนุมัติ · ประวัติ · สรุปยอด
//   ① เอกสาร ② คลังสินค้า (หน้าค้นหาคลัง — ค่าตั้งต้น = คลังหลัก) ③ วิธีปัน + ยอดค่าใช้จ่าย ④ สาขา + เหตุผล
//   การ์ด "ค่าใช้จ่ายที่ปัน": เลือกบรรทัดใบตั้งหนี้ (ค่าขนส่ง อากร ฯลฯ) ที่ยังปันได้ แก้ยอดที่จะปันได้ไม่เกินยอดคงเหลือ
//   การ์ด "รายการรับที่ปันเข้า": เลือกใบรับสินค้าจากผู้ขายในคลังนี้ (ทุกบรรทัดสินค้าของใบ) · แสดงยอดที่ปัน % ที่ยังอยู่ในคลัง
//     ส่วนที่เข้าสต็อก และส่วนที่เข้าต้นทุนขาย (ประมาณจากยอดคงเหลือปัจจุบัน ระบบคิดใหม่ตอนโพสต์)
// backend: controllers/im/imLandedCostController.js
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
import '../models/im_warehouse.dart';
import '../services/im_cost_adj_service.dart' show imCostAdjStatusLabel;
import '../services/im_landed_cost_service.dart';
import '../services/im_transaction_service.dart';
import '../services/im_warehouse_service.dart';
import 'im_warehouse_list_widget.dart';

import '../models/im_uom.dart';
class ImLandedCostDetailWidget extends StatefulWidget {
  final int? transactionId;
  final bool viewOnly;
  final int resetKey;
  final VoidCallback onSaveSuccess;
  final VoidCallback onCancel;
  final bool canDelete;
  final DocAppBarActions? actions;

  const ImLandedCostDetailWidget({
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
  State<ImLandedCostDetailWidget> createState() => _State();
}

double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
double? _nn(dynamic v) => v == null ? null : _n(v);
String _numText(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
String _nm(Map<String, dynamic> r, String th, String en, bool e) => e && '${r[en] ?? ''}'.trim().isNotEmpty ? '${r[en]}' : '${r[th] ?? ''}';

class _Charge {
  final int apDetailId, apTransactionId;
  final String apDocNo, apDocDate, vendor, description, account;
  final double apAmount, available;
  final TextEditingController amountCtrl;
  _Charge(
      {required this.apDetailId,
      required this.apTransactionId,
      required this.apDocNo,
      required this.apDocDate,
      required this.vendor,
      required this.description,
      required this.account,
      required this.apAmount,
      required this.available,
      required double amount})
      : amountCtrl = TextEditingController(text: _numText(amount));
  double get amount => double.tryParse(amountCtrl.text.replaceAll(',', '')) ?? 0;
}

class _RLine {
  final int imTransactionId, imDetailId, itemId;
  final String docNo, docDate, itemCode, itemName, costing, uom;
  final double qty, value;
  double ratio;
  final TextEditingController weightCtrl, manualCtrl;
  double? postedAllocated, postedToStock, postedToCogs;
  _RLine(
      {required this.imTransactionId,
      required this.imDetailId,
      required this.itemId,
      required this.docNo,
      required this.docDate,
      required this.itemCode,
      required this.itemName,
      required this.costing,
      required this.uom,
      required this.qty,
      required this.value,
      required this.ratio,
      double? weight,
      double? manual})
      : weightCtrl = TextEditingController(text: weight == null ? '' : _numText(weight)),
        manualCtrl = TextEditingController(text: manual == null ? '' : _numText(manual));
  double get weight => double.tryParse(weightCtrl.text.replaceAll(',', '')) ?? 0;
  double get manual => double.tryParse(manualCtrl.text.replaceAll(',', '')) ?? 0;
}

class _State extends State<ImLandedCostDetailWidget> implements DocAppBarActionsHost {
  final _service = ImLandedCostService();
  final _fmt = NumberFormat('#,##0.00');
  final _fmt4 = NumberFormat('#,##0.####');
  final _dateFmt = DateFormat('dd/MM/yyyy');
  final _ymd = DateFormat('yyyy-MM-dd');
  bool _isEnglish = false;
  bool _isLoading = false, _isSaving = false, _headerExpanded = true;

  int? _id;
  String _docNo = 'AUTO';
  DateTime _docDate = DateTime.now();
  String _status = 'Draft', _method = 'VALUE';
  String _source = 'MANUAL'; // PRICE_DIFF = ระบบสร้างจากผลต่างราคาใบแจ้งหนี้ (ต้นทุน B3)
  String? _voidReason, _voidDate, _imDocNo, _glDocNo, _voidGlDocNo;
  ImWarehouse? _warehouse, _mainWarehouse;
  bool _whLoaded = false;
  int? _branchId;
  final _descCtrl = TextEditingController();
  List<_Charge> _charges = [];
  List<_RLine> _lines = [];
  List<DocApprovalStep> _approvals = [];
  String? _approvalMode;
  DocBlock? _reverseBlock, _voidBlock, _deleteBlock;
  List<DocReverseLog> _history = [];
  List<GlJournalLine>? _journal, _voidJournal;
  String? _journalErr;

  static const _sysDocType = '76';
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
  void didUpdateWidget(covariant ImLandedCostDetailWidget old) {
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
    super.dispose();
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
      _journal = _voidJournal = null;
      _journalErr = null;
      if (widget.transactionId == null) {
        _id = null;
        _docType = _docTypes.isNotEmpty ? _docTypes.first : null;
        _docNo = 'AUTO';
        _docDate = DateTime.now();
        _status = 'Draft';
        _source = 'MANUAL';
        _method = 'VALUE';
        _voidReason = _voidDate = _imDocNo = _glDocNo = _voidGlDocNo = null;
        _warehouse = _mainWarehouse;
        _branchId = defaultDocBranchId(warehouseBranchId: _mainWarehouse?.branchId);
        _descCtrl.clear();
        _charges = [];
        _lines = [];
        _approvals = [];
        _approvalMode = null;
        _reverseBlock = _voidBlock = _deleteBlock = null;
        _history = [];
      } else {
        final d = await _service.fetchRow(widget.transactionId!);
        _id = d['id'] as int;
        _docType = _docTypes.where((x) => x.id == d['doc_id']).firstOrNull ??
            ModuleDocument.fromJson({'id': d['doc_id'], 'doc_code': d['doc_code'], 'doc_name_thai': d['doc_name_thai'] ?? '', 'doc_name_eng': d['doc_name_eng'] ?? '', 'sys_doc_type': _sysDocType, 'is_doc_type': true});
        _docNo = '${d['doc_no']}';
        _docDate = parseLocalDate(d['doc_date_txt'] ?? d['doc_date']);
        _status = '${d['status']}';
        _source = '${d['source'] ?? 'MANUAL'}';
        _method = '${d['method'] ?? 'VALUE'}';
        _voidReason = d['void_reason'] as String?;
        _voidDate = d['void_date'] == null ? null : _dateFmt.format(parseLocalDate(d['void_date']));
        _imDocNo = d['im_doc_no'] as String?;
        _glDocNo = d['gl_doc_no'] as String?;
        _voidGlDocNo = d['void_gl_doc_no'] as String?;
        _warehouse = ImWarehouse(id: d['warehouse_id'] as int, warehouseCode: '${d['warehouse_code'] ?? ''}', warehouseNameTh: '${d['warehouse_name_th'] ?? ''}', warehouseNameEn: d['warehouse_name_en'] as String?);
        _branchId = d['branch_id'] as int?;
        _descCtrl.text = '${d['description'] ?? ''}';
        _approvals = DocApprovalStep.listFromJson(d['approvals']);
        _approvalMode = d['approval_mode'] as String?;
        _reverseBlock = DocBlock.fromJson(d['reverse_block']);
        _voidBlock = DocBlock.fromJson(d['void_block']);
        _deleteBlock = DocBlock.fromJson(d['delete_block']);
        _history = DocReverseLog.listFromJson(d['reverse_history']);
        _charges = [
          for (final c in (d['charges'] as List).cast<Map<String, dynamic>>())
            _Charge(
              apDetailId: c['ap_detail_id'] as int,
              apTransactionId: c['ap_transaction_id'] as int,
              apDocNo: '${c['ap_doc_no'] ?? ''}',
              apDocDate: '${c['ap_doc_date'] ?? ''}',
              vendor: '${c['vendor_code'] ?? ''}  ${_nm(c, 'vendor_name_th', 'vendor_name_en', e)}',
              description: '${c['description'] ?? ''}',
              account: '${c['account_code'] ?? ''}  ${_nm(c, 'account_name_thai', 'account_name_eng', e)}',
              apAmount: _n(c['ap_amount']),
              available: _n(c['ap_amount']) - _n(c['allocated_other']),
              amount: _n(c['amount']),
            ),
        ];
        _lines = [
          for (final l in (d['lines'] as List).cast<Map<String, dynamic>>())
            _RLine(
              imTransactionId: l['im_transaction_id'] as int,
              imDetailId: l['im_detail_id'] as int,
              itemId: l['item_id'] as int,
              docNo: '${l['doc_no'] ?? ''}',
              docDate: '${l['doc_date'] ?? ''}',
              itemCode: '${l['item_code']}',
              itemName: _nm(l, 'item_name_th', 'item_name_en', e),
              costing: '${l['costing_method'] ?? ''}',
              uom: uomNameOf(l, e),
              qty: _n(l['qty']),
              value: _n(l['value_lc']),
              ratio: _n(_posted ? l['onhand_ratio'] : l['cur_ratio']),
              weight: _nn(l['weight']),
              manual: _nn(l['manual_amount']),
            )
              ..postedAllocated = _nn(l['allocated'])
              ..postedToStock = _nn(l['to_stock'])
              ..postedToCogs = _nn(l['to_cogs']),
        ];
        if (_posted) _loadJournal();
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

  // ── การปัน (ตัวอย่างบนจอ — backend คิดซ้ำตอนโพสต์) ─────────────
  double get _totalCharges => _charges.fold(0.0, (s, c) => s + c.amount);

  List<double> _allocations() {
    final total = (_totalCharges * 100).roundToDouble() / 100;
    final basis = [
      for (final l in _lines)
        switch (_method) {
          'QTY' => l.qty,
          'WEIGHT' => l.weight,
          'MANUAL' => l.manual,
          _ => l.value,
        }
    ];
    if (_method == 'MANUAL') return basis;
    final sum = basis.fold(0.0, (a, b) => a + b);
    if (sum <= 0) return [for (final _ in basis) 0];
    final out = [for (final b in basis) (total * b / sum * 100).roundToDouble() / 100];
    final diff = ((total - out.fold(0.0, (a, b) => a + b)) * 100).roundToDouble() / 100;
    if (diff.abs() >= 0.005 && out.isNotEmpty) {
      var k = 0;
      for (var i = 0; i < basis.length; i++) {
        if (basis[i] > basis[k]) k = i;
      }
      out[k] = ((out[k] + diff) * 100).roundToDouble() / 100;
    }
    return out;
  }

  ({double alloc, double stock, double cogs}) _split(_RLine l, double alloc) {
    if (_posted && l.postedAllocated != null) return (alloc: l.postedAllocated!, stock: l.postedToStock ?? 0, cogs: l.postedToCogs ?? 0);
    final stock = l.costing == 'STANDARD' ? 0.0 : (alloc * l.ratio * 100).roundToDouble() / 100;
    return (alloc: alloc, stock: stock, cogs: ((alloc - stock) * 100).roundToDouble() / 100);
  }

  // ── เลือกค่าใช้จ่าย / ใบรับ ─────────────────────────────────────
  Future<void> _pickCharges() async {
    final e = _isEnglish;
    final qCtrl = TextEditingController();
    List<LcRow> rows = [];
    bool loading = true, started = false;
    final picked = <int, LcRow>{};
    Future<void> search(void Function(void Function()) set) async {
      set(() => loading = true);
      try {
        rows = await _service.apCharges(q: qCtrl.text.trim(), exceptId: _id);
      } catch (_) {
        rows = [];
      }
      set(() => loading = false);
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        if (!started) {
          started = true;
          WidgetsBinding.instance.addPostFrameCallback((_) => search(set));
        }
        return AlertDialog(
          title: Text(e ? 'Select charges from AP bills' : 'เลือกค่าใช้จ่ายจากใบตั้งหนี้', style: const TextStyle(fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: 820,
            height: 520,
            child: Column(children: [
              TextField(
                controller: qCtrl,
                autofocus: true,
                decoration: InputDecoration(
                    labelText: e ? 'Bill no. / vendor / description, then Enter' : 'เลขที่ใบตั้งหนี้ / ผู้ขาย / รายละเอียด แล้วกด Enter',
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    isDense: true),
                onSubmitted: (_) => search(set),
              ),
              const SizedBox(height: 6),
              Text(e ? 'Posted AP bill lines with an expense account that still have an amount to allocate' : 'บรรทัดใบตั้งหนี้ที่ Post แล้ว มีบัญชีค่าใช้จ่าย และยังมียอดที่ปันได้',
                  style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade600)),
              const SizedBox(height: 6),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : rows.isEmpty
                        ? Center(child: Text(e ? 'Nothing found' : 'ไม่พบรายการ', style: const TextStyle(color: Colors.grey)))
                        : ListView(children: [
                            for (final r in rows)
                              CheckboxListTile(
                                dense: true,
                                value: picked.containsKey(r['ap_detail_id']) || _charges.any((c) => c.apDetailId == r['ap_detail_id']),
                                onChanged: _charges.any((c) => c.apDetailId == r['ap_detail_id'])
                                    ? null
                                    : (v) => set(() => v == true ? picked[r['ap_detail_id'] as int] = r : picked.remove(r['ap_detail_id'])),
                                title: Text('${r['doc_no']}  ${arDateTxt(r['doc_date'])}  ·  ${r['description'] ?? ''}', style: const TextStyle(fontSize: 13)),
                                subtitle: Text('${r['vendor_code'] ?? ''} ${_nm(r, 'vendor_name_th', 'vendor_name_en', e)}  ·  ${r['account_code'] ?? ''} ${_nm(r, 'account_name_thai', 'account_name_eng', e)}',
                                    style: const TextStyle(fontSize: 12)),
                                secondary: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                                  Text(_fmt.format(_n(r['available'])), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                  Text('${e ? 'of' : 'จาก'} ${_fmt.format(_n(r['amount']))}', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                                ]),
                              ),
                          ]),
              ),
            ]),
          ),
          actions: [
            Text(e ? '${picked.length} selected   ' : 'เลือก ${picked.length} รายการ   '),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Close' : 'ปิด', style: const TextStyle(color: Colors.red))),
            ElevatedButton(onPressed: picked.isEmpty ? null : () => Navigator.pop(ctx, true), child: Text(e ? 'Add' : 'เพิ่ม')),
          ],
        );
      }),
    );
    qCtrl.dispose();
    if (ok != true || !mounted) return;
    setState(() {
      for (final r in picked.values) {
        _charges.add(_Charge(
          apDetailId: r['ap_detail_id'] as int,
          apTransactionId: r['ap_transaction_id'] as int,
          apDocNo: '${r['doc_no']}',
          apDocDate: '${r['doc_date'] ?? ''}',
          vendor: '${r['vendor_code'] ?? ''}  ${_nm(r, 'vendor_name_th', 'vendor_name_en', e)}',
          description: '${r['description'] ?? ''}',
          account: '${r['account_code'] ?? ''}  ${_nm(r, 'account_name_thai', 'account_name_eng', e)}',
          apAmount: _n(r['amount']),
          available: _n(r['available']),
          amount: _n(r['available']),
        ));
      }
    });
  }

  Future<void> _pickReceipts() async {
    final e = _isEnglish;
    final wh = _warehouse?.id;
    if (wh == null) return _warn(e ? 'Please select a warehouse first' : 'กรุณาเลือกคลังสินค้าก่อน');
    final qCtrl = TextEditingController();
    List<LcRow> rows = [];
    bool loading = true, started = false;
    final picked = <int>{};
    final have = {for (final l in _lines) l.imTransactionId};
    Future<void> search(void Function(void Function()) set) async {
      set(() => loading = true);
      try {
        rows = await _service.receipts(wh, q: qCtrl.text.trim());
      } catch (_) {
        rows = [];
      }
      set(() => loading = false);
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        if (!started) {
          started = true;
          WidgetsBinding.instance.addPostFrameCallback((_) => search(set));
        }
        return AlertDialog(
          title: Text(e ? 'Select goods receipts' : 'เลือกใบรับสินค้า', style: const TextStyle(fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: 820,
            height: 520,
            child: Column(children: [
              TextField(
                controller: qCtrl,
                autofocus: true,
                decoration: InputDecoration(
                    labelText: e ? 'Receipt no. / vendor / PO no., then Enter' : 'เลขที่ใบรับ / ผู้ขาย / เลขที่ใบสั่งซื้อ แล้วกด Enter',
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    isDense: true),
                onSubmitted: (_) => search(set),
              ),
              const SizedBox(height: 6),
              Text(
                  e
                      ? 'Posted vendor receipts (10/11/12/14) in ${_warehouse!.warehouseCode}; every stock line of a receipt is added'
                      : 'ใบรับสินค้าจากผู้ขาย (10/11/12/14) ที่ Post แล้ว ในคลัง ${_warehouse!.warehouseCode} · เพิ่มทุกบรรทัดสินค้าของใบ',
                  style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade600)),
              const SizedBox(height: 6),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : rows.isEmpty
                        ? Center(child: Text(e ? 'Nothing found' : 'ไม่พบรายการ', style: const TextStyle(color: Colors.grey)))
                        : ListView(children: [
                            for (final r in rows)
                              CheckboxListTile(
                                dense: true,
                                value: picked.contains(r['id']) || have.contains(r['id']),
                                onChanged: have.contains(r['id']) ? null : (v) => set(() => v == true ? picked.add(r['id'] as int) : picked.remove(r['id'])),
                                title: Text('${r['doc_no']}  ${arDateTxt(r['doc_date'])}${r['po_doc_no'] == null ? '' : '  ·  PO ${r['po_doc_no']}'}', style: const TextStyle(fontSize: 13)),
                                subtitle: Text('${r['vendor_code'] ?? ''} ${_nm(r, 'vendor_name_th', 'vendor_name_en', e)}  ·  ${r['lines']} ${e ? 'lines' : 'รายการ'}',
                                    style: const TextStyle(fontSize: 12)),
                                secondary: Text(_fmt.format(_n(r['value_lc'])), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              ),
                          ]),
              ),
            ]),
          ),
          actions: [
            Text(e ? '${picked.length} selected   ' : 'เลือก ${picked.length} ใบ   '),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Close' : 'ปิด', style: const TextStyle(color: Colors.red))),
            ElevatedButton(onPressed: picked.isEmpty ? null : () => Navigator.pop(ctx, true), child: Text(e ? 'Add' : 'เพิ่ม')),
          ],
        );
      }),
    );
    qCtrl.dispose();
    if (ok != true || !mounted) return;
    try {
      final rl = await _service.receiptLines(wh, picked.toList());
      if (!mounted) return;
      setState(() {
        for (final x in rl) {
          if (_lines.any((l) => l.imDetailId == x['im_detail_id'])) continue;
          _lines.add(_RLine(
            imTransactionId: x['im_transaction_id'] as int,
            imDetailId: x['im_detail_id'] as int,
            itemId: x['item_id'] as int,
            docNo: '${x['doc_no']}',
            docDate: '${x['doc_date'] ?? ''}',
            itemCode: '${x['item_code']}',
            itemName: _nm(x, 'item_name_th', 'item_name_en', e),
            costing: '${x['costing_method'] ?? ''}',
            uom: uomNameOf(x, e),
            qty: _n(x['qty']),
            value: _n(x['value_lc']),
            ratio: _n(x['onhand_ratio']),
          ));
        }
      });
    } catch (ex) {
      _warn('$ex'.replaceFirst('Exception: ', ''));
    }
  }

  String arDateTxt(dynamic v) => v == null || '$v'.isEmpty ? '' : _dateFmt.format(parseLocalDate(v));

  // ── บันทึก ─────────────────────────────────────────────────────
  Map<String, dynamic> _savePayload() => {
        'doc_id': _docType?.id,
        'doc_date': _ymd.format(_docDate),
        'warehouse_id': _warehouse?.id,
        'branch_id': _branchId,
        'method': _method,
        'description': _descCtrl.text.trim(),
        'charges': [for (final c in _charges) {'ap_detail_id': c.apDetailId, 'amount': c.amount}],
        'lines': [
          for (final l in _lines)
            {
              'im_transaction_id': l.imTransactionId,
              'im_detail_id': l.imDetailId,
              'weight': _method == 'WEIGHT' ? l.weight : null,
              'manual_amount': _method == 'MANUAL' ? l.manual : null,
            }
        ],
      };

  bool _validate() {
    final e = _isEnglish;
    String? m;
    if (_docType == null) {
      m = e ? 'Please select a document type' : 'กรุณาเลือกประเภทเอกสาร';
    } else if (_warehouse == null) {
      m = e ? 'Please select a warehouse' : 'กรุณาเลือกคลังสินค้า';
    } else if (_charges.isEmpty) {
      m = e ? 'Add at least one charge from an AP bill' : 'กรุณาเพิ่มค่าใช้จ่ายจากใบตั้งหนี้อย่างน้อย 1 รายการ';
    } else if (_lines.isEmpty) {
      m = e ? 'Add the goods receipts to allocate to' : 'กรุณาเพิ่มใบรับสินค้าที่จะปันเข้า';
    } else if (_charges.any((c) => c.amount <= 0 || c.amount > c.available + 0.005)) {
      m = e ? 'Each charge must be more than 0 and not over the amount still available' : 'ยอดที่ปันของแต่ละค่าใช้จ่ายต้องมากกว่า 0 และไม่เกินยอดที่ยังปันได้';
    } else if (_method == 'WEIGHT' && _lines.fold(0.0, (s, l) => s + l.weight) <= 0) {
      m = e ? 'Enter the weight of the lines' : 'กรุณากรอกน้ำหนักของรายการ';
    } else if (_method == 'MANUAL' && (_lines.fold(0.0, (s, l) => s + l.manual) - _totalCharges).abs() > 0.005) {
      m = e ? 'Manual amounts must add up to the total charges' : 'ยอดที่กรอกเองต้องรวมเท่ายอดค่าใช้จ่าย';
    }
    if (m != null) _warn(m);
    return m == null;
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
                  ? 'The part still on hand raises the item cost; the part already sold goes to COGS. Stock on hand is read again at posting.'
                  : 'ส่วนที่ยังอยู่ในคลังเพิ่มต้นทุนสินค้า ส่วนที่ขาย/เบิกไปแล้วลงต้นทุนขาย · ระบบอ่านยอดคงเหลืออีกครั้งตอนโพสต์'),
              const SizedBox(height: 12),
              GlJournalPreview(lines: j, isEnglish: e),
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
      if (mounted) await autoOpenPrintSetAfterPost(context, module: 'LDC', recordId: _id); // D6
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
          ? (e ? 'Restore the exact costs from before posting and remove the inventory document and journal?' : 'คืนต้นทุนก่อนโพสต์ตรงตัว และลบเอกสารสินค้าและรายการบัญชีที่สร้าง?')
          : (e ? 'Reverse to draft? Pending approvals are skipped; submit again after editing.' : 'ถอยเป็นร่าง? ผู้อนุมัติที่ยังไม่ตัดสินจะถูกข้าม แก้ไขแล้วส่งอนุมัติใหม่'),
      confirmLabel: e ? 'Reverse to Draft' : 'ถอยเป็นร่าง',
      color: Colors.orange[800]!,
      action: (r) => _service.reverse(_id!, r),
    );
  }

  void _voidDoc() {
    final e = _isEnglish;
    _reasonAction(
      title: e ? 'Void Landed Cost' : 'ยกเลิกใบปันต้นทุนแฝง',
      message: e
          ? 'Take the landed cost back out of the stock now on hand today, reverse the journal and free the AP bill lines for another allocation?'
          : 'ดึงต้นทุนแฝงออกจากยอดคงเหลือปัจจุบัน ณ วันนี้ กลับรายการบัญชี และคืนยอดของบรรทัดใบตั้งหนี้ให้ปันใหม่ได้?',
      confirmLabel: e ? 'Void' : 'ยกเลิกเอกสาร',
      color: Colors.red[700]!,
      action: (r) => _service.voidDoc(_id!, r),
    );
  }

  void _deleteDoc() {
    final e = _isEnglish;
    _reasonAction(
      title: e ? 'Delete' : 'ลบใบปันต้นทุนแฝง',
      message: e ? 'Delete this draft? It is kept as Deleted for audit.' : 'ลบร่างนี้? ระบบเก็บไว้ด้วยสถานะ "ลบแล้ว" เพื่อตรวจสอบ',
      confirmLabel: e ? 'Delete' : 'ลบ',
      color: Colors.red[700]!,
      action: (r) => _service.delete(_id!, r),
      closeAfter: true,
    );
  }

  List<DocBarAction> _barActions(BuildContext context, bool en) {
    final perm = MenuScope.of(context);
    final canCreate = perm?.canCreate ?? true;
    final busy = _isSaving;
    VoidCallback? guard(DocBlock? b, VoidCallback f) => b != null || busy ? null : f;
    final editable = _status == 'Draft' && !widget.viewOnly;
    final a = <DocBarAction>[];
    // ชุดพิมพ์ (user 2026-12-30): ใบสำคัญ GL ของเอกสาร — มีหลังโพสต์เท่านั้น
    if (_id != null && (_status == 'Posted' || _status == 'Void') && (perm?.canPrint ?? true)) {
      a.add(DocBarAction.secondary(en ? 'Print' : 'พิมพ์', () => showImPrintSetDialog(context, module: 'LDC', recordId: _id!), DocBarColors.save));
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
    if (_status == 'Approved' && canCreate && !widget.viewOnly) a.add(DocBarAction.primary(en ? 'Post' : 'โพสต์', busy ? null : _post, DocBarColors.post));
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

  InputDecoration _cDec({Color? fill, String? hint, bool err = false}) => InputDecoration(
        isDense: false,
        constraints: const BoxConstraints.tightFor(height: _cellH),
        contentPadding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        border: const OutlineInputBorder(),
        enabledBorder: err ? const OutlineInputBorder(borderSide: BorderSide(color: _errRed, width: 1.4)) : null,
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
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: _numStyle.copyWith(fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: color ?? (f == _hRo ? _ink2 : Colors.black87))),
    );
    return Tooltip(message: tip ?? text, child: box);
  }

  Widget _numCell(TextEditingController c, {String? hint, bool err = false}) => _isReadOnly
      ? _cBox(c.text)
      : TextFormField(
          controller: c,
          textAlign: TextAlign.right,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          style: _numStyle,
          decoration: _cDec(hint: hint, err: err),
          onChanged: (_) => setState(() {}),
        );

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
              ])),
              for (final a in actions) ...[const SizedBox(width: 8), a],
            ]),
            const SizedBox(height: 10),
            ...children,
          ]),
        ),
      );

  Widget _addButton(String label, VoidCallback? onPressed) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: ScreenTheme.of(context).bar, side: BorderSide(color: ScreenTheme.of(context).bar)),
        icon: const Icon(Icons.add, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        onPressed: onPressed,
      );

  Widget _delButton(VoidCallback onPressed) => IconButton(
        tooltip: _isEnglish ? 'Delete line' : 'ลบรายการ',
        icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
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

  String _methodName(String m) => switch (m) {
        'QTY' => _isEnglish ? 'By quantity' : 'ตามจำนวน',
        'WEIGHT' => _isEnglish ? 'By weight' : 'ตามน้ำหนัก',
        'MANUAL' => _isEnglish ? 'Manual amount' : 'กำหนดยอดเอง',
        _ => _isEnglish ? 'By value' : 'ตามมูลค่า',
      };
  String _whName(ImWarehouse w) => _isEnglish && (w.warehouseNameEn ?? '').isNotEmpty ? w.warehouseNameEn! : w.warehouseNameTh;
  String _docTypeLabel(ModuleDocument d) => _isEnglish && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai;

  Future<void> _selectWarehouse(ImWarehouse w) async {
    final e = _isEnglish;
    if (_warehouse?.id == w.id) return;
    if (_lines.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(e ? 'Change warehouse' : 'เปลี่ยนคลัง'),
          content: Text(e ? 'Receipt lines belong to the old warehouse and will be removed. Continue?' : 'รายการรับเป็นของคลังเดิม จะถูกล้างออก ดำเนินการต่อ?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Change' : 'เปลี่ยน')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() {
      _warehouse = w;
      _lines = [];
      _branchId ??= w.branchId;
    });
  }

  // ── การ์ดข้อมูลเอกสาร ─────────────────────────────────────────
  Widget _buildHeaderSection() {
    final e = _isEnglish;
    final branch = findBranch(_branches, _branchId);
    final titleRow = Row(children: [
      Expanded(
        child: Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(e ? 'Document Header' : 'ข้อมูลเอกสาร', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          if (_docNo.isNotEmpty && _docNo != 'AUTO') Text(_docNo, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: ScreenTheme.of(context).ink)),
          docStatusBadge(_status, label: imCostAdjStatusLabel(_status, e)),
          if (_source == 'PRICE_DIFF')
            Tooltip(
              message: e
                  ? 'Created by the system from the invoice price difference of a goods receipt; reverse or void it from that goods receipt'
                  : 'ระบบสร้างจากผลต่างราคาใบแจ้งหนี้ของใบรับสินค้า ถอยหรือยกเลิกที่ใบรับสินค้านั้น',
              child: docStatusBadge('Auto', label: e ? 'Invoice price difference' : 'ผลต่างราคาใบแจ้งหนี้'),
            ),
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
            decoration: _hDec(e ? 'Doc Date' : 'วันที่เอกสาร', req: true, auto: true, suffixIcon: _isReadOnly ? null : _calIcon),
            child: Text(_dateFmt.format(_docDate), maxLines: 1),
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
        onTap: () => ImWarehouseListWidget.search(context, onSelected: _selectWarehouse),
      ),
      Text(e ? 'One warehouse per document; receipts must be in this warehouse' : 'หนึ่งใบหนึ่งคลัง · ใบรับที่เลือกต้องอยู่ในคลังนี้', style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade600)),
    ]);

    final g3 = docFilterGroup(3, e ? 'Allocation' : 'การปัน', color: _gFin, [
      DropdownButtonFormField<String>(
        value: _method,
        isExpanded: true,
        isDense: true,
        decoration: _hDec(e ? 'Allocation method' : 'วิธีปัน', req: true),
        items: [for (final m in const ['VALUE', 'QTY', 'WEIGHT', 'MANUAL']) DropdownMenuItem(value: m, child: Text(_methodName(m), overflow: TextOverflow.ellipsis))],
        onChanged: _isReadOnly ? null : (v) => setState(() => _method = v ?? 'VALUE'),
      ),
      InputDecorator(
        decoration: _hDec(e ? 'Total charges (THB)' : 'ยอดค่าใช้จ่ายรวม (บาท)', forcedReadOnly: true),
        child: Text(_fmt.format(_totalCharges), textAlign: TextAlign.right, style: _numStyle.copyWith(fontWeight: FontWeight.bold)),
      ),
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
      TextFormField(controller: _descCtrl, readOnly: _isReadOnly, decoration: _hDec(e ? 'Description (e.g. shipment / invoice no.)' : 'คำอธิบาย (เช่น เลขที่ชิปเมนต์/อินวอยซ์)'), onChanged: (_) => setState(() {})),
    ]);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          titleRow,
          const SizedBox(height: 10),
          if (_headerExpanded) _groupLayout([g1, g2, g3, g4], const [10, 11, 10, 12]) else _headerSummary(e),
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
        item(_gDoc, e ? 'Date' : 'วันที่', _dateFmt.format(_docDate)),
        if (_warehouse != null) item(_gParty, e ? 'Warehouse' : 'คลัง', '${_warehouse!.warehouseCode} ${_whName(_warehouse!)}'),
        item(_gFin, e ? 'Method' : 'วิธีปัน', _methodName(_method)),
        item(_gFin, e ? 'Charges' : 'ค่าใช้จ่าย', _fmt.format(_totalCharges)),
        if (_descCtrl.text.trim().isNotEmpty) item(_gMore, e ? 'Description' : 'คำอธิบาย', _descCtrl.text.trim()),
      ]),
    );
  }

  // ── การ์ดค่าใช้จ่าย ─────────────────────────────────────────────
  Widget _buildChargesSection() {
    final e = _isEnglish;
    final cols = <(String, double, int, bool)>[
      ('#', 28, 0, false),
      (e ? 'AP bill' : 'ใบตั้งหนี้', 150, 1, false),
      (e ? 'Vendor' : 'ผู้ขาย', 0, 1, false),
      (e ? 'Description' : 'รายละเอียด', 0, 2, false),
      (e ? 'Expense account' : 'บัญชีค่าใช้จ่าย', 200, 2, false),
      (e ? 'Bill amount' : 'ยอดในใบตั้งหนี้', 110, 3, true),
      (e ? 'Available' : 'ยังปันได้', 110, 3, true),
      (e ? 'Allocate *' : 'ยอดที่ปัน *', 120, 3, true),
      if (!_isReadOnly) ('', 36, 0, false),
    ];
    final rows = <List<Widget>>[];
    for (var i = 0; i < _charges.length; i++) {
      final c = _charges[i];
      rows.add([
        Text('${i + 1}.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey.shade700)),
        _cBox('${c.apDocNo}  ${arDateTxt(c.apDocDate)}', right: false),
        _cBox(c.vendor, right: false),
        _cBox(c.description, right: false),
        _cBox(c.account, right: false),
        _cBox(_fmt.format(c.apAmount)),
        _cBox(_posted ? '' : _fmt.format(c.available)),
        _numCell(c.amountCtrl, err: !_isReadOnly && (c.amount <= 0 || c.amount > c.available + 0.005)),
        if (!_isReadOnly) _delButton(() => setState(() => _charges.removeAt(i))),
      ]);
    }
    final footer = <Widget>[for (final _ in cols) const SizedBox.shrink()];
    footer[1] = Padding(padding: const EdgeInsets.only(left: 4), child: Text(e ? 'Total ${_charges.length} lines' : 'รวม ${_charges.length} รายการ', style: const TextStyle(fontWeight: FontWeight.bold)));
    footer[7] = Padding(padding: const EdgeInsets.only(right: 7), child: Text(_fmt.format(_totalCharges), style: _numStyle.copyWith(fontWeight: FontWeight.bold)));
    return _card(
      e ? 'Charges to Allocate' : 'ค่าใช้จ่ายที่ปัน',
      chips: [_chip(e ? 'From AP bills' : 'จากใบตั้งหนี้', const Color(0xFF1E4F8F), _hAuto)],
      actions: [if (!_isReadOnly) _addButton(e ? 'Add Charges' : 'เพิ่มค่าใช้จ่าย', _pickCharges)],
      [
        _gridTable(
          cols: cols,
          groupTitle: (g) => switch (g) {
            1 => e ? 'AP bill' : 'ใบตั้งหนี้',
            2 => e ? 'Charge' : 'ค่าใช้จ่าย',
            _ => e ? 'Amount (THB, before VAT)' : 'ยอด (บาท ก่อน VAT)',
          },
          rows: rows,
          footer: footer,
          empty: Text(e ? 'No charges — click Add Charges' : 'ยังไม่มีค่าใช้จ่าย — กดเพิ่มค่าใช้จ่าย', style: const TextStyle(color: Colors.grey)),
        ),
      ],
    );
  }

  // ── การ์ดรายการรับ ─────────────────────────────────────────────
  Widget _buildLinesSection() {
    final e = _isEnglish;
    final alloc = _allocations();
    final cols = <(String, double, int, bool)>[
      ('#', 28, 0, false),
      (e ? 'Receipt' : 'ใบรับ', 150, 1, false),
      (e ? 'Item' : 'สินค้า', 0, 1, false),
      (e ? 'Qty' : 'จำนวน', 90, 2, true),
      (e ? 'Receipt value' : 'มูลค่ารับ', 110, 2, true),
      if (_method == 'WEIGHT') (e ? 'Weight *' : 'น้ำหนัก *', 100, 2, true),
      if (_method == 'MANUAL') (e ? 'Amount *' : 'ยอดที่ปัน *', 110, 2, true),
      (e ? 'Allocated' : 'ยอดที่ปัน', 110, 3, true),
      (e ? 'On hand %' : 'คงเหลือ %', 84, 3, true),
      (e ? 'To stock' : 'เข้าต้นทุนสินค้า', 120, 4, true),
      (e ? 'To COGS' : 'เข้าต้นทุนขาย', 110, 4, true),
      if (!_isReadOnly) ('', 36, 0, false),
    ];
    final rows = <List<Widget>>[];
    double sA = 0, sS = 0, sC = 0;
    for (var i = 0; i < _lines.length; i++) {
      final l = _lines[i];
      final sp = _split(l, i < alloc.length ? alloc[i] : 0);
      sA += sp.alloc;
      sS += sp.stock;
      sC += sp.cogs;
      rows.add([
        Text('${i + 1}.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey.shade700)),
        _cBox('${l.docNo}  ${arDateTxt(l.docDate)}', right: false),
        _cBox('${l.itemCode}  ${l.itemName}', right: false, tip: '${l.itemCode}  ${l.itemName}  (${l.costing})'),
        _cBox('${_fmt4.format(l.qty)} ${l.uom}'),
        _cBox(_fmt.format(l.value)),
        if (_method == 'WEIGHT') _numCell(l.weightCtrl, hint: 'kg'),
        if (_method == 'MANUAL') _numCell(l.manualCtrl),
        _cBox(_fmt.format(sp.alloc), bold: true, fill: _hAuto),
        _cBox(l.costing == 'STANDARD' ? (e ? 'std' : 'มาตรฐาน') : '${(l.ratio * 100).toStringAsFixed(0)}%', fill: _hAuto,
            tip: l.costing == 'STANDARD'
                ? (e ? 'Standard cost: all to the variance account' : 'ต้นทุนมาตรฐาน: ลงบัญชีผลต่างทั้งหมด')
                : (e ? 'Share of this receipt still on hand' : 'สัดส่วนของใบรับนี้ที่ยังอยู่ในคลัง')),
        _cBox(_fmt.format(sp.stock), fill: _hAuto),
        _cBox(_fmt.format(sp.cogs), fill: _hAuto, color: sp.cogs > 0 ? const Color(0xFF8A4B00) : null),
        if (!_isReadOnly) _delButton(() => setState(() => _lines.removeAt(i))),
      ]);
    }
    final footer = <Widget>[for (final _ in cols) const SizedBox.shrink()];
    Widget ft(double v) => Padding(padding: const EdgeInsets.only(right: 7), child: Text(_fmt.format(v), style: _numStyle.copyWith(fontWeight: FontWeight.bold)));
    footer[1] = Padding(padding: const EdgeInsets.only(left: 4), child: Text(e ? 'Total ${_lines.length} lines' : 'รวม ${_lines.length} รายการ', style: const TextStyle(fontWeight: FontWeight.bold)));
    final iA = cols.indexWhere((c) => c.$1 == (e ? 'Allocated' : 'ยอดที่ปัน'));
    footer[iA] = ft(sA);
    footer[iA + 2] = ft(sS);
    footer[iA + 3] = ft(sC);
    return _card(
      e ? 'Receipts to Allocate To' : 'รายการรับที่ปันเข้า',
      chips: [
        _chip(_methodName(_method), const Color(0xFF1E4F8F), _hAuto),
        _chip(_posted ? (e ? 'Values at posting' : 'ค่าตอนโพสต์') : (e ? 'Estimated from stock now — recalculated at posting' : 'ประมาณจากยอดคงเหลือตอนนี้ — คิดใหม่ตอนโพสต์'),
            const Color(0xFF8A4B00), const Color(0xFFFFF0D9)),
      ],
      actions: [if (!_isReadOnly) _addButton(e ? 'Add Receipts' : 'เพิ่มใบรับสินค้า', _pickReceipts)],
      [
        _gridTable(
          cols: cols,
          groupTitle: (g) => switch (g) {
            1 => e ? 'Goods receipt' : 'ใบรับสินค้า',
            2 => e ? 'Basis' : 'ฐานการปัน',
            3 => e ? 'Allocation' : 'การปัน',
            _ => e ? 'Goes to' : 'ลงบัญชี',
          },
          rows: rows,
          footer: footer,
          empty: Text(e ? 'No receipts — click Add Receipts' : 'ยังไม่มีใบรับ — กดเพิ่มใบรับสินค้า', style: const TextStyle(color: Colors.grey)),
        ),
      ],
    );
  }

  Widget _buildTotalsSection() {
    final e = _isEnglish;
    final alloc = _allocations();
    double sS = 0, sC = 0;
    for (var i = 0; i < _lines.length; i++) {
      final sp = _split(_lines[i], i < alloc.length ? alloc[i] : 0);
      sS += sp.stock;
      sC += sp.cogs;
    }
    Widget row(String label, double v, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF33404D)))),
            Text(_fmt.format(v), style: _numStyle.copyWith(fontWeight: FontWeight.w600, color: color)),
          ]),
        );
    final figures = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      row(e ? 'Into item cost (on hand)' : 'เข้าต้นทุนสินค้า (ส่วนที่ยังอยู่ในคลัง)', sS),
      row(e ? 'To COGS / variance (already sold)' : 'เข้าต้นทุนขาย/ผลต่าง (ส่วนที่ขายไปแล้ว)', sC, color: sC > 0 ? const Color(0xFF8A4B00) : null),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: ScreenTheme.of(context).soft, borderRadius: BorderRadius.circular(6)),
        child: Row(children: [
          Expanded(child: Text(e ? 'Total charges (THB)' : 'ค่าใช้จ่ายที่ปันรวม (บาท)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: ScreenTheme.of(context).ink))),
          Text(_fmt.format(_totalCharges), style: _numStyle.copyWith(fontSize: 17, fontWeight: FontWeight.bold, color: ScreenTheme.of(context).ink)),
        ]),
      ),
    ]);
    final hint = Text(
      e
          ? 'FIFO / specific items: the share still on hand is the remaining part of the layer created by that receipt, and the cost goes into that layer. Average-cost items: on hand / quantity received (up to 100%). Standard-cost items go to the variance account. Credit = the expense account of each AP bill line.'
          : 'สินค้า FIFO/เฉพาะเจาะจง: ส่วนที่ยังอยู่ในคลัง = ส่วนที่เหลือของชั้นต้นทุนจากใบรับนั้น และเพิ่มต้นทุนเข้าชั้นนั้น · สินค้าถัวเฉลี่ย: คงเหลือ ÷ จำนวนที่รับ (ไม่เกิน 100%) · ต้นทุนมาตรฐาน: ลงบัญชีผลต่าง · ด้านเครดิต = บัญชีค่าใช้จ่ายของบรรทัดใบตั้งหนี้',
      style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade600),
    );
    return _card(e ? 'Summary' : 'สรุปยอด', [
      LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 700
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: hint), const SizedBox(width: 24), SizedBox(width: 400, child: figures)])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [figures, const SizedBox(height: 10), hint]),
      ),
      if (_id != null && _status != 'Draft' && _status != 'Deleted') ...[
        const SizedBox(height: 14),
        Row(children: [
          Text(_posted ? '${e ? 'Journal' : 'รายการบัญชี'} ${_glDocNo ?? ''}${_imDocNo == null ? '' : '  ·  ${e ? 'inventory doc' : 'เอกสารสินค้า'} $_imDocNo'}' : (e ? 'Journal preview' : 'ตัวอย่างรายการบัญชี'),
              style: const TextStyle(fontWeight: FontWeight.bold)),
          const Spacer(),
          if (!_posted) TextButton.icon(onPressed: _loadJournal, icon: const Icon(Icons.receipt_long_outlined, size: 16), label: Text(e ? 'Show' : 'แสดง')),
        ]),
        if (_journalErr != null) Text(_journalErr!, style: const TextStyle(color: _errRed, fontSize: 12.5)),
        if (_journal != null) GlJournalPreview(lines: _journal!, isEnglish: e),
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
                          Text(e ? 'No document type with system type 76 is assigned to you — set it up at Document Types and user rights' : 'ยังไม่มีประเภทเอกสารระบบ 76 ที่ผู้ใช้มีสิทธิ์ — ตั้งที่หน้าประเภทเอกสารและสิทธิ์ผู้ใช้',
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
                        _buildChargesSection(),
                        const SizedBox(height: 16),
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
        child: SingleChildScrollView(controller: _ctrl, scrollDirection: Axis.horizontal, padding: const EdgeInsets.only(bottom: 12), child: SizedBox(width: widget.width, child: widget.child)),
      );
}
