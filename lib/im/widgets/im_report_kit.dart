// lib/im/widgets/im_report_kit.dart — ชิ้นส่วนรายงาน IM (user 2026-12-02, project_im_redesign_parts ส่วนที่ 1)
//   ใช้ส่วนกลางของรายงาน AR (ArCol/ArRow/ArReportResult/ArDateField/ArDateRangeCard/arNum…) ร่วมกันเหมือนชุด CM
//   ไฟล์นี้มีเฉพาะส่วนของสินค้า/คลัง:
//   - imReportGet: เรียก /api/im
//   - ImFilter + ImItemFilterCard + ImWarehouseFilterCard: ตัวกรองมาตรฐาน (ช่วงรหัส หลายกลุ่ม ประเภท วิธีคิดต้นทุน
//     หลายคลัง หลายสาขา หน่วยที่แสดง) — backend utils/imReportFilter.js
//   - showImStockCard: หน้าต่างบัญชีคุมสินค้าของสินค้า (ยอดยกมา + รายการ + คงเหลือ)
//   - imPendingDrafts: เอกสาร IM ร่างในช่วง (ไม่อยู่ในยอด)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import '../../ar/widgets/ar_report_kit.dart';
import '../../config/app_config.dart';
import '../../sa/models/sa_user_branch.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../models/im_item.dart';
import '../models/im_item_brand.dart';
import '../models/im_item_category.dart';
import '../services/im_item_brand_service.dart';
import '../models/im_warehouse.dart';
import '../services/im_item_category_service.dart';
import '../services/im_item_service.dart';
import '../services/im_warehouse_service.dart';
import 'im_master_kit.dart';

export '../../ar/widgets/ar_report_kit.dart'
    show ArCol, ArFmt, ArRow, ArRowKind, ArReportResult, ArReportResultState, ArDateField, ArDateRangeCard, ArLookup, arNum, arMoney, arDmy, arYmd, arDate, arFmt;

/// GET จาก /api/im พร้อม query — คืน JSON ที่ decode แล้ว
Future<dynamic> imReportGet(String path, Map<String, String> params) async {
  final headers = await AuthService().getAuthHeader();
  final uri = Uri.parse('${AppConfig.apiIm}/$path').replace(queryParameters: params.isEmpty ? null : params);
  final res = await http.get(uri, headers: headers);
  if (res.statusCode != 200) {
    String msg = res.body;
    try {
      final j = jsonDecode(res.body);
      msg = (j['error'] ?? j['message'] ?? res.body).toString();
    } catch (_) {}
    throw Exception(msg);
  }
  return jsonDecode(res.body);
}

/// เอกสาร IM ที่ยังเป็นร่างในช่วง (ไม่อยู่ในยอดของรายงาน)
Future<int> imPendingDrafts(Map<String, String> params) async {
  try {
    final j = await imReportGet('im_report/pending_drafts', params);
    return (j['count'] as num?)?.toInt() ?? 0;
  } catch (_) {
    return 0;
  }
}

/// จำนวนตามทศนิยมที่จำเป็น (ไม่เกิน 6 ตำแหน่ง)
String imQty(dynamic v) {
  final d = arNum(v);
  if (d.abs() < 0.0000005) return '';
  var s = d.toStringAsFixed(d == d.roundToDouble() ? 0 : 6);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  final neg = s.startsWith('-');
  final parts = (neg ? s.substring(1) : s).split('.');
  final ip = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '${neg ? '-' : ''}$ip${parts.length > 1 ? '.${parts[1]}' : ''}';
}

String imItemTypeName(String t, bool e) => switch (t) {
      'SERVICE' => e ? 'Service' : 'บริการ',
      'NON_STOCK' => e ? 'Non-stock' : 'ไม่ใช่สต็อก',
      _ => e ? 'Stock' : 'สต็อก',
    };

String imCostingName(String c, bool e) => switch (c) {
      'FIFO' => 'FIFO',
      'AVG' => e ? 'Average' : 'ถัวเฉลี่ย',
      'SPECIFIC' => e ? 'Specific' : 'ระบุตัว',
      'STANDARD' => e ? 'Standard' : 'มาตรฐาน',
      _ => c,
    };

/// ชื่อประเภทเอกสาร (จากรายงาน: doc_name_thai / doc_name_eng)
String imDocName(Map<String, dynamic> r, bool e) =>
    e && '${r['doc_name_eng'] ?? ''}'.trim().isNotEmpty ? '${r['doc_name_eng']}' : '${r['doc_name_thai'] ?? r['doc_code'] ?? ''}';

String imName(Map<String, dynamic> r, String th, String en, bool e) =>
    e && '${r[en] ?? ''}'.trim().isNotEmpty ? '${r[en]}' : '${r[th] ?? ''}';

// ─── ตัวกรองมาตรฐาน ──────────────────────────────────────────────────────────
class ImFilter {
  final codeFrom = TextEditingController();
  final codeTo = TextEditingController();
  final Set<int> categories = {};
  // ยี่ห้อ (2026-12-20) — แสดงเฉพาะการ์ดที่เปิด showBrand (รายงานวิเคราะห์การขาย); 0 = ไม่ระบุยี่ห้อ
  final Set<int> brands = {};
  final Set<String> types = {'STOCK'};
  final Set<String> costing = {};
  final Set<int> warehouses = {};
  final Set<int> branches = {};
  String uomMode = 'base'; // base / report

  static List<ImItemCategory> categoryList = [];
  static List<ImItemBrand> brandList = [];
  static List<ImWarehouse> warehouseList = [];
  static bool _loaded = false;

  List<UserBranch> get allowedBranches => AuthService().allowedBranches;

  static Future<void> loadLookups({bool force = false}) async {
    if (_loaded && !force) return;
    try {
      categoryList = (await ImItemCategoryService().fetchActiveRows())..sort((a, b) => a.categoryCode.compareTo(b.categoryCode));
    } catch (_) {}
    try {
      brandList = await ImItemBrandService().fetchActiveRows();
    } catch (_) {}
    try {
      warehouseList = (await ImWarehouseService().fetchActiveRows())..sort((a, b) => a.warehouseCode.compareTo(b.warehouseCode));
    } catch (_) {}
    _loaded = true;
  }

  void dispose() {
    codeFrom.dispose();
    codeTo.dispose();
  }

  /// warehouse = ส่งคลัง/สาขา (รายงานสต็อก), branch = ส่งสาขา, uom = ส่งหน่วยที่แสดง
  Map<String, String> params({bool warehouse = true, bool branch = true, bool uom = true, bool items = true}) => {
        if (items && codeFrom.text.trim().isNotEmpty) 'item_code_from': codeFrom.text.trim(),
        if (items && codeTo.text.trim().isNotEmpty) 'item_code_to': codeTo.text.trim(),
        if (items && categories.isNotEmpty) 'category_ids': categories.join(','),
        if (items && brands.isNotEmpty) 'brand_ids': brands.join(','),
        if (items && types.isNotEmpty) 'item_types': types.join(','),
        if (items && costing.isNotEmpty) 'costing_methods': costing.join(','),
        if (warehouse && warehouses.isNotEmpty) 'warehouse_ids': warehouses.join(','),
        if (branch && branches.isNotEmpty) 'branch_ids': branches.join(','),
        if (uom && uomMode == 'report') 'uom_mode': 'report',
      };

  String label(bool e, {bool warehouse = true, bool items = true}) {
    final all = e ? 'All' : 'ทั้งหมด';
    final f = codeFrom.text.trim(), t = codeTo.text.trim();
    return <String>[
      if (items && (f.isNotEmpty || t.isNotEmpty)) '${e ? 'Item' : 'สินค้า'}: ${f.isEmpty ? all : f} - ${t.isEmpty ? all : t}',
      if (items && categories.isNotEmpty) '${e ? 'Category' : 'กลุ่ม'}: ${categoryList.where((c) => categories.contains(c.id)).map((c) => c.categoryCode).join(', ')}',
      if (items && brands.isNotEmpty)
        '${e ? 'Brand' : 'ยี่ห้อ'}: ${[for (final id in brands) id == 0 ? (e ? '(none)' : '(ไม่ระบุ)') : brandList.where((b) => b.id == id).map((b) => b.brandCode).join()].join(', ')}',
      if (items && types.isNotEmpty && types.length < 3) '${e ? 'Type' : 'ประเภท'}: ${types.map((x) => imItemTypeName(x, e)).join(', ')}',
      if (items && costing.isNotEmpty) '${e ? 'Costing' : 'ต้นทุน'}: ${costing.map((x) => imCostingName(x, e)).join(', ')}',
      if (warehouse && warehouses.isNotEmpty) '${e ? 'Warehouse' : 'คลัง'}: ${warehouseList.where((w) => warehouses.contains(w.id)).map((w) => w.warehouseCode).join(', ')}',
      if (branches.isNotEmpty) '${e ? 'Branch' : 'สาขา'}: ${allowedBranches.where((b) => branches.contains(b.branchId)).map((b) => b.branchCode).join(', ')}',
      if (uomMode == 'report') e ? 'report unit' : 'หน่วยรายงาน',
    ].join('  |  ');
  }

  Map<String, dynamic> toPreset() => {
        'cf': codeFrom.text,
        'ct': codeTo.text,
        'cat': categories.toList(),
        'brand': brands.toList(),
        'types': types.toList(),
        'cost': costing.toList(),
        'wh': warehouses.toList(),
        'br': branches.toList(),
        'uom': uomMode,
      };

  void applyPreset(Map<String, dynamic> p) {
    codeFrom.text = '${p['cf'] ?? ''}';
    codeTo.text = '${p['ct'] ?? ''}';
    void ints(Set<int> s, String k) => s
      ..clear()
      ..addAll(((p[k] as List?) ?? const []).map((x) => (x as num).toInt()));
    void strs(Set<String> s, String k) => s
      ..clear()
      ..addAll(((p[k] as List?) ?? const []).map((x) => '$x'));
    ints(categories, 'cat');
    ints(brands, 'brand');
    strs(types, 'types');
    strs(costing, 'cost');
    ints(warehouses, 'wh');
    ints(branches, 'br');
    uomMode = p['uom'] == 'report' ? 'report' : 'base';
  }
}

/// เลือกสินค้า (ค้นหารหัส/ชื่อ) — คืนรหัสสินค้า
Future<String?> imPickItem(BuildContext context, bool e) async {
  final ctrl = TextEditingController();
  List<ImItem> shown = [];
  var busy = false;
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        Future<void> search(String q) async {
          setD(() => busy = true);
          try {
            final l = await ImItemService().fetchRows(keyword: q.trim().isEmpty ? null : q.trim());
            setD(() => shown = l.take(200).toList());
          } catch (_) {}
          setD(() => busy = false);
        }

        if (shown.isEmpty && !busy && ctrl.text.isEmpty) Future.microtask(() => search(''));
        return AlertDialog(
          title: Text(e ? 'Select item' : 'เลือกสินค้า'),
          content: SizedBox(
            width: 560,
            height: 460,
            child: Column(children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: InputDecoration(hintText: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่อสินค้า', prefixIcon: const Icon(Icons.search), border: const OutlineInputBorder(), isDense: true),
                onSubmitted: search,
              ),
              const SizedBox(height: 8),
              Expanded(
                child: busy
                    ? const Center(child: CircularProgressIndicator())
                    : shown.isEmpty
                        ? Center(child: Text(e ? 'No items found' : 'ไม่พบสินค้า'))
                        : ListView.builder(
                            itemCount: shown.length,
                            itemBuilder: (_, i) => ListTile(
                                dense: true,
                                title: Text('${shown[i].itemCode}  ${e && (shown[i].itemNameEn ?? '').isNotEmpty ? shown[i].itemNameEn : shown[i].itemNameTh}'),
                                onTap: () => Navigator.pop(ctx, shown[i].itemCode)),
                          ),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Close' : 'ปิด'))],
        );
      },
    ),
  );
  ctrl.dispose();
  return r;
}

Widget _chips<T>(bool e, Set<T> sel, List<(T, String, String)> items, VoidCallback onChanged, {bool allClears = true}) => Wrap(spacing: 4, runSpacing: 4, children: [
      ReportChip(e ? 'All' : 'ทั้งหมด', sel.isEmpty, () {
        sel.clear();
        onChanged();
      }),
      for (final x in items)
        Tooltip(
          message: x.$3,
          child: ReportChip(x.$2, sel.contains(x.$1), () {
            sel.contains(x.$1) ? sel.remove(x.$1) : sel.add(x.$1);
            if (allClears && sel.length == items.length) sel.clear();
            onChanged();
          }),
        ),
    ]);

/// การ์ดตัวกรองสินค้า
class ImItemFilterCard extends StatelessWidget {
  final ImFilter filter;
  final int no;
  final bool isEnglish;
  final VoidCallback onChanged;
  final bool showType, showCosting;
  /// ตัวกรองยี่ห้อ — เปิดเฉพาะรายงานที่ backend กรอง brand_ids ได้ (รายงานวิเคราะห์การขายบน v_sales_line)
  final bool showBrand;
  const ImItemFilterCard({super.key, required this.filter, required this.no, required this.isEnglish, required this.onChanged, this.showType = true, this.showCosting = true, this.showBrand = false});

  Widget _code(BuildContext context, TextEditingController c, String hint) => TextField(
        controller: c,
        style: const TextStyle(fontSize: 12.5),
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          suffixIcon: InkWell(
            onTap: () async {
              final code = await imPickItem(context, isEnglish);
              if (code != null) {
                c.text = code;
                onChanged();
              }
            },
            child: const Icon(Icons.search, size: 16),
          ),
          suffixIconConstraints: const BoxConstraints(minWidth: 26, minHeight: 20),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final f = filter;
    return ReportFilterCard(no: no, title: e ? 'Items' : 'สินค้า', color: ImKit.gParty, children: [
      ReportLabel(e ? 'Item code from – to' : 'รหัสสินค้า ตั้งแต่ – ถึง'),
      Row(children: [Expanded(child: _code(context, f.codeFrom, e ? 'From' : 'ตั้งแต่')), const SizedBox(width: 6), Expanded(child: _code(context, f.codeTo, e ? 'To' : 'ถึง'))]),
      if (ImFilter.categoryList.isNotEmpty) ...[
        ReportLabel(e ? 'Categories (incl. sub-categories)' : 'กลุ่มสินค้า (รวมกลุ่มย่อย)'),
        _chips<int>(e, f.categories, [
          for (final c in ImFilter.categoryList)
            (c.id, c.categoryCode, e && (c.categoryNameEn ?? '').isNotEmpty ? c.categoryNameEn! : c.categoryNameTh),
        ], onChanged, allClears: false),
      ],
      if (showBrand && ImFilter.brandList.isNotEmpty) ...[
        ReportLabel(e ? 'Brands' : 'ยี่ห้อสินค้า'),
        _chips<int>(e, f.brands, [
          for (final b in ImFilter.brandList) (b.id, b.brandCode, b.displayName(e)),
          (0, e ? '(none)' : '(ไม่ระบุ)', e ? 'Items without a brand' : 'สินค้าที่ไม่ได้ระบุยี่ห้อ'),
        ], onChanged),
      ],
      if (showType) ...[
        ReportLabel(e ? 'Item type' : 'ประเภทสินค้า'),
        _chips<String>(e, f.types, [for (final t in const ['STOCK', 'SERVICE', 'NON_STOCK']) (t, imItemTypeName(t, e), t)], onChanged),
      ],
      if (showCosting) ...[
        ReportLabel(e ? 'Costing method' : 'วิธีคิดต้นทุน'),
        _chips<String>(e, f.costing, [for (final t in const ['FIFO', 'AVG', 'SPECIFIC', 'STANDARD']) (t, imCostingName(t, e), t)], onChanged),
      ],
    ]);
  }
}

/// การ์ดตัวกรองคลัง / สาขา / หน่วยที่แสดง
class ImWarehouseFilterCard extends StatelessWidget {
  final ImFilter filter;
  final int no;
  final bool isEnglish;
  final VoidCallback onChanged;
  final bool showWarehouse, showUom;
  final String? branchLabel;
  const ImWarehouseFilterCard(
      {super.key, required this.filter, required this.no, required this.isEnglish, required this.onChanged, this.showWarehouse = true, this.showUom = true, this.branchLabel});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final f = filter;
    final ab = f.allowedBranches;
    return ReportFilterCard(no: no, title: showWarehouse ? (e ? 'Warehouses and branches' : 'คลังและสาขา') : (e ? 'Branches' : 'สาขา'), color: ImKit.gFin, children: [
      if (showWarehouse && ImFilter.warehouseList.isNotEmpty) ...[
        ReportLabel(e ? 'Warehouses' : 'คลัง'),
        _chips<int>(e, f.warehouses, [
          for (final w in ImFilter.warehouseList) (w.id, w.warehouseCode, e && (w.warehouseNameEn ?? '').isNotEmpty ? w.warehouseNameEn! : w.warehouseNameTh),
        ], onChanged),
      ],
      if (ab.isNotEmpty) ...[
        ReportLabel(branchLabel ?? (showWarehouse ? (e ? 'Branch of the warehouse (your branches)' : 'สาขาของคลัง (เฉพาะที่มีสิทธิ์)') : (e ? 'Branch of the document (your branches)' : 'สาขาของเอกสาร (เฉพาะที่มีสิทธิ์)'))),
        _chips<int>(e, f.branches, [for (final b in ab) (b.branchId, b.branchCode, b.branchNameThai)], onChanged),
      ],
      if (showUom) ...[
        ReportLabel(e ? 'Unit shown' : 'หน่วยที่แสดง'),
        ReportSeg<String>(options: [('base', e ? 'Base unit' : 'หน่วยหลัก'), ('report', e ? 'Report unit' : 'หน่วยรายงาน')], value: f.uomMode, onChanged: (v) {
          f.uomMode = v;
          onChanged();
        }),
      ],
    ]);
  }
}

// ─── หน้าต่างบัญชีคุมสินค้าของสินค้า ─────────────────────────────────────────────
Future<void> showImStockCard(BuildContext context,
        {required int itemId, required String code, required String name, required DateTime from, required DateTime to, Set<int> warehouses = const {}, required bool isEnglish}) =>
    showDialog(context: context, builder: (_) => _ImStockCardDialog(itemId: itemId, code: code, name: name, from: from, to: to, warehouses: warehouses, isEnglish: isEnglish));

class _ImStockCardDialog extends StatefulWidget {
  final int itemId;
  final String code, name;
  final DateTime from, to;
  final Set<int> warehouses;
  final bool isEnglish;
  const _ImStockCardDialog({required this.itemId, required this.code, required this.name, required this.from, required this.to, required this.warehouses, required this.isEnglish});

  @override
  State<_ImStockCardDialog> createState() => _ImStockCardDialogState();
}

class _ImStockCardDialogState extends State<_ImStockCardDialog> {
  late DateTime _from = widget.from, _to = widget.to;
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final j = await imReportGet('im_stock_movement_report', {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        'item_ids': '${widget.itemId}',
        'item_types': 'STOCK,SERVICE,NON_STOCK',
        if (widget.warehouses.isNotEmpty) 'warehouse_ids': widget.warehouses.join(','),
      });
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _loading = false;
      });
    } catch (ex) {
      if (mounted) {
        setState(() {
          _loading = false;
          _err = ex.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final th = ScreenTheme.of(context);
    Widget row(List<String> c, {bool b = false, Color? bg}) => Container(
          color: bg,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(children: [
            SizedBox(width: 90, child: Text(c[0], style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null))),
            SizedBox(width: 150, child: Text(c[1], overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null))),
            Expanded(child: Text(c[2], overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null))),
            for (final x in c.sublist(3))
              SizedBox(width: 100, child: Text(x, textAlign: TextAlign.right, style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null, fontFeatures: const [FontFeature.tabularFigures()]))),
          ]),
        );
    // จัดกลุ่มตามคลัง
    final byWh = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      byWh.putIfAbsent('${r['warehouse_code'] ?? ''}', () => []).add(r);
    }
    final body = <Widget>[];
    for (final g in byWh.entries) {
      final first = g.value.first;
      body.add(row(['', '', '${e ? 'Warehouse' : 'คลัง'} ${g.key} · ${e ? 'opening' : 'ยอดยกมา'}', '', '', imQty(first['opening_qty']), arMoney.format(arNum(first['opening_value']))],
          b: true, bg: const Color(0xFFF3F5F6)));
      for (final r in g.value.where((x) => x['doc_no'] != null)) {
        final q = arNum(r['qty']);
        body.add(row([
          arDate(r['doc_date']),
          '${r['doc_no'] ?? ''}',
          imDocName(r, e),
          q > 0 ? imQty(q) : '',
          q < 0 ? imQty(-q) : '',
          imQty(r['running_qty']),
          arMoney.format(arNum(r['running_value'])),
        ]));
      }
    }
    return AlertDialog(
      titlePadding: EdgeInsets.zero,
      title: Container(
        color: th.strip,
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(children: [
          Expanded(child: Text('${widget.code}  ${widget.name}', style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold))),
          IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.pop(context)),
        ]),
      ),
      content: SizedBox(
        width: 880,
        height: 480,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(e ? 'Stock card' : 'บัญชีคุมสินค้า', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 12),
            SizedBox(width: 140, child: ArDateField('', _from, (d) {
              if (d != null) {
                _from = d;
                _load();
              }
            })),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Text('–')),
            SizedBox(width: 140, child: ArDateField('', _to, (d) {
              if (d != null) {
                _to = d;
                _load();
              }
            })),
          ]),
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              decoration: BoxDecoration(border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
              clipBehavior: Clip.antiAlias,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _err != null
                      ? Center(child: Text(_err!, style: const TextStyle(color: ImKit.red)))
                      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          row([e ? 'Date' : 'วันที่', e ? 'Doc no.' : 'เลขที่', e ? 'Type' : 'ประเภท', e ? 'In' : 'รับ', e ? 'Out' : 'จ่าย', e ? 'Balance' : 'คงเหลือ', e ? 'Value' : 'มูลค่า'],
                              b: true, bg: const Color(0xFFF6F8FA)),
                          Expanded(
                            child: body.isEmpty
                                ? Center(child: Text(e ? 'No movements' : 'ไม่มีความเคลื่อนไหว', style: const TextStyle(color: ImKit.ink3)))
                                : ListView(children: body),
                          ),
                        ]),
            ),
          ),
        ]),
      ),
    );
  }
}
