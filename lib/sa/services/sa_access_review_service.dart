// lib/sa/services/sa_access_review_service.dart — API รายงานทบทวนสิทธิ์ผู้ใช้ (user 2026-12-06, project_user_access_review_report)
//   GET  /access_review                 ข้อมูลทั้งหมดของรายงาน (backend กรองระดับผู้ใช้ตามผู้ที่ล็อกอิน)
//   GET  /access_review/changes         ประวัติการเปลี่ยนแปลงสิทธิ์ตามช่วงวันที่
//   POST/PUT/DELETE /access_review/sod_rule  กฎแบ่งแยกหน้าที่
import 'dart:convert';

import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import '../../config/app_config.dart';
import 'sa_auth_service.dart';

class AccessReviewService {
  static const _base = '${AppConfig.apiSa}/access_review';

  Future<dynamic> _send(Future<http.Response> Function(Map<String, String> h) call) async {
    final h = await AuthService().getAuthHeader();
    final r = await call({...h, 'Content-Type': 'application/json'});
    final body = utf8.decode(r.bodyBytes);
    if (r.statusCode >= 300) {
      String msg = body;
      try {
        final j = jsonDecode(body);
        msg = '${j['message'] ?? j['error'] ?? body}';
      } catch (_) {}
      throw Exception(msg);
    }
    return body.isEmpty ? null : jsonDecode(body);
  }

  Future<Map<String, dynamic>> fetch() async => Map<String, dynamic>.from(await _send((h) => http.get(Uri.parse(_base), headers: h)) as Map);

  Future<Map<String, dynamic>> fetchChanges(DateTime from, DateTime to) async {
    final f = DateFormat('yyyy-MM-dd');
    final uri = Uri.parse('$_base/changes').replace(queryParameters: {'from': f.format(from), 'to': f.format(to)});
    return Map<String, dynamic>.from(await _send((h) => http.get(uri, headers: h)) as Map);
  }

  Future<void> saveRule(Map<String, dynamic> rule) async {
    final id = rule['id'];
    await _send((h) => id == null
        ? http.post(Uri.parse('$_base/sod_rule'), headers: h, body: jsonEncode(rule))
        : http.put(Uri.parse('$_base/sod_rule/$id'), headers: h, body: jsonEncode(rule)));
  }

  Future<void> deleteRule(int id) async => _send((h) => http.delete(Uri.parse('$_base/sod_rule/$id'), headers: h));
}
