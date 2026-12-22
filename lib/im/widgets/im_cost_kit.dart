// lib/im/widgets/im_cost_kit.dart — ส่วนร่วมของรายงานวิเคราะห์ต้นทุนสินค้า ระยะ A (user 2026-12-22, project_inventory_costing_design)
//   imCostOpenDoc     เปิดเอกสาร IM แบบดูอย่างเดียว (จากรายงาน)
//   imCostSourceName  ชื่อที่มาของผลต่างต้นทุน (backend fetchCostVariance.source)
//   imCostCheckName   ชื่อข้อตรวจสุขภาพต้นทุน (backend fetchCostHealth.check)
import 'package:flutter/material.dart';
import '../../sa/utils/sa_menu_theme.dart';
import 'im_transaction_detail_widget.dart';

Future<void> imCostOpenDoc(BuildContext context, {required int id, required String docNo, required bool isEnglish}) {
  final th = ScreenTheme.of(context);
  return Navigator.of(context).push(MaterialPageRoute(
    builder: (ctx) => Scaffold(
      appBar: AppBar(title: Text('${isEnglish ? 'Inventory document' : 'เอกสารสินค้า'}  $docNo'), backgroundColor: th.bar, foregroundColor: Colors.white),
      body: ImTransactionDetailWidget(transactionId: id, viewOnly: true, onSaveSuccess: () {}, onCancel: () => Navigator.pop(ctx), canDelete: false),
    ),
  ));
}

const imCostSources = ['invoice', 'cn_dn', 'standard', 'production', 'count', 'other_doc', 'manual'];

String imCostSourceName(String s, bool e) => switch (s) {
      'invoice' => e ? 'Invoice price differs from receipt' : 'ราคาใบแจ้งหนี้ต่างจากใบรับ',
      'cn_dn' => e ? 'Returns / discounts / debit notes later' : 'ส่งคืน / ส่วนลด / เพิ่มหนี้ภายหลัง',
      'standard' => e ? 'Standard cost vs purchase price' : 'ต้นทุนมาตรฐานต่างจากราคาซื้อ',
      'production' => e ? 'Production variance' : 'ผลต่างการผลิต',
      'count' => e ? 'Stock count' : 'ตรวจนับ',
      'other_doc' => e ? 'Other inventory documents' : 'เอกสารสินค้าอื่น',
      'manual' => e ? 'Manual GL entries' : 'บันทึก GL เอง',
      _ => s,
    };

const imCostChecks = ['zero_cost', 'negative_cost', 'receipt_jump', 'receipt_std', 'backdated', 'location_spread'];

String imCostCheckName(String c, bool e) => switch (c) {
      'zero_cost' => e ? 'Issued at zero cost' : 'จ่ายออกที่ต้นทุน 0',
      'negative_cost' => e ? 'Negative cost' : 'ต้นทุนติดลบ',
      'receipt_jump' => e ? 'Receipt far from average cost' : 'รับเข้าต่างจากต้นทุนเฉลี่ยมาก',
      'receipt_std' => e ? 'Purchase price far from standard' : 'ราคาซื้อต่างจากต้นทุนมาตรฐานมาก',
      'backdated' => e ? 'Back-dated before later issues' : 'ลงย้อนวันที่ก่อนการจ่ายที่มีแล้ว',
      'location_spread' => e ? 'Different cost across locations / lots' : 'ต้นทุนต่างกันระหว่างตำแหน่ง/ล็อต',
      _ => c,
    };

String imCostCheckHint(String c, bool e) => switch (c) {
      'zero_cost' => e ? 'COGS / issue cost is understated' : 'ต้นทุนขาย/เบิกต่ำเกินจริง',
      'negative_cost' => e ? 'Usually from returns or adjustments larger than the cost on hand' : 'มักเกิดจากส่งคืน/ปรับมูลค่ามากกว่ามูลค่าที่มีอยู่',
      'receipt_jump' => e ? 'Check the price on the receipt; impact = qty x (receipt cost - average before)' : 'ตรวจราคาในใบรับ · ผลกระทบ = จำนวน x (ทุนที่รับ − ทุนเฉลี่ยก่อนรับ)',
      'receipt_std' => e ? 'Standard cost may need revising; impact goes to the variance account' : 'อาจต้องปรับต้นทุนมาตรฐาน · ผลกระทบลงบัญชีผลต่าง',
      'backdated' => e ? 'Later issues were costed before this document existed' : 'การจ่ายที่วันที่หลังกว่าคิดต้นทุนไปก่อนมีเอกสารนี้',
      'location_spread' => e ? 'Same item, same warehouse; impact = value above the lowest cost' : 'สินค้าเดียวกันคลังเดียวกัน · ผลกระทบ = มูลค่าที่สูงกว่าทุนต่ำสุด',
      _ => '',
    };
