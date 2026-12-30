// lib/mo/screens/mo_issue_screen.dart — เบิกวัตถุดิบเข้าผลิต (IM '90') แบบรายการใบสั่งผลิตซ้าย + งานขวา
// (user 2026-12-04, project_mo_redesign_parts ส่วนที่ 2)
//   ซ้าย: ใบสั่งผลิตที่ปล่อยแล้ว/กำลังผลิต/ผลิตครบ — ป้าย % เบิก, ตัวกรอง ต้องเบิก / อัตโนมัติตามสูตร / ทั้งหมด
//   ขวา: ประเภทเอกสาร + วันที่เอกสาร, ตารางวัตถุดิบ แผน/เบิกแล้ว/คงเหลือในคลัง/เบิกครั้งนี้/ล็อต (อัตโนมัติ = ตัดล็อตเก่าก่อน)
//        เบิกเกินแผนต้องใส่เหตุผล (ข้อ 4), ของไม่พอแจ้งก่อนยืนยัน, ประวัติเบิก/รับของใบนี้
//   backend: GET /mo_header/:id/shop_floor, POST /api/im/im_transaction/mo_issue (createMoIssue)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../im/widgets/im_print_set_dialog.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_module_document.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../widgets/mo_shop_floor_kit.dart';

class MoIssueScreen extends StatefulWidget {
  const MoIssueScreen({super.key});

  @override
  State<MoIssueScreen> createState() => _MoIssueScreenState();
}

class _Line {
  final Map<String, dynamic> c;
  final qty = TextEditingController();
  final reason = TextEditingController();
  String? source; // null = อัตโนมัติ
  _Line(this.c);
  double get planned => scNum(c['planned_qty']);
  double get issued => scNum(c['issued_qty']);
  double get remaining => (planned - issued) > 0 ? planned - issued : 0;
  double get cf => scNum(c['conversion_factor']) == 0 ? 1 : scNum(c['conversion_factor']);
  double get onHand => scNum(c['on_hand_qty']);
  double get entered => double.tryParse(qty.text.trim()) ?? 0;
  bool get over => entered > remaining + 0.0001;
  double get sourceQty {
    if (source == null) return onHand;
    final s = scList(c['sources']).where((x) => x['key'] == source).firstOrNull;
    return s == null ? 0 : scNum(s['qty_base']) / cf;
  }

  bool get short => entered > sourceQty + 0.0001;
  void dispose() {
    qty.dispose();
    reason.dispose();
  }
}

class _MoIssueScreenState extends State<MoIssueScreen> with ImMasterKit, MoShopFloorList, MoShopFloorDetail {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;
  @override
  bool get sfEnglish => _isEnglish;
  @override
  String get sfMode => 'issue';

  Map<String, dynamic>? _d;
  List<_Line> _lines = [];
  bool _loading = false;
  bool _busy = false;
  int _seq = 0;
  List<ModuleDocument> _types = [];
  int? _docId;
  DateTime _date = DateTime.now();

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      _types = await moImDocTypes('90');
      if (_types.length == 1) _docId = _types.first.id;
    } catch (_) {}
    await sfLoad(autoSelect: true);
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  @override
  List<(String, String, bool Function(Map<String, dynamic>))> sfFilters() {
    final e = _isEnglish;
    return [
      ('todo', e ? 'To issue' : 'ต้องเบิก', (r) => r['issue_method'] != 'BACKFLUSH' && (r['comp_open'] ?? 0) > 0),
      ('bf', e ? 'Backflush' : 'อัตโนมัติตามสูตร', (r) => r['issue_method'] == 'BACKFLUSH'),
      ('all', e ? 'All' : 'ทั้งหมด', (r) => true),
    ];
  }

  @override
  List<Widget> sfChips(Map<String, dynamic> r) {
    final e = _isEnglish;
    final pct = (r['issue_pct'] ?? 0) as num;
    return [
      if (r['issue_method'] == 'BACKFLUSH') ImKit.chip(e ? 'Auto' : 'อัตโนมัติ', ImKit.purSoft, ImKit.pur),
      ImKit.chip('${e ? 'Issued' : 'เบิก'} $pct%', pct >= 100 ? ImKit.okSoft : ImKit.blueSoft, pct >= 100 ? ImKit.ok : ImKit.blue),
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
      for (final l in _lines) {
        l.dispose();
      }
      setState(() {
        _d = d;
        _lines = [for (final c in scList(d['components'])) _Line(c)];
        _date = DateTime.now();
      });
      kScrollTop();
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

  void _fillRemaining() {
    setState(() {
      for (final l in _lines) {
        l.qty.text = l.remaining > 0 ? scQty(l.remaining).replaceAll(',', '') : '';
      }
    });
  }

  void _clear() {
    setState(() {
      for (final l in _lines) {
        l.qty.clear();
        l.reason.clear();
        l.source = null;
      }
    });
  }

  List<_Line> get _toIssue => _lines.where((l) => l.entered > 0).toList();

  String? get _blockReason {
    final e = _isEnglish;
    if (_docId == null) return e ? 'Select the document type' : 'เลือกประเภทเอกสาร';
    final t = _toIssue;
    if (t.isEmpty) return e ? 'Enter a quantity to issue' : 'ระบุจำนวนที่จะเบิก';
    if (t.any((l) => l.over && l.reason.text.trim().isEmpty)) return e ? 'Enter a reason for the over-plan lines' : 'ใส่เหตุผลของบรรทัดที่เบิกเกินแผน';
    if (t.any((l) => l.short)) return e ? 'Not enough stock in some lines' : 'บางรายการของในคลังไม่พอ';
    return null;
  }

  Future<void> _submit() async {
    final e = _isEnglish;
    final d = _d;
    if (d == null || _blockReason != null) return;
    final t = _toIssue;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Confirm issue' : 'ยืนยันเบิกวัตถุดิบ'),
        content: Text(e
            ? 'Issue ${t.length} material(s) to ${d['doc_no']} dated ${scDmy(scYmd(_date))}?${t.any((l) => l.over) ? '\nSome lines are over plan.' : ''}'
            : 'เบิกวัตถุดิบ ${t.length} รายการ เข้า ${d['doc_no']} ลงวันที่ ${scDmy(scYmd(_date))} ใช่หรือไม่?${t.any((l) => l.over) ? '\nมีบรรทัดที่เบิกเกินแผน' : ''}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Issue' : 'ยืนยันเบิก')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = scMap(await scApi('POST', 'im_transaction/mo_issue', body: {
        'mo_id': d['id'],
        'doc_id': _docId,
        'doc_date': scYmd(_date),
        'lines': [
          for (final l in t)
            {
              'ref_mo_component_detail_id': l.c['id'],
              'qty': l.entered,
              'source': l.source,
              if (l.over) 'over_reason': l.reason.text.trim(),
            },
        ],
      }));
      _snack(e ? 'Issued ${r['doc_no']}' : 'เบิกวัตถุดิบแล้ว ${r['doc_no']}');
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
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 320,
      barActions: const [],
      list: sfList(),
      detail: _detail(canCreate),
    );
  }

  Widget _detail(bool canCreate) {
    final e = _isEnglish;
    final d = _d;
    if (d == null) {
      return _loading ? const Center(child: CircularProgressIndicator()) : kPlaceholder(Icons.inventory_2_outlined, e ? 'Select a manufacturing order' : 'เลือกใบสั่งผลิต');
    }
    final bf = d['issue_method'] == 'BACKFLUSH';
    final block = _blockReason;
    final header = sfHeader(d,
        extra: [if (bf) ImKit.chip(e ? 'Backflush' : 'อัตโนมัติตามสูตร', ImKit.purSoft, ImKit.pur)],
        acts: [
          DocBarAction.secondary(e ? 'Open MO' : 'เปิดใบสั่งผลิต', () => sfOpenMo(d), kInk),
          DocBarAction.secondary(e ? 'Issue all remaining' : 'เบิกตามที่เหลือทั้งหมด', _busy ? null : _fillRemaining, kInk),
          DocBarAction.primary(e ? 'Confirm issue' : 'ยืนยันเบิก', _busy || !canCreate || block != null ? null : _submit, ImKit.ok,
              tooltip: !canCreate ? (e ? 'No permission' : 'ไม่มีสิทธิ์') : block),
        ],
        busy: _busy);
    final history = scList(d['history']);
    final issuedValue = history.where((h) => '${h['sys_doc_type']}' == '90' && h['status'] == 'Posted').fold<double>(0, (s, h) => s + scNum(h['value_lc']));
    final ratios = [for (final l in _lines) if (l.planned > 0) (l.issued / l.planned).clamp(0, 1)];
    final pct = ratios.isEmpty ? 0 : (ratios.reduce((a, b) => a + b) / ratios.length * 100).round();
    final shortLines = _lines.where((l) => (l.entered > 0 ? l.entered : l.remaining) > l.onHand + 0.0001).length;
    final top = kKpis([
      ImKpi(e ? 'Issued' : 'เบิกแล้ว', '$pct%', e ? '${_lines.where((l) => l.remaining <= 0.0001).length} of ${_lines.length} complete' : 'ครบ ${_lines.where((l) => l.remaining <= 0.0001).length} จาก ${_lines.length} รายการ'),
      ImKpi(e ? 'Issued value' : 'มูลค่าเบิกแล้ว', scMoney(issuedValue), e ? 'posted issues' : 'จากใบเบิกที่บันทึกแล้ว'),
      ImKpi(e ? 'Not enough stock' : 'ของไม่พอ', '$shortLines', e ? 'line(s) vs warehouse stock' : 'รายการเทียบคงเหลือในคลัง', warn: shortLines > 0),
      ImKpi(e ? 'Order qty' : 'จำนวนสั่งผลิต', scQty(d['order_qty']), '${moUom(d, e)} · ${e ? 'due' : 'เสร็จ'} ${scDmy(d['due_date'])}'),
    ]);
    return kPage(header: header, top: top, sections: [
      (0, e ? 'Materials' : 'วัตถุดิบ', _materialsCard(bf)),
      (1, e ? 'History' : 'ประวัติ', sfHistoryCard(history, kinds: {'90', '95'}, title: e ? 'Issue / receipt history of this MO' : 'ประวัติเบิก/รับของใบนี้')),
    ]);
  }

  Widget _materialsCard(bool bf) {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Materials — plan / issued / this time' : 'วัตถุดิบ ตามแผน / เบิกแล้ว / ครั้งนี้',
      trailing: kGhost(e ? 'Clear' : 'ล้าง', Icons.clear_all, _busy ? null : _clear),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        sfDocRow(
          types: _types,
          docId: _docId,
          onDoc: (v) => setState(() => _docId = v),
          date: _date,
          onDate: (v) => setState(() => _date = v),
        ),
        if (bf) ...[
          const SizedBox(height: 10),
          kNote(
              e
                  ? 'This MO uses backflush — materials are issued automatically at receipt. Issue here only for extra use (e.g. scrap).'
                  : 'ใบนี้ใช้วิธีเบิกอัตโนมัติตามสูตร ระบบตัดวัตถุดิบให้ตอนรับสินค้าผลิต — เบิกที่นี่เฉพาะส่วนที่ใช้เพิ่ม (เช่น ของเสีย)',
              color: ImKit.pur),
        ],
        const SizedBox(height: 12),
        kTable(
          [
            KCol(e ? 'Material' : 'วัตถุดิบ', 5),
            KCol(e ? 'Plan' : 'แผน', 2, num: true),
            KCol(e ? 'Issued' : 'เบิกแล้ว', 2, num: true),
            KCol(e ? 'In stock' : 'คงเหลือในคลัง', 2, num: true),
            KCol(e ? 'Issue now' : 'เบิกครั้งนี้', 2, num: true),
            KCol(e ? 'Lot / location' : 'ล็อต / ตำแหน่ง', 3),
            KCol(e ? 'Note' : 'หมายเหตุ', 4),
          ],
          [
            for (final l in _lines)
              [
                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  kCell('${l.c['item_code'] ?? ''} ${moName(l.c, 'component_item_name_th', 'component_item_name_en', e)}', bold: true),
                  kCell(moUom(l.c, e), color: ImKit.ink3),
                ]),
                kCell(scQty(l.planned), mono: true),
                kCell(scQty(l.issued), mono: true, color: l.issued > l.planned + 0.0001 ? ImKit.amber : null),
                kCell(scQty(l.onHand), mono: true, color: l.onHand < l.remaining - 0.0001 ? ImKit.red : null),
                sfNumField(l.qty, warn: l.over, hint: l.remaining > 0 ? scQty(l.remaining) : '0'),
                _sourceDd(l),
                _note(l),
              ],
          ],
          minWidth: 980,
          rowMinHeight: 48,
          empty: e ? 'No materials' : 'ไม่มีวัตถุดิบ',
        ),
      ]),
    );
  }

  Widget _sourceDd(_Line l) {
    final e = _isEnglish;
    final sources = scList(l.c['sources']);
    if (sources.isEmpty) return kCell(e ? 'No stock' : 'ไม่มีของ', color: ImKit.red);
    String label(Map<String, dynamic> s) {
      final parts = [
        if ('${s['serial_no'] ?? ''}'.isNotEmpty) 'SN ${s['serial_no']}',
        if ('${s['lot_no'] ?? ''}'.isNotEmpty) '${s['lot_no']}',
        if ('${s['location_code'] ?? ''}'.isNotEmpty) '${s['location_code']}',
      ];
      return '${parts.isEmpty ? (e ? 'No lot' : 'ไม่ระบุล็อต') : parts.join(' · ')} (${scQty(scNum(s['qty_base']) / l.cf)})';
    }

    if (sources.length == 1 && '${sources.first['lot_no'] ?? ''}'.isEmpty && '${sources.first['location_code'] ?? ''}'.isEmpty) {
      return kCell('—', color: ImKit.ink3);
    }
    return SizedBox(
      height: 32,
      child: DropdownButtonFormField<String?>(
        value: l.source,
        isExpanded: true,
        isDense: true,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 12, color: Colors.black87),
        decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
        items: [
          DropdownMenuItem<String?>(value: null, child: Text(e ? 'Auto (oldest first)' : 'อัตโนมัติ (เก่าก่อน)', overflow: TextOverflow.ellipsis)),
          for (final s in sources) DropdownMenuItem<String?>(value: '${s['key']}', child: Text(label(s), overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) => setState(() => l.source = v),
      ),
    );
  }

  Widget _note(_Line l) {
    final e = _isEnglish;
    if (l.short) {
      return kCell(e ? 'Short ${scQty(l.entered - l.sourceQty)}' : 'ขาด ${scQty(l.entered - l.sourceQty)}', color: ImKit.red, bold: true);
    }
    if (l.over) {
      return sfTextField(l.reason, e ? 'Over plan ${scQty(l.entered - l.remaining)} — reason *' : 'เกินแผน ${scQty(l.entered - l.remaining)} — เหตุผล *',
          warn: l.reason.text.trim().isEmpty);
    }
    if (l.remaining > l.onHand + 0.0001) {
      return kCell(e ? 'Short ${scQty(l.remaining - l.onHand)} vs plan' : 'ขาด ${scQty(l.remaining - l.onHand)} ตามแผน', color: ImKit.amber);
    }
    if (l.remaining <= 0.0001) return kCell(e ? 'Fully issued' : 'เบิกครบแล้ว', color: ImKit.ok);
    return kCell('');
  }
}
