// lib/im/services/im_print_form_service.dart — แบบฟอร์มพิมพ์กลาง (ออกแบบ / พิมพ์ / ประวัติการพิมพ์)
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../models/im_print_form.dart';
import '../../sa/services/sa_auth_service.dart';

class ImPrintFormService {
  final String _base = AppConfig.apiIm;
  final AuthService _auth = AuthService();

  String _msg(http.Response r) {
    try {
      return jsonDecode(r.body)['message']?.toString() ?? r.body;
    } catch (_) {
      return r.body;
    }
  }

  // module = หน้าจอสร้างฟอร์มของโมดูล (เฉพาะแหล่งข้อมูลที่มีเอกสารของโมดูลนั้น) / null = ทุกแหล่งข้อมูล
  Future<List<PrintDataSource>> fetchSources({String? module}) async {
    final uri = Uri.parse('$_base/print_form_source').replace(queryParameters: {if (module != null) 'module': module});
    final r = await http.get(uri, headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) throw Exception(_msg(r));
    return (jsonDecode(r.body) as List).map((e) => PrintDataSource.fromJson(e)).toList();
  }

  Future<List<PrintDocType>> fetchDocTypes(String source) async {
    final r = await http.get(Uri.parse('$_base/print_form_source/$source/doc_types'), headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) throw Exception(_msg(r));
    return (jsonDecode(r.body) as List).map((e) => PrintDocType.fromJson(e)).toList();
  }

  Future<PrintDocList> fetchDocs(
    String source, {
    List<int> docIds = const [],
    String? docNoFrom,
    String? docNoTo,
    String? dateFrom,
    String? dateTo,
    bool includeDraft = false,
    int? formId,
  }) async {
    final q = <String, String>{
      if (includeDraft) 'include_draft': '1',
      // แหล่งที่จำกัดฟอร์มตามเอกสาร (ใบรับเงินมัดจำ มี/ไม่มี VAT) แสดงเฉพาะใบที่ใช้กับฟอร์มนี้ได้
      if (formId != null) 'form_id': '$formId',
      if (docIds.isNotEmpty) 'doc_ids': docIds.join(','),
      if ((docNoFrom ?? '').isNotEmpty) 'doc_no_from': docNoFrom!,
      if ((docNoTo ?? '').isNotEmpty) 'doc_no_to': docNoTo!,
      if ((dateFrom ?? '').isNotEmpty) 'date_from': dateFrom!,
      if ((dateTo ?? '').isNotEmpty) 'date_to': dateTo!,
    };
    final uri = Uri.parse('$_base/print_form_source/$source/docs').replace(queryParameters: q);
    final r = await http.get(uri, headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) throw Exception(_msg(r));
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    return PrintDocList(
      docs: ((j['docs'] as List?) ?? []).map((e) => PrintDocRow.fromJson(e)).toList(),
      truncated: j['truncated'] == true,
      limit: (j['limit'] as num?)?.toInt() ?? 2000,
    );
  }

  // กล่องพิมพ์ด่วนจากหน้าเอกสาร: แหล่งข้อมูล + สิทธิ์เมนูพิมพ์ + ฟอร์มเริ่มต้นของประเภทเอกสาร
  Future<PrintDocInfo> fetchForDoc(String module, int recordId) async {
    final uri = Uri.parse('$_base/print_form_source/for_doc').replace(queryParameters: {'module': module, 'record_id': '$recordId'});
    final r = await http.get(uri, headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) throw Exception(_msg(r));
    return PrintDocInfo.fromJson(jsonDecode(r.body));
  }

  // ชุดพิมพ์จากหน้าธุรกรรม: ฟอร์มของเอกสาร + เอกสารที่ส่งต่อ (สิทธิ์/สถานะ/ฟอร์ม ตรวจที่ backend)
  Future<PrintSet> fetchPrintSet(String module, int recordId) async {
    final uri = Uri.parse('$_base/print_form_source/print_set').replace(queryParameters: {'module': module, 'record_id': '$recordId'});
    final r = await http.get(uri, headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) throw Exception(_msg(r));
    return PrintSet.fromJson(jsonDecode(r.body));
  }

  /// ประเภทเอกสารของเอกสารนี้ตั้งให้เปิดกล่องพิมพ์อัตโนมัติหลังโพสต์หรือไม่ (D6) — ผิดพลาด = false
  Future<bool> fetchPrintSetAuto(String module, int recordId) async {
    try {
      final uri = Uri.parse('$_base/print_form_source/print_set/auto').replace(queryParameters: {'module': module, 'record_id': '$recordId'});
      final r = await http.get(uri, headers: await _auth.getAuthHeader());
      return r.statusCode == 200 && jsonDecode(r.body)['auto_open'] == true;
    } catch (_) {
      return false;
    }
  }

  /// หน้าตั้งค่าชุดพิมพ์: ทุกประเภทเอกสาร + รายการที่อาจอยู่ในชุด + ค่าที่ตั้งไว้ → (rows, canEdit)
  Future<(List<PrintSetDocSetting>, bool)> fetchPrintSetSettings() async {
    final r = await http.get(Uri.parse('$_base/print_form_source/print_set/settings'), headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) throw Exception(_msg(r));
    final j = jsonDecode(r.body);
    return (
      ((j['rows'] as List?) ?? []).map((e) => PrintSetDocSetting.fromJson(Map<String, dynamic>.from(e))).toList(),
      j['can_edit'] == true,
    );
  }

  /// ผู้ดูแลระบบบันทึกตั้งค่าชุดพิมพ์ของประเภทเอกสาร — ticks ว่าง + autoOpen false = กลับไปใช้ค่าระบบ
  Future<void> savePrintSetSetting(String module, int docId, {required bool autoOpen, required Map<String, bool> ticks}) async {
    final r = await http.put(
      Uri.parse('$_base/print_form_source/print_set/settings'),
      headers: await _auth.getAuthHeader(),
      body: jsonEncode({'module': module, 'doc_id': docId, 'auto_open': autoOpen, 'ticks': ticks}),
    );
    if (r.statusCode != 200) throw Exception(_msg(r));
  }

  // items = [{source, key, copies}] — log = true บันทึกประวัติทุกรายการใน transaction เดียว / false = ดูตัวอย่าง
  Future<PrintSetData> fetchPrintSetData(String module, int recordId, List<Map<String, dynamic>> items,
      {bool log = false, String? reason}) async {
    final r = await http.post(
      Uri.parse('$_base/print_form_source/print_set/data'),
      headers: await _auth.getAuthHeader(),
      body: jsonEncode({'module': module, 'record_id': recordId, 'items': items, 'log': log, 'reason': reason}),
    );
    if (r.statusCode == 400) {
      try {
        final j = jsonDecode(r.body);
        if (j['code'] == 'REPRINT_REASON') throw PrintReprintReasonRequired(((j['doc_nos'] as List?) ?? []).map((e) => '$e').toList());
      } on FormatException catch (_) {}
    }
    if (r.statusCode != 200) throw Exception(_msg(r));
    return PrintSetData.fromJson(jsonDecode(r.body));
  }

  Future<List<PrintLogEntry>> fetchPrintLog(String module, int recordId) async {
    final uri = Uri.parse('$_base/print_form_log').replace(queryParameters: {'module': module, 'record_id': '$recordId'});
    final r = await http.get(uri, headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) throw Exception(_msg(r));
    return (jsonDecode(r.body) as List).map((e) => PrintLogEntry.fromJson(e)).toList();
  }

  // log = true บันทึกประวัติการพิมพ์ (ปุ่มพิมพ์) / false = ดูตัวอย่าง
  Future<PrintData> fetchPrintData(String source, List<String> keys,
      {int? formId, bool log = false, String? copies, String? reason}) async {
    final r = await http.post(
      Uri.parse('$_base/print_form_source/$source/data'),
      headers: await _auth.getAuthHeader(),
      body: jsonEncode({'keys': keys, 'form_id': formId, 'log': log, 'copies': copies, 'reason': reason}),
    );
    if (r.statusCode == 400) {
      try {
        final j = jsonDecode(r.body);
        if (j['code'] == 'REPRINT_REASON') throw PrintReprintReasonRequired(((j['doc_nos'] as List?) ?? []).map((e) => '$e').toList());
      } on FormatException catch (_) {}
    }
    if (r.statusCode != 200) throw Exception(_msg(r));
    return PrintData.fromJson(jsonDecode(r.body));
  }

  // module = เฉพาะฟอร์มของโมดูล (หน้าจอสร้างฟอร์ม) / null = ทุกโมดูล (หน้าจอพิมพ์)
  Future<List<PrintForm>> fetchForms({String? module, String? dataSource, bool activeOnly = false}) async {
    final uri = Uri.parse('$_base/print_form').replace(queryParameters: {
      if (module != null) 'module': module,
      if (dataSource != null) 'data_source': dataSource,
      if (activeOnly) 'active': '1',
    });
    final r = await http.get(uri, headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) throw Exception(_msg(r));
    return (jsonDecode(r.body) as List).map((e) => PrintForm.fromJson(e)).toList();
  }

  Future<PrintForm> fetchForm(int id) async {
    final r = await http.get(Uri.parse('$_base/print_form/$id'), headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) throw Exception(_msg(r));
    return PrintForm.fromJson(jsonDecode(r.body));
  }

  Future<PrintForm> saveForm(PrintForm form) async {
    final headers = await _auth.getAuthHeader();
    final body = jsonEncode(form.toJson());
    final r = form.id == null
        ? await http.post(Uri.parse('$_base/print_form'), headers: headers, body: body)
        : await http.put(Uri.parse('$_base/print_form/${form.id}'), headers: headers, body: body);
    if (r.statusCode != 200 && r.statusCode != 201) throw Exception(_msg(r));
    return PrintForm.fromJson(jsonDecode(r.body));
  }

  Future<PrintForm> duplicateForm(int id, String code, String nameTh) async {
    final r = await http.post(
      Uri.parse('$_base/print_form/$id/duplicate'),
      headers: await _auth.getAuthHeader(),
      body: jsonEncode({'form_code': code, 'form_name_th': nameTh}),
    );
    if (r.statusCode != 201) throw Exception(_msg(r));
    return PrintForm.fromJson(jsonDecode(r.body));
  }

  Future<void> deleteForm(int id) async {
    final r = await http.delete(Uri.parse('$_base/print_form/$id'), headers: await _auth.getAuthHeader());
    if (r.statusCode != 200) throw Exception(_msg(r));
  }
}
