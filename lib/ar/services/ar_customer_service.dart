import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../models/ar_customer.dart';
import '../models/ar_customer_summary.dart';

class ArCustomerService {
  final String baseUrl = AppConfig.apiAr;
  final AuthService authService = AuthService();

  Future<List<ArCustomer>> fetchRows({String? search}) async {
    final headers = await authService.getAuthHeader();
    final uri = Uri.parse('$baseUrl/ar_customer').replace(
      queryParameters: {
        if (search != null && search.isNotEmpty) 'search': search,
      },
    );
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      List jsonResponse = json.decode(response.body);
      return jsonResponse.map((item) => ArCustomer.fromJson(item)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('โหลดข้อมูลลูกหนี้ล้มเหลว: ${response.statusCode}');
    }
  }

  Future<ArCustomer> fetchRow(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/ar_customer/$id'),
      headers: headers,
    );
    if (response.statusCode == 200) {
      return ArCustomer.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('โหลดข้อมูลลูกหนี้ล้มเหลว: ${response.statusCode}');
    }
  }

  Future<ArCustomer> addRow(ArCustomer row) async {
    final headers = await authService.getAuthHeader();
    final response = await http.post(
      Uri.parse('$baseUrl/ar_customer'),
      headers: headers,
      body: jsonEncode(row.toJson()),
    );
    if (response.statusCode == 201) {
      return ArCustomer.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized to add data. Please login again.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'เพิ่มข้อมูลล้มเหลว');
    }
  }

  Future<ArCustomer> updateRow(ArCustomer row) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/ar_customer/${row.id}'),
      headers: headers,
      body: jsonEncode(row.toJson()),
    );
    if (response.statusCode == 200) {
      return ArCustomer.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized to update data. Please login again.');
    } else {
      final err = json.decode(response.body);
      throw Exception(err['message'] ?? 'บันทึกข้อมูลล้มเหลว');
    }
  }

  Future<void> deleteRow(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.delete(
      Uri.parse('$baseUrl/ar_customer/$id'),
      headers: headers,
    );
    if (response.statusCode == 204) {
      return;
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized to delete data. Please login again.');
    } else if (response.statusCode == 404) {
      throw Exception('ไม่พบข้อมูล');
    } else {
      throw Exception('ลบข้อมูลล้มเหลว: ${response.body}');
    }
  }

  /// ยอดค้าง/เกินกำหนดต่อลูกค้า — การ์ดรายการ (2026-11-28)
  Future<Map<int, ArCustomerBalance>> fetchBalances() async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/ar_customer/balances'), headers: headers);
    if (response.statusCode != 200) throw Exception(_err(response, 'Failed to load balances'));
    final list = (json.decode(response.body) as List).map((j) => ArCustomerBalance.fromJson(j as Map<String, dynamic>));
    return {for (final b in list) b.customerId: b};
  }

  /// ตัวเลขสรุป/อายุหนี้/ที่มาบัญชีลูกหนี้ของลูกค้า 1 ราย (2026-11-28)
  Future<ArCustomerSummary> fetchSummary(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/ar_customer/$id/summary'), headers: headers);
    if (response.statusCode != 200) throw Exception(_err(response, 'Failed to load summary'));
    return ArCustomerSummary.fromJson(json.decode(response.body) as Map<String, dynamic>);
  }

  /// ผู้ขายที่น่าจะเป็นรายเดียวกับลูกค้า (เลขผู้เสียภาษี/ชื่อไทยตรงกัน) — ใช้ผูกหักกลบลบหนี้ (2026-12-16)
  Future<List<Map<String, dynamic>>> fetchVendorSuggestions({String? taxId, String? nameTh}) async {
    final headers = await authService.getAuthHeader();
    final uri = Uri.parse('$baseUrl/ar_customer_vendor_suggestions').replace(queryParameters: {
      if (taxId != null && taxId.isNotEmpty) 'tax_id': taxId,
      if (nameTh != null && nameTh.isNotEmpty) 'name_th': nameTh,
    });
    final response = await http.get(uri, headers: headers);
    if (response.statusCode != 200) throw Exception(_err(response, 'Failed to load vendor suggestions'));
    return (json.decode(response.body) as List).cast<Map<String, dynamic>>();
  }

  String _err(http.Response r, String fallback) {
    try {
      final b = json.decode(r.body);
      if (b is Map && b['message'] != null) return b['message'].toString();
    } catch (_) {}
    return fallback;
  }
}
