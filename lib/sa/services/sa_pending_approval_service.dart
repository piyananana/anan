// lib/sa/services/sa_pending_approval_service.dart — รวมรายการรออนุมัติจากทุกโมดูลที่มี workflow คิวจริง เรียก
// endpoint my_pending ของแต่ละโมดูลพร้อมกัน แล้ว normalize เป็น PendingApprovalItem เดียวกันสำหรับกระดิ่งแจ้งเตือน
// ที่ home screen — โมดูลไหน fetch ไม่สำเร็จ (เช่น ไม่มีสิทธิ์) ให้ข้ามไปเงียบๆ ไม่ทำให้รายการโมดูลอื่นหาย
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import 'sa_auth_service.dart';
import '../models/sa_pending_approval.dart';
import '../../utils/date_utils.dart';

class PendingApprovalService {
  final AuthService _auth = AuthService();

  double _toDouble(dynamic v) => double.tryParse(v?.toString() ?? '') ?? 0;

  Future<List<PendingApprovalItem>> fetchAll() async {
    final results = await Future.wait([
      _fetchApPaymentRun(),
      _fetchApTransaction(),
      _fetchPrTransaction(),
      _fetchQuoteTransaction(),
      _fetchCredit(AppConfig.apiAr, 'ar_transaction', 'ar_credit', 'ArTransactionScreen'),
      _fetchCredit(AppConfig.apiIm, 'im_transaction', 'im_credit', 'ImTransactionScreen'),
      _fetchImCashPurchase(),
      _fetchCredit(AppConfig.apiSo, 'so_transaction', 'so_credit', 'SoTransactionScreen'),
      _fetchDocQueue(AppConfig.apiPo, 'po_transaction', 'PoTransactionScreen', 'ใบสั่งซื้อ', 'Purchase Order', 'total_value_lc', 'vendor_name_th'),
      _fetchDocQueue(AppConfig.apiSo, 'so_transaction', 'SoTransactionScreen', 'ใบสั่งขาย', 'Sales Order', 'total_value_lc', 'customer_name_th'),
      _fetchDocQueue(AppConfig.apiIm, 'im_price_change', 'ImPriceChangeScreen', 'เปลี่ยนแปลงราคา', 'Price Change', null, 'price_list_name'),
      _fetchDocQueue(AppConfig.apiIm, 'im_stock_count', 'ImStockCountSummaryScreen', 'ผลการตรวจนับ', 'Stock Count', null, 'warehouse_name_th'),
      _fetchDocQueue(AppConfig.apiIm, 'im_cost_adj', 'ImCostAdjScreen', 'ใบปรับมูลค่าสินค้า', 'Inventory Value Adjustment', 'total_amount', 'warehouse_name_th'),
      _fetchDocQueue(AppConfig.apiIm, 'im_landed_cost', 'ImLandedCostScreen', 'ใบปันต้นทุนแฝง', 'Landed Cost Allocation', 'total_amount', 'warehouse_name_th'),
      _fetchDocQueue(AppConfig.apiIm, 'im_nrv', 'ImNrvScreen', 'ใบทบทวนค่าเผื่อสินค้าลดมูลค่า', 'Inventory Write-down Review', 'total_amount', 'warehouse_name_th'),
      _fetchDocQueue(AppConfig.apiIm, 'im_std_cost', 'ImStdCostScreen', 'ใบปรับต้นทุนมาตรฐาน', 'Standard Cost Revision', 'total_amount', 'warehouse_name_th'),
      _fetchDocQueue(AppConfig.apiIm, 'im_recost', 'ImRecostScreen', 'ใบคำนวณต้นทุนใหม่', 'Inventory Recost', 'total_amount', 'warehouse_name_th'),
      _fetchDocQueue(AppConfig.apiMo, 'mo_header', 'MoHeaderScreen', 'ใบสั่งผลิต', 'Manufacturing Order', null, 'item_name_th'),
      _fetchDocQueue(AppConfig.apiAp, 'ap_bulk_payment', 'ApBulkPaymentScreen', 'ชุดจ่ายแบบกลุ่ม', 'Bulk Payment Batch', 'total_amount_lc', null),
      _fetchDocQueue(AppConfig.apiAr, 'ar_ap_netting', 'ArApNettingScreen', 'หักกลบลบหนี้', 'AR/AP Netting', 'total_amount_lc', 'customer_name_th'),
      _fetchDocQueue(AppConfig.apiCm, 'cm_transaction', 'CmTransactionScreen', 'ธุรกรรม CM', 'CM Transaction', 'total_amount_lc', 'counterparty_name'),
      // ขอปิดงวด GL — id = ปีบัญชี, เลขที่ = ชื่องวด
      _fetchDocQueue(AppConfig.apiGl, 'gl_period_close_request', 'PeriodScreen', 'ขอปิดงวดบัญชี', 'Period Close Request', null, 'fiscal_year_name'),
    ]);
    final items = results.expand((x) => x).toList();
    items.sort((a, b) => (b.date ?? DateTime(0)).compareTo(a.date ?? DateTime(0)));
    return items;
  }

  // เอกสารที่ใช้คิวอนุมัติกลาง (utils/docApproval.js) — GET <path>/my_pending
  Future<List<PendingApprovalItem>> _fetchDocQueue(String base, String path, String targetPath, String nameTh, String nameEn,
      String? amountKey, String? partyKey) async {
    try {
      final headers = await _auth.getAuthHeader();
      final resp = await http.get(Uri.parse('$base/$path/my_pending'), headers: headers);
      if (resp.statusCode != 200) return [];
      return (jsonDecode(resp.body) as List).map((e) {
        final m = e as Map<String, dynamic>;
        final docNo = (m['doc_no'] ?? '').toString();
        final party = partyKey == null ? '' : (m[partyKey] ?? '').toString();
        return PendingApprovalItem(
          module: path,
          id: m['id'],
          docNo: docNo,
          date: parseLocalDateNullable(m['doc_date']),
          titleTh: '$nameTh $docNo${party.isNotEmpty ? ' — $party' : ''}',
          titleEn: '$nameEn $docNo',
          submittedBy: m['submitted_by'],
          amount: amountKey == null ? 0 : _toDouble(m[amountKey]),
          targetPath: targetPath,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  // ขออนุมัติจ่ายของซื้อเงินสด IM ('14') — amount = ยอดจ่าย (สกุลเงินหลัก)
  Future<List<PendingApprovalItem>> _fetchImCashPurchase() async {
    try {
      final headers = await _auth.getAuthHeader();
      final resp = await http.get(Uri.parse('${AppConfig.apiIm}/im_transaction/payment_my_pending'), headers: headers);
      if (resp.statusCode != 200) return [];
      return (jsonDecode(resp.body) as List).map((e) {
        final m = e as Map<String, dynamic>;
        final docNo = (m['doc_no'] ?? '').toString();
        final vendor = (m['bill_to_name'] ?? m['vendor_name_th'] ?? '').toString();
        return PendingApprovalItem(
          module: 'im_cash_purchase',
          id: m['id'],
          docNo: docNo,
          date: parseLocalDateNullable(m['doc_date']),
          titleTh: 'ขออนุมัติจ่าย (ซื้อเงินสด) $docNo${vendor.isNotEmpty ? ' — $vendor' : ''}',
          titleEn: 'Cash Purchase Payment Approval $docNo',
          submittedBy: m['pay_requested_by'],
          amount: _toDouble(m['amount']),
          targetPath: 'ImTransactionScreen',
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  // ขออนุมัติเกินวงเงินเครดิต (AR / IM / SO) — amount = ยอดเอกสาร
  Future<List<PendingApprovalItem>> _fetchCredit(String base, String path, String module, String targetPath) async {
    try {
      final headers = await _auth.getAuthHeader();
      final resp = await http.get(Uri.parse('$base/$path/credit_my_pending'), headers: headers);
      if (resp.statusCode != 200) return [];
      return (jsonDecode(resp.body) as List).map((e) {
        final m = e as Map<String, dynamic>;
        final docNo = (m['doc_no'] ?? '').toString();
        final customer = (m['customer_name_th'] ?? '').toString();
        return PendingApprovalItem(
          module: module,
          id: m['id'],
          docNo: docNo,
          date: parseLocalDateNullable(m['doc_date']),
          titleTh: 'ขออนุมัติเกินวงเงินเครดิต $docNo${customer.isNotEmpty ? ' — $customer' : ''}',
          titleEn: 'Credit Limit Approval $docNo',
          submittedBy: m['credit_requested_by'],
          amount: _toDouble(m['amount']),
          targetPath: targetPath,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<PendingApprovalItem>> _fetchApPaymentRun() async {
    try {
      final headers = await _auth.getAuthHeader();
      final resp = await http.get(Uri.parse('${AppConfig.apiAp}/ap_payment_run/my_pending'), headers: headers);
      if (resp.statusCode != 200) return [];
      return (jsonDecode(resp.body) as List).map((e) {
        final m = e as Map<String, dynamic>;
        final runNo = m['run_number'] ?? '';
        return PendingApprovalItem(
          module: 'ap_payment_run',
          id: m['id'],
          docNo: runNo,
          date: parseLocalDateNullable(m['run_date']),
          titleTh: 'ขออนุมัติจ่าย $runNo',
          titleEn: 'Payment Run Approval $runNo',
          submittedBy: m['created_by'],
          amount: _toDouble(m['total_amount_lc']),
          targetPath: 'ApPaymentRunScreen',
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<PendingApprovalItem>> _fetchApTransaction() async {
    try {
      final headers = await _auth.getAuthHeader();
      final resp = await http.get(Uri.parse('${AppConfig.apiAp}/ap_transaction/my_pending'), headers: headers);
      if (resp.statusCode != 200) return [];
      return (jsonDecode(resp.body) as List).map((e) {
        final m = e as Map<String, dynamic>;
        final docNo = m['doc_no'] ?? '';
        final docNameTh = m['doc_name_thai'] ?? 'เอกสารเจ้าหนี้';
        final docNameEn = m['doc_name_eng'] ?? 'AP Document';
        final vendorName = (m['vendor_name_th'] ?? '').toString();
        return PendingApprovalItem(
          module: 'ap_transaction',
          id: m['id'],
          docNo: docNo,
          date: parseLocalDateNullable(m['doc_date']),
          titleTh: '$docNameTh $docNo${vendorName.isNotEmpty ? ' — $vendorName' : ''}',
          titleEn: '$docNameEn $docNo',
          submittedBy: m['submitted_by'],
          amount: _toDouble(m['total_amount_lc']),
          targetPath: 'ApTransactionScreen',
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<PendingApprovalItem>> _fetchPrTransaction() async {
    try {
      final headers = await _auth.getAuthHeader();
      final resp = await http.get(Uri.parse('${AppConfig.apiPo}/pr_transaction/my_pending'), headers: headers);
      if (resp.statusCode != 200) return [];
      return (jsonDecode(resp.body) as List).map((e) {
        final m = e as Map<String, dynamic>;
        final docNo = m['doc_no'] ?? '';
        return PendingApprovalItem(
          module: 'pr_transaction',
          id: m['id'],
          docNo: docNo,
          date: parseLocalDateNullable(m['doc_date']),
          titleTh: 'ใบขอซื้อ $docNo',
          titleEn: 'Purchase Requisition $docNo',
          submittedBy: m['submitted_by'],
          amount: _toDouble(m['total_value_lc']),
          targetPath: 'PrTransactionScreen',
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<PendingApprovalItem>> _fetchQuoteTransaction() async {
    try {
      final headers = await _auth.getAuthHeader();
      final resp = await http.get(Uri.parse('${AppConfig.apiSo}/quote_transaction/my_pending'), headers: headers);
      if (resp.statusCode != 200) return [];
      return (jsonDecode(resp.body) as List).map((e) {
        final m = e as Map<String, dynamic>;
        final docNo = m['doc_no'] ?? '';
        return PendingApprovalItem(
          module: 'quote_transaction',
          id: m['id'],
          docNo: docNo,
          date: parseLocalDateNullable(m['doc_date']),
          titleTh: 'ใบเสนอราคา $docNo',
          titleEn: 'Sale Quote $docNo',
          submittedBy: m['submitted_by'],
          amount: _toDouble(m['total_value_lc']),
          targetPath: 'QuoteTransactionScreen',
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }
}
