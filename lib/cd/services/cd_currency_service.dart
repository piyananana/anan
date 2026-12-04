import '../../../config/app_config.dart';
// services/cd_currency_service.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb; // Import kIsWeb
import 'package:anan/config/api_http.dart' as http;
import 'dart:html' as html;
import 'package:path_provider/path_provider.dart';
import '../../sa/services/sa_auth_service.dart';

import '../models/cd_currency.dart';
import '../models/cd_master_summary.dart';

class CurrencyService {
  // final String baseUrl = 'http://localhost:3000/api/cd'; // เปลี่ยนตาม IP ของ Node.js backend
  final String baseUrl = AppConfig.apiCd;
  final AuthService authService = AuthService();

  // Cache สกุลเงินหลัก (base currency) — โหลดครั้งเดียวต่อการเข้าสู่ระบบ (HomeScreen ล้างและโหลดใหม่ทุกครั้ง
  // เพราะเปลี่ยนฐานข้อมูลได้) เก็บเป็น static ให้โมเดล/ที่ที่ไม่มี async ใช้ผ่าน baseCode ได้
  static String? _cachedBaseCurrencyCode;

  /// รหัสสกุลเงินหลักแบบ sync — ยังโหลดไม่เสร็จ/โหลดไม่ได้ = THB
  static String get baseCode => _cachedBaseCurrencyCode ?? 'THB';

  /// คืนรหัสสกุลเงินหลัก (baseCurrencyFlag = true) พร้อม cache
  Future<String> getBaseCurrencyCode() async {
    if (_cachedBaseCurrencyCode != null) return _cachedBaseCurrencyCode!;
    try {
      final currencies = await fetchActiveRows();
      _cachedBaseCurrencyCode = currencies
          .cast<Currency?>()
          .firstWhere((c) => c!.baseCurrencyFlag, orElse: () => null)
          ?.currencyCode;
    } catch (_) {}
    return _cachedBaseCurrencyCode ?? 'THB';
  }

  /// ล้าง cache เมื่อมีการแก้ไขข้อมูลสกุลเงิน
  void clearBaseCurrencyCache() => _cachedBaseCurrencyCode = null;

  Future<List<Currency>> fetchRows() async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/cd_currency'),
      headers: headers,
    );

    if (response.statusCode == 200) {
      List jsonResponse = json.decode(response.body);
      return jsonResponse.map((lists) => Currency.fromJson(lists)).toList();
    } else if (response.statusCode == 401) {
      // อาจจะจัดการกรณี Token หมดอายุหรือไม่ถูกต้อง
      // เช่น logout ผู้ใช้และพาไปหน้า Login
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('การโหลดข้อมูลสกุลเงินล้มเหลว: ${response.statusCode}');
    }
  }

  /// ข้อมูลประกอบคำเตือนก่อนเปลี่ยนสกุลเงินหลัก (จำนวนเอกสาร/รายการบัญชีที่บันทึกด้วยสกุลเงินหลักเดิม)
  Future<Map<String, dynamic>> fetchBaseChangeImpact() async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/cd_currency/base_change_impact'), headers: headers);
    if (response.statusCode == 200) return json.decode(response.body) as Map<String, dynamic>;
    throw Exception('โหลดข้อมูลผลกระทบไม่สำเร็จ: ${response.statusCode}');
  }

  Future<List<Currency>> fetchActiveRows() async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/cd_currency/active'),
      headers: headers,
    );

    if (response.statusCode == 200) {
      List jsonResponse = json.decode(response.body);
      return jsonResponse.map((lists) => Currency.fromJson(lists)).toList();
    } else if (response.statusCode == 401) {
      // อาจจะจัดการกรณี Token หมดอายุหรือไม่ถูกต้อง
      // เช่น logout ผู้ใช้และพาไปหน้า Login
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('การโหลดข้อมูลสกุลเงินล้มเหลว: ${response.statusCode}');
    }
  }

  // *** NEW: Add Currency ***
  Future<Currency> addRow(Currency row) async {
    final headers = await authService.getAuthHeader();
    final response = await http.post(
      Uri.parse('$baseUrl/cd_currency'),
      headers: headers,
      body: jsonEncode(<String, dynamic>{
        'currency_code': row.currencyCode,
        'currency_name_th': row.currencyNameThai,
        'currency_name_en': row.currencyNameEng,
        'base_rate': row.baseRate,
        'base_currency_flag': row.baseCurrencyFlag,
        'symbol': row.symbol,
        'num_of_decimal': row.numOfDecimal,
        'is_active': row.isActive,
      }),
    );

    if (response.statusCode == 201) {
      clearBaseCurrencyCache();
      return Currency.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized to add data. Please login again.');
    } else {
      throw Exception('Failed to add data: ${response.body}');
    }
  }

  // *** NEW: Update Currency ***
  Future<Currency> updateRow(Currency row) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/cd_currency/${row.id}'),
      headers: headers,
      body: jsonEncode(<String, dynamic>{
        'currency_code': row.currencyCode,
        'currency_name_th': row.currencyNameThai,
        'currency_name_en': row.currencyNameEng,
        'base_rate': row.baseRate,
        'base_currency_flag': row.baseCurrencyFlag,
        'symbol': row.symbol,
        'num_of_decimal': row.numOfDecimal,
        'is_active': row.isActive,
      }),
    );

    if (response.statusCode == 200) {
      clearBaseCurrencyCache();
      return Currency.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized to update data. Please login again.');
    } else {
      throw Exception('Failed to update data: ${response.body}');
    }
  }

  Future<void> deleteRow(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.delete(
      Uri.parse('$baseUrl/cd_currency/$id'),
      headers: headers,
    );

    if (response.statusCode == 204) {
      // No content, successful
      return;
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized to delete data. Please login again.');
    } else if (response.statusCode == 404) {
      throw Exception('Currency not found.');
    } else {
      throw Exception('Failed to delete data: ${response.body}');
    }
  }

  // *** ปรับปรุง: Export Menus to Excel (สำหรับการดาวน์โหลดบน Web) ***
  Future<void> exportDataExcel() async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/cd_currency/export'),
      headers: headers,
    );

    if (response.statusCode == 200) {
      final bytes = response.bodyBytes;

      if (kIsWeb) {
        // สำหรับ Flutter Web: ดาวน์โหลดผ่าน Browser
        final blob = html.Blob([bytes]); // ต้อง import dart:html as html;
        final url = html.Url.createObjectUrlFromBlob(blob);
        final anchor = html.AnchorElement(href: url)
          ..setAttribute("download",
              "currency_export_${DateTime.now().millisecondsSinceEpoch}.xlsx")
          ..click();
        html.Url.revokeObjectUrl(url); // Clean up
        print('Currency exported (web download)');
      } else {
        // สำหรับ Non-Web: บันทึกไฟล์ลงใน Downloads directory (เดิม)
        final directory = await getDownloadsDirectory();
        if (directory == null) {
          throw Exception('Could not access downloads directory.');
        }
        final filePath =
            '${directory.path}/currency_export_${DateTime.now().millisecondsSinceEpoch}.xlsx';
        final file = File(filePath);
        await file.writeAsBytes(bytes);
        print('Currency exported to: $filePath');
      }
      return;
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized to export cd_currency. Please login again.');
    } else {
      final errorBody = json.decode(response.body);
      throw Exception(
          'Failed to export cd_currency: ${errorBody['message'] ?? 'Unknown error'}');
    }
  }


  // ── หน้าจอแบบ B (user 2026-11-29) ───────────────────────────────────────────────
  Future<List<dynamic>> _cdGetList(String path) async {
    final headers = await authService.getAuthHeader();
    final res = await http.get(Uri.parse('$baseUrl/cd_currency$path'), headers: headers);
    if (res.statusCode == 200) return json.decode(res.body) as List;
    if (res.statusCode == 401) { authService.logout(); throw Exception('Unauthorized'); }
    throw Exception(cdErrorText(res.body));
  }

  Future<Map<String, dynamic>> _cdGetMap(String path) async {
    final headers = await authService.getAuthHeader();
    final res = await http.get(Uri.parse('$baseUrl/cd_currency$path'), headers: headers);
    if (res.statusCode == 200) return Map<String, dynamic>.from(json.decode(res.body) as Map);
    if (res.statusCode == 401) { authService.logout(); throw Exception('Unauthorized'); }
    throw Exception(cdErrorText(res.body));
  }

  /// ลบแล้วคืนข้อความเหตุผลจาก backend เมื่อลบไม่ได้
  Future<void> deleteRowChecked(int id) async {
    final headers = await authService.getAuthHeader();
    final res = await http.delete(Uri.parse('$baseUrl/cd_currency/$id'), headers: headers);
    if (res.statusCode == 204 || res.statusCode == 200) return;
    if (res.statusCode == 401) { authService.logout(); throw Exception('Unauthorized'); }
    throw Exception(cdErrorText(res.body));
  }

  Future<Map<String, CdCurrencyUsage>> fetchUsage() async {
    final list = await _cdGetList('/usage');
    return {for (final e in list) e['currency_code'].toString(): CdCurrencyUsage.fromJson(Map<String, dynamic>.from(e))};
  }
}
