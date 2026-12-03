// lib/im/screens/im_dln_billing_report_screen.dart — รายงาน DLN รอตั้งหนี้ (user 2026-12-02, project_im_redesign_parts ส่วนที่ 1)
//   ใช้ชุดรายงานร่วม lib/im/widgets/im_billing_review_report.dart
import 'package:flutter/material.dart';
import '../widgets/im_billing_review_report.dart';

class ImDlnBillingReportScreen extends StatelessWidget {
  const ImDlnBillingReportScreen({super.key});
  @override
  Widget build(BuildContext context) => const ImBillingReviewReport(isGr: false);
}
