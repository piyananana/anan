// lib/so/widgets/so_sales_lines_dialog.dart — ของกลางรายงานวิเคราะห์การขาย (v_sales_line)
//   salesDimName       ชื่อมิติ (ต้องตรงกับ DIMS ใน soSalesAnalysisController.js)
//   showSalesLines     หน้าต่างบรรทัดขาย (GET /so/sales_analysis/lines) เมื่อกดแถว/ช่องในรายงาน
import 'package:flutter/material.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import 'so_report_kit.dart';

String salesDimName(String d, bool e) => switch (d) {
      'customer' => e ? 'Customer' : 'ลูกค้า',
      'customer_group' => e ? 'Customer group' : 'กลุ่มลูกค้า',
      'business_type' => e ? 'Business type' : 'ประเภทธุรกิจ',
      'territory' => e ? 'Sales territory' : 'เขตการขาย',
      'province' => e ? 'Province' : 'จังหวัด',
      'salesperson' => e ? 'Salesperson' : 'พนักงานขาย',
      'item' => e ? 'Item' : 'สินค้า',
      'category' => e ? 'Item category' : 'หมวดสินค้า',
      'brand' => e ? 'Brand' : 'ยี่ห้อสินค้า',
      'branch' => e ? 'Branch' : 'สาขา',
      'warehouse' => e ? 'Warehouse' : 'คลัง',
      'doc_type' => e ? 'Document type' : 'ประเภทเอกสาร',
      'month' => e ? 'Month' : 'เดือน',
      _ => d,
    };

/// บรรทัดขายตาม [params] (ตัวกรองชุดเดียวกับรายงาน + drill_dim/drill_key + ช่วงวันที่) — สูงสุด 2,000 บรรทัด
Future<void> showSalesLines(BuildContext context, {required Map<String, String> params, required String title, required bool isEnglish}) async {
  final e = isEnglish;
  List<Map<String, dynamic>>? lines;
  String? err;
  try {
    final j = await soGet('sales_analysis/lines', params);
    lines = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
  } catch (ex) {
    err = ex.toString().replaceFirst('Exception: ', '');
  }
  if (!context.mounted) return;
  final th = ScreenTheme.of(context);
  String srcName(Map<String, dynamic> r) => switch ('${r['source']}') {
        'IM_SHIP' => e ? 'shipped' : 'ส่งของ',
        'AR' => 'AR',
        _ => 'IM',
      };
  const w = [80.0, 120.0, 46.0, 200.0, 230.0, 80.0, 100.0, 90.0, 100.0, 100.0];
  final heads = [
    e ? 'Date' : 'วันที่',
    e ? 'Document' : 'เอกสาร',
    e ? 'Src' : 'ที่มา',
    e ? 'Customer' : 'ลูกค้า',
    e ? 'Item' : 'สินค้า',
    e ? 'Qty' : 'จำนวน',
    e ? 'Net' : 'สุทธิ',
    e ? 'Discount' : 'ส่วนลด',
    e ? 'Cost' : 'ต้นทุน',
    e ? 'Gross profit' : 'กำไรขั้นต้น',
  ];
  // ช่องไฟระหว่างคอลัมน์ (2026-12-20)
  Widget cell(String s, double width, {bool right = false, bool bold = false, Color? color}) => SizedBox(
      width: width,
      child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Text(s, textAlign: right ? TextAlign.right : TextAlign.left, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w600 : null, color: color, fontFeatures: right ? const [FontFeature.tabularFigures()] : null))));
  String money(dynamic v) {
    final d = arNum(v);
    return d < 0 ? '(${arMoney.format(-d)})' : arMoney.format(d);
  }

  double sNet = 0, sCost = 0;
  final ls = lines ?? const <Map<String, dynamic>>[];
  for (final r in ls) {
    sNet += arNum(r['net']);
    sCost += arNum(r['cost']);
  }
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      insetPadding: const EdgeInsets.all(16),
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      titlePadding: EdgeInsets.zero,
      title: Container(
        color: th.bar,
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(children: [
          Expanded(child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 15))),
          IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, color: Colors.white)),
        ]),
      ),
      // ขนาดตามจอ (ไม่เกิน 1100 x 640) — เนื้อหาเลื่อนได้ทั้งสองแนว มีแถบเลื่อนให้เห็นเสมอ
      content: SizedBox(
        width: (MediaQuery.sizeOf(ctx).width - 56).clamp(280.0, 1100.0),
        height: (MediaQuery.sizeOf(ctx).height - 140).clamp(200.0, 640.0),
        child: err != null
            ? Center(child: Text(err, style: const TextStyle(color: ImKit.red)))
            : ls.isEmpty
                ? Center(child: Text(e ? 'No lines' : 'ไม่มีรายการ'))
                : ReportScroll2D(
                    minWidth: w.fold<double>(0, (a, b) => a + b) + 32,
                    builder: (vc) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Container(
                        color: const Color(0xFFF6F8FA),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Row(children: [for (var i = 0; i < w.length; i++) cell(heads[i], w[i], right: i >= 5, bold: true)]),
                      ),
                      Expanded(
                        child: ListView.builder(
                          controller: vc,
                          padding: const EdgeInsets.only(right: 12),
                          itemCount: ls.length,
                          itemBuilder: (_, i) {
                            final r = ls[i];
                            final net = arNum(r['net']), cost = arNum(r['cost']);
                            final cust = '${r['customer_code'] ?? ''}  ${imName(r, 'customer_name_th', 'customer_name_en', e)}';
                            final item = '${r['item_code'] ?? ''}  ${e && '${r['item_name_en'] ?? ''}'.trim().isNotEmpty ? r['item_name_en'] : r['item_name'] ?? ''}'
                                '${r['is_free'] == true ? (e ? '  [free]' : '  [แถม]') : ''}';
                            final doc = '${r['doc_no'] ?? ''}${r['ar_doc_no'] != null && r['ar_doc_no'] != r['doc_no'] ? ' / ${r['ar_doc_no']}' : ''}';
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: ImKit.line))),
                              child: Row(children: [
                                cell(arDate(r['doc_date']), w[0]),
                                cell(doc, w[1]),
                                cell(srcName(r), w[2]),
                                cell(cust.trim(), w[3]),
                                cell(item.trim(), w[4]),
                                cell(arFmt(arNum(r['qty']), const ArCol('', 1, fmt: ArFmt.qty)), w[5], right: true),
                                cell(money(net), w[6], right: true),
                                cell(arNum(r['discount']) == 0 ? '' : money(r['discount']), w[7], right: true),
                                cell(money(cost), w[8], right: true),
                                cell(money(net - cost), w[9], right: true, color: net - cost < 0 ? ImKit.red : null),
                              ]),
                            );
                          },
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: const BoxDecoration(border: Border(top: BorderSide(color: ImKit.ink3))),
                        child: Row(children: [
                          cell('${e ? 'Total' : 'รวม'} ${ls.length} ${e ? 'lines' : 'บรรทัด'}${ls.length >= 2000 ? (e ? ' (first 2,000)' : ' (แสดง 2,000 บรรทัดแรก)') : ''}', w[0] + w[1] + w[2] + w[3] + w[4] + w[5], bold: true),
                          cell(money(sNet), w[6], right: true, bold: true),
                          cell('', w[7]),
                          cell(money(sCost), w[8], right: true, bold: true),
                          cell(money(sNet - sCost), w[9], right: true, bold: true),
                        ]),
                      ),
                      const SizedBox(height: 12), // เว้นที่ให้แถบเลื่อนแนวนอน
                    ]),
                  ),
      ),
    ),
  );
}
