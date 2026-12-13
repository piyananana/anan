// lib/ap/services/ap_wht_cert_running_service.dart — เลขที่อัตโนมัติหนังสือรับรองการหักภาษี ณ ที่จ่าย (backend apWhtCertRunningController.js)
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../models/ap_wht_cert_running.dart';

class ApWhtCertRunningService {
  final String _baseUrl = AppConfig.apiAp;
  final AuthService _auth = AuthService();

  Future<ApWhtCertRunning> fetchConfig() async {
    final response = await http.get(Uri.parse('$_baseUrl/ap_wht_cert_running'), headers: await _auth.getAuthHeader());
    if (response.statusCode == 200) return ApWhtCertRunning.fromJson(json.decode(response.body));
    if (response.statusCode == 401) {
      _auth.logout();
      throw Exception('Unauthorized');
    }
    throw Exception('โหลดการตั้งค่าล้มเหลว: ${response.statusCode}');
  }

  Future<ApWhtCertRunning> saveConfig(ApWhtCertRunning config) async {
    final response = await http.post(Uri.parse('$_baseUrl/ap_wht_cert_running'), headers: await _auth.getAuthHeader(), body: jsonEncode(config.toJson()));
    if (response.statusCode == 200) return ApWhtCertRunning.fromJson(json.decode(response.body));
    if (response.statusCode == 401) {
      _auth.logout();
      throw Exception('Unauthorized');
    }
    throw Exception('บันทึกการตั้งค่าล้มเหลว: ${response.body}');
  }

  /// ตัวอย่าง/ตรวจเลขชนตามรูปแบบที่กำลังแก้ + สถิติ + 5 ใบล่าสุด
  Future<Map<String, dynamic>> fetchSummary({
    required String prefix,
    required String separator,
    required String suffixDate,
    required int length,
    required int next,
  }) async {
    final uri = Uri.parse('$_baseUrl/ap_wht_cert_running/summary').replace(queryParameters: {
      'prefix': prefix,
      'separator': separator,
      'suffix_date': suffixDate,
      'length': '$length',
      'next': '$next',
    });
    final response = await http.get(uri, headers: await _auth.getAuthHeader());
    if (response.statusCode == 200) return Map<String, dynamic>.from(json.decode(response.body) as Map);
    if (response.statusCode == 401) {
      _auth.logout();
      throw Exception('Unauthorized');
    }
    throw Exception('Failed to load summary: ${response.statusCode}');
  }
}
