// lib/so/widgets/so_report_kit.dart — ชิ้นส่วนรายงาน SO (user 2026-12-04, project_so_redesign)
//   ใช้ส่วนกลางของรายงาน AR/IM + PoWarehouseCard/PoDocLink จาก po_report_kit
//   - soGet / soPost: เรียก /api/so
//   - showSoDocView: เปิดใบสั่งขาย/ใบเสนอราคาแบบดูอย่างเดียว (จากรายงาน)
//   - soStatusName / soProgressName: ชื่อสถานะ/ความคืบหน้า (ไทย/อังกฤษ)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/utils/sa_menu_theme.dart';
import 'so_quote_transaction_detail_widget.dart';
import 'so_transaction_detail_widget.dart';

export '../../po/widgets/po_report_kit.dart' show PoWarehouseCard, PoDocLink;

String _errOf(http.Response res) {
  try {
    final j = jsonDecode(res.body);
    return (j['message'] ?? j['error'] ?? res.body).toString();
  } catch (_) {
    return res.body;
  }
}

/// GET จาก /api/so พร้อม query — คืน JSON ที่ decode แล้ว
Future<dynamic> soGet(String path, Map<String, String> params) async {
  final headers = await AuthService().getAuthHeader();
  final uri = Uri.parse('${AppConfig.apiSo}/$path').replace(queryParameters: params.isEmpty ? null : params);
  final res = await http.get(uri, headers: headers);
  if (res.statusCode != 200) throw Exception(_errOf(res));
  return jsonDecode(res.body);
}

/// POST JSON ไป /api/so
Future<dynamic> soPost(String path, Map<String, dynamic> body) async {
  final headers = await AuthService().getAuthHeader();
  final res = await http.post(Uri.parse('${AppConfig.apiSo}/$path'), headers: {...headers, 'Content-Type': 'application/json'}, body: jsonEncode(body));
  if (res.statusCode != 200) throw Exception(_errOf(res));
  return jsonDecode(res.body);
}

String soStatusName(String s, bool e) => switch (s) {
      'Draft' => e ? 'Draft' : 'ร่าง',
      'Submitted' => e ? 'Waiting approval' : 'รออนุมัติ',
      'Approved' => e ? 'Approved' : 'อนุมัติ',
      'Rejected' => e ? 'Rejected' : 'ไม่อนุมัติ',
      'PartiallyConverted' => e ? 'Partly ordered' : 'สั่งบางส่วน',
      'FullyConverted' => e ? 'Fully ordered' : 'สั่งครบ',
      'PartiallyDelivered' => e ? 'Partly delivered' : 'ส่งบางส่วน',
      'FullyDelivered' => e ? 'Fully delivered' : 'ส่งครบ',
      'Closed' => e ? 'Closed' : 'ปิด',
      'Void' => e ? 'Void' : 'ยกเลิก',
      _ => s,
    };

/// ความคืบหน้าของบรรทัด (backend soQuoteSoStatusReportController)
String soProgressName(String p, bool e) => switch (p) {
      'not_ordered' => e ? 'Not ordered' : 'ยังไม่สั่ง',
      'expired' => e ? 'Expired' : 'หมดอายุ',
      'partial_order' => e ? 'Partly ordered' : 'สั่งบางส่วน',
      'waiting' => e ? 'Ordered, waiting' : 'สั่งแล้วรอส่ง',
      'partial_delivery' => e ? 'Partly delivered' : 'ส่งบางส่วน',
      'delivered' => e ? 'Delivered' : 'ส่งครบ',
      'closed' => e ? 'Closed short' : 'ปิดก่อนครบ',
      _ => p,
    };

/// เปิดเอกสาร (kind 'SO' / 'QUOTE') แบบดูอย่างเดียวทับหน้าปัจจุบัน
Future<void> showSoDocView(BuildContext context, {required String kind, required int id, required String docNo, required bool isEnglish}) {
  final th = ScreenTheme.of(context);
  return Navigator.of(context).push(MaterialPageRoute(
    builder: (ctx) => Scaffold(
      appBar: AppBar(
        title: Text('${kind == 'QUOTE' ? (isEnglish ? 'Sales quotation' : 'ใบเสนอราคา') : (isEnglish ? 'Sales order' : 'ใบสั่งขาย')}  $docNo'),
        backgroundColor: th.bar,
        foregroundColor: Colors.white,
      ),
      body: kind == 'QUOTE'
          ? QuoteTransactionDetailWidget(transactionId: id, viewOnly: true, onSaveSuccess: () {}, onCancel: () => Navigator.pop(ctx), canDelete: false)
          : SoTransactionDetailWidget(transactionId: id, viewOnly: true, onSaveSuccess: () {}, onCancel: () => Navigator.pop(ctx), canDelete: false),
    ),
  ));
}
