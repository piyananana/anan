// lib/im/services/im_item_brand_service.dart — ยี่ห้อสินค้า (2026-12-20) โครงเดียวกับ im_price_group_service.dart
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../models/im_item_brand.dart';

class ImItemBrandService {
  final String baseUrl = AppConfig.apiIm;
  final AuthService authService = AuthService();

  Never _fail(http.Response r, String fallback) {
    if (r.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    }
    String msg = fallback;
    try {
      final j = json.decode(r.body);
      msg = '${j['message'] ?? fallback}';
    } catch (_) {}
    throw Exception(msg);
  }

  Future<List<ImItemBrand>> fetchRows({bool withUsage = false}) async {
    final headers = await authService.getAuthHeader();
    final r = await http.get(Uri.parse('$baseUrl/im_item_brand${withUsage ? '?with_usage=1' : ''}'), headers: headers);
    if (r.statusCode != 200) _fail(r, 'โหลดข้อมูลยี่ห้อสินค้าล้มเหลว: ${r.statusCode}');
    return (json.decode(r.body) as List).map((e) => ImItemBrand.fromJson(e)).toList();
  }

  Future<List<ImItemBrand>> fetchActiveRows() async {
    final headers = await authService.getAuthHeader();
    final r = await http.get(Uri.parse('$baseUrl/im_item_brand/active'), headers: headers);
    if (r.statusCode != 200) _fail(r, 'โหลดข้อมูลยี่ห้อสินค้าล้มเหลว: ${r.statusCode}');
    return (json.decode(r.body) as List).map((e) => ImItemBrand.fromJson(e)).toList();
  }

  Future<ImItemBrand> addRow(ImItemBrand row) async {
    final headers = await authService.getAuthHeader();
    final r = await http.post(Uri.parse('$baseUrl/im_item_brand'), headers: headers, body: jsonEncode(row.toJson()));
    if (r.statusCode != 201) _fail(r, 'เพิ่มข้อมูลล้มเหลว');
    return ImItemBrand.fromJson(json.decode(r.body));
  }

  Future<ImItemBrand> updateRow(ImItemBrand row) async {
    final headers = await authService.getAuthHeader();
    final r = await http.put(Uri.parse('$baseUrl/im_item_brand/${row.id}'), headers: headers, body: jsonEncode(row.toJson()));
    if (r.statusCode != 200) _fail(r, 'บันทึกข้อมูลล้มเหลว');
    return ImItemBrand.fromJson(json.decode(r.body));
  }

  Future<void> deleteRow(int id) async {
    final headers = await authService.getAuthHeader();
    final r = await http.delete(Uri.parse('$baseUrl/im_item_brand/$id'), headers: headers);
    if (r.statusCode != 204) _fail(r, 'ลบข้อมูลล้มเหลว');
  }
}
