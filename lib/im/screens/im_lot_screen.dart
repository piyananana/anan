// lib/im/screens/im_lot_screen.dart — ข้อมูลล็อต (lot/serial ขั้นที่ 1, user 2026-12-05 — project_lot_serial_help_design ข้อ 2ก/4ก/6ค)
//   ซ้าย: ล็อตพร้อมวันหมดอายุ/สถานะ กรอง หมดอายุ / ใกล้หมดอายุ / กักกัน-ระงับ / ไม่มีวันหมดอายุ (ค่าเริ่มต้นเฉพาะล็อตที่มียอด)
//   ขวา: ตัวเลขสรุป + ยอดคงเหลือแยกคลัง/ตำแหน่ง + เอกสารที่เคลื่อนไหว + ประวัติสถานะ
//   แก้ไข (dialog): วันผลิต วันหมดอายุ ล็อตผู้ขาย หมายเหตุ สถานะ — เปลี่ยนสถานะต้องมีเหตุผล (backend เก็บประวัติ)
//   ล็อตสร้างอัตโนมัติตอนรับเข้าครั้งแรก ไม่มีปุ่มเพิ่ม
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../utils/date_utils.dart';
import '../widgets/im_master_kit.dart';
import '../services/im_lot_service.dart';
import '../widgets/im_stock_count_kit.dart' show scList, scQty, scMoney, scDmy, scDmyHm, scItemName, scWhName;

import '../models/im_uom.dart';
class ImLotScreen extends StatefulWidget {
  const ImLotScreen({super.key});
  @override
  State<ImLotScreen> createState() => _State();
}

class _State extends State<ImLotScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  final _svc = ImLotService();
  final _search = TextEditingController();
  String _expiry = 'all'; // all | expired | near | none
  String? _status; // null | QUARANTINE | HOLD
  bool _withStockOnly = true;
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true, _busy = false;
  int? _selId;
  Map<String, dynamic>? _d;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _err(Object m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$m'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _rows = await _svc.fetchLots(search: _search.text.trim(), expiry: _expiry, status: _status, withStockOnly: _withStockOnly);
    } catch (e) {
      _err(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(int id) async {
    setState(() {
      _selId = id;
      _busy = true;
    });
    kScrollTop();
    try {
      final d = await _svc.fetchLot(id);
      if (mounted && _selId == id) setState(() => _d = d);
    } catch (e) {
      _err(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  // ── สถานะ / วันหมดอายุ ──
  static int? _daysLeft(Map<String, dynamic> r) => (r['days_left'] as num?)?.toInt();

  Widget _statusChip(String? s, bool e) => switch (s) {
        'QUARANTINE' => ImKit.chip(e ? 'Quarantine' : 'กักกัน', ImKit.goldSoft, ImKit.amber),
        'HOLD' => ImKit.chip(e ? 'On hold' : 'ระงับใช้', const Color(0xFFFDECEA), ImKit.red),
        _ => ImKit.chip(e ? 'Normal' : 'ปกติ', ImKit.okSoft, ImKit.ok),
      };

  Widget? _expiryChip(Map<String, dynamic> r, bool e) {
    final left = _daysLeft(r);
    if (left == null) return null;
    if (left < 0) return ImKit.chip(e ? 'Expired' : 'หมดอายุ', const Color(0xFFFDECEA), ImKit.red);
    final min = (r['min_remaining_shelf_days'] as num?)?.toInt() ?? 0;
    if (min > 0 && left < min) return ImKit.chip(e ? '$left days left' : 'เหลือ $left วัน', ImKit.goldSoft, ImKit.amber);
    return null;
  }

  String _expiryText(Map<String, dynamic> r, bool e) {
    final exp = r['expiry_date'];
    if (exp == null) return e ? 'no expiry date' : 'ไม่มีวันหมดอายุ';
    final left = _daysLeft(r) ?? 0;
    final when = left < 0 ? (e ? '${-left} days ago' : 'เลยมา ${-left} วัน') : (e ? '$left days left' : 'เหลือ $left วัน');
    return '${e ? 'exp.' : 'หมดอายุ'} ${scDmy(exp)} ($when)';
  }

  // ── รายการซ้าย ──
  Widget _list(bool e) {
    Widget chip(String label, bool on, VoidCallback tap) => ImMasterFilterChip(label: label, on: on, onTap: tap);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search lot / item / vendor lot' : 'ค้นหาล็อต / สินค้า / ล็อตผู้ขาย',
        onSearch: (_) => _load(),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${_rows.length} lot(s)' : '${_rows.length} ล็อต'),
        filters: [
          chip(e ? 'Expired' : 'หมดอายุ', _expiry == 'expired', () { _expiry = _expiry == 'expired' ? 'all' : 'expired'; _load(); }),
          chip(e ? 'Near expiry' : 'ใกล้หมดอายุ', _expiry == 'near', () { _expiry = _expiry == 'near' ? 'all' : 'near'; _load(); }),
          chip(e ? 'No expiry date' : 'ไม่มีวันหมดอายุ', _expiry == 'none', () { _expiry = _expiry == 'none' ? 'all' : 'none'; _load(); }),
          chip(e ? 'Quarantine' : 'กักกัน', _status == 'QUARANTINE', () { _status = _status == 'QUARANTINE' ? null : 'QUARANTINE'; _load(); }),
          chip(e ? 'On hold' : 'ระงับใช้', _status == 'HOLD', () { _status = _status == 'HOLD' ? null : 'HOLD'; _load(); }),
          chip(e ? 'Include zero stock' : 'รวมล็อตที่ยอดเป็น 0', !_withStockOnly, () { _withStockOnly = !_withStockOnly; _load(); }),
        ],
      ),
      Expanded(
        child: _loading && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _rows.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                        child: Text(e ? 'No lots. Lots are created when a lot-tracked item is received.' : 'ไม่มีล็อต ล็อตถูกสร้างเมื่อรับสินค้าที่ติดตามล็อตเข้าคลัง',
                            textAlign: TextAlign.center, style: const TextStyle(color: ImKit.ink2))))
                : ListView(padding: const EdgeInsets.only(top: 2, bottom: 12), children: [
                    for (final r in _rows)
                      ImMasterListCard(
                        code: '${r['lot_no']}',
                        chips: [
                          if (r['status'] != 'NORMAL') _statusChip('${r['status']}', e),
                          if (_expiryChip(r, e) != null) _expiryChip(r, e)!,
                        ],
                        name: '${r['item_code']}  ${scItemName(r, e)}',
                        meta: TextSpan(text: '${_expiryText(r, e)} · ${scQty(r['qty_on_hand'])} ${uomNameOf(r, e, 'base_uom')}'),
                        selected: _selId == r['id'],
                        onTap: () => _open(r['id'] as int),
                      ),
                  ]),
      ),
    ]);
  }

  // ── แก้ไข ──
  Future<void> _edit() async {
    final d = _d;
    if (d == null) return;
    final e = _isEnglish;
    DateTime? mfg = parseLocalDateNullable(d['mfg_date']);
    DateTime? exp = parseLocalDateNullable(d['expiry_date']);
    String status = '${d['status'] ?? 'NORMAL'}';
    final vendorLot = TextEditingController(text: '${d['vendor_lot_no'] ?? ''}');
    final remark = TextEditingController(text: '${d['remark'] ?? ''}');
    final reason = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, setDlg) {
        Future<void> pick(bool isExp) async {
          final cur = isExp ? exp : mfg;
          final p = await showDatePicker(context: c, initialDate: cur ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
          if (p != null) setDlg(() => isExp ? exp = DateTime(p.year, p.month, p.day) : mfg = DateTime(p.year, p.month, p.day));
        }

        Widget dateField(String label, DateTime? v, bool isExp) => InkWell(
              onTap: () => pick(isExp),
              child: InputDecorator(
                decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true,
                    suffixIcon: v == null ? const Icon(Icons.event, size: 18) : IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => setDlg(() => isExp ? exp = null : mfg = null))),
                child: Text(v == null ? '—' : scDmy(formatLocalDate(v))),
              ),
            );
        final statusChanged = status != '${d['status']}';
        return AlertDialog(
          title: Text('${e ? 'Edit lot' : 'แก้ไขล็อต'} ${d['lot_no']}'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${d['item_code']}  ${scItemName(d, e)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: dateField(e ? 'Mfg date' : 'วันผลิต', mfg, false)),
                  const SizedBox(width: 10),
                  Expanded(child: dateField('${e ? 'Expiry date' : 'วันหมดอายุ'}${d['is_expiry_controlled'] == true ? ' *' : ''}', exp, true)),
                ]),
                const SizedBox(height: 10),
                TextField(controller: vendorLot, decoration: InputDecoration(labelText: e ? 'Vendor lot no.' : 'เลขล็อตของผู้ขาย', border: const OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: status,
                  decoration: InputDecoration(labelText: e ? 'Status' : 'สถานะ', border: const OutlineInputBorder(), isDense: true),
                  items: [
                    DropdownMenuItem(value: 'NORMAL', child: Text(e ? 'Normal' : 'ปกติ')),
                    DropdownMenuItem(value: 'QUARANTINE', child: Text(e ? 'Quarantine (e.g. waiting for QC)' : 'กักกัน (เช่น รอผล QC)')),
                    DropdownMenuItem(value: 'HOLD', child: Text(e ? 'On hold' : 'ระงับใช้')),
                  ],
                  onChanged: (v) => setDlg(() => status = v ?? status),
                ),
                if (statusChanged) ...[
                  const SizedBox(height: 10),
                  TextField(controller: reason, decoration: InputDecoration(labelText: e ? 'Reason for status change *' : 'เหตุผลที่เปลี่ยนสถานะ *', border: const OutlineInputBorder(), isDense: true)),
                ],
                const SizedBox(height: 10),
                TextField(controller: remark, maxLines: 2, decoration: InputDecoration(labelText: e ? 'Remark' : 'หมายเหตุ', border: const OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                Text(e
                    ? 'Quarantined, on-hold or expired lots cannot be delivered to customers or issued to production. Write-off, adjustment, return to vendor and transfer are allowed.'
                    : 'ล็อตที่กักกัน ระงับใช้ หรือหมดอายุ ส่งให้ลูกค้าและเบิกเข้าผลิตไม่ได้ แต่ตัดทำลาย ปรับลด คืนผู้ขาย และโอนได้',
                    style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
                if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: Colors.red))),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(
              onPressed: () {
                if (d['is_expiry_controlled'] == true && exp == null) {
                  setDlg(() => error = e ? 'This item is expiry-controlled; enter the expiry date' : 'สินค้านี้ควบคุมวันหมดอายุ ต้องระบุวันหมดอายุ');
                } else if (mfg != null && exp != null && exp!.isBefore(mfg!)) {
                  setDlg(() => error = e ? 'Expiry date cannot be before the mfg date' : 'วันหมดอายุต้องไม่ก่อนวันผลิต');
                } else if (statusChanged && reason.text.trim().isEmpty) {
                  setDlg(() => error = e ? 'Enter the reason for the status change' : 'กรุณาระบุเหตุผลที่เปลี่ยนสถานะ');
                } else {
                  Navigator.pop(c, true);
                }
              },
              child: Text(e ? 'Save' : 'บันทึก'),
            ),
          ],
        );
      }),
    );
    final body = {
      'mfg_date': mfg == null ? null : formatLocalDate(mfg!),
      'expiry_date': exp == null ? null : formatLocalDate(exp!),
      'vendor_lot_no': vendorLot.text.trim(),
      'remark': remark.text.trim(),
      'status': status,
      'status_reason': reason.text.trim(),
    };
    vendorLot.dispose();
    remark.dispose();
    reason.dispose();
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = await _svc.updateLot(d['id'] as int, body);
      if (mounted) {
        setState(() => _d = r);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Saved' : 'บันทึกแล้ว'), backgroundColor: ImKit.ok));
      }
      await _load();
    } catch (ex) {
      _err(ex);
    }
    if (mounted) setState(() => _busy = false);
  }

  // ── รายละเอียด ──
  Widget _detail(bool e) {
    final d = _d;
    if (_selId == null) return kPlaceholder(Icons.qr_code_2_outlined, e ? 'Select a lot on the left' : 'เลือกล็อตจากรายการด้านซ้าย');
    if (d == null) return const Center(child: CircularProgressIndicator());
    final perm = MenuScope.of(context);
    final balances = scList(d['balances']);
    final docs = scList(d['documents']);
    final log = scList(d['status_log']);
    final left = _daysLeft(d);
    final minDays = (d['min_remaining_shelf_days'] as num?)?.toInt() ?? 0;
    final uom = uomNameOf(d, e, 'base_uom');
    return kPage(
      header: kHeaderBar(
        code: '${d['lot_no']}',
        title: '${d['item_code']}  ${scItemName(d, e)}',
        badges: [_statusChip('${d['status']}', e), if (_expiryChip(d, e) != null) _expiryChip(d, e)!],
        busy: _busy,
        acts: [
          if (perm?.canEdit ?? true) DocBarAction(e ? 'Edit' : 'แก้ไข', _busy ? null : _edit, fg: Colors.white, bg: kInk, primary: true),
        ],
      ),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kKpis([
          ImKpi(e ? 'On hand' : 'คงเหลือ', '${scQty(d['qty_on_hand'])} $uom', e ? '${d['warehouse_count']} warehouse(s)' : '${d['warehouse_count']} คลัง'),
          ImKpi(e ? 'Stock value' : 'มูลค่าคงเหลือ', scMoney(d['stock_value']), e ? 'at average cost' : 'ตามต้นทุนเฉลี่ย'),
          ImKpi(e ? 'Expiry date' : 'วันหมดอายุ', d['expiry_date'] == null ? '—' : scDmy(d['expiry_date']),
              left == null ? (e ? 'not set' : 'ยังไม่กำหนด') : (left < 0 ? (e ? 'expired ${-left} days ago' : 'หมดอายุมาแล้ว ${-left} วัน') : (e ? '$left days left' : 'เหลือ $left วัน')),
              warn: left != null && (left < 0 || (minDays > 0 && left < minDays))),
          ImKpi(e ? 'Min. days for customers' : 'อายุขั้นต่ำส่งลูกค้า', minDays > 0 ? (e ? '$minDays days' : '$minDays วัน') : '—',
              d['is_expiry_controlled'] == true ? (e ? 'expiry-controlled item' : 'สินค้าควบคุมวันหมดอายุ') : (e ? 'expiry not controlled' : 'ไม่ได้ควบคุมวันหมดอายุ')),
        ]),
        const SizedBox(height: 8),
        kNote([
          '${e ? 'Mfg date' : 'วันผลิต'}: ${d['mfg_date'] == null ? '—' : scDmy(d['mfg_date'])}',
          '${e ? 'Vendor lot' : 'ล็อตผู้ขาย'}: ${'${d['vendor_lot_no'] ?? ''}'.isEmpty ? '—' : d['vendor_lot_no']}',
          '${e ? 'First received on' : 'รับเข้าครั้งแรก'}: ${d['first_doc_no'] ?? '—'}',
          if ('${d['status_reason'] ?? ''}'.isNotEmpty) '${e ? 'Status reason' : 'เหตุผลสถานะ'}: ${d['status_reason']}',
          if ('${d['remark'] ?? ''}'.isNotEmpty) '${e ? 'Remark' : 'หมายเหตุ'}: ${d['remark']}',
        ].join('  ·  ')),
      ]),
      sections: [
        (0, e ? 'Stock' : 'ยอดคงเหลือ', kCard(
            title: e ? 'On hand by warehouse / location' : 'ยอดคงเหลือแยกคลัง / ตำแหน่ง',
            padding: EdgeInsets.zero,
            child: kTable([
              KCol(e ? 'Warehouse' : 'คลัง', 5),
              KCol(e ? 'Location' : 'ตำแหน่ง', 3),
              KCol(e ? 'On hand' : 'คงเหลือ', 3, num: true),
              KCol(e ? 'Avg cost' : 'ต้นทุนเฉลี่ย', 3, num: true),
            ], [
              for (final b in balances)
                [kCell(scWhName(b, e)), kCell('${b['location_code'] ?? '—'}'), kCell('${scQty(b['qty_on_hand'])} $uom'), kCell(scMoney(b['avg_unit_cost']))],
            ], minWidth: 520, empty: e ? 'No stock in this lot' : 'ล็อตนี้ไม่มียอดคงเหลือ'))),
        (1, e ? 'Documents' : 'เอกสาร', kCard(
            title: e ? 'Documents moving this lot' : 'เอกสารที่เคลื่อนไหวล็อตนี้',
            count: e ? 'latest 100' : '100 รายการล่าสุด',
            padding: EdgeInsets.zero,
            child: kTable([
              KCol(e ? 'Date' : 'วันที่', 3),
              KCol(e ? 'Document' : 'เอกสาร', 4),
              KCol(e ? 'Type' : 'ประเภท', 4),
              KCol(e ? 'Warehouse' : 'คลัง', 2),
              KCol(e ? 'Qty' : 'จำนวน', 3, num: true),
            ], [
              for (final x in docs)
                [
                  kCell(scDmy(x['doc_date'])),
                  kCell('${x['doc_no'] ?? ''}', mono: true),
                  kCell(e && '${x['doc_name_eng'] ?? ''}'.isNotEmpty ? '${x['doc_name_eng']}' : '${x['doc_name_thai'] ?? x['doc_code'] ?? ''}'),
                  kCell('${x['warehouse_code'] ?? ''}'),
                  kCell(scQty(x['qty'])),
                ],
            ], minWidth: 600, empty: e ? 'No documents' : 'ยังไม่มีเอกสาร'))),
        (2, e ? 'Status history' : 'ประวัติสถานะ', kCard(
            title: e ? 'Status history' : 'ประวัติการเปลี่ยนสถานะ',
            padding: EdgeInsets.zero,
            child: kTable([
              KCol(e ? 'When' : 'เมื่อ', 4),
              KCol(e ? 'By' : 'โดย', 3),
              KCol(e ? 'From → to' : 'จาก > เป็น', 4),
              KCol(e ? 'Reason' : 'เหตุผล', 7),
            ], [
              for (final x in log)
                [
                  kCell(scDmyHm(x['changed_at'])),
                  kCell('${x['changed_by'] ?? ''}'),
                  Row(children: [_statusChip('${x['old_status']}', e), const Text('  >  '), _statusChip('${x['new_status']}', e)]),
                  kCell('${x['reason'] ?? ''}'),
                ],
            ], minWidth: 640, empty: e ? 'No status changes' : 'ยังไม่เคยเปลี่ยนสถานะ'))),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 320,
      barActions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: _busy
              ? null
              : () async {
                  await _load();
                  if (_selId != null) await _open(_selId!);
                },
        ),
      ],
      list: _list(e),
      detail: _detail(e),
    );
  }
}
