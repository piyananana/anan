// lib/gl/screens/gl_account_import_screen.dart — นำเข้าข้อมูลผังบัญชี บนชุดนำเข้ากลาง (user 2026-12-01, project_gl_rest_screens_mock)
//   ซ้าย = คอลัมน์ในเทมเพลต + รหัสอ้างอิง; ขวา = แถบ 4 ขั้น, ไฟล์, ตัวเลขสรุป, แท็บ ข้อมูลผิด/พร้อมนำเข้า (ต้นไม้)/มีอยู่แล้ว
//   รหัสที่มีในระบบแล้วแจ้งตั้งแต่ขั้นตรวจ (ตอนนำเข้าระบบข้าม ไม่เขียนทับ); ส่งออกข้อผิดพลาดเป็น Excel; ปุ่มนำเข้าที่แถบหัว ยืนยันในหน้า
//   นำเข้าได้เมื่อไม่มีแถวผิด (เหมือนเดิม — กันบัญชีลูกขาดบัญชีแม่)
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

class AccountImportScreen extends StatefulWidget {
  final VoidCallback onFieldsChanged;

  const AccountImportScreen({super.key, required this.onFieldsChanged});

  @override
  State<AccountImportScreen> createState() => _AccountImportScreenState();
}

class _AccountImportScreenState extends State<AccountImportScreen> with ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  ImportFile? _file;
  List<Map<String, dynamic>> _templateColumns = [];
  List<Map<String, dynamic>> _accountTypes = [];
  List<Map<String, dynamic>> _dimensionTypes = [];
  Company? _company;
  String _userName = '';

  bool _validated = false;
  DateTime? _checkedAt;
  int _totalRows = 0;
  List<Map<String, dynamic>> _errors = [];
  List<Map<String, dynamic>> _data = [];
  Map<String, dynamic>? _result; // ผลการนำเข้า
  int _tab = 0;
  bool _confirming = false;
  bool _validating = false;
  bool _importing = false;

  List<Map<String, dynamic>> get _newRows => _data.where((r) => r['exists'] != true).toList();
  List<Map<String, dynamic>> get _existRows => _data.where((r) => r['exists'] == true).toList();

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
      final r = await http.get(Uri.parse('${AppConfig.apiGl}/gl_account/import/template'), headers: h);
      if (r.statusCode == 200 && mounted) {
        final d = jsonDecode(r.body) as Map<String, dynamic>;
        setState(() {
          _templateColumns = List<Map<String, dynamic>>.from((d['sheet'] as Map<String, dynamic>?)?['columns'] ?? []);
          _accountTypes = List<Map<String, dynamic>>.from(d['accountTypes'] ?? []);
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

  void _reset() => setState(() {
        _file = null;
        _validated = false;
        _checkedAt = null;
        _totalRows = 0;
        _errors = [];
        _data = [];
        _result = null;
        _confirming = false;
        _tab = 0;
      });

  Future<void> _pick() async {
    final f = await importPickFile();
    if (f == null) return;
    setState(() {
      _file = f;
      _validated = false;
      _errors = [];
      _data = [];
      _result = null;
      _confirming = false;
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
      final req = http.MultipartRequest('POST', Uri.parse('${AppConfig.apiGl}/gl_account/import/validate'))
        ..headers.addAll(h)
        ..files.add(http.MultipartFile.fromBytes('file', f.bytes, filename: f.name, contentType: MediaType.parse(f.mime)));
      final res = await http.Response.fromStream(await req.send());
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body) as Map<String, dynamic>;
        setState(() {
          _validated = true;
          _checkedAt = DateTime.now();
          _totalRows = (d['totalRows'] as num? ?? 0).toInt();
          _errors = List<Map<String, dynamic>>.from(d['errors'] ?? []);
          _data = List<Map<String, dynamic>>.from(d['data'] ?? []);
          _tab = _errors.isNotEmpty ? 0 : 1;
        });
      } else {
        _snack(jsonDecode(res.body)['message'] ?? (e ? 'An error occurred' : 'เกิดข้อผิดพลาด'), err: true);
      }
    } catch (ex) {
      _snack(e ? 'An error occurred: $ex' : 'เกิดข้อผิดพลาด: $ex', err: true);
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
      final res = await http.post(Uri.parse('${AppConfig.apiGl}/gl_account/import/confirm'), headers: h, body: jsonEncode({'rows': _data}));
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body) as Map<String, dynamic>;
        setState(() {
          _result = d;
          _confirming = false;
        });
        widget.onFieldsChanged();
      } else {
        String msg = e ? 'An error occurred (${res.statusCode})' : 'เกิดข้อผิดพลาด (${res.statusCode})';
        try {
          msg = jsonDecode(res.body)['message'] ?? msg;
        } catch (_) {}
        _snack(msg, err: true);
      }
    } catch (ex) {
      _snack(e ? 'An error occurred: $ex' : 'เกิดข้อผิดพลาด: $ex', err: true);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _downloadTemplate() async {
    final e = _isEnglish;
    try {
      final h = await AuthService().getAuthHeader();
      final r = await http.get(Uri.parse('${AppConfig.apiGl}/gl_account/import/template/download?lang=${e ? 'en' : 'th'}'), headers: h);
      if (r.statusCode == 200) {
        await downloadFile(r.bodyBytes, 'gl_account_template.xlsx');
      } else {
        _snack(e ? 'Failed to download template (${r.statusCode})' : 'ดาวน์โหลดเทมเพลตไม่สำเร็จ (${r.statusCode})', err: true);
      }
    } catch (ex) {
      _snack(e ? 'An error occurred: $ex' : 'เกิดข้อผิดพลาด: $ex', err: true);
    }
  }

  Future<void> _errorsExcel() => importErrorsExcel(
        isEnglish: _isEnglish,
        company: _company?.displayName(_isEnglish) ?? '',
        userName: _userName,
        titleTh: 'นำเข้าผังบัญชี',
        titleEn: 'ChartOfAccountsImport',
        fileName: _file?.name ?? '',
        rows: [
          for (final x in _errors)
            for (final err in (x['errors'] as List? ?? const [])) ('', '${x['row']}', '${x['accountCode'] ?? ''}', '${err['column'] ?? ''}', '${err['message'] ?? ''}'),
        ],
      );

  // ── ตัวช่วยแสดงผล ──
  String _name(Map<String, dynamic> r) {
    final th = r['account_name_thai']?.toString() ?? '';
    final en = r['account_name_eng']?.toString() ?? '';
    return _isEnglish && en.trim().isNotEmpty ? en : th;
  }

  /// เรียงเป็นต้นไม้ตามรหัสบัญชีแม่ในไฟล์ (บัญชีแม่ที่อยู่ในระบบแล้ว = ราก)
  List<(Map<String, dynamic>, int)> _tree(List<Map<String, dynamic>> rows) {
    final byCode = {for (final r in rows) '${r['account_code']}': r};
    final kids = <String, List<Map<String, dynamic>>>{};
    final roots = <Map<String, dynamic>>[];
    for (final r in rows) {
      final p = r['parent_account_code']?.toString();
      if (p != null && p.isNotEmpty && byCode.containsKey(p) && p != r['account_code']) {
        kids.putIfAbsent(p, () => []).add(r);
      } else {
        roots.add(r);
      }
    }
    int cmp(Map<String, dynamic> a, Map<String, dynamic> b) => '${a['account_code']}'.compareTo('${b['account_code']}');
    roots.sort(cmp);
    final out = <(Map<String, dynamic>, int)>[];
    final seen = <String>{};
    void walk(Map<String, dynamic> r, int lv) {
      if (!seen.add('${r['account_code']}')) return;
      out.add((r, lv));
      for (final k in (kids['${r['account_code']}'] ?? <Map<String, dynamic>>[])..sort(cmp)) {
        walk(k, lv + 1);
      }
    }

    for (final r in roots) {
      walk(r, 0);
    }
    return out;
  }

  int get _maxLevel => _tree(_data).fold(0, (m, x) => x.$2 > m ? x.$2 : m) + 1;

  List<ImKpi> _kpis() {
    final e = _isEnglish;
    final headers = _data.where((r) => r['is_normal_account'] == false).length;
    return [
      ImKpi(e ? 'Rows in file' : 'แถวในไฟล์', '$_totalRows',
          e ? 'headers $headers · posting ${_data.length - headers}' : 'หัวบัญชี $headers · ลงรายการ ${_data.length - headers}'),
      ImKpi(e ? 'Ready to import' : 'พร้อมนำเข้า', '${_newRows.length}', e ? 'new accounts' : 'บัญชีใหม่', onTap: () => setState(() => _tab = 1)),
      ImKpi(e ? 'Invalid rows' : 'ข้อมูลผิด', '${_errors.length}', _errors.isEmpty ? (e ? 'every row is valid' : 'ทุกแถวถูกต้อง') : (e ? 'fix them in the file' : 'ต้องแก้ในไฟล์'),
          warn: _errors.isNotEmpty, onTap: () => setState(() => _tab = 0)),
      ImKpi(e ? 'Codes already exist' : 'รหัสมีอยู่แล้ว', '${_existRows.length}', e ? 'skipped, not overwritten' : 'ระบบจะข้าม ไม่เขียนทับ',
          onTap: () => setState(() => _tab = 2)),
      ImKpi(e ? 'Deepest level' : 'ระดับลึกสุด', _data.isEmpty ? '-' : '$_maxLevel', e ? 'from parent account codes' : 'จากรหัสบัญชีแม่'),
    ];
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
        KCol(e ? 'Row' : 'แถว', 1, num: true),
        KCol(e ? 'Account code' : 'รหัสบัญชี', 2),
        KCol(e ? 'Column' : 'คอลัมน์', 3),
        KCol(e ? 'Error' : 'ข้อผิดพลาด', 8),
      ], [
        for (final x in rows.take(500))
          [
            kCell('${x.$1['row']}', mono: true),
            kCell('${x.$1['accountCode'] ?? ''}', bold: true),
            ImKit.chip('${x.$2['column'] ?? ''}', ImKit.redSoft, ImKit.red),
            kCell('${x.$2['message'] ?? ''}'),
          ],
      ], minWidth: 720, empty: e ? 'No invalid rows' : 'ไม่มีข้อมูลผิด'),
    );
  }

  Widget _rowsCard(List<Map<String, dynamic>> rows, {required bool tree, required String title, String? note}) {
    final e = _isEnglish;
    final items = tree ? _tree(rows) : [for (final r in rows) (r, 0)];
    final shown = items.take(500).toList();
    Widget code((Map<String, dynamic>, int) x) {
      final r = x.$1;
      final header = r['is_normal_account'] == false;
      final ctrl = r['is_control_account'] == true;
      final (lt, bg, fg) = header ? ('H', ImKit.blueSoft, ImKit.blue) : (ctrl ? ('K', ImKit.purSoft, ImKit.pur) : ('P', ImKit.okSoft, ImKit.ok));
      return Padding(
        padding: EdgeInsets.only(left: x.$2 * 16.0),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 18, height: 18, alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(5)),
            child: Text(lt, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: fg)),
          ),
          const SizedBox(width: 6),
          Flexible(child: Text('${r['account_code']}', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk))),
        ]),
      );
    }

    return kCard(
      title: title,
      count: note ?? (items.length > shown.length ? (e ? 'showing 500 of ${items.length}' : 'แสดง 500 จาก ${items.length}') : null),
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Account code' : 'รหัสบัญชี', 4),
        KCol(e ? 'Account name' : 'ชื่อบัญชี', 6),
        KCol(e ? 'Parent' : 'บัญชีแม่', 2),
        KCol(e ? 'Type' : 'ประเภท', 2),
        KCol(e ? 'Balance' : 'ยอดดุล', 1),
        KCol(e ? 'Currency' : 'สกุลเงิน', 1),
        KCol(e ? 'Required dims' : 'มิติบังคับ', 2),
      ], [
        for (final x in shown)
          [
            code(x),
            kCell(_name(x.$1), bold: x.$1['is_normal_account'] == false),
            kCell('${x.$1['parent_account_code'] ?? ''}', color: ImKit.ink2),
            kCell(accountTypeLabel('${x.$1['account_type'] ?? ''}', e)),
            kCell('${x.$1['normal_balance'] ?? ''}'),
            kCell('${x.$1['currency_code'] ?? ''}'),
            kCell([for (final d in (x.$1['dim_rules'] as List? ?? const [])) '${(d as Map)['type_code']}'].join(', ')),
          ],
      ], minWidth: 900, empty: e ? 'Nothing here' : 'ไม่มีรายการ'),
    );
  }

  Widget _confirmCard() {
    final e = _isEnglish;
    final n = _newRows.length;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: ImKit.goldSoft, border: Border.all(color: const Color(0xFFF1D58F)), borderRadius: BorderRadius.circular(9)),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
        Text(
          e
              ? 'Import $n new accounts${_existRows.isNotEmpty ? ' (${_existRows.length} existing codes will be skipped)' : ''}?'
              : 'นำเข้าบัญชีใหม่ $n บัญชี${_existRows.isNotEmpty ? ' (ข้ามรหัสที่มีอยู่แล้ว ${_existRows.length} บัญชี)' : ''} ใช่หรือไม่?',
          style: const TextStyle(color: ImKit.amber, fontWeight: FontWeight.w600),
        ),
        TextButton(onPressed: _importing ? null : () => setState(() => _confirming = false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
        ElevatedButton(
          onPressed: _importing ? null : _import,
          style: ElevatedButton.styleFrom(backgroundColor: ImKit.ok, foregroundColor: Colors.white),
          child: Text(_importing ? (e ? 'Importing...' : 'กำลังนำเข้า...') : (e ? 'Confirm import' : 'ยืนยันนำเข้า')),
        ),
      ]),
    );
  }

  Widget _resultCard() {
    final e = _isEnglish;
    final r = _result!;
    final errs = (r['errors'] as List? ?? const []);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: errs.isEmpty ? ImKit.okSoft : ImKit.goldSoft,
          border: Border.all(color: errs.isEmpty ? const Color(0xFFBFE0C9) : const Color(0xFFF1D58F)),
          borderRadius: BorderRadius.circular(9)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          e
              ? 'Imported ${r['imported'] ?? 0} accounts · skipped ${r['skipped'] ?? 0} existing codes${errs.isEmpty ? '' : ' · ${errs.length} errors'}'
              : 'นำเข้าแล้ว ${r['imported'] ?? 0} บัญชี · ข้ามรหัสที่มีอยู่แล้ว ${r['skipped'] ?? 0} บัญชี${errs.isEmpty ? '' : ' · ผิดพลาด ${errs.length} บัญชี'}',
          style: TextStyle(fontWeight: FontWeight.w600, color: errs.isEmpty ? ImKit.ok : ImKit.amber),
        ),
        for (final x in errs.take(20)) Text('${(x as Map)['account_code']}: ${x['message']}', style: const TextStyle(fontSize: 12, color: ImKit.red)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          kGhost(e ? 'Open Chart of Accounts' : 'ไปหน้าผังบัญชี', Icons.open_in_new, () => ImKit.openMenu(context, 'AccountScreen', 'ผังบัญชี', 'Chart of Accounts', e)),
          kGhost(e ? 'Import another file' : 'นำเข้าไฟล์อื่น', Icons.restart_alt, _reset),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    final e = _isEnglish;
    final canCreate = MenuScope.of(context)?.canCreate ?? true;
    final canImport = _validated && _errors.isEmpty && _newRows.isNotEmpty && _result == null && canCreate;
    final step = _result != null ? 4 : (_validated ? (canImport ? 3 : 2) : (_file != null ? 1 : 0));
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 290,
      barActions: [
        IconButton(icon: const Icon(Icons.restart_alt), tooltip: e ? 'Start over' : 'เริ่มใหม่', onPressed: _importing ? null : _reset),
      ],
      list: ImportTemplatePanel(
        isEnglish: e,
        note: e ? 'One sheet "Chart of Accounts". Rows are matched to parents by parent_account_code.' : 'ไฟล์มี sheet "ผังบัญชี" 1 sheet เชื่อมบัญชีแม่ด้วย parent_account_code',
        sheets: [ImportTemplateSheet(e ? 'Template columns' : 'คอลัมน์ในเทมเพลต', _templateColumns)],
        refs: [
          ImportRefGroup(e ? 'Account type (account_type)' : 'ประเภทบัญชี (account_type)', [for (final a in _accountTypes) ('${a['code']}', '${a['label']}')]),
          ImportRefGroup(e ? 'Dimension code (dim_required_types)' : 'รหัสมิติ (dim_required_types)',
              [for (final d in _dimensionTypes) ('${d['type_code']}', '${d['name_thai'] ?? ''}')]),
        ],
        onDownload: _downloadTemplate,
      ),
      detail: kPage(
        header: kHeaderBar(
          title: e ? 'Chart of accounts from file' : 'ผังบัญชีจากไฟล์',
          badges: [
            if (_file != null)
              Text('${_file!.name}${_checkedAt == null ? '' : ' · ${e ? 'checked' : 'ตรวจแล้ว'} ${DateFormat('dd/MM/yyyy HH:mm').format(_checkedAt!)}'}',
                  style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
          acts: [
            if (canImport)
              DocBarAction(e ? 'Import ${_newRows.length} accounts' : 'นำเข้า ${_newRows.length} บัญชี', () => setState(() => _confirming = true),
                  fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
          ],
          busy: _importing,
        ),
        top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ImportSteps(isEnglish: e, current: step, subs: [
            _file?.name ?? (e ? 'xlsx / xls / csv' : 'xlsx / xls / csv'),
            _validated ? (e ? '$_totalRows rows' : '$_totalRows แถว') : (e ? 'check every row' : 'ตรวจทุกแถว'),
            _validated ? (_errors.isEmpty ? (e ? 'no errors' : 'ไม่มีข้อมูลผิด') : (e ? '${_errors.length} invalid rows' : 'ผิด ${_errors.length} แถว')) : '',
            _result != null ? (e ? 'done' : 'เสร็จแล้ว') : (e ? 'new codes only' : 'เฉพาะรหัสใหม่'),
          ]),
          const SizedBox(height: 12),
          ImportFileCard(isEnglish: e, fileName: _file?.name, validating: _validating, validated: _validated, onPick: _pick, onValidate: _validate),
          if (_confirming) ...[const SizedBox(height: 12), _confirmCard()],
          if (_result != null) ...[const SizedBox(height: 12), _resultCard()],
          if (_validated) ...[const SizedBox(height: 12), kKpis(_kpis())],
          if (_validated && _errors.isNotEmpty && _result == null) ...[
            const SizedBox(height: 8),
            kNote(e ? 'Import is available when every row is valid.' : 'นำเข้าได้เมื่อทุกแถวถูกต้อง', color: ImKit.red),
          ],
        ]),
        sections: !_validated
            ? const []
            : [
                (0, '', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ImportPills(
                    labels: [
                      '${e ? 'Invalid' : 'ข้อมูลผิด'} ${_errors.length}',
                      '${e ? 'Ready to import' : 'พร้อมนำเข้า'} ${_newRows.length}',
                      '${e ? 'Already exist' : 'มีอยู่แล้ว'} ${_existRows.length}',
                    ],
                    selected: _tab,
                    warn: {if (_errors.isNotEmpty) 0},
                    onChanged: (i) => setState(() => _tab = i),
                  ),
                  const SizedBox(height: 10),
                  switch (_tab) {
                    0 => _errorsCard(),
                    1 => _rowsCard(_newRows, tree: true, title: e ? 'Ready to import (as a tree)' : 'พร้อมนำเข้า (แสดงเป็นต้นไม้)'),
                    _ => _rowsCard(_existRows,
                        tree: false,
                        title: e ? 'Codes that already exist' : 'รหัสที่มีอยู่แล้ว',
                        note: e ? 'Skipped at import — existing accounts are not changed' : 'ตอนนำเข้าระบบจะข้าม ไม่แก้บัญชีเดิม'),
                  },
                ])),
              ],
      ),
    );
  }
}
