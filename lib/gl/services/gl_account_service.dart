import '../../../config/app_config.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart'; // For MediaType
import 'package:path_provider/path_provider.dart'; // For getDownloadsDirectory
import 'dart:io'; // For File
import 'package:flutter/foundation.dart' show kIsWeb; // Import kIsWeb
import 'package:file_picker/file_picker.dart'; // Import FilePicker for PlatformFile
import 'dart:html' as html;

import '../models/gl_account.dart';
import '../models/gl_account_summary.dart';
import '../../sa/services/sa_auth_service.dart';

class AccountService {
  // final String baseUrl = 'http://localhost:3000/api/gl'; // เปลี่ยนตาม IP ของ Node.js backend
  final String baseUrl = AppConfig.apiGl;
  final AuthService authService = AuthService();

  // Future<List<Account>> fetchAccountByUserId(int userId) async {
  //   final headers = await authService.getAuthHeader();
  //   final response = await http.get(
  //     Uri.parse('$baseUrl/gl_account/row/$userId'),
  //     headers: headers,
  //   );

  //   if (response.statusCode == 200) {
  //     List jsonResponse = json.decode(response.body);
  //     return jsonResponse.map((account) => Account.fromJson(account)).toList();
  //   } else if (response.statusCode == 401) {
  //     // อาจจะจัดการกรณี Token หมดอายุหรือไม่ถูกต้อง
  //     // เช่น logout ผู้ใช้และพาไปหน้า Login
  //     authService.logout();
  //     throw Exception('Unauthorized. Please login again.');
  //   } else {
  //     throw Exception('การโหลดเมนูล้มเหลว: ${response.statusCode}');
  //   }
  // }

  // // Fetch account IDs that a specific group has access to
  // Future<List<Account>> fetchAccountByGroupId(String? groupId) async {
  //   final headers = await authService.getAuthHeader();
  //   try {
  //     final response = await http.get(
  //       Uri.parse('$baseUrl/gl_account/group/$groupId'),
  //       headers: headers,
  //     );
  //     if (response.statusCode == 200) {
  //       List jsonResponse = json.decode(response.body);
  //       return jsonResponse.map((account) => Account.fromJson(account)).toList();
  //     } else {
  //       throw Exception(
  //           'Failed to load group account: ${response.statusCode} ${response.body}');
  //     }
  //   } catch (e) {
  //     print('Error in fetchGroupAccountById: $e');
  //     // Fallback to mock data or return empty set if backend call fails
  //     // return _mockFetchUserPermissions(groupId); // ถ้าต้องการใช้ mock เป็น fallback
  //     return [];
  //   }
  // }

  Future<List<Account>> fetchRows() async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/gl_account'),
      headers: headers,
    );

    if (response.statusCode == 200) {
      List jsonResponse = json.decode(response.body);
      return jsonResponse.map((rows) => Account.fromJson(rows)).toList();
    } else if (response.statusCode == 401) {
      // อาจจะจัดการกรณี Token หมดอายุหรือไม่ถูกต้อง
      // เช่น logout ผู้ใช้และพาไปหน้า Login
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('การโหลดเมนูล้มเหลว: ${response.statusCode}');
    }
  }

  Future<List<Account>> fetchAllRows() async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/gl_account/all'),
      headers: headers,
    );
    if (response.statusCode == 200) {
      List jsonResponse = json.decode(response.body);
      return jsonResponse.map((rows) => Account.fromJson(rows)).toList();
    } else if (response.statusCode == 401) {
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('การโหลดเมนูล้มเหลว: ${response.statusCode}');
    }
  }

  Future<List<Account>> fetchRowsControlAccount() async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/gl_account/control_account'),
      headers: headers,
    );

    if (response.statusCode == 200) {
      List jsonResponse = json.decode(response.body);
      return jsonResponse.map((rows) => Account.fromJson(rows)).toList();
    } else if (response.statusCode == 401) {
      // อาจจะจัดการกรณี Token หมดอายุหรือไม่ถูกต้อง
      // เช่น logout ผู้ใช้และพาไปหน้า Login
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('การโหลดเมนูล้มเหลว: ${response.statusCode}');
    }
  }

  // *** NEW: Add Account ***
  Future<Account> addRow(Account data) async {
    final headers = await authService.getAuthHeader();
    final response = await http.post(
      Uri.parse('$baseUrl/gl_account'),
      headers: headers,
      body: jsonEncode(<String, dynamic>{
        'account_code': data.accountCode,
        'account_name_thai': data.accountNameThai,
        'account_name_eng': data.accountNameEng,
        'parent_id': data.parentId,
        'account_type': data.accountType,
        'normal_balance': data.normalBalance,
        'is_normal_account': data.isNormalAccount,
        'is_control_account': data.isControlAccount,
        'currency_code': data.currencyCode,
        'branch_required': data.branchRequired,
        'is_active': data.isActive,
        'dim_rules': data.dimRules.map((r) => r.toJson()).toList(),
      }),
    );

    if (response.statusCode == 201) {
      return Account.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401 || response.statusCode == 403) {
      authService.logout();
      throw Exception('Unauthorized to add row. Please login again.');
    } else {
      throw Exception(_err(response));
    }
  }

  // *** NEW: Update Account ***
  Future<Account> updateRow(Account data) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/gl_account/${data.id}'),
      headers: headers,
      body: jsonEncode(<String, dynamic>{
        'account_code': data.accountCode,
        'account_name_thai': data.accountNameThai,
        'account_name_eng': data.accountNameEng,
        'parent_id': data.parentId,
        'account_type': data.accountType,
        'normal_balance': data.normalBalance,
        'is_normal_account': data.isNormalAccount,
        'is_control_account': data.isControlAccount,
        'currency_code': data.currencyCode,
        'branch_required': data.branchRequired,
        'is_active': data.isActive,
        'dim_rules': data.dimRules.map((r) => r.toJson()).toList(),
      }),
    );

    if (response.statusCode == 200) {
      return Account.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401 || response.statusCode == 403) {
      authService.logout();
      throw Exception('Unauthorized to update row. Please login again.');
    } else {
      throw Exception(_err(response));
    }
  }

  // *** NEW: Delete Account ***
  Future<void> deleteRow(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.delete(
      Uri.parse('$baseUrl/gl_account/$id'),
      headers: headers,
    );

    if (response.statusCode == 204) {
      // No content, successful
      return;
    } else if (response.statusCode == 401 || response.statusCode == 403) {
      authService.logout();
      throw Exception('Unauthorized to delete row. Please login again.');
    } else if (response.statusCode == 404) {
      throw Exception('Account not found.');
    } else if (response.statusCode == 409) {
      throw Exception(jsonDecode(response.body)['message']);
    } else {
      throw Exception('Failed to delete row: ${response.body}');
    }
  }

  // *** NEW: Delete All Accounts ***
  Future<void> deleteRows() async {
    final headers = await authService.getAuthHeader();
    final response = await http.delete(
      Uri.parse('$baseUrl/gl_account'),
      headers: headers,
    );

    if (response.statusCode == 204) {
      // No content, successful
      return;
    } else if (response.statusCode == 401 || response.statusCode == 403) {
      authService.logout();
      throw Exception('Unauthorized to delete all rows. Please login again.');
    } else {
      throw Exception('Failed to delete all rows: ${response.body}');
    }
  }

  // *** ปรับปรุง: Import Accounts from Excel ***
  Future<void> importDataExcel(PlatformFile excelPlatformFile) async {
    // เปลี่ยนประเภทพารามิเตอร์
    final headers = await authService.getAuthHeader();
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/gl_account/import'),
    );

    request.headers.addAll({
      'Authorization': headers['Authorization'] ?? '',
    });

    // --- Logic แยกสำหรับ Web และ Non-Web ---
    if (kIsWeb) {
      // สำหรับ Web, ใช้ bytes โดยตรงจาก PlatformFile
      request.files.add(http.MultipartFile.fromBytes(
        'excelFile', // นี่คือชื่อ field ที่ Node.js multer คาดหวัง
        excelPlatformFile.bytes!, // เข้าถึง bytes โดยตรง
        filename: excelPlatformFile.name, // ชื่อไฟล์
        contentType: MediaType('application',
            'vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
      ));
    } else {
      // สำหรับ Non-Web (Mobile/Desktop), ใช้จาก path
      request.files.add(await http.MultipartFile.fromPath(
        'excelFile',
        excelPlatformFile.path!, // ต้องแน่ใจว่า path ไม่เป็น null บน Non-web
        contentType: MediaType('application',
            'vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
      ));
    }
    // --- สิ้นสุด Logic แยก ---

    final streamedResponse = await request.send();
    final response = await http.Response.fromStream(streamedResponse);

    if (response.statusCode == 200) {
      print('Import successful: ${response.body}');
      return;
    } else if (response.statusCode == 401 || response.statusCode == 403) {
      authService.logout();
      throw Exception('Unauthorized to import data. Please login again.');
    } else {
      final errorBody = json.decode(response.body);
      throw Exception(
          'Failed to import data: ${errorBody['details'] ?? errorBody['message']}');
    }
  }

  // *** ปรับปรุง: Export Accounts to Excel (สำหรับการดาวน์โหลดบน Web) ***
  Future<void> exportDataExcel() async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/gl_account/export'),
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
              "accounts_export_${DateTime.now().millisecondsSinceEpoch}.xlsx")
          ..click();
        html.Url.revokeObjectUrl(url); // Clean up
        print('Data exported (web download)');
      } else {
        // สำหรับ Non-Web: บันทึกไฟล์ลงใน Downloads directory (เดิม)
        final directory = await getDownloadsDirectory();
        if (directory == null) {
          throw Exception('Could not access downloads directory.');
        }
        final filePath =
            '${directory.path}/accounts_export_${DateTime.now().millisecondsSinceEpoch}.xlsx';
        final file = File(filePath);
        await file.writeAsBytes(bytes);
        print('Data exported to: $filePath');
      }
      return;
    } else if (response.statusCode == 401 || response.statusCode == 403) {
      authService.logout();
      throw Exception('Unauthorized to export data. Please login again.');
    } else {
      final errorBody = json.decode(response.body);
      throw Exception(
          'Failed to export data: ${errorBody['message'] ?? 'Unknown error'}');
    }
  }

  String _err(http.Response r) {
    try {
      final j = json.decode(r.body);
      if (j is Map && (j['message'] ?? j['error']) != null) return (j['message'] ?? j['error']).toString();
    } catch (_) {}
    return 'HTTP ${r.statusCode}';
  }

  /// ยอดสุทธิทั้งปีบัญชีต่อบัญชี (account_id → เดบิต - เครดิต) — null = ปีที่ครอบวันนี้
  Future<({GlFiscalYearRef? fiscalYear, Map<int, double> net})> fetchBalances({int? fiscalYearId}) async {
    final headers = await authService.getAuthHeader();
    final q = fiscalYearId == null ? '' : '?fiscal_year_id=$fiscalYearId';
    final r = await http.get(Uri.parse('$baseUrl/gl_account/balances$q'), headers: headers);
    if (r.statusCode != 200) throw Exception(_err(r));
    final j = json.decode(r.body) as Map<String, dynamic>;
    final fy = j['fiscal_year'] as Map<String, dynamic>?;
    return (
      fiscalYear: fy == null ? null : GlFiscalYearRef.fromJson(fy),
      net: {
        for (final x in (j['rows'] as List? ?? const []))
          (x['account_id'] as num).toInt(): ((x['debit'] as num?) ?? 0).toDouble() - ((x['credit'] as num?) ?? 0).toDouble(),
      },
    );
  }

  /// ปีบัญชีทั้งหมด (สำหรับเลือกปีของยอดคงเหลือในรายงานผังบัญชี) + ปีที่ใช้ + ยอดสุทธิ
  Future<({GlFiscalYearRef? fiscalYear, List<GlFiscalYearRef> years, Map<int, double> net})> fetchBalancesWithYears({int? fiscalYearId}) async {
    final headers = await authService.getAuthHeader();
    final q = fiscalYearId == null ? '' : '?fiscal_year_id=$fiscalYearId';
    final r = await http.get(Uri.parse('$baseUrl/gl_account/balances$q'), headers: headers);
    if (r.statusCode != 200) throw Exception(_err(r));
    final j = json.decode(r.body) as Map<String, dynamic>;
    final fy = j['fiscal_year'] as Map<String, dynamic>?;
    return (
      fiscalYear: fy == null ? null : GlFiscalYearRef.fromJson(fy),
      years: [for (final y in (j['fiscal_years'] as List? ?? const [])) GlFiscalYearRef.fromJson(Map<String, dynamic>.from(y))],
      net: {
        for (final x in (j['rows'] as List? ?? const []))
          (x['account_id'] as num).toInt(): ((x['debit'] as num?) ?? 0).toDouble() - ((x['credit'] as num?) ?? 0).toDouble(),
      },
    );
  }

  /// ที่ที่ตั้งค่าใช้แต่ละบัญชี (ครั้งเดียวทุกบัญชี) — account_id → [(โมดูล, หน้าจอ ไทย, อังกฤษ, ช่อง ไทย, อังกฤษ, จำนวน)]
  Future<Map<int, List<({String module, String screenTh, String screenEn, String fieldTh, String fieldEn, int count})>>> fetchUsageAll() async {
    final headers = await authService.getAuthHeader();
    final r = await http.get(Uri.parse('$baseUrl/gl_account/usage_all'), headers: headers);
    if (r.statusCode != 200) throw Exception(_err(r));
    final j = json.decode(r.body) as Map<String, dynamic>;
    return {
      for (final x in (j['rows'] as List? ?? const []))
        (x['account_id'] as num).toInt(): [
          for (final i in (x['items'] as List? ?? const []))
            (
              module: '${i['module'] ?? ''}',
              screenTh: '${i['screen_th'] ?? ''}',
              screenEn: '${i['screen_en'] ?? ''}',
              fieldTh: '${i['field_th'] ?? ''}',
              fieldEn: '${i['field_en'] ?? ''}',
              count: (i['count'] as num?)?.toInt() ?? 0,
            )
        ],
    };
  }

  /// ยอดรายงวด / จำนวนบรรทัด / เคลื่อนไหวล่าสุด / ที่ตั้งค่าใช้บัญชี (หัวบัญชีรวมทั้งกิ่ง)
  Future<GlAccountSummary> fetchSummary(int id, {int? fiscalYearId}) async {
    final headers = await authService.getAuthHeader();
    final q = fiscalYearId == null ? '' : '?fiscal_year_id=$fiscalYearId';
    final r = await http.get(Uri.parse('$baseUrl/gl_account/$id/summary$q'), headers: headers);
    if (r.statusCode != 200) throw Exception(_err(r));
    return GlAccountSummary.fromJson(json.decode(r.body) as Map<String, dynamic>);
  }

  /// ย้ายไปอยู่ใต้หัวบัญชีอื่น (null = ระดับบนสุด) — ต้องเป็นหัวบัญชีประเภทเดียวกัน
  Future<void> moveNode(int id, int? parentId) async {
    final headers = await authService.getAuthHeader();
    final r = await http.put(Uri.parse('$baseUrl/gl_account/$id/move'), headers: headers, body: jsonEncode({'parent_id': parentId}));
    if (r.statusCode != 200) throw Exception(_err(r));
  }

  // *** NEW: Get Account Details (for Edit Form) ***
  // เนื่องจาก API /account/:id/content ไม่ได้คืนค่า is_active, parent_id
  // เราอาจจะต้องสร้าง API ใหม่ หรือรวมข้อมูลจาก Account Model และ AccountContent Model ใน Frontend
  // หรือปรับแก้ Backend API ให้คืนค่า account object เต็มๆ
  // สำหรับตอนนี้ ใช้ fetchAccountContent ซึ่งคืนแค่ content ที่เกี่ยวข้อง
  // ใน AccountManagementScreen จะต้อง fetch เมนูทั้งหมด แล้วหาจาก list เอา
  // เพื่อให้ง่ายที่สุด เราจะใช้ข้อมูลจาก Account object ที่อยู่ใน TreeView อยู่แล้ว
  // แต่ถ้าต้องการข้อมูลครบถ้วนจาก DB จริงๆ ต้องเรียก API แยก
  Future<Map<String, dynamic>> fetchDetailForEdit(int rowId) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/gl_account/$rowId'),
        headers: headers);
    if (response.statusCode == 200) {
      return json.decode(response.body);
    } else {
      throw Exception(
          'Failed to fetch account details for edit: ${response.body}');
    }
  }
}
