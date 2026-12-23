// lib/po/widgets/po_purchase_lines_dialog.dart — ของกลางรายงานวิเคราะห์การจัดซื้อ (v_purchase_line, user 2026-12-20)
//   purchaseDimName     ชื่อมิติ (ต้องตรงกับ DIMS ใน poPurchaseAnalysisController.js)
//   purchaseSourceName  ชื่อแหล่งข้อมูล (IM / AP / IM_RECV)
//   showPurchaseLines   หน้าต่างบรรทัดซื้อ (GET /po/purchase_analysis/lines) เมื่อกดแถวในรายงาน
import 'package:flutter/material.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import 'po_report_kit.dart';
import '../../im/models/im_uom.dart';

String purchaseDimName(String d, bool e) => switch (d) {
      'vendor' => e ? 'Vendor' : 'ผู้ขาย',
      'vendor_group' => e ? 'Vendor group' : 'กลุ่มผู้ขาย',
      'business_type' => e ? 'Business type' : 'ประเภทธุรกิจ',
      'item' => e ? 'Item' : 'สินค้า',
      'category' => e ? 'Item category' : 'หมวดสินค้า',
      'brand' => e ? 'Brand' : 'ยี่ห้อสินค้า',
      'expense_account' => e ? 'Expense account' : 'บัญชีค่าใช้จ่าย',
      'branch' => e ? 'Branch' : 'สาขา',
      'warehouse' => e ? 'Warehouse' : 'คลัง',
      'doc_type' => e ? 'Document type' : 'ประเภทเอกสาร',
      'po_link' => e ? 'With / without PO' : 'ผ่าน / ไม่ผ่านใบสั่งซื้อ',
      'month' => e ? 'Month' : 'เดือน',
      'creator' => e ? 'Entered by' : 'ผู้บันทึก',
      'reason' => e ? 'Return reason' : 'เหตุผลการส่งคืน',
      'reason_cat' => e ? 'Reason group' : 'กลุ่มสาเหตุ',
      _ => d,
    };

String purchaseSourceName(String s, bool e) => switch (s) {
      'IM_RECV' => e ? 'received' : 'รับของ',
      'AP' => 'AP',
      _ => 'IM',
    };

/// บรรทัดซื้อตาม [params] (ตัวกรองชุดเดียวกับรายงาน + drill_dim/drill_key + ช่วงวันที่) — สูงสุด 2,000 บรรทัด
Future<void> showPurchaseLines(BuildContext context, {required Map<String, String> params, required String title, required bool isEnglish}) async {
  final e = isEnglish;
  List<Map<String, dynamic>>? lines;
  String? err;
  try {
    final j = await poGet('purchase_analysis/lines', params);
    lines = [for (final x in (j as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
  } catch (ex) {
    err = ex.toString().replaceFirst('Exception: ', '');
  }
  if (!context.mounted) return;
  final th = ScreenTheme.of(context);
  const w = [80.0, 130.0, 60.0, 200.0, 230.0, 80.0, 90.0, 100.0, 90.0, 100.0];
  final heads = [
    e ? 'Date' : 'วันที่',
    e ? 'Document' : 'เอกสาร',
    e ? 'Src' : 'ที่มา',
    e ? 'Vendor' : 'ผู้ขาย',
    e ? 'Item / description' : 'สินค้า / รายการ',
    e ? 'Qty' : 'จำนวน',
    e ? 'Unit price' : 'ราคาต่อหน่วย',
    e ? 'Net' : 'สุทธิ',
    e ? 'Discount' : 'ส่วนลด',
    e ? 'PO / return reason' : 'ใบสั่งซื้อ / เหตุผลส่งคืน',
  ];
  Widget cell(String s, double width, {bool right = false, bool bold = false, Color? color}) => SizedBox(
      width: width,
      child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Text(s,
              textAlign: right ? TextAlign.right : TextAlign.left,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w600 : null, color: color, fontFeatures: right ? const [FontFeature.tabularFigures()] : null))));
  String money(dynamic v) {
    final d = arNum(v);
    return d < 0 ? '(${arMoney.format(-d)})' : arMoney.format(d);
  }

  double sNet = 0;
  final ls = lines ?? const <Map<String, dynamic>>[];
  for (final r in ls) {
    sNet += arNum(r['net']);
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
                        child: Row(children: [for (var i = 0; i < w.length; i++) cell(heads[i], w[i], right: i >= 5 && i <= 8, bold: true)]),
                      ),
                      Expanded(
                        child: ListView.builder(
                          controller: vc,
                          padding: const EdgeInsets.only(right: 12),
                          itemCount: ls.length,
                          itemBuilder: (_, i) {
                            final r = ls[i];
                            final qtyDoc = arNum(r['qty_doc']), net = arNum(r['net']);
                            final vend = '${r['vendor_code'] ?? ''}  ${imName(r, 'vendor_name_th', 'vendor_name_en', e)}';
                            final item = '${r['item_code'] ?? ''}  ${e && '${r['item_name_en'] ?? ''}'.trim().isNotEmpty ? r['item_name_en'] : r['item_name'] ?? ''}'
                                '${r['is_free'] == true ? (e ? '  [free]' : '  [แถม]') : ''}';
                            final doc = '${r['doc_no'] ?? ''}${r['ap_doc_no'] != null && r['ap_doc_no'] != r['doc_no'] ? ' / ${r['ap_doc_no']}' : ''}';
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: ImKit.line))),
                              child: Row(children: [
                                cell(arDate(r['doc_date']), w[0]),
                                cell(doc, w[1]),
                                cell(purchaseSourceName('${r['source']}', e), w[2], color: r['is_billed'] == false ? ImKit.ink3 : null),
                                cell(vend.trim(), w[3]),
                                cell(item.trim(), w[4]),
                                cell('${arFmt(qtyDoc, const ArCol('', 1, fmt: ArFmt.qty))} ${uomNameOf(r, e, 'unit')}'.trim(), w[5], right: true),
                                cell(qtyDoc.abs() < 0.0000001 ? '' : arMoney.format((net / qtyDoc).abs()), w[6], right: true),
                                cell(money(net), w[7], right: true),
                                cell(arNum(r['discount']) == 0 ? '' : money(r['discount']), w[8], right: true),
                                // ใบส่งคืน/ลดหนี้แสดงเหตุผล (ระยะ 3) — บรรทัดซื้อแสดงเลขที่ใบสั่งซื้อ
                                cell(
                                    [
                                      '${r['po_doc_no'] ?? ''}',
                                      if (r['reason_code'] != null) '${r['reason_code']} ${e && '${r['reason_name_en'] ?? ''}'.isNotEmpty ? r['reason_name_en'] : r['reason_name'] ?? ''}'.trim(),
                                    ].where((x) => x.isNotEmpty).join(' · '),
                                    w[9]),
                              ]),
                            );
                          },
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: const BoxDecoration(border: Border(top: BorderSide(color: ImKit.ink3))),
                        child: Row(children: [
                          cell('${e ? 'Total' : 'รวม'} ${ls.length} ${e ? 'lines' : 'บรรทัด'}${ls.length >= 2000 ? (e ? ' (first 2,000)' : ' (แสดง 2,000 บรรทัดแรก)') : ''}',
                              w[0] + w[1] + w[2] + w[3] + w[4] + w[5] + w[6],
                              bold: true),
                          cell(money(sNet), w[7], right: true, bold: true),
                          cell('', w[8] + w[9]),
                        ]),
                      ),
                      const SizedBox(height: 12),
                    ]),
                  ),
      ),
    ),
  );
}
