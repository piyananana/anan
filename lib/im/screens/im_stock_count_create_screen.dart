// lib/im/screens/im_stock_count_create_screen.dart — สร้างใบตรวจนับ แบบ B (user 2026-12-03, IM ส่วนที่ 2 ข้อ 6-9)
//   ซ้าย: การ์ดใบตรวจนับ + ความคืบหน้าการนับ กรองหลายสถานะ
//   ขวา: ตัวเลขสรุป (รายการ นับแล้ว ตำแหน่งนับครบ ผลต่าง เอกสารหลังวันตรวจนับ) + ขั้นตอน + ข้อมูลใบ + ขอบเขตการนับ
//        + ผังตำแหน่งพร้อม % นับ + รายการ + เอกสารหลังวันตรวจนับ (เตือนเท่านั้น) + ใบที่ทับซ้อน (บันทึกใบไม่ได้) + ประวัติถอย/ยกเลิก
//   ร่าง: แก้ไข / โหลดผังใหม่ / ลบ / บันทึกใบตรวจนับ — กำลังนับ: ถอยเป็นร่าง / ยกเลิก (ขั้นถัดไปอยู่ที่หน้าสรุปผลและอนุมัติ)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../models/im_location.dart';
import '../models/im_transaction.dart' show ImDocBlock;
import '../models/im_warehouse.dart';
import '../services/im_location_service.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_report_kit.dart' show ImFilter;
import '../widgets/im_stock_count_kit.dart';

class ImStockCountCreateScreen extends StatefulWidget {
  const ImStockCountCreateScreen({super.key});

  @override
  State<ImStockCountCreateScreen> createState() => _State();
}

enum _Mode { none, view, add, edit }

class _State extends State<ImStockCountCreateScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => _mode == _Mode.view || _mode == _Mode.none;

  // รายการ
  final _search = TextEditingController();
  final Set<String> _statuses = {'Draft', 'Posted', 'Submitted', 'Approved'};
  List<Map<String, dynamic>> _all = [];
  bool _loading = false;

  // รายละเอียด
  _Mode _mode = _Mode.none;
  int? _selId;
  Map<String, dynamic>? _d;
  bool _busy = false;
  bool _linesExpanded = false;

  // ฟอร์ม (ร่าง)
  int? _fWh;
  DateTime? _fDate = DateTime.now();
  final _descCtrl = TextEditingController();
  bool _fPartial = false;
  int? _fLoc;
  final Set<int> _fCats = {};
  final _codeFromCtrl = TextEditingController();
  final _codeToCtrl = TextEditingController();
  bool _fZero = false;
  bool _fNeg = true;
  List<ImLocation> _fLocations = [];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await ImFilter.loadLookups();
    if (mounted) setState(() {});
    await _load();
  }

  @override
  void dispose() {
    for (final c in [_search, _descCtrl, _codeFromCtrl, _codeToCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red : null));
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await scFetchCounts(statuses: _statuses.contains('Deleted') ? const ['Deleted'] : const []);
      if (mounted) setState(() => _all = rows);
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _shown {
    final q = _search.text.trim().toLowerCase();
    return _all.where((r) {
      if (!_statuses.contains('${r['status']}')) return false;
      if (q.isEmpty) return true;
      return '${r['count_no']} ${r['warehouse_code']} ${r['warehouse_name_th']} ${r['warehouse_name_en']} ${r['description'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();
  }

  Future<void> _open(int id) async {
    setState(() {
      _selId = id;
      _mode = _Mode.view;
      _d = null;
      _linesExpanded = false;
    });
    kScrollTop();
    await _reload();
  }

  Future<void> _reload() async {
    final id = _selId;
    if (id == null) return;
    try {
      final d = scMap(await scApi('GET', 'im_stock_count/$id'));
      if (mounted && _selId == id) setState(() => _d = d);
    } catch (err) {
      _snack('$err', error: true);
    }
  }

  // ── ฟอร์มร่าง ──
  Future<void> _loadLocations(int? whId) async {
    if (whId == null) {
      setState(() => _fLocations = []);
      return;
    }
    try {
      final l = await ImLocationService().fetchActiveRows(warehouseId: whId);
      l.sort((a, b) => (a.sortOrder ?? 1 << 30).compareTo(b.sortOrder ?? 1 << 30) != 0
          ? (a.sortOrder ?? 1 << 30).compareTo(b.sortOrder ?? 1 << 30)
          : a.locationCode.compareTo(b.locationCode));
      if (mounted) setState(() => _fLocations = l);
    } catch (_) {}
  }

  void _startAdd() {
    setState(() {
      _mode = _Mode.add;
      _selId = null;
      _d = null;
      _fWh = ImFilter.warehouseList.where((w) => w.isDefault).map((w) => w.id).firstOrNull;
      _fDate = DateTime.now();
      _descCtrl.text = '';
      _fPartial = false;
      _fLoc = null;
      _fCats.clear();
      _codeFromCtrl.text = '';
      _codeToCtrl.text = '';
      _fZero = false;
      _fNeg = true;
    });
    _loadLocations(_fWh);
    kScrollTop();
  }

  void _startEdit() {
    final d = _d;
    if (d == null) return;
    setState(() {
      _mode = _Mode.edit;
      _fWh = d['warehouse_id'] as int?;
      _fDate = scDate(d['count_date']);
      _descCtrl.text = '${d['description'] ?? ''}';
      _fLoc = d['scope_location_id'] as int?;
      _fCats
        ..clear()
        ..addAll('${d['scope_category_ids'] ?? ''}'.split(',').map((x) => int.tryParse(x)).whereType<int>());
      _codeFromCtrl.text = '${d['scope_item_code_from'] ?? ''}';
      _codeToCtrl.text = '${d['scope_item_code_to'] ?? ''}';
      _fZero = d['scope_include_zero'] == true;
      _fNeg = d['scope_include_negative'] != false;
      _fPartial = _fLoc != null || _fCats.isNotEmpty || _codeFromCtrl.text.isNotEmpty || _codeToCtrl.text.isNotEmpty;
    });
    _loadLocations(_fWh);
  }

  Future<void> _save() async {
    final e = _isEnglish;
    if (_fWh == null || _fDate == null) {
      _snack(e ? 'Please choose a warehouse and count date' : 'กรุณาเลือกคลังสินค้าและวันที่ตรวจนับ', error: true);
      return;
    }
    final body = {
      'warehouse_id': _fWh,
      'count_date': scYmd(_fDate!),
      'description': _descCtrl.text.trim(),
      'scope_location_id': _fPartial ? _fLoc : null,
      'scope_category_ids': _fPartial ? _fCats.toList() : <int>[],
      'scope_item_code_from': _fPartial ? _codeFromCtrl.text.trim() : '',
      'scope_item_code_to': _fPartial ? _codeToCtrl.text.trim() : '',
      'scope_include_zero': _fZero,
      'scope_include_negative': _fNeg,
    };
    setState(() => _busy = true);
    try {
      final d = scMap(_mode == _Mode.add
          ? await scApi('POST', 'im_stock_count', body: body)
          : await scApi('PUT', 'im_stock_count/$_selId', body: body));
      setState(() {
        _d = d;
        _selId = d['id'] as int;
        _mode = _Mode.view;
      });
      _snack(e ? 'Saved — ${(d['details'] as List).length} lines' : 'บันทึกแล้ว — ${(d['details'] as List).length} รายการ');
      _load();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelEdit() async {
    if (_mode == _Mode.add) {
      setState(() => _mode = _Mode.none);
    } else {
      setState(() => _mode = _Mode.view);
    }
  }

  // ── การกระทำ ──
  Future<void> _act(Future<dynamic> Function() call, String okTh, String okEn, {bool reloadList = true}) async {
    setState(() => _busy = true);
    try {
      final r = await call();
      if (r is Map && r['id'] != null) setState(() => _d = scMap(r));
      _snack(_isEnglish ? okEn : okTh);
      if (reloadList) _load();
    } catch (err) {
      _snack('$err', error: true);
      if (err is ScError && err.data?['code'] == 'OVERLAP') _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _post() async {
    final e = _isEnglish;
    final n = (_d?['details'] as List?)?.length ?? 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Post count sheet' : 'บันทึกใบตรวจนับ'),
        content: Text(e
            ? 'Lock the $n lines and start counting? The system quantity is the balance at the end of the count date and is recalculated until the sheet is submitted.'
            : 'ล็อกรายการ $n รายการและเริ่มนับ? ยอดระบบที่ใช้เทียบคือยอด ณ สิ้นวันที่ตรวจนับ และคำนวณใหม่จนกว่าจะส่งขออนุมัติ'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Post' : 'บันทึกใบตรวจนับ')),
        ],
      ),
    );
    if (ok != true) return;
    await _act(() => scApi('PUT', 'im_stock_count/$_selId/post'), 'บันทึกใบตรวจนับแล้ว เริ่มนับได้', 'Posted — counting can start');
  }

  Future<void> _resync() async {
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Reload lines' : 'โหลดผังใหม่'),
        content: Text(e
            ? 'Replace all lines with the current balances in scope as of the count date?'
            : 'สร้างรายการใหม่ทั้งหมดตามขอบเขตการนับ จากยอด ณ วันที่ตรวจนับ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Reload' : 'โหลดผังใหม่')),
        ],
      ),
    );
    if (ok != true) return;
    await _act(() => scApi('PUT', 'im_stock_count/$_selId/resync'), 'โหลดผังใหม่แล้ว', 'Lines reloaded');
  }

  Future<void> _reverse() async {
    final e = _isEnglish;
    final reason = await showDocReasonDialog(context,
        isEnglish: e,
        title: e ? 'Reverse to draft' : 'ถอยเป็นร่าง',
        message: e
            ? 'The sheet returns to draft. Counted quantities are kept; lines can be reloaded.'
            : 'ใบตรวจนับจะกลับเป็นร่าง ยอดนับที่บันทึกไว้ยังอยู่ และโหลดผังใหม่ได้',
        confirmLabel: e ? 'Reverse' : 'ยืนยันถอย',
        confirmColor: Colors.orange[800]!);
    if (reason == null) return;
    await _act(() => scApi('PUT', 'im_stock_count/$_selId/reverse', body: {'reason': reason}), 'ถอยเป็นร่างแล้ว', 'Reversed to draft');
  }

  Future<void> _void() async {
    final e = _isEnglish;
    final reason = await showDocReasonDialog(context,
        isEnglish: e,
        title: e ? 'Void count sheet' : 'ยกเลิกใบตรวจนับ',
        message: e ? 'The count sheet is voided and cannot be used again.' : 'ใบตรวจนับจะถูกยกเลิกและใช้ต่อไม่ได้',
        confirmLabel: e ? 'Void' : 'ยืนยันยกเลิก');
    if (reason == null) return;
    await _act(() => scApi('PUT', 'im_stock_count/$_selId/void', body: {'reason': reason}), 'ยกเลิกใบตรวจนับแล้ว', 'Voided');
  }

  Future<void> _delete() async {
    final e = _isEnglish;
    final reason = await showDocReasonDialog(context,
        isEnglish: e,
        title: e ? 'Delete draft' : 'ลบร่าง',
        message: e ? 'The draft is kept with status Deleted.' : 'ร่างจะถูกเก็บไว้ด้วยสถานะลบแล้ว',
        confirmLabel: e ? 'Delete' : 'ยืนยันลบ');
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      await scApi('DELETE', 'im_stock_count/$_selId', body: {'reason': reason});
      setState(() {
        _mode = _Mode.none;
        _selId = null;
        _d = null;
      });
      _snack(e ? 'Deleted' : 'ลบแล้ว');
      _load();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── ส่วนแสดงผล ──
  String _catCodes(Iterable<int> ids) =>
      ImFilter.categoryList.where((c) => ids.contains(c.id)).map((c) => c.categoryCode).join(', ');

  Future<void> _pickCategories() async {
    final e = _isEnglish;
    final sel = {..._fCats};
    final q = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final s = q.text.trim().toLowerCase();
        final list = ImFilter.categoryList
            .where((c) => s.isEmpty || '${c.categoryCode} ${c.categoryNameTh} ${c.categoryNameEn ?? ''}'.toLowerCase().contains(s))
            .toList();
        return AlertDialog(
          title: Text(e ? 'Item categories (sub-categories included)' : 'กลุ่มสินค้า (รวมกลุ่มย่อย)'),
          content: SizedBox(
            width: 420,
            height: 420,
            child: Column(children: [
              TextField(controller: q, decoration: InputDecoration(hintText: e ? 'Search' : 'ค้นหา', prefixIcon: const Icon(Icons.search), isDense: true),
                  onChanged: (_) => setD(() {})),
              Expanded(
                child: ListView(children: [
                  for (final c in list)
                    CheckboxListTile(
                      dense: true,
                      value: sel.contains(c.id),
                      onChanged: (v) => setD(() => v == true ? sel.add(c.id) : sel.remove(c.id)),
                      title: Text('${'  ' * c.level}${c.categoryCode}  ${e && (c.categoryNameEn ?? '').isNotEmpty ? c.categoryNameEn : c.categoryNameTh}',
                          style: const TextStyle(fontSize: 13)),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => setD(sel.clear), child: Text(e ? 'Clear' : 'ล้าง')),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'OK' : 'ตกลง')),
          ],
        );
      }),
    );
    q.dispose();
    if (ok == true) {
      setState(() {
        _fCats
          ..clear()
          ..addAll(sel);
      });
    }
  }

  Widget _segBtn(String label, bool on, VoidCallback? onTap) => Expanded(
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? kInk : Colors.white, border: Border.all(color: on ? kInk : ImKit.line)),
            child: Text(label, style: TextStyle(fontSize: 12.5, color: on ? Colors.white : ImKit.ink2, fontWeight: on ? FontWeight.w600 : null)),
          ),
        ),
      );

  Widget _form(bool e) {
    final whs = ImFilter.warehouseList;
    final ro = kitReadOnly;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      kCard(
        title: e ? 'Count sheet' : 'ข้อมูลใบตรวจนับ',
        trailing: kLegend(withAuto: false),
        child: kGroups([
          kGroup(1, e ? 'Where and when' : 'คลังและวันที่', ImKit.gDoc, [
            kRow([
              kDd<int>(
                e ? 'Warehouse *' : 'คลังสินค้า *',
                _fWh,
                [for (final w in whs) DropdownMenuItem(value: w.id, child: Text('${w.warehouseCode}  ${_whName(w, e)}', overflow: TextOverflow.ellipsis))],
                ro
                    ? null
                    : (v) {
                        setState(() {
                          _fWh = v;
                          _fLoc = null;
                        });
                        _loadLocations(v);
                      },
                auto: false,
              ),
              kDate(e ? 'Count date *' : 'วันที่ตรวจนับ *', _fDate, ro ? null : (d) => setState(() => _fDate = d)),
            ]),
            kTxt(e ? 'Description' : 'คำอธิบาย', _descCtrl),
            kNote(e
                ? 'The system quantity is the balance at the end of the count date, so documents dated on or before the count date are included even when posted later.'
                : 'ยอดระบบคือยอด ณ สิ้นวันที่ตรวจนับ เอกสารที่ลงวันที่ก่อนหรือในวันนับแต่บันทึกทีหลังจะถูกนับรวมให้'),
          ]),
          kGroup(2, e ? 'Count scope' : 'ขอบเขตการนับ', ImKit.gParty, [
            Row(children: [
              _segBtn(e ? 'Whole warehouse' : 'นับทั้งคลัง', !_fPartial, ro ? null : () => setState(() => _fPartial = false)),
              _segBtn(e ? 'Partial (cycle count)' : 'นับบางส่วน', _fPartial, ro ? null : () => setState(() => _fPartial = true)),
            ]),
            if (_fPartial) ...[
              kDd<int?>(
                e ? 'Location (sub-locations included)' : 'ตำแหน่ง (รวมตำแหน่งย่อย)',
                _fLoc,
                [
                  DropdownMenuItem<int?>(value: null, child: Text(e ? 'All locations' : 'ทุกตำแหน่ง')),
                  for (final l in _fLocations)
                    DropdownMenuItem<int?>(
                        value: l.id,
                        child: Text('${'   ' * l.level}${l.locationCode}  ${e && (l.locationNameEn ?? '').isNotEmpty ? l.locationNameEn : (l.locationName ?? '')}',
                            overflow: TextOverflow.ellipsis)),
                ],
                ro ? null : (v) => setState(() => _fLoc = v),
                auto: false,
              ),
              kFk(
                label: e ? 'Item categories (sub-categories included)' : 'กลุ่มสินค้า (รวมกลุ่มย่อย)',
                text: _fCats.isEmpty ? (e ? 'All' : 'ทั้งหมด') : _catCodes(_fCats),
                hasValue: _fCats.isNotEmpty,
                onSearch: ro ? null : _pickCategories,
                onClear: ro ? null : () => setState(_fCats.clear),
              ),
              kRow([kTxt(e ? 'Item code from' : 'รหัสสินค้าจาก', _codeFromCtrl), kTxt(e ? 'to' : 'ถึง', _codeToCtrl)]),
            ],
            kChecks([
              kCk(e ? 'Include zero balances that had stock here' : 'รวมสินค้าที่ยอดเป็น 0 แต่เคยเก็บในตำแหน่งนี้', _fZero, ro ? null : (v) => setState(() => _fZero = v)),
              kCk(e ? 'Include negative balances' : 'รวมยอดติดลบ', _fNeg, ro ? null : (v) => setState(() => _fNeg = v)),
            ]),
            if (_mode == _Mode.edit)
              kNote(e ? 'Changing the warehouse, date or scope rebuilds the lines.' : 'เปลี่ยนคลัง วันที่ หรือขอบเขต จะสร้างรายการใหม่ทั้งหมด', color: ImKit.amber),
          ]),
        ]),
      ),
    ]);
  }

  String _whName(ImWarehouse w, bool e) => e && (w.warehouseNameEn ?? '').isNotEmpty ? w.warehouseNameEn! : w.warehouseNameTh;

  List<Map<String, dynamic>> get _lines => scList(_d?['details']);

  Widget _kpis(bool e) {
    final d = _d!;
    final lines = _lines;
    final total = lines.length;
    final counted = lines.where((l) => l['counted_qty'] != null).length;
    final items = lines.map((l) => l['item_id']).toSet().length;
    final byLoc = <dynamic, List<Map<String, dynamic>>>{};
    for (final l in lines) {
      byLoc.putIfAbsent(l['location_id'], () => []).add(l);
    }
    final locDone = byLoc.values.where((g) => g.every((l) => l['counted_qty'] != null)).length;
    var varN = 0;
    double varV = 0;
    for (final l in lines) {
      if (l['counted_qty'] == null) continue;
      final v = scNum(l['counted_qty']) - scNum(l['system_qty']);
      if (v.abs() < 0.0000005) continue;
      varN++;
      varV += v * scNum(l['unit_cost']);
    }
    final later = (d['later_docs'] as Map?)?['total'] as int? ?? 0;
    final draft = d['status'] == 'Draft';
    return kKpis([
      ImKpi(e ? 'Count lines' : 'รายการตรวจนับ', '$total', e ? 'items $items · locations ${byLoc.length}' : 'สินค้า $items · ตำแหน่ง ${byLoc.length}',
          onTap: () => kJumpTo(3)),
      ImKpi(e ? 'Counted' : 'นับแล้ว', total == 0 ? '-' : '${(counted * 100 / total).floor()}%', '$counted / $total ${e ? 'lines' : 'รายการ'}',
          onTap: () => kJumpTo(2)),
      ImKpi(e ? 'Locations complete' : 'ตำแหน่งนับครบ', '$locDone / ${byLoc.length}', e ? 'see the location tree' : 'กดเพื่อดูผังตำแหน่ง', onTap: () => kJumpTo(2)),
      ImKpi(e ? 'Variances (counted)' : 'มีผลต่าง (ที่นับแล้ว)', draft ? '-' : '$varN', draft ? (e ? 'after posting' : 'หลังบันทึกใบ') : '${e ? 'net' : 'สุทธิ'} ${scSigned(varV)}',
          warn: varN > 0),
      ImKpi(e ? 'Documents after count date' : 'เอกสารหลังวันตรวจนับ', '$later', e ? 'warning only' : 'เตือนเท่านั้น · กดเพื่อดู', warn: later > 0, onTap: () => kJumpTo(4)),
    ]);
  }

  Widget _info(bool e) {
    final d = _d!;
    final cats = '${d['scope_category_ids'] ?? ''}'.split(',').map((x) => int.tryParse(x)).whereType<int>().toList();
    Widget kv(String k, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: const TextStyle(fontSize: 11, color: ImKit.ink2)),
          Text(v.isEmpty ? '—' : v, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ]);
    Widget grid(List<Widget> cells) => LayoutBuilder(builder: (c, cons) {
          final cols = cons.maxWidth > 560 ? 3 : 2;
          final w = (cons.maxWidth - 14 * (cols - 1)) / cols;
          return Wrap(spacing: 14, runSpacing: 10, children: [for (final x in cells) SizedBox(width: w, child: x)]);
        });
    return kGroups([
      kCard(
        title: e ? 'Count sheet' : 'ข้อมูลใบตรวจนับ',
        child: grid([
          kv(e ? 'Warehouse' : 'คลังสินค้า', scWhName(d, e)),
          kv(e ? 'Count date' : 'วันที่ตรวจนับ', scDmy(d['count_date'])),
          kv(e ? 'Printed' : 'พิมพ์แล้ว', '${d['print_count'] ?? 0} ${e ? 'times' : 'ครั้ง'}'),
          kv(e ? 'Description' : 'คำอธิบาย', '${d['description'] ?? ''}'),
          if (d['im_transaction_doc_no'] != null) kv(e ? 'Adjustment' : 'ใบปรับยอด', '${d['im_transaction_doc_no']}'),
          if (d['status'] == 'Void') kv(e ? 'Void reason' : 'เหตุผลยกเลิก', '${d['void_reason'] ?? ''}'),
        ]),
      ),
      kCard(
        title: e ? 'Count scope' : 'ขอบเขตการนับ',
        count: e ? 'editable in draft only' : 'แก้ได้เฉพาะร่าง',
        child: grid([
          kv(e ? 'Scope' : 'ขอบเขต', d['scope_location_id'] == null && cats.isEmpty && '${d['scope_item_code_from'] ?? ''}${d['scope_item_code_to'] ?? ''}'.isEmpty
              ? (e ? 'Whole warehouse' : 'นับทั้งคลัง')
              : (e ? 'Partial' : 'นับบางส่วน')),
          kv(e ? 'Location' : 'ตำแหน่ง', d['scope_location_id'] == null ? (e ? 'All' : 'ทั้งหมด') : '${d['scope_location_code']} ${scName(d, 'scope_location_name', 'scope_location_name_en', e)}'),
          kv(e ? 'Categories' : 'กลุ่มสินค้า', cats.isEmpty ? (e ? 'All' : 'ทั้งหมด') : _catCodes(cats)),
          kv(e ? 'Item codes' : 'ช่วงรหัสสินค้า', '${d['scope_item_code_from'] ?? ''}${d['scope_item_code_to'] ?? ''}'.isEmpty
              ? (e ? 'All' : 'ทั้งหมด')
              : '${d['scope_item_code_from'] ?? ''} - ${d['scope_item_code_to'] ?? ''}'),
          kv(e ? 'Zero balances' : 'ยอด 0', d['scope_include_zero'] == true ? (e ? 'Included' : 'รวม') : (e ? 'Excluded' : 'ไม่รวม')),
          kv(e ? 'Negative balances' : 'ยอดติดลบ', d['scope_include_negative'] != false ? (e ? 'Included' : 'รวม') : (e ? 'Excluded' : 'ไม่รวม')),
        ]),
      ),
    ]);
  }

  Widget _tree(bool e) {
    final nodes = scLocTree(scList(_d!['locations']), _lines, e);
    return kCard(
      title: e ? 'Location tree' : 'ผังตรวจนับ',
      count: e ? 'location > counted lines (sub-locations included)' : 'ตำแหน่ง > จำนวนที่นับแล้ว (รวมตำแหน่งย่อย)',
      child: nodes.isEmpty
          ? kNote(e ? 'No lines' : 'ไม่มีรายการ')
          : Column(children: [
              for (final n in nodes)
                Padding(
                  padding: EdgeInsets.only(left: 18.0 * n.depth, top: 3, bottom: 3),
                  child: Row(children: [
                    Expanded(
                      child: Text('${n.code}  ${n.name}', maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, fontWeight: n.depth == 0 ? FontWeight.w600 : null)),
                    ),
                    Text('${n.counted} / ${n.total}', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3, fontFeatures: [FontFeature.tabularFigures()])),
                    const SizedBox(width: 8),
                    ScBar(n.frac, width: 90),
                  ]),
                ),
            ]),
    );
  }

  Widget _linesCard(bool e) {
    final lines = _lines;
    const limit = 300;
    final shown = _linesExpanded ? lines : lines.take(limit).toList();
    final draft = _d!['status'] == 'Draft';
    return kCard(
      title: e ? 'Lines' : 'รายการ',
      count: '${lines.length} ${e ? 'lines' : 'รายการ'}${draft ? (e ? ' · system qty is calculated when posted' : ' · ยอดระบบคำนวณเมื่อบันทึกใบ') : ''}',
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kTable(
          [
            const KCol("#", 1),
            KCol(e ? 'Item' : 'สินค้า', 7),
            KCol(e ? 'Location' : 'ตำแหน่ง', 2),
            KCol(e ? 'Lot / Serial' : 'ล็อต / Serial', 3),
            KCol(e ? 'Unit' : 'หน่วย', 2),
            KCol(e ? 'System' : 'ยอดระบบ', 2, num: true),
            KCol(e ? 'Counted' : 'ยอดนับ', 2, num: true),
            KCol(e ? 'Variance' : 'ผลต่าง', 2, num: true),
          ],
          [
            for (final l in shown)
              () {
                final c = l['counted_qty'];
                final v = c == null ? null : scNum(c) - scNum(l['system_qty']);
                return [
                  kCell('${l['line_no']}', mono: true),
                  Row(children: [
                    Flexible(child: kCell('${l['item_code']}  ${scItemName(l, e)}')),
                    if (l['is_added'] == true) ...[const SizedBox(width: 4), ImKit.chip(e ? 'found' : 'พบเพิ่ม', ImKit.goldSoft, ImKit.amber)],
                  ]),
                  kCell('${l['location_code'] ?? ''}'),
                  kCell(scLotSerial(l)),
                  kCell(scUomName(l, e)),
                  kCell(draft ? '' : scQty(l['system_qty']), mono: true),
                  kCell(scQty(c), mono: true),
                  kCell(v == null ? '' : scQty(v), mono: true, color: v == null ? null : scVarColor(v)),
                ];
              }(),
          ],
          minWidth: 900,
          empty: e ? 'No lines in this scope' : 'ไม่มีรายการในขอบเขตนี้',
        ),
        if (lines.length > limit && !_linesExpanded)
          Padding(
            padding: const EdgeInsets.all(10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: kGhost(e ? 'Show all ${lines.length} lines' : 'แสดงทั้งหมด ${lines.length} รายการ', Icons.unfold_more,
                  () => setState(() => _linesExpanded = true)),
            ),
          ),
      ]),
    );
  }

  Widget _laterDocs(bool e) {
    final ld = (_d!['later_docs'] as Map?) ?? const {};
    final rows = scList(ld['rows']);
    final total = (ld['total'] as num?)?.toInt() ?? 0;
    return kCard(
      title: e ? 'Documents after the count date' : 'เอกสารหลังวันตรวจนับ',
      count: e
          ? '$total · posted IM documents of this warehouse dated after the count date — they do not affect the variance (only the difference is adjusted)'
          : '$total ใบ · เอกสาร IM ของคลังนี้ที่ลงวันที่หลังวันตรวจนับ ไม่กระทบผลต่าง (ระบบปรับเฉพาะผลต่าง)',
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Date' : 'วันที่', 2), KCol(e ? 'Document no.' : 'เลขที่', 3), KCol(e ? 'Type' : 'ประเภท', 5), KCol(e ? 'Status' : 'สถานะ', 2)],
        [
          for (final r in rows)
            [
              kCell(scDmy(r['doc_date'])),
              kCell('${r['doc_no'] ?? ''}', mono: true),
              kCell('${r['doc_code']}  ${scName(r, 'doc_name_thai', 'doc_name_eng', e)}${r['is_transfer_in'] == true ? (e ? ' (transfer in)' : ' (โอนเข้า)') : ''}'),
              kCell('${r['status']}'),
            ],
        ],
        minWidth: 560,
        empty: e ? 'None' : 'ไม่มี',
      ),
    );
  }

  Widget _overlaps(bool e) {
    final rows = scList(_d!['overlaps']);
    return kCard(
      title: e ? 'Overlapping count sheets' : 'ใบตรวจนับอื่นที่ทับซ้อน',
      count: e ? 'open sheets of this warehouse with the same item and location' : 'ใบที่ยังไม่ปิดของคลังเดียวกันที่มีสินค้า+ตำแหน่งเดียวกัน',
      padding: EdgeInsets.zero,
      child: rows.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                const Icon(Icons.check_circle, size: 16, color: ImKit.ok),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(e ? 'No overlapping sheet. A sheet with overlaps cannot be posted until the other is closed or voided.'
                      : 'ไม่มีใบที่ทับซ้อน — ถ้ามี จะบันทึกใบไม่ได้จนกว่าจะปิดหรือยกเลิกใบเดิม', style: const TextStyle(fontSize: 12.5)),
                ),
              ]),
            )
          : kTable(
              [KCol(e ? 'Count no.' : 'เลขที่', 3), KCol(e ? 'Date' : 'วันที่', 2), KCol(e ? 'Status' : 'สถานะ', 3), KCol(e ? 'Same lines' : 'รายการที่ซ้ำ', 2, num: true)],
              [
                for (final r in rows)
                  [kCell('${r['count_no']}', mono: true, color: ImKit.red), kCell(scDmy(r['count_date'])), scStatusChip('${r['status']}', e), kCell('${r['lines']}', mono: true)],
              ],
              minWidth: 480,
            ),
    );
  }

  Widget _detail(bool e) {
    if (_mode == _Mode.none) return kPlaceholder(Icons.fact_check_outlined, e ? 'Select a count sheet or add a new one' : 'เลือกใบตรวจนับ หรือกด "เพิ่มใบตรวจนับ"');
    final canEdit = MenuScope.of(context)?.canEdit ?? true;
    final canDelete = MenuScope.of(context)?.canDelete ?? true;
    if (_mode == _Mode.add || _mode == _Mode.edit) {
      return kPage(
        header: kHeaderBar(
          code: _mode == _Mode.edit ? '${_d?['count_no'] ?? ''}' : null,
          title: _mode == _Mode.add ? (e ? 'New count sheet' : 'เพิ่มใบตรวจนับ') : (e ? 'Edit draft' : 'แก้ไขร่าง'),
          badges: [kEditingBadge()],
          acts: kStdActs(saving: _busy, onClose: () {}, onCancel: _cancelEdit, onSave: _save),
          busy: _busy,
        ),
        sections: [(0, e ? 'Count sheet' : 'ข้อมูลใบ', _form(e))],
      );
    }
    final d = _d;
    if (d == null) return const Center(child: CircularProgressIndicator());
    final s = '${d['status']}';
    final ink = kInk;
    final rb = ImDocBlock.fromJson(d['reverse_block']);
    final vb = ImDocBlock.fromJson(d['void_block']);
    final hist = DocReverseLog.listFromJson(d['reverse_history']);
    final overlaps = scList(d['overlaps']);
    final acts = <DocBarAction>[
      if (s == 'Draft' && canDelete) DocBarAction(e ? 'Delete' : 'ลบ', _busy ? null : _delete, fg: ImKit.red),
      if (s == 'Draft' && canEdit) DocBarAction(e ? 'Reload lines' : 'โหลดผังใหม่', _busy ? null : _resync, fg: ink),
      if (s == 'Draft' && canEdit) DocBarAction(e ? 'Edit' : 'แก้ไข', _busy ? null : _startEdit, fg: ink),
      if (s == 'Draft' && canEdit)
        DocBarAction(e ? 'Post count sheet' : 'บันทึกใบตรวจนับ', _busy || overlaps.isNotEmpty ? null : _post,
            fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true,
            tooltip: overlaps.isNotEmpty ? (e ? 'Overlapping open count sheet' : 'มีใบตรวจนับที่ทับซ้อน') : null),
      if (s == 'Posted' && canEdit)
        DocBarAction(e ? 'Reverse to draft' : 'ถอยเป็นร่าง', _busy || rb != null ? null : _reverse, fg: Colors.orange[800]!, tooltip: rb?.text(e)),
      if (s == 'Posted' && canDelete) DocBarAction(e ? 'Void' : 'ยกเลิก', _busy || vb != null ? null : _void, fg: ImKit.red, tooltip: vb?.text(e)),
      if (s == 'Posted' || s == 'Submitted' || s == 'Approved')
        DocBarAction(e ? 'Results & approval' : 'สรุปผลและอนุมัติ',
            () => ImKit.openMenu(context, 'ImStockCountSummaryScreen', 'สรุปผลและอนุมัติการตรวจนับ', 'Count results & approval', e), fg: ink),
    ];
    return kPage(
      header: kHeaderBar(code: '${d['count_no']}', title: scWhName(d, e), badges: [scStatusChip(s, e)], acts: acts, busy: _busy),
      top: _kpis(e),
      sections: [
        (0, e ? 'Steps' : 'ขั้นตอน', kCard(title: e ? 'Steps' : 'ขั้นตอน', count: e ? 'date and user of each step' : 'วันที่และผู้ทำของแต่ละขั้น', child: ScSteps(scStepsOf(d, e)))),
        (1, e ? 'Count sheet' : 'ข้อมูลใบ', _info(e)),
        (2, e ? 'Location tree' : 'ผังตรวจนับ', _tree(e)),
        (3, e ? 'Lines' : 'รายการ', _linesCard(e)),
        if (['Draft', 'Posted', 'Submitted', 'Approved'].contains(s)) (4, e ? 'After count date' : 'เอกสารหลังวันตรวจนับ', _laterDocs(e)),
        if (['Draft', 'Posted', 'Submitted', 'Approved'].contains(s)) (5, e ? 'Overlaps' : 'ใบทับซ้อน', _overlaps(e)),
        if (hist.isNotEmpty)
          (6, e ? 'Reverse history' : 'ประวัติถอย/ยกเลิก',
              DocReverseHistoryPanel(history: hist, isDeleted: s == 'Deleted', isEnglish: e, margin: EdgeInsets.zero)),
      ],
    );
  }

  Widget _list(bool e) {
    final shown = _shown;
    int cnt(String s) => _all.where((r) => r['status'] == s).length;
    Widget chip(String s) => ImMasterFilterChip(
          label: '${scStatusName(s, e)} ${s == 'Deleted' ? '' : cnt(s)}'.trim(),
          on: _statuses.contains(s),
          onTap: () {
            setState(() {
              if (s == 'Deleted') {
                final on = _statuses.contains('Deleted');
                _statuses
                  ..clear()
                  ..addAll(on ? const ['Draft', 'Posted', 'Submitted', 'Approved'] : const ['Deleted']);
              } else {
                _statuses.remove('Deleted');
                _statuses.contains(s) ? _statuses.remove(s) : _statuses.add(s);
              }
            });
            if (s == 'Deleted' || _all.any((r) => r['status'] == 'Deleted')) _load();
          },
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search number / warehouse / description' : 'ค้นหาเลขที่ / คลัง / คำอธิบาย',
        onSearch: (_) => setState(() {}),
        filters: [for (final s in ['Draft', 'Posted', 'Submitted', 'Approved', 'Closed', 'Void', 'Deleted']) chip(s)],
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} sheets' : '${shown.length} ใบ'),
      ),
      Expanded(
        child: ListView(children: [
          for (final r in shown)
            ScCountCard(row: r, selected: r['id'] == _selId && _mode != _Mode.add, isEnglish: e, onTap: () async {
              if ((_mode == _Mode.add || _mode == _Mode.edit) && !await confirmDiscardChanges(context, e)) return;
              _open(r['id'] as int);
            }),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final canAdd = MenuScope.of(context)?.canCreate ?? true;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 320,
      barActions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: () {
          _load();
          if (_mode == _Mode.view) _reload();
        }),
        if (canAdd) ImKit.barButton(context, e ? 'Add count sheet' : 'เพิ่มใบตรวจนับ', Icons.add, () async {
          if ((_mode == _Mode.add || _mode == _Mode.edit) && !await confirmDiscardChanges(context, e)) return;
          _startAdd();
        }, primary: true),
      ],
      list: _list(e),
      detail: _detail(e),
    );
  }
}
