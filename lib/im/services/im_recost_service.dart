// lib/im/services/im_recost_service.dart — ใบคำนวณต้นทุนใหม่ (ต้นทุน C2 ขั้นที่ 3) backend controllers/im/imRecostController.js
// path ทุกจุดเขียนเต็มเป็นสตริง 'im_recost/...' — scripts/genPermMap.js จับคู่ API กับเมนูจากสตริงนี้
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';

typedef RecostRow = Map<String, dynamic>;

class ImRecostService {
  final String _api = AppConfig.apiIm;

  Future<Map<String, String>> _headers() async => {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};

  String _err(String body) {
    try {
      final m = json.decode(body) as Map<String, dynamic>;
      return (m['message'] ?? m['error'] ?? body).toString();
    } catch (_) {
      return body;
    }
  }

  Future<dynamic> _get(String path, [Map<String, String>? q]) async {
    final r = await http.get(Uri.parse('$_api/$path').replace(queryParameters: q), headers: await _headers());
    if (r.statusCode != 200) throw Exception(_err(r.body));
    return json.decode(r.body);
  }

  Future<dynamic> _send(String method, String path, [Map<String, dynamic>? body]) async {
    final uri = Uri.parse('$_api/$path');
    final payload = json.encode(body ?? {});
    final h = await _headers();
    final r = switch (method) {
      'POST' => await http.post(uri, headers: h, body: payload),
      'DELETE' => await http.delete(uri, headers: h, body: payload),
      _ => await http.put(uri, headers: h, body: payload),
    };
    if (r.statusCode != 200 && r.statusCode != 201) throw Exception(_err(r.body));
    return r.body.isEmpty ? null : json.decode(r.body);
  }

  Future<List<RecostRow>> fetchRows({required String dateFrom, required String dateTo, required bool includeDeleted}) async =>
      ((await _get('im_recost/docs', {'date_from': dateFrom, 'date_to': dateTo, if (includeDeleted) 'include_deleted': '1'})) as List).cast<RecostRow>();
  Future<RecostRow> fetchRow(int id) async => (await _get('im_recost/docs/$id')) as RecostRow;
  Future<List<RecostRow>> backdated() async => ((await _get('im_recost/backdated')) as List).cast<RecostRow>();
  Future<RecostRow> propose(String fromDate) async => (await _send('POST', 'im_recost/propose', {'from_date': fromDate})) as RecostRow;
  Future<RecostRow> create(Map<String, dynamic> body) async => (await _send('POST', 'im_recost/docs', body)) as RecostRow;
  Future<RecostRow> update(int id, Map<String, dynamic> body) async => (await _send('PUT', 'im_recost/docs/$id', body)) as RecostRow;
  Future<void> submit(int id, int? menuId) => _send('PUT', 'im_recost/docs/$id/submit', {'menu_id': menuId});
  Future<void> approve(int id, String? remarks) => _send('PUT', 'im_recost/docs/$id/approve', {'remarks': remarks});
  Future<void> reject(int id, String? remarks) => _send('PUT', 'im_recost/docs/$id/reject', {'remarks': remarks});
  Future<RecostRow> preview(int id) async => (await _send('POST', 'im_recost/docs/$id/preview')) as RecostRow;
  Future<void> post(int id) => _send('PUT', 'im_recost/docs/$id/post');
  Future<void> reverse(int id, String reason) => _send('PUT', 'im_recost/docs/$id/reverse', {'reason': reason});
  Future<void> voidDoc(int id, String reason) => _send('PUT', 'im_recost/docs/$id/void', {'reason': reason});
  Future<void> delete(int id, String reason) => _send('DELETE', 'im_recost/docs/$id', {'reason': reason});
}
