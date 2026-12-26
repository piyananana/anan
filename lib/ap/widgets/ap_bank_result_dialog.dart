import 'dart:convert';
import 'package:excel/excel.dart' hide Border, TextSpan;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/widgets/sa_document_reverse_widgets.dart';
import '../services/ap_payment_release_service.dart';

/// ผลการโอนของไฟล์โอนหนึ่งไฟล์ — เฟส 4 การจ่ายชำระใหม่ (2026-12-26)
///   บันทึกเองทีละรายการ หรือนำเข้าไฟล์ผลจากธนาคาร (CSV/TXT/XLSX) แล้วจับคู่กับรายการในไฟล์
///   สำเร็จ = เคลียร์รายการจ่ายใน CM · ไม่สำเร็จ = ปลดล็อก (สร้างไฟล์ใหม่ได้) หรือ "คืนเป็นรอจ่าย" (ยกเลิกใบจ่ายชำระ)
/// คืน true เมื่อมีการเปลี่ยนแปลง (ให้หน้าหลักโหลดใหม่)
Future<bool?> showBankResultDialog(BuildContext context, {required int fileId, required bool isEnglish, required bool canEdit}) =>
    showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BankResultDialog(fileId: fileId, isEnglish: isEnglish, canEdit: canEdit),
    );

class _BankResultDialog extends StatefulWidget {
  final int fileId;
  final bool isEnglish;
  final bool canEdit;
  const _BankResultDialog({required this.fileId, required this.isEnglish, required this.canEdit});

  @override
  State<_BankResultDialog> createState() => _BankResultDialogState();
}

// ช่องของไฟล์ผลที่ต้องเลือกคอลัมน์
const _fields = ['ref', 'account', 'amount', 'status', 'note'];

class _BankResultDialogState extends State<_BankResultDialog> with ImMasterKit {
  final _svc = ApPaymentReleaseService();
  static final _money = NumberFormat('#,##0.00');
  static final _ymd = DateFormat('yyyy-MM-dd');
  static final _dmy = DateFormat('dd/MM/yyyy');

  bool _loading = true;
  bool _busy = false;
  bool _changed = false;
  Map<String, dynamic> _file = const {};
  List<Map<String, dynamic>> _lines = [];
  Map<String, dynamic>? _savedMap;
  DateTime _date = DateTime.now();

  // นำเข้าไฟล์ผล
  String? _fileName;
  List<List<String>> _grid = [];
  final Map<String, int> _cols = {for (final f in _fields) f: -1};
  int _skip = 1;
  final _okCtrl = TextEditingController(text: 'SUCCESS,COMPLETE,COMPLETED,OK,Y,00,สำเร็จ');
  List<Map<String, dynamic>>? _matches; // ผลจับคู่จาก server

  bool get _e => widget.isEnglish;
  @override
  bool get kitEnglish => widget.isEnglish;
  @override
  bool get kitReadOnly => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _okCtrl.dispose();
    super.dispose();
  }

  double _n(dynamic v) => double.tryParse('${v ?? 0}') ?? 0;

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await _svc.fetchFileLines(widget.fileId);
      if (!mounted) return;
      setState(() {
        _file = (r['file'] as Map<String, dynamic>?) ?? const {};
        _lines = [for (final x in (r['lines'] as List? ?? const [])) x as Map<String, dynamic>];
        _savedMap = r['result_map'] as Map<String, dynamic>?;
      });
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg.replaceFirst('Exception: ', '')), backgroundColor: error ? Colors.red : null, duration: Duration(seconds: error ? 6 : 3)));
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _active => _file['status'] == 'Active';

  // ── บันทึกเอง ───────────────────────────────────────────────────────────
  Future<void> _save(List<Map<String, dynamic>> items) => _run(() async {
        final r = await _svc.saveResults(widget.fileId, _ymd.format(_date), items);
        _changed = true;
        _snack('${r['message'] ?? ''}');
        _matches = null;
        await _load();
      });

  Future<void> _markOne(Map<String, dynamic> l, bool ok) async {
    String? note;
    if (!ok) {
      note = await showDocReasonDialog(context,
          isEnglish: _e,
          title: _e ? 'Transfer failed' : 'โอนไม่สำเร็จ',
          message: '${l['ap_doc_no'] ?? ''} · ${l['payee_name_th'] ?? ''} · ${_money.format(_n(l['amount_lc']))}',
          confirmLabel: _e ? 'Save' : 'บันทึก');
      if (note == null) return;
    }
    await _save([
      {'line_id': l['line_id'], 'status': ok ? 'Success' : 'Failed', if (note != null) 'note': note}
    ]);
  }

  Future<void> _allSuccess() async {
    final open = _lines.where((l) => l['result_status'] == null && l['payment_status'] != 'Voided').toList();
    if (open.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_e ? 'Mark all as successful' : 'บันทึกว่าโอนสำเร็จทั้งหมด'),
        content: Text(_e
            ? '${open.length} rows without a result will be marked successful on ${_dmy.format(_date)} and their payments cleared in CM.'
            : 'รายการที่ยังไม่มีผล ${open.length} รายการ จะบันทึกว่าโอนสำเร็จ ณ วันที่ ${_dmy.format(_date)} และเคลียร์รายการจ่ายใน CM'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_e ? 'Back' : 'กลับ')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(_e ? 'Confirm' : 'ยืนยัน')),
        ],
      ),
    );
    if (ok != true) return;
    await _save([for (final l in open) {'line_id': l['line_id'], 'status': 'Success'}]);
  }

  Future<void> _clear(Map<String, dynamic> l) => _run(() async {
        await _svc.clearLineResult(l['line_id'] as int);
        _changed = true;
        _snack(_e ? 'Result cleared' : 'ล้างผลแล้ว');
        await _load();
      });

  Future<void> _returnToOpen(Map<String, dynamic> l) async {
    final reason = await showDocReasonDialog(context,
        isEnglish: _e,
        title: _e ? 'Return bills to unpaid' : 'คืนเป็นรอจ่าย',
        message: _e
            ? 'Voids payment ${l['ap_doc_no']}. Its bills get their balance back and can be picked into the next payment run.'
            : 'ยกเลิกใบจ่ายชำระ ${l['ap_doc_no']} ใบตั้งหนี้จะได้ยอดคงค้างคืน และเลือกเข้าใบขออนุมัติจ่ายรอบถัดไปได้',
        confirmLabel: _e ? 'Void payment' : 'ยกเลิกใบจ่ายชำระ');
    if (reason == null) return;
    await _run(() async {
      final r = await _svc.returnLineToOpen(l['line_id'] as int, reason);
      _changed = true;
      _snack('${r['message'] ?? ''}');
      await _load();
    });
  }

  // ── นำเข้าไฟล์ผล ───────────────────────────────────────────────────────
  Future<void> _pick() async {
    final pr = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['csv', 'txt', 'xlsx'], withData: true);
    final pf = pr?.files.firstOrNull;
    if (pf == null || pf.bytes == null) return;
    try {
      final ext = (pf.extension ?? '').toLowerCase();
      final grid = ext == 'xlsx' ? _readXlsx(pf.bytes!) : _readCsv(pf.bytes!);
      setState(() {
        _fileName = pf.name;
        _grid = grid;
        _matches = null;
        _applyMap(_savedMap);
      });
    } catch (err) {
      _snack(_e ? 'Cannot read the file: $err' : 'อ่านไฟล์ไม่ได้: $err', error: true);
    }
  }

  void _applyMap(Map<String, dynamic>? m) {
    if (m == null) return;
    for (final f in _fields) {
      final v = (m[f] as num?)?.toInt() ?? -1;
      _cols[f] = v < _colCount ? v : -1;
    }
    _skip = (m['skip'] as num?)?.toInt() ?? _skip;
    final ok = '${m['ok_values'] ?? ''}'.trim();
    if (ok.isNotEmpty) _okCtrl.text = ok;
  }

  List<List<String>> _readXlsx(List<int> bytes) {
    final ex = Excel.decodeBytes(bytes);
    final sheet = ex.tables.values.firstOrNull;
    if (sheet == null) return [];
    String cell(Data? d) => d?.value == null ? '' : d!.value.toString().trim();
    return [for (final r in sheet.rows) [for (final c in r) cell(c)]];
  }

  List<List<String>> _readCsv(List<int> bytes) {
    final text = utf8.decode(bytes, allowMalformed: true).replaceFirst('﻿', '');
    final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return [];
    // ตัวคั่นที่พบมากที่สุดในบรรทัดแรก
    final first = lines.first;
    final d = [',', '\t', ';', '|'].reduce((a, b) => first.split(a).length >= first.split(b).length ? a : b);
    return [for (final l in lines) _split(l, d)];
  }

  List<String> _split(String line, String d) {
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
  String _letter(int i) => i < 26 ? String.fromCharCode(65 + i) : '${String.fromCharCode(64 + i ~/ 26)}${String.fromCharCode(65 + i % 26)}';
  String _colLabel(int i) {
    final head = _skip > 0 && _grid.length >= _skip && i < _grid[_skip - 1].length ? _grid[_skip - 1][i] : '';
    final sample = _grid.length > _skip && i < _grid[_skip].length ? _grid[_skip][i] : '';
    final t = head.isNotEmpty ? head : sample;
    return '${_letter(i)}${t.isEmpty ? '' : '  ${t.length > 24 ? '${t.substring(0, 24)}...' : t}'}';
  }

  String _at(List<String> r, String f) {
    final i = _cols[f] ?? -1;
    return i >= 0 && i < r.length ? r[i].trim() : '';
  }

  List<Map<String, dynamic>> _rows() {
    final okVals = _okCtrl.text.split(',').map((x) => x.trim().toUpperCase()).where((x) => x.isNotEmpty).toSet();
    final out = <Map<String, dynamic>>[];
    for (final r in _grid.skip(_skip)) {
      final ref = _at(r, 'ref');
      final acc = _at(r, 'account');
      final amtRaw = _at(r, 'amount').replaceAll(',', '').replaceAll(' ', '');
      if (ref.isEmpty && acc.isEmpty && amtRaw.isEmpty) continue;
      final st = _at(r, 'status').toUpperCase();
      out.add({
        'ref': ref,
        'account': acc,
        'amount': double.tryParse(amtRaw),
        // ไม่ได้เลือกคอลัมน์สถานะ = ทุกแถวในไฟล์คือรายการที่โอนสำเร็จ
        'ok': (_cols['status'] ?? -1) < 0 || okVals.contains(st),
        'note': [if (st.isNotEmpty && !okVals.contains(st)) _at(r, 'status'), _at(r, 'note')].where((x) => x.isNotEmpty).join(' '),
      });
    }
    return out;
  }

  Future<void> _match() async {
    if ((_cols['ref'] ?? -1) < 0 && ((_cols['account'] ?? -1) < 0 || (_cols['amount'] ?? -1) < 0)) {
      _snack(_e ? 'Pick the reference column, or both account and amount columns' : 'เลือกคอลัมน์เลขที่อ้างอิง หรือทั้งคอลัมน์เลขบัญชีและยอดเงิน', error: true);
      return;
    }
    final rows = _rows();
    if (rows.isEmpty) {
      _snack(_e ? 'No data rows' : 'ไม่พบแถวข้อมูล', error: true);
      return;
    }
    await _run(() async {
      final r = await _svc.matchResults(widget.fileId, rows, mapping: {..._cols, 'skip': _skip, 'ok_values': _okCtrl.text.trim()});
      _savedMap = {..._cols, 'skip': _skip, 'ok_values': _okCtrl.text.trim()};
      setState(() => _matches = [
            for (final m in (r['matches'] as List? ?? const []))
              {...(m as Map<String, dynamic>), 'row': rows[(m['index'] as num).toInt()]}
          ]);
    });
  }

  Future<void> _saveMatched() async {
    final ms = (_matches ?? const []).where((m) => m['line_id'] != null).toList();
    final already = {for (final l in _lines) if (l['result_status'] != null) l['line_id']};
    final items = [
      for (final m in ms)
        if (!already.contains(m['line_id']))
          {
            'line_id': m['line_id'],
            'status': m['status'],
            if ('${m['ref'] ?? ''}'.isNotEmpty) 'ref': m['ref'],
            if ('${m['note'] ?? ''}'.isNotEmpty) 'note': m['note'],
          }
    ];
    if (items.isEmpty) {
      _snack(_e ? 'Nothing new to save' : 'ไม่มีรายการใหม่ที่จะบันทึก', error: true);
      return;
    }
    await _save(items);
    if (mounted) setState(() => _grid = []);
  }

  // ── ส่วนแสดงผล ───────────────────────────────────────────────────────────
  Widget _btn(String label, IconData icon, VoidCallback? onTap, {Color? color}) => TextButton.icon(
        onPressed: _busy || !widget.canEdit ? null : onTap,
        icon: Icon(icon, size: 16, color: onTap == null ? null : color),
        label: Text(label, style: TextStyle(fontSize: 12.5, color: onTap == null ? null : color)),
        style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)),
      );

  Widget _resultChip(Map<String, dynamic> l) {
    final note = [l['result_note'], l['result_ref'], l['result_by']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ');
    final chip = switch ('${l['result_status'] ?? ''}') {
      'Success' => ImKit.chip(_e ? 'Successful' : 'สำเร็จ', ImKit.okSoft, ImKit.ok),
      'Failed' => l['payment_status'] == 'Voided'
          ? ImKit.chip(_e ? 'Failed - returned' : 'ไม่สำเร็จ - คืนเป็นรอจ่ายแล้ว', ImKit.redSoft, ImKit.red)
          : (_n(l['in_other_file']) > 0
              ? ImKit.chip(_e ? 'Failed - in a new file' : 'ไม่สำเร็จ - อยู่ในไฟล์ใหม่แล้ว', ImKit.goldSoft, ImKit.amber)
              : ImKit.chip(_e ? 'Failed' : 'ไม่สำเร็จ', ImKit.redSoft, ImKit.red)),
      _ => ImKit.chip(_e ? 'No result' : 'ยังไม่มีผล', const Color(0xFFF0F2F4), ImKit.ink2),
    };
    return note.isEmpty ? chip : Tooltip(message: note, child: chip);
  }

  Widget _lineActions(Map<String, dynamic> l) {
    if (!_active) return const SizedBox.shrink();
    final rs = l['result_status'];
    final voided = l['payment_status'] == 'Voided';
    if (rs == null) {
      if (voided) return const SizedBox.shrink();
      return Row(mainAxisSize: MainAxisSize.min, children: [
        _btn(_e ? 'Success' : 'สำเร็จ', Icons.check, () => _markOne(l, true), color: ImKit.ok),
        _btn(_e ? 'Failed' : 'ไม่สำเร็จ', Icons.close, () => _markOne(l, false), color: ImKit.red),
      ]);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (rs == 'Failed' && !voided && _n(l['in_other_file']) == 0)
        _btn(_e ? 'Return to unpaid' : 'คืนเป็นรอจ่าย', Icons.undo, () => _returnToOpen(l), color: ImKit.red),
      if (!voided && !(rs == 'Success' && l['payment_status'] == 'Cleared') && _n(l['in_other_file']) == 0)
        _btn(_e ? 'Clear result' : 'ล้างผล', Icons.backspace_outlined, () => _clear(l)),
    ]);
  }

  Widget _linesTable() => kTable(
        [
          KCol(_e ? 'Payment' : 'ใบจ่ายชำระ', 3),
          KCol(_e ? 'Payee' : 'ผู้รับเงิน', 5),
          KCol(_e ? 'Account' : 'บัญชีรับโอน', 4),
          KCol(_e ? 'Amount' : 'ยอดเงิน', 3, num: true),
          KCol(_e ? 'Result' : 'ผลการโอน', 4),
          KCol(_e ? 'CM item' : 'รายการ CM', 2),
          const KCol('', 5),
        ],
        [
          for (final l in _lines)
            [
              kCell('${l['ap_doc_no'] ?? l['payment_id']}', bold: true),
              kCell('${l['payee_code'] ?? ''} ${l['payee_name_th'] ?? ''}'),
              kCell('${l['payee_bank_name'] ?? ''} ${l['payee_account_number'] ?? ''}'.trim(), mono: true),
              kCell(_money.format(_n(l['amount_lc'])), mono: true),
              _resultChip(l),
              switch ('${l['payment_status'] ?? ''}') {
                'Cleared' => ImKit.chip(_e ? 'Cleared' : 'เคลียร์แล้ว', ImKit.okSoft, ImKit.ok),
                'Voided' => ImKit.chip(_e ? 'Voided' : 'ยกเลิก', ImKit.redSoft, ImKit.red),
                _ => ImKit.chip(_e ? 'Pending' : 'รอเคลียร์', ImKit.blueSoft, ImKit.blue),
              },
              _lineActions(l),
            ],
        ],
        minWidth: 1100,
        empty: _e ? 'No rows' : 'ไม่มีรายการ',
      );

  String _fieldLabel(String f) => switch (f) {
        'ref' => _e ? 'Reference (payment no.)' : 'เลขที่อ้างอิง (เลขที่ใบจ่าย)',
        'account' => _e ? 'Payee account no.' : 'เลขบัญชีผู้รับ',
        'amount' => _e ? 'Amount' : 'ยอดเงิน',
        'status' => _e ? 'Status' : 'สถานะ',
        _ => _e ? 'Note / reason' : 'หมายเหตุ / เหตุผล',
      };

  Widget _importPanel() {
    final n = _colCount;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFF7F9FB), border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text('${_e ? 'File' : 'ไฟล์'}: $_fileName · ${_grid.length} ${_e ? 'rows' : 'แถว'}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold))),
          Text(_e ? 'Header rows' : 'แถวหัวตาราง', style: const TextStyle(fontSize: 12.5)),
          const SizedBox(width: 6),
          DropdownButton<int>(
            value: _skip,
            items: [for (var i = 0; i <= 5; i++) DropdownMenuItem(value: i, child: Text('$i', style: const TextStyle(fontSize: 13)))],
            onChanged: (v) => setState(() {
              _skip = v ?? _skip;
              _matches = null;
            }),
          ),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 16, runSpacing: 4, children: [
          for (final f in _fields)
            SizedBox(
              width: 250,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_fieldLabel(f), style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
                DropdownButton<int>(
                  isExpanded: true,
                  value: (_cols[f] ?? -1) < n ? _cols[f] : -1,
                  items: [
                    DropdownMenuItem(value: -1, child: Text(_e ? '(not in file)' : '(ไม่มีในไฟล์)', style: const TextStyle(fontSize: 13))),
                    for (var i = 0; i < n; i++) DropdownMenuItem(value: i, child: Text(_colLabel(i), style: const TextStyle(fontSize: 13))),
                  ],
                  onChanged: (v) => setState(() {
                    _cols[f] = v ?? -1;
                    _matches = null;
                  }),
                ),
              ]),
            ),
          SizedBox(
            width: 330,
            child: TextField(
              controller: _okCtrl,
              enabled: (_cols['status'] ?? -1) >= 0,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                labelText: _e ? 'Status values meaning success (comma separated)' : 'ค่าสถานะที่แปลว่าโอนสำเร็จ (คั่นด้วยจุลภาค)',
              ),
              onChanged: (_) => setState(() => _matches = null),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        kNote(_e
            ? 'Rows are matched by reference (payment no.) first, then by payee account + amount. No status column = every row is a successful transfer.'
            : 'ระบบจับคู่ด้วยเลขที่อ้างอิง (เลขที่ใบจ่ายชำระ) ก่อน แล้วจึงเลขบัญชีผู้รับคู่กับยอดเงิน · ไม่เลือกคอลัมน์สถานะ = ทุกแถวคือรายการที่โอนสำเร็จ'),
        const SizedBox(height: 6),
        Row(children: [
          OutlinedButton.icon(
              onPressed: _busy ? null : _match, icon: const Icon(Icons.join_inner, size: 16), label: Text(_e ? 'Match rows' : 'จับคู่รายการ')),
          const SizedBox(width: 8),
          TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _grid = [];
                        _matches = null;
                      }),
              child: Text(_e ? 'Close import' : 'ปิดการนำเข้า')),
        ]),
        if (_matches != null) ...[const SizedBox(height: 8), _matchTable()],
      ]),
    );
  }

  Widget _matchTable() {
    final ms = _matches!;
    final byId = {for (final l in _lines) l['line_id']: l};
    final matched = ms.where((m) => m['line_id'] != null).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          _e
              ? 'Matched $matched of ${ms.length} rows · unmatched rows are not saved'
              : 'จับคู่ได้ $matched จาก ${ms.length} แถว · แถวที่จับคู่ไม่ได้จะไม่ถูกบันทึก',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      kTable(
        [
          KCol(_e ? 'File reference' : 'อ้างอิงในไฟล์', 4),
          KCol(_e ? 'Account' : 'บัญชี', 3),
          KCol(_e ? 'Amount' : 'ยอดเงิน', 3, num: true),
          KCol(_e ? 'Result' : 'ผล', 2),
          KCol(_e ? 'Matched payment' : 'จับคู่กับใบจ่าย', 5),
        ],
        [
          for (final m in ms)
            [
              kCell('${m['ref'] ?? ''}', mono: true),
              kCell('${m['account'] ?? ''}', mono: true),
              kCell(m['amount'] == null ? '' : _money.format(_n(m['amount'])), mono: true),
              m['status'] == 'Success'
                  ? ImKit.chip(_e ? 'Success' : 'สำเร็จ', ImKit.okSoft, ImKit.ok)
                  : Tooltip(message: '${m['note'] ?? ''}', child: ImKit.chip(_e ? 'Failed' : 'ไม่สำเร็จ', ImKit.redSoft, ImKit.red)),
              m['line_id'] == null
                  ? ImKit.chip(_e ? 'not matched' : 'จับคู่ไม่ได้', ImKit.goldSoft, ImKit.amber)
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: kCell('${byId[m['line_id']]?['ap_doc_no'] ?? ''} (${m['by'] == 'REF' ? (_e ? 'ref' : 'เลขที่') : (_e ? 'account+amount' : 'บัญชี+ยอด')})')),
                      if (m['amount_mismatch'] == true) ...[
                        const SizedBox(width: 4),
                        ImKit.chip(_e ? 'amount differs' : 'ยอดไม่ตรง', ImKit.redSoft, ImKit.red),
                      ],
                      if (byId[m['line_id']]?['result_status'] != null) ...[
                        const SizedBox(width: 4),
                        ImKit.chip(_e ? 'already has result' : 'มีผลแล้ว', const Color(0xFFF0F2F4), ImKit.ink2),
                      ],
                    ]),
            ],
        ],
        minWidth: 900,
      ),
      const SizedBox(height: 6),
      Align(
        alignment: Alignment.centerRight,
        child: ElevatedButton.icon(
          onPressed: _busy || matched == 0 || !widget.canEdit ? null : _saveMatched,
          icon: const Icon(Icons.save, size: 16),
          label: Text(_e ? 'Save matched results' : 'บันทึกผลที่จับคู่ได้'),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final f = _file;
    final ok = _lines.where((l) => l['result_status'] == 'Success').length;
    final bad = _lines.where((l) => l['result_status'] == 'Failed').length;
    final none = _lines.where((l) => l['result_status'] == null && l['payment_status'] != 'Voided').length;
    return AlertDialog(
      title: Text('${_e ? 'Transfer results' : 'ผลการโอน'} ${f['file_name'] ?? ''}', style: const TextStyle(fontSize: 17)),
      content: SizedBox(
        width: 1180,
        height: 620,
        child: _loading && _lines.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Wrap(spacing: 14, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text('${_e ? 'Run' : 'รอบ'} ${f['run_number'] ?? '-'} · ${f['bank_account_code'] ?? ''} · ${_money.format(_n(f['total_amount']))}',
                        style: const TextStyle(fontSize: 13)),
                    ImKit.chip('${_e ? 'Successful' : 'สำเร็จ'} $ok', ImKit.okSoft, ImKit.ok),
                    ImKit.chip('${_e ? 'Failed' : 'ไม่สำเร็จ'} $bad', ImKit.redSoft, ImKit.red),
                    ImKit.chip('${_e ? 'No result' : 'ยังไม่มีผล'} $none', const Color(0xFFF0F2F4), ImKit.ink2),
                    if (!_active) ImKit.chip(_e ? 'File cancelled' : 'ไฟล์ถูกยกเลิก', ImKit.redSoft, ImKit.red),
                  ]),
                  const SizedBox(height: 10),
                  if (_active)
                    Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(_e ? 'Result date' : 'วันที่ผลการโอน', style: const TextStyle(fontSize: 12.5)),
                      OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () async {
                                final d = await showDatePicker(
                                    context: context, initialDate: _date, firstDate: DateTime(2000), lastDate: DateTime.now().add(const Duration(days: 365)));
                                if (d != null) setState(() => _date = d);
                              },
                        icon: const Icon(Icons.event, size: 16),
                        label: Text(_dmy.format(_date)),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _busy || !widget.canEdit ? null : _pick,
                        icon: const Icon(Icons.upload_file, size: 16),
                        label: Text(_e ? 'Import bank result file' : 'นำเข้าไฟล์ผลจากธนาคาร'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy || !widget.canEdit || none == 0 ? null : _allSuccess,
                        icon: const Icon(Icons.done_all, size: 16),
                        label: Text(_e ? 'All remaining successful' : 'ที่เหลือโอนสำเร็จทั้งหมด'),
                      ),
                    ]),
                  if (_grid.isNotEmpty) ...[const SizedBox(height: 10), _importPanel()],
                  const SizedBox(height: 10),
                  _linesTable(),
                  const SizedBox(height: 8),
                  kNote(_e
                      ? 'Successful = the CM payment is cleared on the result date. Failed = the payment is unlocked: put it in a new file, or return its bills to unpaid (voids the payment).'
                      : 'สำเร็จ = เคลียร์รายการจ่ายใน CM ณ วันที่ผลการโอน · ไม่สำเร็จ = ปลดล็อกรายการ สร้างไฟล์ใหม่ได้ หรือคืนเป็นรอจ่าย (ยกเลิกใบจ่ายชำระ ใบตั้งหนี้กลับไปรอจ่าย)'),
                ]),
              ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, _changed), child: Text(_e ? 'Close' : 'ปิด')),
      ],
    );
  }
}
