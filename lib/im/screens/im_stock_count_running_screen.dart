// lib/im/screens/im_stock_count_running_screen.dart — เลขที่ใบตรวจนับอัตโนมัติ แบบ B (user 2026-12-03, IM ส่วนที่ 2 ข้อ 18)
//   หน้าตาเดียวกับเลขที่รหัสสินค้าอัตโนมัติ: ตัวเลขสรุป (เลขที่ถัดไป ใบล่าสุด จำนวนใบ) + ตัวอย่างเลขที่แยกสีตามส่วน + รูปแบบ
//   backend ข้ามเลขที่ที่มีใบใช้แล้ว (เหมือน utils/docNumber.js) และส่วนวันที่ใช้วันที่ตรวจนับ (เดิมใช้วันที่สร้างใบ)
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_stock_count_kit.dart';

class ImStockCountRunningScreen extends StatefulWidget {
  const ImStockCountRunningScreen({super.key});

  @override
  State<ImStockCountRunningScreen> createState() => _State();
}

class _State extends State<ImStockCountRunningScreen> with ImMasterKit {
  bool _isEnglish = false;
  bool _loading = true;
  bool _saving = false;
  bool _editing = false;

  Map<String, dynamic>? _config;
  Map<String, dynamic>? _summary;
  Timer? _debounce;
  int _seq = 0;

  final _prefixCtrl = TextEditingController();
  final _sepCtrl = TextEditingController();
  final _nextCtrl = TextEditingController();
  bool _auto = true;
  String _dateFmt = '';
  int _length = 6;

  static const _cPrefix = ImKit.gDoc, _cDate = ImKit.gParty, _cSep = ImKit.gMore, _cNum = ImKit.gFin;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => !_editing;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in [_prefixCtrl, _sepCtrl, _nextCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      Map<String, dynamic> c;
      try {
        c = scMap(await scApi('GET', 'im_stock_count_running'));
      } on ScError catch (_) {
        c = {'is_auto_numbering': true, 'format_prefix': 'CNT', 'format_separator': '-', 'format_suffix_date': '', 'running_length': 6, 'next_running_number': 1};
      }
      _config = c;
      _apply(c);
      _editing = false;
      await _loadSummary();
    } catch (err) {
      _snack('$err', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _apply(Map<String, dynamic> c) {
    _auto = c['is_auto_numbering'] != false;
    _prefixCtrl.text = '${c['format_prefix'] ?? 'CNT'}';
    _sepCtrl.text = '${c['format_separator'] ?? '-'}';
    _dateFmt = '${c['format_suffix_date'] ?? ''}';
    _length = (c['running_length'] as num?)?.toInt() ?? 6;
    _nextCtrl.text = '${c['next_running_number'] ?? 1}';
  }

  int get _next => int.tryParse(_nextCtrl.text.trim()) ?? 1;

  Future<void> _loadSummary() async {
    final seq = ++_seq;
    try {
      final s = scMap(await scApi('GET', 'im_stock_count_running/summary', query: {
        'prefix': _prefixCtrl.text.trim().toUpperCase(),
        'separator': _sepCtrl.text,
        'suffix_date': _dateFmt,
        'length': '$_length',
        'next': '${_next < 1 ? 1 : _next}',
      }));
      if (mounted && seq == _seq) setState(() => _summary = s);
    } catch (_) {
      if (mounted && seq == _seq) setState(() => _summary = null);
    }
  }

  void _changed() {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _loadSummary);
  }

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red : null));
  }

  String _datePart(String fmt, DateTime d) {
    final y = '${d.year}', m = '${d.month}'.padLeft(2, '0'), dd = '${d.day}'.padLeft(2, '0');
    return switch (fmt) {
      'YY' => y.substring(2),
      'YYYY' => y,
      'YYMM' => y.substring(2) + m,
      'YYYYMM' => y + m,
      'YYMMDD' => y.substring(2) + m + dd,
      _ => '',
    };
  }

  List<MapEntry<String, String>> _dateOptions(bool e) {
    final now = DateTime.now();
    String ex(String f) => e ? ' (e.g. ${_datePart(f, now)})' : ' (เช่น ${_datePart(f, now)})';
    return [
      MapEntry('', e ? 'No date' : 'ไม่ใช้วันที่'),
      MapEntry('YY', '${e ? 'YY — 2-digit year' : 'YY — ปี ค.ศ. 2 หลัก'}${ex('YY')}'),
      MapEntry('YYYY', '${e ? 'YYYY — 4-digit year' : 'YYYY — ปี ค.ศ. 4 หลัก'}${ex('YYYY')}'),
      MapEntry('YYMM', '${e ? 'YYMM — year-month' : 'YYMM — ปี-เดือน'}${ex('YYMM')}'),
      MapEntry('YYYYMM', '${e ? 'YYYYMM — 4-digit year-month' : 'YYYYMM — ปี 4 หลัก-เดือน'}${ex('YYYYMM')}'),
      MapEntry('YYMMDD', '${e ? 'YYMMDD — year-month-day' : 'YYMMDD — ปี-เดือน-วัน'}${ex('YYMMDD')}'),
    ];
  }

  Future<void> _save() async {
    final e = _isEnglish;
    final n = int.tryParse(_nextCtrl.text.trim());
    if (_auto && (n == null || n < 1)) {
      _snack(e ? 'Please enter a valid next running number' : 'กรุณาระบุลำดับถัดไปให้ถูกต้อง', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final saved = scMap(await scApi('POST', 'im_stock_count_running', body: {
        'is_auto_numbering': _auto,
        'format_prefix': _prefixCtrl.text.trim().toUpperCase(),
        'format_separator': _sepCtrl.text,
        'format_suffix_date': _dateFmt,
        'running_length': _length,
        'next_running_number': n ?? 1,
      }));
      _config = saved;
      _apply(saved);
      _editing = false;
      _snack(e ? 'Saved' : 'บันทึกสำเร็จ');
      await _loadSummary();
    } catch (err) {
      _snack(e ? 'Save failed: $err' : 'บันทึกล้มเหลว: $err', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _cancel() {
    final c = _config;
    setState(() {
      if (c != null) _apply(c);
      _editing = false;
    });
    _loadSummary();
  }

  Widget _seg(String text, Color c) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), border: Border(bottom: BorderSide(color: c, width: 3))),
        child: Text(text, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, letterSpacing: 1, fontFeatures: [FontFeature.tabularFigures()])),
      );

  Widget _segLabel(String text, Color c) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 4),
        Text(text, style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
      ]);

  Widget _kpis(bool e) {
    final s = _summary;
    final last = s?['last'] as Map?;
    return kKpis([
      ImKpi(e ? 'Next number' : 'เลขที่ถัดไป', _auto ? '${s?['next_code'] ?? '-'}' : (e ? 'Manual' : 'ไม่ออกอัตโนมัติ'),
          s?['skipped'] == true ? (e ? 'used numbers skipped' : 'ข้ามเลขที่ใช้แล้ว') : (e ? 'per current format' : 'ตามรูปแบบปัจจุบัน')),
      ImKpi(e ? 'Latest count sheet' : 'ใบล่าสุด', '${last?['count_no'] ?? '-'}', last == null ? '' : scDmy(last['count_date'])),
      ImKpi(e ? 'Count sheets' : 'ใบตรวจนับทั้งหมด', '${s?['total'] ?? 0}', e ? 'excluding deleted' : 'ไม่รวมที่ลบ'),
    ], loading: s == null);
  }

  Widget _preview(bool e) {
    final prefix = _prefixCtrl.text.trim().toUpperCase();
    final date = _datePart(_dateFmt, DateTime.now());
    final sep = _sepCtrl.text;
    final num = '${_next < 1 ? 1 : _next}'.padLeft(_length, '0');
    final skipped = _summary?['skipped'] == true;
    return kCard(
      title: e ? 'Number parts' : 'ส่วนประกอบเลขที่',
      count: e ? 'Date part uses the count date' : 'ส่วนวันที่ใช้วันที่ตรวจนับของใบ',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 10),
          decoration: BoxDecoration(color: ScreenTheme.of(context).soft, borderRadius: BorderRadius.circular(8)),
          child: Column(children: [
            if (!_auto) ...[
              Text(e ? 'Auto numbering is off — numbers come from the record id (CNT-000123)' : 'ปิดใช้งานอยู่ — ใช้เลขที่จากลำดับระบบ (CNT-000123)',
                  style: const TextStyle(color: ImKit.amber, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
            ],
            Opacity(
              opacity: _auto ? 1 : 0.45,
              child: Wrap(alignment: WrapAlignment.center, runSpacing: 4, children: [
                if (prefix.isNotEmpty) _seg(prefix, _cPrefix),
                if (date.isNotEmpty) _seg(date, _cDate),
                if (sep.isNotEmpty) _seg(sep, _cSep),
                _seg(num, _cNum),
              ]),
            ),
            const SizedBox(height: 10),
            Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 4, children: [
              if (prefix.isNotEmpty) _segLabel(e ? 'Prefix' : 'คำนำหน้า', _cPrefix),
              if (date.isNotEmpty) _segLabel(e ? 'Count date ($_dateFmt)' : 'วันที่ตรวจนับ ($_dateFmt, ปี ค.ศ.)', _cDate),
              if (sep.isNotEmpty) _segLabel(e ? 'Separator' : 'ตัวคั่น', _cSep),
              _segLabel(e ? 'Running number, $_length digits' : 'ลำดับ $_length หลัก', _cNum),
            ]),
          ]),
        ),
        if (skipped && _auto) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
            decoration: BoxDecoration(color: const Color(0xFFFFF8F7), border: Border.all(color: const Color(0xFFF3C0BB)), borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              const Icon(Icons.warning_amber_rounded, color: ImKit.red, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  e
                      ? '${_summary?['requested_code']} is already used. The next count sheet gets ${_summary?['next_code']}.'
                      : 'เลขที่ ${_summary?['requested_code']} มีใบตรวจนับใช้แล้ว ใบถัดไปจะได้เลขที่ ${_summary?['next_code']}',
                  style: const TextStyle(fontSize: 12.5, color: ImKit.red),
                ),
              ),
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _format(bool e) {
    final ro = kitReadOnly;
    return kCard(
      title: e ? 'Number format' : 'รูปแบบเลขที่',
      count: e ? 'Same layout as item auto-numbering' : 'เหมือนหน้าเลขที่รหัสสินค้าอัตโนมัติ',
      trailing: kLegend(),
      child: kGroups([
        kGroup(1, e ? 'Usage' : 'การใช้งาน', ImKit.gDoc, [
          kChecks([kCk(e ? 'Number count sheets automatically' : 'ออกเลขที่ใบตรวจนับอัตโนมัติ', _auto, ro ? null : (v) => setState(() => _auto = v))]),
          kNote(
              e
                  ? 'A number is issued when a count sheet is created. Numbers already used by another sheet are skipped automatically.'
                  : 'ระบบออกเลขที่เมื่อสร้างใบตรวจนับ เลขที่ที่มีใบใช้แล้ว (เช่น ตั้งลำดับถัดไปย้อนหลัง) จะถูกข้ามอัตโนมัติ',
              color: ImKit.ink2),
        ]),
        kGroup(2, e ? 'Leading part' : 'ส่วนหน้า', _cDate, [
          kRow([
            TextField(
              controller: _prefixCtrl,
              readOnly: ro,
              textCapitalization: TextCapitalization.characters,
              maxLength: 20,
              style: const TextStyle(fontSize: ImKit.font),
              decoration: kDec(e ? 'Prefix' : 'คำนำหน้า', editable: !ro).copyWith(counterText: ''),
              onChanged: (_) => _changed(),
            ),
            kDd<String>(
              e ? 'Date part (count date)' : 'ส่วนวันที่ (วันที่ตรวจนับ)',
              _dateFmt,
              [for (final o in _dateOptions(e)) DropdownMenuItem(value: o.key, child: Text(o.value, overflow: TextOverflow.ellipsis))],
              ro
                  ? null
                  : (v) {
                      _dateFmt = v ?? '';
                      _changed();
                    },
            ),
          ]),
        ]),
        kGroup(3, e ? 'Running number' : 'ลำดับ', _cNum, [
          kRow([
            TextField(
              controller: _sepCtrl,
              readOnly: ro,
              maxLength: 5,
              style: const TextStyle(fontSize: ImKit.font),
              decoration: kDec(e ? 'Separator' : 'ตัวคั่น', editable: !ro).copyWith(counterText: ''),
              onChanged: (_) => _changed(),
            ),
            kDd<int>(
              e ? 'Number of digits' : 'จำนวนหลักลำดับ',
              _length,
              [for (final n in [3, 4, 5, 6, 7, 8]) DropdownMenuItem(value: n, child: Text(e ? '$n digits' : '$n หลัก'))],
              ro
                  ? null
                  : (v) {
                      _length = v ?? 6;
                      _changed();
                    },
            ),
          ]),
          kRow([
            TextField(
              controller: _nextCtrl,
              readOnly: ro,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: ImKit.font, fontFeatures: [FontFeature.tabularFigures()]),
              decoration: kDec(e ? 'Next number *' : 'ลำดับถัดไป *', editable: !ro),
              onChanged: (_) => _changed(),
            ),
            const SizedBox.shrink(),
          ]),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final canEdit = MenuScope.of(context)?.canEdit ?? true;
    final ink = ScreenTheme.of(context).ink;
    Widget body;
    if (_loading && _config == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = kPage(
        header: kHeaderBar(
          title: e ? 'Count sheet auto-numbering' : 'เลขที่ใบตรวจนับอัตโนมัติ',
          badges: [
            if (_editing) kEditingBadge(),
            _auto ? ImKit.chip(e ? 'Enabled' : 'เปิดใช้งาน', ImKit.okSoft, ImKit.ok) : ImKit.chip(e ? 'Disabled' : 'ปิดใช้งาน', ImKit.redSoft, ImKit.red),
          ],
          acts: _editing
              ? [
                  DocBarAction(e ? 'Cancel' : 'ยกเลิก', _saving ? null : _cancel, fg: ink),
                  DocBarAction(_saving ? (e ? 'Saving...' : 'กำลังบันทึก...') : (e ? 'Save' : 'บันทึก'), _saving ? null : _save,
                      fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
                ]
              : [if (canEdit) DocBarAction(e ? 'Edit' : 'แก้ไข', () => setState(() => _editing = true), fg: Colors.white, bg: ink, primary: true)],
          busy: _saving,
        ),
        top: _kpis(e),
        sections: [
          (0, e ? 'Format' : 'รูปแบบ', _format(e)),
          (1, e ? 'Number parts' : 'ส่วนประกอบ', _preview(e)),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: ScreenTheme.of(context).bar,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: e ? 'Refresh' : 'รีเฟรช',
            onPressed: _saving
                ? null
                : () async {
                    if (_editing && !await confirmDiscardChanges(context, e)) return;
                    _load();
                  },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: body,
    );
  }
}
