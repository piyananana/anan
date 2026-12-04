// lib/im/screens/im_opening_balance_import_screen.dart — นำเข้ายอดยกมาสินค้า บนชุดนำเข้ากลาง (user 2026-12-03, project_im_redesign_parts ส่วนที่ 3)
//   ซ้าย = คอลัมน์ในเทมเพลต + คลังพร้อมตำแหน่งหลัก (ตำแหน่งว่าง = ตำแหน่งหลักของคลัง)
//   ขวา = วันที่ตั้งยอด/คำอธิบาย, แถบ 4 ขั้น, ไฟล์, ตัวเลขสรุป, กระทบยอดกับ GL ต่อบัญชีสินค้าคงเหลือ (คำเตือน),
//         แท็บ ข้อมูลผิด / พร้อมตั้งยอด / มียอดอยู่แล้ว / เอกสารก่อนวันตั้งยอด / ประวัติการตั้งยอด
//   มียอดอยู่แล้ว: เลือก บวกเพิ่ม / ทับยอดเดิม (เฉพาะยอดที่มาจากยอดยกมาและยังไม่มีเอกสารเคลื่อนไหว) / ข้าม
//   ตั้งยอดทั้งชุดเมื่อไม่มีแถวผิดและงวด IM เปิด — ลงทะเบียนสินค้าอย่างเดียว ไม่สร้างรายการบัญชี
//   ประวัติ: เลขชุด OB-xxxxxx มูลค่า ดูรายการในชุด ถอยต้องระบุเหตุผล (ถอยชุดที่ทับยอด = คืนยอดเดิม)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/app_config.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/models/sa_document_reverse_log.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../../sa/widgets/sa_import_kit.dart';
import '../../utils/file_download.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_stock_count_kit.dart' show ScError, scApi, scMap, scList, scNum, scQty, scMoney, scDmy, scDmyHm, scYmd;

class ImOpeningBalanceImportScreen extends StatefulWidget {
  final VoidCallback onFieldsChanged;
  const ImOpeningBalanceImportScreen({super.key, required this.onFieldsChanged});

  @override
  State<ImOpeningBalanceImportScreen> createState() => _State();
}

class _State extends State<ImOpeningBalanceImportScreen> with ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  ImportFile? _file;
  List<Map<String, dynamic>> _sheets = [];
  List<Map<String, dynamic>> _warehouses = [];
  Company? _company;
  String _userName = '';

  DateTime _date = DateTime.now();
  final _descCtrl = TextEditingController();
  String? _validatedDate; // วันที่ที่ใช้ตรวจ — เปลี่ยนวันที่ต้องตรวจใหม่

  bool _validated = false;
  DateTime? _checkedAt;
  Map<String, dynamic> _v = {};
  List<Map<String, dynamic>> _errors = [];
  List<Map<String, dynamic>> _data = [];
  List<Map<String, dynamic>> _existing = [];
  String _mode = 'add'; // add / replace / skip
  Map<String, dynamic>? _result;
  int _tab = 0;
  bool _confirming = false, _validating = false, _importing = false;

  List<Map<String, dynamic>> _batches = [];

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final h = await AuthService().getAuthHeader();
    _userName = h['UserName'] ?? '';
    try {
      _company = await CompanyService().fetchCompany();
    } catch (_) {}
    try {
      final d = scMap(await scApi('GET', 'im_opening_balance/import/template'));
      if (mounted) {
        setState(() {
          _sheets = scList(d['sheets']);
          _warehouses = scList((d['refs'] as Map?)?['warehouses']);
        });
      }
    } catch (_) {}
    _loadBatches();
  }

  Future<void> _loadBatches() async {
    try {
      final b = scList(await scApi('GET', 'im_opening_balance/batches'));
      if (mounted) setState(() => _batches = b);
    } catch (_) {}
  }

  void _snack(String m, {bool err = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: err ? Colors.red : Colors.green));
  }

  void _clearResult() {
    _validated = false;
    _validatedDate = null;
    _checkedAt = null;
    _v = {};
    _errors = [];
    _data = [];
    _existing = [];
    _result = null;
    _confirming = false;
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
      final req = http.MultipartRequest('POST', Uri.parse('${AppConfig.apiIm}/im_opening_balance/import/validate'))
        ..headers.addAll(h)
        ..fields['import_date'] = scYmd(_date)
        ..files.add(http.MultipartFile.fromBytes('file', f.bytes, filename: f.name, contentType: MediaType.parse(f.mime)));
      final res = await http.Response.fromStream(await req.send());
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body) as Map<String, dynamic>;
        setState(() {
          _validated = true;
          _validatedDate = scYmd(_date);
          _checkedAt = DateTime.now();
          _v = d;
          _errors = scList(d['errors']);
          _data = scList(d['data']);
          _existing = scList(d['existing']);
          _tab = _errors.isNotEmpty ? 0 : (_existing.isNotEmpty ? 2 : 1);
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

  bool get _dateChanged => _validatedDate != null && _validatedDate != scYmd(_date);
  bool get _periodOpen => _v['period_open'] == true;
  List<Map<String, dynamic>> get _blockedReplace => _existing.where((x) => x['can_replace'] != true).toList();

  Future<void> _import() async {
    setState(() => _importing = true);
    try {
      final r = scMap(await scApi('POST', 'im_opening_balance/import/confirm',
          body: {'import_date': _validatedDate, 'description': _descCtrl.text.trim(), 'rows': _data, 'mode': _mode}));
      setState(() {
        _result = r;
        _confirming = false;
      });
      widget.onFieldsChanged();
      _loadBatches();
    } catch (ex) {
      _snack('$ex', err: true);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _downloadTemplate() async {
    final e = _isEnglish;
    try {
      final h = await AuthService().getAuthHeader();
      final r = await http.get(Uri.parse('${AppConfig.apiIm}/im_opening_balance/import/template/download?lang=${e ? 'en' : 'th'}'), headers: h);
      if (r.statusCode == 200) {
        await downloadFile(r.bodyBytes, 'im_opening_balance_template.xlsx');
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
        titleTh: 'นำเข้ายอดยกมาสินค้า',
        titleEn: 'ItemOpeningBalanceImport',
        fileName: _file?.name ?? '',
        rows: [
          for (final x in _errors)
            for (final err in (x['errors'] as List? ?? const [])) ('', '${x['row'] ?? ''}', '${x['itemCode'] ?? ''}', '${err['column'] ?? ''}', '${err['message'] ?? ''}'),
        ],
      );

  String _n(Map<String, dynamic> r, String th, String en) => _isEnglish && '${r[en] ?? ''}'.trim().isNotEmpty ? '${r[en]}' : '${r[th] ?? ''}';
  String _place(Map<String, dynamic> r) => [
        '${r['warehouse_code'] ?? ''}',
        if ('${r['location_code'] ?? ''}'.isNotEmpty) '${r['location_code']}',
      ].join(' / ');
  String _lotSerial(Map<String, dynamic> r) =>
      [if ('${r['lot_no'] ?? ''}'.isNotEmpty) '${r['lot_no']}', if ('${r['serial_no'] ?? ''}'.isNotEmpty) '${r['serial_no']}'].join(' / ');

  // ── ส่วนแสดงผล ──
  Widget _setupCard() {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Opening balance' : 'ตั้งยอด',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kRow([
          kDate(e ? 'Balance date *' : 'วันที่ตั้งยอด *', _date, (d) => setState(() => _date = d ?? _date)),
          kTxt(e ? 'Description' : 'คำอธิบาย', _descCtrl),
        ]),
        const SizedBox(height: 6),
        kNote(e
            ? 'The IM period of this date must be open. Stock register only — no journal entry (GL comes from the GL opening balance import).'
            : 'งวด IM ของวันที่นี้ต้องยังเปิด · ลงเฉพาะทะเบียนสินค้า ไม่สร้างรายการบัญชี (ยอด GL มาจากหน้านำเข้ายอดบัญชียกมา)'),
        if (_dateChanged)
          kNote(e ? 'The date changed after validation — validate again.' : 'เปลี่ยนวันที่หลังตรวจแล้ว — กดตรวจสอบอีกครั้ง', color: ImKit.red),
      ]),
    );
  }

  List<ImKpi> _kpis() {
    final e = _isEnglish;
    final earlier = scList(_v['earlier_docs']);
    return [
      ImKpi(e ? 'Lines / items' : 'รายการ / สินค้า', '${_data.length + _errors.length} / ${_v['items'] ?? 0}',
          '${(_v['warehouses'] as List? ?? const []).length} ${e ? 'warehouses' : 'คลัง'}'),
      ImKpi(e ? 'Total value' : 'มูลค่ารวม', scMoney(_v['total_value']), e ? 'qty × unit cost' : 'จำนวน × ต้นทุน', onTap: () => setState(() => _tab = 1)),
      ImKpi(e ? 'Invalid rows' : 'ข้อมูลผิด', '${_errors.length}', _errors.isEmpty ? (e ? 'every row is valid' : 'ทุกแถวถูกต้อง') : (e ? 'fix them in the file' : 'ต้องแก้ในไฟล์'),
          warn: _errors.isNotEmpty, onTap: () => setState(() => _tab = 0)),
      ImKpi(e ? 'Already have stock' : 'มียอดอยู่แล้ว', '${_existing.length}',
          _existing.isEmpty ? (e ? 'none' : 'ไม่มี') : (e ? 'may double the balance — check' : 'อาจตั้งยอดซ้ำ — ตรวจก่อน'),
          warn: _existing.isNotEmpty, onTap: () => setState(() => _tab = 2)),
      ImKpi(e ? 'IM documents up to the date' : 'มีเอกสาร IM ก่อนวันตั้งยอด', '${earlier.length}', earlier.isEmpty ? (e ? 'none' : 'ไม่มี') : (e ? 'same item + warehouse' : 'สินค้า+คลังเดียวกัน'),
          warn: earlier.isNotEmpty, onTap: () => setState(() => _tab = 3)),
    ];
  }

  Widget _reconcileCard() {
    final e = _isEnglish;
    final rc = Map<String, dynamic>.from((_v['reconcile'] as Map?) ?? const {});
    final rows = scList(rc['rows']);
    final noAcc = scNum(rc['no_account_value']);
    return kCard(
      title: e ? 'Reconcile with GL per inventory account' : 'กระทบยอดกับ GL ต่อบัญชีสินค้าคงเหลือ',
      count: e ? 'stock value after import as of ${scDmy(_validatedDate)} vs the ledger — warning only' : 'มูลค่าสต็อกหลังตั้งยอด ณ ${scDmy(_validatedDate)} เทียบยอดบัญชี — คำเตือน ไม่บังคับ',
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kTable([
          KCol(e ? 'Inventory account' : 'บัญชีสินค้าคงเหลือ', 6),
          KCol(e ? 'In register' : 'ในทะเบียนแล้ว', 3, num: true),
          KCol(e ? 'From file' : 'จากไฟล์นี้', 3, num: true),
          KCol(e ? 'After import' : 'รวมหลังตั้งยอด', 3, num: true),
          KCol(e ? 'GL balance' : 'ยอดใน GL', 3, num: true),
          KCol(e ? 'Difference' : 'ผลต่าง', 3, num: true),
        ], [
          for (final r in rows)
            [
              kCell('${r['account_code']}  ${_n(r, 'account_name_thai', 'account_name_eng')}'),
              kCell(scMoney(r['existing_lc']), mono: true),
              kCell(scMoney(r['file_lc']), mono: true),
              kCell(scMoney(r['after_lc']), mono: true),
              kCell(scMoney(r['gl_lc']), mono: true),
              kCell(scNum(r['diff']).abs() < 0.005 ? '0.00 ✓' : scMoney(r['diff']), mono: true, bold: true, color: scNum(r['diff']).abs() < 0.005 ? ImKit.ok : ImKit.red),
            ],
        ], rowColors: [for (final r in rows) scNum(r['diff']).abs() < 0.005 ? null : const Color(0xFFFFF8F7)], minWidth: 860, empty: e ? 'No inventory account' : 'ไม่มีบัญชี'),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          child: Text(
            [
              e ? 'Account order: warehouse > item > category > default, the same as posting.' : 'บัญชีตามลำดับ คลัง › สินค้า › หมวด › ค่าตั้งต้น เหมือนตอนโพสต์',
              if (noAcc.abs() >= 0.005) e ? 'Value without an inventory account: ${scMoney(noAcc)}' : 'มูลค่าที่ยังไม่มีบัญชีสินค้าคงเหลือ ${scMoney(noAcc)}',
            ].join(' · '),
            style: TextStyle(fontSize: 11.5, color: noAcc.abs() >= 0.005 ? ImKit.red : ImKit.ink3),
          ),
        ),
      ]),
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
        KCol(e ? 'Item' : 'สินค้า', 2),
        KCol(e ? 'Column' : 'คอลัมน์', 2),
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

  Widget _readyCard() {
    final e = _isEnglish;
    final shown = _data.take(500).toList();
    return kCard(
      title: e ? 'Ready to post' : 'พร้อมตั้งยอด',
      count: _data.length > shown.length ? (e ? 'showing 500 of ${_data.length}' : 'แสดง 500 จาก ${_data.length}') : '',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Row' : 'แถว', 1, num: true),
        KCol(e ? 'Item' : 'สินค้า', 7),
        KCol(e ? 'Warehouse / location' : 'คลัง / ตำแหน่ง', 3),
        KCol(e ? 'Lot / Serial' : 'ล็อต / Serial', 3),
        KCol(e ? 'Qty' : 'จำนวน', 2, num: true),
        KCol(e ? 'Unit cost' : 'ต้นทุน/หน่วย', 2, num: true),
        KCol(e ? 'Value' : 'มูลค่า', 3, num: true),
      ], [
        for (final r in shown)
          [
            kCell('${r['row'] ?? ''}', mono: true),
            Row(children: [
              Flexible(child: kCell('${r['item_code']}  ${_n(r, 'item_name_th', 'item_name_en')}')),
              if (r['existing'] == true) ...[const SizedBox(width: 4), ImKit.chip(e ? 'has stock' : 'มียอดแล้ว', ImKit.goldSoft, ImKit.amber)],
            ]),
            Row(children: [
              Flexible(child: kCell(_place(r))),
              if (r['location_defaulted'] == true) ...[const SizedBox(width: 4), ImKit.chip(e ? 'main' : 'หลัก', ImKit.blueSoft, ImKit.blue)],
            ]),
            kCell(_lotSerial(r)),
            kCell(scQty(r['qty']), mono: true),
            kCell(scMoney(r['unit_cost']), mono: true),
            kCell(scMoney(scNum(r['qty']) * scNum(r['unit_cost'])), mono: true),
          ],
      ], minWidth: 1000, empty: e ? 'Nothing to post' : 'ไม่มีรายการ'),
    );
  }

  Widget _modeSeg() {
    final e = _isEnglish;
    final opts = [
      ('add', e ? 'Add to the balance' : 'บวกเพิ่มจากยอดเดิม'),
      ('replace', e ? 'Replace the old balance' : 'ทับยอดเดิม'),
      ('skip', e ? 'Skip these lines' : 'ข้ามรายการเหล่านี้'),
    ];
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final o in opts)
        ChoiceChip(
          label: Text(o.$2, style: const TextStyle(fontSize: 12.5)),
          selected: _mode == o.$1,
          onSelected: (_) => setState(() => _mode = o.$1),
        ),
    ]);
  }

  Widget _existingCard() {
    final e = _isEnglish;
    final blocked = _blockedReplace.length;
    return kCard(
      title: e ? 'Lines that already have stock' : 'รายการที่มียอดอยู่แล้ว',
      count: e ? 'same item + warehouse + location + lot (+ serial)' : 'สินค้า+คลัง+ตำแหน่ง+ล็อต (+Serial) เดียวกัน',
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e ? 'What to do with these lines when posting' : 'ตอนตั้งยอดให้ทำอย่างไรกับรายการเหล่านี้',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            _modeSeg(),
            const SizedBox(height: 6),
            kNote(switch (_mode) {
              'replace' => e
                  ? 'The earlier opening balance lines are withdrawn and replaced by this file. Only possible when the stock came from opening balances only (no IM document has moved it). Reversing this batch brings the earlier lines back.'
                  : 'แถวยอดยกมาเดิมถูกถอนออกแล้วใช้ยอดจากไฟล์นี้แทน ทำได้เฉพาะยอดที่มาจากยอดยกมาอย่างเดียว (ยังไม่มีเอกสาร IM เคลื่อนไหว) ถอยชุดนี้ = คืนยอดเดิม',
              'skip' => e ? 'These lines are not posted; other lines are.' : 'ไม่ตั้งยอดรายการเหล่านี้ ตั้งยอดเฉพาะรายการอื่น',
              _ => e ? 'The file quantity is added to the current balance.' : 'จำนวนในไฟล์บวกเพิ่มจากยอดเดิม',
            }, color: _mode == 'replace' && blocked > 0 ? ImKit.red : ImKit.ink2),
            if (_mode == 'replace' && blocked > 0)
              kNote(e ? '$blocked lines cannot be replaced (see the reason column) — choose another option or fix the file.'
                  : 'ทับยอดไม่ได้ $blocked รายการ (ดูคอลัมน์เหตุผล) — เลือกวิธีอื่นหรือแก้ไฟล์', color: ImKit.red),
          ]),
        ),
        kTable([
          KCol(e ? 'Row' : 'แถว', 1, num: true),
          KCol(e ? 'Item' : 'สินค้า', 6),
          KCol(e ? 'Warehouse / location' : 'คลัง / ตำแหน่ง', 3),
          KCol(e ? 'Lot / Serial' : 'ล็อต / Serial', 2),
          KCol(e ? 'Current qty' : 'ยอดเดิม', 2, num: true),
          KCol(e ? 'File qty' : 'ในไฟล์', 2, num: true),
          KCol(e ? 'Earlier batches' : 'ชุดก่อน', 3),
          KCol(e ? 'Replace' : 'ทับยอด', 4),
        ], [
          for (final r in _existing.take(500))
            [
              kCell('${r['row'] ?? ''}', mono: true),
              kCell('${r['item_code']}  ${_n(r, 'item_name_th', 'item_name_en')}'),
              kCell(_place(r)),
              kCell(_lotSerial(r)),
              kCell(scQty(r['current_qty']), mono: true),
              kCell(scQty(r['qty']), mono: true),
              kCell((r['ob_batches'] as List? ?? const []).join(', '), mono: true),
              r['can_replace'] == true
                  ? ImKit.chip(e ? 'can replace' : 'ทับได้', ImKit.okSoft, ImKit.ok)
                  : Tooltip(message: '${r['replace_block'] ?? ''}', child: kCell('${r['replace_block'] ?? ''}', color: ImKit.red)),
            ],
        ], minWidth: 1100, empty: e ? 'None' : 'ไม่มี'),
      ]),
    );
  }

  Widget _earlierCard() {
    final e = _isEnglish;
    final rows = scList(_v['earlier_docs']);
    return kCard(
      title: e ? 'IM documents dated on or before the balance date' : 'เอกสาร IM ที่ลงวันที่ไม่เกินวันตั้งยอด',
      count: e ? 'same item + warehouse — the opening balance is usually set before any document' : 'สินค้า+คลังเดียวกัน — ปกติยอดยกมาควรตั้งก่อนมีเอกสาร',
      padding: EdgeInsets.zero,
      child: kTable([KCol(e ? 'Date' : 'วันที่', 2), KCol(e ? 'Document no.' : 'เลขที่', 3), KCol(e ? 'Item' : 'สินค้า', 3), KCol(e ? 'Warehouse' : 'คลัง', 2)], [
        for (final r in rows) [kCell(scDmy(r['doc_date'])), kCell('${r['doc_no']}', mono: true), kCell('${r['item_code']}'), kCell('${r['warehouse_code']}')],
      ], minWidth: 560, empty: e ? 'None' : 'ไม่มี'),
    );
  }

  Future<void> _viewBatch(Map<String, dynamic> b) async {
    final e = _isEnglish;
    Map<String, dynamic> d;
    try {
      d = scMap(await scApi('GET', 'im_opening_balance/batch/${b['id']}'));
    } catch (ex) {
      _snack('$ex', err: true);
      return;
    }
    if (!mounted) return;
    final lines = scList(d['lines']), rep = scList(d['replaces']);
    final hist = DocReverseLog.listFromJson(d['reverse_history']);
    Widget table(List<Map<String, dynamic>> rows, {bool showReplaced = true}) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 32,
            dataRowMinHeight: 28,
            dataRowMaxHeight: 32,
            columns: [
              if (!showReplaced) DataColumn(label: Text(e ? 'Batch' : 'ชุด')),
              DataColumn(label: Text(e ? 'Item' : 'สินค้า')),
              DataColumn(label: Text(e ? 'Warehouse / location' : 'คลัง / ตำแหน่ง')),
              DataColumn(label: Text(e ? 'Lot / Serial' : 'ล็อต / Serial')),
              DataColumn(label: Text(e ? 'Qty' : 'จำนวน'), numeric: true),
              DataColumn(label: Text(e ? 'Unit cost' : 'ต้นทุน'), numeric: true),
              DataColumn(label: Text(e ? 'Value' : 'มูลค่า'), numeric: true),
              if (showReplaced) DataColumn(label: Text(e ? 'Replaced by' : 'ถูกทับโดย')),
            ],
            rows: [
              for (final r in rows.take(1000))
                DataRow(cells: [
                  if (!showReplaced) DataCell(Text('${r['batch_no']}')),
                  DataCell(Text('${r['item_code']}  ${_n(r, 'item_name_th', 'item_name_en')}')),
                  DataCell(Text(_place(r))),
                  DataCell(Text(_lotSerial(r))),
                  DataCell(Text(scQty(r['qty']))),
                  DataCell(Text(scMoney(r['unit_cost']))),
                  DataCell(Text(scMoney(r['value']))),
                  if (showReplaced) DataCell(Text('${r['replaced_by_batch_no'] ?? ''}', style: const TextStyle(color: ImKit.red))),
                ]),
            ],
          ),
        );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${b['batch_no']} · ${scDmy(b['import_date'])}${'${b['description'] ?? ''}'.isEmpty ? '' : ' · ${b['description']}'}'),
        content: SizedBox(
          width: 900,
          height: 520,
          child: ListView(children: [
            Text(e ? 'Lines (${lines.length})' : 'รายการในชุด (${lines.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
            table(lines),
            if (rep.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(e ? 'Earlier lines replaced by this batch (${rep.length})' : 'แถวของชุดก่อนที่ชุดนี้ทับ (${rep.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
              table(rep, showReplaced: false),
            ],
            if (hist.isNotEmpty) DocReverseHistoryPanel(history: hist, isDeleted: false, isEnglish: e, margin: const EdgeInsets.only(top: 12)),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Close' : 'ปิด'))],
      ),
    );
  }

  Future<void> _reverseBatch(Map<String, dynamic> b) async {
    final e = _isEnglish;
    final reason = await showDocReasonDialog(context,
        isEnglish: e,
        title: '${e ? 'Reverse batch' : 'ถอยการตั้งยอด'} ${b['batch_no']}',
        message: e
            ? 'Every line of the batch is removed from stock (only when nothing has moved since). Lines of earlier batches replaced by this batch are restored.'
            : 'ถอยยอดทุกรายการในชุด (ทำได้เมื่อยังไม่มีการเคลื่อนไหวหลังตั้งยอด) แถวของชุดก่อนที่ชุดนี้ทับไว้จะถูกคืนกลับ',
        confirmLabel: e ? 'Reverse' : 'ยืนยันถอย',
        confirmColor: Colors.orange[800]!);
    if (reason == null) return;
    try {
      final r = scMap(await scApi('PUT', 'im_opening_balance/batch/${b['id']}/reverse', body: {'reason': reason}));
      _snack(e ? 'Reversed ${r['line_count']} lines${(r['restored'] ?? 0) > 0 ? ' · restored ${r['restored']}' : ''}'
          : 'ถอยแล้ว ${r['line_count']} รายการ${(r['restored'] ?? 0) > 0 ? ' · คืนยอดเดิม ${r['restored']} รายการ' : ''}');
      _loadBatches();
      widget.onFieldsChanged();
    } on ScError catch (ex) {
      final rows = scList(ex.data?['blocking_rows']);
      _snack([ex.message, for (final r in rows.take(5)) '${r['item_code']}${'${r['lot_no'] ?? ''}'.isEmpty ? '' : ' (${r['lot_no']})'}: ${r['reason']}'].join('\n'), err: true);
    } catch (ex) {
      _snack('$ex', err: true);
    }
  }

  Widget _batchesCard() {
    final e = _isEnglish;
    final canEdit = MenuScope.of(context)?.canEdit ?? true;
    return kCard(
      title: e ? 'Opening balance history' : 'ประวัติการตั้งยอด',
      count: e ? 'A batch can be reversed while nothing has moved since · reason required' : 'ถอยได้ทั้งชุดเมื่อยังไม่มีการเคลื่อนไหว · ต้องระบุเหตุผล',
      trailing: kGhost(e ? 'Refresh' : 'รีเฟรช', Icons.refresh, _loadBatches),
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Batch' : 'ชุด', 2),
        KCol(e ? 'Date' : 'วันที่ตั้งยอด', 2),
        KCol(e ? 'Description' : 'คำอธิบาย', 4),
        KCol(e ? 'Lines' : 'รายการ', 1, num: true),
        KCol(e ? 'Value' : 'มูลค่า', 3, num: true),
        KCol(e ? 'By' : 'โดย', 2),
        KCol(e ? 'Status' : 'สถานะ', 4),
        const KCol('', 3),
      ], [
        for (final b in _batches)
          [
            kCell('${b['batch_no']}', mono: true, bold: true),
            kCell(scDmy(b['import_date'])),
            kCell('${b['description'] ?? ''}'),
            kCell('${b['line_count']}', mono: true),
            kCell(scMoney(b['total_value']), mono: true),
            kCell('${b['created_by'] ?? ''}'),
            b['reversed_at'] != null
                ? Tooltip(
                    message: '${scDmyHm(b['reversed_at'])} ${b['reversed_by'] ?? ''}',
                    child: ImKit.chip('${e ? 'Reversed' : 'ถอยแล้ว'}${'${b['reverse_reason'] ?? ''}'.isEmpty ? '' : ' · ${b['reverse_reason']}'}', ImKit.ro, ImKit.ink2))
                : Wrap(spacing: 4, children: [
                    ImKit.chip(e ? 'Posted' : 'ตั้งยอดแล้ว', ImKit.okSoft, ImKit.ok),
                    if ((b['replaces_count'] ?? 0) > 0) ImKit.chip(e ? 'replaced ${b['replaces_count']}' : 'ทับยอด ${b['replaces_count']}', ImKit.goldSoft, ImKit.amber),
                    if ((b['replaced_count'] ?? 0) > 0) ImKit.chip(e ? '${b['replaced_count']} replaced later' : 'ถูกทับ ${b['replaced_count']}', ImKit.redSoft, ImKit.red),
                  ]),
            Wrap(spacing: 2, children: [
              kIconBtn(Icons.list_alt, e ? 'View lines' : 'ดูรายการ', () => _viewBatch(b)),
              if (b['reversed_at'] == null && canEdit) kIconBtn(Icons.undo, e ? 'Reverse' : 'ถอย', () => _reverseBatch(b), color: Colors.orange[800]),
            ]),
          ],
      ], minWidth: 1000, empty: e ? 'No opening balance posted yet' : 'ยังไม่มีการตั้งยอด'),
    );
  }

  Widget _confirmCard() {
    final e = _isEnglish;
    final n = _data.length;
    final ex = _existing.length;
    final modeText = switch (_mode) {
      'replace' => e ? 'replace $ex existing' : 'ทับยอดเดิม $ex รายการ',
      'skip' => e ? 'skip $ex existing' : 'ข้ามที่มียอดแล้ว $ex รายการ',
      _ => e ? 'add to $ex existing' : 'บวกเพิ่มจากยอดเดิม $ex รายการ',
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: ImKit.goldSoft, border: Border.all(color: const Color(0xFFF1D58F)), borderRadius: BorderRadius.circular(9)),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
        Text(
          e
              ? 'Post the opening balance of $n lines dated ${scDmy(_validatedDate)}${ex > 0 ? ' ($modeText)' : ''}? No journal entry is created.'
              : 'ตั้งยอดยกมา $n รายการ ลงวันที่ ${scDmy(_validatedDate)}${ex > 0 ? ' ($modeText)' : ''} ใช่หรือไม่? ระบบไม่สร้างรายการบัญชี',
          style: const TextStyle(color: ImKit.amber, fontWeight: FontWeight.w600),
        ),
        TextButton(onPressed: _importing ? null : () => setState(() => _confirming = false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
        ElevatedButton(
          onPressed: _importing ? null : _import,
          style: ElevatedButton.styleFrom(backgroundColor: ImKit.ok, foregroundColor: Colors.white),
          child: Text(_importing ? (e ? 'Posting...' : 'กำลังตั้งยอด...') : (e ? 'Confirm' : 'ยืนยันตั้งยอด')),
        ),
      ]),
    );
  }

  Widget _resultCard() {
    final e = _isEnglish;
    final r = _result!;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: ImKit.okSoft, border: Border.all(color: const Color(0xFFBFE0C9)), borderRadius: BorderRadius.circular(9)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          e
              ? '${r['batch_no']}: posted ${r['imported'] ?? 0} lines${(r['skipped'] ?? 0) > 0 ? ' · skipped ${r['skipped']}' : ''}${(r['replaced'] ?? 0) > 0 ? ' · replaced ${r['replaced']} earlier lines' : ''}'
              : '${r['batch_no']}: ตั้งยอดแล้ว ${r['imported'] ?? 0} รายการ${(r['skipped'] ?? 0) > 0 ? ' · ข้าม ${r['skipped']}' : ''}${(r['replaced'] ?? 0) > 0 ? ' · ทับยอดเดิม ${r['replaced']} แถว' : ''}',
          style: const TextStyle(fontWeight: FontWeight.w600, color: ImKit.ok),
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          kGhost(e ? 'Stock balance report' : 'รายงานสินค้าคงเหลือ', Icons.open_in_new,
              () => ImKit.openMenu(context, 'ImStockBalanceByItemReportScreen', 'สินค้าคงเหลือตามตำแหน่ง', 'Stock balance by location', e)),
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
    final blocked = _mode == 'replace' && _blockedReplace.isNotEmpty;
    final canImport = _validated && !_dateChanged && _errors.isEmpty && _data.isNotEmpty && _periodOpen && !blocked && _result == null && canCreate;
    final step = _result != null ? 4 : (_validated ? (canImport ? 3 : 2) : (_file != null ? 1 : 0));
    final period = _v['period'] as Map?;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 290,
      barActions: [
        IconButton(icon: const Icon(Icons.restart_alt), tooltip: e ? 'Start over' : 'เริ่มใหม่', onPressed: _importing ? null : _reset),
      ],
      list: ImportTemplatePanel(
        isEnglish: e,
        note: e
            ? 'One row per item + warehouse + location + lot (serial items: one row per serial, qty 1). Enter item_code or old_item_code.'
            : '1 แถวต่อ สินค้า+คลัง+ตำแหน่ง+ล็อต (สินค้า Serial 1 แถวต่อ 1 Serial จำนวน 1) · ระบุ item_code หรือ old_item_code',
        sheets: [
          for (final s in _sheets) ImportTemplateSheet('${(e && '${s['name_en'] ?? ''}'.isNotEmpty ? s['name_en'] : s['name']) ?? ''}', scList(s['columns'])),
        ],
        refs: [
          ImportRefGroup(e ? 'Warehouse (main location)' : 'คลัง (ตำแหน่งหลัก)', [
            for (final w in _warehouses) ('${w['code']} · ${w['default_location'] ?? (e ? 'none' : 'ไม่มี')}', _n(w, 'name_th', 'name_en')),
          ]),
        ],
        onDownload: _downloadTemplate,
      ),
      detail: kPage(
        header: kHeaderBar(
          title: e ? 'Opening stock from file' : 'ยอดยกมาจากไฟล์',
          badges: [
            if (_file != null)
              Text('${_file!.name}${_checkedAt == null ? '' : ' · ${e ? 'checked' : 'ตรวจแล้ว'} ${DateFormat('dd/MM/yyyy HH:mm').format(_checkedAt!)}'}',
                  style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
          acts: [
            if (canImport)
              DocBarAction(e ? 'Post ${_data.length} lines' : 'ตั้งยอด ${_data.length} รายการ', () => setState(() => _confirming = true),
                  fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
          ],
          busy: _importing,
        ),
        top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _setupCard(),
          const SizedBox(height: 12),
          ImportSteps(isEnglish: e, current: step, subs: [
            _file?.name ?? 'xlsx / xls / csv',
            _validated ? (e ? '${_data.length + _errors.length} rows' : '${_data.length + _errors.length} แถว') : (e ? 'check every row' : 'ตรวจทุกแถว'),
            _validated ? (_errors.isNotEmpty ? (e ? '${_errors.length} invalid' : 'ผิด ${_errors.length} แถว') : (e ? 'no errors' : 'ไม่มีข้อมูลผิด')) : '',
            _result != null ? (e ? 'done' : 'เสร็จแล้ว') : (e ? 'only when no errors' : 'เมื่อไม่มีแถวผิด'),
          ]),
          const SizedBox(height: 12),
          ImportFileCard(isEnglish: e, fileName: _file?.name, validating: _validating, validated: _validated, onPick: _pick, onValidate: _validate),
          if (_confirming) ...[const SizedBox(height: 12), _confirmCard()],
          if (_result != null) ...[const SizedBox(height: 12), _resultCard()],
          if (_validated) ...[const SizedBox(height: 12), kKpis(_kpis())],
          if (_validated && !_periodOpen)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: kNote(
                  period == null
                      ? (e ? 'No accounting period covers ${scDmy(_validatedDate)} — cannot post.' : 'ไม่มีงวดบัญชีของวันที่ ${scDmy(_validatedDate)} — ตั้งยอดไม่ได้')
                      : (e ? 'The IM period ${period['period_name']} is not open — cannot post.' : 'งวด IM ${period['period_name']} ยังไม่เปิด — ตั้งยอดไม่ได้'),
                  color: ImKit.red),
            ),
          if (_validated && _errors.isNotEmpty && _result == null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: kNote(e ? 'Posting is available when every row is valid (the whole file is posted as one batch).' : 'ตั้งยอดได้เมื่อทุกแถวถูกต้อง (ตั้งยอดทั้งไฟล์เป็นชุดเดียว)', color: ImKit.red),
            ),
          if (_validated) ...[const SizedBox(height: 12), _reconcileCard()],
        ]),
        sections: [
          (0, '', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ImportPills(
              labels: [
                '${e ? 'Invalid' : 'ข้อมูลผิด'} ${_errors.length}',
                '${e ? 'Ready to post' : 'พร้อมตั้งยอด'} ${_data.length}',
                '${e ? 'Already have stock' : 'มียอดอยู่แล้ว'} ${_existing.length}',
                '${e ? 'Documents up to the date' : 'เอกสารก่อนวันตั้งยอด'} ${scList(_v['earlier_docs']).length}',
                '${e ? 'History' : 'ประวัติการตั้งยอด'} ${_batches.length}',
              ],
              selected: _validated ? _tab : 4,
              warn: {if (_errors.isNotEmpty) 0, if (_existing.isNotEmpty) 2},
              onChanged: (i) => setState(() => _tab = i),
            ),
            const SizedBox(height: 10),
            switch (_validated ? _tab : 4) {
              0 => _errorsCard(),
              1 => _readyCard(),
              2 => _existingCard(),
              3 => _earlierCard(),
              _ => _batchesCard(),
            },
          ])),
        ],
      ),
    );
  }
}
