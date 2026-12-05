// lib/im/services/im_lot_service.dart — ข้อมูลล็อต (ImLotScreen) lot/serial ขั้นที่ 1 (2026-12-05)
// แยกจาก scApi (ตัวเรียกกลางของงานตรวจนับ) เพื่อให้ตารางสิทธิ์ API จับคู่หน้าจอนี้กับ /im_lot เท่านั้น
import 'dart:convert';

import 'package:anan/config/api_http.dart' as http;

import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';

class ImLotService {
  final AuthService _auth = AuthService();

  Never _fail(http.Response r) {
    String msg = '${r.statusCode}';
    try {
      final b = jsonDecode(r.body);
      if (b is Map && b['message'] != null) msg = '${b['message']}';
    } catch (_) {}
    throw Exception(msg);
  }

  /// expiry: all | expired | near | none · status: QUARANTINE | HOLD · stock: onhand | all
  Future<List<Map<String, dynamic>>> fetchLots({String? search, String expiry = 'all', String? status, bool withStockOnly = true}) async {
    final uri = Uri.parse('${AppConfig.apiIm}/im_lot').replace(queryParameters: {
      if (search != null && search.isNotEmpty) 'search': search,
      if (expiry != 'all') 'expiry': expiry,
      if (status != null) 'status': status,
      'stock': withStockOnly ? 'onhand' : 'all',
    });
    final r = await http.get(uri, headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) _fail(r);
    return [for (final x in jsonDecode(r.body) as List) Map<String, dynamic>.from(x as Map)];
  }

  /// ล็อตที่มีของในคลัง (แยกตำแหน่ง) เรียง FEFO — usable/near ตามประเภทเอกสาร (lot/serial ขั้นที่ 2)
  Future<List<Map<String, dynamic>>> fetchAvailable({required int itemId, required int warehouseId, required String docDate, String? sysDocType}) async {
    final uri = Uri.parse('${AppConfig.apiIm}/im_lot/available').replace(queryParameters: {
      'item_id': '$itemId', 'warehouse_id': '$warehouseId', 'doc_date': docDate, if (sysDocType != null) 'sys_doc_type': sysDocType,
    });
    final r = await http.get(uri, headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) _fail(r);
    return [for (final x in jsonDecode(r.body) as List) Map<String, dynamic>.from(x as Map)];
  }

  /// ซีเรียลที่อยู่ในคลัง (เลือกตอนจ่ายออก) — lot/serial ขั้นที่ 3
  Future<List<Map<String, dynamic>>> fetchAvailableSerials({required int itemId, required int warehouseId, String? lotNo}) async {
    final uri = Uri.parse('${AppConfig.apiIm}/im_serial/available').replace(queryParameters: {
      'item_id': '$itemId', 'warehouse_id': '$warehouseId', if (lotNo != null && lotNo.isNotEmpty) 'lot_no': lotNo,
    });
    final r = await http.get(uri, headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) _fail(r);
    return [for (final x in jsonDecode(r.body) as List) Map<String, dynamic>.from(x as Map)];
  }

  /// ทะเบียนซีเรียล (ImSerialScreen)
  Future<List<Map<String, dynamic>>> fetchSerials({String? search, String? status}) async {
    final uri = Uri.parse('${AppConfig.apiIm}/im_serial').replace(queryParameters: {
      if (search != null && search.isNotEmpty) 'search': search,
      if (status != null) 'status': status,
    });
    final r = await http.get(uri, headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) _fail(r);
    return [for (final x in jsonDecode(r.body) as List) Map<String, dynamic>.from(x as Map)];
  }

  Future<Map<String, dynamic>> fetchSerial(int id) async {
    final r = await http.get(Uri.parse('${AppConfig.apiIm}/im_serial/$id'), headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) _fail(r);
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }

  Future<Map<String, dynamic>> fetchLot(int id) async {
    final r = await http.get(Uri.parse('${AppConfig.apiIm}/im_lot/$id'), headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) _fail(r);
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }

  Future<Map<String, dynamic>> updateLot(int id, Map<String, dynamic> body) async {
    final r = await http.put(Uri.parse('${AppConfig.apiIm}/im_lot/$id'), headers: await _auth.getAuthHeader(), body: jsonEncode(body));
    if (r.statusCode != 200) _fail(r);
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }
}
