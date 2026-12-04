// lib/ar/screens/ar_customer_import_screen.dart — นำเข้าข้อมูลลูกค้า บนชุดนำเข้ากลาง (user 2026-12-02, project_ar_redesign_parts ส่วนที่ 3)
//   ซ้าย = 8 sheet ในเทมเพลต + รหัสอ้างอิงที่ใช้ได้ + การออกรหัสลูกค้า; ขวา = แถบ 4 ขั้น, ไฟล์, ตัวเลขสรุป,
//   แท็บ ข้อมูลผิด / พร้อมนำเข้า / มีอยู่แล้ว — รหัสที่มีในระบบแล้วระบบข้าม (เดิมเป็นข้อผิดพลาด นำเข้าทั้งไฟล์ไม่ได้)
//   กดแถวเพื่อดูข้อมูลทุก sheet ของลูกค้ารายนั้น (การ์ดรายละเอียดแบ่งแท็บ แทน dialog เดิม) — นำเข้าได้เมื่อไม่มีแถวผิด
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

class ArCustomerImportScreen extends StatefulWidget {
  final VoidCallback onFieldsChanged;

  const ArCustomerImportScreen({super.key, required this.onFieldsChanged});

  @override
  State<ArCustomerImportScreen> createState() => _ArCustomerImportScreenState();
}

class _ArCustomerImportScreenState extends State<ArCustomerImportScreen> with ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  ImportFile? _file;
  List<Map<String, dynamic>> _sheets = [];
  Map<String, List<Map<String, dynamic>>> _refs = {};
  Map<String, dynamic>? _running;
  bool _autoNumbering = false;
  List<String> _autoGroupCodes = [];
  Company? _company;
  String _userName = '';

  bool _validated = false;
  DateTime? _checkedAt;
  int _totalRows = 0;
  List<Map<String, dynamic>> _errors = [];
  List<Map<String, dynamic>> _data = [];
  List<Map<String, dynamic>> _existing = [];
  Map<String, dynamic>? _result;
  int _tab = 0;
  bool _confirming = false, _validating = false, _importing = false;
  Map<String, dynamic>? _detail; // แถวที่กดดูรายละเอียด
  int _detailTab = 0;

  // ข้อมูลย่อยต่อลูกค้า (key ใน data, ชื่อ TH, ชื่อ EN)
  static const _subs = [
    ('addresses', 'ที่อยู่', 'Addresses'),
    ('contacts', 'ผู้ติดต่อ', 'Contacts'),
    ('billing_conditions', 'วางบิล', 'Billing'),
    ('payment_conditions', 'รับชำระ', 'Collection'),
    ('bank_accounts', 'ธนาคาร', 'Bank'),
    ('salespersons', 'พนักงานขาย', 'Salespersons'),
  ];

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
      final r = await http.get(Uri.parse('${AppConfig.apiAr}/ar_customer/import/template'), headers: h);
      if (r.statusCode == 200 && mounted) {
        final d = jsonDecode(r.body) as Map<String, dynamic>;
        setState(() {
          _sheets = _list(d['sheets']);
          _refs = {for (final x in ((d['refs'] as Map?) ?? const {}).entries) '${x.key}': _list(x.value)};
          _running = d['running'] == null ? null : Map<String, dynamic>.from(d['running'] as Map);
          _autoNumbering = d['auto_numbering'] == true;
          _autoGroupCodes = [for (final x in (d['auto_group_codes'] as List? ?? const [])) '$x'];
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
    _result = null;
    _confirming = false;
    _detail = null;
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
      _detail = null;
    });
    try {
      final h = await AuthService().getAuthHeader();
      final req = http.MultipartRequest('POST', Uri.parse('${AppConfig.apiAr}/ar_customer/import/validate'))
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
      final res = await http.post(Uri.parse('${AppConfig.apiAr}/ar_customer/import/confirm'), headers: h, body: jsonEncode({'rows': _data}));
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
      final r = await http.get(Uri.parse('${AppConfig.apiAr}/ar_customer/import/template/download?lang=${e ? 'en' : 'th'}'), headers: h);
      if (r.statusCode == 200) {
        await downloadFile(r.bodyBytes, 'ar_customer_template.xlsx');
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
        titleTh: 'นำเข้าข้อมูลลูกค้า',
        titleEn: 'CustomerImport',
        fileName: _file?.name ?? '',
        rows: [
          for (final x in _errors)
            for (final err in (x['errors'] as List? ?? const [])) ('', '${x['row'] ?? ''}', '${x['customerCode'] ?? ''}', '${err['column'] ?? ''}', '${err['message'] ?? ''}'),
        ],
      );

  // ── ตัวช่วยแสดงผล ──
  String _name(Map<String, dynamic> r) {
    final en = '${r['customer_name_en'] ?? ''}'.trim();
    return _isEnglish && en.isNotEmpty ? en : '${r['customer_name_th'] ?? ''}';
  }

  String _v(dynamic v) {
    if (v == null) return '';
    if (v is bool) return v ? (_isEnglish ? 'Yes' : 'ใช่') : (_isEnglish ? 'No' : 'ไม่ใช่');
    if (v is List) return v.join(', ');
    if (v is num) return v == v.roundToDouble() ? '${v.toInt()}' : '$v';
    return '$v';
  }

  /// รหัสลูกค้าถัดไปของระบบ (ไม่แสดงเมื่อรูปแบบมีส่วนวันที่ — ขึ้นกับวันที่นำเข้า)
  String? get _nextCode {
    final r = _running;
    if (r == null || r['is_auto_numbering'] != true || '${r['format_suffix_date'] ?? ''}'.isNotEmpty) return null;
    final len = (r['running_length'] as num?)?.toInt() ?? 4;
    return '${r['format_prefix'] ?? ''}${r['format_separator'] ?? ''}${'${r['next_running_number'] ?? 1}'.padLeft(len, '0')}';
  }

  int _subCount(Map<String, dynamic> r) => _subs.fold(0, (s, x) => s + ((r[x.$1] as List?)?.length ?? 0));

  List<ImKpi> _kpis() {
    final e = _isEnglish;
    final auto = _data.where((r) => '${r['customer_code'] ?? ''}'.isEmpty).length;
    final counts = {for (final x in _subs) x.$1: _data.fold<int>(0, (s, r) => s + ((r[x.$1] as List?)?.length ?? 0))};
    final subTotal = counts.values.fold(0, (a, b) => a + b);
    final next = _nextCode;
    return [
      ImKpi(e ? 'Customers in file' : 'ลูกค้าในไฟล์', '$_totalRows', e ? 'general sheet' : 'sheet ข้อมูลทั่วไป'),
      ImKpi(e ? 'Ready to import' : 'พร้อมนำเข้า', '${_data.length}',
          auto == 0
              ? (e ? 'codes from the file' : 'รหัสตามไฟล์')
              : (e ? '$auto auto codes${next == null ? '' : ' from $next'}' : 'ออกรหัสอัตโนมัติ $auto ราย${next == null ? '' : ' เริ่ม $next'}'),
          onTap: () => setState(() => _tab = 1)),
      ImKpi(e ? 'Invalid rows' : 'ข้อมูลผิด', '${_errors.length}', _errors.isEmpty ? (e ? 'every row is valid' : 'ทุกแถวถูกต้อง') : (e ? 'fix them in the file' : 'ต้องแก้ในไฟล์'),
          warn: _errors.isNotEmpty, onTap: () => setState(() => _tab = 0)),
      ImKpi(e ? 'Codes already exist' : 'รหัสมีอยู่แล้ว', '${_existing.length}', e ? 'skipped, not overwritten' : 'ระบบจะข้าม ไม่เขียนทับ',
          onTap: () => setState(() => _tab = 2)),
      ImKpi(e ? 'Detail rows' : 'ข้อมูลย่อย', '$subTotal',
          e
              ? 'addresses ${counts['addresses']} · contacts ${counts['contacts']} · other ${subTotal - counts['addresses']! - counts['contacts']!}'
              : 'ที่อยู่ ${counts['addresses']} · ผู้ติดต่อ ${counts['contacts']} · อื่นๆ ${subTotal - counts['addresses']! - counts['contacts']!}'),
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
        KCol(e ? 'Customer' : 'ลูกค้า', 2),
        KCol(e ? 'Column' : 'คอลัมน์', 4),
        KCol(e ? 'Error' : 'ข้อผิดพลาด', 8),
      ], [
        for (final x in rows.take(500))
          [
            kCell('${x.$1['row'] ?? ''}', mono: true),
            kCell('${x.$1['customerCode'] ?? ''}', bold: true),
            ImKit.chip('${x.$2['column'] ?? ''}', ImKit.redSoft, ImKit.red),
            kCell('${x.$2['message'] ?? ''}'),
          ],
      ], minWidth: 760, empty: e ? 'No invalid rows' : 'ไม่มีข้อมูลผิด'),
    );
  }

  Widget _readyCard() {
    final e = _isEnglish;
    final shown = _data.take(500).toList();
    String credit(Map<String, dynamic> r) {
      final m = arNum(r['credit_term_months']).toInt(), d = arNum(r['credit_term_days']).toInt();
      return [if (m > 0) e ? '$m mo' : '$m เดือน', if (d > 0 || m == 0) e ? '$d days' : '$d วัน'].join(' ');
    }

    return kCard(
      title: e ? 'Ready to import' : 'พร้อมนำเข้า',
      count: _data.length > shown.length
          ? (e ? 'showing 500 of ${_data.length}' : 'แสดง 500 จาก ${_data.length}')
          : (e ? 'Tap a row to see every sheet for that customer' : 'กดแถวเพื่อดูข้อมูลทุก sheet ของลูกค้ารายนั้น'),
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Customer code' : 'รหัสลูกค้า', 3),
        KCol(e ? 'Old code' : 'รหัสเก่า', 2),
        KCol(e ? 'Name' : 'ชื่อ', 6),
        KCol(e ? 'Group' : 'กลุ่ม', 2),
        KCol(e ? 'Tax ID / branch' : 'เลขผู้เสียภาษี / สาขา', 4),
        KCol(e ? 'Credit' : 'เครดิต', 2),
        KCol(e ? 'Credit limit' : 'วงเงิน', 3, num: true),
        KCol(e ? 'Detail rows' : 'ข้อมูลย่อย', 2, num: true),
      ], [
        for (final r in shown)
          [
            '${r['customer_code'] ?? ''}'.isEmpty
                ? ImKit.chip(e ? 'auto' : 'อัตโนมัติ', ImKit.goldSoft, ImKit.amber)
                : kCell('${r['customer_code']}', bold: true),
            kCell('${r['old_customer_code'] ?? ''}', mono: true),
            kCell(_name(r)),
            kCell('${r['customer_group_code'] ?? ''}'),
            kCell([if ('${r['tax_id'] ?? ''}'.isNotEmpty) '${r['tax_id']}', if ('${r['tax_branch_code'] ?? ''}'.isNotEmpty) '${r['tax_branch_code']}'].join(' / ')),
            kCell(credit(r)),
            kCell(arMoney.format(arNum(r['credit_limit'])), mono: true),
            kCell('${_subCount(r)}', mono: true),
          ],
      ],
          onTap: [
            for (final r in shown)
              () => setState(() {
                    _detail = r;
                    _detailTab = 0;
                  })
          ],
          rowColors: [for (final r in shown) identical(r, _detail) ? kTheme.soft : null],
          minWidth: 1050,
          empty: e ? 'Nothing to import' : 'ไม่มีรายการ'),
    );
  }

  Widget _detailCard() {
    final e = _isEnglish;
    final r = _detail!;
    final tabs = [(e ? 'General' : 'ทั่วไป'), for (final x in _subs) '${e ? x.$3 : x.$2} ${(r[x.$1] as List?)?.length ?? 0}'];
    Widget kv(List<(String, dynamic)> items) => Wrap(spacing: 18, runSpacing: 8, children: [
          for (final x in items)
            SizedBox(
              width: 220,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.$1, style: const TextStyle(fontSize: 11, color: ImKit.ink3)),
                Text(_v(x.$2).isEmpty ? '-' : _v(x.$2), style: const TextStyle(fontSize: 12.5)),
              ]),
            ),
        ]);
    Widget sub(String key) {
      final rows = _list(r[key]);
      if (rows.isEmpty) return kNote(e ? 'No data' : 'ไม่มีข้อมูล');
      final keys = <String>[];
      for (final x in rows) {
        for (final k in x.keys) {
          if (!k.endsWith('_id') && k != 'id' && !keys.contains(k)) keys.add(k);
        }
      }
      // หัวคอลัมน์จากป้ายในเทมเพลต (ถ้ามี) — ไม่มีก็แสดงชื่อคอลัมน์
      String label(String k) {
        for (final s in _sheets) {
          for (final c in _list(s['columns'])) {
            if (c['key'] == k) return '${(e && '${c['label_en'] ?? ''}'.isNotEmpty ? c['label_en'] : c['label']) ?? k}'.split(' (').first;
          }
        }
        return k;
      }

      return kTable([for (final k in keys) KCol(label(k), 2)], [
        for (final x in rows) [for (final k in keys) kCell(_v(x[k]))],
      ], minWidth: (keys.length * 120).toDouble());
    }

    return kCard(
      title: '${'${r['customer_code'] ?? ''}'.isEmpty ? (e ? '(auto code)' : '(ออกรหัสอัตโนมัติ)') : r['customer_code']}  ${_name(r)}',
      count: '${e ? 'old code' : 'รหัสเก่า'} ${r['old_customer_code'] ?? ''}',
      trailing: IconButton(icon: const Icon(Icons.close, size: 18), tooltip: e ? 'Close' : 'ปิด', onPressed: () => setState(() => _detail = null)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ImportPills(labels: tabs, selected: _detailTab, onChanged: (i) => setState(() => _detailTab = i)),
        const SizedBox(height: 10),
        _detailTab == 0
            ? kv([
                (e ? 'Name (Thai)' : 'ชื่อ (ไทย)', r['customer_name_th']),
                (e ? 'Name (English)' : 'ชื่อ (อังกฤษ)', r['customer_name_en']),
                (e ? 'Customer group' : 'กลุ่มลูกค้า', r['customer_group_code']),
                (e ? 'Tax ID' : 'เลขประจำตัวผู้เสียภาษี', r['tax_id']),
                (e ? 'Tax branch' : 'รหัสสาขา', r['tax_branch_code']),
                (e ? 'Business type' : 'ประเภทธุรกิจ', r['business_type_code']),
                (e ? 'Credit (months / days)' : 'เครดิต (เดือน / วัน)', '${_v(r['credit_term_months'])} / ${_v(r['credit_term_days'])}'),
                (e ? 'Credit limit' : 'วงเงินเครดิต', arMoney.format(arNum(r['credit_limit']))),
                (e ? 'Discount %' : 'ส่วนลด %', r['discount_percent']),
                (e ? 'Currency' : 'สกุลเงิน', r['currency_code']),
                (e ? 'Sales price list' : 'ตารางราคาขาย', r['price_list_code']),
                (e ? 'AR account' : 'บัญชีลูกหนี้', r['ar_account_code']),
                (e ? 'Sales territory' : 'เขตการขาย', r['sales_territory_code']),
                (e ? 'Billing / collection staff' : 'ผู้วางบิล / ผู้รับชำระ', '${_v(r['billing_collector_code'])} / ${_v(r['collection_collector_code'])}'),
                (e ? 'Billing required before receipt' : 'ต้องวางบิลก่อนรับชำระ', r['requires_billing']),
                (e ? 'Active' : 'ใช้งาน', r['is_active']),
                (e ? 'Remark' : 'หมายเหตุ', r['remark']),
              ])
            : sub(_subs[_detailTab - 1].$1),
      ]),
    );
  }

  Widget _existingCard() {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Codes that already exist' : 'รหัสที่มีอยู่แล้ว',
      count: e ? 'Skipped at import (with their detail rows) — existing customers are not changed' : 'ตอนนำเข้าระบบจะข้าม (รวมข้อมูลย่อย) ไม่แก้ลูกค้าเดิม',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Row' : 'แถว', 1, num: true),
        KCol(e ? 'Old code' : 'รหัสเก่า', 2),
        KCol(e ? 'Customer code' : 'รหัสลูกค้า', 2),
        KCol(e ? 'Name in file' : 'ชื่อในไฟล์', 5),
        KCol(e ? 'Reason' : 'เหตุผล', 6),
      ], [
        for (final r in _existing.take(500))
          [
            kCell('${r['row'] ?? ''}', mono: true),
            kCell('${r['old_customer_code'] ?? ''}', mono: true),
            kCell('${r['customer_code'] ?? ''}', bold: true),
            kCell(_name(r)),
            kCell('${r['reason'] ?? ''}', color: ImKit.ink2),
          ],
      ], minWidth: 820, empty: e ? 'None' : 'ไม่มี'),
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
              ? 'Import $n new customers${_existing.isNotEmpty ? ' (${_existing.length} existing codes will be skipped)' : ''}?'
              : 'นำเข้าลูกค้าใหม่ $n ราย${_existing.isNotEmpty ? ' (ข้ามรหัสที่มีอยู่แล้ว ${_existing.length} ราย)' : ''} ใช่หรือไม่?',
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
              ? 'Imported ${r['imported'] ?? 0} customers · skipped ${r['skipped'] ?? 0} existing codes${errs.isEmpty ? '' : ' · ${errs.length} errors'}'
              : 'นำเข้าแล้ว ${r['imported'] ?? 0} ราย · ข้ามรหัสที่มีอยู่แล้ว ${r['skipped'] ?? 0} ราย${errs.isEmpty ? '' : ' · ผิดพลาด ${errs.length} ราย'}',
          style: TextStyle(fontWeight: FontWeight.w600, color: errs.isEmpty ? ImKit.ok : ImKit.amber),
        ),
        for (final x in errs.take(20)) Text('${(x as Map)['customer_code']}: ${x['message']}', style: const TextStyle(fontSize: 12, color: ImKit.red)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          kGhost(e ? 'Open Customers' : 'ไปหน้าข้อมูลลูกค้า', Icons.open_in_new, () => ImKit.openMenu(context, 'ArCustomerScreen', 'ข้อมูลลูกค้า', 'Customers', e)),
          kGhost(e ? 'Import another file' : 'นำเข้าไฟล์อื่น', Icons.restart_alt, _reset),
        ]),
      ]),
    );
  }

  List<(String, String)> _ref(String key) =>
      [for (final x in _refs[key] ?? const <Map<String, dynamic>>[]) ('${x['code']}', '${(_isEnglish && '${x['name_en'] ?? ''}'.trim().isNotEmpty ? x['name_en'] : x['name_th']) ?? ''}')];

  Widget _codeCard() {
    final e = _isEnglish;
    final next = _nextCode;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFDDE3EA))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(e ? 'Customer codes' : 'การออกรหัสลูกค้า', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ImKit.gFin)),
        const SizedBox(height: 4),
        Text(
          _autoNumbering
              ? (e ? 'System auto-numbering: on${next == null ? '' : ' · next $next'}' : 'ออกรหัสอัตโนมัติของระบบ: เปิด${next == null ? '' : ' · ถัดไป $next'}')
              : (e ? 'System auto-numbering: off' : 'ออกรหัสอัตโนมัติของระบบ: ปิด'),
          style: const TextStyle(fontSize: 12),
        ),
        Text(
          e
              ? 'Blank customer_code = group auto code > system auto code > old code'
              : 'customer_code ว่าง = รหัสอัตโนมัติของกลุ่ม > ของระบบ > ใช้รหัสเก่า',
          style: const TextStyle(fontSize: 11.5, color: ImKit.ink2),
        ),
        if (_autoGroupCodes.isNotEmpty)
          Text('${e ? 'Groups with their own codes' : 'กลุ่มที่ออกรหัสเอง'}: ${_autoGroupCodes.join(', ')}', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
      ]),
    );
  }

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
            ? '${_sheets.length} sheets, linked by old_customer_code. Only the general sheet is required.'
            : '${_sheets.length} sheet เชื่อมกันด้วย old_customer_code — จำเป็นเฉพาะ sheet ข้อมูลทั่วไป',
        sheets: [
          for (final s in _sheets)
            ImportTemplateSheet('${(e && '${s['name_en'] ?? ''}'.isNotEmpty ? s['name_en'] : s['name']) ?? ''}', _list(s['columns'])),
        ],
        refs: [
          ImportRefGroup(e ? 'Customer group' : 'กลุ่มลูกค้า', _ref('groups')),
          ImportRefGroup(e ? 'Business type' : 'ประเภทธุรกิจ', _ref('business_types')),
          ImportRefGroup(e ? 'Sales territory' : 'เขตการขาย', _ref('territories')),
          ImportRefGroup(e ? 'Billing / collection staff' : 'ผู้วางบิล/รับชำระ', _ref('collectors')),
          ImportRefGroup(e ? 'Salesperson' : 'พนักงานขาย', _ref('salespersons')),
          ImportRefGroup(e ? 'AR account (posting accounts only)' : 'บัญชีลูกหนี้ (เฉพาะบัญชีลงรายการ)', _ref('ar_accounts')),
          ImportRefGroup(e ? 'Currency' : 'สกุลเงิน', _ref('currencies')),
          ImportRefGroup(e ? 'Sales price list' : 'ตารางราคาขาย', _ref('price_lists')),
        ],
        extra: [_codeCard()],
        onDownload: _downloadTemplate,
      ),
      detail: kPage(
        header: kHeaderBar(
          title: e ? 'Customers from file' : 'ลูกค้าจากไฟล์',
          badges: [
            if (_file != null)
              Text('${_file!.name}${_checkedAt == null ? '' : ' · ${e ? 'checked' : 'ตรวจแล้ว'} ${DateFormat('dd/MM/yyyy HH:mm').format(_checkedAt!)}'}',
                  style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
          acts: [
            if (canImport)
              DocBarAction(e ? 'Import ${_data.length} customers' : 'นำเข้าลูกค้า ${_data.length} ราย', () => setState(() => _confirming = true),
                  fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
          ],
          busy: _importing,
        ),
        top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ImportSteps(isEnglish: e, current: step, subs: [
            _file?.name ?? 'xlsx / xls / csv',
            _validated ? (e ? '$_totalRows customers' : '$_totalRows ราย') : (e ? 'check every sheet' : 'ตรวจทุก sheet'),
            _validated
                ? (_errors.isNotEmpty
                    ? (e ? '${_errors.length} invalid' : 'ผิด ${_errors.length} รายการ')
                    : (_existing.isNotEmpty ? (e ? 'skip ${_existing.length}' : 'ข้าม ${_existing.length} ราย') : (e ? 'no errors' : 'ไม่มีข้อมูลผิด')))
                : '',
            _result != null ? (e ? 'done' : 'เสร็จแล้ว') : (e ? 'new customers only' : 'เฉพาะรายใหม่'),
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
                      '${e ? 'Ready to import' : 'พร้อมนำเข้า'} ${_data.length}',
                      '${e ? 'Already exist' : 'มีอยู่แล้ว'} ${_existing.length}',
                    ],
                    selected: _tab,
                    warn: {if (_errors.isNotEmpty) 0},
                    onChanged: (i) => setState(() => _tab = i),
                  ),
                  const SizedBox(height: 10),
                  if (_tab == 1 && _detail != null) ...[_detailCard(), const SizedBox(height: 10)],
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
