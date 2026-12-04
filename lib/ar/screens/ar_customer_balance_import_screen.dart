// lib/ar/screens/ar_customer_balance_import_screen.dart — นำเข้ายอดคงเหลือลูกหนี้ บนชุดนำเข้ากลาง (user 2026-12-02, project_ar_redesign_parts ส่วนที่ 3)
//   ซ้าย = คอลัมน์ในเทมเพลต + รหัสอ้างอิง (ประเภทเอกสาร สาขา สกุลเงิน พนักงานขาย); ขวา = แถบ 4 ขั้น, ไฟล์, ตัวเลขสรุป,
//   กระทบยอดกับ GL ต่อบัญชีลูกหนี้ (คำเตือน), แท็บ ข้อมูลผิด / พร้อมนำเข้า (จัดกลุ่มลูกค้า) / มีอยู่แล้ว (ข้าม)
//   ลงเฉพาะทะเบียนลูกหนี้ ไม่สร้างรายการบัญชี (ยอด GL มาจากหน้านำเข้ายอดบัญชียกมา) — นำเข้าได้เมื่อไม่มีแถวผิด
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
import '../widgets/ar_report_kit.dart';

class ArCustomerBalanceImportScreen extends StatefulWidget {
  final VoidCallback onFieldsChanged;

  const ArCustomerBalanceImportScreen({super.key, required this.onFieldsChanged});

  @override
  State<ArCustomerBalanceImportScreen> createState() => _ArCustomerBalanceImportScreenState();
}

class _ArCustomerBalanceImportScreenState extends State<ArCustomerBalanceImportScreen> with ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  ImportFile? _file;
  List<Map<String, dynamic>> _templateColumns = [];
  List<Map<String, dynamic>> _docTypes = [], _branches = [], _currencies = [], _salespersons = [];
  Company? _company;
  String _userName = '';

  bool _validated = false;
  DateTime? _checkedAt;
  int _totalRows = 0;
  List<Map<String, dynamic>> _errors = [];
  List<Map<String, dynamic>> _data = [];
  List<Map<String, dynamic>> _existing = [];
  List<Map<String, dynamic>> _reconcile = [];
  Map<String, dynamic>? _result;
  int _tab = 0;
  bool _confirming = false, _validating = false, _importing = false;
  final Set<String> _collapsed = {};

  @override
  void initState() {
    super.initState();
    _init();
  }

  List<Map<String, dynamic>> _list(dynamic v) => [for (final x in (v as List? ?? const [])) Map<String, dynamic>.from(x as Map)];

  Future<void> _init() async {
    final h = await AuthService().getAuthHeader();
    _userName = h['UserName'] ?? '';
    try {
      _company = await CompanyService().fetchCompany();
    } catch (_) {}
    try {
      final r = await http.get(Uri.parse('${AppConfig.apiAr}/ar_customer_balance/import/template'), headers: h);
      if (r.statusCode == 200 && mounted) {
        final d = jsonDecode(r.body) as Map<String, dynamic>;
        setState(() {
          _templateColumns = _list((d['sheet'] as Map?)?['columns']);
          _docTypes = _list(d['docTypes']);
          _branches = _list(d['branches']);
          _currencies = _list(d['currencies']);
          _salespersons = _list(d['salespersons']);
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
    _totalRows = 0;
    _errors = [];
    _data = [];
    _existing = [];
    _reconcile = [];
    _result = null;
    _confirming = false;
    _collapsed.clear();
  }

  void _reset() => setState(() {
        _file = null;
        _clearResult();
        _tab = 0;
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
      final req = http.MultipartRequest('POST', Uri.parse('${AppConfig.apiAr}/ar_customer_balance/import/validate'))
        ..headers.addAll(h)
        ..files.add(http.MultipartFile.fromBytes('file', f.bytes, filename: f.name, contentType: MediaType.parse(f.mime)));
      final res = await http.Response.fromStream(await req.send());
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body) as Map<String, dynamic>;
        setState(() {
          _validated = true;
          _checkedAt = DateTime.now();
          _totalRows = (d['totalRows'] as num? ?? 0).toInt();
          _errors = _list(d['errors']);
          _data = _list(d['data']);
          _existing = _list(d['existing']);
          _reconcile = _list(d['reconcile']);
          _collapsed.clear();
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
      final res = await http.post(Uri.parse('${AppConfig.apiAr}/ar_customer_balance/import/confirm'), headers: h, body: jsonEncode({'rows': _data}));
      if (res.statusCode == 200) {
        setState(() {
          _result = jsonDecode(res.body) as Map<String, dynamic>;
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
      final r = await http.get(Uri.parse('${AppConfig.apiAr}/ar_customer_balance/import/template/download?lang=${e ? 'en' : 'th'}'), headers: h);
      if (r.statusCode == 200) {
        await downloadFile(r.bodyBytes, 'ar_customer_balance_template.xlsx');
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
        titleTh: 'นำเข้ายอดคงเหลือลูกหนี้',
        titleEn: 'ARBalanceImport',
        fileName: _file?.name ?? '',
        rows: [
          for (final x in _errors)
            for (final err in (x['errors'] as List? ?? const [])) ('', '${x['row']}', '${x['customerCode'] ?? ''}', '${err['column'] ?? ''}', '${err['message'] ?? ''}'),
        ],
      );

  // ── ตัวช่วยแสดงผล ──
  String _cust(Map<String, dynamic> r) {
    final en = '${r['customer_name_en'] ?? ''}'.trim();
    return _isEnglish && en.isNotEmpty ? en : '${r['customer_name_th'] ?? ''}';
  }

  double _lc(Map<String, dynamic> r) => ((arNum(r['amount']) * (arNum(r['exchange_rate']) == 0 ? 1 : arNum(r['exchange_rate']))) * 100).round() / 100;
  bool _overdue(Map<String, dynamic> r) {
    final d = DateTime.tryParse('${r['due_date'] ?? ''}');
    final t = DateTime.now();
    return d != null && d.isBefore(DateTime(t.year, t.month, t.day));
  }

  List<ImKpi> _kpis() {
    final e = _isEnglish;
    final custs = {for (final r in _data) r['customer_code']}.length;
    final byCur = <String, int>{};
    for (final r in _data) {
      byCur.update('${r['currency_code'] ?? ''}', (v) => v + 1, ifAbsent: () => 1);
    }
    final total = _data.fold(0.0, (s, r) => s + _lc(r));
    final od = _data.where(_overdue).toList();
    return [
      ImKpi(e ? 'Documents / customers' : 'เอกสาร / ลูกค้า', '${_data.length} / $custs', byCur.entries.map((x) => '${x.key} ${x.value}').join(' · '),
          onTap: () => setState(() => _tab = 1)),
      ImKpi(e ? 'Total balance' : 'ยอดคงเหลือรวม', arMoney.format(total), e ? 'base currency' : 'สกุลเงินหลัก'),
      ImKpi(e ? 'Already overdue' : 'เกินกำหนดแล้ว', arMoney.format(od.fold(0.0, (s, r) => s + _lc(r))),
          e ? '${od.length} documents as of today' : '${od.length} เอกสาร ณ วันนี้'),
      ImKpi(e ? 'Invalid rows' : 'ข้อมูลผิด', '${_errors.length}', _errors.isEmpty ? (e ? 'every row is valid' : 'ทุกแถวถูกต้อง') : (e ? 'fix them in the file' : 'ต้องแก้ในไฟล์'),
          warn: _errors.isNotEmpty, onTap: () => setState(() => _tab = 0)),
      ImKpi(e ? 'Doc nos. already exist' : 'เลขที่มีอยู่แล้ว', '${_existing.length}', e ? 'skipped, no duplicates' : 'ระบบจะข้าม ไม่ซ้ำ', onTap: () => setState(() => _tab = 2)),
    ];
  }

  Widget _reconcileCard() {
    final e = _isEnglish;
    String m(dynamic v) {
      final x = arNum(v);
      return x < 0 ? '(${arMoney.format(-x)})' : arMoney.format(x);
    }

    return kCard(
      title: e ? 'Reconcile with GL by AR account' : 'กระทบยอดกับ GL ต่อบัญชีลูกหนี้',
      count: e ? 'AR register after import vs the GL balance this fiscal year — a warning only' : 'ทะเบียนลูกหนี้หลังนำเข้า เทียบยอดใน GL ปีบัญชีนี้ — เป็นคำเตือน ไม่บังคับ',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'AR account' : 'บัญชีลูกหนี้', 5),
        KCol(e ? 'In register' : 'ในทะเบียนแล้ว', 3, num: true),
        KCol(e ? 'From this file' : 'จากไฟล์นี้', 3, num: true),
        KCol(e ? 'After import' : 'รวมหลังนำเข้า', 3, num: true),
        KCol(e ? 'GL balance' : 'ยอดใน GL', 3, num: true),
        KCol(e ? 'Difference' : 'ผลต่าง', 3, num: true),
      ], [
        for (final r in _reconcile)
          () {
            final diff = arNum(r['diff']);
            final ok = diff.abs() < 0.005;
            final name = e && '${r['account_name_eng'] ?? ''}'.trim().isNotEmpty ? r['account_name_eng'] : r['account_name_thai'];
            return [
              kCell('${r['account_code']}  $name', bold: true),
              kCell(m(r['existing_lc']), mono: true),
              kCell(m(r['file_lc']), mono: true),
              kCell(m(r['after_lc']), mono: true, bold: true),
              kCell(m(r['gl_lc']), mono: true),
              kCell(ok ? '0.00' : m(diff), mono: true, bold: true, color: ok ? ImKit.ok : ImKit.red),
            ];
          }(),
      ], minWidth: 820, empty: e ? 'No AR accounts' : 'ไม่มีบัญชีลูกหนี้'),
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
        KCol(e ? 'Row' : 'แถว', 1, num: true),
        KCol(e ? 'Customer' : 'ลูกค้า', 2),
        KCol(e ? 'Column' : 'คอลัมน์', 3),
        KCol(e ? 'Error' : 'ข้อผิดพลาด', 8),
      ], [
        for (final x in rows.take(500))
          [
            kCell('${x.$1['row']}', mono: true),
            kCell('${x.$1['customerCode'] ?? ''}', bold: true),
            ImKit.chip('${x.$2['column'] ?? ''}', ImKit.redSoft, ImKit.red),
            kCell('${x.$2['message'] ?? ''}'),
          ],
      ], minWidth: 720, empty: e ? 'No invalid rows' : 'ไม่มีข้อมูลผิด'),
    );
  }

  /// พร้อมนำเข้า: จัดกลุ่มตามลูกค้า + สกุลเงิน ย่อ/ขยายได้
  Widget _readyCard() {
    final e = _isEnglish;
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _data) {
      groups.putIfAbsent('${r['customer_code']}|${r['currency_code'] ?? ''}', () => []).add(r);
    }
    final rows = <List<Widget>>[];
    final taps = <VoidCallback?>[];
    final colors = <Color?>[];
    var shown = 0;
    for (final g in groups.entries) {
      if (shown >= 500) break;
      final f = g.value.first;
      final col = _collapsed.contains(g.key);
      final fc = g.value.fold(0.0, (s, r) => s + arNum(r['amount']));
      final lc = g.value.fold(0.0, (s, r) => s + _lc(r));
      final foreign = '${f['currency_code'] ?? ''}' != ArFilter.baseCurrency && arNum(f['exchange_rate']) != 1;
      rows.add([
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(col ? Icons.chevron_right : Icons.expand_more, size: 16, color: ImKit.ink3),
          Flexible(child: kCell('${f['customer_code']}  ${_cust(f)}  (${g.value.length})', bold: true)),
        ]),
        kCell(''),
        kCell(''),
        kCell('${f['currency_code'] ?? ''}', bold: true),
        kCell(foreign ? arMoney.format(fc) : '', mono: true, bold: true),
        kCell(arMoney.format(lc), mono: true, bold: true),
        kCell(''),
      ]);
      taps.add(() => setState(() => col ? _collapsed.remove(g.key) : _collapsed.add(g.key)));
      colors.add(const Color(0xFFF3F5F6));
      if (col) continue;
      for (final r in g.value) {
        shown++;
        final od = _overdue(r);
        rows.add([
          Padding(padding: const EdgeInsets.only(left: 20), child: kCell('${r['doc_code']}  ${r['doc_no']}')),
          kCell(arDate(r['doc_date'])),
          Row(mainAxisSize: MainAxisSize.min, children: [
            kCell(arDate(r['due_date'])),
            if (od) ...[const SizedBox(width: 4), ImKit.chip(e ? 'overdue' : 'เกิน', ImKit.redSoft, ImKit.red)],
          ]),
          kCell('${r['currency_code'] ?? ''}'),
          kCell(foreign ? arMoney.format(arNum(r['amount'])) : '', mono: true),
          kCell(arMoney.format(_lc(r)), mono: true),
          kCell([
            if ('${r['branch_code'] ?? ''}'.isNotEmpty) '${r['branch_code']}',
            if ('${r['salesperson_codes'] ?? ''}'.isNotEmpty) '${r['salesperson_codes']}',
            if ('${r['dim_label'] ?? ''}'.isNotEmpty) '${r['dim_label']}',
          ].join(' · '), color: ImKit.ink2),
        ]);
        taps.add(null);
        colors.add(null);
      }
    }
    return kCard(
      title: e ? 'Ready to import' : 'พร้อมนำเข้า',
      count: e ? 'Grouped by customer · tap a group to collapse' : 'จัดกลุ่มตามลูกค้า · กดหัวกลุ่มเพื่อย่อ/ขยาย',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Customer / document' : 'ลูกค้า / เอกสาร', 6),
        KCol(e ? 'Date' : 'วันที่', 2),
        KCol(e ? 'Due' : 'ครบกำหนด', 3),
        KCol(e ? 'Cur.' : 'สกุล', 1),
        KCol(e ? 'Foreign amount' : 'ยอด ตปท.', 3, num: true),
        KCol(e ? 'Balance' : 'ยอดคงเหลือ', 3, num: true),
        KCol(e ? 'Branch · salesperson · dims' : 'สาขา · พนักงาน · มิติ', 4),
      ], rows, onTap: taps, rowColors: colors, minWidth: 1000, empty: e ? 'Nothing to import' : 'ไม่มีรายการ'),
    );
  }

  Widget _existingCard() {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Document numbers that already exist' : 'เลขที่ที่มีอยู่แล้ว',
      count: e ? 'Skipped at import — existing documents are not changed' : 'ตอนนำเข้าระบบจะข้าม ไม่แก้เอกสารเดิม',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Row' : 'แถว', 1, num: true),
        KCol(e ? 'Customer' : 'ลูกค้า', 6),
        KCol(e ? 'Document' : 'เอกสาร', 4),
        KCol(e ? 'Date' : 'วันที่', 2),
        KCol(e ? 'Amount' : 'ยอด', 3, num: true),
      ], [
        for (final r in _existing.take(500))
          [
            kCell('${r['row']}', mono: true),
            kCell('${r['customer_code']}  ${_cust(r)}', bold: true),
            kCell('${r['doc_code'] ?? ''}  ${r['doc_no'] ?? ''}'),
            kCell(arDate(r['doc_date'])),
            kCell('${r['currency_code'] ?? ''} ${arMoney.format(arNum(r['amount']))}', mono: true),
          ],
      ], minWidth: 760, empty: e ? 'None' : 'ไม่มี'),
    );
  }

  Widget _confirmCard() {
    final e = _isEnglish;
    final n = _data.length;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: ImKit.goldSoft, border: Border.all(color: const Color(0xFFF1D58F)), borderRadius: BorderRadius.circular(9)),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
        Text(
          e
              ? 'Import $n documents into the AR register${_existing.isNotEmpty ? ' (${_existing.length} existing numbers will be skipped)' : ''}? No GL entries are created.'
              : 'นำเข้า $n เอกสารเข้าทะเบียนลูกหนี้${_existing.isNotEmpty ? ' (ข้ามเลขที่ที่มีอยู่แล้ว ${_existing.length} เอกสาร)' : ''} ใช่หรือไม่? ระบบไม่สร้างรายการบัญชี',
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
              ? 'Imported ${r['imported'] ?? 0} documents · skipped ${r['skipped'] ?? 0} existing${errs.isEmpty ? '' : ' · ${errs.length} errors'}'
              : 'นำเข้าแล้ว ${r['imported'] ?? 0} เอกสาร · ข้ามที่มีอยู่แล้ว ${r['skipped'] ?? 0} เอกสาร${errs.isEmpty ? '' : ' · ผิดพลาด ${errs.length} เอกสาร'}',
          style: TextStyle(fontWeight: FontWeight.w600, color: errs.isEmpty ? ImKit.ok : ImKit.amber),
        ),
        for (final x in errs.take(20)) Text('${(x as Map)['customer_code']} ${x['doc_no'] ?? ''}: ${x['message']}', style: const TextStyle(fontSize: 12, color: ImKit.red)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          kGhost(e ? 'Open AR aging' : 'ไปรายงานอายุลูกหนี้', Icons.open_in_new,
              () => ImKit.openMenu(context, 'ArAgingReportScreen', 'รายงานวิเคราะห์อายุลูกหนี้', 'AR Aging Report', e)),
          kGhost(e ? 'Import another file' : 'นำเข้าไฟล์อื่น', Icons.restart_alt, _reset),
        ]),
      ]),
    );
  }

  List<(String, String)> _refs(List<Map<String, dynamic>> l, {String th = 'name_th', String en = 'name_en'}) =>
      [for (final x in l) ('${x['code'] ?? x['doc_code']}', '${(_isEnglish && '${x[en] ?? ''}'.trim().isNotEmpty ? x[en] : x[th]) ?? ''}')];

  @override
  Widget build(BuildContext context) {
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    final e = _isEnglish;
    final canCreate = MenuScope.of(context)?.canCreate ?? true;
    final canImport = _validated && _errors.isEmpty && _data.isNotEmpty && _result == null && canCreate;
    final step = _result != null ? 4 : (_validated ? (canImport ? 3 : 2) : (_file != null ? 1 : 0));
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 290,
      barActions: [
        IconButton(icon: const Icon(Icons.restart_alt), tooltip: e ? 'Start over' : 'เริ่มใหม่', onPressed: _importing ? null : _reset),
      ],
      list: ImportTemplatePanel(
        isEnglish: e,
        note: e
            ? 'One sheet; 1 row = 1 open document. Goes into the AR register only — no GL entry (GL balances come from the GL opening balance import). Uses the open period of today.'
            : '1 sheet · 1 แถว = 1 เอกสารค้างชำระ ลงเฉพาะทะเบียนลูกหนี้ ไม่สร้างรายการบัญชี (ยอด GL มาจากหน้านำเข้ายอดบัญชียกมา) · ใช้งวดที่เปิดของวันนี้',
        sheets: [ImportTemplateSheet(e ? 'Template columns' : 'คอลัมน์ในเทมเพลต', _templateColumns)],
        refs: [
          ImportRefGroup(e ? 'Document type (doc_code)' : 'ประเภทเอกสาร (doc_code)', _refs(_docTypes, th: 'doc_name_thai', en: 'doc_name_eng')),
          ImportRefGroup(e ? 'Branch (branch_code)' : 'สาขา (branch_code)', _refs(_branches)),
          ImportRefGroup(e ? 'Currency (currency_code)' : 'สกุลเงิน (currency_code)', _refs(_currencies)),
          ImportRefGroup(e ? 'Salesperson (salesperson_code)' : 'พนักงานขาย (salesperson_code)', _refs(_salespersons)),
        ],
        onDownload: _downloadTemplate,
      ),
      detail: kPage(
        header: kHeaderBar(
          title: e ? 'Open balances from file' : 'ยอดคงเหลือจากไฟล์',
          badges: [
            if (_file != null)
              Text('${_file!.name}${_checkedAt == null ? '' : ' · ${e ? 'checked' : 'ตรวจแล้ว'} ${DateFormat('dd/MM/yyyy HH:mm').format(_checkedAt!)}'}',
                  style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
          acts: [
            if (canImport)
              DocBarAction(e ? 'Import ${_data.length} documents' : 'นำเข้า ${_data.length} เอกสาร', () => setState(() => _confirming = true),
                  fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
          ],
          busy: _importing,
        ),
        top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ImportSteps(isEnglish: e, current: step, subs: [
            _file?.name ?? 'xlsx / xls / csv',
            _validated ? (e ? '$_totalRows rows' : '$_totalRows แถว') : (e ? 'check every row' : 'ตรวจทุกแถว'),
            _validated ? (_errors.isEmpty ? (e ? 'no errors' : 'ไม่มีข้อมูลผิด') : (e ? '${_errors.length} invalid rows' : 'ผิด ${_errors.length} แถว')) : '',
            _result != null ? (e ? 'done' : 'เสร็จแล้ว') : (e ? 'when no row is invalid' : 'เมื่อไม่มีแถวผิด'),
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
          if (_validated && _reconcile.isNotEmpty) ...[const SizedBox(height: 12), _reconcileCard()],
        ]),
        sections: !_validated
            ? const []
            : [
                (0, '', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ImportPills(
                    labels: [
                      '${e ? 'Invalid' : 'ข้อมูลผิด'} ${_errors.length}',
                      '${e ? 'Ready to import' : 'พร้อมนำเข้า'} ${_data.length}',
                      '${e ? 'Already exist' : 'มีอยู่แล้ว'} ${_existing.length}',
                    ],
                    selected: _tab,
                    warn: {if (_errors.isNotEmpty) 0},
                    onChanged: (i) => setState(() => _tab = i),
                  ),
                  const SizedBox(height: 10),
                  switch (_tab) {
                    0 => _errorsCard(),
                    1 => _readyCard(),
                    _ => _existingCard(),
                  },
                ])),
              ],
      ),
    );
  }
}
