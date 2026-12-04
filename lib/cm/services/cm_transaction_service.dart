import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/models/sa_module_document.dart';
import '../models/cm_transaction.dart';

class CmTransactionService {
  final String baseUrl = AppConfig.apiCm;
  final AuthService authService = AuthService();

  // sys_module='81' (เงินสดและเช็ค - Cash & Cheque Management, ดู sysModules ใน sa_anan_module.dart) — ใช้
  // sys_module แทนการผูกกับ doc_code ของโหนดแม่ตัวใดตัวหนึ่งตายตัว (เดิม hardcode 'CM') เพื่อให้ผู้ใช้สร้างโหนดแม่/
  // ประเภทเอกสารได้หลายชุดภายใต้โมดูลนี้แล้วยังค้นพบได้ทั้งหมด (มิเรอร์การแก้ไขเดียวกันที่ทำใน Po/ImTransactionService)
  Future<List<ModuleDocument>> fetchDocTypesByUser() async {
    final headers = await authService.getAuthHeader();
    final userId = authService.currentUser?.id ?? 0;
    final response = await http.get(
      Uri.parse('${AppConfig.apiSa}/sa_module_document/sys_module_user/81/$userId'),
      headers: headers,
    );
    if (response.statusCode == 200) {
      final List jsonList = json.decode(response.body);
      return jsonList.map((e) => ModuleDocument.fromJson(e as Map<String, dynamic>)).toList();
    }
    return [];
  }

  Future<List<CmTransactionHeader>> fetchRows({
    String? docType,
    String? status,
    String? dateFrom,
    String? dateTo,
    String? search,
    bool includeDeleted = false, // ทุกสถานะรวมที่ลบแล้ว (หน้ารายการกรองสถานะเอง)
  }) async {
    final headers = await authService.getAuthHeader();
    final queryParams = <String, String>{};
    if (docType != null && docType.isNotEmpty) queryParams['doc_type'] = docType;
    if (status != null && status.isNotEmpty) queryParams['status'] = status;
    if (dateFrom != null && dateFrom.isNotEmpty) queryParams['date_from'] = dateFrom;
    if (dateTo != null && dateTo.isNotEmpty) queryParams['date_to'] = dateTo;
    if (includeDeleted) queryParams['include_deleted'] = '1';
    if (search != null && search.isNotEmpty) queryParams['search'] = search;

    final uri = Uri.parse('$baseUrl/cm_transaction').replace(queryParameters: queryParams);
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List)
          .map((e) => CmTransactionHeader.fromJson(e)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('โหลดข้อมูลธุรกรรม CM ล้มเหลว: ${response.statusCode}');
    }
  }

  Future<CmTransaction> fetchRow(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/cm_transaction/$id'), headers: headers);
    if (response.statusCode == 200) {
      return CmTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('โหลดข้อมูลธุรกรรม CM ล้มเหลว: ${response.statusCode}');
    }
  }

  // ดึงข้อมูล read-only ของ cm_receipt (doc type 15 — รายรับจาก AR)
  Future<CmLegacyMirrorRow> fetchReceiptView(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/cm_transaction/receipt_view/$id'), headers: headers);
    if (response.statusCode == 200) {
      return CmLegacyMirrorRow.fromJson(json.decode(response.body), isReceipt: true);
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('โหลดข้อมูลรายรับล้มเหลว: ${response.statusCode}');
    }
  }

  // ดึงข้อมูล read-only ของ cm_payment (doc type 25 — รายจ่ายจาก AP)
  Future<CmLegacyMirrorRow> fetchPaymentView(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/cm_transaction/payment_view/$id'), headers: headers);
    if (response.statusCode == 200) {
      return CmLegacyMirrorRow.fromJson(json.decode(response.body), isReceipt: false);
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('โหลดข้อมูลรายจ่ายล้มเหลว: ${response.statusCode}');
    }
  }

  // ยอดคงเหลือของบัญชีธนาคาร/เงินสดย่อย ณ วันที่ (สกุลเงินหลัก) — ป้ายช่องบัญชีของเอกสารโอนเงิน (50)
  Future<double?> fetchBankBalance(int bankAccountId, String date) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/cm_transaction/bank_balance/$bankAccountId?date=$date'), headers: headers);
    if (response.statusCode == 200) {
      return double.tryParse('${json.decode(response.body)['balance_lc']}');
    }
    return null;
  }

  Future<List<CmOpenVoucher>> fetchOpenVouchers({int? bankAccountId}) async {
    final headers = await authService.getAuthHeader();
    final params = <String, String>{};
    if (bankAccountId != null) params['bank_account_id'] = bankAccountId.toString();
    final uri = Uri.parse('$baseUrl/cm_transaction/open_vouchers').replace(queryParameters: params);
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List)
          .map((e) => CmOpenVoucher.fromJson(e)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('โหลดใบเบิกเงินสดย่อยที่เปิดอยู่ล้มเหลว: ${response.statusCode}');
    }
  }

  Future<CmTransaction> createTransaction({
    required CmTransactionHeader header,
    required List<CmTransactionDetail> details,
    required List<CmTransactionApply> applies,
    required List<CmTransactionPayment> payments,
    List<CmTransactionWht> whts = const [],
    required String action,
  }) async {
    final authHeaders = await authService.getAuthHeader();
    final body = jsonEncode({
      'header': header.toJson(),
      'details': details.map((e) => e.toJson()).toList(),
      'applies': applies.map((e) => e.toJson()).toList(),
      'payments': payments.map((e) => e.toJson()).toList(),
      'whts': whts.map((e) => e.toJson()).toList(),
      'action': action,
    });
    final response = await http.post(Uri.parse('$baseUrl/cm_transaction'), headers: authHeaders, body: body);
    if (response.statusCode == 201) {
      return CmTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'บันทึกข้อมูลล้มเหลว');
    }
  }

  Future<CmTransaction> updateTransaction({
    required int id,
    required CmTransactionHeader header,
    required List<CmTransactionDetail> details,
    required List<CmTransactionApply> applies,
    required List<CmTransactionPayment> payments,
    List<CmTransactionWht> whts = const [],
    required String action,
  }) async {
    final authHeaders = await authService.getAuthHeader();
    final body = jsonEncode({
      'header': header.toJson(),
      'details': details.map((e) => e.toJson()).toList(),
      'applies': applies.map((e) => e.toJson()).toList(),
      'payments': payments.map((e) => e.toJson()).toList(),
      'whts': whts.map((e) => e.toJson()).toList(),
      'action': action,
    });
    final response = await http.put(Uri.parse('$baseUrl/cm_transaction/$id'), headers: authHeaders, body: body);
    if (response.statusCode == 200) {
      return CmTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'บันทึกข้อมูลล้มเหลว');
    }
  }

  // ยกเลิก: ลงรายการบัญชีกลับรายการ ณ วันที่ยกเลิก (รายการเดิมยังอยู่) — ต้องระบุเหตุผล
  Future<CmTransaction> voidTransaction(int id, String reason) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(Uri.parse('$baseUrl/cm_transaction/$id/void'), headers: headers,
        body: json.encode({'void_reason': reason, 'user_id': authService.currentUser?.id}));
    if (response.statusCode == 200) {
      return CmTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'Void ล้มเหลว');
    }
  }

  // ลบร่าง (ต้องระบุเหตุผล) — เก็บเอกสารไว้ด้วยสถานะ Deleted เพื่อตรวจสอบ
  Future<void> deleteTransaction(int id, String reason) async {
    final headers = await authService.getAuthHeader();
    final response = await http.delete(Uri.parse('$baseUrl/cm_transaction/$id'), headers: headers,
        body: json.encode({'reason': reason, 'user_id': authService.currentUser?.id}));
    if (response.statusCode == 200 || response.statusCode == 204) return;
    if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'ลบข้อมูลล้มเหลว');
    }
  }

  // ถอยเป็นร่าง: Posted → Draft (ลบรายการบัญชี เก็บเลขที่ไว้ใช้ซ้ำ) — ต้องระบุเหตุผล
  Future<CmTransaction> reverseTransaction(int id, String reason) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(Uri.parse('$baseUrl/cm_transaction/$id/reverse'), headers: headers,
        body: json.encode({'reason': reason, 'user_id': authService.currentUser?.id}));
    if (response.statusCode == 200) {
      return CmTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'ถอยเป็นร่างล้มเหลว');
    }
  }

  // ── ขออนุมัติ (20/30/40/50 ต้องอนุมัติก่อน Post) — คิวอนุมัติกลาง doc_kind 'CM_TXN' ──
  Future<void> _approvalPut(int id, String action, Map<String, dynamic> body, String failMsg) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(Uri.parse('$baseUrl/cm_transaction/$id/$action'), headers: headers, body: json.encode(body));
    if (response.statusCode == 200) return;
    if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    }
    String msg = failMsg;
    try { msg = json.decode(response.body)['message'] ?? failMsg; } catch (_) {}
    throw Exception(msg);
  }

  Future<void> submitTransaction(int id, {required int menuId}) =>
      _approvalPut(id, 'submit', {'menu_id': menuId}, 'ส่งขออนุมัติล้มเหลว');
  Future<void> approveTransaction(int id, {String? remarks}) =>
      _approvalPut(id, 'approve', {'remarks': remarks}, 'อนุมัติล้มเหลว');
  Future<void> rejectTransaction(int id, {String? remarks}) =>
      _approvalPut(id, 'reject', {'remarks': remarks}, 'ปฏิเสธล้มเหลว');
  // Post เอกสารที่อนุมัติแล้ว จากข้อมูลที่บันทึกไว้
  Future<void> postTransaction(int id) => _approvalPut(id, 'post', {}, 'Post ล้มเหลว');
}
