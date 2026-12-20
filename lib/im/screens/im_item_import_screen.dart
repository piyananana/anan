// lib/im/screens/im_item_import_screen.dart — นำเข้าข้อมูลสินค้า บนชุดนำเข้ากลาง (user 2026-12-03, project_im_redesign_parts ส่วนที่ 3)
//   ซ้าย = 5 sheet ในเทมเพลต + รหัสอ้างอิงที่ใช้ได้ (บัญชีเฉพาะบัญชีลงรายการ) + การออกรหัสสินค้า
//   ขวา = แถบ 4 ขั้น, ไฟล์, ตัวเลขสรุป, แท็บ ข้อมูลผิด / พร้อมนำเข้า / มีอยู่แล้ว
//   รหัสที่มีในระบบแล้ว (รหัสสินค้าหรือรหัสเก่า) ระบบข้าม — เดิมเป็นข้อผิดพลาด ต้องลบออกจากไฟล์ก่อน
//   ตารางพร้อมนำเข้าแสดงรหัสที่จะได้จริง (หมวด > อัตโนมัติ > รหัสเก่า) กดแถวดูข้อมูลทุก sheet — นำเข้าได้เมื่อไม่มีแถวผิด
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_config.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_import_kit.dart';
import '../../utils/file_download.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_report_kit.dart' show imCostingName, imItemTypeName;

class ImItemImportScreen extends StatefulWidget {
  final VoidCallback onFieldsChanged;
  const ImItemImportScreen({super.key, required this.onFieldsChanged});

  @override
  State<ImItemImportScreen> createState() => _State();
}

class _State extends State<ImItemImportScreen> with ImMasterKit {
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
  Map<String, dynamic>? _detail;
  int _detailTab = 0;

  static const _subs = [
    ('uom_conversions', 'หน่วยนับ', 'Units'),
    ('item_warehouses', 'คลัง', 'Warehouses'),
    ('price_lines', 'ราคา', 'Prices'),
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
      final r = await http.get(Uri.parse('${AppConfig.apiIm}/im_item/import/template'), headers: h);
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
    } catch (_) {}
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
      final req = http.MultipartRequest('POST', Uri.parse('${AppConfig.apiIm}/im_item/import/validate'))
        ..headers.addAll(h)
        ..files.add(http.MultipartFile.fromBytes('file', f.bytes, filename: f.name, contentType: MediaType.parse(f.mime)));
      final res = await http.Response.fromStream(await req.send());
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body) as Map<String, dynamic>;
        setState(() {
          _validated = true;
          _checkedAt = DateTime.now();
          _errors = _list(d['errors']);
          _data = _list(d['data']);
          _existing = _list(d['existing']);
          _totalRows = _errors.length + _data.length + _existing.length;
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
      final res = await http.post(Uri.parse('${AppConfig.apiIm}/im_item/import/confirm'), headers: h, body: jsonEncode({'rows': _data}));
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
      final r = await http.get(Uri.parse('${AppConfig.apiIm}/im_item/import/template/download?lang=${e ? 'en' : 'th'}'), headers: h);
      if (r.statusCode == 200) {
        await downloadFile(r.bodyBytes, 'im_item_template.xlsx');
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
        titleTh: 'นำเข้าข้อมูลสินค้า',
        titleEn: 'ItemImport',
        fileName: _file?.name ?? '',
        rows: [
          for (final x in _errors)
            for (final err in (x['errors'] as List? ?? const [])) ('', '${x['row'] ?? ''}', '${x['itemCode'] ?? ''}', '${err['column'] ?? ''}', '${err['message'] ?? ''}'),
        ],
      );

  // ── ตัวช่วยแสดงผล ──
  String _name(Map<String, dynamic> r) {
    final en = '${r['item_name_en'] ?? ''}'.trim();
    return _isEnglish && en.isNotEmpty ? en : '${r['item_name_th'] ?? ''}';
  }

  String _v(dynamic v) {
    if (v == null) return '';
    if (v is bool) return v ? (_isEnglish ? 'Yes' : 'ใช่') : (_isEnglish ? 'No' : 'ไม่ใช่');
    if (v is List) return v.join(', ');
    if (v is num) return v == v.roundToDouble() ? '${v.toInt()}' : '$v';
    return '$v';
  }

  String? get _nextCode {
    final r = _running;
    if (r == null || r['is_auto_numbering'] != true || '${r['format_suffix_date'] ?? ''}'.isNotEmpty) return null;
    final len = (r['running_length'] as num?)?.toInt() ?? 4;
    return '${r['format_prefix'] ?? ''}${r['format_separator'] ?? ''}${'${r['next_running_number'] ?? 1}'.padLeft(len, '0')}';
  }

  int _subCount(Map<String, dynamic> r) => _subs.fold(0, (s, x) => s + ((r[x.$1] as List?)?.length ?? 0));

  List<ImKpi> _kpis() {
    final e = _isEnglish;
    final auto = _data.where((r) => '${r['item_code'] ?? ''}'.isEmpty).length;
    final counts = {for (final x in _subs) x.$1: _data.fold<int>(0, (s, r) => s + ((r[x.$1] as List?)?.length ?? 0))};
    final subTotal = counts.values.fold(0, (a, b) => a + b);
    return [
      ImKpi(e ? 'Items in file' : 'สินค้าในไฟล์', '$_totalRows', e ? 'basic data sheet' : 'sheet ข้อมูลพื้นฐาน'),
      ImKpi(e ? 'Ready to import' : 'พร้อมนำเข้า', '${_data.length}',
          auto == 0 ? (e ? 'codes from the file' : 'รหัสตามไฟล์') : (e ? '$auto auto codes' : 'ออกรหัสอัตโนมัติ $auto รายการ'),
          onTap: () => setState(() => _tab = 1)),
      ImKpi(e ? 'Invalid rows' : 'ข้อมูลผิด', '${_errors.length}', _errors.isEmpty ? (e ? 'every row is valid' : 'ทุกแถวถูกต้อง') : (e ? 'fix them in the file' : 'ต้องแก้ในไฟล์'),
          warn: _errors.isNotEmpty, onTap: () => setState(() => _tab = 0)),
      ImKpi(e ? 'Codes already exist' : 'รหัสมีอยู่แล้ว', '${_existing.length}', e ? 'skipped, not overwritten' : 'ระบบจะข้าม ไม่เขียนทับ',
          onTap: () => setState(() => _tab = 2)),
      ImKpi(e ? 'Detail rows' : 'ข้อมูลย่อย', '$subTotal',
          e
              ? 'units ${counts['uom_conversions']} · warehouses ${counts['item_warehouses']} · prices ${counts['price_lines']}'
              : 'หน่วย ${counts['uom_conversions']} · คลัง ${counts['item_warehouses']} · ราคา ${counts['price_lines']}'),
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
        KCol(e ? 'Item' : 'สินค้า', 2),
        KCol(e ? 'Column' : 'คอลัมน์', 4),
        KCol(e ? 'Error' : 'ข้อผิดพลาด', 8),
      ], [
        for (final x in rows.take(500))
          [
            kCell('${x.$1['row'] ?? ''}', mono: true),
            kCell('${x.$1['itemCode'] ?? ''}', bold: true),
            ImKit.chip('${x.$2['column'] ?? ''}', ImKit.redSoft, ImKit.red),
            kCell('${x.$2['message'] ?? ''}'),
          ],
      ], minWidth: 760, empty: e ? 'No invalid rows' : 'ไม่มีข้อมูลผิด'),
    );
  }

  Widget _codeCell(Map<String, dynamic> r) {
    final e = _isEnglish;
    final code = '${r['planned_code'] ?? r['item_code'] ?? ''}';
    final src = '${r['planned_source'] ?? ''}';
    return Row(children: [
      Flexible(child: kCell(code.isEmpty ? (e ? '(auto)' : '(อัตโนมัติ)') : code, bold: true, mono: true)),
      if (src.isNotEmpty) ...[
        const SizedBox(width: 4),
        ImKit.chip(src == 'CATEGORY' ? (e ? 'auto (category)' : 'อัตโนมัติ (หมวด)') : (e ? 'auto' : 'อัตโนมัติ'), ImKit.goldSoft, ImKit.amber),
      ],
    ]);
  }

  Widget _readyCard() {
    final e = _isEnglish;
    final shown = _data.take(500).toList();
    return kCard(
      title: e ? 'Ready to import' : 'พร้อมนำเข้า',
      count: _data.length > shown.length
          ? (e ? 'showing 500 of ${_data.length}' : 'แสดง 500 จาก ${_data.length}')
          : (e ? 'Codes shown are the codes the items will get · tap a row for every sheet' : 'รหัสที่แสดงคือรหัสที่จะได้จริง · กดแถวเพื่อดูข้อมูลทุก sheet'),
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Item code' : 'รหัสสินค้า', 4),
        KCol(e ? 'Old code' : 'รหัสเก่า', 2),
        KCol(e ? 'Name' : 'ชื่อ', 6),
        KCol(e ? 'Category' : 'หมวด', 2),
        KCol(e ? 'Type / costing' : 'ประเภท / ต้นทุน', 4),
        KCol(e ? 'Base unit' : 'หน่วยหลัก', 2),
        KCol(e ? 'Detail rows' : 'ข้อมูลย่อย', 2, num: true),
      ], [
        for (final r in shown)
          [
            _codeCell(r),
            kCell('${r['old_item_code'] ?? ''}', mono: true),
            kCell(_name(r)),
            kCell('${r['category_code'] ?? ''}'),
            kCell('${imItemTypeName('${r['item_type'] ?? 'STOCK'}', e)}${r['item_type'] == 'STOCK' || r['item_type'] == null ? ' · ${imCostingName('${r['costing_method'] ?? ''}', e)}' : ''}'),
            kCell('${r['base_uom_code'] ?? ''}'),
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
          minWidth: 1000,
          empty: e ? 'Nothing to import' : 'ไม่มีรายการ'),
    );
  }

  Widget _detailCard() {
    final e = _isEnglish;
    final r = _detail!;
    final tabs = [(e ? 'Basic' : 'พื้นฐาน'), (e ? 'GL accounts' : 'บัญชี GL'), for (final x in _subs) '${e ? x.$3 : x.$2} ${(r[x.$1] as List?)?.length ?? 0}'];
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
      title: '${r['planned_code'] ?? r['item_code'] ?? (e ? '(auto code)' : '(ออกรหัสอัตโนมัติ)')}  ${_name(r)}',
      count: '${e ? 'old code' : 'รหัสเก่า'} ${r['old_item_code'] ?? ''}',
      trailing: IconButton(icon: const Icon(Icons.close, size: 18), tooltip: e ? 'Close' : 'ปิด', onPressed: () => setState(() => _detail = null)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ImportPills(labels: tabs, selected: _detailTab, onChanged: (i) => setState(() => _detailTab = i)),
        const SizedBox(height: 10),
        switch (_detailTab) {
          0 => kv([
              (e ? 'Name (Thai)' : 'ชื่อ (ไทย)', r['item_name_th']),
              (e ? 'Name (English)' : 'ชื่อ (อังกฤษ)', r['item_name_en']),
              (e ? 'Category' : 'หมวด', r['category_code']),
              (e ? 'Brand' : 'ยี่ห้อ', r['brand_code']),
              (e ? 'Barcode' : 'บาร์โค้ด', r['barcode']),
              (e ? 'Item type' : 'ประเภทสินค้า', imItemTypeName('${r['item_type'] ?? 'STOCK'}', e)),
              (e ? 'Costing' : 'วิธีคิดต้นทุน', imCostingName('${r['costing_method'] ?? ''}', e)),
              (e ? 'Accounting mode' : 'โหมดบัญชี', r['accounting_mode'] ?? (e ? 'inherit' : 'ตามหมวด/คลัง')),
              (e ? 'Base unit' : 'หน่วยหลัก', r['base_uom_code']),
              (e ? 'Standard cost' : 'ต้นทุนมาตรฐาน', r['standard_cost']),
              (e ? 'Default VAT' : 'VAT ตั้งต้น', r['default_vat_type']),
              (e ? 'Default warehouse' : 'คลังตั้งต้น', r['default_warehouse_code']),
              (e ? 'Purchase / sale / produce' : 'ซื้อ / ขาย / ผลิต', '${_v(r['is_purchase_item'])} / ${_v(r['is_sales_item'])} / ${_v(r['is_manufactured'])}'),
              (e ? 'Lot / serial tracked' : 'ติดตามล็อต / Serial', '${_v(r['is_lot_tracked'])} / ${_v(r['is_serial_tracked'])}'),
              (e ? 'Min / max / reorder' : 'ขั้นต่ำ / สูงสุด / จุดสั่งซื้อ', '${_v(r['min_stock_qty'])} / ${_v(r['max_stock_qty'])} / ${_v(r['reorder_point'])}'),
              (e ? 'Active' : 'ใช้งาน', r['is_active']),
            ]),
          1 => kv([
              (e ? 'Inventory' : 'สินค้าคงเหลือ', r['inventory_account_code']),
              (e ? 'COGS' : 'ต้นทุนขาย', r['cogs_account_code']),
              (e ? 'Revenue' : 'รายได้', r['revenue_account_code']),
              (e ? 'Expense' : 'ค่าใช้จ่าย', r['expense_account_code']),
              (e ? 'Purchases (Periodic)' : 'ซื้อ (Periodic)', r['purchases_account_code']),
            ]),
          _ => sub(_subs[_detailTab - 2].$1),
        },
      ]),
    );
  }

  Widget _existingCard() {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Codes that already exist' : 'รหัสที่มีอยู่แล้ว',
      count: e ? 'Skipped at import (with their detail rows) — existing items are not changed' : 'ตอนนำเข้าระบบจะข้าม (รวมข้อมูลย่อย) ไม่แก้สินค้าเดิม',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Row' : 'แถว', 1, num: true),
        KCol(e ? 'Old code' : 'รหัสเก่า', 2),
        KCol(e ? 'Name in file' : 'ชื่อในไฟล์', 4),
        KCol(e ? 'Already exists as' : 'มีอยู่แล้วเป็น', 7),
      ], [
        for (final r in _existing.take(500))
          () {
            final x = Map<String, dynamic>.from((r['exists'] as Map?) ?? const {});
            final nm = _isEnglish && '${x['item_name_en'] ?? ''}'.isNotEmpty ? x['item_name_en'] : x['item_name_th'];
            return [
              kCell('${r['row'] ?? ''}', mono: true),
              kCell('${r['old_item_code'] ?? ''}', mono: true),
              kCell('${r['item_name_th'] ?? ''}'),
              kCell('${x['item_code'] ?? ''} ${nm ?? ''} (${x['by'] == 'old_item_code' ? (e ? 'same old code' : 'รหัสเก่าซ้ำ') : (e ? 'same item code' : 'รหัสสินค้าซ้ำ')})',
                  color: ImKit.ink2),
            ];
          }(),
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
              ? 'Import $n new items${_existing.isNotEmpty ? ' (${_existing.length} existing codes will be skipped)' : ''}?'
              : 'นำเข้าสินค้าใหม่ $n รายการ${_existing.isNotEmpty ? ' (ข้ามรหัสที่มีอยู่แล้ว ${_existing.length} รายการ)' : ''} ใช่หรือไม่?',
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
              ? 'Imported ${r['imported'] ?? 0} items · skipped ${r['skipped'] ?? 0}${errs.isEmpty ? '' : ' · ${errs.length} errors'}'
              : 'นำเข้าแล้ว ${r['imported'] ?? 0} รายการ · ข้าม ${r['skipped'] ?? 0} รายการ${errs.isEmpty ? '' : ' · ผิดพลาด ${errs.length} รายการ'}',
          style: TextStyle(fontWeight: FontWeight.w600, color: errs.isEmpty ? ImKit.ok : ImKit.amber),
        ),
        for (final x in errs.take(20)) Text('${(x as Map)['item_code']}: ${x['message']}', style: const TextStyle(fontSize: 12, color: ImKit.red)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          kGhost(e ? 'Open Items' : 'ไปหน้าข้อมูลสินค้า', Icons.open_in_new, () => ImKit.openMenu(context, 'ImItemScreen', 'ข้อมูลสินค้า', 'Items', e)),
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
        Text(e ? 'Item codes' : 'การออกรหัสสินค้า', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ImKit.gFin)),
        const SizedBox(height: 4),
        Text(
          _autoNumbering
              ? (e ? 'System auto-numbering: on${next == null ? '' : ' · next $next'}' : 'รหัสอัตโนมัติของระบบ: เปิด${next == null ? '' : ' · ถัดไป $next'}')
              : (e ? 'System auto-numbering: off' : 'รหัสอัตโนมัติของระบบ: ปิด'),
          style: const TextStyle(fontSize: 12),
        ),
        Text(
          e ? 'Blank item_code = category auto code > system auto code > old code' : 'item_code ว่าง = รหัสอัตโนมัติของหมวด > ของระบบ > ใช้รหัสเก่า',
          style: const TextStyle(fontSize: 11.5, color: ImKit.ink2),
        ),
        if (_autoGroupCodes.isNotEmpty)
          Text('${e ? 'Categories with their own codes' : 'หมวดที่ออกรหัสเอง'}: ${_autoGroupCodes.join(', ')}', style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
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
            ? '${_sheets.length} sheets, linked by old_item_code. Only the basic data sheet is required.'
            : '${_sheets.length} sheet เชื่อมกันด้วย old_item_code — จำเป็นเฉพาะ sheet ข้อมูลพื้นฐาน',
        sheets: [
          for (final s in _sheets) ImportTemplateSheet('${(e && '${s['name_en'] ?? ''}'.isNotEmpty ? s['name_en'] : s['name']) ?? ''}', _list(s['columns'])),
        ],
        refs: [
          ImportRefGroup(e ? 'Item category' : 'หมวดสินค้า', _ref('categories')),
          ImportRefGroup(e ? 'Brand' : 'ยี่ห้อสินค้า', _ref('brands')),
          ImportRefGroup(e ? 'Unit' : 'หน่วยนับ', _ref('uoms')),
          ImportRefGroup(e ? 'Warehouse' : 'คลังสินค้า', _ref('warehouses')),
          ImportRefGroup('VAT', _ref('vat_codes')),
          ImportRefGroup(e ? 'Price list' : 'ตารางราคา', _ref('price_lists')),
          ImportRefGroup(e ? 'GL account (posting accounts only)' : 'บัญชี (เฉพาะบัญชีลงรายการ)', _ref('accounts')),
        ],
        extra: [_codeCard()],
        onDownload: _downloadTemplate,
      ),
      detail: kPage(
        header: kHeaderBar(
          title: e ? 'Items from file' : 'สินค้าจากไฟล์',
          badges: [
            if (_file != null)
              Text('${_file!.name}${_checkedAt == null ? '' : ' · ${e ? 'checked' : 'ตรวจแล้ว'} ${DateFormat('dd/MM/yyyy HH:mm').format(_checkedAt!)}'}',
                  style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
          acts: [
            if (canImport)
              DocBarAction(e ? 'Import ${_data.length} items' : 'นำเข้าสินค้า ${_data.length} รายการ', () => setState(() => _confirming = true),
                  fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
          ],
          busy: _importing,
        ),
        top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ImportSteps(isEnglish: e, current: step, subs: [
            _file?.name ?? 'xlsx / xls / csv',
            _validated ? (e ? '$_totalRows items' : '$_totalRows รายการ') : (e ? 'check every sheet' : 'ตรวจทุก sheet'),
            _validated
                ? (_errors.isNotEmpty
                    ? (e ? '${_errors.length} invalid' : 'ผิด ${_errors.length} รายการ')
                    : (_existing.isNotEmpty ? (e ? 'skip ${_existing.length}' : 'ข้าม ${_existing.length} รายการ') : (e ? 'no errors' : 'ไม่มีข้อมูลผิด')))
                : '',
            _result != null ? (e ? 'done' : 'เสร็จแล้ว') : (e ? 'new items only' : 'เฉพาะรายการใหม่'),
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
