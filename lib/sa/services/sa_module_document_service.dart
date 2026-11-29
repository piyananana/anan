import '../../config/app_config.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart'; // For MediaType
import 'package:path_provider/path_provider.dart'; // For getDownloadsDirectory
import 'dart:io'; // For File
import 'package:flutter/foundation.dart' show kIsWeb; // Import kIsWeb
import 'package:file_picker/file_picker.dart'; // Import FilePicker for PlatformFile
import 'dart:html' as html;

import '../models/sa_module_document.dart';
import '../models/sa_master_summary.dart';
import '../../sa/services/sa_auth_service.dart';

class ModuleDocumentService {
  // final String baseUrl = 'http://localhost:3000/api/sa'; // เปลี่ยนตาม IP ของ Node.js backend
  final String baseUrl = AppConfig.apiSa;
  final AuthService authService = AuthService();

  Future<List<ModuleDocument>> fetchRowsByUserId(int userId) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/sa_module_document/user/$userId'),
      headers: headers,
    );

    if (response.statusCode == 200) {
      List jsonResponse = json.decode(response.body);
      return jsonResponse.map((menu) => ModuleDocument.fromJson(menu)).toList();
    } else if (response.statusCode == 401) {
      // อาจจะจัดการกรณี Token หมดอายุหรือไม่ถูกต้อง
      // เช่น logout ผู้ใช้และพาไปหน้า Login
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('การโหลดเมนูล้มเหลว: ${response.statusCode}');
    }
  }

  Future<List<ModuleDocument>> fetchRows() async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(
      Uri.parse('$baseUrl/sa_module_document'),
      headers: headers,
    );

    if (response.statusCode == 200) {
      List jsonResponse = json.decode(response.body);
      return jsonResponse.map((rows) => ModuleDocument.fromJson(rows)).toList();
    } else if (response.statusCode == 401) {
      // อาจจะจัดการกรณี Token หมดอายุหรือไม่ถูกต้อง
      // เช่น logout ผู้ใช้และพาไปหน้า Login
      authService.logout();
      throw Exception('Unauthorized. Please login again.');
    } else {
      throw Exception('การโหลดข้อมูลล้มเหลว: ${response.statusCode}');
    }
  }

  // *** NEW: Add ModuleDocument ***
  Future<ModuleDocument> addRow(ModuleDocument data) async {
    final headers = await authService.getAuthHeader();
    final response = await http.post(
      Uri.parse('$baseUrl/sa_module_document'),
      headers: headers,
      body: jsonEncode(<String, dynamic>{
        'doc_code': data.docCode,
        'doc_name_thai': data.docNameThai,
        'doc_name_eng': data.docNameEng,
        'parent_id': data.parentId,
        'sort_order': data.sortOrder,
        'is_doc_type': data.isDocType,
        'is_auto_numbering': data.isAutoNumbering,
        'format_prefix': data.formatPrefix,
        'format_separator': data.formatSeparator,
        'format_suffix_date': data.formatSuffixDate,
        'next_running_number': data.nextRunningNumber,
        'running_length': data.runningLength,
        'is_active': data.isActive,
        'sys_module': data.sysModule,
        'sys_doc_type': data.sysDocType,
      }),
    );

    if (response.statusCode == 201) {
      return ModuleDocument.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401 || response.statusCode == 403) {
      authService.logout();
      throw Exception('Unauthorized to add row. Please login again.');
    } else {
      throw Exception('Failed to add row: ${response.body}');
    }
  }

  // *** NEW: Update ModuleDocument ***
  Future<ModuleDocument> updateRow(ModuleDocument data) async {
    final headers = await authService.getAuthHeader();
    final response = await http.put(
      Uri.parse('$baseUrl/sa_module_document/${data.id}'),
      headers: headers,
      body: jsonEncode(<String, dynamic>{
        'doc_code': data.docCode,
        'doc_name_thai': data.docNameThai,
        'doc_name_eng': data.docNameEng,
        'parent_id': data.parentId,
        'sort_order': data.sortOrder,
        'is_doc_type': data.isDocType,
        'is_auto_numbering': data.isAutoNumbering,
        'format_prefix': data.formatPrefix,
        'format_separator': data.formatSeparator,
        'format_suffix_date': data.formatSuffixDate,
        'next_running_number': data.nextRunningNumber,
        'running_length': data.runningLength,
        'is_active': data.isActive,
        'sys_module': data.sysModule,
        'sys_doc_type': data.sysDocType,
      }),
    );

    if (response.statusCode == 200) {
      return ModuleDocument.fromJson(json.decode(response.body));
    } else if (response.statusCode == 401 || response.statusCode == 403) {
      authService.logout();
      throw Exception('Unauthorized to update row. Please login again.');
    } else {
      throw Exception('Failed to update row: ${response.body}');
    }
  }

  // *** NEW: Delete ModuleDocument ***
  Future<void> deleteRow(int id) async {
    final headers = await authService.getAuthHeader();
    final response = await http.delete(
      Uri.parse('$baseUrl/sa_module_document/$id'),
      headers: headers,
    );

    if (response.statusCode == 204) {
      // No content, successful
      return;
    } else if (response.statusCode == 401 || response.statusCode == 403) {
      authService.logout();
      throw Exception('Unauthorized to delete row. Please login again.');
    } else if (response.statusCode == 404) {
      throw Exception('ModuleDocument not found.');
    } else {
      throw Exception('Failed to delete row: ${response.body}');
    }
  }

  // *** NEW: Delete All Accounts ***
  Future<void> deleteRows() async {
    final headers = await authService.getAuthHeader();
    final response = await http.delete(
      Uri.parse('$baseUrl/sa_module_document'),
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
      Uri.parse('$baseUrl/sa_module_document/import'),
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
      Uri.parse('$baseUrl/sa_module_document/export'),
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

  // *** NEW: Get ModuleDocument Details (for Edit Form) ***
  // เนื่องจาก API /account/:id/content ไม่ได้คืนค่า is_active, parent_id
  // เราอาจจะต้องสร้าง API ใหม่ หรือรวมข้อมูลจาก ModuleDocument Model และ AccountContent Model ใน Frontend
  // หรือปรับแก้ Backend API ให้คืนค่า account object เต็มๆ
  // สำหรับตอนนี้ ใช้ fetchAccountContent ซึ่งคืนแค่ content ที่เกี่ยวข้อง
  // ใน AccountManagementScreen จะต้อง fetch เมนูทั้งหมด แล้วหาจาก list เอา
  // เพื่อให้ง่ายที่สุด เราจะใช้ข้อมูลจาก ModuleDocument object ที่อยู่ใน TreeView อยู่แล้ว
  // แต่ถ้าต้องการข้อมูลครบถ้วนจาก DB จริงๆ ต้องเรียก API แยก
  Future<Map<String, dynamic>> fetchDetailForEdit(int rowId) async {
    final headers = await authService.getAuthHeader();
    final response = await http.get(Uri.parse('$baseUrl/sa_module_document/$rowId'),
        headers: headers);
    if (response.statusCode == 200) {
      return json.decode(response.body);
    } else {
      throw Exception(
          'Failed to fetch account details for edit: ${response.body}');
    }
  }

  // ── หน้าประเภทเอกสารและเลขที่แบบ B (user 2026-11-29) — ไม่ logout เมื่อ 403 ─────────
  Map<String, dynamic> _body(ModuleDocument d) => {
        'doc_code': d.docCode,
        'doc_name_thai': d.docNameThai,
        'doc_name_eng': d.docNameEng,
        'parent_id': d.parentId,
        'sort_order': d.sortOrder,
        'is_doc_type': d.isDocType,
        'is_auto_numbering': d.isAutoNumbering,
        'format_prefix': d.formatPrefix,
        'format_separator': d.formatSeparator,
        'format_suffix_date': d.formatSuffixDate,
        'next_running_number': d.nextRunningNumber,
        'running_length': d.runningLength,
        'is_active': d.isActive,
        'sys_module': d.sysModule,
        'sys_doc_type': d.sysDocType,
      };

  Future<ModuleDocument?> saveChecked(ModuleDocument d, {required bool isNew}) async {
    final headers = await authService.getAuthHeader();
    final body = jsonEncode(_body(d));
    final res = isNew
        ? await http.post(Uri.parse('$baseUrl/sa_module_document'), headers: headers, body: body)
        : await http.put(Uri.parse('$baseUrl/sa_module_document/${d.id}'), headers: headers, body: body);
    if (res.statusCode == 200 || res.statusCode == 201) {
      try {
        final j = json.decode(res.body);
        final m = j is Map && j['rowResult'] != null ? j['rowResult'] : j;
        return ModuleDocument.fromJson(Map<String, dynamic>.from(m));
      } catch (_) {
        return null;
      }
    }
    throw Exception(saErrorText(res.body));
  }

  Future<void> deleteChecked(int id) async {
    final headers = await authService.getAuthHeader();
    final res = await http.delete(Uri.parse('$baseUrl/sa_module_document/$id'), headers: headers);
    if (res.statusCode == 200 || res.statusCode == 204) return;
    throw Exception(saErrorText(res.body));
  }

  Future<Map<int, SaModDocUsage>> fetchUsage() async {
    final headers = await authService.getAuthHeader();
    final res = await http.get(Uri.parse('$baseUrl/sa_module_document/usage'), headers: headers);
    if (res.statusCode == 200) {
      return {for (final e in json.decode(res.body) as List) (e['id'] as num).toInt(): SaModDocUsage.fromJson(Map<String, dynamic>.from(e))};
    }
    throw Exception(saErrorText(res.body));
  }

  Future<SaModDocSummary> fetchSummary(int id) async {
    final headers = await authService.getAuthHeader();
    final res = await http.get(Uri.parse('$baseUrl/sa_module_document/$id/summary'), headers: headers);
    if (res.statusCode == 200) return SaModDocSummary.fromJson(Map<String, dynamic>.from(json.decode(res.body)));
    throw Exception(saErrorText(res.body));
  }

  Future<int> useNextFree(int id, {int? branchId}) async {
    final headers = await authService.getAuthHeader();
    final res = await http.post(Uri.parse('$baseUrl/sa_module_document/$id/use_next_free'), headers: headers, body: jsonEncode({'branch_id': branchId}));
    if (res.statusCode == 200) return (json.decode(res.body)['next_running_number'] as num).toInt();
    throw Exception(saErrorText(res.body));
  }

  Future<SaDocNoOverview> fetchBranchOverview() async {
    final headers = await authService.getAuthHeader();
    final res = await http.get(Uri.parse('$baseUrl/sa_doc_number_branch/overview'), headers: headers);
    if (res.statusCode == 200) return SaDocNoOverview.fromJson(Map<String, dynamic>.from(json.decode(res.body)));
    throw Exception(saErrorText(res.body));
  }
}
