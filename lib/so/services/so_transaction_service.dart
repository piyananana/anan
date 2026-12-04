// lib/so/services/so_transaction_service.dart — มิเรอร์ po_transaction_service.dart ทุกประการ (sys_module='41')
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/models/sa_module_document.dart';
import '../models/so_transaction.dart';
import '../../cd/models/cd_doc_salesperson.dart';

class SoTransactionService {
  final String baseUrl = AppConfig.apiSo;
  final AuthService authService = AuthService();

  // sys_module='41' (สั่งขาย - Sale Order, ดู sysModules ใน sa_anan_module.dart)
  Future<List<ModuleDocument>> fetchDocTypesByUser() async {
    final headers = await authService.getAuthHeader();
    final userId = authService.currentUser?.id ?? 0;
    final response = await http.get(
      Uri.parse('${AppConfig.apiSa}/sa_module_document/sys_module_user/41/$userId'),
      headers: headers,
    );
    if (response.statusCode == 200) {
      final List jsonList = json.decode(response.body);
      return jsonList.map((e) => ModuleDocument.fromJson(e as Map<String, dynamic>)).toList();
    }
    return [];
  }

  Future<List<SoTransactionHeader>> fetchRows({
    String? status,
    int? customerId,
    String? dateFrom,
    String? dateTo,
    String? search,
    bool includeDeleted = false, // ทุกสถานะรวมที่ลบแล้ว (หน้ารายการกรองสถานะเอง)
  }) async {
    final headers = await authService.getAuthHeader();
    final params = <String, String>{};
    if (status != null && status.isNotEmpty) params['status'] = status;
    if (customerId != null) params['customer_id'] = customerId.toString();
    if (dateFrom != null && dateFrom.isNotEmpty) params['date_from'] = dateFrom;
    if (dateTo != null && dateTo.isNotEmpty) params['date_to'] = dateTo;
    if (search != null && search.isNotEmpty) params['search'] = search;
    if (includeDeleted) params['include_deleted'] = '1';
    final uri = Uri.parse('$baseUrl/so_transaction').replace(queryParameters: params.isEmpty ? null : params);
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List).map((e) => SoTransactionHeader.fromJson(e as Map<String, dynamic>)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    }
    throw Exception('Failed to load SO list: ${response.body}');
  }

  Future<SoTransactionHeader> fetchRow(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/so_transaction/$id'), headers: headers);
    if (response.statusCode == 200) {
      return SoTransactionHeader.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    }
    throw Exception('Failed to load SO: ${response.body}');
  }

  Future<SoTransactionHeader> createTransaction({
    required SoTransactionHeader header,
    required List<SoTransactionDetail> details,
    List<DocSalesperson>? salespersons,
  }) async {
    final authHeaders = await authService.getAuthHeader();
    final body = jsonEncode({
      'header': header.toJson(),
      'details': details.map((e) => e.toJson()).toList(),
      if (salespersons != null) 'salespersons': salespersons.map((e) => e.toJson()).toList(),
    });
    final response = await http.post(Uri.parse('$baseUrl/so_transaction'), headers: authHeaders, body: body);
    if (response.statusCode == 201) {
      return SoTransactionHeader.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    }
    final err = json.decode(response.body);
    throw Exception(err['message'] ?? 'บันทึกใบสั่งขายล้มเหลว');
  }

  Future<SoTransactionHeader> updateTransaction({
    required int id,
    required SoTransactionHeader header,
    required List<SoTransactionDetail> details,
    List<DocSalesperson>? salespersons,
  }) async {
    final authHeaders = await authService.getAuthHeader();
    final body = jsonEncode({
      'header': header.toJson(),
      'details': details.map((e) => e.toJson()).toList(),
      if (salespersons != null) 'salespersons': salespersons.map((e) => e.toJson()).toList(),
    });
    final response = await http.put(Uri.parse('$baseUrl/so_transaction/$id'), headers: authHeaders, body: body);
    if (response.statusCode == 200) {
      return SoTransactionHeader.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized.');
    }
    final err = json.decode(response.body);
    throw Exception(err['message'] ?? 'แก้ไขใบสั่งขายล้มเหลว');
  }

  // คิวผู้อนุมัติ: ส่งอนุมัติ (menu_id = เมนูนี้) / อนุมัติ / ปฏิเสธ
  Future<SoTransactionHeader> _approvalPut(int id, String action, Map<String, dynamic> body, String failMsg) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(Uri.parse('$baseUrl/so_transaction/$id/$action'),
        headers: {...headers, 'Content-Type': 'application/json'}, body: json.encode(body));
    if (response.statusCode == 200) {
      return SoTransactionHeader.fromJson(json.decode(response.body));
    }
    final err = json.decode(response.body);
    throw Exception(err['message'] ?? failMsg);
  }

  Future<SoTransactionHeader> submitTransaction(int id, {required int menuId}) =>
      _approvalPut(id, 'submit', {'menu_id': menuId}, 'ส่งอนุมัติล้มเหลว');

  Future<SoTransactionHeader> approveTransaction(int id, {String? remarks}) =>
      _approvalPut(id, 'approve', {'remarks': remarks}, 'อนุมัติล้มเหลว');

  Future<SoTransactionHeader> rejectTransaction(int id, {String? remarks}) =>
      _approvalPut(id, 'reject', {'remarks': remarks}, 'ปฏิเสธล้มเหลว');

  /// ปิดเอกสาร — ใบที่ยังค้างต้องมีเหตุผล (backend REASON_REQUIRED), มีใบส่งร่างอ้างอิงปิดไม่ได้ (DRAFT_DLN)
  Future<SoTransactionHeader> closeTransaction(int id, {String? reason}) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(Uri.parse('$baseUrl/so_transaction/$id/close'),
        headers: {...headers, 'Content-Type': 'application/json'}, body: jsonEncode({'reason': reason ?? ''}));
    if (response.statusCode == 200) {
      return SoTransactionHeader.fromJson(json.decode(response.body));
    }
    final err = json.decode(response.body);
    throw Exception(err['message'] ?? 'ปิดใบสั่งขายล้มเหลว');
  }

  Future<SoTransactionHeader> voidTransaction(int id, String reason) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(Uri.parse('$baseUrl/so_transaction/$id/void'),
        headers: {...headers, 'Content-Type': 'application/json'}, body: jsonEncode({'reason': reason}));
    if (response.statusCode == 200) {
      return SoTransactionHeader.fromJson(json.decode(response.body));
    }
    final err = json.decode(response.body);
    throw Exception(err['message'] ?? 'ยกเลิกใบสั่งขายล้มเหลว');
  }

  // ถอย: อนุมัติแล้ว → ร่าง หรือ ปิดแล้ว → เปิดใหม่
  Future<SoTransactionHeader> reverseTransaction(int id, String reason) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(Uri.parse('$baseUrl/so_transaction/$id/reverse'),
        headers: {...headers, 'Content-Type': 'application/json'}, body: jsonEncode({'reason': reason}));
    if (response.statusCode == 200) {
      return SoTransactionHeader.fromJson(json.decode(response.body));
    }
    final err = json.decode(response.body);
    throw Exception(err['message'] ?? 'ถอยใบสั่งขายล้มเหลว');
  }

  // ลบร่าง (เก็บไว้ด้วยสถานะ Deleted)
  Future<void> deleteTransaction(int id, String reason) async {
    final headers = await authService.getAuthHeader();
    final response = await http.delete(Uri.parse('$baseUrl/so_transaction/$id'),
        headers: {...headers, 'Content-Type': 'application/json'}, body: jsonEncode({'reason': reason}));
    if (response.statusCode == 200 || response.statusCode == 204) return;
    final err = json.decode(response.body);
    throw Exception(err['message'] ?? 'ลบใบสั่งขายล้มเหลว');
  }

  // สำหรับ document picker ในหน้าจอ DLN (อ้างอิง SO)
  Future<List<Map<String, dynamic>>> fetchDeliverableLines({int? customerId, String? search}) async {
    final headers = await authService.getAuthHeader();
    final params = <String, String>{};
    if (customerId != null) params['customer_id'] = customerId.toString();
    if (search != null && search.isNotEmpty) params['search'] = search;
    final uri = Uri.parse('$baseUrl/so_transaction/deliverable_lines').replace(queryParameters: params.isEmpty ? null : params);
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return List<Map<String, dynamic>>.from(json.decode(response.body) as List);
    }
    throw Exception('Failed to load SO deliverable lines: ${response.body}');
  }

  // ราคาแนะนำจาก im_price_list — ลำดับความเจาะจง 2 ชั้น (SALES): ตารางราคาที่ลูกค้ารายนี้ผูกตรง
  // (ar_customer.price_list_id) > ลิสต์กลาง (is_default=true) — im_price_group เป็นแค่ป้ายกำกับ/หมวดหมู่ของตาราง
  // ราคา ไม่มีผลต่อการเลือกลิสต์เลย ภายในลิสต์ที่เลือกได้ยังกรองด้วย uomId (ถ้าระบุ) และ min_qty tier ตาม qty ด้วย
  // คืน map ว่างถ้าไม่พบ (ผู้เรียกต้องรองรับการกรอกราคาเองได้เสมอ ไม่ใช่ error)
  Future<Map<String, dynamic>> resolvePrice({
    required int itemId,
    required int customerId,
    required double qty,
    required String docDate,
    int? uomId,
    String? currencyCode, // ระบุ = ใช้เฉพาะตารางราคาสกุลเงินนี้ (เอกสาร IM ฝั่งขาย)
    // ระบุ = เอกสารคิดราคารวม VAT หรือไม่ — backend แปลงราคาตามตารางให้ตรงกับเอกสารด้วย vatRate ของบรรทัด
    bool? priceIncludesVat,
    double vatRate = 0,
  }) async {
    final headers = await authService.getAuthHeader();
    final uri = Uri.parse('${AppConfig.apiIm}/im_price_list/resolve_price').replace(queryParameters: {
      'item_id': itemId.toString(),
      'list_type': 'SALES',
      'customer_id': customerId.toString(),
      'qty': qty.toString(),
      'doc_date': docDate,
      if (uomId != null) 'uom_id': uomId.toString(),
      if (currencyCode != null) 'currency_code': currencyCode,
      if (priceIncludesVat != null) 'price_includes_vat': priceIncludesVat.toString(),
      if (priceIncludesVat != null) 'vat_rate': vatRate.toString(),
    });
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return json.decode(response.body) as Map<String, dynamic>;
    }
    return {};
  }
}
