import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';

/// แผนการจ่ายและเงินสด (เฟส 4 การจ่ายชำระใหม่) — ใช้เฉพาะ ApCashPlanScreen (อ่านอย่างเดียว)
/// แยกจาก ApPaymentPlanService เพื่อไม่ให้สิทธิ์เมนูนี้ไปผูกกับ route เขียนของปฏิทินรอบการจ่าย (permMap)
class ApCashPlanService {
  final String _base = AppConfig.apiAp;
  final AuthService _auth = AuthService();

  Future<Map<String, dynamic>> fetchCashPlan({int weeks = 8, List<int> accountIds = const [], bool includeAr = true}) async {
    final uri = Uri.parse('$_base/ap_payment_plan/cash_plan').replace(queryParameters: {
      'weeks': '$weeks',
      if (accountIds.isNotEmpty) 'account_ids': accountIds.join(','),
      'include_ar': includeAr ? '1' : '0',
    });
    final res = await http.get(uri, headers: await _auth.getAuthHeader());
    if (res.statusCode != 200) {
      try {
        final j = jsonDecode(res.body);
        if (j is Map) throw Exception('${j['message'] ?? j['error'] ?? res.body}');
      } on FormatException catch (_) {}
      throw Exception(res.body);
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }
}
