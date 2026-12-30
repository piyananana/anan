// lib/mo/widgets/mo_shop_floor_kit.dart — ชิ้นส่วนร่วมของงานหน้าโรงงาน MO ส่วนที่ 2 (user 2026-12-04, project_mo_redesign_parts)
//   - moApi: เรียก /api/mo (JSON) — ข้อผิดพลาดคืนข้อความ message ของ backend
//   - MoShopFloorList: mixin รายการใบสั่งผลิตซ้าย (ค้นหา คลัง กำหนดเสร็จ ป้ายความคืบหน้า) ของหน้า เบิก/รับ/บันทึกเวลา/แตกสินค้าย่อย
//     backend: GET /mo_header/shop_floor/list?mode=issue|receipt|time|explode (moShopFloorController.js)
//   - moImDocTypes: ประเภทเอกสาร IM ที่ผู้ใช้มีสิทธิ์ตาม sys_doc_type ('90' เบิก / '95' รับ)
//   - showImDocViewForMo: เปิดเอกสาร IM แบบดูอย่างเดียว (จากประวัติเบิก/รับ)
//   - moHistoryCard: ตารางประวัติเบิก/รับของใบสั่งผลิต
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../im/services/im_transaction_service.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_stock_count_kit.dart';
import '../../im/widgets/im_transaction_detail_widget.dart';
import '../../sa/models/sa_module_document.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../im/widgets/im_print_set_dialog.dart';
import '../models/mo_header.dart';
import 'mo_report_kit.dart';

export '../../im/widgets/im_stock_count_kit.dart' show scApi, scMap, scList, scNum, scNumN, scQty, scMoney, scDmy, scYmd, scDate, scItemName, ScError;

/// เรียก /api/mo — body = JSON, query = พารามิเตอร์ URL
Future<dynamic> moApi(String method, String path, {Map<String, dynamic>? body, Map<String, String>? query}) async {
  final h = {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};
  final uri = Uri.parse('${AppConfig.apiMo}/$path').replace(queryParameters: query == null || query.isEmpty ? null : query);
  final b = body == null ? null : json.encode(body);
  final r = switch (method) {
    'POST' => await http.post(uri, headers: h, body: b),
    'PUT' => await http.put(uri, headers: h, body: b),
    'DELETE' => await http.delete(uri, headers: h, body: b),
    _ => await http.get(uri, headers: h),
  };
  dynamic d;
  try {
    d = r.body.isEmpty ? null : json.decode(r.body);
  } catch (_) {
    d = r.body;
  }
  if (r.statusCode >= 200 && r.statusCode < 300) return d;
  throw ScError(d is Map ? '${d['message'] ?? d['error'] ?? r.body}' : '$d', data: d is Map ? Map<String, dynamic>.from(d) : null);
}

/// ประเภทเอกสาร IM ที่ผู้ใช้มีสิทธิ์ของ sys_doc_type ที่ระบุ
Future<List<ModuleDocument>> moImDocTypes(String sysDocType) async {
  final all = await ImTransactionService().fetchDocTypesByUser();
  return [for (final d in all) if (d.isDocType && d.sysDocType == sysDocType) d];
}

/// เปิดเอกสาร IM แบบดูอย่างเดียวทับหน้าปัจจุบัน
Future<void> showImDocViewForMo(BuildContext context, {required int id, required String docNo, required bool isEnglish}) {
  final th = ScreenTheme.of(context);
  return Navigator.of(context).push(MaterialPageRoute(
    builder: (ctx) => Scaffold(
      appBar: AppBar(title: Text('${isEnglish ? 'Inventory document' : 'เอกสารสินค้า'}  $docNo'), backgroundColor: th.bar, foregroundColor: Colors.white),
      body: ImTransactionDetailWidget(transactionId: id, viewOnly: true, onSaveSuccess: () {}, onCancel: () => Navigator.pop(ctx), canDelete: false),
    ),
  ));
}

String moName(Map<String, dynamic> r, String th, String en, bool e) =>
    e && '${r[en] ?? ''}'.trim().isNotEmpty ? '${r[en]}' : '${r[th] ?? ''}';
String moUom(Map<String, dynamic> r, bool e, {String prefix = ''}) {
  final n = moName(r, '${prefix}uom_name_th', '${prefix}uom_name_en', e);
  return n.isNotEmpty ? n : '${r['${prefix}uom_code'] ?? ''}';
}

/// ป้ายสถานะใบสั่งผลิต
Widget moStatusChip(String s, bool e) => switch (s) {
      'Completed' => ImKit.chip(moHeaderStatusLabel(s, e), ImKit.okSoft, ImKit.ok),
      'InProgress' => ImKit.chip(moHeaderStatusLabel(s, e), ImKit.blueSoft, ImKit.blue),
      'Released' => ImKit.chip(moHeaderStatusLabel(s, e), ImKit.purSoft, ImKit.pur),
      'Cancelled' || 'Deleted' => ImKit.chip(moHeaderStatusLabel(s, e), ImKit.redSoft, ImKit.red),
      _ => ImKit.chip(moHeaderStatusLabel(s, e), ImKit.ro, ImKit.ink2),
    };

/// ป้ายสถานะเอกสาร IM ในประวัติ
Widget moImStatusChip(String s, bool e) => switch (s) {
      'Posted' => ImKit.chip(e ? 'Posted' : 'บันทึกแล้ว', ImKit.okSoft, ImKit.ok),
      'Void' => ImKit.chip(e ? 'Void' : 'ยกเลิก', ImKit.redSoft, ImKit.red),
      'Draft' => ImKit.chip(e ? 'Draft' : 'ร่าง', ImKit.goldSoft, ImKit.amber),
      _ => ImKit.chip(s, ImKit.ro, ImKit.ink2),
    };

// ---------------------------------------------------------------------------
// รายการใบสั่งผลิตซ้าย
// ---------------------------------------------------------------------------
mixin MoShopFloorList<T extends StatefulWidget> on State<T> {
  /// issue | receipt | time | explode
  String get sfMode;
  bool get sfEnglish;

  /// โหลดรายละเอียดของใบที่เลือก
  void sfOnSelect(int id);

  /// ป้ายกรอง: (key, ชื่อ, เงื่อนไข) — key แรก = ค่าเริ่มต้น, 'all' = ทั้งหมด
  List<(String, String, bool Function(Map<String, dynamic>))> sfFilters();
  List<Widget> sfChips(Map<String, dynamic> r);

  final sfSearch = TextEditingController();
  List<Map<String, dynamic>> sfRows = [];
  bool sfLoading = true;
  int? sfWarehouse;
  DateTime? sfDueTo;
  String? sfFilter;
  int? sfSelectedId;

  Map<String, dynamic>? get sfSelected => sfRows.where((r) => r['id'] == sfSelectedId).firstOrNull;

  @override
  void dispose() {
    sfSearch.dispose();
    super.dispose();
  }

  /// โหลดรายการใหม่ (เก็บใบที่เลือกไว้) — autoSelect = เลือกใบแรกตามตัวกรองถ้ายังไม่ได้เลือก
  Future<void> sfLoad({bool autoSelect = false}) async {
    setState(() => sfLoading = true);
    try {
      final rows = scList(await moApi('GET', 'mo_header/shop_floor/list', query: {'mode': sfMode}));
      if (!mounted) return;
      setState(() => sfRows = rows);
      if (autoSelect && sfSelectedId == null) {
        final first = sfShown.firstOrNull;
        if (first != null) {
          sfSelectedId = first['id'] as int;
          sfOnSelect(sfSelectedId!);
        }
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: ImKit.red));
    } finally {
      if (mounted) setState(() => sfLoading = false);
    }
  }

  List<Map<String, dynamic>> get sfShown {
    final filters = sfFilters();
    final f = filters.where((x) => x.$1 == (sfFilter ?? filters.first.$1)).firstOrNull;
    final q = sfSearch.text.trim().toLowerCase();
    return sfRows.where((r) {
      if (f != null && !f.$3(r)) return false;
      if (sfWarehouse != null && r['warehouse_id'] != sfWarehouse) return false;
      if (sfDueTo != null) {
        final d = scDate(r['due_date']);
        if (d != null && d.isAfter(sfDueTo!)) return false;
      }
      if (q.isEmpty) return true;
      return '${r['doc_no']} ${r['item_code'] ?? ''} ${r['item_name_th'] ?? ''} ${r['item_name_en'] ?? ''}'.toLowerCase().contains(q);
    }).toList();
  }

  Widget sfList() {
    final e = sfEnglish;
    final filters = sfFilters();
    final cur = sfFilter ?? filters.first.$1;
    final whs = <int, String>{};
    for (final r in sfRows) {
      if (r['warehouse_id'] != null) whs[r['warehouse_id'] as int] = '${r['warehouse_code'] ?? ''}';
    }
    final shown = sfShown;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: sfSearch,
        hint: e ? 'Search MO no. / item' : 'ค้นหา เลขที่ / สินค้า',
        onSearch: (_) => setState(() {}),
        trailing: IconButton(
          icon: const Icon(Icons.refresh, size: 18),
          tooltip: e ? 'Refresh' : 'โหลดใหม่',
          onPressed: () => sfLoad(),
        ),
        filters: [
          for (final f in filters)
            ImMasterFilterChip(
              label: '${f.$2} ${sfRows.where(f.$3).length}',
              on: cur == f.$1,
              onTap: () => setState(() => sfFilter = f.$1),
            ),
          if (whs.length > 1)
            ImMasterPopupFilter(
              label: e ? 'Warehouse' : 'คลัง',
              value: sfWarehouse?.toString(),
              valueLabel: sfWarehouse == null ? null : whs[sfWarehouse],
              options: [for (final w in whs.entries) ('${w.key}', w.value)],
              allLabel: e ? 'All warehouses' : 'ทุกคลัง',
              onChanged: (v) => setState(() => sfWarehouse = v == null ? null : int.tryParse(v)),
            ),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () async {
              final d = await showDatePicker(context: context, initialDate: sfDueTo ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
              setState(() => sfDueTo = d);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                  color: sfDueTo != null ? ScreenTheme.of(context).ink : Colors.white.withOpacity(0.65), borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(sfDueTo == null ? (e ? 'Due by' : 'กำหนดเสร็จถึง') : '${e ? 'Due by' : 'เสร็จถึง'} ${scDmy(scYmd(sfDueTo!))}',
                    style: TextStyle(fontSize: 12, color: sfDueTo != null ? Colors.white : ImKit.ink2)),
                if (sfDueTo != null) ...[
                  const SizedBox(width: 2),
                  InkWell(onTap: () => setState(() => sfDueTo = null), child: const Icon(Icons.close, size: 13, color: Colors.white)),
                ],
              ]),
            ),
          ),
        ],
        countText: e ? '${shown.length} MO(s)' : '${shown.length} ใบ',
      ),
      Expanded(
        child: sfLoading && sfRows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                for (final r in shown)
                  ImMasterListCard(
                    code: '${r['doc_no']}',
                    chips: [
                      ...sfChips(r),
                      if ((r['overdue_days'] ?? 0) > 0) ImKit.chip(e ? '${r['overdue_days']}d late' : 'เกิน ${r['overdue_days']} วัน', ImKit.redSoft, ImKit.red),
                    ],
                    name: '${r['item_code'] ?? ''} ${moName(r, 'item_name_th', 'item_name_en', e)}'.trim(),
                    meta: TextSpan(text: [
                      '${scQty(r['order_qty'])} ${moUom(r, e)}',
                      if (r['due_date'] != null) '${e ? 'due' : 'เสร็จ'} ${scDmy(r['due_date'])}',
                      '${r['warehouse_code'] ?? ''}',
                      moHeaderStatusLabel('${r['status']}', e),
                    ].where((s) => s.trim().isNotEmpty).join(' · ')),
                    selected: r['id'] == sfSelectedId,
                    onTap: () {
                      setState(() => sfSelectedId = r['id'] as int);
                      sfOnSelect(r['id'] as int);
                    },
                  ),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(e ? 'No manufacturing orders' : 'ไม่มีใบสั่งผลิต', style: const TextStyle(color: ImKit.ink3)),
                  ),
              ]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// ชิ้นส่วนฝั่งขวาที่ใช้ร่วมกัน (เรียกจาก State ที่ mix ImMasterKit)
// ---------------------------------------------------------------------------
mixin MoShopFloorDetail<T extends StatefulWidget> on ImMasterKit<T> {
  /// แถบหัวของใบสั่งผลิต
  Widget sfHeader(Map<String, dynamic> d, {required List<DocBarAction> acts, bool busy = false, List<Widget> extra = const []}) {
    final e = kitEnglish;
    return kHeaderBar(
      code: '${d['doc_no']}',
      title: '${d['bom_parent_item_code'] ?? ''} ${moName(d, 'bom_parent_item_name_th', 'bom_parent_item_name_en', e)}'.trim(),
      badges: [
        ImKit.chip('${e ? 'WH' : 'คลัง'} ${d['warehouse_code'] ?? ''}', Colors.white, kInk),
        moStatusChip('${d['status']}', e),
        ...extra,
      ],
      acts: acts,
      busy: busy,
    );
  }

  Widget sfLink(String text, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: kInk, decoration: TextDecoration.underline, fontFeatures: const [FontFeature.tabularFigures()])),
      );

  /// ประวัติเบิก/รับของใบสั่งผลิต — kinds = sys_doc_type ที่แสดง ('90', '95')
  Widget sfHistoryCard(List<Map<String, dynamic>> history, {required Set<String> kinds, required String title}) {
    final e = kitEnglish;
    final rows = history.where((h) => kinds.contains('${h['sys_doc_type']}')).toList();
    // ชุดพิมพ์ (user 2026-12-30): ไอคอนพิมพ์ท้ายเลขที่ ตามสิทธิ์พิมพ์ของเมนู
    final canPrint = MenuScope.of(context)?.canPrint ?? true;
    return kCard(
      title: title,
      count: e ? '${rows.length} document(s) · click the number to open' : '${rows.length} ใบ · กดเลขที่เพื่อเปิดเอกสาร',
      padding: EdgeInsets.zero,
      child: kTable(
        [
          KCol(e ? 'Date' : 'วันที่', 2),
          KCol(e ? 'Document' : 'เลขที่', 3),
          KCol(e ? 'Type' : 'ประเภท', 2),
          KCol(e ? 'Value' : 'มูลค่า', 2, num: true),
          KCol(e ? 'Lot' : 'ล็อต', 2),
          KCol(e ? 'Note' : 'หมายเหตุ', 4),
          KCol(e ? 'By' : 'ผู้บันทึก', 2),
          KCol(e ? 'Status' : 'สถานะ', 2),
        ],
        [
          for (final h in rows)
            [
              kCell(scDmy(h['doc_date'])),
              Row(children: [
                Flexible(child: sfLink('${h['doc_no']}', () => showImDocViewForMo(context, id: h['id'] as int, docNo: '${h['doc_no']}', isEnglish: e))),
                if (canPrint)
                  IconButton(
                    tooltip: e ? 'Print' : 'พิมพ์',
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    icon: const Icon(Icons.print_outlined),
                    onPressed: () => showImPrintSetDialog(context, module: 'IM', recordId: h['id'] as int),
                  ),
              ]),
              kCell('${h['sys_doc_type']}' == '90' ? (e ? 'Issue ${h['doc_code']}' : 'เบิก ${h['doc_code']}') : (e ? 'Receipt ${h['doc_code']}' : 'รับ ${h['doc_code']}')),
              kCell(scMoney(h['value_lc']), mono: true),
              kCell('${h['lots'] ?? ''}'),
              kCell([
                if ('${h['over_reasons'] ?? ''}'.isNotEmpty) '${e ? 'Over plan' : 'เกินแผน'}: ${h['over_reasons']}',
                if ('${h['description'] ?? ''}'.contains('Backflush')) e ? 'Auto from BOM' : 'อัตโนมัติตามสูตร',
              ].join(' · '), color: '${h['over_reasons'] ?? ''}'.isNotEmpty ? ImKit.amber : null),
              kCell('${h['created_by'] ?? ''}'),
              moImStatusChip('${h['status']}', e),
            ],
        ],
        minWidth: 820,
        empty: e ? 'No documents yet' : 'ยังไม่มีเอกสาร',
      ),
    );
  }

  /// ช่องตัวเลขเล็กในตาราง
  Widget sfNumField(TextEditingController c, {VoidCallback? onChanged, bool warn = false, String? hint}) => SizedBox(
        height: 32,
        child: TextField(
          controller: c,
          textAlign: TextAlign.right,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(fontSize: 12.5),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            border: const OutlineInputBorder(),
            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: warn ? ImKit.gold : const Color(0xFFC9D1CC))),
          ),
          onChanged: (_) {
            setState(() {});
            onChanged?.call();
          },
        ),
      );

  Widget sfTextField(TextEditingController c, String hint, {bool warn = false, VoidCallback? onChanged}) => SizedBox(
        height: 32,
        child: TextField(
          controller: c,
          style: const TextStyle(fontSize: 12.5),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: TextStyle(fontSize: 12, color: warn ? ImKit.red : ImKit.ink3),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            border: const OutlineInputBorder(),
            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: warn ? ImKit.red : const Color(0xFFC9D1CC))),
          ),
          onChanged: (_) {
            setState(() {});
            onChanged?.call();
          },
        ),
      );

  /// ประเภทเอกสาร + วันที่เอกสาร
  Widget sfDocRow({required List<ModuleDocument> types, required int? docId, required ValueChanged<int?> onDoc, required DateTime date,
      required ValueChanged<DateTime> onDate, String? dateLabel}) {
    final e = kitEnglish;
    return kRow([
      kDd<int>(e ? 'Document type *' : 'ประเภทเอกสาร *', docId, [for (final t in types) DropdownMenuItem(value: t.id, child: Text('${t.docCode} ${e && t.docNameEng.isNotEmpty ? t.docNameEng : t.docNameThai}', overflow: TextOverflow.ellipsis))],
          onDoc, auto: false),
      kDate(dateLabel ?? (e ? 'Document date *' : 'วันที่เอกสาร *'), date, (d) {
        if (d != null) onDate(d);
      }),
    ]);
  }

  /// ใช้ในหน้าที่ต้องเปิดใบสั่งผลิต
  void sfOpenMo(Map<String, dynamic> d) => showMoDocView(context, id: d['id'] as int, docNo: '${d['doc_no']}', isEnglish: kitEnglish);
}
