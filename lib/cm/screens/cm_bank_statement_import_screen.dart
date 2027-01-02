// lib/cm/screens/cm_bank_statement_import_screen.dart — นำเข้า Bank Statement (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 3)
//   ซ้าย: 1 บัญชีและไฟล์ (.csv .txt .xlsx) / 2 รูปแบบไฟล์ (จำแยกตามบัญชี — เลือกคอลัมน์จากหัวคอลัมน์) / 3 ช่วงและยอดยกมา
//   ขวา: ขั้นตอน + ตัวเลขสรุป + คำเตือน (ยอดยกมาไม่ตรงงวดก่อน, ช่วงวันที่ซ้อน) + ตารางผลตรวจทุกแถว
//   backend: POST /cm_bank_statement_import/check (ตรวจยอดคงเหลือต่อเนื่อง, ซ้ำกับ Statement เดิม, แถวไม่ถูกต้อง)
//            POST /cm_bank_statement_import (สร้างร่าง ข้ามแถวซ้ำ/ไม่ถูกต้อง + บันทึกรูปแบบไฟล์ของบัญชี)
//   หน้านี้เป็นตัวนำเข้าเดียวของระบบ — หน้า Bank Statement เปิดหน้านี้แทนหน้าต่างนำเข้าของตัวเอง (เดิมมีสองชุดที่ตั้งค่าไม่เหมือนกัน)
import 'dart:convert';
import 'package:excel/excel.dart' hide Border, TextSpan;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_import_kit.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../models/cm_bank_account.dart';
import '../services/cm_bank_account_service.dart';
import '../services/cm_bank_statement_service.dart';
import '../widgets/cm_report_kit.dart';

class CmBankStatementImportScreen extends StatefulWidget {
  const CmBankStatementImportScreen({super.key});
  @override
  State<CmBankStatementImportScreen> createState() => _State();
}

/// คอลัมน์ที่ต้องจับ (key ใน settings.cols)
const _colKeys = ['date', 'description', 'reference', 'withdrawal', 'deposit', 'amount', 'balance'];
const _dateFormats = ['dd/MM/yyyy', 'd/M/yyyy', 'dd-MM-yyyy', 'dd.MM.yyyy', 'yyyy-MM-dd', 'MM/dd/yyyy', 'dd/MM/yy'];

class _State extends State<CmBankStatementImportScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  final _svc = CmBankStatementService();
  bool _isEnglish = false;
  bool _loading = true, _checking = false, _importing = false;

  List<CmBankAccount> _accounts = [];
  int? _accId;
  String? _profileInfo; // วันที่/ผู้บันทึกรูปแบบไฟล์ล่าสุด

  // ไฟล์
  ImportFile? _file;
  List<List<String>> _grid = [];
  // รูปแบบไฟล์ (บันทึกเป็น settings ของบัญชีตอนนำเข้า)
  int _skipHeader = 1, _skipFooter = 0;
  String _delimiter = ',';
  String _dateFormat = 'dd/MM/yyyy';
  bool _buddhist = false;
  String _amountMode = 'SPLIT'; // SPLIT = ถอน/ฝากแยกคอลัมน์, SINGLE = คอลัมน์เดียว (+/-)
  bool _plusIsDeposit = true;
  final Map<String, int> _cols = {for (final k in _colKeys) k: -1};

  // ช่วงและยอดยกมา
  DateTime? _from, _to;
  final _openingCtrl = TextEditingController();
  bool _autoFilled = false; // ช่วง/ยอดยกมาเติมจากผลตรวจ — เปลี่ยนรูปแบบไฟล์แล้วล้างให้คำนวณใหม่

  // ผลตรวจ
  List<Map<String, dynamic>> _lines = [];
  Map<String, dynamic>? _summary;
  List<Map<String, dynamic>> _results = [];
  String _resultFilter = ''; // '' = ทั้งหมด / PROBLEM
  Map<String, dynamic>? _imported;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _openingCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final acc = await CmBankAccountService().fetchRows();
      _accounts = acc.where((a) => a.cmType == 'BANK' && a.isActive).toList()..sort((a, b) => a.accountCode.compareTo(b.accountCode));
      if (_accounts.isNotEmpty) await _pickAccount(_accounts.first.id);
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _loading = false);
  }

  void _err(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
  }

  CmBankAccount? get _acc => _accounts.where((a) => a.id == _accId).firstOrNull;

  Future<void> _pickAccount(int? id) async {
    setState(() {
      _accId = id;
      _profileInfo = null;
      _resetCheck();
    });
    if (id == null) return;
    try {
      final p = await _svc.fetchImportProfile(id);
      if (!mounted || _accId != id) return;
      if (p != null && p['settings'] is Map) {
        _applySettings(Map<String, dynamic>.from(p['settings'] as Map));
        final at = DateTime.tryParse('${p['updated_at'] ?? ''}')?.toLocal();
        _profileInfo = at == null ? '' : arDmy.format(at);
      }
      setState(_rebuildLines);
    } catch (ex) {
      _err('$ex');
    }
  }

  Map<String, dynamic> _settings() => {
        'skip_header': _skipHeader,
        'skip_footer': _skipFooter,
        'delimiter': _delimiter,
        'date_format': _dateFormat,
        'buddhist': _buddhist,
        'amount_mode': _amountMode,
        'plus_is_deposit': _plusIsDeposit,
        'cols': Map<String, int>.from(_cols),
        // หัวคอลัมน์ที่เลือก — ไฟล์ครั้งถัดไปที่ลำดับคอลัมน์เปลี่ยนจะหาจากชื่อหัวคอลัมน์ก่อน
        'col_headers': {for (final k in _colKeys) if ((_cols[k] ?? -1) >= 0) k: _headerName(_cols[k]!)},
      };

  void _applySettings(Map<String, dynamic> s) {
    _skipHeader = (s['skip_header'] as num?)?.toInt() ?? 1;
    _skipFooter = (s['skip_footer'] as num?)?.toInt() ?? 0;
    _delimiter = '${s['delimiter'] ?? ','}';
    _dateFormat = _dateFormats.contains(s['date_format']) ? '${s['date_format']}' : 'dd/MM/yyyy';
    _buddhist = s['buddhist'] == true;
    _amountMode = s['amount_mode'] == 'SINGLE' ? 'SINGLE' : 'SPLIT';
    _plusIsDeposit = s['plus_is_deposit'] != false;
    final cols = s['cols'] is Map ? Map<String, dynamic>.from(s['cols'] as Map) : const <String, dynamic>{};
    final heads = s['col_headers'] is Map ? Map<String, dynamic>.from(s['col_headers'] as Map) : const <String, dynamic>{};
    for (final k in _colKeys) {
      var idx = (cols[k] as num?)?.toInt() ?? -1;
      final h = '${heads[k] ?? ''}'.trim();
      if (h.isNotEmpty && _grid.isNotEmpty) {
        final found = _headerRow.indexWhere((x) => x.trim() == h);
        if (found >= 0) idx = found;
      }
      _cols[k] = idx;
    }
  }

  void _resetCheck() {
    _summary = null;
    _results = [];
    _imported = null;
  }

  // ── อ่านไฟล์ ────────────────────────────────────────────────────────────────

  Future<void> _pick() async {
    final pr = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['csv', 'txt', 'xlsx'], withData: true);
    final pf = pr?.files.firstOrNull;
    if (pf == null || pf.bytes == null) return;
    final f = ImportFile(pf.name, pf.bytes!, (pf.extension ?? '').toLowerCase());
    try {
      final grid = f.ext == 'xlsx' ? _readXlsx(f) : _readCsv(f);
      setState(() {
        _file = f;
        _grid = grid;
        _from = _to = null;
        _openingCtrl.clear();
        _resetCheck();
        // จับคอลัมน์ใหม่จากชื่อหัวคอลัมน์ที่จำไว้ (ถ้าลำดับคอลัมน์ในไฟล์เปลี่ยน)
        _applySettings(_settings());
        _rebuildLines();
      });
    } catch (ex) {
      _err(_isEnglish ? 'Cannot read the file: $ex' : 'อ่านไฟล์ไม่ได้: $ex');
    }
  }

  List<List<String>> _readXlsx(ImportFile f) {
    final ex = Excel.decodeBytes(f.bytes);
    final sheet = ex.tables.values.firstOrNull;
    if (sheet == null) return [];
    String cell(Data? d) {
      final v = d?.value;
      if (v == null) return '';
      if (v is DateCellValue) return '${v.year.toString().padLeft(4, '0')}-${v.month.toString().padLeft(2, '0')}-${v.day.toString().padLeft(2, '0')}';
      if (v is DateTimeCellValue) return '${v.year.toString().padLeft(4, '0')}-${v.month.toString().padLeft(2, '0')}-${v.day.toString().padLeft(2, '0')}';
      return v.toString().trim();
    }

    return [for (final r in sheet.rows) [for (final c in r) cell(c)]];
  }

  List<List<String>> _readCsv(ImportFile f) {
    final text = utf8.decode(f.bytes, allowMalformed: true).replaceFirst('﻿', '');
    final out = <List<String>>[];
    for (final line in text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')) {
      if (line.trim().isEmpty) continue;
      out.add(_splitLine(line, _delimiter == 'TAB' ? '\t' : _delimiter));
    }
    return out;
  }

  List<String> _splitLine(String line, String d) {
    final res = <String>[];
    var q = false;
    var cur = StringBuffer();
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') {
        if (q && i + 1 < line.length && line[i + 1] == '"') {
          cur.write('"');
          i++;
        } else {
          q = !q;
        }
      } else if (c == d && !q) {
        res.add(cur.toString().trim());
        cur = StringBuffer();
      } else {
        cur.write(c);
      }
    }
    res.add(cur.toString().trim());
    return res;
  }

  int get _colCount => _grid.fold<int>(0, (m, r) => r.length > m ? r.length : m);
  List<String> get _headerRow => _skipHeader > 0 && _grid.length >= _skipHeader ? _grid[_skipHeader - 1] : const [];
  String _letter(int i) => i < 26 ? String.fromCharCode(65 + i) : '${String.fromCharCode(64 + i ~/ 26)}${String.fromCharCode(65 + i % 26)}';
  String _headerName(int i) => i < _headerRow.length ? _headerRow[i].trim() : '';

  String? _parseDate(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    DateTime? d;
    final iso = RegExp(r'^\d{4}-\d{2}-\d{2}').firstMatch(s);
    if (iso != null) d = DateTime.tryParse(iso.group(0)!);
    if (d == null) {
      try {
        d = DateFormat(_dateFormat).parseStrict(s.split(' ').first);
      } catch (_) {
        try {
          d = DateFormat(_dateFormat).parseLoose(s);
        } catch (_) {}
      }
    }
    if (d == null) return null;
    var y = d.year;
    if (_dateFormat.endsWith('yy') && !_dateFormat.endsWith('yyyy') && y < 100) y += 2000;
    if (_buddhist || y > 2400) y -= 543; // ปี พ.ศ.
    if (_buddhist && y < 1900) y += 543; // ติ๊ก พ.ศ. แต่ไฟล์เป็น ค.ศ. อยู่แล้ว
    return '${y.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  double? _amt(String raw) {
    var s = raw.trim();
    if (s.isEmpty || s == '-') return null;
    final neg = s.startsWith('(') && s.endsWith(')') || s.endsWith('-');
    s = s.replaceAll(RegExp(r'[^0-9.\-]'), '');
    final v = double.tryParse(s);
    if (v == null) return null;
    return neg ? -v.abs() : v;
  }

  String _at(List<String> r, String k) {
    final i = _cols[k] ?? -1;
    return i >= 0 && i < r.length ? r[i] : '';
  }

  // แถวข้อมูล → บรรทัดที่ส่งไปตรวจ (แถวว่างทั้งแถวข้าม, แถวอื่นส่งทั้งหมดให้ backend ตัดสิน)
  void _rebuildLines() {
    _lines = [];
    if (_grid.isEmpty) return;
    final end = (_grid.length - _skipFooter).clamp(0, _grid.length);
    for (var i = _skipHeader.clamp(0, _grid.length); i < end; i++) {
      final r = _grid[i];
      if (r.every((c) => c.trim().isEmpty)) continue;
      double wd = 0, dep = 0;
      if (_amountMode == 'SINGLE') {
        final a = _amt(_at(r, 'amount')) ?? 0;
        final plus = a >= 0;
        if (plus == _plusIsDeposit) {
          dep = a.abs();
        } else {
          wd = a.abs();
        }
      } else {
        wd = (_amt(_at(r, 'withdrawal')) ?? 0).abs();
        dep = (_amt(_at(r, 'deposit')) ?? 0).abs();
      }
      _lines.add({
        'row': i + 1,
        'line_date': _parseDate(_at(r, 'date')),
        'description': _at(r, 'description'),
        'reference': _at(r, 'reference').isEmpty ? null : _at(r, 'reference'),
        'withdrawal_amount': wd,
        'deposit_amount': dep,
        'balance': (_cols['balance'] ?? -1) >= 0 ? _amt(_at(r, 'balance')) : null,
      });
    }
  }

  void _changed(VoidCallback f) => setState(() {
        f();
        if (_autoFilled) {
          _from = _to = null;
          _openingCtrl.clear();
          _autoFilled = false;
        }
        _resetCheck();
        _rebuildLines();
      });

  Map<String, dynamic> _body() => {
        'bank_account_id': _accId,
        if (_from != null) 'date_from': arYmd.format(_from!),
        if (_to != null) 'date_to': arYmd.format(_to!),
        if (_openingCtrl.text.trim().isNotEmpty) 'opening_balance': double.tryParse(_openingCtrl.text.replaceAll(',', '')),
        'lines': [for (final l in _lines) Map<String, dynamic>.from(l)..remove('row')],
      };

  Future<void> _check() async {
    final e = _isEnglish;
    if (_accId == null) return _err(e ? 'Please select a bank account' : 'กรุณาเลือกบัญชีธนาคาร');
    if (_file == null) return _err(e ? 'Please choose a file' : 'กรุณาเลือกไฟล์');
    if ((_cols['date'] ?? -1) < 0) return _err(e ? 'Please choose the date column' : 'กรุณาเลือกคอลัมน์วันที่');
    if (_amountMode == 'SINGLE' ? (_cols['amount'] ?? -1) < 0 : ((_cols['withdrawal'] ?? -1) < 0 && (_cols['deposit'] ?? -1) < 0)) {
      return _err(e ? 'Please choose the amount column(s)' : 'กรุณาเลือกคอลัมน์ยอดเงิน');
    }
    if (_lines.isEmpty) return _err(e ? 'No data rows in the file' : 'ไม่มีแถวข้อมูลในไฟล์');
    setState(() => _checking = true);
    try {
      final r = await _svc.checkImport(_body());
      if (!mounted) return;
      setState(() {
        _summary = Map<String, dynamic>.from(r['summary'] as Map);
        _results = [for (final x in (r['lines'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _imported = null;
        _autoFilled = _autoFilled || (_from == null && _to == null && _openingCtrl.text.trim().isEmpty);
        _from ??= parseDateOrNull(_summary!['date_from']);
        _to ??= parseDateOrNull(_summary!['date_to']);
        if (_openingCtrl.text.trim().isEmpty) _openingCtrl.text = arMoney.format(arNum(_summary!['opening_balance']));
      });
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _checking = false);
  }

  DateTime? parseDateOrNull(dynamic v) => v == null ? null : DateTime.tryParse('$v');

  Future<void> _import() async {
    final e = _isEnglish;
    if (!(MenuScope.of(context)?.canCreate ?? true)) return;
    final s = _summary;
    if (s == null) return;
    final take = _results.where((r) => r['status'] != 'DUPLICATE' && r['status'] != 'INVALID').length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(e ? 'Import statement' : 'นำเข้า Statement'),
        content: Text(e
            ? 'Create a draft statement for ${_acc?.accountCode} with $take line(s)?${(s['duplicate_count'] ?? 0) > 0 ? '\n${s['duplicate_count']} duplicate line(s) will be skipped.' : ''}'
            : 'สร้าง Statement ร่างของ ${_acc?.accountCode} จำนวน $take รายการ?${(s['duplicate_count'] ?? 0) > 0 ? '\nข้ามรายการซ้ำ ${s['duplicate_count']} รายการ' : ''}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(e ? 'Import' : 'นำเข้า')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _importing = true);
    try {
      final r = await _svc.importStatement({..._body(), 'file_name': _file?.name, 'profile': _settings()});
      if (!mounted) return;
      setState(() => _imported = r);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e ? 'Imported ${r['lines_imported']} line(s) as a draft statement' : 'นำเข้า ${r['lines_imported']} รายการเป็น Statement ร่างแล้ว'),
          backgroundColor: Colors.green.shade700));
    } catch (ex) {
      _err('$ex');
    }
    if (mounted) setState(() => _importing = false);
  }

  // ── UI ──────────────────────────────────────────────────────────────────────

  InputDecoration get _dec => const InputDecoration(border: OutlineInputBorder(), isDense: true, filled: true, fillColor: Colors.white);

  Widget _intField(String label, int value, ValueChanged<int> onChanged) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ReportLabel(label),
          TextFormField(
            key: ValueKey('$label$value${_accId ?? 0}'),
            initialValue: '$value',
            keyboardType: TextInputType.number,
            decoration: _dec,
            style: const TextStyle(fontSize: 13),
            onChanged: (v) => _changed(() => onChanged(int.tryParse(v) ?? 0)),
          ),
        ]),
      );

  Widget _colPicker(String key, String label) {
    final n = _colCount;
    final v = (_cols[key] ?? -1) < n ? (_cols[key] ?? -1) : -1;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ReportLabel(label),
      DropdownButtonFormField<int>(
        value: v,
        isExpanded: true,
        isDense: true,
        decoration: _dec,
        items: [
          DropdownMenuItem(value: -1, child: Text(_isEnglish ? '(none)' : '(ไม่มี)', style: const TextStyle(fontSize: 13, color: ImKit.ink3))),
          for (var i = 0; i < n; i++)
            DropdownMenuItem(
                value: i,
                child: Text(_headerName(i).isEmpty ? _letter(i) : '${_letter(i)}: ${_headerName(i)}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
        ],
        onChanged: (x) => _changed(() => _cols[key] = x ?? -1),
      ),
    ]);
  }

  List<Widget> _filters(bool e) => [
        ReportFilterCard(no: 1, title: e ? 'Account and file' : 'บัญชีและไฟล์', color: ImKit.gDoc, children: [
          ReportLabel(e ? 'Bank account' : 'บัญชีธนาคาร'),
          DropdownButtonFormField<int>(
            value: _accId,
            isExpanded: true,
            isDense: true,
            decoration: _dec,
            items: [for (final a in _accounts) DropdownMenuItem(value: a.id, child: Text('${a.accountCode} ${a.name(e)}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))],
            onChanged: (v) => _pickAccount(v),
          ),
          ReportLabel(e ? 'File' : 'ไฟล์'),
          Row(children: [
            Expanded(
                child: Text(_file?.name ?? (e ? 'No file chosen' : 'ยังไม่ได้เลือกไฟล์'),
                    overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _file == null ? ImKit.ink3 : null))),
            OutlinedButton.icon(onPressed: _pick, icon: const Icon(Icons.upload_file, size: 16), label: Text(e ? 'Choose' : 'เลือกไฟล์')),
          ]),
          Text(e ? 'Supports .csv .txt and Excel (.xlsx)' : 'รองรับ .csv .txt และ Excel (.xlsx)', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        ReportFilterCard(no: 2, title: e ? 'File layout' : 'รูปแบบไฟล์', color: ImKit.gFin, children: [
          if (_profileInfo != null)
            Text(e ? 'Saved layout of this account${_profileInfo!.isEmpty ? '' : ' (last used $_profileInfo)'}' : 'ใช้รูปแบบที่บันทึกไว้ของบัญชีนี้${_profileInfo!.isEmpty ? '' : ' (ใช้ล่าสุด $_profileInfo)'}',
                style: const TextStyle(fontSize: 11.5, color: ImKit.ok)),
          Row(children: [
            _intField(e ? 'Header rows' : 'ข้ามแถวหัว', _skipHeader, (v) => _skipHeader = v < 0 ? 0 : v),
            const SizedBox(width: 8),
            _intField(e ? 'Footer rows' : 'ข้ามแถวท้าย', _skipFooter, (v) => _skipFooter = v < 0 ? 0 : v),
          ]),
          if (_file != null && _file!.ext != 'xlsx') ...[
            ReportLabel(e ? 'Delimiter' : 'ตัวคั่น'),
            ReportSeg<String>(
                options: const [(',', ','), (';', ';'), ('TAB', 'Tab'), ('|', '|')],
                value: _delimiter,
                onChanged: (v) {
                  _delimiter = v;
                  if (_file != null) {
                    _grid = _readCsv(_file!);
                  }
                  _changed(() {});
                }),
          ],
          ReportLabel(e ? 'Date format' : 'รูปแบบวันที่'),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _dateFormat,
                isDense: true,
                decoration: _dec,
                items: [for (final f in _dateFormats) DropdownMenuItem(value: f, child: Text(f, style: const TextStyle(fontSize: 13)))],
                onChanged: (v) => _changed(() => _dateFormat = v ?? _dateFormat),
              ),
            ),
            const SizedBox(width: 6),
            ReportChip(e ? 'B.E.' : 'พ.ศ.', _buddhist, () => _changed(() => _buddhist = !_buddhist)),
          ]),
          ReportLabel(e ? 'Amount' : 'ยอดเงิน'),
          ReportSeg<String>(
              options: [('SPLIT', e ? 'Separate columns' : 'ถอน/ฝาก แยกคอลัมน์'), ('SINGLE', e ? 'One column (+/-)' : 'คอลัมน์เดียว (+/-)')],
              value: _amountMode,
              onChanged: (v) => _changed(() => _amountMode = v)),
          if (_grid.isEmpty)
            Text(e ? 'Choose a file to pick columns by their header' : 'เลือกไฟล์ก่อน แล้วเลือกคอลัมน์จากหัวคอลัมน์',
                style: const TextStyle(fontSize: 11.5, color: ImKit.ink3))
          else ...[
            _colPicker('date', e ? 'Date *' : 'วันที่ *'),
            _colPicker('description', e ? 'Description' : 'คำอธิบาย'),
            _colPicker('reference', e ? 'Reference' : 'เลขอ้างอิง'),
            if (_amountMode == 'SPLIT') ...[
              _colPicker('withdrawal', e ? 'Withdrawal' : 'ถอน'),
              _colPicker('deposit', e ? 'Deposit' : 'ฝาก'),
            ] else ...[
              _colPicker('amount', e ? 'Amount (+/-)' : 'ยอด (+/-)'),
              ReportSeg<bool>(
                  options: [(true, e ? '+ = deposit' : '+ = ฝาก'), (false, e ? '+ = withdrawal' : '+ = ถอน')],
                  value: _plusIsDeposit,
                  onChanged: (v) => _changed(() => _plusIsDeposit = v)),
            ],
            _colPicker('balance', e ? 'Balance' : 'ยอดคงเหลือ'),
          ],
        ]),
        ReportFilterCard(no: 3, title: e ? 'Statement period' : 'ช่วงของ Statement', color: ImKit.gParty, children: [
          Row(children: [
            Expanded(child: ArDateField(e ? 'From (file)' : 'ตั้งแต่ (ตามไฟล์)', _from, (d) => setState(() { _from = d; _resetCheck(); }), clearable: true)),
            const SizedBox(width: 6),
            Expanded(child: ArDateField(e ? 'To (file)' : 'ถึง (ตามไฟล์)', _to, (d) => setState(() { _to = d; _resetCheck(); }), clearable: true)),
          ]),
          ReportLabel(e ? 'Opening balance (blank = from the first row)' : 'ยอดยกมา (ว่าง = คำนวณจากแถวแรก)'),
          TextField(
            controller: _openingCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            textAlign: TextAlign.right,
            decoration: _dec,
            style: const TextStyle(fontSize: 13),
            onChanged: (_) => setState(_resetCheck),
          ),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Import Bank Statement' : 'นำเข้า Bank Statement'));
    final s = _summary;
    final take = _results.where((r) => r['status'] != 'DUPLICATE' && r['status'] != 'INVALID').length;
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ReportShell(
              title: title,
              condition: s == null ? '' : '${_acc?.accountCode ?? ''}  |  ${arDate(s['date_from'])} - ${arDate(s['date_to'])}',
              generating: _checking,
              onGenerate: _check,
              filters: _filters(e),
              actions: [
                if (s != null && _imported == null)
                  ReportBarButton(_importing ? (e ? 'Importing...' : 'กำลังนำเข้า...') : (e ? 'Import as draft ($take)' : 'นำเข้าเป็นร่าง ($take)'),
                      Icons.download_done, _importing || take == 0 || !(menu?.canCreate ?? true) ? null : _import),
              ],
              body: _accounts.isEmpty
                  ? Center(child: Text(e ? 'No active bank account' : 'ยังไม่มีบัญชีธนาคารที่ใช้งาน', style: const TextStyle(color: ImKit.ink2)))
                  : _content(e),
            ),
    );
  }

  Widget _content(bool e) {
    final s = _summary;
    final step = _imported != null ? 3 : (s != null ? 2 : (_file != null ? 1 : 0));
    final problems = s == null ? 0 : (arNum(s['duplicate_count']) + arNum(s['balance_break_count']) + arNum(s['invalid_count'])).toInt();
    return ListView(padding: const EdgeInsets.all(12), children: [
      ImportSteps(isEnglish: e, current: step, subs: [
        _file?.name ?? (e ? 'csv / xlsx' : 'csv / xlsx'),
        e ? '${_lines.length} row(s)' : '${_lines.length} แถว',
        s == null ? '' : (e ? '$problems issue(s)' : 'พบ $problems ปัญหา'),
        _imported == null ? (e ? 'as draft' : 'เป็นร่าง') : (e ? 'done' : 'เสร็จแล้ว'),
      ]),
      const SizedBox(height: 10),
      if (s == null)
        _hint(e)
      else ...[
        if (_imported != null) _importedCard(e),
        _kpis(e, s),
        const SizedBox(height: 8),
        ..._warnings(e, s),
        _table(e),
      ],
    ]);
  }

  Widget _hint(bool e) => Container(
        padding: const EdgeInsets.all(24),
        alignment: Alignment.center,
        child: Text(
            _file == null
                ? (e ? 'Choose the account and file, then press Generate to check' : 'เลือกบัญชีและไฟล์ แล้วกด "ประมวลผล" เพื่อตรวจข้อมูลก่อนนำเข้า')
                : (e ? '${_lines.length} data row(s) read — set the columns and press Generate to check' : 'อ่านได้ ${_lines.length} แถว — ตั้งค่าคอลัมน์แล้วกด "ประมวลผล" เพื่อตรวจ'),
            style: const TextStyle(color: ImKit.ink2)),
      );

  Widget _importedCard(bool e) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: ImKit.okSoft, border: Border.all(color: const Color(0xFFB7DCC4)), borderRadius: BorderRadius.circular(8)),
        child: Row(children: [
          const Icon(Icons.check_circle, color: ImKit.ok),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
                e
                    ? 'Draft statement created: ${_imported!['lines_imported']} line(s) imported, ${_imported!['duplicates_skipped']} duplicate(s) and ${_imported!['invalid_skipped']} invalid row(s) skipped. Check and confirm it on the Bank Statement screen.'
                    : 'สร้าง Statement ร่างแล้ว: นำเข้า ${_imported!['lines_imported']} รายการ ข้ามรายการซ้ำ ${_imported!['duplicates_skipped']} และแถวไม่ถูกต้อง ${_imported!['invalid_skipped']} — ตรวจและยืนยันที่หน้า Bank Statement',
                style: const TextStyle(fontSize: 13)),
          ),
          TextButton(
              onPressed: () => ImKit.openMenu(context, 'CmBankStatementScreen', 'Bank Statement', 'Bank Statement', e),
              child: Text(e ? 'Open Bank Statement' : 'เปิดหน้า Bank Statement')),
        ]),
      );

  Widget _kpis(bool e, Map<String, dynamic> s) {
    final diff = arNum(s['difference']);
    return ReportKpiRow([
      ImKpi(e ? 'Lines' : 'รายการ', '${arNum(s['deposit_count']).toInt() + arNum(s['withdrawal_count']).toInt()}',
          e ? 'deposit ${s['deposit_count']} / withdrawal ${s['withdrawal_count']}' : 'ฝาก ${s['deposit_count']} · ถอน ${s['withdrawal_count']}'),
      ImKpi(e ? 'Deposit / Withdrawal' : 'ฝาก / ถอน', arMoney.format(arNum(s['total_deposit'])), '${e ? 'withdrawal' : 'ถอน'} ${arMoney.format(arNum(s['total_withdrawal']))}'),
      ImKpi(e ? 'Closing per file' : 'ยอดปิดตามไฟล์', arMoney.format(arNum(s['closing_balance'])),
          diff.abs() < 0.005 ? (e ? 'opening + deposit - withdrawal matches' : 'ยกมา + ฝาก − ถอน ตรงกัน') : '${e ? 'difference' : 'ผลต่าง'} ${arMoney.format(diff)}',
          warn: diff.abs() >= 0.005),
      ImKpi(e ? 'Issues' : 'ปัญหาที่พบ',
          '${(arNum(s['balance_break_count']) + arNum(s['duplicate_count']) + arNum(s['invalid_count'])).toInt()}',
          e
              ? 'balance ${s['balance_break_count']} · duplicate ${s['duplicate_count']} · invalid ${s['invalid_count']}'
              : 'คงเหลือไม่ต่อเนื่อง ${s['balance_break_count']} · ซ้ำ ${s['duplicate_count']} · ไม่ถูกต้อง ${s['invalid_count']}',
          warn: arNum(s['balance_break_count']) + arNum(s['duplicate_count']) + arNum(s['invalid_count']) > 0,
          onTap: () => setState(() => _resultFilter = _resultFilter == 'PROBLEM' ? '' : 'PROBLEM')),
    ]);
  }

  Widget _note(IconData icon, Color fg, Color bg, String text) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
        child: Row(children: [Icon(icon, size: 16, color: fg), const SizedBox(width: 8), Expanded(child: Text(text, style: TextStyle(fontSize: 12.5, color: fg)))]),
      );

  List<Widget> _warnings(bool e, Map<String, dynamic> s) {
    final out = <Widget>[];
    final prev = s['prev_closing_balance'];
    if (prev != null) {
      final match = s['opening_matches_prev'] == true;
      out.add(_note(match ? Icons.check_circle_outline : Icons.warning_amber, match ? ImKit.ok : ImKit.amber, match ? ImKit.okSoft : ImKit.goldSoft,
          e
              ? 'Opening ${arMoney.format(arNum(s['opening_balance']))} ${match ? 'matches' : 'does not match'} the closing balance of the previous statement (${arDate(s['prev_statement_date_to'])}: ${arMoney.format(arNum(prev))})'
              : 'ยอดยกมา ${arMoney.format(arNum(s['opening_balance']))} ${match ? 'ตรงกับ' : 'ไม่ตรงกับ'}ยอดปิดของ Statement ก่อนหน้า (${arDate(s['prev_statement_date_to'])}: ${arMoney.format(arNum(prev))})'));
    }
    // Statement ฉบับแรกของบัญชี: เทียบกับยอดยกมาธนาคาร (2027-01-02)
    final cmOpen = s['cm_opening_balance'];
    if (prev == null && cmOpen != null) {
      final match = s['opening_matches_cm'] == true;
      out.add(_note(match ? Icons.check_circle_outline : Icons.warning_amber, match ? ImKit.ok : ImKit.amber, match ? ImKit.okSoft : ImKit.goldSoft,
          e
              ? 'Opening ${arMoney.format(arNum(s['opening_balance']))} ${match ? 'matches' : 'does not match'} the bank opening balance (${arDate(s['cm_opening_as_of'])}: ${arMoney.format(arNum(cmOpen))})'
              : 'ยอดยกมา ${arMoney.format(arNum(s['opening_balance']))} ${match ? 'ตรงกับ' : 'ไม่ตรงกับ'}ยอดยกมาธนาคาร (${arDate(s['cm_opening_as_of'])}: ${arMoney.format(arNum(cmOpen))})'));
      final before = (s['lines_before_cm_opening'] as num?)?.toInt() ?? 0;
      if (before > 0) {
        out.add(_note(Icons.warning_amber, ImKit.amber, ImKit.goldSoft,
            e
                ? '$before line(s) are dated on or before the opening balance date (${arDate(s['cm_opening_as_of'])}) — they are already in the opening balance and will not be matched'
                : 'มี $before รายการลงวันที่ก่อนหรือตรงกับวันที่ยอดยกมาธนาคาร (${arDate(s['cm_opening_as_of'])}) — รวมอยู่ในยอดยกมาแล้ว และจะไม่ถูกกระทบยอด'));
      }
    }
    final ov = (s['overlaps'] as List? ?? const []);
    if (ov.isNotEmpty) {
      final txt = ov.map((o) => '${arDate((o as Map)['statement_date_from'])} - ${arDate(o['statement_date_to'])}').join(', ');
      out.add(_note(Icons.warning_amber, ImKit.amber, ImKit.goldSoft,
          e
              ? 'This period overlaps other statements of this account ($txt) — only lines that are not duplicates will be imported'
              : 'ช่วงวันที่นี้ซ้อนกับ Statement อื่นของบัญชีนี้ ($txt) — จะนำเข้าเฉพาะรายการที่ไม่ซ้ำ'));
    } else {
      out.add(_note(Icons.check_circle_outline, ImKit.ok, ImKit.okSoft,
          e ? 'This period does not overlap other statements of this account' : 'ช่วงวันที่นี้ไม่ซ้อนกับ Statement อื่นของบัญชีนี้'));
    }
    return out;
  }

  (String, Color, Color) _resultChip(Map<String, dynamic> r, bool e) => switch (r['status']) {
        'OK' => (e ? 'OK' : 'ผ่าน', ImKit.ok, ImKit.okSoft),
        'DUPLICATE' => (e ? 'Duplicate - ${r['dup_statement_label'] ?? ''}' : 'ซ้ำ - ${r['dup_statement_label'] ?? ''}', ImKit.amber, ImKit.goldSoft),
        'BALANCE' => (
            e ? 'Balance should be ${arMoney.format(arNum(r['expected_balance']))}' : 'คงเหลือควรเป็น ${arMoney.format(arNum(r['expected_balance']))}',
            ImKit.amber,
            ImKit.goldSoft
          ),
        _ => (
            switch (r['message']) {
              'NO_DATE' => e ? 'No/invalid date - skipped' : 'ไม่มีวันที่/อ่านไม่ได้ - ไม่นำเข้า',
              'NO_AMOUNT' => e ? 'No amount - skipped' : 'ไม่มียอด - ไม่นำเข้า',
              'BOTH_AMOUNTS' => e ? 'Both deposit and withdrawal - skipped' : 'มีทั้งฝากและถอน - ไม่นำเข้า',
              _ => e ? 'Invalid - skipped' : 'ไม่ถูกต้อง - ไม่นำเข้า',
            },
            ImKit.red,
            ImKit.redSoft
          ),
      };

  Widget _card({required String title, Widget? trailing, required Widget child}) => Container(
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(children: [
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5))),
              if (trailing != null) trailing,
            ]),
          ),
          child,
        ]),
      );

  Widget _table(bool e) {
    final rows = <(Map<String, dynamic>, Map<String, dynamic>)>[];
    for (var i = 0; i < _lines.length && i < _results.length; i++) {
      if (_resultFilter == 'PROBLEM' && _results[i]['status'] == 'OK') continue;
      rows.add((_lines[i], _results[i]));
    }
    const cols = [('row', 50.0), ('date', 92.0), ('desc', 240.0), ('ref', 130.0), ('wd', 110.0), ('dep', 110.0), ('bal', 120.0), ('res', 260.0)];
    final w = cols.fold<double>(0, (t, c) => t + c.$2) + 16;
    Widget cell(String t, double width, {bool right = false, bool head = false, Color? color}) => SizedBox(
          width: width,
          child: Text(t,
              textAlign: right ? TextAlign.right : TextAlign.left,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, fontWeight: head ? FontWeight.w600 : null, color: head ? ImKit.ink2 : color)),
        );
    String money(dynamic v) => v == null || arNum(v) == 0 ? '' : arMoney.format(arNum(v));
    return _card(
      title: e ? 'Check result' : 'ผลตรวจ',
      trailing: Wrap(spacing: 4, children: [
        ReportChip(e ? 'All' : 'ทั้งหมด', _resultFilter == '', () => setState(() => _resultFilter = '')),
        ReportChip(e ? 'Issues only' : 'เฉพาะที่มีปัญหา', _resultFilter == 'PROBLEM', () => setState(() => _resultFilter = 'PROBLEM')),
      ]),
      child: ImHScroll(
        width: w,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: const Color(0xFFF6F8FA),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(children: [
              cell(e ? 'Row' : 'แถว', 50, head: true),
              cell(e ? 'Date' : 'วันที่', 92, head: true),
              cell(e ? 'Description' : 'คำอธิบาย', 240, head: true),
              cell(e ? 'Reference' : 'เลขอ้างอิง', 130, head: true),
              cell(e ? 'Withdrawal' : 'ถอน', 110, head: true, right: true),
              cell(e ? 'Deposit' : 'ฝาก', 110, head: true, right: true),
              cell(e ? 'Balance' : 'คงเหลือ', 120, head: true, right: true),
              const SizedBox(width: 12),
              cell(e ? 'Result' : 'ผลตรวจ', 248, head: true),
            ]),
          ),
          if (rows.isEmpty)
            Padding(padding: const EdgeInsets.all(16), child: Text(e ? 'No rows' : 'ไม่มีรายการ', style: const TextStyle(color: ImKit.ink3))),
          for (final (l, r) in rows)
            Container(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: ImKit.line))),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: Row(children: [
                cell('${l['row']}', 50, color: ImKit.ink3),
                cell(l['line_date'] == null ? '-' : arDate(l['line_date']), 92),
                cell('${l['description'] ?? ''}', 240),
                cell('${l['reference'] ?? ''}', 130),
                cell(money(l['withdrawal_amount']), 110, right: true),
                cell(money(l['deposit_amount']), 110, right: true),
                cell(l['balance'] == null ? '' : arMoney.format(arNum(l['balance'])), 120, right: true),
                const SizedBox(width: 12),
                SizedBox(
                  width: 248,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Builder(builder: (_) {
                      final (t, fg, bg) = _resultChip(r, e);
                      return ImKit.chip(t, bg, fg);
                    }),
                  ),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}
