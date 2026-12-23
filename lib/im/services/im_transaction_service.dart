// lib/im/services/im_transaction_service.dart
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/models/sa_module_document.dart';
import '../models/im_transaction.dart';
import '../models/im_gl_account_setup.dart';
import '../../utils/date_utils.dart';
import '../../cd/models/cd_doc_salesperson.dart';

class ImTransactionService {
  final String baseUrl = AppConfig.apiIm;
  final AuthService authService = AuthService();

  // sys_module='31' (สินค้าคงคลัง - Inventory Management, ดู sysModules ใน sa_anan_module.dart) — ใช้ sys_module
  // แทนการผูกกับ doc_code ของโหนดแม่ตัวใดตัวหนึ่งตายตัว (เดิม hardcode 'IM') เพื่อให้ผู้ใช้สร้างโหนดแม่/ประเภทเอกสาร
  // ได้หลายชุดภายใต้โมดูลนี้ (เช่น แยกตามประเภทการบันทึกบัญชี) แล้วยังค้นพบได้ทั้งหมด ไม่ผูกกับชื่อโหนดแม่ใดโหนดหนึ่ง
  // (มิเรอร์การแก้ไขเดียวกันที่ทำใน PoTransactionService — ดู pattern เดียวกันที่นั่น) วันนี้ผลลัพธ์เหมือนเดิมทุกประการ
  // เพราะ doc type ของ IM ทั้งหมดยังอยู่ใต้โหนดแม่ตัวเดียว (doc_code='IM') แต่รองรับการแยกโหนดในอนาคตได้ทันที
  Future<List<ModuleDocument>> fetchDocTypesByUser() async {
    final headers = await authService.getAuthHeader();
    final userId = authService.currentUser?.id ?? 0;
    final response = await http.get(
      Uri.parse('${AppConfig.apiSa}/sa_module_document/sys_module_user/31/$userId'),
      headers: headers,
    );
    if (response.statusCode == 200) {
      final List jsonList = json.decode(response.body);
      return jsonList.map((e) => ModuleDocument.fromJson(e as Map<String, dynamic>)).toList();
    } else {
      return [];
    }
  }

  Future<List<ImTransactionHeader>> fetchRows({
    String? docCode,
    String? status,
    int? warehouseId,
    String? dateFrom,
    String? dateTo,
    String? search,
    bool includeDeleted = false, // ทุกสถานะรวมที่ลบแล้ว (หน้ารายการกรองสถานะเอง)
  }) async {
    final headers = await authService.getAuthHeader();
    final queryParams = <String, String>{};
    if (docCode != null && docCode.isNotEmpty) queryParams['doc_code'] = docCode;
    if (status != null && status.isNotEmpty) queryParams['status'] = status;
    if (warehouseId != null) queryParams['warehouse_id'] = warehouseId.toString();
    if (dateFrom != null && dateFrom.isNotEmpty) queryParams['date_from'] = dateFrom;
    if (dateTo != null && dateTo.isNotEmpty) queryParams['date_to'] = dateTo;
    if (search != null && search.isNotEmpty) queryParams['search'] = search;
    if (includeDeleted) queryParams['include_deleted'] = '1';

    final uri = Uri.parse('$baseUrl/im_transaction').replace(queryParameters: queryParams);
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List)
          .map((e) => ImTransactionHeader.fromJson(e)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('โหลดข้อมูลธุรกรรมสินค้าล้มเหลว: ${response.statusCode}');
    }
  }

  Future<ImTransaction> fetchRow(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/im_transaction/$id'),
      headers: headers,
    );
    if (response.statusCode == 200) {
      return ImTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('โหลดข้อมูลธุรกรรมสินค้าล้มเหลว: ${response.statusCode}');
    }
  }

  // ยอดคงเหลือปัจจุบันตาม item/warehouse/location/lot หรือ serial — ใช้ prefill "ยอดระบบ" ตอนเพิ่มบรรทัดนับสต็อก
  Future<double> fetchSystemQty({
    required int itemId,
    required int warehouseId,
    int? locationId,
    String? lotNo,
    String? serialNo,
  }) async {
    final headers = await authService.getAuthHeader();
    final queryParams = <String, String>{
      'item_id': itemId.toString(),
      'warehouse_id': warehouseId.toString(),
      if (locationId != null) 'location_id': locationId.toString(),
      if (lotNo != null && lotNo.isNotEmpty) 'lot_no': lotNo,
      if (serialNo != null && serialNo.isNotEmpty) 'serial_no': serialNo,
    };
    final uri = Uri.parse('$baseUrl/im_transaction/system_qty').replace(queryParameters: queryParams);
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      final body = json.decode(response.body);
      return double.tryParse(body['system_qty']?.toString() ?? '0') ?? 0;
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('โหลดยอดคงเหลือระบบล้มเหลว: ${response.statusCode}');
    }
  }

  // เอกสาร GRN/DLN ที่ Post แล้ว ให้เลือกเป็นต้นฉบับสำหรับ '15' (คืนสินค้าผู้ขาย) / '35' (รับคืนจากลูกค้า)
  Future<List<ImReturnableDoc>> fetchReturnableDocs({
    required String family, // 'GRN' | 'DLN'
    int? vendorId,
    int? customerId,
    String? search,
  }) async {
    final headers = await authService.getAuthHeader();
    final queryParams = <String, String>{
      'family': family,
      if (vendorId != null) 'vendor_id': vendorId.toString(),
      if (customerId != null) 'customer_id': customerId.toString(),
      if (search != null && search.isNotEmpty) 'search': search,
    };
    final uri = Uri.parse('$baseUrl/im_transaction/returnable_docs').replace(queryParameters: queryParams);
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List)
          .map((e) => ImReturnableDoc.fromJson(e as Map<String, dynamic>)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('โหลดรายการเอกสารต้นฉบับล้มเหลว: ${response.statusCode}');
    }
  }

  // บรรทัดของเอกสารต้นฉบับที่เลือก พร้อมจำนวนคงเหลือที่คืนได้ต่อบรรทัด
  Future<List<ImReturnableLine>> fetchReturnableLines(int refImTransactionId) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/im_transaction/$refImTransactionId/returnable_lines'),
      headers: headers,
    );
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List)
          .map((e) => ImReturnableLine.fromJson(e as Map<String, dynamic>)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('โหลดบรรทัดเอกสารต้นฉบับล้มเหลว: ${response.statusCode}');
    }
  }

  Future<ImTransaction> createTransaction({
    required ImTransactionHeader header,
    required List<ImTransactionDetail> details,
    required String action,
    List<DocSalesperson>? salespersons, // null = ไม่ส่ง (เอกสารที่ไม่ใช่ฝั่งขาย)
    List<ImAdvance>? advances, // เงินมัดจำที่หักในใบตั้งหนี้/ใบแจ้งหนี้อัตโนมัติ — null = ไม่ส่ง
    List<ImCashPayment>? payments, // ขายเงินสด ('33') — null = ไม่ส่ง
    List<ImCashWht>? whts,
    bool confirmNearExpiry = false, // ยืนยันส่งล็อตใกล้หมดอายุ (ต้องมีสิทธิ์อนุมัติ)
    bool confirmBackdate = false, // ยืนยันโพสต์เอกสารย้อนวันที่ (มีเอกสารที่โพสต์แล้ววันที่หลังกว่า)
  }) async {
    final authHeaders = await authService.getAuthHeader();
    final body = jsonEncode({
      'header': header.toJson(),
      'details': details.map((e) => e.toJson()).toList(),
      'action': action,
      if (confirmNearExpiry) 'confirm_near_expiry': true,
      if (confirmBackdate) 'confirm_backdate': true,
      if (salespersons != null) 'salespersons': salespersons.map((e) => e.toJson()).toList(),
      if (advances != null) 'advances': advances.map((e) => e.toJson()).toList(),
      if (payments != null) 'payments': payments.map((e) => e.toJson()).toList(),
      if (whts != null) 'whts': whts.map((e) => e.toJson()).toList(),
    });
    final response = await http.post(
      Uri.parse('$baseUrl/im_transaction'),
      headers: authHeaders,
      body: body,
    );
    if (response.statusCode == 201) {
      return ImTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      _throwImError(response.body, 'บันทึกข้อมูลล้มเหลว');
    }
  }

  Future<ImTransaction> updateTransaction({
    required int id,
    required ImTransactionHeader header,
    required List<ImTransactionDetail> details,
    List<DocSalesperson>? salespersons,
    List<ImAdvance>? advances,
    List<ImCashPayment>? payments,
    List<ImCashWht>? whts,
  }) async {
    final authHeaders = await authService.getAuthHeader();
    final body = jsonEncode({
      'header': header.toJson(),
      'details': details.map((e) => e.toJson()).toList(),
      if (salespersons != null) 'salespersons': salespersons.map((e) => e.toJson()).toList(),
      if (advances != null) 'advances': advances.map((e) => e.toJson()).toList(),
      if (payments != null) 'payments': payments.map((e) => e.toJson()).toList(),
      if (whts != null) 'whts': whts.map((e) => e.toJson()).toList(),
    });
    final response = await http.put(
      Uri.parse('$baseUrl/im_transaction/$id'),
      headers: authHeaders,
      body: body,
    );
    if (response.statusCode == 200) {
      return ImTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'บันทึกข้อมูลล้มเหลว');
    }
  }

  // ใบมัดจำที่ยังมียอดคงเหลือ — ผู้ขาย = ใบจ่ายมัดจำ AP, ลูกค้า = ใบรับมัดจำ AR (ใช้ endpoint ของ AP/AR เอง)
  Future<List<ImOpenAdvance>> fetchOpenAdvances({int? vendorId, int? customerId}) async {
    final headers = await authService.getAuthHeader();
    final uri = vendorId != null
        ? Uri.parse('${AppConfig.apiAp}/ap_transaction/open_advances?vendor_id=$vendorId')
        : Uri.parse('${AppConfig.apiAr}/ar_transaction/open_advances?customer_id=$customerId');
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List).map((e) => ImOpenAdvance.fromJson(e as Map<String, dynamic>)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      throw Exception('โหลดใบมัดจำล้มเหลว: ${response.statusCode}');
    }
  }

  Future<ImTransaction> postTransaction(int id, {bool confirmNearExpiry = false, bool confirmBackdate = false}) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/im_transaction/$id/post'),
      headers: headers,
      body: confirmNearExpiry || confirmBackdate
          ? jsonEncode({if (confirmNearExpiry) 'confirm_near_expiry': true, if (confirmBackdate) 'confirm_backdate': true})
          : null,
    );
    if (response.statusCode == 200) {
      return ImTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      _throwImError(response.body, 'Post ล้มเหลว');
    }
  }

  // Post AP/GL สำหรับ '12' (รับสินค้า รอตั้งหนี้) — ครั้งที่สองเมื่อได้ใบกำกับผู้ขายแล้ว บันทึกเลขที่ใบกำกับ +
  // billed cost รายบรรทัดในคำขอเดียวกันได้เลย ไม่บังคับต้อง Save แยกก่อน
  Future<ImTransaction> postBilling({
    required int id,
    required String refNo,
    required List<ImTransactionDetail> details,
    List<ImAdvance>? advances,
    required DateTime vendorInvoiceDate,
    required bool priceIncludesVat,
  }) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/im_transaction/$id/post_billing'),
      headers: headers,
      body: jsonEncode({
        'ref_no': refNo,
        // วันที่ใบกำกับ = วันที่/งวดของใบตั้งหนี้ AP, ราคารวม VAT ตามรูปแบบของใบกำกับจริง
        'vendor_invoice_date': formatLocalDate(vendorInvoiceDate),
        'price_includes_vat': priceIncludesVat,
        // ราคาตามใบกำกับในสกุลเงินเอกสาร (backend คูณอัตราแลกเปลี่ยนเอง)
        'lines': details.map((d) => {'id': d.id, 'billed_unit_cost_fc': d.billedUnitCostFc, 'billed_unit_cost': d.billedUnitCost,
            'discount_percent': d.discountPercent, 'vat_type': d.vatType, 'vat_rate': d.vatRate}).toList(),
        if (advances != null) 'advances': advances.map((e) => e.toJson()).toList(),
      }),
    );
    if (response.statusCode == 200) {
      return ImTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'Post AP/GL ล้มเหลว');
    }
  }

  // Post AR/GL สำหรับ '32' (ส่งสินค้า รอตั้งหนี้) — ครั้งที่สองเมื่อจะออกใบแจ้งหนี้จริงให้ลูกค้า บันทึกเลขที่อ้างอิง +
  // ราคาขายรายบรรทัดในคำขอเดียวกันได้เลย ไม่บังคับต้อง Save แยกก่อน (ต้นทุนขายถูก Post ไปแล้วตอน Post IM)
  Future<ImTransaction> postBillingDln({
    required int id,
    required String refNo,
    required List<ImTransactionDetail> details,
    List<DocSalesperson>? salespersons,
    String? customerPoNo,
    DateTime? customerPoDate,
    double? exchangeRate,
    List<ImAdvance>? advances,
    double? billDiscountPercent,
    double? cashDiscountAmount,
    bool sendCreditTerm = false,
    int? creditTermMonths,
    int? creditTermDays,
    DateTime? dueDate,
    String? lineFooterText,
  }) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/im_transaction/$id/post_billing_ar'),
      headers: headers,
      body: jsonEncode({
        'ref_no': refNo,
        if (lineFooterText != null) 'line_footer_text': lineFooterText,
        if (exchangeRate != null) 'exchange_rate': exchangeRate,
        'customer_po_no': customerPoNo,
        'customer_po_date': customerPoDate != null ? formatLocalDate(customerPoDate) : null,
        if (billDiscountPercent != null) 'bill_discount_percent': billDiscountPercent,
        if (cashDiscountAmount != null) 'cash_discount_amount': cashDiscountAmount,
        if (sendCreditTerm) ...{
          'credit_term_months': creditTermMonths,
          'credit_term_days': creditTermDays,
          'due_date': dueDate != null ? formatLocalDate(dueDate) : null,
        },
        'lines': details.map((d) => {'id': d.id, 'unit_price': d.unitPrice, 'discount_percent': d.discountPercent,
            if (d.discountText != null) 'discount_text': d.discountText,
            if (d.discountText != null) 'line_discount_amount': d.lineDiscountAmount,
            if (d.discountText != null) 'net_unit_price': d.netUnitPrice,
            'vat_type': d.vatType, 'vat_rate': d.vatRate}).toList(),
        if (salespersons != null) 'salespersons': salespersons.map((e) => e.toJson()).toList(),
        if (advances != null) 'advances': advances.map((e) => e.toJson()).toList(),
      }),
    );
    if (response.statusCode == 200) {
      return ImTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'Post AR/GL ล้มเหลว');
    }
  }

  Future<ImTransaction> voidTransaction(int id, String reason) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/im_transaction/$id/void'),
      headers: headers,
      body: jsonEncode({'reason': reason}),
    );
    if (response.statusCode == 200) {
      return ImTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'Void ล้มเหลว');
    }
  }

  /// บันทึกผลตรวจรับทีหลัง (เอกสาร Post แล้วก็ได้ — ไม่แตะสต็อก/GL) · lines = [{id, rejected_qty, reject_reason_id}]
  Future<void> saveInspection(int id, Map<String, dynamic> body) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/im_transaction/$id/inspection'),
      headers: headers,
      body: jsonEncode(body),
    );
    if (response.statusCode == 200) return;
    if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    }
    final err = json.decode(response.body);
    throw Exception(err['message'] ?? 'บันทึกผลตรวจรับไม่สำเร็จ');
  }

  Future<ImTransaction> reverseToDraft(int id, String reason) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/im_transaction/$id/reverse_to_draft'),
      headers: headers,
      body: jsonEncode({'reason': reason}),
    );
    if (response.statusCode == 200) {
      return ImTransaction.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'ถอยกลับเป็นฉบับร่างล้มเหลว');
    }
  }

  Future<void> deleteTransaction(int id, String reason) async {
    final headers = await authService.getAuthHeader();
    final response = await http.delete(
      Uri.parse('$baseUrl/im_transaction/$id'),
      headers: headers,
      body: jsonEncode({'reason': reason}),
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

  Future<ImGlAccountSetup?> fetchSetupByDocCode(String docCode) async {
    final headers = await authService.getAuthHeader();
    final res = await http.get(
      Uri.parse('$baseUrl/im_gl_account_setup/$docCode'),
      headers: headers,
    );
    if (res.statusCode == 200) return ImGlAccountSetup.fromJson(json.decode(res.body));
    return null;
  }

  // บัญชีที่ตอน Post จะใช้ต่อสินค้า — ใช้ทำตัวอย่างรายการบัญชีให้ตรงกับ backend (null = โหลดไม่ได้ ใช้ค่าจากการตั้งค่าแทน)
  Future<ImGlAccounts?> fetchGlAccounts({required String docCode, int? warehouseId, int? toWarehouseId, required List<int> itemIds,
      int? customerId, int? vendorId, List<Map<String, dynamic>> payments = const []}) async {
    final headers = await authService.getAuthHeader();
    final res = await http.post(
      Uri.parse('$baseUrl/im_transaction/gl_accounts'),
      headers: headers,
      body: json.encode({'doc_code': docCode, 'warehouse_id': warehouseId, 'to_warehouse_id': toWarehouseId, 'item_ids': itemIds,
        'customer_id': customerId, 'vendor_id': vendorId, 'payments': payments}),
    );
    if (res.statusCode == 200) return ImGlAccounts.fromJson(json.decode(res.body) as Map<String, dynamic>);
    return null;
  }

  // มิติของเอกสารต้นทาง (slot → value id) — null = เอกสารต้นทางไม่มีมิติ (ไม่ล็อก)
  Future<Map<int, int?>?> fetchRefDims({int? poId, int? soId, int? moId}) async {
    if (poId == null && soId == null && moId == null) return null;
    final headers = await authService.getAuthHeader();
    final q = [if (poId != null) 'po_id=$poId', if (soId != null) 'so_id=$soId', if (moId != null) 'mo_id=$moId'].join('&');
    final res = await http.get(Uri.parse('$baseUrl/im_transaction/ref_dims?$q'), headers: headers);
    if (res.statusCode != 200) return null;
    final j = json.decode(res.body);
    if (j is! Map<String, dynamic>) return null;
    return {for (var i = 1; i <= 5; i++) i: j['dim${i}_id'] as int?};
  }

}

/// Post ล็อตใกล้หมดอายุที่ส่งให้ลูกค้า — ต้องยืนยัน (canConfirm = ผู้ใช้มีสิทธิ์อนุมัติในเมนูเอกสารสินค้า) lot/serial ขั้นที่ 1
class ImLotNearExpiryException implements Exception {
  final String message;
  final bool canConfirm;
  final List<Map<String, dynamic>> lots;
  ImLotNearExpiryException(this.message, this.canConfirm, this.lots);
  @override
  String toString() => message;
}

// เอกสารลงย้อนวันที่ (409 BACKDATED) — laterDocs: เอกสารที่โพสต์แล้ววันที่หลังกว่า ของสินค้า × คลังเดียวกัน (สูงสุด 20 ใบ)
class ImBackdatedException implements Exception {
  final String message;
  final int total;
  final List<Map<String, dynamic>> laterDocs;
  ImBackdatedException(this.message, this.total, this.laterDocs);
  @override
  String toString() => message;
}

Never _throwImError(String body, String fallback) {
  dynamic err;
  try {
    err = json.decode(body);
  } catch (_) {
    throw Exception(fallback);
  }
  if (err is Map && err['code'] == 'LOT_NEAR_EXPIRY') {
    throw ImLotNearExpiryException('${err['message'] ?? fallback}', err['can_confirm'] == true,
        [for (final l in (err['lots'] as List? ?? const [])) Map<String, dynamic>.from(l as Map)]);
  }
  if (err is Map && err['code'] == 'BACKDATED') {
    throw ImBackdatedException('${err['message'] ?? fallback}', (err['later_total'] as num?)?.toInt() ?? 0,
        [for (final d in (err['later_docs'] as List? ?? const [])) Map<String, dynamic>.from(d as Map)]);
  }
  throw Exception(err is Map ? (err['message'] ?? fallback) : fallback);
}
