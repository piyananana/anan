// lib/sa/screens/sa_doc_number_reset_screen.dart — เริ่มเลขที่เอกสารใหม่ แบบ B ของ IM (user 2026-11-29)
//   ตัวเลขสรุป + ตารางตัวนับ (บริษัท/สาขาที่แยกเลข) เลือกได้หลายตัวพร้อมกัน + "เลขแรกที่จะออกจริง"
//   (ระบบออกเลขข้ามเลขที่ใช้แล้วเสมอ — utils/docNumber.js) + กล่องยืนยันที่ต้องพิมพ์ "ยืนยัน"
//   backend จำกัดให้ผู้ดูแลระบบ/ผู้พัฒนาระบบ
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../services/sa_auth_service.dart';
import '../services/sa_doc_number_branch_service.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import '../widgets/sa_user_master_detail_widget.dart' show saModuleName;

class DocNumberResetScreen extends StatefulWidget {
  const DocNumberResetScreen({super.key});

  @override
  State<DocNumberResetScreen> createState() => _DocNumberResetScreenState();
}

class _DocNumberResetScreenState extends State<DocNumberResetScreen> with ImMasterKit {
  final _svc = DocNumberBranchService();
  final _start = TextEditingController(text: '1');
  final _search = TextEditingController();
  List<Map<String, dynamic>> _rows = [];
  final Set<String> _sel = {};
  final Map<String, Map<String, dynamic>> _preview = {};
  String? _module;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  Timer? _debounce;
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  String get _userType => AuthService().currentUser?.userType ?? 'guest';
  bool get _allowed => _userType == 'administrator' || _userType == 'developer';

  String _key(Map<String, dynamic> r) => '${r['doc_id']}:${r['branch_id'] ?? 0}';
  int get _startNo => (int.tryParse(_start.text.trim()) ?? 1).clamp(1, 999999999);

  @override
  void initState() {
    super.initState();
    if (_allowed) _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _start.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _svc.resetList();
      if (mounted) {
        setState(() {
          _rows = r;
          _sel.removeWhere((k) => !r.any((x) => _key(x) == k));
        });
      }
      _refreshPreview();
    } catch (ex) {
      if (mounted) setState(() => _error = ex.toString().replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => _loading = false);
  }

  void _refreshPreview() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final items = [for (final r in _rows) if (_sel.contains(_key(r))) {'doc_id': r['doc_id'], 'branch_id': r['branch_id']}];
      if (items.isEmpty) {
        if (mounted) setState(_preview.clear);
        return;
      }
      try {
        final p = await _svc.resetPreview(items, _startNo);
        if (mounted) {
          setState(() {
            _preview.clear();
            for (final x in p) {
              _preview['${x['doc_id']}:${x['branch_id'] ?? 0}'] = x;
            }
          });
        }
      } catch (_) {}
    });
  }

  void _toggle(Iterable<Map<String, dynamic>> rows, bool v) {
    setState(() {
      for (final r in rows) {
        v ? _sel.add(_key(r)) : _sel.remove(_key(r));
      }
    });
    _refreshPreview();
  }

  Future<void> _reset() async {
    final e = _isEnglish;
    final items = [for (final r in _rows) if (_sel.contains(_key(r))) {'doc_id': r['doc_id'], 'branch_id': r['branch_id']}];
    if (items.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => SaTypeConfirmDialog(
        title: e ? 'Reset document numbers' : 'เริ่มเลขที่เอกสารใหม่',
        message: e
            ? '${items.length} counter(s) will restart at $_startNo. Numbers already used are skipped when documents are issued.'
            : 'ตัวนับ ${items.length} ตัวจะเริ่มที่เลข $_startNo เลขที่ใช้แล้วจะถูกข้ามตอนออกเอกสาร',
        action: e ? 'Reset' : 'เริ่มเลขใหม่',
      ),
    );
    if (ok != true) return;
    setState(() => _saving = true);
    try {
      final n = await _svc.resetMany(items, _startNo);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? '$n counter(s) reset' : 'เริ่มเลขใหม่แล้ว $n ตัวนับ'), backgroundColor: Colors.green));
      _sel.clear();
      await _load();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
    if (mounted) setState(() => _saving = false);
  }

  Widget _box(bool? v, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Icon(v == true ? Icons.check_box : (v == null ? Icons.indeterminate_check_box : Icons.check_box_outline_blank),
            size: 19, color: v == false ? const Color(0xFFB9C2BD) : kInk),
      );

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final canEdit = MenuScope.of(context)?.canEdit ?? true;
    Widget body;
    if (!_allowed) {
      body = Center(child: Text(e ? 'For administrators and developers only.' : 'ใช้ได้เฉพาะผู้ดูแลระบบและผู้พัฒนาระบบ', style: const TextStyle(color: ImKit.ink2)));
    } else if (_loading && _rows.isEmpty) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)));
    } else {
      final q = _search.text.trim().toLowerCase();
      final shown = _rows.where((r) {
        if (_module != null && r['sys_module'] != _module) return false;
        if (q.isEmpty) return true;
        return '${r['doc_code']} ${r['doc_name_thai']} ${r['doc_name_eng'] ?? ''} ${r['branch_code'] ?? ''}'.toLowerCase().contains(q);
      }).toList();
      final company = _rows.where((r) => r['branch_id'] == null).length;
      final branch = _rows.length - company;
      final nSel = shown.where((r) => _sel.contains(_key(r))).length;
      final tri = nSel == 0 ? false : (nSel == shown.length ? true : null);
      final modules = {for (final r in _rows) '${r['sys_module']}'}.toList()..sort();
      final skipped = _preview.values.where((p) => ((p['skipped'] as num?) ?? 0) > 0).length;
      body = kPage(
        header: kHeaderBar(
          title: e ? 'Reset document numbers' : 'เริ่มเลขที่เอกสารใหม่',
          badges: [if (_sel.isNotEmpty) ImKit.chip(e ? '${_sel.length} selected' : 'เลือกไว้ ${_sel.length}', ImKit.goldSoft, ImKit.amber)],
          busy: _saving,
          acts: [],
        ),
        top: kKpis([
          ImKpi(e ? 'Auto-numbered types' : 'ประเภทเอกสารเลขอัตโนมัติ', '$company', e ? 'company counters' : 'ตัวนับของบริษัท'),
          ImKpi(e ? 'Branch counters' : 'ตัวนับของสาขา', '$branch', branch == 0 ? (e ? 'no branch numbers its own' : 'ยังไม่มีสาขาแยกเลข') : (e ? 'branches with own numbering' : 'สาขาที่แยกเลข')),
          ImKpi(e ? 'Selected' : 'เลือกไว้', '${_sel.length}', e ? 'will start at $_startNo' : 'จะเริ่มที่เลข $_startNo'),
          ImKpi(e ? 'Numbers skipped' : 'ข้ามเลขที่ใช้แล้ว', '$skipped', e ? 'counters whose first number is already used' : 'ตัวนับที่เลขเริ่มถูกใช้ไปแล้ว', warn: skipped > 0),
        ]),
        sections: [
          (
            0,
            e ? 'Counters' : 'ตัวนับ',
            kCard(
              title: e ? 'Counters to reset' : 'ตัวนับที่จะเริ่มใหม่',
              count: e ? 'select several at once' : 'เลือกได้หลายประเภทพร้อมกัน',
              padding: EdgeInsets.zero,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    SizedBox(
                      width: 220,
                      height: 34,
                      child: TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        style: const TextStyle(fontSize: 12.5),
                        decoration: InputDecoration(
                            hintText: e ? 'Search code / name / branch' : 'ค้นหา รหัส / ชื่อ / สาขา',
                            prefixIcon: const Icon(Icons.search, size: 16),
                            isDense: true,
                            border: const OutlineInputBorder(),
                            contentPadding: const EdgeInsets.symmetric(vertical: 8)),
                      ),
                    ),
                    ImMasterPopupFilter(
                      label: e ? 'Module' : 'โมดูล',
                      value: _module,
                      valueLabel: _module == null ? null : saModuleName(_module!),
                      options: [for (final m in modules) (m, saModuleName(m))],
                      allLabel: e ? 'All modules' : 'ทุกโมดูล',
                      onChanged: (v) => setState(() => _module = v),
                    ),
                    SizedBox(
                      width: 150,
                      child: TextField(
                        controller: _start,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onChanged: (_) {
                          setState(() {});
                          _refreshPreview();
                        },
                        style: const TextStyle(fontSize: ImKit.font),
                        decoration: kDec(e ? 'Start at' : 'เริ่มที่เลข'),
                      ),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: ImKit.red),
                      onPressed: _sel.isEmpty || _saving || !canEdit ? null : _reset,
                      icon: const Icon(Icons.restart_alt, size: 18),
                      label: Text(e ? 'Reset ${_sel.length} counter(s)' : 'เริ่มเลขใหม่ ${_sel.length} ตัวนับ'),
                    ),
                  ]),
                ),
                const Divider(height: 1, color: ImKit.line),
                kTable(
                  [
                    KCol('', 1),
                    KCol(e ? 'Document type' : 'ประเภทเอกสาร', 6),
                    KCol(e ? 'Scope' : 'ขอบเขต', 2),
                    KCol(e ? 'Counter now' : 'ตัวนับตอนนี้', 2, num: true),
                    KCol(e ? 'Starts at' : 'เริ่มที่', 2, num: true),
                    KCol(e ? 'First number issued' : 'เลขแรกที่จะออกจริง', 5),
                  ],
                  [
                    [
                      _box(tri, () => _toggle(shown, tri != true)),
                      kCell(e ? 'select all shown' : 'เลือกทั้งหมดที่แสดง', color: ImKit.ink3),
                      const SizedBox.shrink(),
                      const SizedBox.shrink(),
                      const SizedBox.shrink(),
                      const SizedBox.shrink(),
                    ],
                    for (final r in shown)
                      () {
                        final k = _key(r);
                        final on = _sel.contains(k);
                        final p = _preview[k];
                        final skip = (p?['skipped'] as num?)?.toInt() ?? 0;
                        return <Widget>[
                          _box(on, () => _toggle([r], !on)),
                          Text.rich(
                            TextSpan(children: [
                              TextSpan(text: '${r['doc_code']} ', style: const TextStyle(fontWeight: FontWeight.w600)),
                              TextSpan(text: e && '${r['doc_name_eng'] ?? ''}'.isNotEmpty ? '${r['doc_name_eng']}' : '${r['doc_name_thai'] ?? ''}'),
                              TextSpan(text: '  ${saModuleName('${r['sys_module']}')}', style: const TextStyle(color: ImKit.ink3, fontSize: 11.5)),
                            ]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          r['branch_id'] == null ? ImKit.chip(e ? 'Company' : 'บริษัท', ImKit.ro, ImKit.ink2) : ImKit.chip('${e ? 'Branch' : 'สาขา'} ${r['branch_code']}', ImKit.blueSoft, ImKit.blue),
                          kCell('${r['current']}', mono: true),
                          kCell(on ? '$_startNo' : '', mono: true),
                          !on
                              ? const SizedBox.shrink()
                              : p == null
                                  ? kCell('…', color: ImKit.ink3)
                                  : Text.rich(
                                      TextSpan(children: [
                                        TextSpan(text: '${p['first_doc_no'] ?? ''}', style: TextStyle(fontWeight: FontWeight.w600, color: kInk)),
                                        if (skip > 0)
                                          TextSpan(
                                              text: e ? '  skips $skip used' : '  ข้าม $skip เลขที่ใช้แล้ว',
                                              style: const TextStyle(color: ImKit.amber, fontSize: 11.5)),
                                      ]),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                        ];
                      }(),
                  ],
                  minWidth: 760,
                  empty: e ? 'No auto-numbered document types' : 'ไม่มีประเภทเอกสารที่ใช้เลขอัตโนมัติ',
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  child: kNote(e
                      ? 'Issuing always skips numbers already used, so restarting a counter never creates duplicate document numbers. Sample numbers use today\'s date.'
                      : 'ระบบออกเลขข้ามเลขที่ใช้แล้วเสมอ การเริ่มเลขใหม่จึงไม่ทำให้เกิดเลขซ้ำ · ตัวอย่างเลขใช้วันที่วันนี้'),
                ),
              ]),
            ),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: ScreenTheme.of(context).bar,
        foregroundColor: Colors.white,
        actions: [IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: _allowed ? _load : null), const SizedBox(width: 4)],
      ),
      body: body,
    );
  }
}

/// กล่องยืนยันที่ต้องพิมพ์ "ยืนยัน" / "CONFIRM" ก่อนเปิดปุ่ม — ใช้กับหน้าล้าง/เริ่มใหม่
class SaTypeConfirmDialog extends StatefulWidget {
  final String title;
  final String message;
  final String action;
  final Widget? extra;
  final String? word; // คำที่ต้องพิมพ์ (ว่าง = ยืนยัน / CONFIRM)
  const SaTypeConfirmDialog({super.key, required this.title, required this.message, required this.action, this.extra, this.word});

  @override
  State<SaTypeConfirmDialog> createState() => _SaTypeConfirmDialogState();
}

class _SaTypeConfirmDialogState extends State<SaTypeConfirmDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final word = widget.word ?? (e ? 'CONFIRM' : 'ยืนยัน');
    return AlertDialog(
      title: Row(children: [const Icon(Icons.warning_amber_rounded, color: Colors.red), const SizedBox(width: 8), Expanded(child: Text(widget.title))]),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.message),
          if (widget.extra != null) ...[const SizedBox(height: 8), widget.extra!],
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: e ? 'Type $word to continue' : 'พิมพ์ "$word" เพื่อเปิดปุ่ม', border: const OutlineInputBorder(), isDense: true),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppL10n(e).cancel)),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: _c.text.trim() == word ? () => Navigator.pop(context, true) : null,
          child: Text(widget.action),
        ),
      ],
    );
  }
}
