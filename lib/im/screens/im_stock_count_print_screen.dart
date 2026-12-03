// lib/im/screens/im_stock_count_print_screen.dart — พิมพ์ใบตรวจนับ บนชุดรายงานกลาง (user 2026-12-03, IM ส่วนที่ 2 ข้อ 10-11)
//   ซ้าย: ใบตรวจนับ / ตำแหน่ง (รวมตำแหน่งย่อย, ขึ้นหน้าใหม่ทุกตำแหน่ง, ตำแหน่งว่าง, เฉพาะที่ยังไม่นับ)
//         / รูปแบบ (เรียงตามรหัสหรือชื่อ, ช่องนับแยกหน่วย, ช่องลายเซ็น, แสดงยอดในระบบสำหรับหัวหน้า)
//   ขวา: ประวัติการพิมพ์ (ครั้งที่ วันที่ ผู้พิมพ์ ตำแหน่ง เหตุผล) + ตัวอย่างก่อนพิมพ์
//   พิมพ์/PDF บันทึกประวัติก่อนทุกครั้ง (PUT /:id/print_count) — พิมพ์ซ้ำต้องระบุเหตุผล
//   ท้ายแต่ละตำแหน่งมีช่อง "สินค้าที่พบเพิ่ม" ให้เขียนสินค้าที่ไม่อยู่ในใบ
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../../utils/file_download.dart';
import '../../widgets/zoomable_pdf_preview.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_stock_count_kit.dart';

class ImStockCountPrintScreen extends StatefulWidget {
  const ImStockCountPrintScreen({super.key});

  @override
  State<ImStockCountPrintScreen> createState() => _State();
}

class _State extends State<ImStockCountPrintScreen> {
  bool _isEnglish = false;
  Company? _company;
  String _userName = '';

  List<Map<String, dynamic>> _counts = [];
  int? _countId;
  Map<String, dynamic>? _d;
  bool _loading = false, _busy = false, _shown = false;
  int _version = 0;

  int? _loc; // null = ทุกตำแหน่ง
  bool _pagePerLoc = true;
  bool _emptyLocs = false;
  bool _onlyUncounted = false;
  bool _sortByName = false;
  bool _unitCols = true;
  bool _signature = true;
  bool _showSystem = false;
  int _foundRows = 3;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
    } catch (_) {}
    try {
      final rows = await scFetchCounts(statuses: const ['Posted', 'Submitted', 'Approved']);
      if (mounted) setState(() => _counts = rows);
    } catch (err) {
      _snack('$err', error: true);
    }
  }

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red : null));
  }

  Future<void> _selectCount(int? id) async {
    setState(() {
      _countId = id;
      _d = null;
      _loc = null;
      _shown = false;
    });
    if (id == null) return;
    setState(() => _loading = true);
    try {
      final d = scMap(await scApi('GET', 'im_stock_count/$id'));
      if (mounted && _countId == id) setState(() => _d = d);
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _preview() {
    if (_d == null) {
      _snack(_isEnglish ? 'Please choose a count sheet' : 'กรุณาเลือกใบตรวจนับ', error: true);
      return;
    }
    setState(() {
      _shown = true;
      _version++;
    });
  }

  // ── ข้อมูลที่จะพิมพ์ ──
  List<Map<String, dynamic>> get _locations => scList(_d?['locations']);

  Set<int> _subtree(int root) {
    final kids = <int, List<int>>{};
    for (final l in _locations) {
      final p = l['parent_id'] as int?;
      if (p != null) kids.putIfAbsent(p, () => []).add(l['id'] as int);
    }
    final out = <int>{};
    void walk(int id) {
      out.add(id);
      for (final k in kids[id] ?? const <int>[]) {
        walk(k);
      }
    }

    walk(root);
    return out;
  }

  /// (ตำแหน่ง, บรรทัด) ตามลำดับการเดินนับ
  List<(Map<String, dynamic>?, List<Map<String, dynamic>>)> _groups(bool e) {
    final scope = _loc == null ? null : _subtree(_loc!);
    var lines = scList(_d?['details']).where((l) => scope == null || scope.contains(l['location_id'])).toList();
    if (_onlyUncounted) lines = lines.where((l) => l['counted_qty'] == null).toList();
    final by = <int?, List<Map<String, dynamic>>>{};
    for (final l in lines) {
      by.putIfAbsent(l['location_id'] as int?, () => []).add(l);
    }
    for (final g in by.values) {
      g.sort((a, b) => _sortByName
          ? scItemName(a, e).compareTo(scItemName(b, e))
          : '${a['item_code']}'.compareTo('${b['item_code']}') != 0
              ? '${a['item_code']}'.compareTo('${b['item_code']}')
              : '${a['lot_no'] ?? ''}${a['serial_no'] ?? ''}'.compareTo('${b['lot_no'] ?? ''}${b['serial_no'] ?? ''}'));
    }
    final locs = _locations
        .where((l) => l['location_type'] == 'BIN' && (scope == null || scope.contains(l['id'])) && (_emptyLocs || by.containsKey(l['id'])))
        .toList()
      ..sort((a, b) {
        final s = ((a['sort_order'] as int?) ?? 1 << 30).compareTo((b['sort_order'] as int?) ?? 1 << 30);
        return s != 0 ? s : '${a['location_code']}'.compareTo('${b['location_code']}');
      });
    final out = <(Map<String, dynamic>?, List<Map<String, dynamic>>)>[
      if (by.containsKey(null)) (null, by[null]!),
      for (final l in locs) (l, by[l['id']] ?? const []),
    ];
    // ตำแหน่งที่ไม่ใช่ BIN แต่มีบรรทัด (ข้อมูลเดิม)
    final shownIds = {for (final l in locs) l['id']};
    for (final k in by.keys.where((k) => k != null && !shownIds.contains(k))) {
      out.add((_locations.where((l) => l['id'] == k).firstOrNull, by[k]!));
    }
    return out;
  }

  String _optionsText() => [
        if (_onlyUncounted) 'uncounted',
        _sortByName ? 'by-name' : 'by-code',
        if (_showSystem) 'system-qty',
        if (_pagePerLoc) 'page-per-location',
      ].join(',');

  String _locLabel(bool e) {
    if (_loc == null) return e ? 'All locations' : 'ทุกตำแหน่ง';
    final l = _locations.where((x) => x['id'] == _loc).firstOrNull;
    return l == null ? '' : '${l['location_code']}';
  }

  // ── บันทึกประวัติก่อนพิมพ์ — พิมพ์ซ้ำต้องมีเหตุผล ──
  Future<int?> _logPrint(String channel) async {
    final e = _isEnglish;
    final printed = (_d?['print_count'] as num?)?.toInt() ?? 0;
    String? reason;
    if (printed > 0) {
      final ctrl = TextEditingController();
      reason = await showDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: Text(e ? 'Reprint (copy ${printed + 1})' : 'พิมพ์ซ้ำ (ครั้งที่ ${printed + 1})'),
            content: SizedBox(
              width: 420,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e ? 'This sheet was printed $printed time(s). Please give a reason.' : 'ใบนี้พิมพ์ไปแล้ว $printed ครั้ง กรุณาระบุเหตุผลการพิมพ์ซ้ำ',
                    style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  onChanged: (_) => setD(() {}),
                  decoration: InputDecoration(labelText: e ? 'Reason *' : 'เหตุผล *', border: const OutlineInputBorder(), isDense: true),
                ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Cancel' : 'ยกเลิก')),
              ElevatedButton(onPressed: ctrl.text.trim().isEmpty ? null : () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(e ? 'Print' : 'พิมพ์')),
            ],
          ),
        ),
      );
      ctrl.dispose();
      if (reason == null) return null;
    }
    try {
      final r = scMap(await scApi('PUT', 'im_stock_count/$_countId/print_count', body: {
        'reason': reason,
        'location_id': _loc,
        'location_code': _locLabel(e),
        'options': '$channel,${_optionsText()}',
      }));
      final n = (r['print_count'] as num).toInt();
      final d = scMap(await scApi('GET', 'im_stock_count/$_countId'));
      if (mounted) setState(() => _d = d);
      return n;
    } catch (err) {
      _snack('$err', error: true);
      return null;
    }
  }

  Future<void> _print() async {
    setState(() => _busy = true);
    try {
      final n = await _logPrint('print');
      if (n == null || !mounted) return;
      final bytes = await _pdf(PdfPageFormat.a4, printNo: n);
      if (!mounted) return;
      await printPdfWithTarget(context, 'im_stock_count_sheet', bytes, isEnglish: _isEnglish, name: '${_d?['count_no']}');
      setState(() => _version++);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _downloadPdf() async {
    setState(() => _busy = true);
    try {
      final n = await _logPrint('pdf');
      if (n == null) return;
      final bytes = await _pdf(PdfPageFormat.a4, printNo: n);
      await downloadFile(bytes, 'stock_count_${_d?['count_no']}_$n.pdf');
      if (mounted) setState(() => _version++);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── PDF ──
  Future<Uint8List> _pdf(PdfPageFormat format, {int? printNo}) async {
    final e = _isEnglish;
    final d = _d!;
    final no = printNo ?? (((d['print_count'] as num?)?.toInt() ?? 0) + 1);
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));
    final company = _company?.displayName(e) ?? '';
    final printedAt = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
    final groups = _groups(e);
    final doc = pw.Document();
    const small = pw.TextStyle(fontSize: 10);

    String unitName(Map<String, dynamic> u) => scUomName(u, e);
    // หน่วยสำหรับช่องนับ: หน่วยอื่น (ใหญ่ก่อน) + หน่วยของบรรทัด — คอลัมน์ตามจำนวนหน่วยสูงสุด (ไม่เกิน 3)
    var unitColN = 1;
    if (_unitCols) {
      for (final g in groups) {
        for (final l in g.$2) {
          final n = (l['count_units'] as List? ?? const []).length + 1;
          if (n > unitColN) unitColN = n;
        }
      }
      if (unitColN > 3) unitColN = 3;
    }
    List<String> unitsOf(Map<String, dynamic> l) {
      final base = scUomName(l, e);
      if (!_unitCols) return [base];
      final others = scList(l['count_units']).map(unitName).toList();
      final all = [...others, base];
      return all.length > unitColN ? all.sublist(all.length - unitColN) : all;
    }

    final headers = [
      e ? 'No.' : 'ลำดับ',
      e ? 'Item code' : 'รหัสสินค้า',
      e ? 'Item name' : 'ชื่อสินค้า',
      e ? 'Lot / Serial' : 'ล็อต / Serial',
      if (_showSystem) e ? 'System' : 'ยอดระบบ',
      for (var i = 0; i < unitColN; i++) _unitCols ? (e ? 'Qty ${i + 1}' : 'จำนวน ${i + 1}') : (e ? 'Counted' : 'ยอดนับ'),
      e ? 'Remark' : 'หมายเหตุ',
    ];
    final widths = <int, pw.TableColumnWidth>{
      0: const pw.FixedColumnWidth(26),
      1: const pw.FlexColumnWidth(2),
      2: const pw.FlexColumnWidth(4),
      3: const pw.FlexColumnWidth(1.8),
    };
    var ci = 4;
    if (_showSystem) widths[ci++] = const pw.FlexColumnWidth(1.2);
    for (var i = 0; i < unitColN; i++) {
      widths[ci++] = const pw.FlexColumnWidth(1.6);
    }
    widths[ci] = const pw.FlexColumnWidth(2);

    pw.Widget cell(String t, {bool b = false, pw.TextAlign align = pw.TextAlign.left}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
          child: pw.Text(t, textAlign: align, style: pw.TextStyle(fontSize: 10, fontWeight: b ? pw.FontWeight.bold : null)),
        );

    pw.Widget header(pw.Context ctx, String locText) => pw.Column(children: [
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Expanded(flex: 3, child: pw.Text(company, style: const pw.TextStyle(fontSize: 12))),
            pw.Expanded(
                flex: 5,
                child: pw.Text(e ? 'Physical Count Sheet' : 'ใบตรวจนับสต็อก',
                    textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))),
            pw.Expanded(flex: 3, child: pw.Text('${e ? 'Copy' : 'ครั้งที่พิมพ์'} $no', textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 11))),
          ]),
          pw.SizedBox(height: 3),
          pw.Row(children: [
            pw.Expanded(
              child: pw.Text(
                  '${e ? 'No.' : 'เลขที่'} ${d['count_no']}  |  ${e ? 'Count date' : 'วันที่ตรวจนับ'} ${scDmy(d['count_date'])}  |  ${e ? 'Warehouse' : 'คลัง'} ${scWhName(d, e)}  |  $locText',
                  style: const pw.TextStyle(fontSize: 11)),
            ),
            pw.Text(e ? 'Page ${ctx.pageNumber}/${ctx.pagesCount}' : 'หน้า ${ctx.pageNumber}/${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 10)),
          ]),
          pw.SizedBox(height: 6),
        ]);

    pw.Widget footer(pw.Context ctx) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 6),
          child: pw.Row(children: [
            if (_signature)
              pw.Expanded(
                child: pw.Text(
                    '${e ? 'Counted by' : 'ผู้นับ'} ____________________   ${e ? 'Checked by' : 'ผู้ตรวจ'} ____________________',
                    style: const pw.TextStyle(fontSize: 10)),
              )
            else
              pw.Spacer(),
            pw.Text('${e ? 'Printed by' : 'พิมพ์โดย'} $_userName  |  ${e ? 'Printed' : 'พิมพ์เมื่อ'} $printedAt', style: const pw.TextStyle(fontSize: 9)),
          ]),
        );

    pw.Widget table(Map<String, dynamic>? loc, List<Map<String, dynamic>> lines) {
      var i = 0;
      final rows = <pw.TableRow>[
        pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey300), children: [for (final h in headers) cell(h, b: true)]),
        for (final l in lines)
          () {
            final units = unitsOf(l);
            return pw.TableRow(children: [
              cell('${++i}'),
              cell('${l['item_code']}'),
              cell(scItemName(l, e)),
              cell(scLotSerial(l)),
              if (_showSystem) cell(scQty(l['system_qty']), align: pw.TextAlign.right),
              for (var k = 0; k < unitColN; k++)
                cell(k < units.length ? '........ ${units[k]}' : '', align: pw.TextAlign.right),
              cell(''),
            ]);
          }(),
        if (_foundRows > 0)
          pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey100), children: [
            cell(''),
            cell(e ? 'Found items (not on this sheet)' : 'สินค้าที่พบเพิ่ม (ไม่มีในใบ)', b: true),
            for (var k = 2; k < headers.length; k++) cell(''),
          ]),
        for (var r = 0; r < _foundRows; r++)
          pw.TableRow(children: [for (var k = 0; k < headers.length; k++) pw.SizedBox(height: 18)]),
      ];
      return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4, bottom: 3),
          child: pw.Text(
              loc == null
                  ? (e ? 'Location: (none)' : 'ตำแหน่ง: (ไม่ระบุ)')
                  : '${e ? 'Location' : 'ตำแหน่ง'}: ${loc['location_code']}  ${scName(loc, 'location_name', 'location_name_en', e)}   (${lines.length} ${e ? 'lines' : 'รายการ'})',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
        ),
        pw.Table(border: pw.TableBorder.all(width: 0.5), columnWidths: widths, children: rows),
        pw.SizedBox(height: 8),
      ]);
    }

    final theme = pw.ThemeData.withFont(base: font, bold: bold);
    final page = dotMatrixPage(format);
    if (groups.isEmpty) {
      doc.addPage(pw.MultiPage(
          pageFormat: page, theme: theme, margin: const pw.EdgeInsets.all(24),
          header: (c) => header(c, _locLabel(e)), footer: footer,
          build: (_) => [pw.Text(e ? 'No lines to print' : 'ไม่มีรายการให้พิมพ์', style: small)]));
    } else if (_pagePerLoc) {
      for (final g in groups) {
        final lt = g.$1 == null ? '-' : '${e ? 'Location' : 'ตำแหน่ง'} ${g.$1!['location_code']}';
        doc.addPage(pw.MultiPage(
            pageFormat: page, theme: theme, margin: const pw.EdgeInsets.all(24),
            header: (c) => header(c, lt), footer: footer, build: (_) => [table(g.$1, g.$2)]));
      }
    } else {
      doc.addPage(pw.MultiPage(
          pageFormat: page, theme: theme, margin: const pw.EdgeInsets.all(24),
          header: (c) => header(c, _locLabel(e)), footer: footer, build: (_) => [for (final g in groups) table(g.$1, g.$2)]));
    }
    return doc.save();
  }

  // ── หน้าจอ ──
  List<Widget> _filters(bool e) {
    final d = _d;
    final locs = [..._locations]..sort((a, b) {
        final s = ((a['sort_order'] as int?) ?? 1 << 30).compareTo((b['sort_order'] as int?) ?? 1 << 30);
        return s != 0 ? s : '${a['location_code']}'.compareTo('${b['location_code']}');
      });
    final depth = <int, int>{};
    int depthOf(Map<String, dynamic> l) {
      final id = l['id'] as int;
      if (depth.containsKey(id)) return depth[id]!;
      final p = locs.where((x) => x['id'] == l['parent_id']).firstOrNull;
      return depth[id] = p == null ? 0 : depthOf(p) + 1;
    }

    return [
      ReportFilterCard(no: 1, title: e ? 'Count sheet' : 'ใบตรวจนับ', color: ImKit.gDoc, children: [
        DropdownButtonFormField<int>(
          value: _counts.any((r) => r['id'] == _countId) ? _countId : null,
          isExpanded: true,
          isDense: true,
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
          hint: Text(e ? 'Choose a count sheet' : 'เลือกใบตรวจนับ', style: const TextStyle(fontSize: 12.5)),
          items: [
            for (final r in _counts)
              DropdownMenuItem(
                  value: r['id'] as int,
                  child: Text('${r['count_no']} · ${scDmy(r['count_date'])} · ${r['warehouse_code']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
          ],
          onChanged: _selectCount,
        ),
        if (d != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('${scStatusName('${d['status']}', e)} · ${e ? 'printed' : 'พิมพ์แล้ว'} ${d['print_count'] ?? 0} ${e ? 'times' : 'ครั้ง'}',
                style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
          ),
        if (_loading) const LinearProgressIndicator(),
      ]),
      ReportFilterCard(no: 2, title: e ? 'Location' : 'ตำแหน่ง', color: ImKit.gParty, children: [
        DropdownButtonFormField<int?>(
          value: _loc,
          isExpanded: true,
          isDense: true,
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
          items: [
            DropdownMenuItem<int?>(value: null, child: Text(e ? 'All locations' : 'ทุกตำแหน่ง', style: const TextStyle(fontSize: 12.5))),
            for (final l in locs)
              DropdownMenuItem<int?>(
                  value: l['id'] as int,
                  child: Text('${'   ' * depthOf(l)}${l['location_code']}  ${scName(l, 'location_name', 'location_name_en', e)}',
                      overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
          ],
          onChanged: (v) => setState(() => _loc = v),
        ),
        Text(e ? 'Sub-locations included' : 'รวมตำแหน่งย่อย', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ReportCheck(e ? 'New page for each location' : 'ขึ้นหน้าใหม่ทุกตำแหน่ง', _pagePerLoc, (v) => setState(() => _pagePerLoc = v)),
        ReportCheck(e ? 'Print locations without lines' : 'พิมพ์ตำแหน่งที่ไม่มีรายการด้วย', _emptyLocs, (v) => setState(() => _emptyLocs = v)),
        ReportCheck(e ? 'Only lines not counted yet' : 'เฉพาะรายการที่ยังไม่ได้นับ', _onlyUncounted, (v) => setState(() => _onlyUncounted = v)),
      ]),
      ReportFilterCard(no: 3, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gFin, children: [
        ReportLabel(e ? 'Sort by' : 'เรียงตาม'),
        ReportSeg<bool>(
          value: _sortByName,
          options: [(false, e ? 'Location > code' : 'ตำแหน่ง > รหัส'), (true, e ? 'Location > name' : 'ตำแหน่ง > ชื่อ')],
          onChanged: (v) => setState(() => _sortByName = v),
        ),
        ReportCheck(e ? 'Count columns per unit (case / pack / piece)' : 'ช่องนับแยกหน่วย (ลัง / แพ็ค / ชิ้น)', _unitCols, (v) => setState(() => _unitCols = v)),
        ReportCheck(e ? 'Signature lines (counter / checker)' : 'ช่องลายเซ็นผู้นับ / ผู้ตรวจ', _signature, (v) => setState(() => _signature = v)),
        ReportCheck(e ? 'Show system quantity (supervisor copy)' : 'แสดงยอดในระบบ (สำหรับหัวหน้า ปกติซ่อน)', _showSystem, (v) => setState(() => _showSystem = v)),
        ReportLabel(e ? 'Blank rows for found items' : 'บรรทัดว่างสำหรับสินค้าที่พบเพิ่ม'),
        ReportSeg<int>(value: _foundRows, options: const [(0, '0'), (3, '3'), (5, '5')], onChanged: (v) => setState(() => _foundRows = v)),
      ]),
    ];
  }

  Widget _history(bool e) {
    final logs = scList(_d?['print_logs']);
    const h = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2);
    Widget row(List<Widget> c, {bool head = false}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
              color: head ? const Color(0xFFF6F8FA) : null, border: const Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
          child: Row(children: [
            SizedBox(width: 50, child: c[0]),
            SizedBox(width: 130, child: c[1]),
            Expanded(flex: 2, child: c[2]),
            Expanded(flex: 2, child: c[3]),
            Expanded(flex: 4, child: c[4]),
          ]),
        );
    Text t(String s) => Text(s, style: const TextStyle(fontSize: 12.5), overflow: TextOverflow.ellipsis);
    return Container(
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
          child: Row(children: [
            Text(e ? 'Print history' : 'ประวัติการพิมพ์', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            const SizedBox(width: 8),
            Text(e ? 'a reprint needs a reason' : 'พิมพ์ซ้ำต้องระบุเหตุผล', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
          ]),
        ),
        row([Text(e ? 'Copy' : 'ครั้งที่', style: h), Text(e ? 'Date' : 'วันที่', style: h), Text(e ? 'By' : 'ผู้พิมพ์', style: h),
          Text(e ? 'Location' : 'ตำแหน่ง', style: h), Text(e ? 'Reason' : 'เหตุผล', style: h)], head: true),
        if (logs.isEmpty)
          Padding(padding: const EdgeInsets.all(12), child: Text(e ? 'Not printed yet' : 'ยังไม่เคยพิมพ์', style: const TextStyle(fontSize: 12.5, color: ImKit.ink3))),
        for (final l in logs)
          row([t('${l['print_no']}'), t(scDmyHm(l['printed_at'])), t('${l['printed_by'] ?? ''}'), t('${l['location_code'] ?? ''}'), t('${l['reason'] ?? ''}')]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final canPrint = menu?.canPrint ?? true;
    final d = _d;
    final next = ((d?['print_count'] as num?)?.toInt() ?? 0) + 1;
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: ReportShell(
        title: d == null ? (e ? 'Count sheet' : 'ใบตรวจนับ') : '${e ? 'Count sheet' : 'ใบตรวจนับ'} ${d['count_no']}',
        condition: _shown && d != null ? '${_locLabel(e)}${_onlyUncounted ? (e ? ' · not counted' : ' · ยังไม่นับ') : ''}' : '',
        generating: _loading,
        onGenerate: _preview,
        filters: _filters(e),
        actions: [
          if (_shown && d != null && canPrint) ...[
            ReportBarButton(e ? 'Print (copy $next)' : 'พิมพ์ (ครั้งที่ $next)', Icons.print, _busy ? null : _print),
            ReportBarButton('PDF', Icons.picture_as_pdf_outlined, _busy ? null : _downloadPdf),
          ],
        ],
        body: d == null || !_shown
            ? Center(child: Text(e ? 'Choose a count sheet and press Preview' : 'เลือกใบตรวจนับแล้วกด "แสดงตัวอย่าง"', style: const TextStyle(color: ImKit.ink2)))
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 8), child: _history(e)),
                Expanded(
                  child: Container(
                    color: Colors.grey[200],
                    child: ZoomablePdfPreview(
                      documentVersion: _version,
                      build: (f) => _pdf(f),
                      allowPrinting: false,
                      allowSharing: false,
                    ),
                  ),
                ),
              ]),
      ),
    );
  }
}
