// lib/im/services/im_landed_cost_service.dart — ใบปันต้นทุนแฝง (ต้นทุน B2) backend controllers/im/imLandedCostController.js
// path ทุกจุดเขียนเต็มเป็นสตริง 'im_landed_cost/...' — scripts/genPermMap.js จับคู่ API กับเมนูจากสตริงนี้
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';

typedef LcRow = Map<String, dynamic>;

class ImLandedCostService {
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

  Future<List<LcRow>> fetchRows({required String dateFrom, required String dateTo, required bool includeDeleted}) async =>
      ((await _get('im_landed_cost/docs', {'date_from': dateFrom, 'date_to': dateTo, if (includeDeleted) 'include_deleted': '1'})) as List).cast<LcRow>();
  Future<LcRow> fetchRow(int id) async => (await _get('im_landed_cost/docs/$id')) as LcRow;
  Future<List<LcRow>> apCharges({String? q, int? exceptId, String? dateFrom, String? dateTo}) async => ((await _get('im_landed_cost/ap_charges', {
        if ((q ?? '').isNotEmpty) 'q': q!,
        if (exceptId != null) 'except_id': '$exceptId',
        if (dateFrom != null) 'date_from': dateFrom,
        if (dateTo != null) 'date_to': dateTo,
      })) as List)
          .cast<LcRow>();
  Future<List<LcRow>> receipts(int warehouseId, {String? q, String? dateFrom, String? dateTo}) async => ((await _get('im_landed_cost/receipts', {
        'warehouse_id': '$warehouseId',
        if ((q ?? '').isNotEmpty) 'q': q!,
        if (dateFrom != null) 'date_from': dateFrom,
        if (dateTo != null) 'date_to': dateTo,
      })) as List)
          .cast<LcRow>();
  Future<List<LcRow>> receiptLines(int warehouseId, List<int> imIds) async =>
      ((await _get('im_landed_cost/receipt_lines', {'warehouse_id': '$warehouseId', 'im_ids': imIds.join(',')})) as List).cast<LcRow>();
  Future<LcRow> create(Map<String, dynamic> body) async => (await _send('POST', 'im_landed_cost/docs', body)) as LcRow;
  Future<LcRow> update(int id, Map<String, dynamic> body) async => (await _send('PUT', 'im_landed_cost/docs/$id', body)) as LcRow;
  Future<void> submit(int id, int? menuId) => _send('PUT', 'im_landed_cost/docs/$id/submit', {'menu_id': menuId});
  Future<void> approve(int id, String? remarks) => _send('PUT', 'im_landed_cost/docs/$id/approve', {'remarks': remarks});
  Future<void> reject(int id, String? remarks) => _send('PUT', 'im_landed_cost/docs/$id/reject', {'remarks': remarks});
  Future<LcRow> preview(int id) async => (await _send('POST', 'im_landed_cost/docs/$id/preview')) as LcRow;
  Future<void> post(int id) => _send('PUT', 'im_landed_cost/docs/$id/post');
  Future<void> reverse(int id, String reason) => _send('PUT', 'im_landed_cost/docs/$id/reverse', {'reason': reason});
  Future<void> voidDoc(int id, String reason) => _send('PUT', 'im_landed_cost/docs/$id/void', {'reason': reason});
  Future<void> delete(int id, String reason) => _send('DELETE', 'im_landed_cost/docs/$id', {'reason': reason});
}
