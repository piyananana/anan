import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/models/sa_module_document.dart';
import '../models/ap_transaction.dart';
import '../models/ap_gl_account_setup.dart';

class RaAlreadyPaidException implements Exception {
  final String paymentDocNo;
  const RaAlreadyPaidException(this.paymentDocNo);
}

class ApTransactionService {
  final String baseUrl = AppConfig.apiAp;
  final AuthService authService = AuthService();

  // sys_module='21' (บัญชีเจ้าหนี้ - Accounts Payable, ดู sysModules ใน sa_anan_module.dart) — ใช้ sys_module
  // แทนการผูกกับ doc_code ของโหนดแม่ตัวใดตัวหนึ่งตายตัว (เดิม hardcode 'AP') เพื่อให้ผู้ใช้สร้างโหนดแม่/ประเภทเอกสาร
  // ได้หลายชุดภายใต้โมดูลนี้แล้วยังค้นพบได้ทั้งหมด (มิเรอร์การแก้ไขเดียวกันที่ทำใน Po/ImTransactionService)
  Future<List<ModuleDocument>> fetchDocTypesByUser() async {
    final headers = await authService.getAuthHeader();
    final userId = authService.currentUser?.id ?? 0;
    final response = await http.get(
      Uri.parse('${AppConfig.apiSa}/sa_module_document/sys_module_user/21/$userId'),
      headers: headers,
    );
    if (response.statusCode == 200) {
      final List jsonList = json.decode(response.body);
      return jsonList.map((e) => ModuleDocument.fromJson(e as Map<String, dynamic>)).toList();
    } else {
      return [];
    }
  }

  Future<List<ApTransactionHeader>> fetchRows({
    int? vendorId,
    String? docType,
    String? status,
    String? dateFrom,
    String? dateTo,
    String? search,
    int? branchId,
    int? dim1Id,
    int? dim2Id,
    int? dim3Id,
    int? dim4Id,
    int? dim5Id,
    bool includeDeleted = false, // ทุกสถานะรวมที่ลบแล้ว (หน้ารายการกรองสถานะเอง)
  }) async {
    final headers = await authService.getAuthHeader();
    final queryParams = <String, String>{};
    if (vendorId != null) queryParams['vendor_id'] = vendorId.toString();
    if (docType != null && docType.isNotEmpty) queryParams['doc_type'] = docType;
    if (status != null && status.isNotEmpty) queryParams['status'] = status;
    if (dateFrom != null && dateFrom.isNotEmpty) queryParams['date_from'] = dateFrom;
    if (dateTo != null && dateTo.isNotEmpty) queryParams['date_to'] = dateTo;
    if (search != null && search.isNotEmpty) queryParams['search'] = search;
    if (branchId != null) queryParams['branch_id'] = branchId.toString();
    if (dim1Id != null) queryParams['dim1_id'] = dim1Id.toString();
    if (dim2Id != null) queryParams['dim2_id'] = dim2Id.toString();
    if (dim3Id != null) queryParams['dim3_id'] = dim3Id.toString();
    if (dim4Id != null) queryParams['dim4_id'] = dim4Id.toString();
    if (dim5Id != null) queryParams['dim5_id'] = dim5Id.toString();
    if (includeDeleted) queryParams['include_deleted'] = '1';

    final uri = Uri.parse('$baseUrl/ap_transaction').replace(queryParameters: queryParams);
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List)
          .map((e) => ApTransactionHeader.fromJson(e)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('โหลดข้อมูล AP transaction ล้มเหลว: ${response.statusCode}');
    }
  }

  Future<ApTransaction> fetchRow(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/ap_transaction/$id'),
      headers: headers,
    );
    if (response.statusCode == 200) {
      return ApTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('โหลดข้อมูล AP transaction ล้มเหลว: ${response.statusCode}');
    }
  }

  Future<List<ApOpenInvoice>> fetchOpenInvoices(int vendorId) async {
    final headers = await authService.getAuthHeader();
    final uri = Uri.parse('$baseUrl/ap_transaction/open_invoices')
        .replace(queryParameters: {'vendor_id': vendorId.toString()});
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List)
          .map((e) => ApOpenInvoice.fromJson(e)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('โหลด open invoices ล้มเหลว: ${response.statusCode}');
    }
  }

  // transactionId = เอกสารที่เปิดอยู่ — รวมใบมัดจำที่เอกสารนั้นหักไว้แล้ว
  // ใบลดหนี้ ('30') ที่ยังหักได้ — หักในใบจ่ายชำระ (apply_type 'cn'); transactionId = ใบจ่ายที่เปิดอยู่ (บวกยอดที่ใบนั้นหักไว้กลับ)
  Future<List<ApOpenInvoice>> fetchOpenCreditNotes(int vendorId, {int transactionId = 0}) async {
    final headers = await authService.getAuthHeader();
    final uri = Uri.parse('$baseUrl/ap_transaction/open_credit_notes')
        .replace(queryParameters: {'vendor_id': vendorId.toString(), if (transactionId > 0) 'transaction_id': transactionId.toString()});
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List).map((e) => ApOpenInvoice.fromJson(e)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('โหลดใบลดหนี้ล้มเหลว: ${response.statusCode}');
    }
  }

  Future<List<ApOpenInvoice>> fetchOpenAdvances(int vendorId, {int transactionId = 0}) async {
    final headers = await authService.getAuthHeader();
    final uri = Uri.parse('$baseUrl/ap_transaction/open_advances')
        .replace(queryParameters: {'vendor_id': vendorId.toString(), if (transactionId > 0) 'transaction_id': transactionId.toString()});
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List)
          .map((e) => ApOpenInvoice.fromJson(e)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('โหลด open advances ล้มเหลว: ${response.statusCode}');
    }
  }

  Future<List<ApOpenInvoice>> fetchOpenRemittanceAdvices(int vendorId) async {
    final headers = await authService.getAuthHeader();
    final uri = Uri.parse('$baseUrl/ap_transaction/open_remittance_advices')
        .replace(queryParameters: {'vendor_id': vendorId.toString()});
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List)
          .map((e) => ApOpenInvoice.fromJson(e)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('โหลด open RA ล้มเหลว: ${response.statusCode}');
    }
  }

  Future<List<ApOpenInvoice>> fetchRaInvoices(int raId) async {
    final headers = await authService.getAuthHeader();
    final uri = Uri.parse('$baseUrl/ap_transaction/ra_invoices')
        .replace(queryParameters: {'ra_id': raId.toString()});
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List)
          .map((e) => ApOpenInvoice.fromJson(e)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('โหลด RA invoices ล้มเหลว: ${response.statusCode}');
    }
  }

  // ดึงเอกสารใบแจ้งชำระ (RA) จากเลขที่เอกสาร (สำหรับ auto-fill apply rows ของ Payment)
  // throws RaAlreadyPaidException (409) ถ้า RA ถูกจ่ายชำระไปแล้ว
  // viewOnly=true: ข้ามการตรวจสอบสถานะจ่ายแล้ว ใช้สำหรับแสดงข้อมูลใน view mode
  Future<ApTransaction?> fetchRemittanceAdviceByDocNo(String docNo, {bool viewOnly = false}) async {
    final headers = await authService.getAuthHeader();
    final params = {'doc_no': docNo, if (viewOnly) 'view': 'true'};
    final uri = Uri.parse('$baseUrl/ap_transaction/remittance_advice_by_doc_no')
        .replace(queryParameters: params);
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      final body = json.decode(response.body);
      if (body == null) return null;
      return ApTransaction.fromJson(body as Map<String, dynamic>);
    } else if (response.statusCode == 404) {
      return null;
    } else if (response.statusCode == 409) {
      final body = json.decode(response.body) as Map<String, dynamic>;
      throw RaAlreadyPaidException(body['payment_doc_no'] as String? ?? '');
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('ดึงข้อมูลใบแจ้งชำระล้มเหลว: ${response.statusCode}');
    }
  }

  Future<ApTransaction> createTransaction({
    required ApTransactionHeader header,
    required List<ApTransactionDetail> details,
    required List<ApTransactionApply> applies,
    required List<ApTransactionPayment> payments,
    required List<ApTransactionWht> whts,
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
    final response = await http.post(
      Uri.parse('$baseUrl/ap_transaction'),
      headers: authHeaders,
      body: body,
    );
    if (response.statusCode == 201) {
      return ApTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'บันทึกข้อมูลล้มเหลว');
    }
  }

  Future<ApTransaction> updateTransaction({
    required int id,
    required ApTransactionHeader header,
    required List<ApTransactionDetail> details,
    required List<ApTransactionApply> applies,
    required List<ApTransactionPayment> payments,
    required List<ApTransactionWht> whts,
  }) async {
    final authHeaders = await authService.getAuthHeader();
    final body = jsonEncode({
      'header': header.toJson(),
      'details': details.map((e) => e.toJson()).toList(),
      'applies': applies.map((e) => e.toJson()).toList(),
      'payments': payments.map((e) => e.toJson()).toList(),
      'whts': whts.map((e) => e.toJson()).toList(),
    });
    final response = await http.put(
      Uri.parse('$baseUrl/ap_transaction/$id'),
      headers: authHeaders,
      body: body,
    );
    if (response.statusCode == 200) {
      return ApTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'บันทึกข้อมูลล้มเหลว');
    }
  }

  // ยกเลิก: ลงรายการบัญชีกลับรายการ ณ วันที่ยกเลิก (รายการเดิมยังอยู่) — ต้องระบุเหตุผล
  Future<ApTransaction> voidTransaction(int id, String reason) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/ap_transaction/$id/void'),
      headers: headers,
      body: jsonEncode({'void_reason': reason, 'user_id': authService.currentUser?.id}),
    );
    if (response.statusCode == 200) {
      return ApTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'Void ล้มเหลว');
    }
  }

  // ส่งอนุมัติ — รองรับเฉพาะ RA(70) หรือ Payment(80) ที่ไม่มีเลขที่อ้างอิง (ยังไม่ได้ผ่านการอนุมัติมาจาก RA/Payment Run)
  // ถ้าเมนูนี้ไม่มีผู้มีสิทธิ์อนุมัติสำหรับประเภทเอกสารนี้ backend จะข้ามขั้นตอนอนุมัติให้อัตโนมัติ (ผ่านตรงไป Approved)
  Future<void> submitTransaction(int id, {required int menuId}) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/ap_transaction/$id/submit'),
      headers: headers,
      body: jsonEncode({'menu_id': menuId}),
    );
    if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else if (response.statusCode != 200) {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'ส่งอนุมัติล้มเหลว');
    }
  }

  Future<void> approveTransaction(int id, {String? remarks}) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/ap_transaction/$id/approve'),
      headers: headers,
      body: jsonEncode({'remarks': remarks}),
    );
    if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else if (response.statusCode != 200) {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'อนุมัติล้มเหลว');
    }
  }

  // ปฏิเสธ — เอกสารจะย้อนกลับไปเป็น Draft ให้ผู้ส่งแก้ไขหรือลบทิ้งเองได้
  Future<void> rejectTransaction(int id, {String? remarks}) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/ap_transaction/$id/reject'),
      headers: headers,
      body: jsonEncode({'remarks': remarks}),
    );
    if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else if (response.statusCode != 200) {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'ปฏิเสธล้มเหลว');
    }
  }

  // Post เอกสาร Draft/Approved ที่บันทึกไว้แล้ว (มี id) — ใช้หลังผ่านอนุมัติ หรือเปิด Draft เดิมมา Post
  Future<ApTransaction> postTransaction(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/ap_transaction/$id/post'),
      headers: headers,
    );
    if (response.statusCode == 200) {
      return ApTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'Post ล้มเหลว');
    }
  }

  Future<ApGlAccountSetup?> fetchSetupByDocCode(String docCode) async {
    final headers = await authService.getAuthHeader();
    final res = await http.get(
      Uri.parse('$baseUrl/ap_gl_account_setup/$docCode'),
      headers: headers,
    );
    if (res.statusCode == 200) return ApGlAccountSetup.fromJson(json.decode(res.body));
    return null;
  }

  // ลบ (เฉพาะ Draft, ต้องระบุเหตุผล) — backend เก็บแถวไว้ด้วยสถานะ Deleted เพื่อตรวจสอบ
  Future<void> deleteTransaction(int id, String reason) async {
    final headers = await authService.getAuthHeader();
    final response = await http.delete(
      Uri.parse('$baseUrl/ap_transaction/$id'),
      headers: headers,
      body: jsonEncode({'reason': reason, 'user_id': authService.currentUser?.id}),
    );
    if (response.statusCode == 200 || response.statusCode == 204) return;
    if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'ลบข้อมูลล้มเหลว');
    }
  }

  // ถอยเป็นร่าง: Posted → Draft (ลบรายการบัญชี เก็บเลขที่ไว้ใช้ซ้ำ) หรือ Submitted/Approved → Draft (ต้องขออนุมัติใหม่)
  Future<ApTransaction> reverseTransaction(int id, String reason) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/ap_transaction/$id/reverse'),
      headers: headers,
      body: jsonEncode({'reason': reason, 'user_id': authService.currentUser?.id}),
    );
    if (response.statusCode == 200) {
      return ApTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'ถอยเป็นร่างล้มเหลว');
    }
  }
}
