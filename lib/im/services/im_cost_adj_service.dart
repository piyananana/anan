// lib/im/services/im_cost_adj_service.dart — ใบปรับมูลค่าสินค้า (ต้นทุน B1) backend controllers/im/imCostAdjController.js
// path ทุกจุดเขียนเต็มเป็นสตริง 'im_cost_adj/...' — scripts/genPermMap.js จับคู่ API กับเมนูจากสตริงนี้
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';

typedef CostAdjRow = Map<String, dynamic>;

class ImCostAdjService {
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

  Future<List<CostAdjRow>> fetchRows({required String dateFrom, required String dateTo, required bool includeDeleted}) async =>
      ((await _get('im_cost_adj/docs', {'date_from': dateFrom, 'date_to': dateTo, if (includeDeleted) 'include_deleted': '1'})) as List).cast<CostAdjRow>();
  Future<CostAdjRow> fetchRow(int id) async => (await _get('im_cost_adj/docs/$id')) as CostAdjRow;
  Future<List<CostAdjRow>> itemCosts(int warehouseId, List<int> itemIds) async =>
      ((await _get('im_cost_adj/item_costs', {'warehouse_id': '$warehouseId', 'item_ids': itemIds.join(',')})) as List).cast<CostAdjRow>();
  Future<CostAdjRow> create(Map<String, dynamic> body) async => (await _send('POST', 'im_cost_adj/docs', body)) as CostAdjRow;
  Future<CostAdjRow> update(int id, Map<String, dynamic> body) async => (await _send('PUT', 'im_cost_adj/docs/$id', body)) as CostAdjRow;
  Future<void> submit(int id, int? menuId) => _send('PUT', 'im_cost_adj/docs/$id/submit', {'menu_id': menuId});
  Future<void> approve(int id, String? remarks) => _send('PUT', 'im_cost_adj/docs/$id/approve', {'remarks': remarks});
  Future<void> reject(int id, String? remarks) => _send('PUT', 'im_cost_adj/docs/$id/reject', {'remarks': remarks});
  Future<CostAdjRow> preview(int id) async => (await _send('POST', 'im_cost_adj/docs/$id/preview')) as CostAdjRow;
  Future<void> post(int id) => _send('PUT', 'im_cost_adj/docs/$id/post');
  Future<void> reverse(int id, String reason) => _send('PUT', 'im_cost_adj/docs/$id/reverse', {'reason': reason});
  Future<void> voidDoc(int id, String reason) => _send('PUT', 'im_cost_adj/docs/$id/void', {'reason': reason});
  Future<void> delete(int id, String reason) => _send('DELETE', 'im_cost_adj/docs/$id', {'reason': reason});
}

String imCostAdjStatusLabel(String s, bool e) => e
    ? (const {'Submitted': 'Waiting approval'}[s] ?? s)
    : (const {'Draft': 'ร่าง', 'Submitted': 'รออนุมัติ', 'Approved': 'อนุมัติแล้ว', 'Posted': 'โพสต์แล้ว', 'Void': 'ยกเลิก', 'Deleted': 'ลบแล้ว'}[s] ?? s);
