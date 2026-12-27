import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';

/// ปฏิทินรอบการจ่าย + ข้อเสนอจ่าย (เฟส 4 การจ่ายชำระใหม่)
/// backend controllers/ap/apPaymentPlanController.js — ใช้เฉพาะ ApPaymentScheduleScreen (แผนเงินสดอยู่ที่ ap_cash_plan_service.dart)
class ApPaymentPlanService {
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
    final res = switch (method) {
      'POST' => await http.post(uri, headers: headers, body: b),
      'DELETE' => await http.delete(uri, headers: headers),
      _ => await http.put(uri, headers: headers, body: b),
    };
    if (res.statusCode < 200 || res.statusCode >= 300) throw Exception(_msg(res.body));
    final j = jsonDecode(res.body);
    return j is Map<String, dynamic> ? j : <String, dynamic>{};
  }

  /// { methods, bank_accounts, formats, check_configs }
  Future<Map<String, dynamic>> fetchOptions() async => (await _get('/ap_payment_plan/options')) as Map<String, dynamic>;

  Future<List<Map<String, dynamic>>> fetchSchedules({int count = 6}) async =>
      [for (final x in (await _get('/ap_payment_plan/schedules', {'count': '$count'})) as List) x as Map<String, dynamic>];

  Future<Map<String, dynamic>> saveSchedule(int? id, Map<String, dynamic> body) =>
      id == null ? _send('POST', '/ap_payment_plan/schedules', body) : _send('PUT', '/ap_payment_plan/schedules/$id', body);

  Future<void> deleteSchedule(int id) => _send('DELETE', '/ap_payment_plan/schedules/$id');

  /// { schedule, pay_date, cutoff, items, excluded, total, bank, existing }
  Future<Map<String, dynamic>> fetchProposal(int scheduleId, String payDate) async =>
      (await _get('/ap_payment_plan/proposal', {'schedule_id': '$scheduleId', 'pay_date': payDate})) as Map<String, dynamic>;

  /// สร้างใบขออนุมัติจ่ายฉบับร่างจากข้อเสนอ → { id, run_number, message }
  /// useCreditNotes: หักใบลดหนี้ที่ยังหักได้ของผู้ขายให้อัตโนมัติ (ใบเก่าก่อน ไม่เกินยอดจ่ายของผู้ขาย)
  Future<Map<String, dynamic>> createFromProposal(int scheduleId, String payDate, List<int> txnIds, {bool useCreditNotes = true}) =>
      _send('POST', '/ap_payment_plan/proposal',
          {'schedule_id': scheduleId, 'pay_date': payDate, 'txn_ids': txnIds, 'use_credit_notes': useCreditNotes});
}
