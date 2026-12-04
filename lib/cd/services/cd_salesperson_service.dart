// lib/cd/services/cd_salesperson_service.dart
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../models/cd_salesperson.dart';
import '../models/cd_master_summary.dart';

class SalespersonService {
  final String _base = AppConfig.apiCd;
  final AuthService _auth = AuthService();

  Future<List<Salesperson>> fetchRows({String? search}) async {
    final headers = await _auth.getAuthHeader();
    final uri = Uri.parse('$_base/cd_salesperson')
        .replace(queryParameters: search != null ? {'search': search} : null);
    final response = await http.get(uri, headers: headers);
    if (response.statusCode == 200) {
      return (json.decode(response.body) as List)
          .map((e) => Salesperson.fromJson(e))
          .toList();
    } else if (response.statusCode == 401) {
      _auth.logout();
      throw Exception('Unauthorized');
    }
    throw Exception('โหลดข้อมูลพนักงานขายล้มเหลว: ${response.statusCode}');
  }

  Future<Salesperson> fetchRow(int id) async {
    final headers = await _auth.getAuthHeader();
    final response = await http.get(
        Uri.parse('$_base/cd_salesperson/$id'), headers: headers);
    if (response.statusCode == 200) {
      return Salesperson.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      _auth.logout();
      throw Exception('Unauthorized');
    }
    throw Exception('โหลดข้อมูลพนักงานขายล้มเหลว: ${response.statusCode}');
  }

  Future<Salesperson> addRow(Salesperson row) async {
    final headers = await _auth.getAuthHeader();
    final response = await http.post(
      Uri.parse('$_base/cd_salesperson'),
      headers: headers,
      body: jsonEncode(row.toJson()),
    );
    if (response.statusCode == 201) {
      return Salesperson.fromJson(json.decode(response.body));
    } else if (response.statusCode == 409) {
      throw Exception(json.decode(response.body)['message']);
    } else if (response.statusCode == 401) {
      _auth.logout();
      throw Exception('Unauthorized');
    }
    throw Exception('เพิ่มข้อมูลล้มเหลว: ${response.body}');
  }

  Future<Salesperson> updateRow(Salesperson row) async {
    final headers = await _auth.getAuthHeader();
    final response = await http.put(
      Uri.parse('$_base/cd_salesperson/${row.id}'),
      headers: headers,
      body: jsonEncode(row.toJson()),
    );
    if (response.statusCode == 200) {
      return Salesperson.fromJson(json.decode(response.body));
    } else if (response.statusCode == 409) {
      throw Exception(json.decode(response.body)['message']);
    } else if (response.statusCode == 401) {
      _auth.logout();
      throw Exception('Unauthorized');
    }
    throw Exception('บันทึกข้อมูลล้มเหลว: ${response.body}');
  }

  Future<void> deleteRow(int id) async {
    final headers = await _auth.getAuthHeader();
    final response = await http.delete(
        Uri.parse('$_base/cd_salesperson/$id'), headers: headers);
    if (response.statusCode == 204) return;
    if (response.statusCode == 409) {
      throw Exception(json.decode(response.body)['message']);
    } else if (response.statusCode == 401) {
      _auth.logout();
      throw Exception('Unauthorized');
    }
    throw Exception('ลบข้อมูลล้มเหลว: ${response.body}');
  }

  // ── หน้าจอแบบ B (user 2026-11-29) ───────────────────────────────────────────────
  Future<List<dynamic>> _cdGetList(String path) async {
    final headers = await _auth.getAuthHeader();
    final res = await http.get(Uri.parse('$_base/cd_salesperson$path'), headers: headers);
    if (res.statusCode == 200) return json.decode(res.body) as List;
    if (res.statusCode == 401) { _auth.logout(); throw Exception('Unauthorized'); }
    throw Exception(cdErrorText(res.body));
  }

  Future<Map<String, dynamic>> _cdGetMap(String path) async {
    final headers = await _auth.getAuthHeader();
    final res = await http.get(Uri.parse('$_base/cd_salesperson$path'), headers: headers);
    if (res.statusCode == 200) return Map<String, dynamic>.from(json.decode(res.body) as Map);
    if (res.statusCode == 401) { _auth.logout(); throw Exception('Unauthorized'); }
    throw Exception(cdErrorText(res.body));
  }

  /// ลบแล้วคืนข้อความเหตุผลจาก backend เมื่อลบไม่ได้
  Future<void> deleteRowChecked(int id) async {
    final headers = await _auth.getAuthHeader();
    final res = await http.delete(Uri.parse('$_base/cd_salesperson/$id'), headers: headers);
    if (res.statusCode == 204 || res.statusCode == 200) return;
    if (res.statusCode == 401) { _auth.logout(); throw Exception('Unauthorized'); }
    throw Exception(cdErrorText(res.body));
  }

  Future<Map<int, CdSalespersonUsage>> fetchUsage() async {
    final list = await _cdGetList('/usage');
    return {for (final e in list) (e['id'] as num).toInt(): CdSalespersonUsage.fromJson(Map<String, dynamic>.from(e))};
  }

  Future<CdSalespersonSummary> fetchSummary(int id) async => CdSalespersonSummary.fromJson(await _cdGetMap('/$id/summary'));
}
