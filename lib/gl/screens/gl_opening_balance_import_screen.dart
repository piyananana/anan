// lib/gl/screens/gl_opening_balance_import_screen.dart — นำเข้ายอดบัญชียกมา บนชุดนำเข้ากลาง (user 2026-12-01, project_gl_rest_screens_mock)
//   ซ้าย = คอลัมน์ 2 sheet + รหัสอ้างอิง; ขวา = แถบ 4 ขั้น, ไฟล์, คำเตือนยอดยกมาซ้ำ (เดิม), ตัวเลขสรุป,
//   แท็บ เอกสาร (จัดกลุ่มตามเอกสาร ย่อ/ขยายบรรทัด) / ข้อมูลผิด (ส่งออก Excel) / สรุปตามประเภทบัญชี
//   เตือนเมื่อมีบัญชีรายได้/ค่าใช้จ่ายในยอดยกมา (ปกติมีเฉพาะบัญชีงบดุล) — ไม่บังคับ; นำเข้าได้เมื่อไม่มีเอกสารผิด (เหมือนเดิม)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_import_kit.dart';
import '../../utils/file_download.dart';
import '../models/gl_account.dart';

class GlOpeningBalanceImportScreen extends StatefulWidget {
  final VoidCallback onFieldsChanged;

  const GlOpeningBalanceImportScreen({super.key, required this.onFieldsChanged});

  @override
  State<GlOpeningBalanceImportScreen> createState() => _GlOpeningBalanceImportScreenState();
}

class _GlOpeningBalanceImportScreenState extends State<GlOpeningBalanceImportScreen> with ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  static final _amt = NumberFormat('#,##0.00');

  ImportFile? _file;
  List<Map<String, dynamic>> _headerColumns = [];
  List<Map<String, dynamic>> _detailColumns = [];
  List<Map<String, dynamic>> _branches = [];
  List<Map<String, dynamic>> _currencies = [];
  List<Map<String, dynamic>> _dimensionTypes = [];
  Company? _company;
  String _userName = '';

  bool _validated = false;
  DateTime? _checkedAt;
  int _totalHeaders = 0;
  int _errorHeaders = 0;
  int _totalDetailRows = 0;
  List<Map<String, dynamic>> _errors = [];
  List<Map<String, dynamic>> _headers = [];
  List<Map<String, dynamic>> _details = [];
  // เอกสารยอดยกมาที่ผ่านรายการแล้วในงวดเดียวกับไฟล์ — นำเข้าซ้ำยอดจะเข้าสองเท่า
  List<Map<String, dynamic>> _existingOpening = [];
  Map<String, dynamic>? _result;
  final Set<String> _open = {}; // เอกสารที่ขยายบรรทัด
  int _tab = 0;
  bool _confirming = false;
  bool _validating = false;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final h = await AuthService().getAuthHeader();
    _userName = h['UserName'] ?? '';
    try {
      _company = await CompanyService().fetchCompany();
    } catch (_) {}
    try {
      final r = await http.get(Uri.parse('${AppConfig.apiGl}/gl_opening_balance/import/template'), headers: h);
      if (r.statusCode == 200 && mounted) {
        final d = jsonDecode(r.body) as Map<String, dynamic>;
        final sheets = d['sheets'] as Map<String, dynamic>? ?? {};
        setState(() {
          _headerColumns = List<Map<String, dynamic>>.from((sheets['header'] as Map<String, dynamic>?)?['columns'] ?? []);
          _detailColumns = List<Map<String, dynamic>>.from((sheets['detail'] as Map<String, dynamic>?)?['columns'] ?? []);
          _branches = List<Map<String, dynamic>>.from(d['branches'] ?? []);
          _currencies = List<Map<String, dynamic>>.from(d['currencies'] ?? []);
          _dimensionTypes = List<Map<String, dynamic>>.from(d['dimensionTypes'] ?? []);
        });
      }
    } catch (_) {
      // ดาวน์โหลดเทมเพลตยังใช้ได้แม้โหลดรายละเอียดคอลัมน์ไม่สำเร็จ
    }
  }

  void _snack(String m, {bool err = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: err ? Colors.red : Colors.green));
  }

  void _clearResult() {
    _validated = false;
    _checkedAt = null;
    _totalHeaders = _errorHeaders = _totalDetailRows = 0;
    _errors = [];
    _headers = [];
    _details = [];
    _existingOpening = [];
    _result = null;
    _confirming = false;
    _open.clear();
    _tab = 0;
  }

  void _reset() => setState(() {
        _file = null;
        _clearResult();
      });

  Future<void> _pick() async {
    final f = await importPickFile();
    if (f == null) return;
    setState(() {
      _file = f;
      _clearResult();
    });
  }

  Future<void> _validate() async {
    final f = _file;
    if (f == null) return;
    final e = _isEnglish;
    setState(() {
      _validating = true;
      _confirming = false;
      _result = null;
    });
    try {
      final h = await AuthService().getAuthHeader();
      final req = http.MultipartRequest('POST', Uri.parse('${AppConfig.apiGl}/gl_opening_balance/import/validate'))
        ..headers.addAll(h)
        ..files.add(http.MultipartFile.fromBytes('file', f.bytes, filename: f.name, contentType: MediaType.parse(f.mime)));
      final res = await http.Response.fromStream(await req.send());
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body) as Map<String, dynamic>;
        final data = d['data'] as Map<String, dynamic>? ?? {};
        setState(() {
          _validated = true;
          _checkedAt = DateTime.now();
          _totalHeaders = (d['totalHeaders'] as num? ?? 0).toInt();
          _errorHeaders = (d['errorHeaders'] as num? ?? 0).toInt();
          _totalDetailRows = (d['totalDetailRows'] as num? ?? 0).toInt();
          _errors = List<Map<String, dynamic>>.from(d['errors'] ?? []);
          _headers = List<Map<String, dynamic>>.from(data['headers'] ?? []);
          _details = List<Map<String, dynamic>>.from(data['details'] ?? []);
          _existingOpening = List<Map<String, dynamic>>.from(d['existingOpening'] ?? []);
          _tab = _errors.isNotEmpty ? 1 : 0;
        });
      } else {
        _snack(jsonDecode(res.body)['message'] ?? (e ? 'An error occurred' : 'เกิดข้อผิดพลาด'), err: true);
      }
    } catch (ex) {
      _snack(e ? 'Error: $ex' : 'เกิดข้อผิดพลาด: $ex', err: true);
    } finally {
      if (mounted) setState(() => _validating = false);
    }
  }

  Future<void> _import() async {
    final e = _isEnglish;
    setState(() => _importing = true);
    try {
      final h = await AuthService().getAuthHeader();
      h['Content-Type'] = 'application/json';
      final res = await http.post(
        Uri.parse('${AppConfig.apiGl}/gl_opening_balance/import/confirm'),
        headers: h,
        body: jsonEncode({
          'headers': _headers,
          'details': _details,
          // ผู้ใช้เห็นคำเตือนและยืนยันแล้ว — ถ้ามีเอกสารเพิ่มขึ้นหลังตรวจสอบ server จะตอบ 409
          'allow_existing': _existingOpening.isNotEmpty,
        }),
      );
      if (res.statusCode == 200) {
        setState(() {
          _result = jsonDecode(res.body) as Map<String, dynamic>;
          _confirming = false;
        });
        widget.onFieldsChanged();
      } else {
        String msg = e ? 'Error (${res.statusCode})' : 'เกิดข้อผิดพลาด (${res.statusCode})';
        try {
          final body = jsonDecode(res.body);
          msg = body['message'] ?? msg;
          // มีคนนำเข้ายอดยกมาในงวดนี้หลังจากตรวจสอบไฟล์ — แสดงคำเตือนแล้วให้กดยืนยันใหม่
          if (body['code'] == 'OPENING_EXISTS' && mounted) {
            setState(() => _existingOpening = List<Map<String, dynamic>>.from(body['existingOpening'] ?? []));
          }
        } catch (_) {}
        _snack(msg, err: true);
      }
    } catch (ex) {
      _snack(e ? 'Error: $ex' : 'เกิดข้อผิดพลาด: $ex', err: true);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _downloadTemplate() async {
    final e = _isEnglish;
    try {
      final h = await AuthService().getAuthHeader();
      final r = await http.get(Uri.parse('${AppConfig.apiGl}/gl_opening_balance/import/template/download?lang=${e ? 'en' : 'th'}'), headers: h);
      if (r.statusCode == 200) {
        await downloadFile(r.bodyBytes, 'gl_opening_balance_template.xlsx');
      } else {
        _snack(e ? 'Template download failed (${r.statusCode})' : 'ดาวน์โหลดเทมเพลตไม่สำเร็จ (${r.statusCode})', err: true);
      }
    } catch (ex) {
      _snack(e ? 'Error: $ex' : 'เกิดข้อผิดพลาด: $ex', err: true);
    }
  }

  Future<void> _errorsExcel() => importErrorsExcel(
        isEnglish: _isEnglish,
        company: _company?.displayName(_isEnglish) ?? '',
        userName: _userName,
        titleTh: 'นำเข้ายอดยกมา',
        titleEn: 'OpeningBalanceImport',
        fileName: _file?.name ?? '',
        withSheet: true,
        rows: [
          for (final x in _errors)
            for (final err in (x['errors'] as List? ?? const []))
              ('${x['sheet'] ?? ''}', '${x['row'] ?? ''}', '${x['ref'] ?? ''}', '${err['column'] ?? ''}', '${err['message'] ?? ''}'),
        ],
      );

  // ── ตัวช่วยคำนวณ ──
  double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
  double _rate(String? ref) {
    final x = _n(_headers.where((h) => '${h['header_ref']}' == ref).firstOrNull?['exchange_rate'] ?? 1);
    return x == 0 ? 1 : x;
  }
  double get _drLc => _headers.fold(0, (s, h) => s + _n(h['total_debit_fc']) * (_n(h['exchange_rate']) == 0 ? 1 : _n(h['exchange_rate'])));
  double get _crLc => _headers.fold(0, (s, h) => s + _n(h['total_credit_fc']) * (_n(h['exchange_rate']) == 0 ? 1 : _n(h['exchange_rate'])));
  List<Map<String, dynamic>> get _plLines => _details.where((d) => d['account_type'] == 'REVENUE' || d['account_type'] == 'EXPENSE').toList();

  String _accName(Map<String, dynamic> r) {
    final th = r['account_name_thai']?.toString() ?? '';
    final en = r['account_name_eng']?.toString() ?? '';
    return _isEnglish && en.trim().isNotEmpty ? en : th;
  }

  String _dimText(Map<String, dynamic> d) {
    final m = d['dim_labels'];
    if (m is! Map || m.isEmpty) return '';
    return m.entries.map((x) => '${x.key}: ${x.value}').join(' · ');
  }

  List<ImKpi> _kpis() {
    final e = _isEnglish;
    final balanced = (_drLc - _crLc).abs() < 0.005;
    final pl = _plLines;
    return [
      ImKpi(e ? 'Documents / lines' : 'เอกสาร / บรรทัด', '${_headers.length} / ${_details.length}',
          e ? 'in file $_totalHeaders / $_totalDetailRows' : 'ในไฟล์ $_totalHeaders / $_totalDetailRows', onTap: () => setState(() => _tab = 0)),
      ImKpi(e ? 'Total debit' : 'เดบิตรวม', _amt.format(_drLc), e ? 'base currency' : 'สกุลเงินหลัก'),
      ImKpi(e ? 'Total credit' : 'เครดิตรวม', _amt.format(_crLc), balanced ? (e ? 'debit = credit' : 'เดบิต = เครดิต') : (e ? 'not balanced' : 'ไม่สมดุล'), warn: !balanced),
      ImKpi(e ? 'Invalid documents' : 'เอกสารผิด', '$_errorHeaders', _errors.isEmpty ? (e ? 'every row is valid' : 'ทุกแถวถูกต้อง') : (e ? '${_errors.length} rows to fix' : 'ต้องแก้ ${_errors.length} แถว'),
          warn: _errorHeaders > 0, onTap: () => setState(() => _tab = 1)),
      ImKpi(e ? 'Revenue/expense lines' : 'มีบัญชีรายได้/ค่าใช้จ่าย', '${pl.length}',
          pl.isEmpty ? (e ? 'balance sheet accounts only' : 'มีเฉพาะบัญชีงบดุล') : (e ? 'opening balances are usually balance sheet only' : 'ยอดยกมาปกติมีเฉพาะบัญชีงบดุล'),
          warn: pl.isNotEmpty, onTap: () => setState(() => _tab = 2)),
    ];
  }

  Widget _box(Widget child, Color bg, Color border) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, border: Border.all(color: border), borderRadius: BorderRadius.circular(9)),
      child: child);

  Widget _existingWarn() {
    final e = _isEnglish;
    return _box(
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          e
              ? 'Opening balances already exist in the same period — importing again will ADD to them (not replace)'
              : 'มียอดยกมาที่ผ่านรายการแล้วในงวดเดียวกัน ${_existingOpening.length} เอกสาร — ถ้านำเข้าอีก ยอดจะเพิ่มจากยอดเดิม (ไม่ใช่แทนที่)',
          style: const TextStyle(fontWeight: FontWeight.w600, color: ImKit.red),
        ),
        Text(e ? 'To replace them, reverse the existing documents in GL Transaction first.' : 'ถ้าต้องการแทนที่ ให้ถอยรายการเอกสารเดิมที่หน้าธุรกรรมบัญชีแยกประเภทก่อน',
            style: const TextStyle(fontSize: 12.5)),
        const SizedBox(height: 4),
        for (final x in _existingOpening.take(10))
          Text('${x['doc_no'] ?? ''}   ${x['doc_date'] ?? ''}   ${x['period_name'] ?? ''}   ${e ? 'Dr' : 'เดบิต'} ${_amt.format(_n(x['total_debit_lc']))}',
              style: const TextStyle(fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()])),
        if (_existingOpening.length > 10) Text(e ? '… and ${_existingOpening.length - 10} more' : '… และอีก ${_existingOpening.length - 10} เอกสาร', style: const TextStyle(fontSize: 12)),
      ]),
      ImKit.redSoft,
      const Color(0xFFF3C0BB),
    );
  }

  Widget _docsCard() {
    final e = _isEnglish;
    final byRef = <String, List<Map<String, dynamic>>>{};
    for (final d in _details) {
      byRef.putIfAbsent('${d['header_ref']}', () => []).add(d);
    }
    final rows = <List<Widget>>[];
    final taps = <VoidCallback?>[];
    final colors = <Color?>[];
    for (final h in _headers) {
      final ref = '${h['header_ref']}';
      final open = _open.contains(ref);
      final lines = byRef[ref] ?? const [];
      final dr = _n(h['total_debit_fc']), cr = _n(h['total_credit_fc']);
      final bal = (dr - cr).abs() < 0.005;
      rows.add([
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(open ? Icons.expand_more : Icons.chevron_right, size: 18, color: ImKit.ink3),
          Flexible(child: Text('$ref${h['doc_no'] != null ? ' · ${h['doc_no']}' : ''}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
          const SizedBox(width: 6),
          Text(e ? '${lines.length} lines' : '${lines.length} บรรทัด', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        kCell('${h['doc_date'] ?? ''}${h['branch_code'] != null ? ' · ${h['branch_code']}' : ''}'),
        kCell('${h['period_name'] ?? ''}${h['currency_code'] != null ? ' · ${h['currency_code']}' : ''}'),
        kCell(_amt.format(dr), mono: true, bold: true),
        kCell(_amt.format(cr), mono: true, bold: true),
        ImKit.chip(bal ? (e ? 'Balanced' : 'สมดุล') : (e ? 'Unbalanced' : 'ไม่สมดุล'), bal ? ImKit.okSoft : ImKit.redSoft, bal ? ImKit.ok : ImKit.red),
      ]);
      taps.add(() => setState(() => open ? _open.remove(ref) : _open.add(ref)));
      colors.add(const Color(0xFFF3F5F6));
      if (open) {
        for (final d in lines.take(300)) {
          final pl = d['account_type'] == 'REVENUE' || d['account_type'] == 'EXPENSE';
          rows.add([
            Padding(
              padding: const EdgeInsets.only(left: 22),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('${d['account_code'] ?? ''}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk)),
                const SizedBox(width: 6),
                Flexible(child: Text(_accName(d), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                if (pl) ...[const SizedBox(width: 6), ImKit.chip(accountTypeLabel('${d['account_type']}', e), ImKit.redSoft, ImKit.red)],
              ]),
            ),
            kCell('${d['branch_code'] ?? ''}'),
            kCell(_dimText(d), color: ImKit.ink2),
            kCell(_n(d['debit_fc']) == 0 ? '' : _amt.format(_n(d['debit_fc'])), mono: true),
            kCell(_n(d['credit_fc']) == 0 ? '' : _amt.format(_n(d['credit_fc'])), mono: true),
            kCell('${d['description'] ?? ''}', color: ImKit.ink3),
          ]);
          taps.add(null);
          colors.add(null);
        }
        if (lines.length > 300) {
          rows.add([kCell(e ? '… ${lines.length - 300} more lines' : '… อีก ${lines.length - 300} บรรทัด', color: ImKit.ink3), kCell(''), kCell(''), kCell(''), kCell(''), kCell('')]);
          taps.add(null);
          colors.add(null);
        }
      }
    }
    rows.add([
      kCell(e ? 'Total ${_headers.length} documents' : 'รวม ${_headers.length} เอกสาร', bold: true),
      kCell(''),
      kCell(e ? 'base currency' : 'สกุลเงินหลัก', color: ImKit.ink3),
      kCell(_amt.format(_drLc), mono: true, bold: true),
      kCell(_amt.format(_crLc), mono: true, bold: true),
      kCell(''),
    ]);
    taps.add(null);
    colors.add(const Color(0xFFF6F8FA));
    return kCard(
      title: e ? 'Documents to import' : 'เอกสารที่จะนำเข้า',
      count: e ? 'Click a document to see its lines' : 'คลิกเอกสารเพื่อดูบรรทัด',
      trailing: _headers.isEmpty
          ? null
          : kGhost(_open.length == _headers.length ? (e ? 'Collapse all' : 'ย่อทั้งหมด') : (e ? 'Expand all' : 'ขยายทั้งหมด'), Icons.unfold_more, () {
              setState(() => _open.length == _headers.length ? _open.clear() : _open.addAll(_headers.map((h) => '${h['header_ref']}')));
            }),
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Reference / account' : 'อ้างอิง / บัญชี', 6),
        KCol(e ? 'Date / branch' : 'วันที่ / สาขา', 3),
        KCol(e ? 'Period / dimensions' : 'งวด / มิติ', 3),
        KCol(e ? 'Debit' : 'เดบิต', 3, num: true),
        KCol(e ? 'Credit' : 'เครดิต', 3, num: true),
        KCol('', 2),
      ], rows, onTap: taps, rowColors: colors, minWidth: 900, empty: e ? 'No valid documents' : 'ไม่มีเอกสารที่ถูกต้อง'),
    );
  }

  Widget _errorsCard() {
    final e = _isEnglish;
    final rows = [
      for (final x in _errors)
        for (final err in (x['errors'] as List? ?? const [])) (x, err as Map),
    ];
    return kCard(
      title: e ? 'Invalid rows' : 'ข้อมูลผิด',
      count: e ? 'Fix them in the file, then validate again' : 'แก้ในไฟล์แล้วกดตรวจสอบอีกครั้ง',
      trailing: rows.isEmpty ? null : kGhost(e ? 'Export to Excel' : 'ส่งออกเป็น Excel', Icons.download, _errorsExcel),
      padding: EdgeInsets.zero,
      child: kTable([
        const KCol('Sheet', 2),
        KCol(e ? 'Row' : 'แถว', 1, num: true),
        KCol(e ? 'Reference' : 'อ้างอิง', 2),
        KCol(e ? 'Column' : 'คอลัมน์', 3),
        KCol(e ? 'Error' : 'ข้อผิดพลาด', 8),
      ], [
        for (final x in rows.take(500))
          [
            kCell('${x.$1['sheet'] ?? ''}'),
            kCell('${x.$1['row'] ?? ''}', mono: true),
            kCell('${x.$1['ref'] ?? ''}', bold: true),
            ImKit.chip('${x.$2['column'] ?? ''}', ImKit.redSoft, ImKit.red),
            kCell('${x.$2['message'] ?? ''}'),
          ],
      ], minWidth: 760, empty: e ? 'No invalid rows' : 'ไม่มีข้อมูลผิด'),
    );
  }

  /// สรุปตามประเภทบัญชี (ยอดสกุลเงินหลัก = ยอดในไฟล์ × อัตราแลกเปลี่ยนของเอกสาร)
  Widget _typeCard() {
    final e = _isEnglish;
    final sum = <String, (double, double, int)>{};
    for (final d in _details) {
      final t = '${d['account_type'] ?? ''}';
      final r = _rate('${d['header_ref']}');
      final cur = sum[t] ?? (0.0, 0.0, 0);
      sum[t] = (cur.$1 + _n(d['debit_fc']) * r, cur.$2 + _n(d['credit_fc']) * r, cur.$3 + 1);
    }
    const order = ['ASSET', 'LIABILITY', 'EQUITY', 'REVENUE', 'EXPENSE'];
    final keys = sum.keys.toList()..sort((a, b) => (order.indexOf(a) < 0 ? 9 : order.indexOf(a)).compareTo(order.indexOf(b) < 0 ? 9 : order.indexOf(b)));
    return kCard(
      title: e ? 'Summary by account type' : 'สรุปตามประเภทบัญชี',
      count: e ? 'Base currency' : 'สกุลเงินหลัก',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Account type' : 'ประเภทบัญชี', 4),
        KCol(e ? 'Lines' : 'บรรทัด', 2, num: true),
        KCol(e ? 'Debit' : 'เดบิต', 3, num: true),
        KCol(e ? 'Credit' : 'เครดิต', 3, num: true),
        KCol(e ? 'Net (Dr − Cr)' : 'สุทธิ (เดบิต − เครดิต)', 3, num: true),
      ], [
        for (final k in keys)
          [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text(k.isEmpty ? '-' : accountTypeLabel(k, e), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              if (k == 'REVENUE' || k == 'EXPENSE') ...[const SizedBox(width: 6), ImKit.chip(e ? 'check' : 'ตรวจสอบ', ImKit.redSoft, ImKit.red)],
            ]),
            kCell('${sum[k]!.$3}', mono: true),
            kCell(_amt.format(sum[k]!.$1), mono: true),
            kCell(_amt.format(sum[k]!.$2), mono: true),
            kCell(_amt.format(sum[k]!.$1 - sum[k]!.$2), mono: true, bold: true),
          ],
      ], minWidth: 640, empty: e ? 'No lines' : 'ไม่มีบรรทัด'),
    );
  }

  Widget _confirmCard() {
    final e = _isEnglish;
    return _box(
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
        Text(
          e
              ? 'Import ${_headers.length} opening balance documents (${_details.length} lines) and post them now?'
              : 'นำเข้ายอดยกมา ${_headers.length} เอกสาร (${_details.length} บรรทัด) และผ่านรายการทันที ใช่หรือไม่?',
          style: const TextStyle(color: ImKit.amber, fontWeight: FontWeight.w600),
        ),
        if (_existingOpening.isNotEmpty)
          Text(e ? 'Existing opening balances will be added to, not replaced.' : 'ยอดจะเพิ่มจากยอดยกมาเดิม ไม่ใช่แทนที่', style: const TextStyle(color: ImKit.red, fontWeight: FontWeight.w600)),
        TextButton(onPressed: _importing ? null : () => setState(() => _confirming = false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
        ElevatedButton(
          onPressed: _importing ? null : _import,
          style: ElevatedButton.styleFrom(backgroundColor: ImKit.ok, foregroundColor: Colors.white),
          child: Text(_importing ? (e ? 'Importing...' : 'กำลังนำเข้า...') : (e ? 'Confirm import' : 'ยืนยันนำเข้า')),
        ),
      ]),
      ImKit.goldSoft,
      const Color(0xFFF1D58F),
    );
  }

  Widget _resultCard() {
    final e = _isEnglish;
    final r = _result!;
    final errs = (r['errors'] as List? ?? const []);
    return _box(
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          e
              ? 'Imported ${r['imported'] ?? 0} documents${(r['skipped'] ?? 0) > 0 ? ' · skipped ${r['skipped']}' : ''}${errs.isEmpty ? '' : ' · ${errs.length} errors'}'
              : 'นำเข้าแล้ว ${r['imported'] ?? 0} เอกสาร${(r['skipped'] ?? 0) > 0 ? ' · ข้าม ${r['skipped']} เอกสาร' : ''}${errs.isEmpty ? '' : ' · ผิดพลาด ${errs.length} เอกสาร'}',
          style: TextStyle(fontWeight: FontWeight.w600, color: errs.isEmpty ? ImKit.ok : ImKit.amber),
        ),
        for (final x in errs.take(20)) Text('${(x as Map)['header_ref'] ?? ''} ${x['doc_no'] ?? ''}: ${x['message']}', style: const TextStyle(fontSize: 12, color: ImKit.red)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          kGhost(e ? 'Open Trial Balance' : 'ไปหน้างบทดลอง', Icons.open_in_new, () => ImKit.openMenu(context, 'TrialBalanceReportScreen', 'งบทดลอง', 'Trial Balance', e)),
          kGhost(e ? 'Import another file' : 'นำเข้าไฟล์อื่น', Icons.restart_alt, _reset),
        ]),
      ]),
      errs.isEmpty ? ImKit.okSoft : ImKit.goldSoft,
      errs.isEmpty ? const Color(0xFFBFE0C9) : const Color(0xFFF1D58F),
    );
  }

  @override
  Widget build(BuildContext context) {
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    final e = _isEnglish;
    final canCreate = MenuScope.of(context)?.canCreate ?? true;
    final canImport = _validated && _errorHeaders == 0 && _headers.isNotEmpty && _result == null && canCreate;
    final step = _result != null ? 4 : (_validated ? (canImport ? 3 : 2) : (_file != null ? 1 : 0));
    String lbl(Map<String, dynamic> x) => '${(e ? (x['label_en'] ?? x['label']) : x['label']) ?? ''}';
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 290,
      barActions: [
        IconButton(icon: const Icon(Icons.restart_alt), tooltip: e ? 'Start over' : 'เริ่มใหม่', onPressed: _importing ? null : _reset),
      ],
      list: ImportTemplatePanel(
        isEnglish: e,
        note: e
            ? 'Two sheets: "header" (one row = one document) and "detail" (its lines), linked by header_ref. Each document must balance.'
            : 'มี 2 sheet: "header" (1 แถว = 1 เอกสาร) และ "detail" (บรรทัดของเอกสาร) เชื่อมกันด้วย header_ref แต่ละเอกสารต้องเดบิต = เครดิต',
        sheets: [
          ImportTemplateSheet('sheet "header"', _headerColumns),
          ImportTemplateSheet('sheet "detail"', _detailColumns),
        ],
        refs: [
          ImportRefGroup(e ? 'Branch (branch_code)' : 'สาขา (branch_code)', [for (final b in _branches) ('${b['code']}', lbl(b))]),
          ImportRefGroup(e ? 'Currency (currency_code)' : 'สกุลเงิน (currency_code)', [for (final c in _currencies) ('${c['code']}', lbl(c))]),
          for (final dt in _dimensionTypes)
            ImportRefGroup('${lbl(dt)} (dim_${dt['type_code']})', [for (final v in (dt['values'] as List? ?? const [])) ('${v['code']}', lbl(Map<String, dynamic>.from(v as Map)))]),
        ],
        onDownload: _downloadTemplate,
      ),
      detail: kPage(
        header: kHeaderBar(
          title: e ? 'Opening balances from file' : 'ยอดยกมาจากไฟล์',
          badges: [
            if (_file != null)
              Text('${_file!.name}${_checkedAt == null ? '' : ' · ${e ? 'checked' : 'ตรวจแล้ว'} ${DateFormat('dd/MM/yyyy HH:mm').format(_checkedAt!)}'}',
                  style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
          acts: [
            if (canImport)
              DocBarAction(e ? 'Import ${_headers.length} documents' : 'นำเข้ายอดยกมา ${_headers.length} เอกสาร', () => setState(() => _confirming = true),
                  fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
          ],
          busy: _importing,
        ),
        top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ImportSteps(isEnglish: e, current: step, subs: [
            _file?.name ?? 'xlsx / xls / csv',
            _validated ? (e ? '$_totalDetailRows rows · $_totalHeaders documents' : '$_totalDetailRows แถว · $_totalHeaders เอกสาร') : (e ? 'check every row' : 'ตรวจทุกแถว'),
            _validated ? (_errorHeaders == 0 ? (e ? 'ready to import' : 'พร้อมนำเข้า') : (e ? '$_errorHeaders invalid documents' : 'เอกสารผิด $_errorHeaders')) : '',
            _result != null ? (e ? 'done' : 'เสร็จแล้ว') : (e ? 'posted immediately' : 'ผ่านรายการทันที'),
          ]),
          const SizedBox(height: 12),
          ImportFileCard(isEnglish: e, fileName: _file?.name, validating: _validating, validated: _validated, onPick: _pick, onValidate: _validate),
          if (_validated && _existingOpening.isNotEmpty && _result == null) ...[const SizedBox(height: 12), _existingWarn()],
          if (_confirming) ...[const SizedBox(height: 12), _confirmCard()],
          if (_result != null) ...[const SizedBox(height: 12), _resultCard()],
          if (_validated) ...[const SizedBox(height: 12), kKpis(_kpis())],
          if (_validated && _errorHeaders > 0 && _result == null) ...[
            const SizedBox(height: 8),
            kNote(e ? 'Import is available when every document is valid.' : 'นำเข้าได้เมื่อทุกเอกสารถูกต้อง', color: ImKit.red),
          ],
        ]),
        sections: !_validated
            ? const []
            : [
                (0, '', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ImportPills(
                    labels: [
                      '${e ? 'Documents' : 'เอกสาร'} ${_headers.length}',
                      '${e ? 'Invalid' : 'ข้อมูลผิด'} ${_errors.length}',
                      e ? 'By account type' : 'สรุปตามประเภทบัญชี',
                    ],
                    selected: _tab,
                    warn: {if (_errors.isNotEmpty) 1},
                    onChanged: (i) => setState(() => _tab = i),
                  ),
                  const SizedBox(height: 10),
                  switch (_tab) {
                    0 => _docsCard(),
                    1 => _errorsCard(),
                    _ => _typeCard(),
                  },
                ])),
              ],
      ),
    );
  }
}
