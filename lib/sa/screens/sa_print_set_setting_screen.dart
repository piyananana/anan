// lib/sa/screens/sa_print_set_setting_screen.dart — ตั้งค่าชุดพิมพ์ต่อประเภทเอกสาร (user 2026-12-30, project_print_set D6)
//   แยกจากกล่องพิมพ์: ตั้งได้ทันทีโดยไม่ต้องรอให้มีเอกสาร
//   ซ้าย: ประเภทเอกสารของทุกต้นทางของชุดพิมพ์ (IM / AR / AP / CM / GL / PO / PR / QT / SO / MO / เอกสารต้นทุน / หักกลบ)
//   ขวา: เปิดกล่องพิมพ์อัตโนมัติหลังโพสต์ + ค่าติ๊กเริ่มต้นของแต่ละรายการในชุด (ค่าระบบ / ค่าที่ใช้) + ฟอร์มที่ผูก
//   แก้ไขได้เฉพาะผู้ดูแลระบบ (administrator / developer) — backend ตรวจซ้ำ
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/models/im_print_form.dart';
import '../../im/services/im_print_form_service.dart';
import '../../im/widgets/im_master_kit.dart';
import '../services/sa_language_provider.dart';
import '../widgets/sa_doc_appbar_actions.dart';

class SaPrintSetSettingScreen extends StatefulWidget {
  const SaPrintSetSettingScreen({super.key});

  @override
  State<SaPrintSetSettingScreen> createState() => _SaPrintSetSettingScreenState();
}

class _SaPrintSetSettingScreenState extends State<SaPrintSetSettingScreen> with AutomaticKeepAliveClientMixin {
  final _svc = ImPrintFormService();
  final _search = TextEditingController();
  final GlobalKey<_DetailState> _detailKey = GlobalKey();
  List<PrintSetDocSetting> _rows = [];
  bool _canEdit = false;
  bool _loading = true;
  String? _module; // กรองต้นทาง
  bool _onlyCustom = false;
  PrintSetDocSetting? _selected;
  bool _isEnglish = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final (rows, canEdit) = await _svc.fetchPrintSetSettings();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _canEdit = canEdit;
        final s = _selected;
        _selected = s == null ? null : rows.where((r) => r.module == s.module && r.docId == s.docId).firstOrNull;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<bool> _confirmLeave() async {
    final d = _detailKey.currentState;
    if (d != null && d.isDirty) return confirmDiscardChanges(context, _isEnglish);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final q = _search.text.trim().toLowerCase();
    final modules = <String, String>{for (final r in _rows) r.module: r.moduleName(e)};
    final base = _rows
        .where((r) =>
            q.isEmpty ||
            r.docCode.toLowerCase().contains(q) ||
            r.docNameTh.toLowerCase().contains(q) ||
            r.docNameEn.toLowerCase().contains(q) ||
            r.moduleNameTh.toLowerCase().contains(q) ||
            r.moduleNameEn.toLowerCase().contains(q))
        .where((r) => _module == null || r.module == _module)
        .toList();
    final shown = base.where((r) => !_onlyCustom || r.isCustom).toList();
    final sel = _selected;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 340,
      barActions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: () async {
            if (!await _confirmLeave()) return;
            await _load();
          },
        ),
      ],
      list: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ImMasterListHeader(
          searchCtrl: _search,
          hint: e ? 'Search document type' : 'ค้นหา ประเภทเอกสาร',
          onSearch: (_) => setState(() {}),
          countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} document type(s)' : 'ทั้งหมด ${shown.length} ประเภทเอกสาร'),
          filters: [
            ImMasterPopupFilter(
              label: e ? 'Module' : 'ต้นทาง',
              value: _module,
              valueLabel: _module == null ? null : modules[_module],
              options: [for (final m in modules.entries) (m.key, m.value)],
              allLabel: e ? 'All modules' : 'ทุกต้นทาง',
              onChanged: (v) => setState(() => _module = v),
            ),
            ImMasterFilterChip(
                label: '${e ? 'Customised' : 'ตั้งค่าแล้ว'} ${base.where((r) => r.isCustom).length}',
                on: _onlyCustom,
                onTap: () => setState(() => _onlyCustom = !_onlyCustom)),
          ],
        ),
        Expanded(
          child: _loading && _rows.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : shown.isEmpty
                  ? Center(child: Text(e ? 'No document types found' : 'ไม่พบประเภทเอกสาร', style: const TextStyle(color: ImKit.ink2)))
                  : ListView.builder(
                      padding: const EdgeInsets.only(top: 2, bottom: 12),
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final r = shown[i];
                        final head = i == 0 || shown[i - 1].module != r.module;
                        final card = ImMasterListCard(
                          code: '${r.docCode}  ${r.docName(e)}',
                          chips: [
                            if (r.autoOpen) ImKit.chip(e ? 'Auto open' : 'เปิดอัตโนมัติ', ImKit.blueSoft, ImKit.blue),
                            if (r.customCount > 0) ImKit.chip(e ? 'Ticks ${r.customCount}' : 'ติ๊ก ${r.customCount}', ImKit.goldSoft, ImKit.amber),
                          ],
                          name: r.items.where(r.effective).map((c) => c.name(e)).join(' + '),
                          meta: TextSpan(
                              text: [
                            '${r.items.length} ${e ? 'item(s) in the set' : 'รายการในชุด'}',
                            if (r.sysDocType.isNotEmpty) '${e ? 'system type' : 'ประเภทระบบ'} ${r.sysDocType}',
                            if (!r.isActive) (e ? 'inactive' : 'หยุดใช้'),
                          ].join(' · ')),
                          selected: sel?.module == r.module && sel?.docId == r.docId,
                          active: r.isActive,
                          onTap: () async {
                            if (sel?.module == r.module && sel?.docId == r.docId) return;
                            if (!await _confirmLeave()) return;
                            setState(() => _selected = r);
                          },
                        );
                        if (!head) return card;
                        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 12, 6),
                            child: Text(r.moduleName(e), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ImKit.ink2)),
                          ),
                          card,
                        ]);
                      },
                    ),
        ),
      ]),
      detail: sel == null
          ? ImListToggle.placeholder(context, Icons.print_outlined, e ? 'Select a document type to set up its print set' : 'เลือกประเภทเอกสารเพื่อตั้งค่าชุดพิมพ์')
          : _Detail(
              key: _detailKey,
              row: sel,
              siblings: _rows.where((r) => r.module == sel.module && r.sysDocType == sel.sysDocType && r.docId != sel.docId).toList(),
              canEdit: _canEdit,
              onClose: () async {
                if (!await _confirmLeave()) return;
                setState(() => _selected = null);
              },
              onSaved: () => setState(() {}),
            ),
    );
  }
}

class _Detail extends StatefulWidget {
  final PrintSetDocSetting row;
  final List<PrintSetDocSetting> siblings; // ประเภทเอกสารอื่นของต้นทางเดียวกันที่ประเภทระบบเดียวกัน (รายการชุดเดียวกัน)
  final bool canEdit;
  final VoidCallback onClose;
  final VoidCallback onSaved;
  const _Detail({super.key, required this.row, required this.siblings, required this.canEdit, required this.onClose, required this.onSaved});

  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> with ImMasterKit {
  final _svc = ImPrintFormService();
  bool _editing = false;
  bool _saving = false;
  bool _isEnglish = false;
  bool _auto = false;
  Map<String, bool> _eff = {}; // ค่าที่ใช้ของแต่ละรายการ (key → ติ๊ก)
  bool _applySiblings = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => !_editing;

  PrintSetDocSetting get _r => widget.row;

  void _fromRow() {
    _auto = _r.autoOpen;
    _eff = {for (final c in _r.items) c.key: _r.effective(c)};
    _applySiblings = false;
  }

  bool get isDirty => _editing && (_auto != _r.autoOpen || _r.items.any((c) => _eff[c.key] != _r.effective(c)));

  @override
  void initState() {
    super.initState();
    _fromRow();
  }

  @override
  void didUpdateWidget(covariant _Detail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.row.module != widget.row.module || oldWidget.row.docId != widget.row.docId) {
      _editing = false;
      _fromRow();
      kScrollTop();
    }
  }

  // เก็บเฉพาะรายการที่ต่างจากค่าระบบ — ตรงค่าระบบหมด + ไม่เปิดอัตโนมัติ = ลบแถว (กลับไปใช้ค่าระบบ)
  Map<String, bool> get _ticks => {for (final c in _r.items) if (_eff[c.key] != c.checked) c.key: _eff[c.key] ?? c.checked};

  Future<void> _save() async {
    setState(() => _saving = true);
    final e = _isEnglish;
    try {
      final ticks = _ticks;
      final targets = [_r, if (_applySiblings) ...widget.siblings];
      for (final t in targets) {
        await _svc.savePrintSetSetting(t.module, t.docId, autoOpen: _auto, ticks: ticks);
        t.autoOpen = _auto;
        t.ticks = Map.of(ticks);
        t.updatedAt = DateTime.now();
      }
      if (!mounted) return;
      setState(() => _editing = false);
      widget.onSaved();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e ? 'Saved ${targets.length} document type(s)' : 'บันทึกแล้ว ${targets.length} ประเภทเอกสาร'), backgroundColor: Colors.green));
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _resetSystem() => setState(() {
        _auto = false;
        _eff = {for (final c in _r.items) c.key: c.checked};
      });

  String _groupLabel(String g, bool e) => switch (g) {
        'self' => e ? 'This document' : 'เอกสารนี้',
        'linked' => e ? 'Documents it feeds' : 'เอกสารที่ส่งต่อ',
        'origin' => e ? 'Source documents' : 'เอกสารต้นทาง',
        _ => g,
      };

  Widget _tickChip(bool on, bool e) =>
      on ? ImKit.chip(e ? 'Ticked' : 'ติ๊ก', ImKit.okSoft, ImKit.ok) : ImKit.chip(e ? 'Not ticked' : 'ไม่ติ๊ก', ImKit.ro, ImKit.ink2);

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final r = _r;
    final acts = kStdActs(
      saving: _saving,
      onClose: widget.onClose,
      onEdit: widget.canEdit ? () => setState(() => _editing = true) : null,
      onCancel: () async {
        if (isDirty && !await confirmDiscardChanges(context, e)) return;
        setState(() {
          _editing = false;
          _fromRow();
        });
      },
      onSave: _save,
    );
    // เอกสารที่มีขั้นโพสต์ (PR/PO/QT/SO/MO จบที่อนุมัติ — ไม่เปิดอัตโนมัติ)
    final postable = !const {'PO', 'PR', 'QT', 'SO', 'MO'}.contains(r.module);
    final custom = r.items.where((c) => _eff[c.key] != c.checked).length;
    final ticked = r.items.where((c) => _eff[c.key] == true).length;
    final cols = <KCol>[
      KCol(e ? 'Group' : 'กลุ่ม', 2),
      KCol(e ? 'Item' : 'รายการ', 4),
      KCol(e ? 'Form' : 'แบบฟอร์ม', 4),
      KCol(e ? 'System default' : 'ค่าระบบ', 2),
      KCol(e ? 'In use' : 'ค่าที่ใช้', 2),
    ];
    final rows = <List<Widget>>[
      for (final c in r.items)
        <Widget>[
          Text(_groupLabel(c.group, e), style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
          Text(c.name(e), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          Text(
              c.formCode != null
                  ? '${c.formCode}  ${(e ? c.formNameEn : c.formNameTh) ?? ''}'
                  : c.group == 'self'
                      ? (e ? 'No form assigned' : 'ยังไม่ได้ผูกแบบฟอร์ม')
                      : (e ? 'Form of that document type' : 'ตามประเภทเอกสารของเอกสารนั้น'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: c.group == 'self' && c.formCode == null ? ImKit.red : ImKit.ink2)),
          _tickChip(c.checked, e),
          _editing
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: Checkbox(value: _eff[c.key] ?? c.checked, onChanged: (v) => setState(() => _eff[c.key] = v ?? false)),
                )
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  _tickChip(_eff[c.key] ?? c.checked, e),
                  if (_eff[c.key] != c.checked) ...[const SizedBox(width: 4), const Icon(Icons.edit_outlined, size: 13, color: ImKit.amber)],
                ]),
        ],
    ];
    final when = r.updatedAt == null ? null : DateFormat('dd/MM/yyyy HH:mm').format(r.updatedAt!);
    return kPage(
      header: kHeaderBar(code: r.docCode, title: '${r.docName(e)} · ${r.moduleName(e)}', badges: [if (_editing) kEditingBadge()], acts: acts, busy: _saving),
      top: kKpis([
        ImKpi(e ? 'Auto open after post' : 'เปิดอัตโนมัติหลังโพสต์', _auto ? (e ? 'On' : 'เปิด') : (e ? 'Off' : 'ปิด'),
            e ? 'print box opens right after posting' : 'กล่องพิมพ์เปิดทันทีหลังโพสต์'),
        ImKpi(e ? 'Items in the set' : 'รายการในชุด', '${r.items.length}', e ? '$ticked ticked by default' : 'ติ๊กไว้ก่อน $ticked รายการ'),
        ImKpi(e ? 'Changed from system' : 'ต่างจากค่าระบบ', '$custom', custom == 0 ? (e ? 'uses system defaults' : 'ใช้ค่าระบบทั้งหมด') : (e ? 'item(s) changed' : 'รายการที่ตั้งเอง'),
            warn: custom > 0),
        ImKpi(e ? 'Last changed' : 'แก้ไขล่าสุด', when ?? '-', r.updatedBy ?? (e ? 'never set' : 'ยังไม่เคยตั้งค่า')),
      ]),
      sections: [
        (
          0,
          e ? 'After posting' : 'หลังโพสต์',
          kCard(
            title: e ? 'After posting' : 'หลังโพสต์',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              kChecks([
                kCk(e ? 'Open the print box automatically after posting' : 'เปิดกล่องพิมพ์อัตโนมัติหลังโพสต์', _auto, _editing ? (v) => setState(() => _auto = v) : null),
              ]),
              const SizedBox(height: 6),
              kNote(postable
                  ? (e
                      ? 'Only users with the print right on the document menu see the box. Off = users press "Print" themselves.'
                      : 'เปิดเฉพาะผู้ใช้ที่มีสิทธิ์พิมพ์ของเมนูเอกสาร — ปิด = ผู้ใช้กดปุ่ม "พิมพ์" เอง')
                  : (e
                      ? 'This document type is approved, not posted, so the box never opens automatically.'
                      : 'ประเภทเอกสารนี้จบที่อนุมัติ ไม่มีขั้นโพสต์ กล่องพิมพ์จึงไม่เปิดอัตโนมัติ'),
                  color: postable
                      ? ImKit.ink3
                      : ImKit.amber),
            ]),
          ),
        ),
        (
          1,
          e ? 'Default ticks' : 'ค่าติ๊กเริ่มต้น',
          kCard(
            title: e ? 'Items in the print set' : 'รายการในชุดพิมพ์',
            count: e ? 'what is ticked when the print box opens' : 'รายการที่ติ๊กไว้ก่อนเมื่อเปิดกล่องพิมพ์',
            trailing: _editing ? TextButton(onPressed: _resetSystem, child: Text(e ? 'Back to system default' : 'กลับไปใช้ค่าระบบ')) : null,
            padding: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              kTable(cols, rows, minWidth: 640, rowMinHeight: 42, empty: e ? 'No items' : 'ไม่มีรายการ'),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: kNote(e
                    ? 'An item only appears when the document has it (for example, the WHT certificate only when tax was withheld). Users can still tick or untick in the print box. Forms are set in the print form designer.'
                    : 'รายการจะแสดงในกล่องพิมพ์เฉพาะเมื่อเอกสารมีจริง (เช่น หนังสือรับรองหัก ณ ที่จ่ายเฉพาะเมื่อมีภาษีหัก) ผู้ใช้ยังติ๊กเพิ่ม/เอาออกเองได้ในกล่องพิมพ์ — แบบฟอร์มตั้งที่หน้าออกแบบฟอร์ม'),
              ),
            ]),
          ),
        ),
        if (_editing && widget.siblings.isNotEmpty)
          (
            2,
            e ? 'Apply to' : 'ใช้กับ',
            kCard(
              title: e ? 'Apply to other document types' : 'ใช้กับประเภทเอกสารอื่นด้วย',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                kChecks([
                  kCk(
                      e
                          ? 'Also save to ${widget.siblings.length} other type(s) with system type ${r.sysDocType}'
                          : 'บันทึกให้อีก ${widget.siblings.length} ประเภทที่ประเภทระบบ ${r.sysDocType} เดียวกันด้วย',
                      _applySiblings,
                      (v) => setState(() => _applySiblings = v)),
                ]),
                const SizedBox(height: 6),
                kNote(widget.siblings.map((s) => '${s.docCode} ${s.docName(e)}').join(' · ')),
              ]),
            ),
          ),
      ],
    );
  }
}
