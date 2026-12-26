import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';

/// ศูนย์ปล่อยจ่าย (เฟส 3 การจ่ายชำระใหม่) — backend controllers/ap/apPaymentReleaseController.js
/// ใช้เฉพาะหน้า ApPaymentReleaseScreen (permMap ผูก route เขียนของศูนย์ปล่อยจ่ายกับเมนูนี้เมนูเดียว)
class ApPaymentReleaseService {
  final String _base = AppConfig.apiAp;
  final AuthService _auth = AuthService();

  String _msg(String body) {
    try {
      final j = jsonDecode(body);
      if (j is Map) return (j['message'] ?? j['error'] ?? body).toString();
    } catch (_) {}
    return body;
  }

  Future<dynamic> _get(String path, [Map<String, String>? q]) async {
    final uri = Uri.parse('$_base$path').replace(queryParameters: q);
    final res = await http.get(uri, headers: await _auth.getAuthHeader());
    if (res.statusCode != 200) throw Exception(_msg(res.body));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> _send(String method, String path, [Map<String, dynamic>? body]) async {
    final uri = Uri.parse('$_base$path');
    final headers = await _auth.getAuthHeader();
    final b = jsonEncode(body ?? const {});
    final res = method == 'POST' ? await http.post(uri, headers: headers, body: b) : await http.put(uri, headers: headers, body: b);
    if (res.statusCode < 200 || res.statusCode >= 300) throw Exception(_msg(res.body));
    final j = jsonDecode(res.body);
    return j is Map<String, dynamic> ? j : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> fetchSummary() async => (await _get('/ap_payment_release/summary')) as Map<String, dynamic>;

  /// ประเภทเอกสารจ่ายชำระ (AP '80')
  Future<List<Map<String, dynamic>>> fetchDocTypes() async =>
      [for (final x in (await _get('/ap_payment_release/doc_types')) as List) x as Map<String, dynamic>];

  Future<Map<String, dynamic>> releaseRun(int runId, {required int docId, required bool post}) =>
      _send('POST', '/ap_payment_release/runs/$runId/release', {'doc_id': docId, 'post': post});

  Future<Map<String, dynamic>> createRunFile(int runId, {int? formatId}) =>
      _send('POST', '/ap_payment_release/runs/$runId/bank_file', {if (formatId != null) 'format_id': formatId});

  Future<Map<String, dynamic>> fetchFile(int id) async => (await _get('/ap_payment_release/files/$id')) as Map<String, dynamic>;

  Future<void> cancelFile(int id, String reason) => _send('PUT', '/ap_payment_release/files/$id/cancel', {'reason': reason});

  Future<void> decideBankChange(int id, {required bool approve, String? note}) =>
      _send('PUT', '/ap_payment_release/bank_changes/$id/${approve ? 'approve' : 'reject'}', {'note': note});

  Future<Map<String, dynamic>> holdSearch(String q) async =>
      (await _get('/ap_payment_release/hold_search', {'q': q})) as Map<String, dynamic>;

  Future<void> setHold({required bool vendor, required int id, required bool hold, String? reason}) =>
      _send('PUT', '/ap_payment_release/hold/${vendor ? 'vendor' : 'invoice'}/$id', {'hold': hold, 'reason': reason});

  // ── ผลการโอนจากธนาคาร (เฟส 4) ──────────────────────────────────────────
  /// { file, lines, result_map }
  Future<Map<String, dynamic>> fetchFileLines(int id) async => (await _get('/ap_payment_release/files/$id/lines')) as Map<String, dynamic>;

  /// จับคู่แถวของไฟล์ผล (ยังไม่บันทึก) — rows: [{ref, account, amount, ok, note}] → { matches, lines }
  Future<Map<String, dynamic>> matchResults(int id, List<Map<String, dynamic>> rows, {Map<String, dynamic>? mapping}) =>
      _send('POST', '/ap_payment_release/files/$id/match', {'rows': rows, if (mapping != null) 'mapping': mapping});

  /// items: [{line_id, status: Success|Failed, ref?, note?}]
  Future<Map<String, dynamic>> saveResults(int id, String date, List<Map<String, dynamic>> items) =>
      _send('POST', '/ap_payment_release/files/$id/results', {'date': date, 'items': items});

  Future<void> clearLineResult(int lineId) => _send('PUT', '/ap_payment_release/file_lines/$lineId/clear_result');

  Future<Map<String, dynamic>> returnLineToOpen(int lineId, String reason) =>
      _send('POST', '/ap_payment_release/file_lines/$lineId/return_to_open', {'reason': reason});
}
