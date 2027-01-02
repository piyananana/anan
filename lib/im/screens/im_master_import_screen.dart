// lib/im/screens/im_master_import_screen.dart — นำเข้าหมวดสินค้า / หน่วยนับ + อัตราแปลงมาตรฐาน (user 2027-01-02, project_import_review_2027_01)
//   หน้าจอเดียวใช้สองเมนู (kind = item_category | uom) บนชุดนำเข้ากลาง แบบเดียวกับนำเข้าผังตำแหน่ง
//   ซ้าย = คอลัมน์ในเทมเพลต + รหัสที่มีในระบบ / ขวา = 4 ขั้น, ไฟล์, ตัวเลขสรุป, แท็บ ข้อมูลผิด / พร้อมนำเข้า / มีอยู่แล้ว
//   รหัสที่มีอยู่แล้วระบบข้าม (ไม่แก้ของเดิม) และใช้เป็นหมวดแม่ / หน่วยอ้างอิงได้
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

class ImMasterImportScreen extends StatefulWidget {
  final String kind; // item_category | uom
  const ImMasterImportScreen({super.key, required this.kind});

  @override
  State<ImMasterImportScreen> createState() => _State();
}

class _State extends State<ImMasterImportScreen> with ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  bool get _isUom => widget.kind == 'uom';

  ImportFile? _file;
  List<Map<String, dynamic>> _sheets = [];
  Map<String, dynamic> _refs = {};
  Company? _company;
  String _userName = '';

  bool _validated = false;
  DateTime? _checkedAt;
  List<Map<String, dynamic>> _errors = [];
  List<Map<String, dynamic>> _data = [];
  List<Map<String, dynamic>> _existing = [];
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
      final r = await http.get(Uri.parse('${AppConfig.apiIm}/im_master_import/${widget.kind}/template'), headers: h);
      if (r.statusCode == 200 && mounted) {
        final d = jsonDecode(r.body) as Map<String, dynamic>;
        setState(() {
          _sheets = _list(d['sheets']);
          _refs = Map<String, dynamic>.from((d['refs'] as Map?) ?? const {});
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
      final req = http.MultipartRequest('POST', Uri.parse('${AppConfig.apiIm}/im_master_import/${widget.kind}/validate'))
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
      final res = await http.post(Uri.parse('${AppConfig.apiIm}/im_master_import/${widget.kind}/confirm'), headers: h, body: jsonEncode({'rows': _data}));
      if (res.statusCode == 200) {
        setState(() {
          _result = jsonDecode(res.body) as Map<String, dynamic>;
          _confirming = false;
        });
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
      final r = await http.get(Uri.parse('${AppConfig.apiIm}/im_master_import/${widget.kind}/template/download?lang=${e ? 'en' : 'th'}'), headers: h);
      if (r.statusCode == 200) {
        await downloadFile(r.bodyBytes, _isUom ? 'im_uom_template.xlsx' : 'im_item_category_template.xlsx');
      } else {
        _snack(e ? 'Failed to download template (${r.statusCode})' : 'ดาวน์โหลดเทมเพลตไม่สำเร็จ (${r.statusCode})', err: true);
      }
    } catch (ex) {
      _snack(e ? 'An error occurred: $ex' : 'เกิดข้อผิดพลาด: $ex', err: true);
    }
  }

  String get _titleTh => _isUom ? 'นำเข้าหน่วยนับ' : 'นำเข้าหมวดสินค้า';
  String get _titleEn => _isUom ? 'Import units of measure' : 'Import item categories';
  String get _unitTh => _isUom ? 'รายการ' : 'หมวด';

  Future<void> _errorsExcel() => importErrorsExcel(
        isEnglish: _isEnglish,
        company: _company?.displayName(_isEnglish) ?? '',
        userName: _userName,
        titleTh: _titleTh,
        titleEn: _isUom ? 'UomImport' : 'ItemCategoryImport',
        fileName: _file?.name ?? '',
        rows: [
          for (final x in _errors)
            for (final err in (x['errors'] as List? ?? const [])) ('${x['sheet'] ?? ''}', '${x['row'] ?? ''}', '${x['itemCode'] ?? ''}', '${err['column'] ?? ''}', '${err['message'] ?? ''}'),
        ],
      );

  String _n(Map<String, dynamic> r, String th, String en) => _isEnglish && '${r[en] ?? ''}'.trim().isNotEmpty ? '${r[en]}' : '${r[th] ?? ''}';

  Map<String, dynamic>? _sheet(String key) => _sheets.where((s) => s['key'] == key).firstOrNull;
  String _sheetName(Map<String, dynamic>? s) => s == null ? '' : '${(_isEnglish && '${s['name_en'] ?? ''}'.isNotEmpty ? s['name_en'] : s['name']) ?? ''}';

  List<ImKpi> _kpis() {
    final e = _isEnglish;
    final conv = _data.where((r) => r['sheet'] == 'conversions').length;
    return [
      ImKpi(e ? 'Rows in file' : 'แถวในไฟล์', '${_data.length + _errors.length + _existing.length}', _file?.name ?? ''),
      ImKpi(e ? 'Ready to import' : 'พร้อมนำเข้า', '${_data.length}',
          _isUom ? (e ? '${_data.length - conv} units · $conv conversions' : 'หน่วย ${_data.length - conv} · อัตราแปลง $conv') : (e ? 'new categories' : 'หมวดใหม่'),
          onTap: () => setState(() => _tab = 1)),
      ImKpi(e ? 'Invalid rows' : 'ข้อมูลผิด', '${_errors.length}', _errors.isEmpty ? (e ? 'every row is valid' : 'ทุกแถวถูกต้อง') : (e ? 'fix them in the file' : 'ต้องแก้ในไฟล์'),
          warn: _errors.isNotEmpty, onTap: () => setState(() => _tab = 0)),
      ImKpi(e ? 'Already exist' : 'มีอยู่แล้ว', '${_existing.length}', e ? 'skipped · usable as references' : 'ระบบจะข้าม · ใช้อ้างอิงได้', onTap: () => setState(() => _tab = 2)),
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
        if (_isUom) KCol(e ? 'Sheet' : 'Sheet', 2),
        KCol(e ? 'Row' : 'แถว', 1, num: true),
        KCol(e ? 'Code' : 'รหัส', 2),
        KCol(e ? 'Column' : 'คอลัมน์', 3),
        KCol(e ? 'Error' : 'ข้อผิดพลาด', 8),
      ], [
        for (final x in rows.take(500))
          [
            if (_isUom) kCell(_sheetName(_sheet(x.$1['sheet'] == 'conversions' ? 'conversions' : 'uoms'))),
            kCell('${x.$1['row'] ?? ''}', mono: true),
            kCell('${x.$1['itemCode'] ?? ''}', bold: true),
            ImKit.chip('${x.$2['column'] ?? ''}', ImKit.redSoft, ImKit.red),
            kCell('${x.$2['message'] ?? ''}'),
          ],
      ], minWidth: 760, empty: e ? 'No invalid rows' : 'ไม่มีข้อมูลผิด'),
    );
  }

  // ตารางพร้อมนำเข้า: คอลัมน์ตามเทมเพลตของแต่ละ sheet (ไม่เกิน 8 คอลัมน์แรก)
  Widget _readyTable(String sheetKey) {
    final e = _isEnglish;
    final s = _sheet(sheetKey);
    final cols = _list(s?['columns']).take(8).toList();
    final rows = _data.where((r) => (r['sheet'] ?? sheetKey) == sheetKey).take(500).toList();
    String label(Map<String, dynamic> c) {
      final l = '${(e && '${c['label_en'] ?? ''}'.isNotEmpty ? c['label_en'] : c['label']) ?? c['key']}';
      final i = l.indexOf(' (');
      return i > 0 ? l.substring(0, i) : l;
    }

    return kCard(
      title: '${e ? 'Ready to import' : 'พร้อมนำเข้า'} · ${_sheetName(s)}',
      count: '${rows.length}',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Row' : 'แถว', 1, num: true),
        for (final c in cols) KCol(label(c), 2),
      ], [
        for (final r in rows)
          [
            kCell('${r['row'] ?? ''}', mono: true),
            for (final c in cols)
              kCell(r[c['key']] == null ? '' : (r[c['key']] is bool ? (r[c['key']] == true ? 'Y' : 'N') : '${r[c['key']]}'), bold: c == cols.first),
          ],
      ], minWidth: 120.0 * (cols.length + 1), empty: e ? 'Nothing to import' : 'ไม่มีรายการ'),
    );
  }

  Widget _readyCard() => _isUom
      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_readyTable('uoms'), const SizedBox(height: 10), _readyTable('conversions')])
      : _readyTable('categories');

  Widget _existingCard() {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Already in the system' : 'มีอยู่แล้วในระบบ',
      count: e ? 'Skipped at import — existing records are not changed' : 'ตอนนำเข้าระบบจะข้าม ไม่แก้ข้อมูลเดิม',
      padding: EdgeInsets.zero,
      child: kTable([
        KCol(e ? 'Row' : 'แถว', 1, num: true),
        KCol(e ? 'Code' : 'รหัส', 3),
        KCol(e ? 'Type' : 'ชนิด', 2),
        KCol(e ? 'Name in system' : 'ชื่อในระบบ', 5),
      ], [
        for (final r in _existing.take(500))
          [
            kCell('${r['row'] ?? ''}', mono: true),
            kCell('${r['code']}', bold: true, mono: true),
            kCell('${r['type'] ?? ''}'),
            kCell(_n(r, 'name', 'name_en'), color: ImKit.ink2),
          ],
      ], minWidth: 700, empty: e ? 'None' : 'ไม่มี'),
    );
  }

  Widget _confirmCard() {
    final e = _isEnglish;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: ImKit.goldSoft, border: Border.all(color: const Color(0xFFF1D58F)), borderRadius: BorderRadius.circular(9)),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
        Text(e ? 'Import ${_data.length} rows?' : 'นำเข้า ${_data.length} $_unitTh ใช่หรือไม่?', style: const TextStyle(color: ImKit.amber, fontWeight: FontWeight.w600)),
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
              ? 'Imported ${r['imported'] ?? 0} · skipped ${r['skipped'] ?? 0}${errs.isEmpty ? '' : ' · ${errs.length} errors'}'
              : 'นำเข้าแล้ว ${r['imported'] ?? 0} $_unitTh · ข้าม ${r['skipped'] ?? 0}${errs.isEmpty ? '' : ' · ผิดพลาด ${errs.length}'}',
          style: TextStyle(fontWeight: FontWeight.w600, color: errs.isEmpty ? ImKit.ok : ImKit.amber),
        ),
        for (final x in errs.take(20)) Text('${(x as Map)['item_code']}: ${x['message']}', style: const TextStyle(fontSize: 12, color: ImKit.red)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          kGhost(
              _isUom ? (e ? 'Open Units of measure' : 'ไปหน้าหน่วยนับ') : (e ? 'Open Item categories' : 'ไปหน้าหมวดสินค้า'),
              Icons.open_in_new,
              () => _isUom
                  ? ImKit.openMenu(context, 'ImUomScreen', 'หน่วยนับ', 'Units of measure', e)
                  : ImKit.openMenu(context, 'ImItemCategoryScreen', 'หมวดสินค้า', 'Item categories', e)),
          kGhost(e ? 'Import another file' : 'นำเข้าไฟล์อื่น', Icons.restart_alt, _reset),
        ]),
      ]),
    );
  }

  List<ImportRefGroup> _refGroups() {
    final e = _isEnglish;
    if (_isUom) {
      return [
        ImportRefGroup(e ? 'Units in the system (type · decimals)' : 'หน่วยที่มีในระบบ (ประเภท · ทศนิยม)', [
          for (final u in _list(_refs['uoms'])) ('${u['code']}', '${_n(u, 'name_th', 'name_en')} · ${u['dimension']} · ${u['decimal_places']}'),
        ]),
        ImportRefGroup(e ? 'Standard conversions in the system' : 'อัตราแปลงมาตรฐานที่มีในระบบ', [
          for (final c in _list(_refs['conversions'])) ('${c['from_code']} → ${c['to_code']}', NumberFormat('#,##0.######').format((c['factor'] as num?) ?? 0)),
        ]),
      ];
    }
    return [
      ImportRefGroup(e ? 'Categories in the system (type · parent)' : 'หมวดที่มีในระบบ (ชนิด · หมวดแม่)', [
        for (final c in _list(_refs['categories'])) ('${c['code']}', '${_n(c, 'name_th', 'name_en')} · ${c['type']}${c['parent_code'] == null ? '' : ' · ${c['parent_code']}'}'),
      ]),
      ImportRefGroup(e ? 'Posting accounts' : 'บัญชีที่ลงรายการได้', [for (final a in _list(_refs['accounts'])) ('${a['code']}', _n(a, 'name_th', 'name_en'))]),
    ];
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
        note: _isUom
            ? (e
                ? 'Conversions may use units in the same file or already in the system; both units must be the same type.'
                : 'อัตราแปลงอ้างหน่วยในไฟล์เดียวกันหรือที่มีในระบบได้ ทั้งสองหน่วยต้องเป็นประเภทเดียวกัน')
            : (e
                ? 'A parent must be a HEADER in the same file or already in the system. Accounts are set on CATEGORY rows only.'
                : 'หมวดแม่ต้องเป็นชนิด HEADER อยู่ในไฟล์เดียวกันหรือมีในระบบแล้ว รหัสบัญชีตั้งได้เฉพาะหมวดชนิด CATEGORY'),
        sheets: [for (final s in _sheets) ImportTemplateSheet(_sheetName(s), _list(s['columns']))],
        refs: _refGroups(),
        onDownload: _downloadTemplate,
      ),
      detail: kPage(
        header: kHeaderBar(
          title: e ? _titleEn : _titleTh,
          badges: [
            if (_file != null)
              Text('${_file!.name}${_checkedAt == null ? '' : ' · ${e ? 'checked' : 'ตรวจแล้ว'} ${DateFormat('dd/MM/yyyy HH:mm').format(_checkedAt!)}'}',
                  style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
          acts: [
            if (canImport)
              DocBarAction(e ? 'Import ${_data.length} rows' : 'นำเข้า ${_data.length} $_unitTh', () => setState(() => _confirming = true),
                  fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
          ],
          busy: _importing,
        ),
        top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ImportSteps(isEnglish: e, current: step, subs: [
            _file?.name ?? 'xlsx / xls / csv',
            _validated ? (e ? '${_data.length + _errors.length + _existing.length} rows' : '${_data.length + _errors.length + _existing.length} แถว') : (e ? 'check the file' : 'ตรวจไฟล์'),
            _validated ? (_errors.isNotEmpty ? (e ? '${_errors.length} invalid' : 'ผิด ${_errors.length} แถว') : (e ? 'no errors' : 'ไม่มีข้อมูลผิด')) : '',
            _result != null ? (e ? 'done' : 'เสร็จแล้ว') : (e ? 'new records only' : 'เฉพาะรายการใหม่'),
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
