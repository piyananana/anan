// lib/im/services/im_std_cost_service.dart — ใบปรับต้นทุนมาตรฐาน (ต้นทุน B5) backend controllers/im/imStdCostController.js
// path ทุกจุดเขียนเต็มเป็นสตริง 'im_std_cost/...' — scripts/genPermMap.js จับคู่ API กับเมนูจากสตริงนี้
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';

typedef StdCostRow = Map<String, dynamic>;

class ImStdCostService {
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

  Future<List<StdCostRow>> fetchRows({required String dateFrom, required String dateTo, required bool includeDeleted}) async =>
      ((await _get('im_std_cost/docs', {'date_from': dateFrom, 'date_to': dateTo, if (includeDeleted) 'include_deleted': '1'})) as List).cast<StdCostRow>();
  Future<StdCostRow> fetchRow(int id) async => (await _get('im_std_cost/docs/$id')) as StdCostRow;
  Future<List<StdCostRow>> itemInfo(List<int> itemIds) async =>
      ((await _get('im_std_cost/item_info', {'item_ids': itemIds.join(',')})) as List).cast<StdCostRow>();
  Future<StdCostRow> create(Map<String, dynamic> body) async => (await _send('POST', 'im_std_cost/docs', body)) as StdCostRow;
  Future<StdCostRow> update(int id, Map<String, dynamic> body) async => (await _send('PUT', 'im_std_cost/docs/$id', body)) as StdCostRow;
  Future<void> submit(int id, int? menuId) => _send('PUT', 'im_std_cost/docs/$id/submit', {'menu_id': menuId});
  Future<void> approve(int id, String? remarks) => _send('PUT', 'im_std_cost/docs/$id/approve', {'remarks': remarks});
  Future<void> reject(int id, String? remarks) => _send('PUT', 'im_std_cost/docs/$id/reject', {'remarks': remarks});
  Future<StdCostRow> preview(int id) async => (await _send('POST', 'im_std_cost/docs/$id/preview')) as StdCostRow;
  Future<void> post(int id) => _send('PUT', 'im_std_cost/docs/$id/post');
  Future<void> reverse(int id, String reason) => _send('PUT', 'im_std_cost/docs/$id/reverse', {'reason': reason});
  Future<void> voidDoc(int id, String reason) => _send('PUT', 'im_std_cost/docs/$id/void', {'reason': reason});
  Future<void> delete(int id, String reason) => _send('DELETE', 'im_std_cost/docs/$id', {'reason': reason});
}
