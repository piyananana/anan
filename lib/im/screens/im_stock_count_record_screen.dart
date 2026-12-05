// lib/im/screens/im_stock_count_record_screen.dart — บันทึกผลตรวจนับ แบบ B (user 2026-12-03, IM ส่วนที่ 2 ข้อ 3, 4, 12, 13)
//   ซ้าย: เลือกใบตรวจนับ (กำลังนับ) + การ์ดตำแหน่งพร้อมความคืบหน้า กรองยังไม่ครบ/ครบแล้ว
//   ขวา: ช่องสแกนบาร์โค้ด/รหัสไปที่บรรทัด, กรองยังไม่นับ/นับแล้ว, ตารางกรอกยอดนับ (Enter ไปบรรทัดถัดไป, นับหลายหน่วย)
//        ต้นทุน/หน่วย (ตั้งต้นจากระบบ แก้ได้เฉพาะบรรทัดที่พบเพิ่มหรือยังไม่มีต้นทุน) + หมายเหตุต่อบรรทัด
//        + สินค้าที่พบเพิ่ม (ลบได้ก่อนส่งขออนุมัติ) + ใส่ 0 ให้ที่เหลือในตำแหน่ง — ไม่แสดงยอดระบบ (นับแบบไม่เห็นยอด)
//   บันทึกส่งเฉพาะช่องที่แก้ (เดิมบันทึกแล้วต้นทุน/หมายเหตุที่นำเข้าจาก Excel หาย) — Serial นับได้ 0 หรือ 1
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:provider/provider.dart';
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../models/im_item.dart';
import '../services/im_item_service.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_stock_count_kit.dart';

class ImStockCountRecordScreen extends StatefulWidget {
  const ImStockCountRecordScreen({super.key});

  @override
  State<ImStockCountRecordScreen> createState() => _State();
}

/// ค่าที่กำลังแก้ของบรรทัด — เทียบกับค่าเดิมเพื่อส่งเฉพาะช่องที่เปลี่ยน
class _Edit {
  final TextEditingController counted;
  final TextEditingController cost;
  final TextEditingController remark;
  final FocusNode focus = FocusNode();
  List<Map<String, dynamic>> uomCounts;
  final String oCounted, oCost, oRemark, oUom;
  _Edit(Map<String, dynamic> l)
      : counted = TextEditingController(text: scQty(l['counted_qty']).replaceAll(',', '')),
        cost = TextEditingController(text: l['unit_cost'] == null ? '' : scNum(l['unit_cost']).toStringAsFixed(2)),
        remark = TextEditingController(text: '${l['remark'] ?? ''}'),
        uomCounts = scList(l['uom_counts']),
        oCounted = scQty(l['counted_qty']).replaceAll(',', ''),
        oCost = l['unit_cost'] == null ? '' : scNum(l['unit_cost']).toStringAsFixed(2),
        oRemark = '${l['remark'] ?? ''}',
        oUom = _uomKey(scList(l['uom_counts']));

  static String _uomKey(List<Map<String, dynamic>> u) => u.map((x) => '${x['uom_id']}:${scNum(x['qty'])}').join('|');
  bool get countedDirty => counted.text.trim() != oCounted || _uomKey(uomCounts) != oUom;
  bool get costDirty => cost.text.trim() != oCost;
  bool get remarkDirty => remark.text.trim() != oRemark.trim();
  bool get dirty => countedDirty || costDirty || remarkDirty;
  void dispose() {
    counted.dispose();
    cost.dispose();
    remark.dispose();
    focus.dispose();
  }
}

class _State extends State<ImStockCountRecordScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;

  List<Map<String, dynamic>> _counts = [];
  int? _countId;
  Map<String, dynamic>? _d;
  final Map<int, _Edit> _edits = {};
  bool _loading = false, _busy = false;

  // ตำแหน่งที่เลือก: null = ทุกตำแหน่ง, 0 = ไม่ระบุตำแหน่ง
  int? _loc;
  bool _locAll = true;
  String _locFilter = 'open'; // open / done / all
  String _lineFilter = 'all'; // all / todo / done
  final _scan = TextEditingController();
  final _scanFocus = FocusNode();
  final _listCtrl = ScrollController();
  int? _flash;

  @override
  void initState() {
    super.initState();
    _loadCounts();
  }

  @override
  void dispose() {
    for (final x in _edits.values) {
      x.dispose();
    }
    _scan.dispose();
    _scanFocus.dispose();
    _listCtrl.dispose();
    super.dispose();
  }

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red : null));
  }

  Future<void> _loadCounts() async {
    try {
      final rows = await scFetchCounts(statuses: const ['Posted', 'Submitted', 'Approved']);
      if (!mounted) return;
      setState(() => _counts = rows);
      if (_countId == null) {
        final first = rows.where((r) => r['status'] == 'Posted').firstOrNull ?? rows.firstOrNull;
        if (first != null) _openCount(first['id'] as int);
      }
    } catch (err) {
      _snack('$err', error: true);
    }
  }

  Future<void> _openCount(int id, {bool keepLoc = false}) async {
    setState(() {
      _countId = id;
      _loading = true;
      if (!keepLoc) {
        _loc = null;
        _locAll = true;
      }
    });
    try {
      final d = scMap(await scApi('GET', 'im_stock_count/$id'));
      if (!mounted || _countId != id) return;
      _apply(d);
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _apply(Map<String, dynamic> d) {
    for (final x in _edits.values) {
      x.dispose();
    }
    _edits.clear();
    for (final l in scList(d['details'])) {
      _edits[l['id'] as int] = _Edit(l);
    }
    setState(() => _d = d);
  }

  bool get _editable => _d?['status'] == 'Posted' && (MenuScope.of(context)?.canEdit ?? true);
  List<Map<String, dynamic>> get _all => scList(_d?['details']);
  int get _dirtyCount => _edits.values.where((x) => x.dirty).length;

  bool _isCounted(Map<String, dynamic> l) {
    final x = _edits[l['id']];
    return x == null ? l['counted_qty'] != null : x.counted.text.trim().isNotEmpty;
  }

  List<Map<String, dynamic>> get _locLines => _locAll ? _all : _all.where((l) => ((l['location_id'] as int?) ?? 0) == (_loc ?? 0)).toList();

  List<Map<String, dynamic>> get _shownLines {
    final l = _locLines;
    if (_lineFilter == 'todo') return l.where((x) => !_isCounted(x)).toList();
    if (_lineFilter == 'done') return l.where(_isCounted).toList();
    return l;
  }

  // ── การกระทำ ──
  double? _parse(String s) {
    final t = s.trim().replaceAll(',', '');
    return t.isEmpty ? null : double.tryParse(t);
  }

  Future<bool> _save({bool quiet = false}) async {
    final e = _isEnglish;
    final payload = <Map<String, dynamic>>[];
    for (final en in _edits.entries) {
      final x = en.value;
      if (!x.dirty) continue;
      final m = <String, dynamic>{'id': en.key};
      if (x.countedDirty) {
        if (x.uomCounts.isNotEmpty) {
          m['uom_counts'] = [for (final u in x.uomCounts) {'uom_id': u['uom_id'], 'qty': scNum(u['qty'])}];
        } else {
          final v = _parse(x.counted.text);
          if (x.counted.text.trim().isNotEmpty && (v == null || v < 0)) {
            _snack(e ? 'Counted quantity must be a number ≥ 0' : 'ยอดนับต้องเป็นตัวเลขไม่ติดลบ', error: true);
            return false;
          }
          m['counted_qty'] = v;
          m['uom_counts'] = <Map<String, dynamic>>[];
        }
      }
      if (x.costDirty) {
        final v = _parse(x.cost.text);
        if (x.cost.text.trim().isNotEmpty && (v == null || v < 0)) {
          _snack(e ? 'Unit cost must be a number ≥ 0' : 'ต้นทุนต่อหน่วยต้องเป็นตัวเลขไม่ติดลบ', error: true);
          return false;
        }
        m['unit_cost'] = v;
      }
      if (x.remarkDirty) m['remark'] = x.remark.text.trim();
      payload.add(m);
    }
    if (payload.isEmpty) return true;
    setState(() => _busy = true);
    try {
      final d = scMap(await scApi('PUT', 'im_stock_count/$_countId/counts', body: {'lines': payload}));
      _apply(d);
      if (!quiet) _snack(e ? 'Saved ${payload.length} lines' : 'บันทึก ${payload.length} รายการแล้ว');
      _loadCountsQuiet();
      return true;
    } catch (err) {
      _snack('$err', error: true);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadCountsQuiet() async {
    try {
      final rows = await scFetchCounts(statuses: const ['Posted', 'Submitted', 'Approved']);
      if (mounted) setState(() => _counts = rows);
    } catch (_) {}
  }

  Future<bool> _guard() async {
    if (_dirtyCount == 0) return true;
    return confirmDiscardChanges(context, _isEnglish);
  }

  void _fillZero() {
    var n = 0;
    setState(() {
      for (final l in _locLines) {
        final x = _edits[l['id']];
        if (x != null && x.counted.text.trim().isEmpty) {
          x.counted.text = '0';
          x.uomCounts = [];
          n++;
        }
      }
    });
    _snack(_isEnglish ? 'Set 0 on $n lines — press Save' : 'ใส่ 0 ให้ $n รายการ — กดบันทึก');
  }

  void _onScan(String v) {
    final q = v.trim().toLowerCase();
    if (q.isEmpty) return;
    final lines = _locLines;
    bool hit(Map<String, dynamic> l) =>
        '${l['item_code']}'.toLowerCase() == q ||
        '${l['serial_no'] ?? ''}'.toLowerCase() == q ||
        (l['barcodes'] as List? ?? const []).any((b) => '$b'.toLowerCase() == q);
    var found = lines.where(hit).toList();
    if (found.isEmpty) {
      found = lines.where((l) => '${l['item_code']} ${scItemName(l, _isEnglish)} ${l['lot_no'] ?? ''}'.toLowerCase().contains(q)).toList();
    }
    if (found.isEmpty) {
      _snack(_isEnglish ? 'Not on this sheet/location — add it as a found item' : 'ไม่พบในใบ/ตำแหน่งนี้ — เพิ่มเป็นสินค้าที่พบเพิ่มได้', error: true);
      return;
    }
    final target = found.firstWhere((l) => !_isCounted(l), orElse: () => found.first);
    setState(() {
      _lineFilter = 'all';
      _flash = target['id'] as int;
    });
    final idx = _shownLines.indexWhere((l) => l['id'] == target['id']);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_listCtrl.hasClients && idx >= 0) {
        _listCtrl.animateTo((idx * 48.0).clamp(0, _listCtrl.position.maxScrollExtent), duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
      _edits[target['id']]?.focus.requestFocus();
      _edits[target['id']]?.counted.selection = TextSelection(baseOffset: 0, extentOffset: _edits[target['id']]!.counted.text.length);
    });
    _scan.clear();
  }

  void _focusNext(int lineId) {
    final shown = _shownLines;
    final i = shown.indexWhere((l) => l['id'] == lineId);
    if (i < 0 || i + 1 >= shown.length) {
      _scanFocus.requestFocus();
      return;
    }
    final next = _edits[shown[i + 1]['id']];
    next?.focus.requestFocus();
    next?.counted.selection = TextSelection(baseOffset: 0, extentOffset: next.counted.text.length);
  }

  Future<void> _export() async {
    final e = _isEnglish;
    try {
      await scDownload('im_stock_count/$_countId/export', {
        if (!_locAll && (_loc ?? 0) > 0) 'location_id': '$_loc',
        if (e) 'lang': 'en',
      }, 'stock_count_${_d?['count_no'] ?? _countId}.xlsx');
    } catch (err) {
      _snack('$err', error: true);
    }
  }

  Future<void> _import() async {
    final e = _isEnglish;
    if (!await _save(quiet: true)) return;
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx'], withData: true);
    final f = picked?.files.firstOrNull;
    if (f?.bytes == null) return;
    setState(() => _busy = true);
    try {
      final req = http.MultipartRequest('POST', Uri.parse('${AppConfig.apiIm}/im_stock_count/$_countId/import/validate'))
        ..headers.addAll(await AuthService().getAuthHeader())
        ..files.add(http.MultipartFile.fromBytes('file', f!.bytes!,
            filename: f.name, contentType: MediaType.parse('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')));
      final res = await http.Response.fromStream(await req.send());
      final v = json.decode(res.body);
      if (res.statusCode != 200) throw ScError('${v['message']}');
      final errors = scList(v['errors']);
      final rows = scList(v['rows']);
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(e ? 'Import check' : 'ผลการตรวจไฟล์'),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e ? 'Valid rows: ${rows.length} · Errors: ${errors.length}' : 'แถวที่ถูกต้อง ${rows.length} · ผิดพลาด ${errors.length}'),
              if (errors.isNotEmpty) ...[
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ListView(shrinkWrap: true, children: [
                    for (final x in errors)
                      Text('${e ? 'Row' : 'แถว'} ${x['row']}: ${x['message']}', style: const TextStyle(fontSize: 12, color: ImKit.red)),
                  ]),
                ),
              ],
              const SizedBox(height: 8),
              Text(e ? 'Unit costs that came from the system are not changed.' : 'ต้นทุนที่มาจากระบบจะไม่ถูกแก้', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            ElevatedButton(onPressed: rows.isEmpty ? null : () => Navigator.pop(ctx, true), child: Text(e ? 'Import valid rows' : 'นำเข้าแถวที่ถูกต้อง')),
          ],
        ),
      );
      if (ok != true) return;
      final d = scMap(await scApi('POST', 'im_stock_count/$_countId/import/confirm', body: {'rows': rows}));
      _apply(d);
      _snack(e ? 'Imported ${rows.length} rows' : 'นำเข้า ${rows.length} รายการแล้ว');
      _loadCountsQuiet();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAdded(Map<String, dynamic> l) async {
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Remove found item' : 'ลบสินค้าที่พบเพิ่ม'),
        content: Text('${l['item_code']}  ${scItemName(l, e)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Remove' : 'ลบ')),
        ],
      ),
    );
    if (ok != true) return;
    if (!await _save(quiet: true)) return;
    setState(() => _busy = true);
    try {
      _apply(scMap(await scApi('DELETE', 'im_stock_count/$_countId/lines/${l['id']}')));
      _loadCountsQuiet();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addFound() async {
    final e = _isEnglish;
    if (!await _save(quiet: true)) return;
    if (!mounted) return;
    final bins = scList(_d?['locations']).where((l) => l['location_type'] == 'BIN' && l['is_active'] != false).toList();
    final r = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => _FoundItemDialog(isEnglish: e, bins: bins, initialLoc: !_locAll && (_loc ?? 0) > 0 ? _loc : null),
    );
    if (r == null) return;
    setState(() => _busy = true);
    try {
      final d = scMap(await scApi('POST', 'im_stock_count/$_countId/lines', body: r));
      _apply(d);
      final added = scList(d['details']).where((l) => l['id'] == d['added_line_id']).firstOrNull;
      if (added != null) {
        setState(() {
          _locAll = false;
          _loc = (added['location_id'] as int?) ?? 0;
          _flash = added['id'] as int;
        });
      }
      _snack(e ? 'Found item added' : 'เพิ่มสินค้าที่พบเพิ่มแล้ว');
      _loadCountsQuiet();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // นับหลายหน่วย: จำนวนแยกตามหน่วยที่ใช้ตรวจนับได้ แล้วรวมเป็นหน่วยหลัก (backend คำนวณซ้ำตอนบันทึก)
  Future<void> _editUoms(Map<String, dynamic> l) async {
    final e = _isEnglish;
    final x = _edits[l['id']]!;
    ImItemUoms u;
    try {
      u = await ImItemService().fetchItemUoms(l['item_id'] as int, purpose: 'COUNT');
    } catch (err) {
      _snack('$err', error: true);
      return;
    }
    if (!mounted) return;
    final units = [...u.units]..sort((a, b) => b.factor.compareTo(a.factor));
    final base = units.where((o) => o.isBase).firstOrNull;
    final dp = (base?.decimalPlaces ?? 6).clamp(0, 6);
    final ctrls = {
      for (final o in units)
        o.uomId: TextEditingController(
            text: x.uomCounts.where((c) => c['uom_id'] == o.uomId).map((c) => scQty(c['qty']).replaceAll(',', '')).firstOrNull ??
                (x.uomCounts.isEmpty && o.isBase ? x.counted.text.trim() : '')),
    };
    double total() {
      var t = 0.0;
      for (final o in units) {
        t += (_parse(ctrls[o.uomId]!.text) ?? 0) * o.factor;
      }
      return double.parse(t.toStringAsFixed(dp));
    }

    final result = await showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${e ? 'Count in several units' : 'นับหลายหน่วย'} — ${l['item_code']}'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final o in units)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    controller: ctrls[o.uomId],
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setD(() {}),
                    decoration: InputDecoration(
                      labelText: o.isBase
                          ? '${o.displayName(e)} (${o.uomCode})'
                          : '${o.displayName(e)} (${o.uomCode}) = ${scQty(o.factor)} ${base?.displayName(e) ?? ''}',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              const Divider(),
              Align(
                alignment: Alignment.centerRight,
                child: Text('${e ? 'Total' : 'รวม'}: ${scQty(total())} ${base?.displayName(e) ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, [
                for (final o in units)
                  if ((_parse(ctrls[o.uomId]!.text) ?? 0) > 0)
                    {
                      'uom_id': o.uomId,
                      'uom_code': o.uomCode,
                      'uom_name_th': o.uomNameTh,
                      'uom_name_en': o.uomNameEn,
                      'qty': _parse(ctrls[o.uomId]!.text),
                      'conversion_factor': o.factor,
                      'is_base': o.isBase,
                    },
              ]),
              child: Text(e ? 'OK' : 'ตกลง'),
            ),
          ],
        ),
      ),
    );
    for (final c in ctrls.values) {
      c.dispose();
    }
    if (result == null || !mounted) return;
    setState(() {
      if (result.isEmpty) {
        x.uomCounts = [];
        x.counted.text = '';
      } else if (result.length == 1 && result.first['is_base'] == true) {
        x.uomCounts = [];
        x.counted.text = scQty(result.first['qty']).replaceAll(',', '');
      } else {
        x.uomCounts = result;
        var t = 0.0;
        for (final c in result) {
          t += scNum(c['qty']) * scNum(c['conversion_factor']);
        }
        x.counted.text = scQty(double.parse(t.toStringAsFixed(dp))).replaceAll(',', '');
      }
    });
  }

  // ── ส่วนแสดงผล ──
  Widget _countPicker(bool e) {
    final ink = ScreenTheme.of(context).ink;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
      child: DropdownButtonFormField<int>(
        value: _counts.any((r) => r['id'] == _countId) ? _countId : null,
        isExpanded: true,
        isDense: true,
        decoration: InputDecoration(
          labelText: e ? 'Count sheet' : 'ใบตรวจนับ',
          filled: true,
          fillColor: Colors.white,
          isDense: true,
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
        items: [
          for (final r in _counts)
            DropdownMenuItem(
              value: r['id'] as int,
              child: Text('${r['count_no']} · ${r['warehouse_code']} · ${scStatusName('${r['status']}', e)}',
                  overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: r['status'] == 'Posted' ? ink : ImKit.ink2)),
            ),
        ],
        onChanged: (v) async {
          if (v == null || v == _countId) return;
          if (!await _guard()) return;
          _openCount(v);
        },
      ),
    );
  }

  Widget _list(bool e) {
    final nodes = <int, (String, String, int, int, int?)>{}; // loc → (code, name, total, counted, sort)
    final locs = {for (final l in scList(_d?['locations'])) l['id'] as int: l};
    for (final l in _all) {
      final k = (l['location_id'] as int?) ?? 0;
      final c = nodes[k];
      final loc = locs[k];
      nodes[k] = (
        c?.$1 ?? (k == 0 ? '-' : '${l['location_code'] ?? loc?['location_code'] ?? k}'),
        c?.$2 ?? (k == 0 ? (e ? '(no location)' : '(ไม่ระบุตำแหน่ง)') : (loc == null ? '' : scName(loc, 'location_name', 'location_name_en', e))),
        (c?.$3 ?? 0) + 1,
        (c?.$4 ?? 0) + (_isCounted(l) ? 1 : 0),
        loc?['sort_order'] as int?,
      );
    }
    final keys = nodes.keys.toList()
      ..sort((a, b) {
        final x = nodes[a]!, y = nodes[b]!;
        final s = (x.$5 ?? 1 << 30).compareTo(y.$5 ?? 1 << 30);
        return s != 0 ? s : x.$1.compareTo(y.$1);
      });
    final open = keys.where((k) => nodes[k]!.$4 < nodes[k]!.$3).length;
    final done = keys.length - open;
    final shown = keys.where((k) => _locFilter == 'all' || (_locFilter == 'open') == (nodes[k]!.$4 < nodes[k]!.$3)).toList();
    final total = _all.length, counted = _all.where(_isCounted).length;

    Widget card(String code, String name, int t, int c, bool sel, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: sel ? ImKit.gold : Colors.transparent, width: sel ? 1.5 : 1),
                  boxShadow: sel ? [BoxShadow(color: ImKit.gold.withOpacity(0.25), spreadRadius: 2)] : null,
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(code, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                    Text('$c/$t', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2, fontFeatures: [FontFeature.tabularFigures()])),
                  ]),
                  if (name.isNotEmpty) Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
                  const SizedBox(height: 4),
                  ScBar(t == 0 ? 0 : c / t),
                ]),
              ),
            ),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _countPicker(e),
      if (_d != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            ImMasterFilterChip(label: e ? 'Not complete $open' : 'ยังไม่ครบ $open', on: _locFilter == 'open', onTap: () => setState(() => _locFilter = 'open')),
            ImMasterFilterChip(label: e ? 'Complete $done' : 'ครบแล้ว $done', on: _locFilter == 'done', onTap: () => setState(() => _locFilter = 'done')),
            ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _locFilter == 'all', onTap: () => setState(() => _locFilter = 'all')),
          ]),
        ),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                if (_d != null)
                  card(e ? 'All locations' : 'ทุกตำแหน่ง', scWhName(_d!, e), total, counted, _locAll, () => setState(() {
                        _locAll = true;
                        _loc = null;
                      })),
                for (final k in shown)
                  card(nodes[k]!.$1, nodes[k]!.$2, nodes[k]!.$3, nodes[k]!.$4, !_locAll && (_loc ?? 0) == k, () => setState(() {
                        _locAll = false;
                        _loc = k;
                        _lineFilter = 'all';
                      })),
              ]),
      ),
    ]);
  }

  Widget _numField(TextEditingController c, {bool readOnly = false, FocusNode? focus, VoidCallback? onSubmit, bool error = false, double width = 96}) => SizedBox(
        width: width,
        height: 34,
        child: TextField(
          controller: c,
          focusNode: focus,
          readOnly: readOnly,
          textAlign: TextAlign.right,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
          style: const TextStyle(fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()]),
          textInputAction: TextInputAction.next,
          onSubmitted: onSubmit == null ? null : (_) => onSubmit(),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: readOnly ? ImKit.ro : (error ? ImKit.redSoft : Colors.white),
            contentPadding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(5), borderSide: BorderSide(color: error ? ImKit.red : const Color(0xFFC9D1CC))),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(5), borderSide: BorderSide(color: error ? ImKit.red : const Color(0xFFC9D1CC))),
          ),
        ),
      );

  Widget _row(Map<String, dynamic> l, int i, bool e) {
    final x = _edits[l['id']]!;
    final ed = _editable;
    final serial = '${l['serial_no'] ?? ''}'.isNotEmpty;
    final v = _parse(x.counted.text);
    final bad = x.counted.text.trim().isNotEmpty && (v == null || v < 0 || (serial && v != 0 && v != 1));
    final costLocked = l['cost_from_system'] == true;
    final hasUnits = (l['count_units'] as List? ?? const []).isNotEmpty;
    final added = l['is_added'] == true;
    final flash = _flash == l['id'];
    const cell = TextStyle(fontSize: 12.5);
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: flash ? ImKit.goldSoft : (added ? const Color(0xFFFFFBEA) : (x.dirty ? const Color(0xFFF2F8FF) : null)),
        border: const Border(bottom: BorderSide(color: Color(0xFFEEF1F4))),
      ),
      child: Row(children: [
        SizedBox(width: 34, child: Text('${i + 1}', style: const TextStyle(fontSize: 12, color: ImKit.ink3))),
        Expanded(
          flex: 6,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Text('${l['item_code']}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              if (added) ...[const SizedBox(width: 4), ImKit.chip(e ? 'found' : 'พบเพิ่ม', ImKit.goldSoft, ImKit.amber)],
              if (l['first_counted_qty'] != null) ...[const SizedBox(width: 4), ImKit.chip(e ? 'recount' : 'นับซ้ำ', ImKit.purSoft, ImKit.pur)],
            ]),
            Text(scItemName(l, e), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
          ]),
        ),
        const SizedBox(width: 8),
        SizedBox(width: 70, child: Text('${l['location_code'] ?? ''}', style: cell, overflow: TextOverflow.ellipsis)),
        SizedBox(width: 110, child: Text(scLotSerial(l), style: cell, overflow: TextOverflow.ellipsis)),
        SizedBox(width: 60, child: Text(scUomName(l, e), style: cell, overflow: TextOverflow.ellipsis)),
        SizedBox(
          width: 150,
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              if (hasUnits && ed && !serial)
                IconButton(
                  icon: Icon(Icons.calculate_outlined, size: 18, color: x.uomCounts.isNotEmpty ? ImKit.ok : ImKit.ink3),
                  tooltip: e ? 'Count in several units' : 'นับหลายหน่วย',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _editUoms(l),
                ),
              _numField(x.counted, readOnly: !ed || x.uomCounts.isNotEmpty, focus: x.focus, error: bad, onSubmit: () => _focusNext(l['id'] as int)),
            ]),
            if (x.uomCounts.isNotEmpty)
              Text(x.uomCounts.map((u) => '${scQty(u['qty'])} ${scUomName(u, e)}').join(' + '),
                  style: const TextStyle(fontSize: 10.5, color: ImKit.ink3), overflow: TextOverflow.ellipsis),
            if (l['first_counted_qty'] != null)
              Text('${e ? '1st count' : 'นับครั้งแรก'} ${scQty(l['first_counted_qty'])}', style: const TextStyle(fontSize: 10.5, color: ImKit.pur)),
          ]),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: costLocked ? (e ? 'From system cost' : 'ต้นทุนจากระบบ') : (e ? 'Enter the unit cost' : 'กรอกต้นทุนต่อหน่วย'),
          child: _numField(x.cost, readOnly: !ed || costLocked, width: 100),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: SizedBox(
            height: 34,
            child: TextField(
              controller: x.remark,
              readOnly: !ed,
              style: const TextStyle(fontSize: 12.5),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: ed ? Colors.white : ImKit.ro,
                contentPadding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(5)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 96,
          child: Text(
            [if ('${l['counted_by'] ?? ''}'.isNotEmpty) '${l['counted_by']}', if (l['counted_at'] != null) scDmy(l['counted_at']).substring(0, 5)].join(' '),
            style: const TextStyle(fontSize: 11.5, color: ImKit.ink3),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        SizedBox(
          width: 32,
          child: added && ed
              ? IconButton(
                  icon: const Icon(Icons.delete_outline, size: 18, color: ImKit.red),
                  tooltip: e ? 'Remove found item' : 'ลบสินค้าที่พบเพิ่ม',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _deleteAdded(l))
              : null,
        ),
      ]),
    );
  }

  Widget _detail(bool e) {
    final d = _d;
    if (d == null) {
      return ImListToggle.placeholder(context, Icons.edit_note, _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? 'No count sheet in counting status' : 'ไม่มีใบตรวจนับที่กำลังนับ'));
    }
    final ed = _editable;
    final locLines = _locLines;
    final counted = locLines.where(_isCounted).length;
    final shown = _shownLines;
    final dirty = _dirtyCount;
    final th = ScreenTheme.of(context);
    final title = _locAll
        ? (e ? 'All locations' : 'ทุกตำแหน่ง')
        : (_loc ?? 0) == 0
            ? (e ? '(no location)' : '(ไม่ระบุตำแหน่ง)')
            : '${e ? 'Location' : 'ตำแหน่ง'} ${locLines.firstOrNull?['location_code'] ?? ''}';
    const head = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Builder: หาปุ่มย่อ/ขยายจากตำแหน่งใต้ ImMasterShell (context ของ State อยู่เหนือ ImListToggle)
      Builder(builder: (ctx) {
        final toggle = ImListToggle.button(ctx, onHeader: true);
        return Container(
        color: th.strip,
        padding: EdgeInsets.fromLTRB(toggle != null ? 4 : 14, 6, 14, 6),
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(children: [
          if (toggle != null) toggle,
          Expanded(
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
              Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
              Text(
                  '${e ? 'counted' : 'นับแล้ว'} $counted / ${locLines.length}${dirty > 0 ? (e ? ' · $dirty unsaved' : ' · ยังไม่บันทึก $dirty รายการ') : ''}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
              if (!ed) ImKit.chip(e ? 'Read-only — ${scStatusName('${d['status']}', e)}' : 'ดูอย่างเดียว — ${scStatusName('${d['status']}', e)}', ImKit.goldSoft, ImKit.amber),
            ]),
          ),
          buildDocBarActions(context, [
            if (ed) DocBarAction(e ? '+ Found item' : '+ สินค้าที่พบเพิ่ม', _busy ? null : _addFound, fg: th.ink),
            if (ed) DocBarAction(e ? 'Fill 0 for the rest' : 'ใส่ 0 ให้ที่เหลือ', _busy || counted == locLines.length ? null : _fillZero, fg: th.ink),
            if (ed)
              DocBarAction(_busy ? (e ? 'Saving...' : 'กำลังบันทึก...') : (e ? 'Save' : 'บันทึก'), _busy || dirty == 0 ? null : () => _save(),
                  fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
          ], busy: _busy, isEnglish: e),
        ]),
      );
      }),
      Container(
        color: ImKit.pageBg,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        child: Row(children: [
          Expanded(
            child: SizedBox(
              height: 36,
              child: TextField(
                controller: _scan,
                focusNode: _scanFocus,
                style: const TextStyle(fontSize: 13),
                onSubmitted: (v) {
                  _onScan(v);
                },
                decoration: InputDecoration(
                  hintText: e ? 'Scan barcode / type item code or serial to jump to the line' : 'สแกนบาร์โค้ด / พิมพ์รหัสสินค้าหรือ Serial เพื่อไปที่บรรทัด',
                  prefixIcon: const Icon(Icons.qr_code_scanner, size: 18),
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _lineFilter == 'all', onTap: () => setState(() => _lineFilter = 'all')),
          const SizedBox(width: 4),
          ImMasterFilterChip(label: e ? 'Not counted' : 'ยังไม่นับ', on: _lineFilter == 'todo', onTap: () => setState(() => _lineFilter = 'todo')),
          const SizedBox(width: 4),
          ImMasterFilterChip(label: e ? 'Counted' : 'นับแล้ว', on: _lineFilter == 'done', onTap: () => setState(() => _lineFilter = 'done')),
        ]),
      ),
      Expanded(
        child: Container(
          color: ImKit.pageBg,
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
            child: LayoutBuilder(builder: (c, cons) {
              final w = cons.maxWidth < 1100 ? 1100.0 : cons.maxWidth;
              final table = SizedBox(
                width: w,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: const BoxDecoration(color: Color(0xFFF6F8FA), border: Border(bottom: BorderSide(color: Color(0xFFDDE3EA)))),
                    child: Row(children: [
                      const SizedBox(width: 34, child: Text('#', style: head)),
                      Expanded(flex: 6, child: Text(e ? 'Item' : 'รหัส / ชื่อสินค้า', style: head)),
                      const SizedBox(width: 8),
                      SizedBox(width: 70, child: Text(e ? 'Location' : 'ตำแหน่ง', style: head)),
                      SizedBox(width: 110, child: Text(e ? 'Lot / Serial' : 'ล็อต / Serial', style: head)),
                      SizedBox(width: 60, child: Text(e ? 'Unit' : 'หน่วย', style: head)),
                      SizedBox(width: 150, child: Text(e ? 'Counted' : 'ยอดตรวจนับ', style: head, textAlign: TextAlign.right)),
                      const SizedBox(width: 8),
                      SizedBox(width: 100, child: Text(e ? 'Unit cost' : 'ต้นทุน/หน่วย', style: head, textAlign: TextAlign.right)),
                      const SizedBox(width: 8),
                      Expanded(flex: 3, child: Text(e ? 'Remark' : 'หมายเหตุ', style: head)),
                      const SizedBox(width: 8),
                      SizedBox(width: 96, child: Text(e ? 'Counted by' : 'ผู้นับ', style: head)),
                      const SizedBox(width: 32),
                    ]),
                  ),
                  Expanded(
                    child: shown.isEmpty
                        ? Center(child: Text(e ? 'No lines' : 'ไม่มีรายการ', style: const TextStyle(color: ImKit.ink3)))
                        : ListView.builder(
                            controller: _listCtrl,
                            itemCount: shown.length,

                            itemBuilder: (c, i) => _row(shown[i], i, e),
                          ),
                  ),
                ]),
              );
              return cons.maxWidth < 1100 ? ImHScroll(width: w, child: SizedBox(height: cons.maxHeight - 12, child: table)) : table;
            }),
          ),
        ),
      ),
      Container(
        color: ImKit.pageBg,
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: Text(
          e
              ? 'Unit cost defaults from the system cost (latest FIFO layer for FIFO) and can be edited only on found items or lines without a cost · serial items: one line per serial, count 0 or 1 · system quantity is hidden (blind count) · Enter goes to the next line'
              : 'ต้นทุน/หน่วย ตั้งต้นจากต้นทุนของระบบ (FIFO ใช้ชั้นต้นทุนล่าสุด) แก้ได้เฉพาะบรรทัดที่พบเพิ่มหรือยังไม่มีต้นทุน · สินค้า Serial แยกบรรทัดละ 1 เลข นับได้ 0 หรือ 1 · ไม่แสดงยอดในระบบ (นับแบบไม่เห็นยอด) · Enter ไปบรรทัดถัดไป',
          style: const TextStyle(fontSize: 11.5, color: ImKit.ink3),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final has = _d != null;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 280,
      barActions: [
        IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: e ? 'Refresh' : 'รีเฟรช',
            onPressed: () async {
              if (!await _guard()) return;
              _loadCounts();
              if (_countId != null) _openCount(_countId!, keepLoc: true);
            }),
        if (has) ImKit.barButton(context, e ? 'Export Excel' : 'ส่งออก Excel', Icons.file_download_outlined, _export),
        if (has && _editable) ImKit.barButton(context, e ? 'Import Excel' : 'นำเข้า Excel', Icons.file_upload_outlined, _import),
      ],
      list: _list(e),
      detail: _detail(e),
    );
  }
}

/// สินค้าที่พบเพิ่ม: ค้นหาสินค้า + ตำแหน่ง + ล็อต/Serial + ยอดนับ + ต้นทุน + หมายเหตุ
class _FoundItemDialog extends StatefulWidget {
  final bool isEnglish;
  final List<Map<String, dynamic>> bins;
  final int? initialLoc;
  const _FoundItemDialog({required this.isEnglish, required this.bins, this.initialLoc});

  @override
  State<_FoundItemDialog> createState() => _FoundItemDialogState();
}

class _FoundItemDialogState extends State<_FoundItemDialog> {
  final _q = TextEditingController();
  final _lot = TextEditingController();
  final _serial = TextEditingController();
  final _qty = TextEditingController();
  final _cost = TextEditingController();
  final _remark = TextEditingController();
  List<ImItem> _found = [];
  ImItem? _item;
  int? _loc;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _loc = widget.initialLoc;
  }

  @override
  void dispose() {
    for (final c in [_q, _lot, _serial, _qty, _cost, _remark]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _search() async {
    setState(() => _searching = true);
    try {
      final l = await ImItemService().fetchRows(keyword: _q.text.trim());
      if (mounted) setState(() => _found = l.where((i) => i.itemType == 'STOCK').take(50).toList());
    } catch (_) {
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final it = _item;
    final serial = it?.costingMethod == 'SPECIFIC';
    InputDecoration dec(String l) => InputDecoration(labelText: l, isDense: true, border: const OutlineInputBorder());
    return AlertDialog(
      title: Text(e ? 'Add found item' : 'เพิ่มสินค้าที่พบเพิ่ม'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (it == null) ...[
              TextField(
                controller: _q,
                autofocus: true,
                decoration: dec(e ? 'Search item code / name / barcode' : 'ค้นหารหัส / ชื่อ / บาร์โค้ด').copyWith(
                    suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _search)),
                onSubmitted: (_) => _search(),
              ),
              const SizedBox(height: 8),
              if (_searching) const LinearProgressIndicator(),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView(shrinkWrap: true, children: [
                  for (final i in _found)
                    ListTile(
                      dense: true,
                      title: Text('${i.itemCode}  ${e && (i.itemNameEn ?? '').isNotEmpty ? i.itemNameEn : i.itemNameTh}'),
                      subtitle: Text(imCostingLabel(i.costingMethod, e)),
                      onTap: () => setState(() => _item = i),
                    ),
                ]),
              ),
            ] else ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${it.itemCode}  ${e && (it.itemNameEn ?? '').isNotEmpty ? it.itemNameEn : it.itemNameTh}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(imCostingLabel(it.costingMethod, e)),
                trailing: TextButton(onPressed: () => setState(() => _item = null), child: Text(e ? 'Change' : 'เปลี่ยน')),
              ),
              DropdownButtonFormField<int?>(
                value: _loc,
                isExpanded: true,
                decoration: dec(e ? 'Location' : 'ตำแหน่ง'),
                items: [
                  DropdownMenuItem<int?>(value: null, child: Text(e ? '(no location)' : '(ไม่ระบุตำแหน่ง)')),
                  for (final b in widget.bins)
                    DropdownMenuItem<int?>(value: b['id'] as int, child: Text('${b['location_code']}  ${scName(b, 'location_name', 'location_name_en', e)}')),
                ],
                onChanged: (v) => setState(() => _loc = v),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: TextField(controller: _lot, decoration: dec(e ? 'Lot' : 'ล็อต'))),
                if (serial) ...[const SizedBox(width: 8), Expanded(child: TextField(controller: _serial, decoration: dec('Serial No. *')))],
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _qty,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: dec('${e ? 'Counted qty' : 'ยอดนับ'}${serial ? ' (0/1)' : ''}'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _cost,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: dec(e ? 'Unit cost (blank = system cost)' : 'ต้นทุน/หน่วย (ว่าง = ต้นทุนระบบ)'),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              TextField(controller: _remark, decoration: dec(e ? 'Remark' : 'หมายเหตุ')),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(e ? 'Cancel' : 'ยกเลิก')),
        ElevatedButton(
          onPressed: it == null || (serial && _serial.text.trim().isEmpty)
              ? null
              : () => Navigator.pop(context, {
                    'item_id': it.id,
                    'location_id': _loc,
                    'lot_no': _lot.text.trim(),
                    'serial_no': _serial.text.trim(),
                    'counted_qty': double.tryParse(_qty.text.trim().replaceAll(',', '')),
                    'unit_cost': double.tryParse(_cost.text.trim().replaceAll(',', '')),
                    'remark': _remark.text.trim(),
                  }),
          child: Text(e ? 'Add' : 'เพิ่ม'),
        ),
      ],
    );
  }
}

String imCostingLabel(String c, bool e) => switch (c) {
      'FIFO' => 'FIFO',
      'AVG' => e ? 'Average cost' : 'ต้นทุนถัวเฉลี่ย',
      'SPECIFIC' => e ? 'Specific (serial)' : 'ระบุตัว (Serial)',
      'STANDARD' => e ? 'Standard cost' : 'ต้นทุนมาตรฐาน',
      _ => c,
    };
