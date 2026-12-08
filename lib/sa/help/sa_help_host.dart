// lib/sa/help/sa_help_host.dart — แผงคู่มือหน้าจอด้านขวา + ปุ่ม ? ข้างชื่อหน้าจอ (MenuTitle)
// user 2026-12-05 (project_lot_serial_help_design ข้อ 7ก): กด ? เปิดแผงด้านขวา ทำงานหน้าจอต่อได้ขณะเปิด
// ช่องที่กำลังกรอก (focus) → แผงเลื่อนไปที่คำอธิบายของช่องนั้นในแท็บ "ฟิลด์" (จับคู่จากป้ายของช่อง)
// HomeScreen ห่อทุกแท็บด้วย MenuHelpHost (ใต้ MenuScope) — หน้าจอไม่ต้องแก้อะไร
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/sa_menu.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import 'sa_help_content.dart';
import 'sa_help_note_service.dart';

class MenuHelpHost extends StatefulWidget {
  final Widget child;

  /// เปิด/ปิดแผงจากนอกแท็บ (เช่น ปุ่ม ? ท้ายคำว่า "หน้าแรก" บนแถบบน) — null = ใช้ปุ่ม ? ใน MenuTitle
  final ValueNotifier<bool>? controller;
  const MenuHelpHost({super.key, required this.child, this.controller});

  /// สถานะแผงคู่มือของแท็บนี้ (null = ไม่ได้อยู่ในแท็บเมนู เช่น หน้าที่ push ซ้อน)
  static MenuHelpScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MenuHelpScope>();

  @override
  State<MenuHelpHost> createState() => _MenuHelpHostState();
}

class MenuHelpScope extends InheritedWidget {
  final bool open;
  final VoidCallback toggle;
  const MenuHelpScope({super.key, required this.open, required this.toggle, required super.child});

  @override
  bool updateShouldNotify(MenuHelpScope oldWidget) => oldWidget.open != open;
}

class _MenuHelpHostState extends State<MenuHelpHost> {
  bool _open = false;
  final _focusLabel = ValueNotifier<String?>(null);

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_onController);
    if (widget.controller?.value == true) {
      _open = true;
      FocusManager.instance.addListener(_onFocus);
    }
  }

  void _onController() {
    final v = widget.controller!.value;
    if (v != _open) _setOpen(v);
  }

  void _toggle() {
    final c = widget.controller;
    if (c != null) {
      c.value = !_open; // _onController เปิด/ปิดให้
    } else {
      _setOpen(!_open);
    }
  }

  void _setOpen(bool v) {
    setState(() => _open = v);
    if (_open) {
      // เปิดแผงที่แท็บภาพรวมเสมอ (user 2026-12-05) — ช่องที่ focus ค้างอยู่ก่อนเปิดไม่ดึงไปแท็บฟิลด์
      // เลื่อนไปที่ฟิลด์เฉพาะเมื่อผู้ใช้คลิกช่องหลังเปิดแผงแล้ว
      _focusLabel.value = null;
      FocusManager.instance.addListener(_onFocus);
    } else {
      FocusManager.instance.removeListener(_onFocus);
    }
  }

  // ป้ายของช่องที่กำลังกรอก — เฉพาะช่องในแท็บนี้ (แท็บอื่นมีแผงของตัวเอง)
  void _onFocus() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null || !mounted) return;
    if (ctx.findAncestorStateOfType<_MenuHelpHostState>() != this) return;
    String? label;
    ctx.visitAncestorElements((e) {
      final w = e.widget;
      InputDecoration? d;
      if (w is InputDecorator) d = w.decoration;
      if (w is TextField) d = w.decoration;
      if (d != null) {
        label = d.labelText ?? _textOf(d.label) ?? d.hintText;
        if (label != null && label!.trim().isNotEmpty) return false;
      }
      return e.widget is! MenuHelpHost;
    });
    if (label != null && label!.trim().isNotEmpty) _focusLabel.value = label;
  }

  static String? _textOf(Widget? w) {
    if (w is Text) return w.data ?? w.textSpan?.toPlainText();
    if (w is RichText) return w.text.toPlainText();
    return null;
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onController);
    FocusManager.instance.removeListener(_onFocus);
    _focusLabel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final menu = MenuScope.of(context);
    final scoped = MenuHelpScope(open: _open, toggle: _toggle, child: widget.child);
    return LayoutBuilder(builder: (context, c) {
      final w = (c.maxWidth * 0.42).clamp(280.0, 400.0);
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: scoped),
        if (_open && menu != null)
          SizedBox(
            width: w,
            child: _HelpPane(key: ValueKey(menu.targetPath), menu: menu, focusLabel: _focusLabel, onClose: _toggle),
          ),
      ]);
    });
  }
}

/// ปุ่ม ? ข้างชื่อหน้าจอ — MenuTitle วางให้อัตโนมัติเมื่ออยู่ใน MenuHelpHost
class MenuHelpButton extends StatelessWidget {
  final Color? color;
  const MenuHelpButton({super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final s = MenuHelpHost.maybeOf(context);
    if (s == null) return const SizedBox.shrink();
    final e = context.watch<LanguageProvider>().isEnglish;
    return IconButton(
      icon: Icon(s.open ? Icons.help : Icons.help_outline, size: 20, color: color),
      tooltip: s.open ? (e ? 'Close help' : 'ปิดคู่มือ') : (e ? 'Help for this screen' : 'คู่มือหน้าจอนี้'),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      onPressed: s.toggle,
    );
  }
}

// ── แผงคู่มือ ────────────────────────────────────────────────────────────────
enum _Tab { overview, fields, steps, gl, notes }

class _HelpPane extends StatefulWidget {
  final Menu menu;
  final ValueNotifier<String?> focusLabel;
  final VoidCallback onClose;
  const _HelpPane({super.key, required this.menu, required this.focusLabel, required this.onClose});

  @override
  State<_HelpPane> createState() => _HelpPaneState();
}

class _HelpPaneState extends State<_HelpPane> {
  ScreenHelp? _help;
  bool _loading = true;
  _Tab _tab = _Tab.overview;
  String _query = '';
  int? _hit; // ช่องที่ตรงกับช่องที่กำลังกรอก
  final _fieldKeys = <int, GlobalKey>{};
  final _search = TextEditingController();

  // หมายเหตุบริษัท
  final _noteSvc = HelpNoteService();
  HelpNote? _note;
  String? _noteError;
  bool _noteEditing = false, _noteSaving = false;
  final _noteTh = TextEditingController(), _noteEn = TextEditingController();

  String get _target => widget.menu.targetPath ?? '';

  @override
  void initState() {
    super.initState();
    widget.focusLabel.addListener(_onFocusLabel);
    HelpContent.of(_target).then((h) {
      if (!mounted) return;
      setState(() {
        _help = h;
        _loading = false;
        if (h == null) _tab = _Tab.notes; // ยังไม่มีคู่มือมาตรฐาน = ไม่มีแท็บภาพรวม
      });
    });
    _loadNote();
  }

  Future<void> _loadNote() async {
    try {
      final n = await _noteSvc.fetch(_target);
      if (mounted) setState(() { _note = n; _noteError = null; });
    } catch (e) {
      if (mounted) setState(() => _noteError = '$e');
    }
  }

  void _onFocusLabel() {
    final label = widget.focusLabel.value;
    final h = _help;
    if (label == null || h == null) return;
    final k = HelpContent.normLabel(label);
    final i = h.fields.indexWhere((f) => f.keys.contains(k));
    if (i < 0) return;
    setState(() {
      _tab = _Tab.fields;
      _query = '';
      _search.clear();
      _hit = i;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _fieldKeys[i]?.currentContext;
      if (c != null) Scrollable.ensureVisible(c, alignment: 0.15, duration: const Duration(milliseconds: 200));
    });
  }

  @override
  void dispose() {
    widget.focusLabel.removeListener(_onFocusLabel);
    _search.dispose();
    _noteTh.dispose();
    _noteEn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final th = ScreenTheme.of(context);
    final name = e && widget.menu.menuNameEn.isNotEmpty ? widget.menu.menuNameEn : widget.menu.menuName;
    final h = _help;
    final tabs = <(_Tab, String)>[
      if (h != null) (_Tab.overview, e ? 'Overview' : 'ภาพรวม'),
      if (h != null && h.fields.isNotEmpty) (_Tab.fields, e ? 'Fields' : 'ฟิลด์'),
      if (h != null && !h.steps.isEmpty) (_Tab.steps, e ? 'How to' : 'วิธีใช้'),
      if (h != null && !h.gl.isEmpty) (_Tab.gl, e ? 'Accounting' : 'ผลทางบัญชี'),
      (_Tab.notes, e ? 'Company notes' : 'หมายเหตุบริษัท'),
    ];
    // ระหว่างโหลดคู่มือยังไม่มีแท็บภาพรวม — อย่าเปลี่ยน _tab ไม่งั้นค้างที่หมายเหตุบริษัท
    if (!_loading && !tabs.any((t) => t.$1 == _tab)) _tab = tabs.first.$1;

    return Material(
      color: Colors.white,
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border(left: BorderSide(color: Colors.grey.shade400))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: th.soft, // โทนอ่อนกว่า AppBar ของหน้าจอ ไม่ให้ดูเป็นแถบเดียวกัน
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            constraints: const BoxConstraints(minHeight: 56),
            child: Row(children: [
              Icon(Icons.help_outline, color: th.ink, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${e ? 'Help' : 'คู่มือ'}: $name',
                    style: TextStyle(color: th.ink, fontWeight: FontWeight.w600, fontSize: 15), maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
              IconButton(icon: Icon(Icons.close, color: th.ink), tooltip: e ? 'Close' : 'ปิด', onPressed: widget.onClose),
            ]),
          ),
          Container(height: 1, color: th.strip),
          Container(
            color: Color.lerp(th.soft, Colors.white, 0.6),
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Wrap(spacing: 4, runSpacing: 4, children: [
              for (final t in tabs)
                _TabChip(label: t.$2, on: _tab == t.$1, color: th.ink, onTap: () => setState(() => _tab = t.$1)),
            ]),
          ),
          Container(height: 1, color: Colors.grey.shade300),
          Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : _body(e, th)),
        ]),
      ),
    );
  }

  Widget _body(bool e, ScreenThemeColors th) {
    final h = _help;
    switch (_tab) {
      case _Tab.overview:
        return ListView(padding: const EdgeInsets.all(14), children: [
          ..._rich(h!.overview.of(e)),
          if (h.related.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(e ? 'Related screens' : 'หน้าจอที่เกี่ยวข้อง', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final r in h.related) _relatedChip(r, e, th)]),
          ],
        ]);
      case _Tab.fields:
        return _fields(h!, e, th);
      case _Tab.steps:
        return ListView(padding: const EdgeInsets.all(14), children: _rich(h!.steps.of(e)));
      case _Tab.gl:
        return ListView(padding: const EdgeInsets.all(14), children: _rich(h!.gl.of(e)));
      case _Tab.notes:
        return _notes(e, th);
    }
  }

  Widget _relatedChip(String target, bool e, ScreenThemeColors th) {
    final m = MenuOpener.menuByTarget?.call(target);
    if (m == null) return const SizedBox.shrink(); // ผู้ใช้ไม่มีเมนูนั้น
    final n = e && m.menuNameEn.isNotEmpty ? m.menuNameEn : m.menuName;
    return ActionChip(
      label: Text(n, style: TextStyle(color: th.ink, fontSize: 12.5)),
      avatar: Icon(Icons.open_in_new, size: 14, color: th.ink),
      backgroundColor: th.soft,
      side: BorderSide.none,
      visualDensity: VisualDensity.compact,
      onPressed: () => MenuOpener.open(target),
    );
  }

  Widget _fields(ScreenHelp h, bool e, ScreenThemeColors th) {
    final q = HelpContent.normLabel(_query);
    final rows = <int>[
      for (var i = 0; i < h.fields.length; i++)
        if (q.isEmpty ||
            h.fields[i].keys.any((k) => k.contains(q)) ||
            h.fields[i].desc.of(e).toLowerCase().contains(q))
          i,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
        child: SizedBox(
          height: 36,
          child: TextField(
            controller: _search,
            onChanged: (v) => setState(() => _query = v),
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              hintText: e ? 'Search fields' : 'ค้นหาฟิลด์',
              prefixIcon: const Icon(Icons.search, size: 18),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        child: Text(e ? '* = required · click a field on the screen to jump here' : '* = ต้องกรอก · คลิกช่องบนหน้าจอเพื่อเลื่อนมาที่คำอธิบาย',
            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
      ),
      Expanded(
        child: rows.isEmpty
            ? Center(child: Text(e ? 'No matching field' : 'ไม่พบฟิลด์', style: const TextStyle(color: Colors.grey)))
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final i in rows) _fieldRow(h.fields[i], i, e, th),
                ]),
              ),
      ),
    ]);
  }

  Widget _fieldRow(HelpField f, int i, bool e, ScreenThemeColors th) {
    final hit = _hit == i;
    return Container(
      key: _fieldKeys.putIfAbsent(i, () => GlobalKey()),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: hit ? th.soft : null,
        border: Border.all(color: hit ? th.ink : Colors.grey.shade300),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text.rich(TextSpan(children: [
          TextSpan(text: f.label.of(e), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
          if (f.required) const TextSpan(text: ' *', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
        ])),
        const SizedBox(height: 3),
        ..._rich(f.desc.of(e), size: 13),
      ]),
    );
  }

  Widget _notes(bool e, ScreenThemeColors th) {
    if (_noteError != null && _note == null) {
      return Center(child: Text(e ? 'Could not load company notes' : 'โหลดหมายเหตุบริษัทไม่สำเร็จ', style: const TextStyle(color: Colors.grey)));
    }
    final n = _note;
    if (n == null) return const Center(child: CircularProgressIndicator());
    if (_noteEditing) {
      return ListView(padding: const EdgeInsets.all(12), children: [
        Text(e ? 'Notes for this company only — e.g. internal rules for this screen.' : 'หมายเหตุเฉพาะบริษัทนี้ เช่น ระเบียบภายในสำหรับหน้าจอนี้',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
        const SizedBox(height: 10),
        TextField(controller: _noteTh, minLines: 5, maxLines: 14, decoration: const InputDecoration(labelText: 'ภาษาไทย', border: OutlineInputBorder(), alignLabelWithHint: true)),
        const SizedBox(height: 10),
        TextField(controller: _noteEn, minLines: 3, maxLines: 14, decoration: const InputDecoration(labelText: 'English', border: OutlineInputBorder(), alignLabelWithHint: true)),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: _noteSaving ? null : () => setState(() => _noteEditing = false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: th.bar),
            onPressed: _noteSaving ? null : () => _saveNote(e),
            child: Text(_noteSaving ? (e ? 'Saving...' : 'กำลังบันทึก...') : (e ? 'Save' : 'บันทึก')),
          ),
        ]),
      ]);
    }
    final text = n.text(e);
    return ListView(padding: const EdgeInsets.all(14), children: [
      if (text.isEmpty)
        Text(e ? 'No company notes for this screen yet.' : 'ยังไม่มีหมายเหตุของบริษัทสำหรับหน้าจอนี้', style: const TextStyle(color: Colors.grey))
      else
        ..._rich(text),
      if (n.updatedBy != null) ...[
        const SizedBox(height: 10),
        Text('${e ? 'Last edited by' : 'แก้ไขล่าสุดโดย'} ${n.updatedBy}${n.updatedAt != null ? ' · ${_fmt(n.updatedAt!)}' : ''}',
            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
      ],
      if (n.canEdit) ...[
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.edit_note, size: 18),
            label: Text(text.isEmpty ? (e ? 'Add note' : 'เพิ่มหมายเหตุ') : (e ? 'Edit note' : 'แก้ไขหมายเหตุ')),
            onPressed: () => setState(() {
              _noteTh.text = n.noteTh;
              _noteEn.text = n.noteEn;
              _noteEditing = true;
            }),
          ),
        ),
      ],
      if (_help == null) ...[
        const SizedBox(height: 18),
        Text(e ? 'The standard help for this screen is not written yet.' : 'ยังไม่มีคู่มือมาตรฐานสำหรับหน้าจอนี้',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
      ],
    ]);
  }

  static String _fmt(DateTime d) {
    final l = d.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:${two(l.minute)}';
  }

  Future<void> _saveNote(bool e) async {
    setState(() => _noteSaving = true);
    try {
      final n = await _noteSvc.save(_target, _noteTh.text, _noteEn.text);
      if (!mounted) return;
      setState(() {
        _note = n;
        _noteEditing = false;
      });
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('${e ? 'Save failed' : 'บันทึกไม่สำเร็จ'}: $err')));
    } finally {
      if (mounted) setState(() => _noteSaving = false);
    }
  }

  // ข้อความแบบง่าย: "## " หัวข้อ, "- " จุด, "1. " ลำดับ, บรรทัดว่าง = ย่อหน้าใหม่
  static List<Widget> _rich(String text, {double size = 14}) {
    final out = <Widget>[];
    final base = TextStyle(fontSize: size, height: 1.5, color: const Color(0xFF263238));
    for (final raw in text.split('\n')) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        out.add(SizedBox(height: size * 0.5));
        continue;
      }
      if (line.startsWith('## ')) {
        out.add(Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 2),
          child: Text(line.substring(3), style: base.copyWith(fontWeight: FontWeight.w700, fontSize: size + 0.5)),
        ));
        continue;
      }
      final bullet = RegExp(r'^(\s*)- (.*)$').firstMatch(line);
      final num = RegExp(r'^(\s*)(\d+)\. (.*)$').firstMatch(line);
      if (bullet != null || num != null) {
        final indent = (bullet ?? num)!.group(1)!.length;
        final mark = bullet != null ? '-' : '${num!.group(2)}.';
        final body = bullet != null ? bullet.group(2)! : num!.group(3)!;
        out.add(Padding(
          padding: EdgeInsets.only(left: 4.0 + indent * 8, top: 1, bottom: 1),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: bullet != null ? 14 : 22, child: Text(mark, style: base)),
            Expanded(child: Text(body, style: base)),
          ]),
        ));
        continue;
      }
      out.add(Text(line, style: base));
    }
    return out;
  }
}

class _TabChip extends StatelessWidget {
  final String label;
  final bool on;
  final Color color;
  final VoidCallback onTap;
  const _TabChip({required this.label, required this.on, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: on ? Colors.white : Colors.transparent,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
        ),
        child: Text(label, style: TextStyle(fontSize: 12.5, color: on ? color : Colors.grey.shade700, fontWeight: on ? FontWeight.w600 : FontWeight.normal)),
      ),
    );
  }
}
