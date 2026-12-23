// เปลี่ยนแปลงราคา — แบบ B (IM ส่วน 4, user-approved 2026-12-03)
//   ซ้าย: ใบเปลี่ยนราคาพร้อมสถานะ (ร่าง / รออนุมัติ / อนุมัติแล้ว / ยกเลิก)
//   ขวา: ตัวเลขสรุป (รายการ, เปลี่ยนเฉลี่ย, ต่ำกว่าทุน, ราคาเดิมเปลี่ยนไปแล้ว), การอนุมัติ/ประวัติ, เงื่อนไข (แก้ได้เฉพาะร่าง),
//        รายการพร้อมต้นทุนและกำไร % (เตือนราคาต่ำกว่าทุน), ส่งออก/นำเข้าราคาใหม่จาก Excel ในร่าง
//   ราคาเดิมดึง ณ วันที่มีผล · หมวดรวมหมวดย่อย · ราคาเดิมเปลี่ยนไปแล้ว (มีใบอื่นอนุมัติก่อน) ห้ามส่ง/อนุมัติ — backend imPriceChangeController.js
import 'package:excel/excel.dart' hide TextSpan, Border, BorderStyle;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_document_reverse_log.dart' show DocBlock;
import '../../sa/models/sa_module_document.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_doc_approval_panel.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../utils/file_download.dart';
import '../models/im_item_category.dart';
import '../models/im_price_change.dart';
import '../models/im_price_list.dart' show imPriceInclVatSuffix;
import '../services/im_item_category_service.dart';
import '../services/im_price_change_service.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_price_list_list_widget.dart';
import '../widgets/im_stock_count_kit.dart' show scMoney, scDmy, scYmd, scQty;

import '../models/im_uom.dart';
class ImPriceChangeScreen extends StatefulWidget {
  final VoidCallback onFieldsChanged;
  final VoidCallback? onExit;
  // เปิดใบนี้ทันที (เช่น จากกระดิ่งรายการรออนุมัติ)
  final int? initialDetailId;

  const ImPriceChangeScreen({super.key, required this.onFieldsChanged, this.onExit, this.initialDetailId});

  @override
  State<ImPriceChangeScreen> createState() => _ImPriceChangeScreenState();
}

class _ImPriceChangeScreenState extends State<ImPriceChangeScreen> with ImMasterKit, AutomaticKeepAliveClientMixin {
  final _svc = ImPriceChangeService();
  bool _isEnglish = false;
  bool _canEdit = true;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => !_editable;
  @override
  bool get wantKeepAlive => true;

  // ── รายการซ้าย ──
  final _searchCtrl = TextEditingController();
  bool _loadingList = true;
  List<ImPriceChangeHeader> _rows = [];
  String _statusFilter = 'OPEN'; // OPEN = ร่าง+รออนุมัติ

  // ── ใบที่เปิด ──
  bool _open = false; // มีใบเปิดอยู่ (ใหม่หรือเดิม)
  bool _busy = false;
  bool _fetching = false;
  ImPriceChangeHeader? _h; // ข้อมูลจาก backend (null = ใบใหม่ยังไม่บันทึก)
  String _status = 'Draft';
  List<ModuleDocument> _docTypes = [];
  List<ImItemCategory> _categories = [];
  int? _docId;
  int? _priceListId;
  String? _priceListCode, _priceListName;
  bool _priceListInclVat = false;
  String _changeType = 'REVISE';
  String _adjMode = 'PERCENT';
  String _adjDir = 'INCREASE';
  double _rounding = 0;
  final _adjValueCtrl = TextEditingController();
  DateTime? _from;
  DateTime? _to;
  List<int> _catIds = [];
  final _codeFromCtrl = TextEditingController();
  final _codeToCtrl = TextEditingController();
  final _remarkCtrl = TextEditingController();
  List<ImPriceChangeDetail> _lines = [];
  final Map<String, TextEditingController> _priceCtrls = {};
  String _lineQuery = '';
  String _lineFilter = 'ALL';
  int _lineLimit = 200;
  bool _dirty = false;
  int _seq = 0;

  static const _roundingSteps = [0.0, 0.25, 0.5, 1.0, 5.0, 10.0, 100.0, 1000.0];

  bool get _editable => _open && _status == 'Draft' && _canEdit;

  @override
  void initState() {
    super.initState();
    _loadList();
    _loadSetup();
    final id = widget.initialDetailId;
    if (id != null) WidgetsBinding.instance.addPostFrameCallback((_) => _openRow(id));
  }

  @override
  void dispose() {
    for (final c in [_searchCtrl, _adjValueCtrl, _codeFromCtrl, _codeToCtrl, _remarkCtrl, ..._priceCtrls.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(m.replaceFirst('Exception: ', '')), backgroundColor: error ? ImKit.red : null));
  }

  Future<void> _loadSetup() async {
    try {
      final r = await Future.wait([_svc.fetchDocTypesByUser(), ImItemCategoryService().fetchActiveRows()]);
      if (!mounted) return;
      setState(() {
        _docTypes = (r[0] as List<ModuleDocument>).where((d) => d.sysDocType == '85').toList();
        _categories = (r[1] as List<ImItemCategory>).toList();
        if (_open && _h == null && _docId == null && _docTypes.length == 1) _docId = _docTypes.first.id;
      });
    } catch (_) {}
  }

  Future<void> _loadList() async {
    setState(() => _loadingList = true);
    try {
      final rows = await _svc.fetchRows();
      if (mounted) setState(() => _rows = rows);
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _loadingList = false);
    }
  }

  // ── เปิด / ใหม่ ──
  void _setLines(List<ImPriceChangeDetail> lines) {
    for (final c in _priceCtrls.values) {
      c.dispose();
    }
    _priceCtrls.clear();
    _lines = lines;
    _lineLimit = 200;
  }

  void _populate(ImPriceChangeHeader h) {
    _h = h;
    _status = h.status;
    _docId = h.docId;
    _priceListId = h.priceListId;
    _priceListCode = h.priceListCode;
    _priceListName = h.priceListName;
    _priceListInclVat = h.priceListIncludesVat;
    _changeType = h.changeType;
    _adjMode = h.adjustmentMode;
    _adjDir = h.adjustmentDirection;
    _rounding = h.roundingStep;
    _adjValueCtrl.text = h.adjustmentValue == 0 ? '' : _num(h.adjustmentValue);
    _from = h.effectiveFrom;
    _to = h.effectiveTo;
    _catIds = List.of(h.categoryFilter);
    _codeFromCtrl.text = h.itemCodeFrom ?? '';
    _codeToCtrl.text = h.itemCodeTo ?? '';
    _remarkCtrl.text = h.remark ?? '';
    _setLines(List.of(h.details));
    _dirty = false;
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty || !_editable) return true;
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Discard changes?' : 'ทิ้งการแก้ไข?'),
        content: Text(e ? 'Unsaved changes will be lost.' : 'การแก้ไขที่ยังไม่บันทึกจะหายไป'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Keep editing' : 'แก้ไขต่อ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Discard' : 'ทิ้ง')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _openRow(int id) async {
    if (!await _confirmDiscard()) return;
    final seq = ++_seq;
    setState(() {
      _open = true;
      _busy = true;
    });
    try {
      final full = await _svc.fetchRow(id);
      if (seq != _seq || !mounted) return;
      setState(() => _populate(full));
      kScrollTop();
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (seq == _seq && mounted) setState(() => _busy = false);
    }
  }

  Future<void> _new() async {
    if (!await _confirmDiscard()) return;
    ++_seq;
    setState(() {
      _open = true;
      _h = null;
      _status = 'Draft';
      _docId = _docTypes.length == 1 ? _docTypes.first.id : null;
      _priceListId = null;
      _priceListCode = null;
      _priceListName = null;
      _priceListInclVat = false;
      _changeType = 'REVISE';
      _adjMode = 'PERCENT';
      _adjDir = 'INCREASE';
      _rounding = 0;
      _adjValueCtrl.clear();
      _from = DateTime.now().add(const Duration(days: 1));
      _to = null;
      _catIds = [];
      _codeFromCtrl.clear();
      _codeToCtrl.clear();
      _remarkCtrl.clear();
      _setLines([]);
      _dirty = false;
    });
    kScrollTop();
  }

  void _close() => setState(() {
        _open = false;
        _h = null;
        _setLines([]);
      });

  // ── เงื่อนไข ──
  Future<void> _pickPriceList() async {
    await ImPriceListListWidget.search(context, onSelected: (p) {
      setState(() {
        _priceListId = p.id;
        _priceListCode = p.priceListCode;
        _priceListName = p.priceListName;
        _priceListInclVat = p.priceIncludesVat;
        _setLines([]); // ราคาที่ดึงไว้อ้างตารางเดิม
        _dirty = true;
      });
    });
  }

  Future<void> _pickCategories() async {
    final e = _isEnglish;
    final sel = Set<int>.of(_catIds);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(e ? 'Categories (sub-categories included)' : 'หมวดสินค้า (รวมหมวดย่อย)'),
          content: SizedBox(
            width: 420,
            height: 460,
            child: ListView(children: [
              for (final c in _categories)
                CheckboxListTile(
                  dense: true,
                  value: sel.contains(c.id),
                  title: Text('${c.categoryCode}  ${e && (c.categoryNameEn ?? '').isNotEmpty ? c.categoryNameEn : c.categoryNameTh}',
                      style: const TextStyle(fontSize: 13)),
                  onChanged: (v) => setD(() => v == true ? sel.add(c.id) : sel.remove(c.id)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => setD(sel.clear), child: Text(e ? 'Clear' : 'ล้าง')),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'OK' : 'ตกลง')),
          ],
        ),
      ),
    );
    if (ok == true) {
      setState(() {
        _catIds = sel.toList();
        _dirty = true;
      });
    }
  }

  Future<void> _fetchLines() async {
    final e = _isEnglish;
    if (_priceListId == null) return _snack(e ? 'Select the price list' : 'กรุณาเลือกตารางราคา', error: true);
    if (_from == null) return _snack(e ? 'Set the effective date' : 'กรุณาระบุวันที่มีผล', error: true);
    if (_lines.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(e ? 'Fetch again?' : 'ดึงข้อมูลใหม่?'),
          content: Text(e
              ? 'Current lines and entered prices are replaced with old prices as of ${scDmy(scYmd(_from!))}.'
              : 'รายการและราคาที่กรอกไว้จะถูกแทนด้วยราคาเดิม ณ วันที่มีผล ${scDmy(scYmd(_from!))}'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Fetch' : 'ดึงข้อมูล')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _fetching = true);
    try {
      final rows = await _svc.previewLines(
        priceListId: _priceListId!,
        categoryIds: _catIds.isEmpty ? null : _catIds,
        itemCodeFrom: _codeFromCtrl.text.trim(),
        itemCodeTo: _codeToCtrl.text.trim(),
        asOf: _from,
      );
      if (!mounted) return;
      setState(() {
        _setLines(rows);
        _dirty = true;
      });
      if ((double.tryParse(_adjValueCtrl.text) ?? 0) != 0) _recalculate();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  void _recalculate() {
    final v = double.tryParse(_adjValueCtrl.text) ?? 0;
    setState(() {
      for (var i = 0; i < _lines.length; i++) {
        final d = _lines[i];
        if (!d.isSelected || d.oldUnitPriceFc == null) continue;
        final old = d.oldUnitPriceFc!;
        double p = switch (_adjMode) {
          'AMOUNT' => _adjDir == 'DECREASE' ? old - v : old + v,
          'SET_PRICE' => v,
          _ => _adjDir == 'DECREASE' ? old - old * v / 100 : old + old * v / 100,
        };
        if (_adjMode == 'PERCENT' && _rounding > 0) p = (p / _rounding).round() * _rounding;
        if (p < 0) p = 0;
        p = double.parse(p.toStringAsFixed(4));
        _lines[i] = d.copyWith(newUnitPriceFc: p);
        _priceCtrls[_key(d)]?.text = _num(p);
      }
      _dirty = true;
    });
  }

  String _key(ImPriceChangeDetail d) => '${d.itemId}|${d.uomId}|${d.minQty}';
  String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(2) : v.toString();

  // ── บันทึก / ส่ง / อนุมัติ / ถอย / ยกเลิก / ลบ ──
  ImPriceChangeHeader _build() => ImPriceChangeHeader(
        id: _h?.id,
        docId: _docId,
        priceListId: _priceListId,
        changeType: _changeType,
        adjustmentMode: _adjMode,
        adjustmentDirection: _adjDir,
        adjustmentValue: double.tryParse(_adjValueCtrl.text) ?? 0,
        roundingStep: _rounding,
        effectiveFrom: _from,
        effectiveTo: _changeType == 'PROMOTION' ? _to : null,
        categoryFilter: _catIds,
        itemCodeFrom: _codeFromCtrl.text.trim().isEmpty ? null : _codeFromCtrl.text.trim(),
        itemCodeTo: _codeToCtrl.text.trim().isEmpty ? null : _codeToCtrl.text.trim(),
        remark: _remarkCtrl.text.trim().isEmpty ? null : _remarkCtrl.text.trim(),
        details: _lines,
      );

  String? _validate() {
    final e = _isEnglish;
    if (_docId == null) return e ? 'Select the document type' : 'กรุณาเลือกประเภทเอกสาร';
    if (_priceListId == null) return e ? 'Select the price list' : 'กรุณาเลือกตารางราคา';
    if (_from == null) return e ? 'Set the effective date' : 'กรุณาระบุวันที่มีผล';
    if (_changeType == 'PROMOTION' && _to == null) return e ? 'A promotion needs an end date' : 'โปรโมชั่นต้องระบุวันสิ้นสุด';
    if (_lines.isEmpty) return e ? 'Fetch the items first' : 'กรุณาดึงข้อมูลสินค้าก่อน';
    return null;
  }

  Future<ImPriceChangeHeader?> _save({bool quiet = false}) async {
    final err = _validate();
    if (err != null) {
      _snack(err, error: true);
      return null;
    }
    final saved = _h?.id == null ? await _svc.addRow(_build()) : await _svc.updateRow(_build());
    _dirty = false;
    if (!quiet) _snack(_isEnglish ? 'Saved ${saved.changeNo ?? ''}' : 'บันทึก ${saved.changeNo ?? ''} แล้ว');
    return saved;
  }

  Future<void> _run(Future<int?> Function() fn) async {
    setState(() => _busy = true);
    try {
      final id = await fn();
      await _loadList();
      if (id != null) {
        final full = await _svc.fetchRow(id);
        if (mounted) setState(() => _populate(full));
      }
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onSave() => _run(() async => (await _save())?.id);

  void _onSubmit() {
    final e = _isEnglish;
    final menuId = MenuScope.of(context)?.id;
    if (menuId == null) return;
    if (!_lines.any((d) => d.isSelected)) return _snack(e ? 'Select at least one line' : 'กรุณาเลือกรายการอย่างน้อย 1 รายการ', error: true);
    _run(() async {
      final saved = await _save(quiet: true);
      if (saved == null) return null;
      await _svc.submit(saved.id!, menuId: menuId);
      _snack(e ? 'Submitted' : 'ส่งขออนุมัติแล้ว');
      return saved.id;
    });
  }

  Future<void> _reasonAct(String act) async {
    final e = _isEnglish;
    final id = _h?.id;
    if (id == null) return;
    final fromApproved = _status == 'Approved';
    final reason = await showDocReasonDialog(
      context,
      isEnglish: e,
      title: switch (act) {
        'reverse' => e ? 'Reverse to draft' : 'ถอยเป็นร่าง',
        'void' => e ? 'Void price change' : 'ยกเลิกใบเปลี่ยนราคา',
        _ => e ? 'Delete draft' : 'ลบร่าง',
      },
      message: switch (act) {
        'reverse' => fromApproved
            ? (e ? 'The prices it wrote are removed and the previous prices are restored.' : 'ราคาที่เขียนลงตารางราคาจะถูกลบ และคืนราคาเดิมให้')
            : (e ? 'Withdraw back to draft for editing?' : 'ถอนกลับเป็นร่างเพื่อแก้ไข?'),
        'void' => e ? 'The prices it wrote are removed and the previous prices are restored.' : 'ราคาที่เขียนลงตารางราคาจะถูกลบ และคืนราคาเดิมให้',
        _ => e ? 'The draft is kept as Deleted and cannot be used again.' : 'เก็บไว้ด้วยสถานะลบแล้ว นำกลับมาใช้ไม่ได้',
      },
      confirmLabel: switch (act) {
        'reverse' => e ? 'Reverse' : 'ถอยเป็นร่าง',
        'void' => e ? 'Void' : 'ยกเลิก',
        _ => e ? 'Delete' : 'ลบ',
      },
    );
    if (reason == null) return;
    await _run(() async {
      switch (act) {
        case 'reverse':
          await _svc.reverseChange(id, reason);
        case 'void':
          await _svc.voidChange(id, reason);
        default:
          await _svc.deleteChange(id, reason);
      }
      if (act == 'delete') {
        _close();
        return null;
      }
      return id;
    });
  }

  // ── Excel ──
  Future<void> _exportExcel() async {
    final e = _isEnglish;
    final x = Excel.createExcel();
    final name = x.getDefaultSheet() ?? 'Sheet1';
    final sh = x[name];
    sh.appendRow([
      for (final h in ['item_code', 'item_name', 'uom_code', 'min_qty', 'old_price', 'new_price', 'selected', 'cost']) TextCellValue(h),
    ]);
    for (final d in _lines) {
      sh.appendRow([
        TextCellValue(d.itemCode ?? ''),
        TextCellValue((e && (d.itemNameEn ?? '').isNotEmpty ? d.itemNameEn : d.itemNameTh) ?? ''),
        TextCellValue(d.uomCode ?? ''),
        DoubleCellValue(d.minQty),
        d.oldUnitPriceFc == null ? TextCellValue('') : DoubleCellValue(d.oldUnitPriceFc!),
        DoubleCellValue(d.newUnitPriceFc),
        TextCellValue(d.isSelected ? 'Y' : 'N'),
        d.unitCostFc == null ? TextCellValue('') : DoubleCellValue(d.unitCostFc!),
      ]);
    }
    final bytes = x.encode();
    if (bytes == null) return;
    await downloadFile(bytes, 'price_change_${_h?.changeNo ?? 'new'}.xlsx');
  }

  Future<void> _importExcel() async {
    final e = _isEnglish;
    final pr = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx'], withData: true);
    final bytes = pr?.files.firstOrNull?.bytes;
    if (bytes == null) return;
    try {
      final sheet = Excel.decodeBytes(bytes).tables.values.firstOrNull;
      if (sheet == null || sheet.rows.isEmpty) return _snack(e ? 'Empty file' : 'ไฟล์ว่าง', error: true);
      String cell(Data? d) => d?.value?.toString().trim() ?? '';
      final head = [for (final c in sheet.rows.first) cell(c).toLowerCase()];
      final iCode = head.indexOf('item_code'), iUom = head.indexOf('uom_code'), iMin = head.indexOf('min_qty');
      final iNew = head.indexOf('new_price'), iSel = head.indexOf('selected');
      if (iCode < 0 || iNew < 0) {
        return _snack(e ? 'The file needs item_code and new_price columns (export first)' : 'ไฟล์ต้องมีคอลัมน์ item_code และ new_price (ส่งออกก่อน)',
            error: true);
      }
      final byKey = <String, int>{};
      for (var i = 0; i < _lines.length; i++) {
        final d = _lines[i];
        byKey['${d.itemCode}|${d.uomCode ?? ''}|${d.minQty}'] = i;
        byKey.putIfAbsent('${d.itemCode}||', () => i);
      }
      var applied = 0;
      final missing = <String>[];
      setState(() {
        for (final r in sheet.rows.skip(1)) {
          String at(int i) => i >= 0 && i < r.length ? cell(r[i]) : '';
          final code = at(iCode);
          if (code.isEmpty) continue;
          final price = double.tryParse(at(iNew).replaceAll(',', ''));
          if (price == null) continue;
          final min = double.tryParse(at(iMin)) ?? 0;
          final idx = byKey['$code|${at(iUom)}|$min'] ?? (at(iUom).isEmpty ? byKey['$code||'] : null);
          if (idx == null) {
            missing.add(code);
            continue;
          }
          final sel = at(iSel).toUpperCase();
          final d = _lines[idx].copyWith(newUnitPriceFc: price, isSelected: sel == 'N' ? false : true);
          _lines[idx] = d;
          _priceCtrls[_key(d)]?.text = _num(price);
          applied++;
        }
        _dirty = true;
      });
      _snack(e
          ? 'Applied $applied price(s)${missing.isEmpty ? '' : ' · not in this document: ${missing.take(10).join(', ')}'}'
          : 'นำเข้าราคา $applied รายการ${missing.isEmpty ? '' : ' · ไม่มีในใบนี้: ${missing.take(10).join(', ')}'}');
    } catch (err) {
      _snack(e ? 'Cannot read the file: $err' : 'อ่านไฟล์ไม่ได้: $err', error: true);
    }
  }

  // ── แผงซ้าย ──
  Widget _statusChip(String s) => switch (s) {
        'Pending' => ImKit.chip(imPriceChangeStatusLabel(s, _isEnglish), ImKit.goldSoft, ImKit.amber),
        'Approved' => ImKit.chip(imPriceChangeStatusLabel(s, _isEnglish), ImKit.okSoft, ImKit.ok),
        'Void' || 'Deleted' => ImKit.chip(imPriceChangeStatusLabel(s, _isEnglish), ImKit.redSoft, ImKit.red),
        _ => ImKit.chip(imPriceChangeStatusLabel(s, _isEnglish), ImKit.blueSoft, ImKit.blue),
      };

  String _adjText(ImPriceChangeHeader h) {
    final e = _isEnglish;
    final v = h.adjustmentValue;
    return switch (h.adjustmentMode) {
      'SET_PRICE' => e ? 'Set price' : 'ตั้งราคาใหม่',
      'AMOUNT' => '${h.adjustmentDirection == 'DECREASE' ? '-' : '+'}${scMoney(v)}',
      _ => '${h.adjustmentDirection == 'DECREASE' ? '-' : '+'}${_num(v).replaceAll(RegExp(r'\.00$'), '')}%',
    };
  }

  Widget _list(bool canCreate) {
    final e = _isEnglish;
    final q = _searchCtrl.text.trim().toLowerCase();
    int count(String s) => _rows.where((r) => r.status == s).length;
    bool inFilter(ImPriceChangeHeader r) => switch (_statusFilter) {
          'OPEN' => r.status == 'Draft' || r.status == 'Pending',
          'ALL' => true,
          _ => r.status == _statusFilter,
        };
    final shown = _rows
        .where(inFilter)
        .where((r) => q.isEmpty || '${r.changeNo} ${r.priceListCode} ${r.priceListName} ${r.remark ?? ''}'.toLowerCase().contains(q))
        .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _searchCtrl,
        hint: e ? 'Search number / price list' : 'ค้นหาเลขที่ / ตารางราคา',
        onSearch: (_) => setState(() {}),
        filters: [
          ImMasterFilterChip(
              label: e ? 'Open ${count('Draft') + count('Pending')}' : 'ค้างอยู่ ${count('Draft') + count('Pending')}',
              on: _statusFilter == 'OPEN',
              onTap: () => setState(() => _statusFilter = 'OPEN')),
          for (final s in ['Draft', 'Pending', 'Approved', 'Void'])
            ImMasterFilterChip(
                label: '${imPriceChangeStatusLabel(s, e)} ${count(s)}', on: _statusFilter == s, onTap: () => setState(() => _statusFilter = s)),
          ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _statusFilter == 'ALL', onTap: () => setState(() => _statusFilter = 'ALL')),
        ],
        countText: e ? '${shown.length} document(s)' : '${shown.length} ใบ',
      ),
      Expanded(
        child: _loadingList && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                for (final r in shown)
                  ImMasterListCard(
                    code: r.changeNo ?? '-',
                    chips: [_statusChip(r.status)],
                    name: '${r.priceListCode ?? ''} ${r.priceListName ?? ''}',
                    meta: TextSpan(text: [
                      imPriceChangeTypeLabel(r.changeType, e),
                      _adjText(r),
                      '${e ? 'eff.' : 'มีผล'} ${r.effectiveFrom == null ? '-' : scDmy(scYmd(r.effectiveFrom!))}'
                          '${r.effectiveTo == null ? '' : ' – ${scDmy(scYmd(r.effectiveTo!))}'}',
                      e ? '${r.selectedCount}/${r.lineCount} items' : '${r.selectedCount}/${r.lineCount} รายการ',
                    ].join(' · ')),
                    selected: _open && _h?.id == r.id,
                    active: r.status != 'Void' && r.status != 'Deleted',
                    onTap: () => _openRow(r.id!),
                  ),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(e ? 'No documents' : 'ไม่มีใบเปลี่ยนราคา', style: const TextStyle(color: ImKit.ink3)),
                  ),
              ]),
      ),
    ]);
  }

  // ── แผงขวา ──
  Widget _detail(bool canApprove, bool canDelete) {
    final e = _isEnglish;
    if (!_open) return kPlaceholder(Icons.price_change_outlined, e ? 'Select a price change or create a new one' : 'เลือกใบเปลี่ยนราคา หรือสร้างใหม่');
    final h = _h;
    final blocks = h?.actions;
    DocBarAction blocked(String label, DocBlock? b, VoidCallback act, Color color, {bool primary = false}) {
      final fn = _busy || b != null ? null : act;
      final tip = b?.text(e);
      return primary ? DocBarAction.primary(label, fn, color, tooltip: tip) : DocBarAction.secondary(label, fn, color, tooltip: tip);
    }

    final acts = <DocBarAction>[
      if (_editable) ...[
        if (h?.id != null && canDelete) blocked(e ? 'Delete' : 'ลบ', blocks?.deleteBlock, () => _reasonAct('delete'), ImKit.red),
        DocBarAction.secondary(e ? 'Close' : 'ปิด', _busy ? null : () async {
          if (await _confirmDiscard()) _close();
        }, kInk),
        DocBarAction.secondary(e ? 'Save' : 'บันทึก', _busy ? null : _onSave, kInk),
        DocBarAction.primary(e ? 'Submit' : 'ส่งขออนุมัติ', _busy ? null : _onSubmit, ImKit.ok),
      ] else ...[
        if (_status == 'Pending') blocked(e ? 'Withdraw' : 'ถอนคำขอ', blocks?.reverseBlock, () => _reasonAct('reverse'), ImKit.amber),
        if (_status == 'Approved' && canApprove) ...[
          blocked(e ? 'Reverse to draft' : 'ถอยเป็นร่าง', blocks?.reverseBlock, () => _reasonAct('reverse'), ImKit.amber),
          blocked(e ? 'Void' : 'ยกเลิก', blocks?.voidBlock, () => _reasonAct('void'), ImKit.red, primary: true),
        ],
        DocBarAction.secondary(e ? 'Close' : 'ปิด', _busy ? null : _close, kInk),
      ],
    ];
    final header = kHeaderBar(
      code: h?.changeNo ?? (e ? 'New' : 'ใหม่'),
      title: _priceListId == null ? (e ? 'Price change' : 'ใบเปลี่ยนราคา') : '${_priceListCode ?? ''} ${_priceListName ?? ''}',
      badges: [_statusChip(_status), if (_editable && _dirty) kEditingBadge()],
      acts: acts,
      busy: _busy,
    );
    final sel = _lines.where((d) => d.isSelected).toList();
    final withOld = sel.where((d) => (d.oldUnitPriceFc ?? 0) != 0).toList();
    final avg = withOld.isEmpty ? 0.0 : withOld.map((d) => d.percentChange).reduce((a, b) => a + b) / withOld.length;
    final below = sel.where((d) => d.belowCost).length;
    final stale = sel.where((d) => d.stale).length;
    final newItems = _lines.where((d) => d.isNewItem).length;
    final top = Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: kKpis([
        ImKpi(e ? 'Lines' : 'รายการ', '${_lines.length}', e ? '${sel.length} selected · $newItems new' : 'เลือก ${sel.length} · ราคาใหม่ $newItems'),
        ImKpi(e ? 'Average change' : 'เปลี่ยนเฉลี่ย', '${avg >= 0 ? '+' : ''}${avg.toStringAsFixed(1)}%',
            _rounding > 0 ? (e ? 'Rounded to ${_num(_rounding)}' : 'ปัดเศษทีละ ${_num(_rounding)}') : (e ? 'No rounding' : 'ไม่ปัดเศษ')),
        ImKpi(e ? 'Below cost' : 'ต่ำกว่าต้นทุน', '$below', e ? 'Negative gross margin' : 'กำไรขั้นต้นติดลบ',
            warn: below > 0, onTap: below > 0 ? () => setState(() => _lineFilter = 'BELOW') : null),
        ImKpi(e ? 'Old price changed' : 'ราคาเดิมเปลี่ยนไปแล้ว', '$stale',
            e ? 'Since the draft · fetch again' : 'ตั้งแต่สร้างร่าง · ต้องดึงใหม่',
            warn: stale > 0, onTap: stale > 0 ? () => setState(() => _lineFilter = 'STALE') : null),
      ]),
    );
    final sections = <(int, String, Widget)>[
      if (h?.id != null && (h!.approvals.isNotEmpty || h.actions.history.isNotEmpty || (h.voidReason ?? '').isNotEmpty))
        (0, e ? 'Approval' : 'การอนุมัติ', _approvalCard(h)),
      (1, e ? 'Conditions' : 'เงื่อนไข', _conditionsCard()),
      (2, e ? 'Lines ${_lines.length}' : 'รายการ ${_lines.length}', _linesCard()),
    ];
    return kPage(header: header, top: top, sections: [
      for (final s in sections) (s.$1, s.$2, Padding(padding: const EdgeInsets.only(bottom: 12), child: s.$3)),
    ]);
  }

  Widget _approvalCard(ImPriceChangeHeader h) {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Approval and history' : 'การอนุมัติและประวัติ',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_status == 'Void' && (h.voidReason ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: kNote('${e ? 'Void reason' : 'เหตุผลการยกเลิก'}: ${h.voidReason}', color: ImKit.red),
          ),
        if (h.approvals.isNotEmpty)
          DocApprovalPanel(
            docNo: h.changeNo ?? '',
            approvals: h.approvals,
            approvalMode: h.approvalMode,
            awaiting: _status == 'Pending',
            onApprove: (r) => _svc.approve(h.id!, remarks: r),
            onReject: (r) => _svc.reject(h.id!, remarks: r),
            onDone: () async {
              await _loadList();
              final full = await _svc.fetchRow(h.id!);
              if (mounted) setState(() => _populate(full));
            },
          ),
        DocReverseHistoryPanel(history: h.actions.history, isDeleted: _status == 'Deleted', isEnglish: e, margin: const EdgeInsets.only(top: 6)),
      ]),
    );
  }

  Widget _conditionsCard() {
    final e = _isEnglish;
    final ed = _editable;
    VoidCallback? pick(bool from) => !ed
        ? null
        : () async {
            final p = await showDatePicker(
                context: context, initialDate: (from ? _from : _to) ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (p != null) {
              setState(() {
                from ? _from = p : _to = p;
                _dirty = true;
              });
            }
          };
    Widget dateField(String label, DateTime? v, VoidCallback? onTap) => InkWell(
          onTap: onTap,
          child: InputDecorator(decoration: kDec(label, editable: onTap != null), child: Text(v == null ? '' : scDmy(scYmd(v)))),
        );
    final docType = _docTypes.where((d) => d.id == _docId).firstOrNull;
    return kCard(
      title: e ? 'Conditions' : 'เงื่อนไข',
      count: ed ? null : (e ? 'Editable only in draft' : 'แก้ได้เฉพาะร่าง'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kRow([
          ed && _h?.id == null
              ? kDd<int>(
                  e ? 'Document type *' : 'ประเภทเอกสาร *',
                  _docId,
                  [
                    for (final d in _docTypes)
                      DropdownMenuItem(value: d.id, child: Text('${d.docCode} ${e && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai}', overflow: TextOverflow.ellipsis)),
                  ],
                  (v) => setState(() {
                    _docId = v;
                    _dirty = true;
                  }),
                  auto: false,
                )
              : InputDecorator(
                  decoration: kDec(e ? 'Document type' : 'ประเภทเอกสาร', editable: false),
                  child: Text(docType != null
                      ? '${docType.docCode} ${e && docType.docNameEng.isNotEmpty ? docType.docNameEng : docType.docNameThai}'
                      : '${_h?.docCode ?? ''} ${(e ? _h?.docNameEng : _h?.docNameThai) ?? ''}'),
                ),
          kFk(
            label: e ? 'Price list *' : 'ตารางราคา *',
            text: _priceListId == null ? null : '${_priceListCode ?? ''} ${_priceListName ?? ''}${imPriceInclVatSuffix(_priceListInclVat, e)}',
            hasValue: _priceListId != null,
            onSearch: ed && _h?.id == null ? _pickPriceList : null,
          ),
          kDd<String>(
            e ? 'Type' : 'ประเภท',
            _changeType,
            [for (final t in imPriceChangeTypes) DropdownMenuItem(value: t, child: Text(imPriceChangeTypeLabel(t, e)))],
            ed
                ? (v) => setState(() {
                      _changeType = v ?? 'REVISE';
                      _dirty = true;
                    })
                : null,
          ),
        ]),
        const SizedBox(height: 12),
        kRow([
          dateField(e ? 'Effective from *' : 'วันที่มีผล *', _from, pick(true)),
          if (_changeType == 'PROMOTION') dateField(e ? 'Effective to *' : 'วันสิ้นสุด *', _to, pick(false)) else const SizedBox.shrink(),
          InkWell(
            onTap: ed ? _pickCategories : null,
            child: InputDecorator(
              decoration: kDec(e ? 'Categories (incl. sub)' : 'หมวด (รวมหมวดย่อย)', editable: ed),
              child: Text(
                _catIds.isEmpty
                    ? (e ? 'All categories' : 'ทุกหมวด')
                    : _categories.where((c) => _catIds.contains(c.id)).map((c) => c.categoryCode).join(', '),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        kRow([
          ed ? kTxt(e ? 'Item code from' : 'รหัสสินค้าจาก', _codeFromCtrl) : InputDecorator(decoration: kDec(e ? 'Item code from' : 'รหัสสินค้าจาก', editable: false), child: Text(_codeFromCtrl.text)),
          ed ? kTxt(e ? 'Item code to' : 'รหัสสินค้าถึง', _codeToCtrl) : InputDecorator(decoration: kDec(e ? 'Item code to' : 'รหัสสินค้าถึง', editable: false), child: Text(_codeToCtrl.text)),
          Align(
            alignment: Alignment.centerLeft,
            child: kGhost(_fetching ? (e ? 'Fetching...' : 'กำลังดึง...') : (e ? 'Fetch items' : 'ดึงข้อมูล'), Icons.download_outlined,
                ed && !_fetching ? _fetchLines : null),
          ),
        ]),
        const SizedBox(height: 12),
        kRow([
          kDd<String>(
            e ? 'Adjustment' : 'วิธีปรับ',
            _adjMode,
            [for (final m in imPriceChangeAdjustmentModes) DropdownMenuItem(value: m, child: Text(imPriceChangeAdjustmentModeLabel(m, e)))],
            ed
                ? (v) => setState(() {
                      _adjMode = v ?? 'PERCENT';
                      _dirty = true;
                    })
                : null,
          ),
          if (_adjMode != 'SET_PRICE')
            kDd<String>(
              e ? 'Direction' : 'ขึ้น/ลง',
              _adjDir,
              [for (final d in imPriceChangeDirections) DropdownMenuItem(value: d, child: Text(imPriceChangeDirectionLabel(d, e)))],
              ed
                  ? (v) => setState(() {
                        _adjDir = v ?? 'INCREASE';
                        _dirty = true;
                      })
                  : null,
            )
          else
            const SizedBox.shrink(),
          ed
              ? kTxt(_adjMode == 'SET_PRICE' ? (e ? 'New price' : 'ราคาใหม่') : (e ? 'Value' : 'ค่าที่ปรับ'), _adjValueCtrl)
              : InputDecorator(decoration: kDec(e ? 'Value' : 'ค่าที่ปรับ', editable: false), child: Text(_adjValueCtrl.text)),
          if (_adjMode == 'PERCENT')
            kDd<double>(
              e ? 'Round to' : 'ปัดเศษทีละ',
              _rounding,
              [
                for (final s in _roundingSteps)
                  DropdownMenuItem(value: s, child: Text(s == 0 ? (e ? 'No rounding' : 'ไม่ปัดเศษ') : _num(s).replaceAll(RegExp(r'\.00$'), ''))),
              ],
              ed
                  ? (v) => setState(() {
                        _rounding = v ?? 0;
                        _dirty = true;
                      })
                  : null,
            )
          else
            const SizedBox.shrink(),
        ]),
        const SizedBox(height: 12),
        kRow([
          ed ? kTxt(e ? 'Remark' : 'หมายเหตุ', _remarkCtrl) : InputDecorator(decoration: kDec(e ? 'Remark' : 'หมายเหตุ', editable: false), child: Text(_remarkCtrl.text)),
          Align(
            alignment: Alignment.centerLeft,
            child: kGhost(e ? 'Recalculate new prices' : 'คำนวณราคาใหม่', Icons.calculate_outlined, ed && _lines.isNotEmpty ? _recalculate : null),
          ),
        ], [3, 1]),
        const SizedBox(height: 8),
        kNote(e
            ? 'Old price = the price in effect on the effective date. Cost = average cost (FIFO: latest layer, standard: standard cost) per line unit in the price list currency.'
            : 'ราคาเดิม = ราคาที่มีผล ณ วันที่มีผล · ต้นทุน = ต้นทุนเฉลี่ยปัจจุบัน (FIFO ชั้นล่าสุด, มาตรฐาน = ต้นทุนมาตรฐาน) ต่อหน่วยของบรรทัด สกุลเงินของตารางราคา'),
      ]),
    );
  }

  Widget _linesCard() {
    final e = _isEnglish;
    final ed = _editable;
    final q = _lineQuery.trim().toLowerCase();
    final idx = <int>[
      for (var i = 0; i < _lines.length; i++)
        if ((q.isEmpty || '${_lines[i].itemCode} ${_lines[i].itemNameTh} ${_lines[i].itemNameEn ?? ''}'.toLowerCase().contains(q)) &&
            switch (_lineFilter) {
              'SEL' => _lines[i].isSelected,
              'BELOW' => _lines[i].isSelected && _lines[i].belowCost,
              'STALE' => _lines[i].stale,
              'NEW' => _lines[i].isNewItem,
              _ => true,
            })
          i,
    ];
    final shown = idx.take(_lineLimit).toList();
    String name(ImPriceChangeDetail d) => (e && (d.itemNameEn ?? '').isNotEmpty ? d.itemNameEn : d.itemNameTh) ?? '';
    return kCard(
      title: e ? 'Lines' : 'รายการ',
      count: _priceListInclVat ? (e ? 'Prices include VAT · margin uses the price before VAT' : 'ราคารวม VAT · กำไรคิดจากราคาก่อน VAT') : null,
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final f in ['ALL', 'SEL', 'BELOW', 'STALE', 'NEW'])
              ImMasterFilterChip(
                label: switch (f) {
                  'SEL' => e ? 'Selected' : 'ที่เลือก',
                  'BELOW' => e ? 'Below cost' : 'ต่ำกว่าทุน',
                  'STALE' => e ? 'Old price changed' : 'ราคาเดิมเปลี่ยน',
                  'NEW' => e ? 'New price' : 'ราคาใหม่',
                  _ => e ? 'All' : 'ทั้งหมด',
                },
                on: _lineFilter == f,
                onTap: () => setState(() => _lineFilter = f),
              ),
            SizedBox(
              width: 200,
              height: 32,
              child: TextField(
                style: const TextStyle(fontSize: 12.5),
                decoration: InputDecoration(
                  hintText: e ? 'Search item' : 'ค้นหาสินค้า',
                  prefixIcon: const Icon(Icons.search, size: 16),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  border: const OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _lineQuery = v),
              ),
            ),
            if (ed) ...[
              kGhost(e ? 'Select all' : 'เลือกทั้งหมด', Icons.select_all, () => setState(() {
                    for (var i = 0; i < _lines.length; i++) {
                      _lines[i] = _lines[i].copyWith(isSelected: true);
                    }
                    _dirty = true;
                  })),
              kGhost(e ? 'Only changed' : 'เฉพาะที่เปลี่ยน', Icons.filter_alt_outlined, () => setState(() {
                    for (var i = 0; i < _lines.length; i++) {
                      final d = _lines[i];
                      _lines[i] = d.copyWith(isSelected: d.isNewItem ? d.newUnitPriceFc > 0 : d.percentChange != 0);
                    }
                    _dirty = true;
                  })),
            ],
            kGhost(e ? 'Export Excel' : 'ส่งออก Excel', Icons.file_download_outlined, _lines.isEmpty ? null : _exportExcel),
            if (ed) kGhost(e ? 'Import new prices' : 'นำเข้าราคาใหม่', Icons.file_upload_outlined, _lines.isEmpty ? null : _importExcel),
          ]),
        ),
        kTable(
          [
            const KCol('', 1),
            KCol(e ? 'Item' : 'สินค้า', 6),
            KCol(e ? 'Unit / min' : 'หน่วย / ขั้นต่ำ', 2),
            KCol(e ? 'Old price' : 'ราคาเดิม', 2, num: true),
            KCol(e ? 'New price' : 'ราคาใหม่', 3, num: true),
            const KCol('%', 2, num: true),
            KCol(e ? 'Cost' : 'ต้นทุน', 2, num: true),
            KCol(e ? 'Margin %' : 'กำไร %', 2, num: true),
          ],
          [
            for (final i in shown) _lineRow(i, ed, name),
          ],
          minWidth: 900,
          rowMinHeight: 40,
          rowColors: [
            for (final i in shown)
              _lines[i].stale ? const Color(0xFFFFF4DA) : (_lines[i].isSelected && _lines[i].belowCost ? const Color(0xFFFFF8F7) : null),
          ],
          empty: _lines.isEmpty
              ? (e ? 'No items yet — set the conditions and press Fetch items' : 'ยังไม่มีรายการ — ตั้งเงื่อนไขแล้วกดดึงข้อมูล')
              : (e ? 'No matching lines' : 'ไม่มีรายการที่ตรง'),
        ),
        if (idx.length > shown.length)
          Padding(
            padding: const EdgeInsets.all(10),
            child: Center(
              child: kGhost(e ? 'Show more (${idx.length - shown.length})' : 'แสดงเพิ่ม (${idx.length - shown.length})', Icons.expand_more,
                  () => setState(() => _lineLimit += 200)),
            ),
          ),
      ]),
    );
  }

  List<Widget> _lineRow(int i, bool ed, String Function(ImPriceChangeDetail) name) {
    final e = _isEnglish;
    final d = _lines[i];
    final pct = d.percentChange;
    final m = d.marginPct;
    final ctrl = _priceCtrls.putIfAbsent(_key(d), () => TextEditingController(text: _num(d.newUnitPriceFc)));
    return [
      SizedBox(
        height: 24,
        child: Checkbox(
          value: d.isSelected,
          visualDensity: VisualDensity.compact,
          onChanged: ed
              ? (v) => setState(() {
                    _lines[i] = d.copyWith(isSelected: v == true);
                    _dirty = true;
                  })
              : null,
        ),
      ),
      Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('${d.itemCode} ${name(d)}', style: const TextStyle(fontSize: 12.5), overflow: TextOverflow.ellipsis),
        if (d.isNewItem) ImKit.chip(e ? 'New' : 'ใหม่', ImKit.goldSoft, ImKit.amber),
        if (d.stale)
          Tooltip(
            message: e
                ? 'Another price change was approved first — reverse to draft and fetch again'
                : 'มีใบอื่นอนุมัติราคาก่อน — ถอยเป็นร่างแล้วดึงข้อมูลใหม่',
            child: ImKit.chip(
                '${e ? 'Old price changed' : 'ราคาเดิมเปลี่ยน'} ${d.oldUnitPriceFc == null ? '-' : scMoney(d.oldUnitPriceFc)} → ${d.currentOldPriceFc == null ? '-' : scMoney(d.currentOldPriceFc)}',
                ImKit.redSoft,
                ImKit.red),
          ),
      ]),
      kCell('${uomNameText(d.uomNameTh, d.uomNameEn, e, d.uomCode)} / ${scQty(d.minQty)}'),
      kCell(d.oldUnitPriceFc == null ? '' : scMoney(d.oldUnitPriceFc), mono: true),
      ed
          ? SizedBox(
              height: 30,
              child: TextField(
                controller: ctrl,
                enabled: d.isSelected,
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 12.5),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6), border: OutlineInputBorder()),
                onChanged: (v) => setState(() {
                  _lines[i] = _lines[i].copyWith(newUnitPriceFc: double.tryParse(v) ?? 0);
                  _dirty = true;
                }),
              ),
            )
          : kCell(scMoney(d.newUnitPriceFc), mono: true, bold: true),
      kCell(pct == 0 ? '' : '${pct > 0 ? '+' : ''}${pct.toStringAsFixed(1)}', mono: true, color: pct > 0 ? ImKit.ok : (pct < 0 ? ImKit.red : null)),
      kCell(d.unitCostFc == null ? '' : scMoney(d.unitCostFc), mono: true),
      kCell(m == null ? '' : m.toStringAsFixed(1), mono: true, bold: m != null && m < 0, color: m != null && m < 0 ? ImKit.red : null),
    ];
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final perm = MenuScope.of(context);
    final canCreate = perm?.canCreate ?? true;
    _canEdit = perm?.canEdit ?? true;
    final canApprove = perm?.canApprove ?? false;
    final canDelete = perm?.canDelete ?? true;
    return ImMasterShell(
      isEnglish: isEnglish,
      initialListWidth: 320,
      barActions: [
        IconButton(icon: const Icon(Icons.refresh), tooltip: isEnglish ? 'Refresh' : 'รีเฟรช', onPressed: _busy ? null : _loadList),
        if (canCreate)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: FilledButton.icon(
              onPressed: _busy ? null : _new,
              icon: const Icon(Icons.add, size: 16),
              label: Text(isEnglish ? 'New price change' : 'สร้างใบเปลี่ยนแปลงราคา'),
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: kInk),
            ),
          ),
      ],
      list: _list(canCreate),
      detail: _detail(canApprove, canDelete),
    );
  }
}
