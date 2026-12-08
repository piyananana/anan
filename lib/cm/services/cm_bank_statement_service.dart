// lib/cm/services/cm_bank_statement_service.dart
import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import '../models/cm_bank_statement.dart';

class CmBankStatementService {
  static final CmBankStatementService _instance = CmBankStatementService._internal();
  CmBankStatementService._internal();
  factory CmBankStatementService() => _instance;

  final _auth = AuthService();
  final _base = AppConfig.apiCm;

  String _err(String body) {
    try { return (json.decode(body) as Map)['error']?.toString() ?? body; } catch (_) { return body; }
  }

  Future<Map<String, String>> _h() async => {...await _auth.getAuthHeader(), 'Content-Type': 'application/json'};

  // ── Statements ─────────────────────────────────────────────────────────────

  Future<List<CmBankStatement>> fetchStatements({
    int? bankAccountId,
    String? status,
    String? dateFrom,
    String? dateTo,
  }) async {
    final params = <String, String>{};
    if (bankAccountId != null) params['bank_account_id'] = bankAccountId.toString();
    if (status != null && status != 'All') params['status'] = status;
    if (dateFrom != null) params['date_from'] = dateFrom;
    if (dateTo != null)   params['date_to']   = dateTo;
    final uri = Uri.parse('$_base/cm_bank_statement').replace(queryParameters: params);
    final resp = await http.get(uri, headers: await _h());
    if (resp.statusCode == 200) {
      return (json.decode(resp.body) as List)
          .map((e) => CmBankStatement.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw Exception(_err(resp.body));
  }

  Future<CmBankStatement> createStatement(Map<String, dynamic> body) async {
    final resp = await http.post(Uri.parse('$_base/cm_bank_statement'), headers: await _h(), body: json.encode(body));
    if (resp.statusCode == 201) return CmBankStatement.fromJson(json.decode(resp.body));
    throw Exception(_err(resp.body));
  }

  Future<CmBankStatement> updateStatement(int id, Map<String, dynamic> body) async {
    final resp = await http.put(Uri.parse('$_base/cm_bank_statement/$id'), headers: await _h(), body: json.encode(body));
    if (resp.statusCode == 200) return CmBankStatement.fromJson(json.decode(resp.body));
    throw Exception(_err(resp.body));
  }

  Future<CmBankStatement> fetchStatement(int id) async {
    final resp = await http.get(Uri.parse('$_base/cm_bank_statement/$id'), headers: await _h());
    if (resp.statusCode == 200) return CmBankStatement.fromJson(json.decode(resp.body));
    throw Exception(_err(resp.body));
  }

  // ถอยเป็นร่าง (Confirmed → Draft) — ต้องมีเหตุผล
  Future<CmBankStatement> reverseStatement(int id, String reason) async {
    final resp = await http.put(Uri.parse('$_base/cm_bank_statement/$id/reverse'),
        headers: await _h(), body: json.encode({'reason': reason}));
    if (resp.statusCode == 200) return CmBankStatement.fromJson(json.decode(resp.body));
    throw Exception(_err(resp.body));
  }

  // ยืนยัน — backend ตรวจ ยกมา + ฝาก − ถอน = ยอดปิด และช่วงวันที่ไม่ซ้อนกับ Statement ที่ยืนยันแล้ว
  Future<CmBankStatement> confirmStatement(int id) async {
    final resp = await http.put(Uri.parse('$_base/cm_bank_statement/$id/confirm'), headers: await _h());
    if (resp.statusCode == 200) return CmBankStatement.fromJson(json.decode(resp.body));
    throw Exception(_err(resp.body));
  }

  Future<CmBankStatement> voidStatement(int id, String reason) async {
    final resp = await http.put(Uri.parse('$_base/cm_bank_statement/$id/void'),
        headers: await _h(), body: json.encode({'reason': reason}));
    if (resp.statusCode == 200) return CmBankStatement.fromJson(json.decode(resp.body));
    throw Exception(_err(resp.body));
  }

  // ลบร่าง — เก็บไว้ด้วยสถานะ Deleted
  Future<void> deleteStatement(int id, String reason) async {
    final resp = await http.delete(Uri.parse('$_base/cm_bank_statement/$id'),
        headers: await _h(), body: json.encode({'reason': reason}));
    if (resp.statusCode != 200) throw Exception(_err(resp.body));
  }

  // ── Lines ──────────────────────────────────────────────────────────────────

  Future<List<CmBankStatementLine>> fetchLines(int statementId) async {
    final resp = await http.get(Uri.parse('$_base/cm_bank_statement/$statementId/lines'), headers: await _h());
    if (resp.statusCode == 200) {
      return (json.decode(resp.body) as List)
          .map((e) => CmBankStatementLine.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw Exception(_err(resp.body));
  }

  Future<CmBankStatementLine> addLine(int statementId, Map<String, dynamic> body) async {
    final resp = await http.post(Uri.parse('$_base/cm_bank_statement/$statementId/lines'), headers: await _h(), body: json.encode(body));
    if (resp.statusCode == 201) return CmBankStatementLine.fromJson(json.decode(resp.body));
    throw Exception(_err(resp.body));
  }

  Future<CmBankStatementLine> updateLine(int lineId, Map<String, dynamic> body) async {
    final resp = await http.put(Uri.parse('$_base/cm_bank_statement_line/$lineId'), headers: await _h(), body: json.encode(body));
    if (resp.statusCode == 200) return CmBankStatementLine.fromJson(json.decode(resp.body));
    throw Exception(_err(resp.body));
  }

  Future<void> deleteLine(int lineId) async {
    final resp = await http.delete(Uri.parse('$_base/cm_bank_statement_line/$lineId'), headers: await _h());
    if (resp.statusCode != 200) throw Exception(_err(resp.body));
  }

  // ── Import ────────────────────────────────────────────────────────────────

  /// รูปแบบไฟล์ที่บันทึกไว้ของบัญชี (null = ยังไม่มี)
  Future<Map<String, dynamic>?> fetchImportProfile(int bankAccountId) async {
    final resp = await http.get(Uri.parse('$_base/cm_bank_statement_import/profile/$bankAccountId'), headers: await _h());
    if (resp.statusCode != 200) throw Exception(_err(resp.body));
    final d = json.decode(resp.body);
    return d is Map ? Map<String, dynamic>.from(d) : null;
  }

  /// ตรวจก่อนนำเข้า — {summary, lines:[{index, status OK|DUPLICATE|BALANCE|INVALID, expected_balance, dup_statement_label, message}]}
  Future<Map<String, dynamic>> checkImport(Map<String, dynamic> body) async {
    final resp = await http.post(Uri.parse('$_base/cm_bank_statement_import/check'), headers: await _h(), body: json.encode(body));
    if (resp.statusCode == 200) return Map<String, dynamic>.from(json.decode(resp.body) as Map);
    throw Exception(_err(resp.body));
  }

  /// นำเข้าเป็น Statement ร่าง (ข้ามแถวซ้ำ/ไม่ถูกต้อง) + จำรูปแบบไฟล์ (body.profile)
  Future<Map<String, dynamic>> importStatement(Map<String, dynamic> body) async {
    final resp = await http.post(Uri.parse('$_base/cm_bank_statement_import'), headers: await _h(), body: json.encode(body));
    if (resp.statusCode == 200) return Map<String, dynamic>.from(json.decode(resp.body) as Map);
    throw Exception(_err(resp.body));
  }

  // ── Reconcile ─────────────────────────────────────────────────────────────

  Future<CmReconcileData> fetchReconcile({
    required int bankAccountId,
    required String asOfDate,
    bool showAll = false,
    int days = 3,
    bool useRef = true,
  }) async {
    final uri = Uri.parse('$_base/cm_reconcile/items').replace(queryParameters: {
      'bank_account_id': '$bankAccountId',
      'as_of_date': asOfDate,
      if (showAll) 'show': 'all',
      'days': '$days',
      'use_ref': useRef ? '1' : '0',
    });
    final resp = await http.get(uri, headers: await _h());
    if (resp.statusCode == 200) return CmReconcileData.fromJson(Map<String, dynamic>.from(json.decode(resp.body) as Map));
    throw Exception(_err(resp.body));
  }

  /// จับคู่ — matches: [{statement_line_id, docs:[{type,id}]}] ทั้งชุดสำเร็จหรือไม่บันทึกเลย
  Future<Map<String, dynamic>> match(List<Map<String, dynamic>> matches) async {
    final resp = await http.post(Uri.parse('$_base/cm_reconcile/match'), headers: await _h(), body: json.encode({'matches': matches}));
    if (resp.statusCode == 200) return Map<String, dynamic>.from(json.decode(resp.body) as Map);
    throw Exception(_err(resp.body));
  }

  Future<void> unreconcileStatementLine(int statementLineId) async {
    final resp = await http.put(Uri.parse('$_base/cm_reconcile/statement_line/$statementLineId/unreconcile'), headers: await _h());
    if (resp.statusCode != 200) throw Exception(_err(resp.body));
  }

  /// สร้างธุรกรรม CM ร่าง (70 ค่าธรรมเนียม / 90 ดอกเบี้ย) จากบรรทัดที่ไม่มีเอกสาร — คืน {cm_transaction_id, doc_no}
  Future<Map<String, dynamic>> recordFee(int statementLineId, {required int docId, int? glAccountId}) async {
    final resp = await http.post(Uri.parse('$_base/cm_reconcile/statement_line/$statementLineId/record_fee'),
        headers: await _h(), body: json.encode({'doc_id': docId, if (glAccountId != null) 'gl_account_id': glAccountId}));
    if (resp.statusCode == 201) return Map<String, dynamic>.from(json.decode(resp.body) as Map);
    throw Exception(_err(resp.body));
  }

  // เคลียร์เอง / ยกเลิกการเคลียร์ / เช็คคืน ของรายการเงินเข้า-ออก (RECEIPT = cm_receipt, PAYMENT = cm_payment)
  // ย้ายมาจากหน้ารายการรับ/จ่ายเงินเดิมที่ลบแล้ว (user 2026-12-04)
  String _docPath(String type, int id) => '$_base/${type == 'RECEIPT' ? 'cm_receipt' : 'cm_payment'}/$id';

  /// คืนเลขที่รายการบัญชีผ่านเช็ค (null = ไม่ต้องลงบัญชี เอกสารต้นทางลงเข้าธนาคารโดยตรงแล้ว)
  Future<String?> clearDoc(String type, int id, {required String clearingDate, String? note}) async {
    final resp = await http.put(Uri.parse('${_docPath(type, id)}/clear'),
        headers: await _h(), body: json.encode({'clearing_date': clearingDate, 'clearing_note': note}));
    if (resp.statusCode != 200) throw Exception(_err(resp.body));
    final no = (json.decode(resp.body) as Map)['clear_gl_doc_no'];
    return no == null || '$no'.isEmpty ? null : '$no';
  }

  Future<void> unclearDoc(String type, int id, String reason) async {
    final resp = await http.put(Uri.parse('${_docPath(type, id)}/unclear'), headers: await _h(), body: json.encode({'reason': reason}));
    if (resp.statusCode != 200) throw Exception(_err(resp.body));
  }

  /// เช็คคืน — ยกเลิกใบเสร็จ AR ต้นทาง (ใบแจ้งหนี้กลับมามียอดค้าง)
  Future<void> bounceReceipt(int id, String reason) async {
    final resp = await http.put(Uri.parse('$_base/cm_receipt/$id/bounce'), headers: await _h(), body: json.encode({'reason': reason}));
    if (resp.statusCode != 200) throw Exception(_err(resp.body));
  }
}
