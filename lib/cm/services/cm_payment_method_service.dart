// lib/cm/services/cm_payment_method_service.dart
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../models/cm_payment_method.dart';
import '../models/cm_master_summary.dart';

class CmPaymentMethodService {
  final String baseUrl = AppConfig.apiCm;
  final AuthService authService = AuthService();

  Future<List<CmPaymentMethod>> fetchRows() async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/cm_payment_method'), headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List)
          .map((e) => CmPaymentMethod.fromJson(e))
          .toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized');
    } else {
      throw Exception('โหลดข้อมูลล้มเหลว: ${response.statusCode}');
    }
  }

  Future<CmPaymentMethod> addRow(CmPaymentMethod row) async {
    final headers = await authService.getAuthHeader();
    final response = await http.post(
      Uri.parse('$baseUrl/cm_payment_method'),
      headers: headers,
      body: jsonEncode(row.toJson()),
    );
    if (response.statusCode == 201) return CmPaymentMethod.fromJson(json.decode(response.body));
    if (response.statusCode == 401) { authService.logout(); throw Exception('Unauthorized'); }
    final msg = _errorMessage(response.body);
    throw Exception(msg);
  }

  Future<CmPaymentMethod> updateRow(CmPaymentMethod row) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/cm_payment_method/${row.id}'),
      headers: headers,
      body: jsonEncode(row.toJson()),
    );
    if (response.statusCode == 200) return CmPaymentMethod.fromJson(json.decode(response.body));
    if (response.statusCode == 401) { authService.logout(); throw Exception('Unauthorized'); }
    final msg = _errorMessage(response.body);
    throw Exception(msg);
  }

  Future<void> deleteRow(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.delete(Uri.parse('$baseUrl/cm_payment_method/$id'), headers: headers);
    if (response.statusCode == 204) return;
    if (response.statusCode == 401) { authService.logout(); throw Exception('Unauthorized'); }
    final msg = _errorMessage(response.body);
    throw Exception(msg);
  }

  /// จำนวนผู้ขายที่ตั้งเป็นช่องทางตั้งต้น ต่อประเภท (id → จำนวน)
  Future<Map<int, int>> fetchUsage() async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/cm_payment_method/usage'), headers: headers);
    if (response.statusCode == 200) {
      return {for (final e in json.decode(response.body) as List) (e['id'] as num).toInt(): (e['vendor_count'] as num).toInt()};
    }
    if (response.statusCode == 401) { authService.logout(); throw Exception('Unauthorized'); }
    throw Exception(_errorMessage(response.body));
  }

  Future<CmMethodSummary> fetchSummary(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/cm_payment_method/$id/summary'), headers: headers);
    if (response.statusCode == 200) return CmMethodSummary.fromJson(Map<String, dynamic>.from(json.decode(response.body)));
    if (response.statusCode == 401) { authService.logout(); throw Exception('Unauthorized'); }
    throw Exception(_errorMessage(response.body));
  }

  String _errorMessage(String body) {
    try {
      final j = json.decode(body);
      return j['error'] ?? j['message'] ?? body;
    } catch (_) {
      return body;
    }
  }
}
