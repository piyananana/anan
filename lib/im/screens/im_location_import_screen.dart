// lib/im/screens/im_location_import_screen.dart — นำเข้าผังตำแหน่งจัดเก็บ บนชุดนำเข้ากลาง (user 2026-12-03, project_im_redesign_parts ส่วนที่ 3)
//   ซ้าย = คอลัมน์ในเทมเพลต + รหัสอ้างอิง (คลังพร้อมจำนวนตำแหน่งและตำแหน่งหลัก, หมวดสินค้า)
//   ขวา = แถบ 4 ขั้น, ไฟล์, ตัวเลขสรุป (รวมเปลี่ยนตำแหน่งหลัก), แท็บ ข้อมูลผิด / ผังหลังนำเข้า / พร้อมนำเข้า / มีอยู่แล้ว
//   ตำแหน่งที่มีอยู่แล้วระบบข้าม และใช้เป็นตำแหน่งแม่ได้ (เดิมเป็นข้อผิดพลาด และหาตำแหน่งแม่ที่มีอยู่แล้วไม่เจอ)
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

class ImLocationImportScreen extends StatefulWidget {
  final VoidCallback onFieldsChanged;
  const ImLocationImportScreen({super.key, required this.onFieldsChanged});

  @override
  State<ImLocationImportScreen> createState() => _State();
}

class _State extends State<ImLocationImportScreen> with ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  ImportFile? _file;
  List<Map<String, dynamic>> _sheets = [];
  List<Map<String, dynamic>> _warehouses = [];
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _locations = [];
  Company? _company;
  String _userName = '';

  bool _validated = false;
  DateTime? _checkedAt;
  List<Map<String, dynamic>> _errors = [];
  List<Map<String, dynamic>> _data = [];
  List<Map<String, dynamic>> _existing = [];
  List<Map<String, dynamic>> _defaultChanges = [];
  Map<String, dynamic>? _result;
  int _tab = 0;
  bool _confirming = false, _validating = false, _importing = false;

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
    await _loadTemplate();
  }

  Future<void> _loadTemplate() async {
    try {
      final h = await AuthService().getAuthHeader();
      final r = await http.get(Uri.parse('${AppConfig.apiIm}/im_location/import/template'), headers: h);
      if (r.statusCode == 200 && mounted) {
        final d = jsonDecode(r.body) as Map<String, dynamic>;
        final refs = Map<String, dynamic>.from((d['refs'] as Map?) ?? const {});
        setState(() {
          _sheets = _list(d['sheets']);
          _warehouses = _list(refs['warehouses']);
          _categories = _list(refs['categories']);
          _locations = _list(d['locations']);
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
    _errors = [];
    _data = [];
    _existing = [];
    _defaultChanges = [];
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
      final req = http.MultipartRequest('POST', Uri.parse('${AppConfig.apiIm}/im_location/import/validate'))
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
          _defaultChanges = _list(d['default_changes']);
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
      final res = await http.post(Uri.parse('${AppConfig.apiIm}/im_location/import/confirm'), headers: h, body: jsonEncode({'rows': _data}));
      if (res.statusCode == 200) {
        setState(() {
          _result = jsonDecode(res.body) as Map<String, dynamic>;
          _confirming = false;
        });
        widget.onFieldsChanged();
        _loadTemplate();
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
      final r = await http.get(Uri.parse('${AppConfig.apiIm}/im_location/import/template/download?lang=${e ? 'en' : 'th'}'), headers: h);
      if (r.statusCode == 200) {
        await downloadFile(r.bodyBytes, 'im_location_template.xlsx');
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
        titleTh: 'นำเข้าผังตำแหน่งจัดเก็บ',
        titleEn: 'LocationImport',
        fileName: _file?.name ?? '',
        rows: [
          for (final x in _errors)
            for (final err in (x['errors'] as List? ?? const [])) ('', '${x['row'] ?? ''}', '${x['itemCode'] ?? ''}', '${err['column'] ?? ''}', '${err['message'] ?? ''}'),
        ],
      );

  String _n(Map<String, dynamic> r, String th, String en) => _isEnglish && '${r[en] ?? ''}'.trim().isNotEmpty ? '${r[en]}' : '${r[th] ?? ''}';

  List<ImKpi> _kpis() {
    final e = _isEnglish;
    final whs = {..._data.map((r) => r['warehouse_code']), ..._existing.map((r) => r['warehouse_code'])};
    final groups = _data.where((r) => r['location_type'] == 'GROUP').length;
    return [
      ImKpi(e ? 'Locations in file' : 'ตำแหน่งในไฟล์', '${_data.length + _errors.length + _existing.length}', e ? '${whs.length} warehouses' : '${whs.length} คลัง'),
      ImKpi(e ? 'Ready to import' : 'พร้อมนำเข้า', '${_data.length}', 'GROUP $groups · BIN ${_data.length - groups}', onTap: () => setState(() => _tab = 2)),
      ImKpi(e ? 'Invalid rows' : 'ข้อมูลผิด', '${_errors.length}', _errors.isEmpty ? (e ? 'every row is valid' : 'ทุกแถวถูกต้อง') : (e ? 'fix them in the file' : 'ต้องแก้ในไฟล์'),
          warn: _errors.isNotEmpty, onTap: () => setState(() => _tab = 0)),
      ImKpi(e ? 'Already exist' : 'มีอยู่แล้ว', '${_existing.length}', e ? 'skipped · usable as parents' : 'ระบบจะข้าม · ใช้เป็นตำแหน่งแม่ได้', onTap: () => setState(() => _tab = 3)),
      ImKpi(e ? 'Main location changes' : 'เปลี่ยนตำแหน่งหลัก', '${_defaultChanges.length}',
          _defaultChanges.isEmpty ? (e ? 'none' : 'ไม่มี') : _defaultChanges.map((d) => '${d['warehouse_code']}: ${d['old_code'] ?? '-'} > ${d['new_code']}').join(', '),
          warn: _defaultChanges.isNotEmpty, onTap: () => setState(() => _tab = 1)),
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
        KCol(e ? 'Location' : 'ตำแหน่ง', 2),
        KCol(e ? 'Column' : 'คอลัมน์', 3),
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

  // ผังหลังนำเข้า: ตำแหน่งเดิมของคลัง + ตำแหน่งใหม่จากไฟล์ (ต่อคลังที่อยู่ในไฟล์)
  Widget _treeCard() {
    final e = _isEnglish;
    final whCodes = <String>{..._data.map((r) => '${r['warehouse_code']}'), ..._existing.map((r) => '${r['warehouse_code']}')}.toList()..sort();
    final changes = {for (final d in _defaultChanges) '${d['warehouse_code']}': d};
    final out = <Widget>[];
    for (final wc in whCodes) {
      final wh = _warehouses.where((w) => '${w['code']}'.toUpperCase() == wc.toUpperCase()).firstOrNull;
      // โหนด: code -> (parentCode, type, name, isNew, isDefault)
      final nodes = <String, (String?, String, String, bool, bool)>{};
      final ex = _locations.where((l) => '${l['warehouse_code']}'.toUpperCase() == wc.toUpperCase()).toList();
      final byId = {for (final l in ex) l['id']: l};
      for (final l in ex) {
        final p = byId[l['parent_id']];
        nodes['${l['location_code']}'.toUpperCase()] = (p == null ? null : '${p['location_code']}'.toUpperCase(), '${l['location_type']}',
            _n(l, 'location_name', 'location_name_en'), false, l['is_default'] == true);
      }
      for (final r in _data.where((r) => '${r['warehouse_code']}' == wc)) {
        nodes['${r['location_code']}'.toUpperCase()] = ('${r['parent_code'] ?? ''}'.isEmpty ? null : '${r['parent_code']}'.toUpperCase(), '${r['location_type']}',
            _n(r, 'location_name', 'location_name_en'), true, r['is_default'] == true);
      }
      final ch = changes[wc];
      final kids = <String?, List<String>>{};
      for (final en in nodes.entries) {
        final p = en.value.$1 != null && nodes.containsKey(en.value.$1) ? en.value.$1 : null;
        kids.putIfAbsent(p, () => []).add(en.key);
      }
      for (final l in kids.values) {
        l.sort();
      }
      final newCount = nodes.values.where((v) => v.$4).length;
      out.add(Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 2),
        child: Text(
            '$wc ${wh == null ? '' : _n(wh, 'name_th', 'name_en')} · ${e ? '$newCount new of ${nodes.length}' : 'ใหม่ $newCount จาก ${nodes.length} ตำแหน่ง'}',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
      ));
      void walk(String? parent, int depth) {
        for (final code in kids[parent] ?? const <String>[]) {
          final v = nodes[code]!;
          final lostDefault = ch != null && v.$5 && !v.$4 && '${ch['new_code']}'.toUpperCase() != code;
          out.add(Padding(
            padding: EdgeInsets.only(left: 18.0 * (depth + 1), top: 2, bottom: 2),
            child: Wrap(spacing: 5, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('$code  ${v.$3}', style: const TextStyle(fontSize: 12.5)),
              ImKit.chip(v.$2, ImKit.ro, ImKit.ink2),
              if (v.$4) ImKit.chip(e ? 'new' : 'ใหม่', ImKit.okSoft, ImKit.ok),
              if (v.$5 && !lostDefault) ImKit.chip(e ? 'main location' : 'ตำแหน่งหลัก', ImKit.goldSoft, ImKit.amber),
              if (lostDefault) ImKit.chip(e ? 'no longer main' : 'เลิกเป็นตำแหน่งหลัก', ImKit.redSoft, ImKit.red),
            ]),
          ));
          if (depth < 12) walk(code, depth + 1);
        }
      }

      walk(null, 0);
    }
    return kCard(
      title: e ? 'Layout after import' : 'ผังหลังนำเข้า',
      count: e ? 'Location tree per warehouse · "new" = from this file' : 'ต้นไม้ตำแหน่งต่อคลัง · "ใหม่" = จากไฟล์นี้ ไม่มีป้าย = มีอยู่แล้ว',
      child: out.isEmpty ? kNote(e ? 'Nothing to show' : 'ไม่มีข้อมูล') : Column(crossAxisAlignment: CrossAxisAlignment.start, children: out),
    );
  }

  Widget _readyCard() {
    final e = _isEnglish;
    final shown = _data.take(500).toList();
    return kCard(
      title: e ? 'Ready to import' : 'พร้อมนำเข้า',
      count: _data.length > shown.length ? (e ? 'showing 500 of ${_data.length}' : 'แสดง 500 จาก ${_data.length}') : '',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Warehouse' : 'คลัง', 2),
        KCol(e ? 'Location' : 'ตำแหน่ง', 3),
        KCol(e ? 'Parent' : 'ตำแหน่งแม่', 3),
        KCol(e ? 'Type' : 'ชนิด', 2),
        KCol(e ? 'Name' : 'ชื่อ', 5),
        KCol(e ? 'Category' : 'หมวด', 2),
        KCol(e ? 'Main' : 'หลัก', 1),
        KCol(e ? 'Seq.' : 'ลำดับ', 1, num: true),
      ], [
        for (final r in shown)
          [
            kCell('${r['warehouse_code']}'),
            kCell('${r['location_code']}', bold: true, mono: true),
            kCell('${r['parent_code'] ?? ''}', mono: true),
            kCell('${r['location_type']}'),
            kCell(_n(r, 'location_name', 'location_name_en')),
            kCell('${r['category_code'] ?? ''}'),
            kCell(r['is_default'] == true ? (e ? 'Yes' : 'ใช่') : ''),
            kCell('${r['sort_order'] ?? ''}', mono: true),
          ],
      ], minWidth: 900, empty: e ? 'Nothing to import' : 'ไม่มีรายการ'),
    );
  }

  Widget _existingCard() {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Locations that already exist' : 'ตำแหน่งที่มีอยู่แล้ว',
      count: e ? 'Skipped at import — existing locations are not changed' : 'ตอนนำเข้าระบบจะข้าม ไม่แก้ตำแหน่งเดิม',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Row' : 'แถว', 1, num: true),
        KCol(e ? 'Warehouse' : 'คลัง', 2),
        KCol(e ? 'Location' : 'ตำแหน่ง', 3),
        KCol(e ? 'Type' : 'ชนิด', 2),
        KCol(e ? 'Name in system' : 'ชื่อในระบบ', 5),
      ], [
        for (final r in _existing.take(500))
          [
            kCell('${r['row'] ?? ''}', mono: true),
            kCell('${r['warehouse_code']}'),
            kCell('${r['location_code']}', bold: true, mono: true),
            kCell('${r['location_type'] ?? ''}'),
            kCell(_n(r, 'name', 'name_en'), color: ImKit.ink2),
          ],
      ], minWidth: 700, empty: e ? 'None' : 'ไม่มี'),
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
              ? 'Import $n new locations${_defaultChanges.isNotEmpty ? ' (main location changes in ${_defaultChanges.length} warehouses)' : ''}?'
              : 'นำเข้าตำแหน่งใหม่ $n ตำแหน่ง${_defaultChanges.isNotEmpty ? ' (เปลี่ยนตำแหน่งหลัก ${_defaultChanges.length} คลัง)' : ''} ใช่หรือไม่?',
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
              ? 'Imported ${r['imported'] ?? 0} locations · skipped ${r['skipped'] ?? 0}${errs.isEmpty ? '' : ' · ${errs.length} errors'}'
              : 'นำเข้าแล้ว ${r['imported'] ?? 0} ตำแหน่ง · ข้าม ${r['skipped'] ?? 0} ตำแหน่ง${errs.isEmpty ? '' : ' · ผิดพลาด ${errs.length} ตำแหน่ง'}',
          style: TextStyle(fontWeight: FontWeight.w600, color: errs.isEmpty ? ImKit.ok : ImKit.amber),
        ),
        for (final x in errs.take(20)) Text('${(x as Map)['item_code']}: ${x['message']}', style: const TextStyle(fontSize: 12, color: ImKit.red)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          kGhost(e ? 'Open Locations' : 'ไปหน้าผังตำแหน่ง', Icons.open_in_new, () => ImKit.openMenu(context, 'ImLocationScreen', 'ผังตำแหน่งจัดเก็บ', 'Storage locations', e)),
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
            ? 'A parent must be a GROUP in the same file or already in the system. Rows are imported in level order.'
            : 'ตำแหน่งแม่ต้องเป็นชนิด GROUP อยู่ในไฟล์เดียวกันหรือมีในระบบแล้ว ระบบนำเข้าเรียงตามระดับ',
        sheets: [
          for (final s in _sheets) ImportTemplateSheet('${(e && '${s['name_en'] ?? ''}'.isNotEmpty ? s['name_en'] : s['name']) ?? ''}', _list(s['columns'])),
        ],
        refs: [
          ImportRefGroup(e ? 'Warehouse (existing locations · main)' : 'คลัง (ตำแหน่งที่มีแล้ว · ตำแหน่งหลัก)', [
            for (final w in _warehouses) ('${w['code']} · ${w['location_count'] ?? 0}', '${_n(w, 'name_th', 'name_en')}${w['default_location'] == null ? '' : ' · ${w['default_location']}'}'),
          ]),
          ImportRefGroup(e ? 'Item category (BIN only)' : 'หมวดสินค้า (สำหรับช่อง BIN)', [for (final c in _categories) ('${c['code']}', _n(c, 'name_th', 'name_en'))]),
        ],
        onDownload: _downloadTemplate,
      ),
      detail: kPage(
        header: kHeaderBar(
          title: e ? 'Locations from file' : 'ผังตำแหน่งจากไฟล์',
          badges: [
            if (_file != null)
              Text('${_file!.name}${_checkedAt == null ? '' : ' · ${e ? 'checked' : 'ตรวจแล้ว'} ${DateFormat('dd/MM/yyyy HH:mm').format(_checkedAt!)}'}',
                  style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
          acts: [
            if (canImport)
              DocBarAction(e ? 'Import ${_data.length} locations' : 'นำเข้า ${_data.length} ตำแหน่ง', () => setState(() => _confirming = true),
                  fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
          ],
          busy: _importing,
        ),
        top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ImportSteps(isEnglish: e, current: step, subs: [
            _file?.name ?? 'xlsx / xls / csv',
            _validated ? (e ? '${_data.length + _errors.length + _existing.length} rows' : '${_data.length + _errors.length + _existing.length} แถว') : (e ? 'check the layout' : 'ตรวจผัง'),
            _validated
                ? (_errors.isNotEmpty
                    ? (e ? '${_errors.length} invalid' : 'ผิด ${_errors.length} แถว')
                    : (_existing.isNotEmpty ? (e ? 'skip ${_existing.length}' : 'ข้าม ${_existing.length}') : (e ? 'no errors' : 'ไม่มีข้อมูลผิด')))
                : '',
            _result != null ? (e ? 'done' : 'เสร็จแล้ว') : (e ? 'new locations only' : 'เฉพาะตำแหน่งใหม่'),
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
                      e ? 'Layout after import' : 'ผังหลังนำเข้า',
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
                    1 => _treeCard(),
                    2 => _readyCard(),
                    _ => _existingCard(),
                  },
                ])),
              ],
      ),
    );
  }
}
