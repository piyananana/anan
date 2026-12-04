// lib/im/widgets/im_stock_count_kit.dart — ชิ้นส่วนร่วมของหน้าตรวจนับสต็อก 6 เมนู (user 2026-12-03, IM ส่วนที่ 2)
//   - scApi: เรียก /api/im (JSON) — ข้อผิดพลาดคืนข้อความ message ของ backend
//   - scStatusName / scStatusChip: ชื่อ/ป้ายสถานะ Draft → Posted → Submitted → Approved → Closed (+ Void / Deleted)
//   - scItemName / scLocName / scQty / scMoney / scDmy: แสดงผลสองภาษา
//   - ScSteps: แถบขั้นตอนพร้อมวันที่/ผู้ทำ, ScBar: แถบความคืบหน้า, ScCountCard: การ์ดใบตรวจนับในรายการซ้าย
//   - scLocTree: ผังตำแหน่ง > จำนวนบรรทัดที่นับแล้ว/ทั้งหมด (รวมตำแหน่งย่อย)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../utils/file_download.dart';
import 'im_master_kit.dart';

/// เรียก /api/im — body = JSON, query = พารามิเตอร์ URL
Future<dynamic> scApi(String method, String path, {Map<String, dynamic>? body, Map<String, String>? query}) async {
  final h = {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};
  final uri = Uri.parse('${AppConfig.apiIm}/$path').replace(queryParameters: query == null || query.isEmpty ? null : query);
  final b = body == null ? null : json.encode(body);
  final r = switch (method) {
    'POST' => await http.post(uri, headers: h, body: b),
    'PUT' => await http.put(uri, headers: h, body: b),
    'DELETE' => await http.delete(uri, headers: h, body: b),
    _ => await http.get(uri, headers: h),
  };
  if (r.statusCode == 401) {
    AuthService().logout();
    throw ScError('Unauthorized');
  }
  dynamic d;
  try {
    d = r.body.isEmpty ? null : json.decode(r.body);
  } catch (_) {
    d = r.body;
  }
  if (r.statusCode >= 200 && r.statusCode < 300) return d;
  throw ScError(d is Map ? '${d['message'] ?? d['error'] ?? r.body}' : '$d', data: d is Map ? Map<String, dynamic>.from(d) : null);
}

class ScError implements Exception {
  final String message;
  final Map<String, dynamic>? data;
  ScError(this.message, {this.data});
  @override
  String toString() => message;
}

/// ดาวน์โหลดไฟล์จาก /api/im (Excel ใบตรวจนับ)
Future<void> scDownload(String path, Map<String, String> query, String fileName) async {
  final h = await AuthService().getAuthHeader();
  final r = await http.get(Uri.parse('${AppConfig.apiIm}/$path').replace(queryParameters: query), headers: h);
  if (r.statusCode != 200) {
    String m = r.body;
    try {
      m = '${json.decode(r.body)['message']}';
    } catch (_) {}
    throw ScError(m);
  }
  await downloadFile(r.bodyBytes, fileName);
}

Map<String, dynamic> scMap(dynamic x) => Map<String, dynamic>.from(x as Map);
List<Map<String, dynamic>> scList(dynamic x) => [for (final r in (x as List? ?? const [])) scMap(r)];
double scNum(dynamic v) => v is num ? v.toDouble() : (double.tryParse(v?.toString() ?? '') ?? 0);
double? scNumN(dynamic v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse(v.toString()));

final _qtyFmt = NumberFormat('#,##0.######', 'en_US');
final scMoneyFmt = NumberFormat('#,##0.00', 'en_US');
final scDmyFmt = DateFormat('dd/MM/yyyy');

/// จำนวน (ทศนิยมตามจริงไม่เกิน 6) — 0 แสดง "0", null แสดงว่าง
String scQty(dynamic v) {
  final d = scNumN(v);
  if (d == null) return '';
  return d < 0 ? '-${_qtyFmt.format(-d)}' : _qtyFmt.format(d);
}

String scMoney(dynamic v) => scMoneyFmt.format(scNum(v));
String scSigned(double v) => v > 0 ? '+${scMoneyFmt.format(v)}' : scMoneyFmt.format(v);

/// 'YYYY-MM-DD' หรือ ISO → dd/MM/yyyy
String scDmy(dynamic v) {
  if (v == null || '$v'.isEmpty) return '';
  final s = '$v';
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
  if (m != null) return '${m[3]}/${m[2]}/${m[1]}';
  final d = DateTime.tryParse(s)?.toLocal();
  return d == null ? s : scDmyFmt.format(d);
}

String scDmyHm(dynamic v) {
  final d = DateTime.tryParse('${v ?? ''}')?.toLocal();
  return d == null ? '' : DateFormat('dd/MM/yyyy HH:mm').format(d);
}

DateTime? scDate(dynamic v) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('${v ?? ''}');
  return m == null ? null : DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

String scYmd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

String scName(Map<String, dynamic> r, String th, String en, bool e) =>
    e && '${r[en] ?? ''}'.trim().isNotEmpty ? '${r[en]}' : '${r[th] ?? ''}';
String scItemName(Map<String, dynamic> r, bool e) =>
    e && '${r['item_name_en'] ?? ''}'.trim().isNotEmpty ? '${r['item_name_en']}' : '${r['item_name_th'] ?? r['item_name'] ?? ''}';
String scWhName(Map<String, dynamic> r, bool e) => '${r['warehouse_code'] ?? ''} ${scName(r, 'warehouse_name_th', 'warehouse_name_en', e)}'.trim();
String scUomName(Map<String, dynamic> r, bool e) =>
    e && '${r['uom_name_en'] ?? ''}'.isNotEmpty ? '${r['uom_name_en']}' : '${r['uom_name_th'] ?? r['uom_code'] ?? ''}';
String scLotSerial(Map<String, dynamic> r) => [
      if ('${r['lot_no'] ?? ''}'.isNotEmpty) '${r['lot_no']}',
      if ('${r['serial_no'] ?? ''}'.isNotEmpty) '${r['serial_no']}',
    ].join(' / ');

// ─── สถานะ ─────────────────────────────────────────────────────────────────
const scOpenStatuses = ['Draft', 'Posted', 'Submitted', 'Approved'];

String scStatusName(String s, bool e) => switch (s) {
      'Draft' => e ? 'Draft' : 'ร่าง',
      'Posted' => e ? 'Counting' : 'กำลังนับ',
      'Submitted' => e ? 'Awaiting approval' : 'รออนุมัติ',
      'Approved' => e ? 'Approved' : 'อนุมัติแล้ว',
      'Closed' => e ? 'Closed' : 'ปิดแล้ว',
      'Void' => e ? 'Void' : 'ยกเลิก',
      'Deleted' => e ? 'Deleted' : 'ลบแล้ว',
      _ => s,
    };

Widget scStatusChip(String s, bool e) => switch (s) {
      'Draft' => ImKit.chip(scStatusName(s, e), ImKit.ro, ImKit.ink2),
      'Posted' => ImKit.chip(scStatusName(s, e), ImKit.blueSoft, ImKit.blue),
      'Submitted' => ImKit.chip(scStatusName(s, e), ImKit.goldSoft, ImKit.amber),
      'Approved' => ImKit.chip(scStatusName(s, e), ImKit.purSoft, ImKit.pur),
      'Closed' => ImKit.chip(scStatusName(s, e), ImKit.okSoft, ImKit.ok),
      _ => ImKit.chip(scStatusName(s, e), ImKit.redSoft, ImKit.red),
    };

/// ขอบเขตการนับเป็นข้อความ (ไม่ระบุ = ทั้งคลัง)
String scScopeText(Map<String, dynamic> h, bool e, {Map<int, String>? categoryCodes}) {
  final parts = <String>[
    if (h['scope_location_id'] != null) '${e ? 'location' : 'ตำแหน่ง'} ${h['scope_location_code'] ?? h['scope_location_id']}',
    if ('${h['scope_category_ids'] ?? ''}'.isNotEmpty)
      '${e ? 'category' : 'กลุ่ม'} ${'${h['scope_category_ids']}'.split(',').map((x) => categoryCodes?[int.tryParse(x)] ?? x).join(', ')}',
    if ('${h['scope_item_code_from'] ?? ''}'.isNotEmpty || '${h['scope_item_code_to'] ?? ''}'.isNotEmpty)
      '${e ? 'item' : 'รหัส'} ${h['scope_item_code_from'] ?? ''}-${h['scope_item_code_to'] ?? ''}',
  ];
  return parts.isEmpty ? (e ? 'Whole warehouse' : 'นับทั้งคลัง') : '${e ? 'Partial' : 'นับบางส่วน'}: ${parts.join(', ')}';
}

// ─── แถบขั้นตอน ────────────────────────────────────────────────────────────
class ScStep {
  final String label;
  final String sub;
  final int state; // 0 ยังไม่ถึง, 1 ขั้นปัจจุบัน, 2 ผ่านแล้ว
  const ScStep(this.label, this.sub, this.state);
}

class ScSteps extends StatelessWidget {
  final List<ScStep> steps;
  const ScSteps(this.steps, {super.key});

  @override
  Widget build(BuildContext context) {
    Widget node(ScStep s) {
      final c = switch (s.state) { 2 => ImKit.ok, 1 => ImKit.gold, _ => const Color(0xFFD5DBE0) };
      return Column(children: [
        Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: c,
            shape: BoxShape.circle,
            boxShadow: s.state == 1 ? [const BoxShadow(color: ImKit.goldSoft, spreadRadius: 3)] : null,
          ),
          child: s.state == 2 ? const Icon(Icons.check, size: 13, color: Colors.white) : null,
        ),
        const SizedBox(height: 4),
        Text(s.label, textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, fontWeight: s.state == 1 ? FontWeight.w600 : null, color: s.state == 0 ? ImKit.ink3 : (s.state == 2 ? ImKit.ok : null))),
        if (s.sub.isNotEmpty) Text(s.sub, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: ImKit.ink3)),
      ]);
    }

    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < steps.length; i++) ...[
        if (i > 0)
          Expanded(
            flex: 1,
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Container(height: 2, color: steps[i].state > 0 ? ImKit.ok : const Color(0xFFD5DBE0)),
            ),
          ),
        Expanded(flex: 3, child: node(steps[i])),
      ],
    ]);
  }
}

/// ขั้นตอนของใบตรวจนับจากหัวเอกสาร
List<ScStep> scStepsOf(Map<String, dynamic> h, bool e) {
  final s = '${h['status']}';
  const order = ['Draft', 'Posted', 'Submitted', 'Approved', 'Closed'];
  final idx = order.indexOf(s);
  String who(String at, String by) {
    final d = scDmy(h[at]);
    return [if (d.isNotEmpty) d.substring(0, 5), if ('${h[by] ?? ''}'.isNotEmpty) '${h[by]}'].join(' ');
  }

  int st(int i) => idx < 0 ? 0 : (i < idx ? 2 : (i == idx ? (i == 4 ? 2 : 1) : 0));
  final printed = (h['print_count'] as num?)?.toInt() ?? 0;
  return [
    ScStep(e ? 'Draft' : 'ร่าง', who('created_at', 'created_by'), idx >= 0 ? 2 : 0),
    ScStep(e ? 'Posted (counting)' : 'บันทึกใบ (เริ่มนับ)',
        idx >= 1 ? [who('posted_at', 'posted_by'), if (printed > 0) e ? 'printed $printed' : 'พิมพ์ $printed ครั้ง'].where((x) => x.isNotEmpty).join(' · ') : '',
        st(1)),
    ScStep(e ? 'Submitted' : 'ส่งขออนุมัติ', idx >= 2 ? who('submitted_at', 'submitted_by') : '', st(2)),
    ScStep(e ? 'Approved' : 'อนุมัติ', idx >= 3 ? who('approved_at', 'approved_by') : '', st(3)),
    ScStep(e ? 'Adjusted' : 'บันทึกปรับยอด', idx >= 4 ? [who('closed_at', 'closed_by'), '${h['im_transaction_doc_no'] ?? ''}'].where((x) => x.isNotEmpty).join(' · ') : '', st(4)),
  ];
}

// ─── แถบความคืบหน้า ─────────────────────────────────────────────────────────
class ScBar extends StatelessWidget {
  final double frac;
  final double? width;
  final Color? color;
  const ScBar(this.frac, {super.key, this.width, this.color});

  @override
  Widget build(BuildContext context) {
    final f = frac.isNaN ? 0.0 : frac.clamp(0.0, 1.0);
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Container(
        height: 8,
        color: const Color(0xFFE3E8EC),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(widthFactor: f, child: Container(color: color ?? (f >= 1 ? ImKit.ok : ImKit.gParty))),
      ),
    );
    return width == null ? bar : SizedBox(width: width, child: bar);
  }
}

/// การ์ดใบตรวจนับในรายการซ้าย — เลขที่ + สถานะ, วันที่ · คลัง, ขอบเขต, ความคืบหน้า
class ScCountCard extends StatelessWidget {
  final Map<String, dynamic> row;
  final bool selected;
  final bool isEnglish;
  final VoidCallback onTap;
  final String? extra;
  const ScCountCard({super.key, required this.row, required this.selected, required this.isEnglish, required this.onTap, this.extra});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final total = (row['line_count'] as num?)?.toInt() ?? 0;
    final counted = (row['counted_count'] as num?)?.toInt() ?? 0;
    final status = '${row['status']}';
    final showBar = status == 'Posted' && total > 0;
    return Padding(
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
              border: Border.all(color: selected ? ImKit.gold : Colors.transparent, width: selected ? 1.5 : 1),
              boxShadow: selected ? [BoxShadow(color: ImKit.gold.withOpacity(0.25), spreadRadius: 2)] : null,
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text('${row['count_no']}',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ScreenTheme.of(context).ink,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                ),
                scStatusChip(status, e),
              ]),
              const SizedBox(height: 2),
              Text('${scDmy(row['count_date'])} · ${scWhName(row, e)}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              Text(extra ?? scScopeText(row, e), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
              if (showBar) ...[
                const SizedBox(height: 4),
                Row(children: [
                  Expanded(child: ScBar(counted / total)),
                  const SizedBox(width: 6),
                  Text(counted >= total ? (e ? 'all $total counted' : 'นับครบ $total') : (e ? '$counted/$total counted' : 'นับแล้ว $counted/$total'),
                      style: const TextStyle(fontSize: 11, color: ImKit.ink2)),
                ]),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// รายการใบตรวจนับ (GET /im_stock_count) — statuses ว่าง = ทุกสถานะยกเว้นลบ
Future<List<Map<String, dynamic>>> scFetchCounts({Iterable<String> statuses = const [], String? q}) async =>
    scList(await scApi('GET', 'im_stock_count', query: {
      if (statuses.isNotEmpty) 'statuses': statuses.join(','),
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
    }));

// ─── ผังตำแหน่ง + ความคืบหน้า ─────────────────────────────────────────────────
class ScLocNode {
  final int? id;
  final String code;
  final String name;
  final String type;
  final int depth;
  int total = 0;
  int counted = 0;
  ScLocNode(this.id, this.code, this.name, this.type, this.depth);
  double get frac => total == 0 ? 0 : counted / total;
}

/// แปลงตำแหน่งของคลัง + บรรทัดตรวจนับเป็นรายการต้นไม้ (เรียงลำดับแสดงผล) นับรวมตำแหน่งย่อย
/// แสดงเฉพาะตำแหน่งที่มีบรรทัดในต้นไม้ย่อย; บรรทัดไม่มีตำแหน่ง = แถว "(ไม่ระบุตำแหน่ง)"
List<ScLocNode> scLocTree(List<Map<String, dynamic>> locations, List<Map<String, dynamic>> lines, bool e) {
  final byParent = <int?, List<Map<String, dynamic>>>{};
  final ids = {for (final l in locations) l['id'] as int};
  for (final l in locations) {
    final p = l['parent_id'] as int?;
    byParent.putIfAbsent(p != null && ids.contains(p) ? p : null, () => []).add(l);
  }
  final own = <int?, (int, int)>{};
  for (final d in lines) {
    final k = d['location_id'] as int?;
    final c = own[k] ?? (0, 0);
    own[k] = (c.$1 + 1, c.$2 + (d['counted_qty'] != null ? 1 : 0));
  }
  final out = <ScLocNode>[];
  (int, int) walk(Map<String, dynamic> l, int depth) {
    final node = ScLocNode(l['id'] as int, '${l['location_code']}', scName(l, 'location_name', 'location_name_en', e), '${l['location_type'] ?? ''}', depth);
    final at = out.length;
    out.add(node);
    var t = own[node.id]?.$1 ?? 0, c = own[node.id]?.$2 ?? 0;
    for (final ch in byParent[node.id] ?? const <Map<String, dynamic>>[]) {
      final r = walk(ch, depth + 1);
      t += r.$1;
      c += r.$2;
    }
    node.total = t;
    node.counted = c;
    if (t == 0) out.removeRange(at, out.length);
    return (t, c);
  }

  for (final r in byParent[null] ?? const <Map<String, dynamic>>[]) {
    walk(r, 0);
  }
  final none = own[null];
  if (none != null) {
    out.add(ScLocNode(null, '-', e ? '(no location)' : '(ไม่ระบุตำแหน่ง)', '', 0)
      ..total = none.$1
      ..counted = none.$2);
  }
  return out;
}

/// เซลล์ตัวเลขผลต่างสีแดง (ติดลบ) / เขียว (บวก)
Color? scVarColor(double v) => v < 0 ? ImKit.red : (v > 0 ? ImKit.ok : null);
