// lib/po/widgets/po_report_kit.dart — ชิ้นส่วนรายงาน PO (user 2026-12-04, project_po_redesign)
//   ใช้ส่วนกลางของรายงาน AR/IM (ArCol/ArRow/ArReportResult/ArDateField…) + ตัวกรองผู้ขาย (ApFilter) + ตัวกรองสินค้า (ImFilter)
//   - poGet / poPost: เรียก /api/po
//   - showPoDocView: เปิดใบสั่งซื้อ/ใบขอซื้อแบบดูอย่างเดียว (จากรายงาน)
//   - poStatusName / poProgressName: ชื่อสถานะ/ความคืบหน้า (ไทย/อังกฤษ)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import 'po_pr_transaction_detail_widget.dart';
import 'po_transaction_detail_widget.dart';

String _errOf(http.Response res) {
  try {
    final j = jsonDecode(res.body);
    return (j['message'] ?? j['error'] ?? res.body).toString();
  } catch (_) {
    return res.body;
  }
}

/// GET จาก /api/po พร้อม query — คืน JSON ที่ decode แล้ว
Future<dynamic> poGet(String path, Map<String, String> params) async {
  final headers = await AuthService().getAuthHeader();
  final uri = Uri.parse('${AppConfig.apiPo}/$path').replace(queryParameters: params.isEmpty ? null : params);
  final res = await http.get(uri, headers: headers);
  if (res.statusCode != 200) throw Exception(_errOf(res));
  return jsonDecode(res.body);
}

/// POST JSON ไป /api/po
Future<dynamic> poPost(String path, Map<String, dynamic> body) async {
  final headers = await AuthService().getAuthHeader();
  final res = await http.post(Uri.parse('${AppConfig.apiPo}/$path'), headers: {...headers, 'Content-Type': 'application/json'}, body: jsonEncode(body));
  if (res.statusCode != 200) throw Exception(_errOf(res));
  return jsonDecode(res.body);
}

String poStatusName(String s, bool e) => switch (s) {
      'Draft' => e ? 'Draft' : 'ร่าง',
      'Submitted' => e ? 'Waiting approval' : 'รออนุมัติ',
      'Approved' => e ? 'Approved' : 'อนุมัติ',
      'Rejected' => e ? 'Rejected' : 'ไม่อนุมัติ',
      'PartiallyConverted' => e ? 'Partly ordered' : 'สั่งบางส่วน',
      'FullyConverted' => e ? 'Fully ordered' : 'สั่งครบ',
      'PartiallyReceived' => e ? 'Partly received' : 'รับบางส่วน',
      'FullyReceived' => e ? 'Fully received' : 'รับครบ',
      'Closed' => e ? 'Closed' : 'ปิด',
      'Void' => e ? 'Void' : 'ยกเลิก',
      _ => s,
    };

/// ความคืบหน้าของบรรทัด (backend poPrPoStatusReportController)
String poProgressName(String p, bool e) => switch (p) {
      'not_ordered' => e ? 'Not ordered' : 'ยังไม่ออก PO',
      'partial_order' => e ? 'Partly ordered' : 'สั่งบางส่วน',
      'waiting' => e ? 'Ordered, waiting' : 'สั่งแล้วรอรับ',
      'partial_receipt' => e ? 'Partly received' : 'รับบางส่วน',
      'received' => e ? 'Received' : 'รับครบ',
      'closed' => e ? 'Closed short' : 'ปิดก่อนครบ',
      _ => p,
    };

/// เปิดเอกสาร (kind 'PO' / 'PR') แบบดูอย่างเดียวทับหน้าปัจจุบัน
Future<void> showPoDocView(BuildContext context, {required String kind, required int id, required String docNo, required bool isEnglish}) {
  final th = ScreenTheme.of(context);
  return Navigator.of(context).push(MaterialPageRoute(
    builder: (ctx) => Scaffold(
      appBar: AppBar(
        title: Text('${kind == 'PR' ? (isEnglish ? 'Purchase requisition' : 'ใบขอซื้อ') : (isEnglish ? 'Purchase order' : 'ใบสั่งซื้อ')}  $docNo'),
        backgroundColor: th.bar,
        foregroundColor: Colors.white,
      ),
      body: kind == 'PR'
          ? PrTransactionDetailWidget(transactionId: id, viewOnly: true, onSaveSuccess: () {}, onCancel: () => Navigator.pop(ctx), canDelete: false)
          : PoTransactionDetailWidget(transactionId: id, viewOnly: true, onSaveSuccess: () {}, onCancel: () => Navigator.pop(ctx), canDelete: false),
    ),
  ));
}

/// เลขที่เอกสารที่กดเปิดได้ (ขีดเส้นใต้)
class PoDocLink extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final double fontSize;
  const PoDocLink(this.text, this.onTap, {super.key, this.fontSize = 12.5});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: fontSize, color: onTap == null ? null : ScreenTheme.of(context).ink, decoration: onTap == null ? null : TextDecoration.underline)),
      );
}

/// การ์ดเลือกคลัง (หลายคลัง) — ใช้รายการคลังของ ImFilter (ImFilter.loadLookups ก่อน)
class PoWarehouseCard extends StatelessWidget {
  final int no;
  final bool isEnglish;
  final Set<int> selected;
  final VoidCallback onChanged;
  final String? label;
  final bool required;
  final List<Widget> extra;
  const PoWarehouseCard(
      {super.key, required this.no, required this.isEnglish, required this.selected, required this.onChanged, this.label, this.required = false, this.extra = const []});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    return ReportFilterCard(no: no, title: label ?? (e ? 'Warehouses' : 'คลังสินค้า'), color: ImKit.gFin, children: [
      ReportLabel(required ? (e ? 'Select at least one warehouse' : 'เลือกอย่างน้อย 1 คลัง (คำนวณแยกต่อคลัง)') : (e ? 'Warehouse of the document' : 'คลังของเอกสาร')),
      Wrap(spacing: 4, runSpacing: 4, children: [
        if (!required)
          ReportChip(e ? 'All' : 'ทั้งหมด', selected.isEmpty, () {
            selected.clear();
            onChanged();
          }),
        for (final w in ImFilter.warehouseList)
          Tooltip(
            message: e && (w.warehouseNameEn ?? '').isNotEmpty ? w.warehouseNameEn! : w.warehouseNameTh,
            child: ReportChip(w.warehouseCode, selected.contains(w.id), () {
              selected.contains(w.id) ? selected.remove(w.id) : selected.add(w.id);
              onChanged();
            }),
          ),
      ]),
      ...extra,
    ]);
  }

  static String label2(Set<int> sel, bool e) => sel.isEmpty
      ? ''
      : '${e ? 'Warehouse' : 'คลัง'}: ${ImFilter.warehouseList.where((w) => sel.contains(w.id)).map((w) => w.warehouseCode).join(', ')}';
}
