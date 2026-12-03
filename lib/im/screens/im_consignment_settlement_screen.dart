// ตั้งหนี้สินค้าฝากขาย — แบบ B (IM ส่วน 4, user-approved 2026-12-03)
//   ซ้าย: ผู้ฝากขายพร้อมยอดรอตั้งหนี้ (แยกสกุลเงิน) และวันที่ขายเก่าสุด
//   ขวา: ตัวเลขสรุป, ใบตั้งหนี้ (ประเภท AP, วันที่, เลขที่/วันที่ใบกำกับของผู้ฝากขาย, VAT) + ตัวอย่างรายการบัญชี,
//        รายการรอตั้งหนี้จัดกลุ่มตามใบรับฝากขาย (ขายแล้วติ๊กให้, ตัดสต็อกแบบอื่นไม่ติ๊ก, ป้าย "โอนมา"),
//        ประวัติการตั้งหนี้ (ถอย/โพสต์ใหม่/ลบ/ยกเลิก ต้องมีเหตุผล), คืนสินค้าให้ผู้ฝากขาย (เอกสาร IM '16')
//   backend: imConsignmentSettlementController.js — Dr เจ้าหนี้ฝากขาย + Dr ภาษีซื้อ / Cr เจ้าหนี้การค้า
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../cd/models/cd_vat_rate.dart';
import '../../cd/services/cd_vat_rate_service.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_stock_count_kit.dart';

class ImConsignmentSettlementScreen extends StatefulWidget {
  const ImConsignmentSettlementScreen({super.key});

  @override
  State<ImConsignmentSettlementScreen> createState() => _ImConsignmentSettlementScreenState();
}

class _ImConsignmentSettlementScreenState extends State<ImConsignmentSettlementScreen> with ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  final _searchCtrl = TextEditingController();
  final _invNoCtrl = TextEditingController();
  bool _loadingList = true;
  bool _loadingDetail = false;
  bool _busy = false;
  String _filter = 'PENDING';
  List<Map<String, dynamic>> _vendors = [];
  int? _vendorId;
  int _seq = 0;

  List<Map<String, dynamic>> _pending = [];
  List<Map<String, dynamic>> _settled = [];
  List<Map<String, dynamic>> _stock = [];
  List<Map<String, dynamic>> _returns = [];
  final Set<int> _selected = {};
  final Set<String> _collapsed = {};
  String? _currency;

  List<Map<String, dynamic>> _apDocTypes = [];
  List<Map<String, dynamic>> _returnDocTypes = [];
  List<VatRate> _vatRates = [];
  int? _apDocId;
  DateTime _docDate = DateTime.now();
  DateTime? _invDate;
  String _vatCode = 'NOVAT';
  Map<String, dynamic>? _preview;
  String? _previewError;
  Timer? _previewTimer;
  int _previewSeq = 0;
  int? _expandedHistory;

  @override
  void initState() {
    super.initState();
    _loadSetup();
    _loadVendors();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _invNoCtrl.dispose();
    _previewTimer?.cancel();
    super.dispose();
  }

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? ImKit.red : null));
  }

  Future<void> _loadSetup() async {
    try {
      final r = await Future.wait([
        scApi('GET', 'im_consignment_settlement/ap_doc_types'),
        scApi('GET', 'im_consignment_settlement/return_doc_types'),
        VatRateService().fetchRows(),
      ]);
      final today = DateTime.now();
      setState(() {
        _apDocTypes = scList(r[0]);
        _returnDocTypes = scList(r[1]);
        _vatRates = (r[2] as List<VatRate>).where((v) => v.isActive && (v.endDate == null || !v.endDate!.isBefore(today))).toList();
      });
    } catch (e) {
      _snack('$e', error: true);
    }
  }

  Future<void> _loadVendors() async {
    setState(() => _loadingList = true);
    try {
      _vendors = scList(await scApi('GET', 'im_consignment_settlement/vendors'));
      if (_vendorId == null || !_vendors.any((v) => v['vendor_id'] == _vendorId)) {
        final first = _vendors.where((v) => (v['pending_count'] ?? 0) > 0).firstOrNull ?? _vendors.firstOrNull;
        _vendorId = first?['vendor_id'] as int?;
      }
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _loadingList = false);
    }
    if (_vendorId != null) await _loadVendor();
  }

  Future<void> _loadVendor({bool keepSelection = false}) async {
    final id = _vendorId;
    if (id == null) return;
    final seq = ++_seq;
    setState(() => _loadingDetail = true);
    try {
      final q = {'vendor_id': '$id'};
      final r = await Future.wait([
        scApi('GET', 'im_consignment_settlement/pending', query: q),
        scApi('GET', 'im_consignment_settlement', query: q),
        scApi('GET', 'im_consignment_settlement/stock', query: q),
        scApi('GET', 'im_consignment_settlement/returns', query: q),
      ]);
      if (seq != _seq || !mounted) return;
      _pending = scList(r[0]);
      _settled = scList(r[1]);
      _stock = scList(r[2]);
      _returns = scList(r[3]);
      final currencies = _pending.map((p) => '${p['receipt_currency_code'] ?? ''}').toSet();
      if (_currency == null || !currencies.contains(_currency)) _currency = currencies.isEmpty ? null : currencies.first;
      if (!keepSelection) {
        _selected
          ..clear()
          ..addAll(_pending.where((p) => p['kind'] == 'SALE' && _curOf(p) == _currency).map((p) => p['consumption_id'] as int));
        _invNoCtrl.clear();
        _invDate = null;
        _vatCode = 'NOVAT';
        _apDocId = null; // เลือกประเภทเอกสาร AP ทุกครั้งเพื่อยืนยัน (user-mandated 2026-10-30)
        _docDate = DateTime.now();
        kScrollTop();
      } else {
        _selected.retainAll(_pending.map((p) => p['consumption_id'] as int));
      }
      _schedulePreview();
    } catch (e) {
      if (seq == _seq) _snack('$e', error: true);
    } finally {
      if (seq == _seq && mounted) setState(() => _loadingDetail = false);
    }
  }

  String _curOf(Map<String, dynamic> p) => '${p['receipt_currency_code'] ?? ''}';
  Map<String, dynamic>? get _vendor => _vendors.where((v) => v['vendor_id'] == _vendorId).firstOrNull;
  String _vName(Map<String, dynamic> v) =>
      _isEnglish && '${v['vendor_name_en'] ?? ''}'.isNotEmpty ? '${v['vendor_name_en']}' : '${v['vendor_name_th'] ?? ''}';
  String _iName(Map<String, dynamic> r) =>
      _isEnglish && '${r['item_name_en'] ?? ''}'.isNotEmpty ? '${r['item_name_en']}' : '${r['item_name_th'] ?? ''}';
  double _amt(Map<String, dynamic> p) => scNum(p['qty']) * scNum(p['unit_cost']);
  List<Map<String, dynamic>> get _selRows => _pending.where((p) => _selected.contains(p['consumption_id'])).toList();

  void _schedulePreview() {
    _previewTimer?.cancel();
    if (_apDocId == null || _selected.isEmpty) {
      setState(() {
        _preview = null;
        _previewError = null;
      });
      return;
    }
    _previewTimer = Timer(const Duration(milliseconds: 300), _runPreview);
  }

  Future<void> _runPreview() async {
    final seq = ++_previewSeq;
    try {
      final r = scMap(await scApi('POST', 'im_consignment_settlement/preview', body: _settleBody()));
      if (seq != _previewSeq || !mounted) return;
      setState(() {
        _preview = r;
        _previewError = null;
      });
    } catch (e) {
      if (seq != _previewSeq || !mounted) return;
      setState(() {
        _preview = null;
        _previewError = '$e';
      });
    }
  }

  Map<String, dynamic> _settleBody() => {
        'vendor_id': _vendorId,
        'consumption_ids': _selected.toList(),
        'ap_doc_id': _apDocId,
        'doc_date': scYmd(_docDate),
        'vat_type': _vatCode,
        'ref_no': _invNoCtrl.text.trim(),
        'vendor_invoice_date': _invDate == null ? null : scYmd(_invDate!),
      };

  void _toggle(Map<String, dynamic> p, bool on) {
    setState(() {
      final id = p['consumption_id'] as int;
      on ? _selected.add(id) : _selected.remove(id);
    });
    _schedulePreview();
  }

  Future<void> _settle() async {
    final e = _isEnglish;
    if (_apDocId == null) return _snack(e ? 'Select the AP document type' : 'กรุณาเลือกประเภทเอกสาร AP', error: true);
    if (_selected.isEmpty) return _snack(e ? 'Select at least one line' : 'กรุณาเลือกรายการ', error: true);
    if (_vatCode != 'NOVAT' && _invNoCtrl.text.trim().isEmpty) {
      return _snack(e ? 'Enter the consignor tax invoice number' : 'กรุณาระบุเลขที่ใบกำกับภาษีของผู้ฝากขาย', error: true);
    }
    final total = _preview?['total_fc'] ?? _selRows.fold<double>(0, (s, p) => s + _amt(p));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Create AP bill' : 'สร้างใบตั้งหนี้'),
        content: Text(e
            ? 'Bill ${_selected.length} line(s), total ${scMoney(total)} ${_currency ?? ''}, to ${_vendor?['vendor_code'] ?? ''}?'
            : 'ตั้งหนี้ ${_selected.length} รายการ ยอดรวม ${scMoney(total)} ${_currency ?? ''} ให้ ${_vendor?['vendor_code'] ?? ''}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Create' : 'ตั้งหนี้')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = scMap(await scApi('POST', 'im_consignment_settlement', body: _settleBody()));
      _snack(e ? 'Created ${r['ap_doc_no']}' : 'สร้างใบตั้งหนี้ ${r['ap_doc_no']} แล้ว');
      await _loadVendors();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── ประวัติ: ถอย / โพสต์ใหม่ / ลบ / ยกเลิก ──
  Future<void> _historyAction(Map<String, dynamic> row, String act) async {
    final e = _isEnglish;
    final docNo = '${row['doc_no'] ?? ''}';
    final id = row['id'] as int;
    Map<String, dynamic>? body;
    String method = 'PUT', path = 'im_consignment_settlement/$id/$act';
    if (act == 'post') {
      body = await _repostDialog(row);
      if (body == null) return;
    } else {
      final reason = await showDocReasonDialog(
        context,
        isEnglish: e,
        title: switch (act) {
          'reverse' => e ? 'Reverse $docNo to draft' : 'ถอย $docNo เป็นร่าง',
          'void' => e ? 'Void $docNo' : 'ยกเลิก $docNo',
          _ => e ? 'Delete $docNo' : 'ลบ $docNo',
        },
        message: switch (act) {
          'reverse' => e
              ? 'The journal and input VAT are removed (the number is kept). The lines stay with this draft.'
              : 'ลบรายการบัญชีและภาษีซื้อ (เก็บเลขที่ไว้) รายการขายยังผูกกับร่างนี้',
          'void' => e
              ? 'A reversing entry is posted today and the lines return to pending.'
              : 'ลงรายการกลับวันนี้ และคืนรายการกลับไปรอตั้งหนี้',
          _ => e ? 'The draft is kept as Deleted and the lines return to pending.' : 'เก็บร่างไว้เป็นสถานะลบ และคืนรายการกลับไปรอตั้งหนี้',
        },
        confirmLabel: switch (act) {
          'reverse' => e ? 'Reverse' : 'ถอยเป็นร่าง',
          'void' => e ? 'Void' : 'ยกเลิก',
          _ => e ? 'Delete' : 'ลบ',
        },
      );
      if (reason == null) return;
      body = {'reason': reason};
      if (act == 'delete') {
        method = 'DELETE';
        path = 'im_consignment_settlement/$id';
      }
    }
    setState(() => _busy = true);
    try {
      await scApi(method, path, body: body);
      _snack(e ? 'Done' : 'สำเร็จ');
      await _loadVendors();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Map<String, dynamic>?> _repostDialog(Map<String, dynamic> row) async {
    final e = _isEnglish;
    var date = scDate(row['doc_date']) ?? DateTime.now();
    var invDate = scDate(row['tax_invoice_date']);
    final refCtrl = TextEditingController(text: '${row['ref_no'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(e ? 'Post ${row['doc_no']}' : 'โพสต์ ${row['doc_no']}'),
          content: SizedBox(
            width: 400,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _dateBox(ctx, e ? 'AP bill date' : 'วันที่ใบตั้งหนี้', date, (d) => setD(() => date = d)),
              const SizedBox(height: 12),
              TextField(
                controller: refCtrl,
                decoration: InputDecoration(
                    labelText: e ? 'Consignor invoice no.' : 'เลขที่ใบกำกับผู้ฝากขาย', border: const OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 12),
              _dateBox(ctx, e ? 'Invoice date' : 'วันที่ใบกำกับ', invDate ?? date, (d) => setD(() => invDate = d)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Post' : 'โพสต์')),
          ],
        ),
      ),
    );
    final ref = refCtrl.text.trim();
    refCtrl.dispose();
    if (ok != true) return null;
    return {'doc_date': scYmd(date), 'ref_no': ref.isEmpty ? null : ref, if (invDate != null) 'vendor_invoice_date': scYmd(invDate!)};
  }

  Widget _dateBox(BuildContext ctx, String label, DateTime value, ValueChanged<DateTime> onPick) => InkWell(
        onTap: () async {
          final p = await showDatePicker(context: ctx, initialDate: value, firstDate: DateTime(2000), lastDate: DateTime(2100));
          if (p != null) onPick(p);
        },
        child: InputDecorator(
          decoration: InputDecoration(
              labelText: label, border: const OutlineInputBorder(), isDense: true, suffixIcon: const Icon(Icons.calendar_today, size: 16)),
          child: Text(scDmy(scYmd(value))),
        ),
      );

  // ── คืนสินค้าให้ผู้ฝากขาย ──
  Future<void> _returnGroup(List<Map<String, dynamic>> layers) async {
    final e = _isEnglish;
    if (_returnDocTypes.isEmpty) {
      return _snack(
          e
              ? 'No consignment return document type (IM 16) — create one on the document type screen and set its GL accounts first'
              : 'ยังไม่มีประเภทเอกสารคืนสินค้าฝากขาย (IM 16) — สร้างที่หน้าประเภทเอกสารและตั้งค่าบัญชีก่อน',
          error: true);
    }
    final first = layers.first;
    final ctrls = {for (final l in layers) l['layer_id'] as int: TextEditingController()};
    final descCtrl = TextEditingController();
    int? docId = _returnDocTypes.length == 1 ? _returnDocTypes.first['id'] as int : null;
    var date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(e
              ? 'Return to consignor · ${first['receipt_doc_no']} · ${first['warehouse_code']}'
              : 'คืนผู้ฝากขาย · ${first['receipt_doc_no']} · คลัง ${first['warehouse_code']}'),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: docId,
                      isExpanded: true,
                      decoration: InputDecoration(
                          labelText: e ? 'Document type *' : 'ประเภทเอกสาร *', border: const OutlineInputBorder(), isDense: true),
                      items: [
                        for (final d in _returnDocTypes)
                          DropdownMenuItem(
                              value: d['id'] as int,
                              child: Text('${d['doc_code']} ${e && '${d['doc_name_eng'] ?? ''}'.isNotEmpty ? d['doc_name_eng'] : d['doc_name_thai']}',
                                  overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setD(() => docId = v),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(width: 170, child: _dateBox(ctx, e ? 'Date' : 'วันที่', date, (d) => setD(() => date = d))),
                ]),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  decoration: InputDecoration(labelText: e ? 'Description' : 'คำอธิบาย', border: const OutlineInputBorder(), isDense: true),
                ),
                const SizedBox(height: 10),
                for (final l in layers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                      Expanded(
                        child: Text(
                          '${l['item_code']} ${_iName(l)}${scLotSerial(l).isEmpty ? '' : ' · ${scLotSerial(l)}'}'
                          '${l['location_code'] == null ? '' : ' · ${l['location_code']}'}',
                          style: const TextStyle(fontSize: 12.5),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text('${e ? 'Left' : 'เหลือ'} ${scQty(l['remaining_qty'])}', style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 100,
                        child: TextField(
                          controller: ctrls[l['layer_id']],
                          textAlign: TextAlign.right,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                          decoration: InputDecoration(
                            isDense: true,
                            border: const OutlineInputBorder(),
                            hintText: '0',
                            suffixIcon: IconButton(
                              icon: const Icon(Icons.keyboard_double_arrow_left, size: 14),
                              tooltip: e ? 'All' : 'ทั้งหมด',
                              onPressed: () => ctrls[l['layer_id']]!.text = scQty(l['remaining_qty']).replaceAll(',', ''),
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Post return' : 'โพสต์ใบคืน')),
          ],
        ),
      ),
    );
    final lines = [
      for (final l in layers)
        if ((double.tryParse(ctrls[l['layer_id']]!.text) ?? 0) > 0) {'layer_id': l['layer_id'], 'qty': double.parse(ctrls[l['layer_id']]!.text)},
    ];
    final desc = descCtrl.text.trim();
    for (final c in ctrls.values) {
      c.dispose();
    }
    descCtrl.dispose();
    if (ok != true) return;
    if (docId == null) return _snack(e ? 'Select the document type' : 'กรุณาเลือกประเภทเอกสาร', error: true);
    if (lines.isEmpty) return _snack(e ? 'Enter a quantity to return' : 'กรุณาระบุจำนวนที่จะคืน', error: true);
    setState(() => _busy = true);
    try {
      final r = scMap(await scApi('POST', 'im_consignment_settlement/return', body: {
        'vendor_id': _vendorId,
        'receipt_id': first['receipt_id'],
        'warehouse_id': first['warehouse_id'],
        'doc_id': docId,
        'doc_date': scYmd(date),
        'description': desc.isEmpty ? null : desc,
        'lines': lines,
      }));
      _snack(e ? 'Posted ${r['doc_no']}' : 'โพสต์ใบคืน ${r['doc_no']} แล้ว');
      await _loadVendors();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── แผงซ้าย ──
  Widget _list() {
    final e = _isEnglish;
    final q = _searchCtrl.text.trim().toLowerCase();
    final withPending = _vendors.where((v) => (v['pending_count'] ?? 0) > 0).length;
    final shown = _vendors.where((v) {
      if (_filter == 'PENDING' && (v['pending_count'] ?? 0) == 0) return false;
      if (q.isEmpty) return true;
      return '${v['vendor_code']} ${v['vendor_name_th']} ${v['vendor_name_en'] ?? ''}'.toLowerCase().contains(q);
    }).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _searchCtrl,
        hint: e ? 'Search consignor' : 'ค้นหาผู้ฝากขาย',
        onSearch: (_) => setState(() {}),
        filters: [
          ImMasterFilterChip(
              label: e ? 'To bill $withPending' : 'มีรอตั้งหนี้ $withPending', on: _filter == 'PENDING', onTap: () => setState(() => _filter = 'PENDING')),
          ImMasterFilterChip(label: e ? 'All ${_vendors.length}' : 'ทั้งหมด ${_vendors.length}', on: _filter == 'ALL', onTap: () => setState(() => _filter = 'ALL')),
        ],
        countText: e ? '${shown.length} consignor(s)' : '${shown.length} ผู้ฝากขาย',
      ),
      Expanded(
        child: _loadingList && _vendors.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                for (final v in shown)
                  ImMasterListCard(
                    code: '${v['vendor_code']}',
                    chips: [
                      if ((v['pending_count'] ?? 0) > 0)
                        ImKit.chip('${e ? 'To bill' : 'รอ'} ${v['pending_count']}', ImKit.goldSoft, ImKit.amber),
                    ],
                    name: _vName(v),
                    meta: TextSpan(text: [
                      for (final p in scList(v['pending'])) '${scMoney(p['amount_fc'])} ${p['currency_code']}',
                      if (v['oldest_date'] != null) '${e ? 'oldest' : 'ขายเก่าสุด'} ${scDmy(v['oldest_date'])}',
                      if (scList(v['pending']).isEmpty) '${e ? 'Stock' : 'คงเหลือ'} ${scMoney(v['stock_lc'])}',
                    ].join(' · ')),
                    selected: v['vendor_id'] == _vendorId,
                    onTap: () {
                      setState(() => _vendorId = v['vendor_id'] as int);
                      _loadVendor();
                    },
                  ),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(e ? 'No consignors' : 'ไม่มีผู้ฝากขาย', style: const TextStyle(color: ImKit.ink3)),
                  ),
              ]),
      ),
    ]);
  }

  // ── แผงขวา ──
  Widget _detail(bool canApprove) {
    final e = _isEnglish;
    final v = _vendor;
    if (v == null) return kPlaceholder(Icons.storefront_outlined, e ? 'Select a consignor' : 'เลือกผู้ฝากขาย');
    final shownPending = _pending.where((p) => _curOf(p) == _currency).toList();
    final selRows = _selRows;
    final selAmt = selRows.fold<double>(0, (s, p) => s + _amt(p));
    final total = _preview != null ? scNum(_preview!['total_fc']) : selAmt;
    final header = kHeaderBar(
      code: '${v['vendor_code']}',
      title: _vName(v),
      badges: [
        if (_pending.isNotEmpty)
          ImKit.chip(
              e ? '${selRows.length} of ${shownPending.length} selected · ${scMoney(selAmt)}' : 'เลือก ${selRows.length} จาก ${shownPending.length} · ${scMoney(selAmt)}',
              Colors.white,
              kInk),
      ],
      acts: [
        DocBarAction.primary(
          e ? 'Create bill ${scMoney(total)}' : 'ตั้งหนี้ ${scMoney(total)}',
          _busy || selRows.isEmpty || _apDocId == null || _previewError != null ? null : _settle,
          ImKit.ok,
          tooltip: _apDocId == null ? (e ? 'Select the AP document type' : 'เลือกประเภทเอกสาร AP ก่อน') : _previewError,
        ),
      ],
      busy: _busy,
    );
    if (_loadingDetail && _pending.isEmpty && _settled.isEmpty && _stock.isEmpty) {
      return Column(children: [header, const Expanded(child: Center(child: CircularProgressIndicator()))]);
    }
    final sale = _pending.where((p) => p['kind'] == 'SALE');
    final other = _pending.where((p) => p['kind'] != 'SALE');
    final receipts = _pending.map((p) => p['receipt_txn_id']).toSet().length;
    final stockVal = _stock.fold<double>(0, (s, l) => s + scNum(l['remaining_qty']) * scNum(l['unit_cost']));
    final top = Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: kKpis([
        ImKpi(e ? 'Pending' : 'รอตั้งหนี้', scMoney(_pending.fold<double>(0, (s, p) => s + _amt(p))),
            e ? '${_pending.length} line(s) · $receipts receipt(s)' : '${_pending.length} รายการ · $receipts ใบรับ'),
        ImKpi(e ? 'Sold' : 'ขายแล้ว', scMoney(sale.fold<double>(0, (s, p) => s + _amt(p))), e ? '${sale.length} line(s)' : '${sale.length} รายการ'),
        ImKpi(e ? 'Other stock-outs' : 'ตัดสต็อกแบบอื่น', scMoney(other.fold<double>(0, (s, p) => s + _amt(p))),
            e ? '${other.length} line(s) · not ticked' : '${other.length} รายการ · ไม่ติ๊กให้', warn: other.isNotEmpty),
        ImKpi(e ? 'Consigned stock left' : 'สินค้าฝากขายคงเหลือ', scMoney(stockVal),
            e ? 'Unsold · ${_stock.map((s) => s['warehouse_id']).toSet().length} warehouse(s)' : 'ยังไม่ขาย ${_stock.map((s) => s['warehouse_id']).toSet().length} คลัง'),
      ]),
    );
    return kPage(header: header, top: top, sections: [
      (0, e ? 'Bill' : 'ใบตั้งหนี้', Padding(padding: const EdgeInsets.only(bottom: 12), child: _billCard())),
      (1, e ? 'Pending ${_pending.length}' : 'รอตั้งหนี้ ${_pending.length}', Padding(padding: const EdgeInsets.only(bottom: 12), child: _pendingCard())),
      (2, e ? 'History ${_settled.length}' : 'ประวัติ ${_settled.length}', Padding(padding: const EdgeInsets.only(bottom: 12), child: _historyCard(canApprove))),
      (3, e ? 'Returns ${_returns.length}' : 'คืนผู้ฝากขาย ${_returns.length}', Padding(padding: const EdgeInsets.only(bottom: 12), child: _returnCard())),
    ]);
  }

  Widget _billCard() {
    final e = _isEnglish;
    final p = _preview;
    VoidCallback dd(DateTime? v, ValueChanged<DateTime> f) => () async {
          final x = await showDatePicker(context: context, initialDate: v ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
          if (x != null) f(x);
        };
    return kCard(
      title: e ? 'AP bill' : 'ใบตั้งหนี้',
      count: e ? 'Dr consignment payable + input VAT / Cr trade payable' : 'Dr เจ้าหนี้ฝากขาย + ภาษีซื้อ / Cr เจ้าหนี้การค้า',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kRow([
          kDd<int>(
            e ? 'AP document type *' : 'ประเภทเอกสาร AP *',
            _apDocId,
            [
              for (final d in _apDocTypes)
                DropdownMenuItem(
                    value: d['id'] as int,
                    child: Text('${d['doc_code']} ${e && '${d['doc_name_eng'] ?? ''}'.isNotEmpty ? d['doc_name_eng'] : d['doc_name_thai']}',
                        overflow: TextOverflow.ellipsis)),
            ],
            (v) {
              setState(() => _apDocId = v);
              _schedulePreview();
            },
            auto: false,
          ),
          InkWell(
            onTap: dd(_docDate, (x) => setState(() => _docDate = x)),
            child: InputDecorator(decoration: kDec(e ? 'Bill date *' : 'วันที่ใบตั้งหนี้ *'), child: Text(scDmy(scYmd(_docDate)))),
          ),
          InputDecorator(
            decoration: kDec(e ? 'Currency' : 'สกุลเงิน', editable: false),
            child: Text(e ? '${_currency ?? '-'} (from receipts)' : '${_currency ?? '-'} (ตามใบรับฝากขาย)'),
          ),
        ]),
        const SizedBox(height: 12),
        kRow([
          kTxt(e ? 'Consignor invoice no.' : 'เลขที่ใบกำกับผู้ฝากขาย', _invNoCtrl),
          InkWell(
            onTap: dd(_invDate ?? _docDate, (x) => setState(() => _invDate = x)),
            child: InputDecorator(
                decoration: kDec(e ? 'Invoice date' : 'วันที่ใบกำกับ'), child: Text(_invDate == null ? '' : scDmy(scYmd(_invDate!)))),
          ),
          kDd<String>(
            'VAT',
            _vatCode,
            [
              DropdownMenuItem(value: 'NOVAT', child: Text(e ? 'No VAT' : 'ไม่มี VAT')),
              for (final v in _vatRates)
                DropdownMenuItem(
                    value: v.vatCode,
                    child: Text('${v.vatCode} ${e && (v.vatNameEn ?? '').isNotEmpty ? v.vatNameEn : v.vatNameTh}', overflow: TextOverflow.ellipsis)),
            ],
            (v) {
              setState(() => _vatCode = v ?? 'NOVAT');
              _schedulePreview();
            },
            auto: false,
          ),
        ]),
        const SizedBox(height: 12),
        if (_previewError != null)
          kNote(_previewError!, color: ImKit.red)
        else if (p == null)
          kNote(e ? 'Select the AP document type and lines to see the journal' : 'เลือกประเภทเอกสาร AP และรายการเพื่อดูรายการบัญชี')
        else ...[
          kNote(
              e
                  ? 'Before VAT ${scMoney(p['subtotal_fc'])} · VAT ${scMoney(p['vat_fc'])} · total ${scMoney(p['total_fc'])} ${p['currency_code']}'
                  : 'ก่อน VAT ${scMoney(p['subtotal_fc'])} · VAT ${scMoney(p['vat_fc'])} · รวม ${scMoney(p['total_fc'])} ${p['currency_code']}',
              color: ImKit.ink2),
          const SizedBox(height: 6),
          kTable(
            [
              KCol(e ? 'Account' : 'บัญชี', 5),
              KCol(e ? 'Branch' : 'สาขา', 1),
              KCol(e ? 'Debit' : 'เดบิต', 2, num: true),
              KCol(e ? 'Credit' : 'เครดิต', 2, num: true),
            ],
            [
              for (final j in scList(p['journal']))
                [
                  kCell('${j['account_code']} ${e && '${j['account_name_en'] ?? ''}'.isNotEmpty ? j['account_name_en'] : j['account_name_th']}'),
                  kCell('${j['branch_code'] ?? ''}'),
                  kCell(scNum(j['debit']) == 0 ? '' : scMoney(j['debit']), mono: true),
                  kCell(scNum(j['credit']) == 0 ? '' : scMoney(j['credit']), mono: true),
                ],
            ],
            minWidth: 560,
          ),
          if ((p['currency_code'] ?? '') != '' && scNum(p['exchange_rate']) != 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: kNote(e ? 'Journal in base currency (rate ${p['exchange_rate']})' : 'รายการบัญชีเป็นสกุลเงินหลัก (อัตรา ${p['exchange_rate']})'),
            ),
        ],
      ]),
    );
  }

  String _kindName(Map<String, dynamic> p) {
    final e = _isEnglish;
    if (p['kind'] == 'SALE') return '${p[e ? 'sale_doc_name_en' : 'sale_doc_name_th'] ?? (e ? 'Sale' : 'ขาย')}';
    return '${p[e ? 'sale_doc_name_en' : 'sale_doc_name_th'] ?? (e ? 'Other' : 'อื่น ๆ')}';
  }

  Widget _pendingCard() {
    final e = _isEnglish;
    final currencies = _pending.map(_curOf).toSet().toList()..sort();
    final rows = _pending.where((p) => _curOf(p) == _currency).toList();
    final groups = <int, List<Map<String, dynamic>>>{};
    for (final p in rows) {
      (groups[p['receipt_txn_id'] as int] ??= []).add(p);
    }
    final allOn = rows.isNotEmpty && rows.every((p) => _selected.contains(p['consumption_id']));
    return kCard(
      title: e ? 'Pending lines' : 'รายการรอตั้งหนี้',
      count: e
          ? 'Grouped by consignment receipt · transfers between warehouses are not billable'
          : 'จัดกลุ่มตามใบรับฝากขาย · การโอนข้ามคลังไม่ขึ้นให้ตั้งหนี้ ของที่โอนไปจะขึ้นเมื่อขายจริง (ป้าย "โอนมา")',
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (currencies.length > 1)
          for (final c in currencies)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: ImMasterFilterChip(
                label: c,
                on: c == _currency,
                onTap: () {
                  setState(() {
                    _currency = c;
                    _selected
                      ..clear()
                      ..addAll(_pending.where((p) => p['kind'] == 'SALE' && _curOf(p) == c).map((p) => p['consumption_id'] as int));
                  });
                  _schedulePreview();
                },
              ),
            ),
        const SizedBox(width: 6),
        kGhost(allOn ? (e ? 'Clear all' : 'ไม่เลือกทั้งหมด') : (e ? 'Select all' : 'เลือกทั้งหมด'), allOn ? Icons.check_box_outline_blank : Icons.select_all,
            rows.isEmpty
                ? null
                : () {
                    setState(() {
                      if (allOn) {
                        _selected.removeAll(rows.map((p) => p['consumption_id']));
                      } else {
                        _selected.addAll(rows.map((p) => p['consumption_id'] as int));
                      }
                    });
                    _schedulePreview();
                  }),
      ]),
      padding: EdgeInsets.zero,
      child: rows.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(14),
              child: kNote(e ? 'Nothing to bill' : 'ไม่มีรายการรอตั้งหนี้'),
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final g in groups.values) ..._pendingGroup(g),
            ]),
    );
  }

  List<Widget> _pendingGroup(List<Map<String, dynamic>> g) {
    final e = _isEnglish;
    final f = g.first;
    final key = '${f['receipt_txn_id']}';
    final collapsed = _collapsed.contains(key);
    final on = g.where((p) => _selected.contains(p['consumption_id'])).length;
    return [
      InkWell(
        onTap: () => setState(() => collapsed ? _collapsed.remove(key) : _collapsed.add(key)),
        child: Container(
          color: const Color(0xFFF6F8FA),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(children: [
            Icon(collapsed ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink3),
            Checkbox(
              value: on == 0 ? false : (on == g.length ? true : null),
              tristate: true,
              visualDensity: VisualDensity.compact,
              onChanged: (_) {
                setState(() {
                  if (on == g.length) {
                    _selected.removeAll(g.map((p) => p['consumption_id']));
                  } else {
                    _selected.addAll(g.map((p) => p['consumption_id'] as int));
                  }
                });
                _schedulePreview();
              },
            ),
            Expanded(
              child: Text(
                '${f['receipt_doc_no']} · ${scDmy(f['receipt_doc_date'])} · ${e ? 'WH' : 'คลัง'} ${f['receipt_warehouse_code'] ?? ''}',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
            Text(e ? '${g.length} line(s) · ${scMoney(g.fold<double>(0, (s, p) => s + _amt(p)))}' : '${g.length} รายการ · ${scMoney(g.fold<double>(0, (s, p) => s + _amt(p)))}',
                style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
          ]),
        ),
      ),
      if (!collapsed)
        kTable(
          [
            const KCol('', 1),
            KCol(e ? 'Stock-out document' : 'เอกสารที่ตัดสต็อก', 4),
            KCol(e ? 'Type' : 'ประเภท', 3),
            KCol(e ? 'Item' : 'สินค้า', 5),
            KCol(e ? 'Lot / serial' : 'ล็อต / Serial', 2),
            KCol(e ? 'Qty' : 'จำนวน', 2, num: true),
            KCol(e ? 'Cost' : 'ต้นทุน', 2, num: true),
            KCol(e ? 'Amount' : 'จำนวนเงิน', 2, num: true),
          ],
          [
            for (final p in g)
              [
                SizedBox(
                  height: 24,
                  child: Checkbox(
                    value: _selected.contains(p['consumption_id']),
                    visualDensity: VisualDensity.compact,
                    onChanged: (v) => _toggle(p, v == true),
                  ),
                ),
                Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('${p['sale_doc_no']}', style: const TextStyle(fontSize: 12.5)),
                  Text(scDmy(p['sale_doc_date']), style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
                ]),
                Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  ImKit.chip(_kindName(p), p['kind'] == 'SALE' ? ImKit.okSoft : ImKit.goldSoft, p['kind'] == 'SALE' ? ImKit.ok : ImKit.amber),
                  if (p['transferred'] == true)
                    ImKit.chip('${e ? 'Transferred' : 'โอนมา'} ${p['sale_warehouse_code'] ?? ''}', ImKit.blueSoft, ImKit.blue),
                ]),
                kCell('${p['item_code']} ${_iName(p)}'),
                kCell(scLotSerial(p)),
                kCell(scQty(p['qty']), mono: true),
                kCell(scMoney(p['unit_cost']), mono: true),
                kCell(scMoney(_amt(p)), mono: true, bold: true),
              ],
          ],
          minWidth: 900,
          rowMinHeight: 40,
          rowColors: [for (final p in g) p['kind'] == 'SALE' ? null : const Color(0xFFFFFBF2)],
        ),
    ];
  }

  Widget _historyCard(bool canApprove) {
    final e = _isEnglish;
    String stName(String s) => switch (s) {
          'Posted' => e ? 'Posted' : 'โพสต์แล้ว',
          'Draft' => e ? 'Draft' : 'ร่าง',
          'Void' => e ? 'Void' : 'ยกเลิก',
          'Deleted' => e ? 'Deleted' : 'ลบแล้ว',
          _ => s,
        };
    Widget act(Map<String, dynamic> r, String key, String label, String action, Color color) {
      final b = r[key] is Map ? scMap(r[key]) : null;
      if (b != null && (b['code'] == 'NOT_DRAFT' || b['code'] == 'NOT_POSTED' || b['code'] == 'NOT_REVERSIBLE' || b['code'] == 'VOIDED')) {
        return const SizedBox.shrink();
      }
      final enabled = canApprove && b == null && !_busy;
      return Tooltip(
        message: b != null ? '${b['message'] ?? ''}' : (!canApprove ? (e ? 'No approve permission' : 'ไม่มีสิทธิ์อนุมัติ') : ''),
        child: TextButton(
          onPressed: enabled ? () => _historyAction(r, action) : null,
          style: TextButton.styleFrom(foregroundColor: color, visualDensity: VisualDensity.compact),
          child: Text(label, style: const TextStyle(fontSize: 12)),
        ),
      );
    }

    return kCard(
      title: e ? 'Settlement history' : 'ประวัติการตั้งหนี้',
      count: e ? 'Reverse needs an open period and an unpaid bill · every action needs a reason' : 'ถอยได้เมื่องวดเปิดและยังไม่จ่าย · ทุกการกระทำต้องมีเหตุผล',
      padding: EdgeInsets.zero,
      child: _settled.isEmpty
          ? Padding(padding: const EdgeInsets.all(14), child: kNote(e ? 'No settlements yet' : 'ยังไม่มีการตั้งหนี้'))
          : Column(children: [
              for (final r in _settled) ...[
                InkWell(
                  onTap: () => setState(() => _expandedHistory = _expandedHistory == r['id'] ? null : r['id'] as int),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                    child: Row(children: [
                      SizedBox(width: 130, child: Text('${r['doc_no']}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                      SizedBox(width: 90, child: Text(scDmy(r['doc_date']), style: const TextStyle(fontSize: 12.5))),
                      ImKit.chip(stName('${r['status']}'),
                          r['status'] == 'Posted' ? ImKit.okSoft : (r['status'] == 'Draft' ? ImKit.goldSoft : ImKit.ro),
                          r['status'] == 'Posted' ? ImKit.ok : (r['status'] == 'Draft' ? ImKit.amber : ImKit.ink2)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          [
                            e ? '${r['line_count']} line(s)' : '${r['line_count']} รายการ',
                            if ('${r['ref_no'] ?? ''}'.isNotEmpty) '${e ? 'Inv.' : 'ใบกำกับ'} ${r['ref_no']}',
                            if ((r['vat_type'] ?? 'NOVAT') != 'NOVAT') '${r['vat_type']} ${scMoney(r['vat_amount_fc'])}',
                          ].join(' · '),
                          style: const TextStyle(fontSize: 12, color: ImKit.ink2),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text('${scMoney(r['total_amount_fc'])} ${r['currency_code'] ?? ''}',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
                      const SizedBox(width: 6),
                      act(r, 'reverse_block', e ? 'Reverse' : 'ถอย', 'reverse', kInk),
                      act(r, 'post_block', e ? 'Post' : 'โพสต์', 'post', ImKit.ok),
                      act(r, 'delete_block', e ? 'Delete' : 'ลบ', 'delete', ImKit.red),
                      act(r, 'void_block', e ? 'Void' : 'ยกเลิก', 'void', ImKit.red),
                    ]),
                  ),
                ),
                if (_expandedHistory == r['id'])
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                    child: scList(r['reverse_history']).isEmpty
                        ? kNote(e ? 'No reverse/void history' : 'ไม่มีประวัติถอย/ยกเลิก')
                        : DocReverseHistoryPanel(
                            history: [for (final h in scList(r['reverse_history'])) DocReverseLog.fromJson(h)],
                            isDeleted: r['status'] == 'Deleted',
                            isEnglish: e,
                            margin: EdgeInsets.zero,
                          ),
                  ),
              ],
            ]),
    );
  }

  Widget _returnCard() {
    final e = _isEnglish;
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final l in _stock) {
      (groups['${l['receipt_id']}|${l['warehouse_id']}'] ??= []).add(l);
    }
    return kCard(
      title: e ? 'Return to consignor' : 'คืนสินค้าให้ผู้ฝากขาย',
      count: e
          ? 'IM document type 16 · references the receipt · Dr consignment payable / Cr inventory, no AP document'
          : 'เอกสาร IM ประเภท 16 อ้างใบรับฝากขาย · Dr เจ้าหนี้ฝากขาย / Cr สินค้า ไม่สร้างเอกสาร AP',
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_stock.isEmpty)
          Padding(padding: const EdgeInsets.all(14), child: kNote(e ? 'No consigned stock left' : 'ไม่มีสินค้าฝากขายคงเหลือ'))
        else
          kTable(
            [
              KCol(e ? 'Receipt' : 'ใบรับฝากขาย', 3),
              KCol(e ? 'Warehouse' : 'คลัง', 2),
              KCol(e ? 'Items' : 'สินค้า', 2, num: true),
              KCol(e ? 'Qty left' : 'คงเหลือ', 2, num: true),
              KCol(e ? 'Value' : 'มูลค่า', 2, num: true),
              const KCol('', 2, num: true),
            ],
            [
              for (final g in groups.values)
                [
                  kCell('${g.first['receipt_doc_no']} · ${scDmy(g.first['receipt_doc_date'])}'),
                  kCell('${g.first['warehouse_code'] ?? ''}'),
                  kCell('${g.map((l) => l['item_id']).toSet().length}', mono: true),
                  kCell(scQty(g.fold<double>(0, (s, l) => s + scNum(l['remaining_qty']))), mono: true),
                  kCell(scMoney(g.fold<double>(0, (s, l) => s + scNum(l['remaining_qty']) * scNum(l['unit_cost']))), mono: true),
                  kGhost(e ? 'Return' : 'คืน', Icons.reply, _busy ? null : () => _returnGroup(g)),
                ],
            ],
            minWidth: 640,
            rowMinHeight: 40,
          ),
        if (_returns.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Text(e ? 'Return documents' : 'ใบคืนสินค้าฝากขาย', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          ),
          kTable(
            [
              KCol(e ? 'Document' : 'เลขที่', 3),
              KCol(e ? 'Date' : 'วันที่', 2),
              KCol(e ? 'Receipt' : 'ใบรับ', 3),
              KCol(e ? 'Warehouse' : 'คลัง', 2),
              KCol(e ? 'Status' : 'สถานะ', 2),
              KCol(e ? 'Value' : 'มูลค่า', 2, num: true),
            ],
            [
              for (final r in _returns)
                [
                  kCell('${r['doc_no']}', bold: true),
                  kCell(scDmy(r['doc_date'])),
                  kCell('${r['receipt_doc_no'] ?? ''}'),
                  kCell('${r['warehouse_code'] ?? ''}'),
                  kCell('${r['status']}'),
                  kCell(scMoney(scNum(r['total_value_lc']).abs()), mono: true),
                ],
            ],
            minWidth: 640,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: kNote(e
                ? 'Reverse or void a return from the IM transaction screen.'
                : 'ถอยหรือยกเลิกใบคืนได้ที่หน้าธุรกรรมสินค้าคงคลัง'),
          ),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final canApprove = MenuScope.of(context)?.canApprove ?? false;
    return ImMasterShell(
      isEnglish: isEnglish,
      initialListWidth: 300,
      barActions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: isEnglish ? 'Refresh' : 'รีเฟรช',
          onPressed: _busy ? null : _loadVendors,
        ),
      ],
      list: _list(),
      detail: _detail(canApprove),
    );
  }
}
