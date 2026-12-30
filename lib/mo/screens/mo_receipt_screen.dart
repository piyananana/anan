// lib/mo/screens/mo_receipt_screen.dart — รับสินค้าเข้าคลังจากการผลิต (IM '95') แบบรายการใบสั่งผลิตซ้าย + งานขวา
// (user 2026-12-04, project_mo_redesign_parts ส่วนที่ 2)
//   ซ้าย: ใบสั่งผลิตที่ปล่อยแล้ว/กำลังผลิต/ผลิตครบ — ป้าย % รับ, ตัวกรอง รอรับ / อัตโนมัติตามสูตร / ทั้งหมด
//   ขวา: ประเภทเอกสาร + วันที่เอกสาร, ผลผลิต รับครั้งนี้ + ล็อต (บังคับเมื่อสินค้าติดตามล็อต) + ต้นทุนต่อหน่วยโดยประมาณก่อนยืนยัน (ข้อ 6)
//        รับเกินแผนต้องใส่เหตุผล (ข้อ 5); ใบแบบเบิกอัตโนมัติตามสูตร (ข้อ 1) แสดงวัตถุดิบที่จะตัด — ขาดรายการใด = รับไม่ได้
//   backend: GET /mo_header/:id/shop_floor, POST /mo_header/:id/receipt_preview, POST /api/im/im_transaction/mo_receipt
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../im/widgets/im_print_set_dialog.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_module_document.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../widgets/mo_shop_floor_kit.dart';

class MoReceiptScreen extends StatefulWidget {
  const MoReceiptScreen({super.key});

  @override
  State<MoReceiptScreen> createState() => _MoReceiptScreenState();
}

class _Out {
  final Map<String, dynamic> o;
  final qty = TextEditingController();
  final lot = TextEditingController();
  final reason = TextEditingController();
  _Out(this.o) {
    if (remaining > 0) qty.text = scQty(remaining).replaceAll(',', '');
  }
  double get planned => scNum(o['planned_qty']);
  double get received => scNum(o['received_qty']);
  double get remaining => (planned - received) > 0 ? planned - received : 0;
  double get entered => double.tryParse(qty.text.trim()) ?? 0;
  bool get over => entered > remaining + 0.0001;
  bool get lotTracked => o['is_lot_tracked'] == true;
  void dispose() {
    qty.dispose();
    lot.dispose();
    reason.dispose();
  }
}

class _MoReceiptScreenState extends State<MoReceiptScreen> with ImMasterKit, MoShopFloorList, MoShopFloorDetail {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;
  @override
  bool get sfEnglish => _isEnglish;
  @override
  String get sfMode => 'receipt';

  Map<String, dynamic>? _d;
  List<_Out> _outs = [];
  bool _loading = false;
  bool _busy = false;
  int _seq = 0;
  List<ModuleDocument> _types = [];
  int? _docId;
  DateTime _date = DateTime.now();
  Map<String, dynamic>? _preview;
  String? _previewError;
  Timer? _timer;
  int _pseq = 0;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      _types = await moImDocTypes('95');
      if (_types.length == 1) _docId = _types.first.id;
    } catch (_) {}
    await sfLoad(autoSelect: true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final o in _outs) {
      o.dispose();
    }
    super.dispose();
  }

  @override
  List<(String, String, bool Function(Map<String, dynamic>))> sfFilters() {
    final e = _isEnglish;
    return [
      ('todo', e ? 'To receive' : 'รอรับ', (r) => (r['receive_pct'] ?? 0) < 100),
      ('bf', e ? 'Backflush' : 'อัตโนมัติตามสูตร', (r) => r['issue_method'] == 'BACKFLUSH'),
      ('all', e ? 'All' : 'ทั้งหมด', (r) => true),
    ];
  }

  @override
  List<Widget> sfChips(Map<String, dynamic> r) {
    final e = _isEnglish;
    final pct = (r['receive_pct'] ?? 0) as num;
    return [
      if (r['issue_method'] == 'BACKFLUSH') ImKit.chip(e ? 'Auto' : 'อัตโนมัติ', ImKit.purSoft, ImKit.pur),
      ImKit.chip('${e ? 'Rcv' : 'รับ'} $pct%', pct >= 100 ? ImKit.okSoft : ImKit.blueSoft, pct >= 100 ? ImKit.ok : ImKit.blue),
    ];
  }

  @override
  void sfOnSelect(int id) => _loadDetail(id);

  Future<void> _loadDetail(int id) async {
    final seq = ++_seq;
    setState(() => _loading = true);
    try {
      final d = scMap(await moApi('GET', 'mo_header/$id/shop_floor'));
      if (seq != _seq || !mounted) return;
      for (final o in _outs) {
        o.dispose();
      }
      setState(() {
        _d = d;
        _outs = [for (final o in scList(d['outputs'])) _Out(o)];
        _date = DateTime.now();
        _preview = null;
        _previewError = null;
      });
      kScrollTop();
      _schedulePreview();
    } catch (e) {
      if (seq == _seq) _snack('$e', error: true);
    } finally {
      if (seq == _seq && mounted) setState(() => _loading = false);
    }
  }

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? ImKit.red : ImKit.ok));
  }

  void _schedulePreview() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 350), _runPreview);
  }

  Future<void> _runPreview() async {
    final d = _d;
    if (d == null) return;
    final seq = ++_pseq;
    try {
      final r = scMap(await moApi('POST', 'mo_header/${d['id']}/receipt_preview', body: {
        'lines': [
          for (final o in _outs) {'ref_mo_output_detail_id': o.o['id'], 'qty': o.entered},
        ],
      }));
      if (seq != _pseq || !mounted) return;
      setState(() {
        _preview = r;
        _previewError = null;
      });
    } catch (e) {
      if (seq != _pseq || !mounted) return;
      setState(() {
        _preview = null;
        _previewError = '$e';
      });
    }
  }

  Map<String, dynamic>? _pvLine(_Out o) => scList(_preview?['lines']).where((x) => x['ref_mo_output_detail_id'] == o.o['id']).firstOrNull;

  List<_Out> get _toReceive => _outs.where((o) => o.entered > 0).toList();
  bool get _bf => _d?['issue_method'] == 'BACKFLUSH';
  int get _shortCount => _bf ? ((_preview?['short_count'] ?? 0) as num).toInt() : 0;

  String? get _blockReason {
    final e = _isEnglish;
    if (_docId == null) return e ? 'Select the document type' : 'เลือกประเภทเอกสาร';
    final t = _toReceive;
    if (t.isEmpty) return e ? 'Enter a quantity to receive' : 'ระบุจำนวนที่จะรับ';
    if (t.any((o) => o.lotTracked && o.lot.text.trim().isEmpty)) return e ? 'Enter the lot of lot-tracked items' : 'ระบุล็อตของสินค้าที่ติดตามล็อต';
    if (t.any((o) => o.over && o.reason.text.trim().isEmpty)) return e ? 'Enter a reason for the over-plan lines' : 'ใส่เหตุผลของบรรทัดที่รับเกินแผน';
    if (_shortCount > 0) return e ? 'Not enough materials for backflush' : 'วัตถุดิบไม่พอสำหรับตัดอัตโนมัติตามสูตร';
    return null;
  }

  Future<void> _submit() async {
    final e = _isEnglish;
    final d = _d;
    if (d == null || _blockReason != null) return;
    final t = _toReceive;
    final bfCount = scList(_preview?['backflush_lines']).where((x) => scNum(x['qty']) > 0).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Confirm receipt' : 'ยืนยันรับสินค้าผลิต'),
        content: Text([
          e
              ? 'Receive ${t.length} output line(s) from ${d['doc_no']} dated ${scDmy(scYmd(_date))}?'
              : 'รับสินค้าผลิต ${t.length} รายการ จาก ${d['doc_no']} ลงวันที่ ${scDmy(scYmd(_date))} ใช่หรือไม่?',
          if (_bf && bfCount > 0)
            e ? 'An issue document for $bfCount material(s) is created automatically (backflush).' : 'ระบบจะสร้างใบเบิกวัตถุดิบ $bfCount รายการให้อัตโนมัติ (ตามสูตร)',
          if (t.any((o) => o.over)) e ? 'Some lines are over plan.' : 'มีบรรทัดที่รับเกินแผน',
        ].join('\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Receive' : 'ยืนยันรับ')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = scMap(await scApi('POST', 'im_transaction/mo_receipt', body: {
        'mo_id': d['id'],
        'doc_id': _docId,
        'doc_no': 'AUTO',
        'doc_date': scYmd(_date),
        'description': e ? 'Receipt from MO ${d['doc_no']}' : 'รับสินค้าเข้าคลังจากการผลิต ${d['doc_no']}',
        'lines': [
          for (final o in t)
            {
              'ref_mo_output_detail_id': o.o['id'],
              'qty': o.entered,
              if (o.lot.text.trim().isNotEmpty) 'lot_no': o.lot.text.trim(),
              if (o.over) 'over_reason': o.reason.text.trim(),
            },
        ],
      }));
      _snack(e ? 'Received ${r['doc_no']}' : 'รับสินค้าผลิตแล้ว ${r['doc_no']}');
      if (mounted) await autoOpenPrintSetAfterPost(context, module: 'IM', recordId: (r['id'] as num?)?.toInt()); // D6
      await _loadDetail(d['id'] as int);
      await sfLoad();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final canCreate = MenuScope.of(context)?.canCreate ?? true;
    return ImMasterShell(isEnglish: e, initialListWidth: 320, barActions: const [], list: sfList(), detail: _detail(canCreate));
  }

  Widget _detail(bool canCreate) {
    final e = _isEnglish;
    final d = _d;
    if (d == null) {
      return _loading ? const Center(child: CircularProgressIndicator()) : kPlaceholder(Icons.move_to_inbox_outlined, e ? 'Select a manufacturing order' : 'เลือกใบสั่งผลิต');
    }
    final block = _blockReason;
    final header = sfHeader(d,
        extra: [if (_bf) ImKit.chip(e ? 'Backflush' : 'เบิกอัตโนมัติตามสูตร', ImKit.purSoft, ImKit.pur)],
        acts: [
          DocBarAction.secondary(e ? 'Open MO' : 'เปิดใบสั่งผลิต', () => sfOpenMo(d), kInk),
          DocBarAction.primary(e ? 'Confirm receipt' : 'ยืนยันรับ', _busy || !canCreate || block != null ? null : _submit, ImKit.ok,
              tooltip: !canCreate ? (e ? 'No permission' : 'ไม่มีสิทธิ์') : block),
        ],
        busy: _busy);
    final cs = scMap(d['cost_summary'] ?? {});
    final prim = _outs.where((o) => o.o['is_primary_output'] == true).firstOrNull ?? _outs.firstOrNull;
    final pv = prim == null ? null : _pvLine(prim);
    final top = kKpis([
      ImKpi(e ? 'Received' : 'รับแล้ว', prim == null ? '-' : '${scQty(prim.received)} / ${scQty(prim.planned)}', prim == null ? '' : moUom(prim.o, e)),
      ImKpi(e ? 'Receive now' : 'รับครั้งนี้', prim == null ? '-' : scQty(prim.entered), prim?.over == true ? (e ? 'over plan' : 'เกินแผน') : (e ? 'main output' : 'ผลผลิตหลัก'),
          warn: prim?.over == true),
      ImKpi(e ? 'Est. unit cost' : 'ต้นทุนต่อหน่วยโดยประมาณ', pv?['unit_cost'] == null ? '-' : scMoney(pv!['unit_cost']),
          '${d['costing_method'] == 'STANDARD' ? (e ? 'standard' : 'มาตรฐาน') : (e ? 'actual' : 'ต้นทุนจริง')} · ${e ? 'before confirm' : 'ก่อนยืนยัน'}'),
      ImKpi(e ? 'WIP balance' : 'งานระหว่างผลิตคงเหลือ', scMoney(cs['wip_balance']), e ? 'cost so far ${scMoney(cs['total_cost'])}' : 'ต้นทุนสะสม ${scMoney(cs['total_cost'])}'),
    ]);
    return kPage(header: header, top: top, sections: [
      (0, e ? 'Output' : 'ผลผลิต', _outputCard()),
      if (_bf) (1, e ? 'Backflush' : 'ตัดวัตถุดิบอัตโนมัติ', _backflushCard()),
      (2, e ? 'History' : 'ประวัติ', sfHistoryCard(scList(d['history']), kinds: {'95', '90'}, title: e ? 'Receipt / issue history of this MO' : 'ประวัติรับ/เบิกของใบนี้')),
    ]);
  }

  Widget _outputCard() {
    final e = _isEnglish;
    final std = _preview?['costing_method'] == 'STANDARD';
    return kCard(
      title: e ? 'Output to receive' : 'ผลผลิตที่รับเข้าคลัง',
      count: e ? 'Over plan allowed with a reason' : 'รับเกินแผนได้เมื่อใส่เหตุผล',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        sfDocRow(types: _types, docId: _docId, onDoc: (v) => setState(() => _docId = v), date: _date, onDate: (v) => setState(() => _date = v)),
        const SizedBox(height: 12),
        kTable(
          [
            KCol(e ? 'Output' : 'ผลผลิต', 5),
            KCol(e ? 'Plan' : 'แผน', 2, num: true),
            KCol(e ? 'Received' : 'รับแล้ว', 2, num: true),
            KCol(e ? 'Receive now' : 'รับครั้งนี้', 2, num: true),
            KCol(e ? 'Lot' : 'ล็อต', 3),
            KCol(std ? (e ? 'Std / actual cost' : 'มาตรฐาน / จริง') : (e ? 'Est. unit cost' : 'ต้นทุน/หน่วยโดยประมาณ'), 3, num: true),
            KCol(e ? 'Note' : 'หมายเหตุ', 4),
          ],
          [
            for (final o in _outs)
              () {
                final pv = _pvLine(o);
                return [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    kCell('${o.o['item_code'] ?? ''} ${moName(o.o, 'output_item_name_th', 'output_item_name_en', e)}', bold: o.o['is_primary_output'] == true),
                    kCell('${moUom(o.o, e)}${o.o['is_primary_output'] == true ? '' : (e ? ' · by-product' : ' · ผลพลอยได้')}', color: ImKit.ink3),
                  ]),
                  kCell(scQty(o.planned), mono: true),
                  kCell(scQty(o.received), mono: true),
                  sfNumField(o.qty, warn: o.over, onChanged: _schedulePreview),
                  sfTextField(o.lot, o.lotTracked ? (e ? 'Lot *' : 'ล็อต *') : (e ? 'Lot' : 'ล็อต'),
                      warn: o.lotTracked && o.entered > 0 && o.lot.text.trim().isEmpty),
                  kCell(
                      pv == null || pv['unit_cost'] == null
                          ? (pv?['error'] != null ? '!' : '-')
                          : std
                              ? '${scMoney(pv['unit_cost'])} / ${scMoney(pv['actual_unit_cost'])}'
                              : scMoney(pv['unit_cost']),
                      mono: true),
                  o.over
                      ? sfTextField(o.reason, e ? 'Over plan ${scQty(o.entered - o.remaining)} — reason *' : 'เกินแผน ${scQty(o.entered - o.remaining)} — เหตุผล *',
                          warn: o.reason.text.trim().isEmpty)
                      : kCell(pv?['error'] != null ? '${pv!['error']}' : (o.remaining <= 0.0001 ? (e ? 'Fully received' : 'รับครบแล้ว') : ''),
                          color: pv?['error'] != null ? ImKit.red : ImKit.ok),
                ];
              }(),
          ],
          minWidth: 980,
          rowMinHeight: 48,
        ),
        if (_previewError != null) ...[const SizedBox(height: 8), kNote(_previewError!, color: ImKit.red)],
        const SizedBox(height: 8),
        kNote(e
            ? 'The estimate uses issued materials + conversion cost so far; the difference is settled when the MO is closed.'
            : 'ประมาณจากวัตถุดิบที่เบิกแล้ว + ต้นทุนแปรรูปถึงตอนนี้ ส่วนต่างปรับตอนปิดใบสั่งผลิต'),
      ]),
    );
  }

  Widget _backflushCard() {
    final e = _isEnglish;
    final rows = scList(_preview?['backflush_lines']);
    return kCard(
      title: e ? 'Materials issued automatically (backflush)' : 'ตัดวัตถุดิบอัตโนมัติตามสูตร',
      count: e ? 'An issue document is created together with the receipt' : 'สร้างใบเบิก (MOI) ให้ในคราวเดียวกับใบรับ',
      padding: EdgeInsets.zero,
      child: kTable(
        [
          KCol(e ? 'Material' : 'วัตถุดิบ', 5),
          KCol(e ? 'Per unit' : 'ต่อหน่วย', 2, num: true),
          KCol(e ? 'Issued' : 'เบิกแล้ว', 2, num: true),
          KCol(e ? 'Issue now' : 'ตัดครั้งนี้', 2, num: true),
          KCol(e ? 'In stock' : 'คงเหลือในคลัง', 2, num: true),
          KCol(e ? 'Status' : 'สถานะ', 3),
        ],
        [
          for (final b in rows)
            [
              kCell('${b['item_code'] ?? ''} ${moName(b, 'item_name', 'item_name_en', e)}'),
              kCell(scQty(double.parse(scNum(b['per_unit']).toStringAsFixed(6))), mono: true),
              kCell(scQty(b['issued']), mono: true),
              kCell(scQty(b['qty']), mono: true, bold: true),
              kCell(scQty(b['on_hand_qty']), mono: true),
              scNum(b['short_qty']) > 0
                  ? kCell(e ? 'Short ${scQty(b['short_qty'])} — cannot receive' : 'ขาด ${scQty(b['short_qty'])} — รับไม่ได้', color: ImKit.red, bold: true)
                  : kCell(scNum(b['qty']) <= 0 ? '—' : (b['over'] == true ? (e ? 'OK · over plan' : 'พอ · เกินแผน') : (e ? 'OK' : 'พอ')),
                      color: scNum(b['qty']) <= 0 ? ImKit.ink3 : ImKit.ok),
            ],
        ],
        minWidth: 760,
        empty: _preview == null ? (e ? 'Calculating...' : 'กำลังคำนวณ...') : (e ? 'No materials' : 'ไม่มีวัตถุดิบ'),
      ),
    );
  }
}
