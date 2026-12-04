// lib/mo/widgets/mo_report_kit.dart — ชิ้นส่วนรายงาน MO (user 2026-12-04, project_mo_redesign_parts ส่วนที่ 1)
//   - moGet: เรียก /api/mo
//   - showMoDocView: เปิดใบสั่งผลิตแบบดูอย่างเดียว (จากรายงาน)
//   - MoStatusCard: การ์ดเลือกหลายสถานะ
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../models/mo_header.dart';
import 'mo_header_detail_widget.dart';

/// GET จาก /api/mo พร้อม query — คืน JSON ที่ decode แล้ว
Future<dynamic> moGet(String path, Map<String, String> params) async {
  final headers = await AuthService().getAuthHeader();
  final uri = Uri.parse('${AppConfig.apiMo}/$path').replace(queryParameters: params.isEmpty ? null : params);
  final res = await http.get(uri, headers: headers);
  if (res.statusCode != 200) {
    String msg = res.body;
    try {
      final j = jsonDecode(res.body);
      msg = (j['message'] ?? j['error'] ?? res.body).toString();
    } catch (_) {}
    throw Exception(msg);
  }
  return jsonDecode(res.body);
}

/// เปิดใบสั่งผลิตแบบดูอย่างเดียวทับหน้าปัจจุบัน
Future<void> showMoDocView(BuildContext context, {required int id, required String docNo, required bool isEnglish}) {
  final th = ScreenTheme.of(context);
  return Navigator.of(context).push(MaterialPageRoute(
    builder: (ctx) => Scaffold(
      appBar: AppBar(title: Text('${isEnglish ? 'Manufacturing order' : 'ใบสั่งผลิต'}  $docNo'), backgroundColor: th.bar, foregroundColor: Colors.white),
      body: MoHeaderDetailWidget(transactionId: id, viewOnly: true, onSaveSuccess: () {}, onCancel: () => Navigator.pop(ctx), canDelete: false),
    ),
  ));
}

/// การ์ดเลือกหลายสถานะของใบสั่งผลิต (ว่าง = ทั้งหมด)
class MoStatusCard extends StatelessWidget {
  final int no;
  final bool isEnglish;
  final Set<String> selected;
  final List<String> statuses;
  final VoidCallback onChanged;
  final List<Widget> extra;
  const MoStatusCard({super.key, required this.no, required this.isEnglish, required this.selected, required this.statuses, required this.onChanged, this.extra = const []});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    return ReportFilterCard(no: no, title: e ? 'Status' : 'สถานะ', color: ImKit.gDoc, children: [
      Wrap(spacing: 4, runSpacing: 4, children: [
        ReportChip(e ? 'All' : 'ทั้งหมด', selected.isEmpty, () {
          selected.clear();
          onChanged();
        }),
        for (final s in statuses)
          ReportChip(moHeaderStatusLabel(s, e), selected.contains(s), () {
            selected.contains(s) ? selected.remove(s) : selected.add(s);
            if (selected.length == statuses.length) selected.clear();
            onChanged();
          }),
      ]),
      ...extra,
    ]);
  }

  static String label(Set<String> sel, bool e) => sel.isEmpty ? '' : '${e ? 'Status' : 'สถานะ'}: ${sel.map((s) => moHeaderStatusLabel(s, e)).join(', ')}';
}
