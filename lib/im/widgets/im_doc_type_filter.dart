// lib/im/widgets/im_doc_type_filter.dart — กลุ่มประเภทเอกสาร IM + สถานะ สำหรับรายงาน (user 2026-12-02, project_im_redesign_parts ส่วนที่ 1)
//   กลุ่มตาม sys_doc_type (ไม่ใช้ doc_code — pattern_sys_doc_type_vs_doc_code): รับเข้า / จ่ายออก-ขาย / เบิก / โอน / ปรับปรุง / ยอดยกมานำเข้า
import 'package:flutter/material.dart';
import '../../sa/widgets/sa_report_kit.dart';

const imDocGroups = <String, List<String>>{
  'RECEIVE': ['10', '11', '12', '13', '14', '25', '35', '40'],
  'ISSUE': ['30', '31', '32', '33', '20', '45', '15', '16'],
  'WITHDRAW': ['60'],
  'TRANSFER': ['70'],
  'ADJUST': ['80'],
  'OB': ['OB'],
};

String imDocGroupName(String g, bool e) => switch (g) {
      'RECEIVE' => e ? 'Receipts' : 'รับเข้า',
      'ISSUE' => e ? 'Issues / sales' : 'จ่ายออก/ขาย',
      'WITHDRAW' => e ? 'Withdrawals' : 'เบิก',
      'TRANSFER' => e ? 'Transfers' : 'โอน',
      'ADJUST' => e ? 'Adjustments' : 'ปรับปรุง',
      'OB' => e ? 'Imported opening' : 'ยอดยกมานำเข้า',
      _ => g,
    };

String imDocGroupOf(String? sysDocType) =>
    imDocGroups.entries.firstWhere((x) => x.value.contains(sysDocType), orElse: () => const MapEntry('OTHER', [])).key;

String imStatusName(String s, bool e) => switch (s) {
      'Posted' => e ? 'Posted' : 'ผ่านรายการ',
      'Received' => e ? 'Received' : 'รับสินค้าแล้ว',
      'Delivered' => e ? 'Delivered' : 'ส่งสินค้าแล้ว',
      'Draft' => e ? 'Draft' : 'ร่าง',
      'Void' => e ? 'Voided' : 'ยกเลิก',
      'Deleted' => e ? 'Deleted' : 'ลบแล้ว',
      _ => s,
    };

/// sys_doc_types (CSV) จากกลุ่มที่เลือก — ว่าง = ทุกประเภท
String imDocTypesParam(Set<String> groups) => [for (final g in groups) ...?imDocGroups[g]].join(',');

/// ชิปกลุ่มประเภทเอกสาร + สถานะ
class ImDocTypeChips extends StatelessWidget {
  final bool isEnglish;
  final Set<String> groups;
  final Set<String> statuses;
  final List<String> statusOptions;
  final bool showOpening;
  final VoidCallback onChanged;
  const ImDocTypeChips(
      {super.key, required this.isEnglish, required this.groups, required this.statuses, required this.onChanged, this.showOpening = true, this.statusOptions = const ['Posted', 'Received', 'Delivered', 'Void', 'Draft']});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final gs = imDocGroups.keys.where((g) => showOpening || g != 'OB').toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ReportLabel(e ? 'Document type' : 'ประเภทเอกสาร'),
      Wrap(spacing: 4, runSpacing: 4, children: [
        ReportChip(e ? 'All' : 'ทั้งหมด', groups.isEmpty, () {
          groups.clear();
          onChanged();
        }),
        for (final g in gs)
          ReportChip(imDocGroupName(g, e), groups.contains(g), () {
            groups.contains(g) ? groups.remove(g) : groups.add(g);
            if (groups.length == gs.length) groups.clear();
            onChanged();
          }),
      ]),
      const SizedBox(height: 6),
      ReportLabel(e ? 'Status' : 'สถานะ'),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final s in statusOptions)
          ReportChip(imStatusName(s, e), statuses.contains(s), () {
            statuses.contains(s) ? statuses.remove(s) : statuses.add(s);
            onChanged();
          }),
      ]),
    ]);
  }
}
