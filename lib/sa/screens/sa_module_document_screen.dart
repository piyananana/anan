// lib/sa/screens/sa_module_document_screen.dart — ประเภทเอกสารและเลขที่ แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: ต้นไม้ตามโมดูล (หัวข้อ → ประเภทเอกสาร) + ตัวกรอง
//   ขวา: โหมดดู → แก้ไข / สำเนาเป็นรายการใหม่ / ลบ · ตัวเลขสรุป · การ์ดเลขที่อัตโนมัติ (ตัวอย่างสี, 3 เลขถัดไป, เตือนเลขซ้ำ, ใช้เลขว่างถัดไป)
//   · เลขที่ของแต่ละสาขา · ผู้ใช้ที่มีสิทธิ์ · จุดที่อ้างถึง
//   ระบบออกเลขที่ข้ามเลขที่ใช้แล้วเสมอ (utils/docNumber.js) · เปลี่ยนโมดูล/ประเภทเอกสารของระบบไม่ได้เมื่อมีเอกสารแล้ว
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_anan_module.dart';
import '../models/sa_master_summary.dart';
import '../models/sa_module_document.dart';
import '../services/sa_language_provider.dart';
import '../services/sa_module_document_service.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import '../widgets/sa_doc_appbar_actions.dart';
import '../widgets/sa_sys_doc_type_guide.dart';
import '../widgets/sa_user_master_detail_widget.dart' show saModuleName;

Map<String, String> saSysDocTypes(String module) => switch (module) {
      '01' => glSysDocType,
      '11' => arSysDocType,
      '21' => apSysDocType,
      '31' => imSysDocType,
      '41' => soSysDocType,
      '51' => poSysDocType,
      '61' => moSysDocType,
      '81' => cmSysDocType,
      _ => const {},
    };

/// ส่วนท้ายวันที่ของเลขที่ (ตรงกับ backend utils/docNumber.js)
String saDocDateSuffix(String fmt, DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final dd = d.day.toString().padLeft(2, '0');
  return switch (fmt) {
    'YY' => y.substring(2),
    'YYYY' => y,
    'YYMM' => y.substring(2) + m,
    'YYYYMM' => y + m,
    'YYMMDD' => y.substring(2) + m + dd,
    'YYYYMMDD' => y + m + dd,
    _ => '',
  };
}

String saBuildDocNo(String prefix, String suffix, String sep, int len, int n, [DateTime? d]) =>
    '$prefix${saDocDateSuffix(suffix, d ?? DateTime.now())}$sep${n.toString().padLeft(len <= 0 ? 4 : len, '0')}';

/// เลขที่แบบแยกสี: คำนำหน้า (น้ำเงิน) วันที่ (ทอง) อักษรคั่น (เทา) เลขลำดับ (เขียว)
Widget saColoredDocNo(String prefix, String suffix, String sep, int len, int n, {double size = 18, DateTime? date}) {
  final st = TextStyle(fontSize: size, fontWeight: FontWeight.w700, fontFamily: 'monospace');
  return Text.rich(TextSpan(children: [
    TextSpan(text: prefix, style: st.copyWith(color: ImKit.blue)),
    TextSpan(text: saDocDateSuffix(suffix, date ?? DateTime.now()), style: st.copyWith(color: ImKit.amber)),
    TextSpan(text: sep, style: st.copyWith(color: ImKit.ink3)),
    TextSpan(text: n.toString().padLeft(len <= 0 ? 4 : len, '0'), style: st.copyWith(color: ImKit.ok)),
  ]));
}

const saDocDateSuffixes = ['', 'YY', 'YYYY', 'YYMM', 'YYYYMM', 'YYMMDD', 'YYYYMMDD'];

class ModuleDocumentScreen extends StatefulWidget {
  final VoidCallback? onFieldsChanged; // เดิมใช้หลังนำเข้า Excel (ทะเบียนเมนูยังส่งมา)
  const ModuleDocumentScreen({super.key, this.onFieldsChanged});

  @override
  State<ModuleDocumentScreen> createState() => _ModuleDocumentScreenState();
}

class _ModuleDocumentScreenState extends State<ModuleDocumentScreen> with AutomaticKeepAliveClientMixin {
  final GlobalKey<_DocTreeState> _treeKey = GlobalKey();
  final GlobalKey<_DocDetailState> _detailKey = GlobalKey();
  final _svc = ModuleDocumentService();
  Mode _mode = Mode.none;
  ModuleDocument? _selected;
  ModuleDocument? _template; // ค่าเริ่มต้นของรายการใหม่ (สำเนา / เพิ่มใต้หัวข้อ)
  bool _templateIsCopy = false;
  int _requestSeq = 0;
  bool _isEnglish = false;

  @override
  bool get wantKeepAlive => true;

  Future<bool> _confirmLeave() async {
    final d = _detailKey.currentState;
    if (d != null && d.isDirty) return confirmDiscardChanges(context, _isEnglish);
    return true;
  }

  Future<void> _onAdd({ModuleDocument? parent}) async {
    if (!await _confirmLeave()) return;
    setState(() {
      _mode = Mode.add;
      _selected = null;
      _template = parent == null
          ? null
          : ModuleDocument(
              id: 0,
              docCode: '',
              docNameThai: '',
              docNameEng: '',
              parentId: parent.id,
              sortOrder: 0,
              isDocType: true,
              isAutoNumbering: true,
              formatPrefix: '',
              formatSeparator: '-',
              formatSuffixDate: 'YY',
              runningLength: 4,
              isActive: true,
              sysModule: parent.sysModule,
              sysDocType: '');
      _templateIsCopy = false;
      _requestSeq++;
    });
  }

  void _onCopy() {
    final s = _selected;
    if (s == null) return;
    setState(() {
      _mode = Mode.add;
      _template = s;
      _templateIsCopy = true;
      _selected = null;
      _requestSeq++;
    });
  }

  void _onEdit() => setState(() {
        _mode = Mode.edit;
        _requestSeq++;
      });

  Future<void> _onView(ModuleDocument d) async {
    if (_mode == Mode.view && _selected?.id == d.id) return;
    if (!await _confirmLeave()) return;
    _show(d);
  }

  void _show(ModuleDocument d) => setState(() {
        _mode = Mode.view;
        _selected = d;
        _template = null;
        _requestSeq++;
      });

  void _close() => setState(() {
        _mode = Mode.none;
        _selected = null;
        _template = null;
        _requestSeq++;
      });

  Future<void> _onCancel() async {
    if (!await _confirmLeave()) return;
    if (_mode == Mode.edit && _selected != null) {
      _show(_selected!);
    } else {
      _close();
    }
  }

  Future<void> _onSubmit(ModuleDocument d) async {
    final add = _mode == Mode.add;
    final saved = await _svc.saveChecked(d, isNew: add);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(add ? (_isEnglish ? 'Added' : 'เพิ่มสำเร็จ') : (_isEnglish ? 'Saved successfully' : 'บันทึกสำเร็จ'))));
    final rows = await _treeKey.currentState?.refresh();
    final id = saved?.id ?? (add ? null : d.id);
    final fresh = rows?.where((r) => id != null ? r.id == id : r.docCode == d.docCode).firstOrNull;
    if (!mounted) return;
    fresh == null ? _close() : _show(fresh);
  }

  Future<void> _onDelete() async {
    final d = _selected;
    if (d == null) return;
    final e = _isEnglish;
    final l = AppL10n(e);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.confirmDelete),
        content: Text(e
            ? 'Delete "${d.docCode} ${d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai}"? User permissions and branch numbering for it are removed too.'
            : 'ลบ "${d.docCode} ${d.docNameThai}" ? สิทธิ์ของผู้ใช้และเลขที่ของสาขาสำหรับรายการนี้จะถูกลบด้วย'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.delete, style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _svc.deleteChecked(d.id);
      _treeKey.currentState?.refresh();
      _close();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Deleted successfully' : 'ลบสำเร็จ')));
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final perm = MenuScope.of(context);
    final canCreate = perm?.canCreate ?? true;
    final view = _mode == Mode.view;
    final tree = _treeKey.currentState;
    return ImMasterShell(
      isEnglish: isEnglish,
      initialListWidth: 330,
      barActions: [
        if (canCreate) ImKit.barButton(context, isEnglish ? 'Add header' : 'เพิ่มหัวข้อ', Icons.add, () => _onAdd(), primary: true),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: isEnglish ? 'Refresh' : 'รีเฟรชรายการ',
          onPressed: () async {
            if (!await _confirmLeave()) return;
            final rows = await _treeKey.currentState?.refresh();
            final cur = _selected;
            if (cur != null && _mode != Mode.add) {
              final fresh = rows?.where((r) => r.id == cur.id).firstOrNull;
              fresh == null ? _close() : _show(fresh);
            } else {
              _close();
            }
          },
        ),
      ],
      list: _DocTree(
        key: _treeKey,
        selectedId: _mode == Mode.view || _mode == Mode.edit ? _selected?.id : null,
        onTap: _onView,
        onAddChild: canCreate ? (p) => _onAdd(parent: p) : null,
        onLoaded: () => setState(() {}),
      ),
      detail: _DocDetail(
        key: _detailKey,
        mode: _mode,
        selected: _mode == Mode.add ? null : _selected,
        template: _mode == Mode.add ? _template : null,
        templateIsCopy: _templateIsCopy,
        allRows: tree?.rows ?? const [],
        usage: tree?.usage[_selected?.id],
        requestSeq: _requestSeq,
        canEdit: perm?.canEdit ?? true,
        onSubmit: _onSubmit,
        onCancel: view ? _close : _onCancel,
        onEdit: view && (perm?.canEdit ?? true) ? _onEdit : null,
        onDelete: view && (perm?.canDelete ?? true) ? _onDelete : null,
        onCopy: view && canCreate && (_selected?.isDocType ?? false) ? _onCopy : null,
        onAddChild: view && canCreate && !(_selected?.isDocType ?? true) ? () => _onAdd(parent: _selected) : null,
        onChanged: () => _treeKey.currentState?.refresh(),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// ต้นไม้ (แผงซ้าย)
// ---------------------------------------------------------------------------
class _DocTree extends StatefulWidget {
  final int? selectedId;
  final ValueChanged<ModuleDocument> onTap;
  final ValueChanged<ModuleDocument>? onAddChild;
  final VoidCallback onLoaded;
  const _DocTree({super.key, required this.selectedId, required this.onTap, this.onAddChild, required this.onLoaded});

  @override
  State<_DocTree> createState() => _DocTreeState();
}

enum _DFlag { manual, noUser, branch, inactive }

class _DocTreeState extends State<_DocTree> {
  final _search = TextEditingController();
  List<ModuleDocument> rows = [];
  Map<int, SaModDocUsage> usage = {};
  final Set<int> _collapsed = {};
  String? _module;
  _DFlag? _flag;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<List<ModuleDocument>?> refresh() async {
    setState(() => _loading = true);
    List<ModuleDocument>? out;
    final svc = ModuleDocumentService();
    try {
      out = await svc.fetchRows();
      if (mounted) setState(() => rows = out!);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
    }
    try {
      final u = await svc.fetchUsage();
      if (mounted) setState(() => usage = u);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
    widget.onLoaded();
    return out;
  }

  bool _ok(ModuleDocument d, _DFlag? f) {
    if (!d.isDocType && f != null) return false;
    return switch (f) {
      null => true,
      _DFlag.manual => !d.isAutoNumbering,
      _DFlag.noUser => (usage[d.id]?.userCount ?? 0) == 0,
      _DFlag.branch => (usage[d.id]?.branchCount ?? 0) > 0,
      _DFlag.inactive => !d.isActive,
    };
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final filtering = q.isNotEmpty || _flag != null;
    bool keep(ModuleDocument d) =>
        (q.isEmpty || d.docCode.toLowerCase().contains(q) || d.docNameThai.toLowerCase().contains(q) || d.docNameEng.toLowerCase().contains(q)) && _ok(d, _flag);
    final inModule = rows.where((d) => _module == null || d.sysModule == _module).toList();
    final ids = {for (final r in inModule) r.id};
    final kids = <int?, List<ModuleDocument>>{};
    for (final r in inModule) {
      kids.putIfAbsent(ids.contains(r.parentId) ? r.parentId : null, () => []).add(r);
    }
    for (final l in kids.values) {
      l.sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.docCode.compareTo(b.docCode));
    }
    final shown = <(ModuleDocument, int)>[];
    void walk(int? parent, int level) {
      for (final d in kids[parent] ?? const <ModuleDocument>[]) {
        if (!filtering || keep(d)) shown.add((d, filtering ? 0 : level));
        if (filtering || !_collapsed.contains(d.id)) walk(d.id, level + 1);
      }
    }

    walk(null, 0);
    int n(_DFlag f) => inModule.where((d) => _ok(d, f)).length;
    void flag(_DFlag f) => setState(() => _flag = _flag == f ? null : f);
    final docCount = inModule.where((d) => d.isDocType).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่อ',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '$docCount document type(s)' : 'ประเภทเอกสาร $docCount รายการ'),
        filters: [
          ImMasterFilterChip(
              label: e ? 'All' : 'ทั้งหมด',
              on: _flag == null && _module == null,
              onTap: () => setState(() {
                    _flag = null;
                    _module = null;
                  })),
          ImMasterPopupFilter(
            label: e ? 'Module' : 'โมดูล',
            value: _module,
            valueLabel: _module == null ? null : saModuleName(_module!),
            options: [for (final m in sysModules.keys.where((k) => k.isNotEmpty)) (m, '${saModuleName(m)}  ${sysModules[m]}')],
            allLabel: e ? 'All modules' : 'ทุกโมดูล',
            onChanged: (v) => setState(() => _module = v),
          ),
          ImMasterFilterChip(label: '${e ? 'Manual number' : 'ระบุเลขเอง'} ${n(_DFlag.manual)}', on: _flag == _DFlag.manual, onTap: () => flag(_DFlag.manual)),
          ImMasterFilterChip(label: '${e ? 'No user permission' : 'ไม่มีผู้ใช้มีสิทธิ์'} ${n(_DFlag.noUser)}', on: _flag == _DFlag.noUser, onTap: () => flag(_DFlag.noUser)),
          ImMasterFilterChip(label: '${e ? 'Branch numbering' : 'แยกเลขตามสาขา'} ${n(_DFlag.branch)}', on: _flag == _DFlag.branch, onTap: () => flag(_DFlag.branch)),
          ImMasterFilterChip(label: '${e ? 'Inactive' : 'ไม่ใช้งาน'} ${n(_DFlag.inactive)}', on: _flag == _DFlag.inactive, onTap: () => flag(_DFlag.inactive)),
        ],
      ),
      Expanded(
        child: _loading && rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'Nothing found' : 'ไม่พบรายการ', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final (d, level) = shown[i];
                      final sel = widget.selectedId == d.id;
                      final hasKids = (kids[d.id] ?? const []).isNotEmpty;
                      final u = usage[d.id];
                      final name = e && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai;
                      return Padding(
                        padding: EdgeInsets.fromLTRB(8 + level * 16.0, 0, 8, 3),
                        child: Material(
                          color: sel ? ImKit.goldSoft : (d.isDocType ? Colors.white : const Color(0xFFF1F4F7)),
                          borderRadius: BorderRadius.circular(6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => widget.onTap(d),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                              child: Row(children: [
                                SizedBox(
                                  width: 22,
                                  child: hasKids && !filtering
                                      ? InkWell(
                                          onTap: () => setState(() => _collapsed.contains(d.id) ? _collapsed.remove(d.id) : _collapsed.add(d.id)),
                                          child: Icon(_collapsed.contains(d.id) ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink2),
                                        )
                                      : Icon(d.isDocType ? Icons.description_outlined : Icons.folder_outlined, size: 15, color: ImKit.ink3),
                                ),
                                if (d.isDocType)
                                  SizedBox(width: 52, child: Text(d.docCode, style: const TextStyle(fontSize: 12, fontFamily: 'monospace', fontWeight: FontWeight.w700))),
                                Expanded(
                                  child: Text(name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: d.isDocType ? FontWeight.w500 : FontWeight.w700,
                                          color: d.isActive ? ScreenTheme.of(context).ink : ImKit.ink3,
                                          decoration: d.isActive ? null : TextDecoration.lineThrough)),
                                ),
                                if (d.isDocType && !d.isAutoNumbering) ...[ImKit.chip(e ? 'manual' : 'เลขเอง', ImKit.ro, ImKit.ink2), const SizedBox(width: 3)],
                                if ((u?.branchCount ?? 0) > 0) ...[ImKit.chip(e ? 'branch' : 'สาขา', ImKit.blueSoft, ImKit.blue), const SizedBox(width: 3)],
                                if (d.isDocType && (u?.docYear ?? 0) > 0)
                                  Text('${u!.docYear}', style: const TextStyle(fontSize: 11, color: ImKit.ink3)),
                                if (!d.isDocType && widget.onAddChild != null && sel)
                                  IconButton(
                                    tooltip: e ? 'Add document type' : 'เพิ่มประเภทเอกสาร',
                                    icon: const Icon(Icons.add, size: 16),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                    onPressed: () => widget.onAddChild!(d),
                                  ),
                              ]),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// รายละเอียด (แผงขวา)
// ---------------------------------------------------------------------------
class _DocDetail extends StatefulWidget {
  final Mode mode;
  final ModuleDocument? selected;
  final ModuleDocument? template;
  final bool templateIsCopy;
  final List<ModuleDocument> allRows;
  final SaModDocUsage? usage;
  final int requestSeq;
  final bool canEdit;
  final Future<void> Function(ModuleDocument) onSubmit;
  final VoidCallback onCancel;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onCopy;
  final VoidCallback? onAddChild;
  final VoidCallback? onChanged;
  const _DocDetail({
    super.key,
    required this.mode,
    this.selected,
    this.template,
    this.templateIsCopy = false,
    this.allRows = const [],
    this.usage,
    required this.requestSeq,
    required this.canEdit,
    required this.onSubmit,
    required this.onCancel,
    this.onEdit,
    this.onDelete,
    this.onCopy,
    this.onAddChild,
    this.onChanged,
  });

  @override
  State<_DocDetail> createState() => _DocDetailState();
}

class _DocDetailState extends State<_DocDetail> with ImMasterKit {
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _code = TextEditingController();
  final _th = TextEditingController();
  final _en = TextEditingController();
  final _sort = TextEditingController();
  final _prefix = TextEditingController();
  final _sep = TextEditingController();
  final _next = TextEditingController();
  int? _parentId;
  bool _isDocType = true;
  bool _auto = true;
  String _suffix = 'YY';
  int _len = 4;
  String _module = '';
  String _sdt = '';
  bool _active = true;
  bool _saving = false;
  String _snapshot = '';
  SaModDocSummary? _summary;
  bool _summaryLoading = false;
  int? _summaryFor;

  bool get isDirty => (widget.mode == Mode.add || widget.mode == Mode.edit) && _fp() != _snapshot;
  bool get _locked => widget.mode != Mode.add && (_summary?.docTotal ?? widget.usage?.docTotal ?? 0) > 0;

  @override
  void initState() {
    super.initState();
    _apply();
    _load();
  }

  @override
  void didUpdateWidget(covariant _DocDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected && widget.mode == oldWidget.mode && widget.requestSeq == oldWidget.requestSeq) return;
    final same = widget.selected?.id != null && widget.selected?.id == oldWidget.selected?.id;
    _apply();
    if (!same) _summaryFor = null;
    _load(force: same && widget.mode == Mode.view);
    kScrollTop();
  }

  @override
  void dispose() {
    for (final c in [_code, _th, _en, _sort, _prefix, _sep, _next]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final add = widget.mode == Mode.add;
    final d = add ? widget.template : widget.selected;
    final copy = add && widget.templateIsCopy;
    _code.text = add ? '' : (d?.docCode ?? '');
    _th.text = copy ? '${d?.docNameThai ?? ''} (สำเนา)' : (add ? '' : d?.docNameThai ?? '');
    _en.text = copy && (d?.docNameEng ?? '').isNotEmpty ? '${d!.docNameEng} (copy)' : (add ? '' : d?.docNameEng ?? '');
    _sort.text = '${d?.sortOrder ?? 0}';
    _prefix.text = copy ? '' : (d?.formatPrefix ?? '');
    _sep.text = d?.formatSeparator ?? '-';
    _next.text = add ? '1' : '${d?.nextRunningNumber ?? 1}';
    _parentId = d?.parentId;
    _isDocType = d?.isDocType ?? !add || widget.template != null;
    if (add && widget.template == null) _isDocType = false; // ปุ่ม "เพิ่มหัวข้อ"
    _auto = d?.isAutoNumbering ?? true;
    _suffix = saDocDateSuffixes.contains(d?.formatSuffixDate) ? d!.formatSuffixDate : (add ? 'YY' : '');
    _len = (d?.runningLength ?? 4) <= 0 ? 4 : d!.runningLength;
    _module = sysModules.containsKey(d?.sysModule) ? d!.sysModule : '';
    _sdt = d?.sysDocType ?? '';
    _active = d?.isActive ?? true;
    _snapshot = add ? '' : _fp();
  }

  Future<void> _load({bool force = false}) async {
    final d = widget.mode == Mode.add ? null : widget.selected;
    if (d == null || !d.isDocType) {
      _summary = null;
      _summaryFor = null;
      return;
    }
    if (!force && _summaryFor == d.id && _summary != null) return;
    _summaryFor = d.id;
    setState(() => _summaryLoading = true);
    try {
      final s = await ModuleDocumentService().fetchSummary(d.id);
      if (mounted && _summaryFor == d.id) setState(() => _summary = s);
    } catch (_) {
      if (mounted && _summaryFor == d.id) setState(() => _summary = null);
    }
    if (mounted && _summaryFor == d.id) setState(() => _summaryLoading = false);
  }

  String _fp() => jsonEncode([_code.text.trim(), _th.text.trim(), _en.text.trim(), _sort.text, _prefix.text, _sep.text, _next.text, _parentId, _isDocType, _auto, _suffix, _len, _module, _sdt, _active]);

  ModuleDocument _build() => ModuleDocument(
        id: widget.mode == Mode.add ? 0 : (widget.selected?.id ?? 0),
        docCode: _code.text.trim(),
        docNameThai: _th.text.trim(),
        docNameEng: _en.text.trim(),
        parentId: _parentId,
        sortOrder: int.tryParse(_sort.text) ?? 0,
        isDocType: _isDocType,
        isAutoNumbering: _isDocType && _auto,
        formatPrefix: _prefix.text,
        formatSeparator: _sep.text,
        formatSuffixDate: _suffix,
        nextRunningNumber: (int.tryParse(_next.text) ?? 1).clamp(1, 1 << 30),
        runningLength: _len,
        isActive: _active,
        sysModule: _module,
        sysDocType: _isDocType ? _sdt : '',
      );

  Future<void> _submit() async {
    final e = _isEnglish;
    String? err;
    if (_code.text.trim().isEmpty) {
      err = e ? 'Please enter the code' : 'โปรดระบุรหัส';
    } else if (_th.text.trim().isEmpty) {
      err = e ? 'Please enter the Thai name' : 'โปรดระบุชื่อภาษาไทย';
    } else if (_isDocType && _module.isEmpty) {
      err = e ? 'Please choose the module' : 'โปรดเลือกโมดูล';
    } else if (_isDocType && _sdt.isEmpty && saSysDocTypes(_module).isNotEmpty) {
      err = e ? 'Please choose the system document type' : 'โปรดเลือกประเภทเอกสารของระบบ';
    } else if ((int.tryParse(_next.text) ?? 0) < 1) {
      err = e ? 'The next number must be at least 1' : 'เลขที่ถัดไปต้องไม่น้อยกว่า 1';
    } else {
      final dup = widget.allRows.where((r) => r.docCode.toLowerCase() == _code.text.trim().toLowerCase() && r.id != (widget.selected?.id ?? -1) && r.isDocType == _isDocType);
      if (dup.isNotEmpty && widget.mode == Mode.add) err = e ? 'This code already exists' : 'รหัสนี้มีอยู่แล้ว';
    }
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), backgroundColor: Colors.red));
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.onSubmit(_build());
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${e ? 'Save failed' : 'บันทึกไม่สำเร็จ'}: ${ex.toString().replaceFirst('Exception: ', '')}'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _useNextFree({int? branchId}) async {
    final e = _isEnglish;
    final d = widget.selected;
    if (d == null) return;
    try {
      final n = await ModuleDocumentService().useNextFree(d.id, branchId: branchId);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Next number is now $n' : 'ตั้งเลขที่ถัดไปเป็น $n แล้ว')));
      _load(force: true);
      widget.onChanged?.call();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
  }

  // ─── การ์ด ───────────────────────────────────────────────────────────────────
  Widget _mainCard() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    final headers = widget.allRows.where((r) => !r.isDocType && r.id != widget.selected?.id).toList()..sort((a, b) => a.docCode.compareTo(b.docCode));
    final sdts = saSysDocTypes(_module);
    final lockTip = e
        ? 'Locked: ${_summary?.docTotal ?? widget.usage?.docTotal ?? 0} document(s) already use this type'
        : 'ล็อก: มีเอกสาร ${_summary?.docTotal ?? widget.usage?.docTotal ?? 0} ใบใช้ประเภทนี้แล้ว';
    return kCard(
      title: e ? 'Details' : 'ข้อมูลหลัก',
      trailing: kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Code and name' : 'รหัสและชื่อ', ImKit.gDoc, [
          kRow([
            kTxt(_isDocType ? (e ? 'Document code *' : 'รหัสประเภทเอกสาร *') : (e ? 'Header code *' : 'รหัสหัวข้อ *'), _code, cap: TextCapitalization.characters),
            kDd<bool>(e ? 'Data type' : 'ชนิดข้อมูล', _isDocType,
                [DropdownMenuItem(value: true, child: Text(e ? 'Document type' : 'ประเภทเอกสาร')), DropdownMenuItem(value: false, child: Text(e ? 'Header' : 'หัวข้อ'))],
                ro || widget.mode == Mode.edit ? null : (v) => setState(() => _isDocType = v ?? true),
                auto: false),
          ]),
          kRow([kTxt(e ? 'Name (Thai) *' : 'ชื่อ (ภาษาไทย) *', _th), kTxt(e ? 'Name (English)' : 'ชื่อ (ภาษาอังกฤษ)', _en)]),
          kRow([
            kDd<int?>(
                e ? 'Under header' : 'อยู่ใต้หัวข้อ',
                headers.any((h) => h.id == _parentId) ? _parentId : null,
                [
                  DropdownMenuItem<int?>(value: null, child: Text(e ? '— Top level —' : '— ชั้นบนสุด —')),
                  for (final h in headers) DropdownMenuItem<int?>(value: h.id, child: Text('${h.docCode}  ${e && h.docNameEng.isNotEmpty ? h.docNameEng : h.docNameThai}', overflow: TextOverflow.ellipsis)),
                ],
                ro ? null : (v) => setState(() => _parentId = v),
                auto: false),
            kTxt(e ? 'Sort order' : 'ลำดับ', _sort, digitsOnly: true),
          ]),
        ]),
        kGroup(2, e ? 'System behavior' : 'พฤติกรรมของระบบ', ImKit.gMore, [
          kRow([
            kDd<String>(
                e ? 'Module' : 'โมดูล',
                _module,
                [for (final m in sysModules.entries) DropdownMenuItem(value: m.key, child: Text(m.key.isEmpty ? m.value : '${saModuleName(m.key)}  ${m.value}', overflow: TextOverflow.ellipsis))],
                ro || _locked
                    ? null
                    : (v) => setState(() {
                          _module = v ?? '';
                          if (!saSysDocTypes(_module).containsKey(_sdt)) _sdt = '';
                        }),
                auto: false),
            if (_isDocType)
              Tooltip(
                message: _locked ? lockTip : '',
                child: kDd<String>(
                    e ? 'System document type *' : 'ประเภทเอกสารของระบบ *',
                    sdts.containsKey(_sdt) ? _sdt : '',
                    [
                      DropdownMenuItem(value: '', child: Text(e ? '— Not set —' : '— ไม่ระบุ —')),
                      for (final s in sdts.entries) DropdownMenuItem(value: s.key, child: Text('${s.key}  ${s.value}', overflow: TextOverflow.ellipsis)),
                    ],
                    ro || _locked ? null : (v) => setState(() => _sdt = v ?? ''),
                    auto: false),
              ),
          ]),
          if (_isDocType && _locked && !ro) kNote(lockTip, color: ImKit.amber),
          if (_isDocType)
            kNote(e
                ? 'The system document type fixes how documents of this code behave (posting, stock, AR/AP). The code itself is just a name you configure.'
                : 'ประเภทเอกสารของระบบกำหนดพฤติกรรม (การลงบัญชี สต็อก ลูกหนี้/เจ้าหนี้) ส่วนรหัสเป็นชื่อที่ตั้งเองได้หลายรหัสต่อประเภท'),
          kChecks([kCk(e ? 'Active' : 'ใช้งาน', _active, ro ? null : (v) => setState(() => _active = v))]),
        ]),
      ]),
    );
  }

  Widget _numberCard() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    final pv = _summary?.preview;
    final n = int.tryParse(_next.text) ?? 1;
    final samples = ro && pv != null
        ? pv.samples
        : [for (var i = 0; i < 3; i++) SaDocNoSample(n + i, saBuildDocNo(_prefix.text, _suffix, _sep.text, _len, n + i), false)];
    final collision = ro && (pv?.collision ?? false);
    return kCard(
      title: e ? 'Automatic numbering' : 'เลขที่อัตโนมัติ',
      count: e ? 'Company numbering · branches can override' : 'เลขของบริษัท · สาขาแยกเลขเองได้',
      child: kGroups([
        kGroup(1, e ? 'Format' : 'รูปแบบ', ImKit.gDoc, [
          kChecks([kCk(e ? 'Automatic document number' : 'เลขที่เอกสารอัตโนมัติ', _auto, ro ? null : (v) => setState(() => _auto = v))]),
          if (_auto) ...[
            kRow([
              kTxt(e ? 'Prefix' : 'คำนำหน้า', _prefix, cap: TextCapitalization.characters),
              kDd<String>(e ? 'Date part' : 'ส่วนวันที่', _suffix, [for (final s in saDocDateSuffixes) DropdownMenuItem(value: s, child: Text(s.isEmpty ? (e ? '(none)' : '(ไม่มี)') : s))],
                  ro ? null : (v) => setState(() => _suffix = v ?? ''),
                  auto: false),
              kTxt(e ? 'Separator' : 'อักษรคั่น', _sep),
            ]),
            kRow([
              kDd<int>(e ? 'Number length' : 'ความยาวเลขลำดับ', _len, [for (var i = 1; i <= 10; i++) DropdownMenuItem(value: i, child: Text('$i'))],
                  ro ? null : (v) => setState(() => _len = v ?? 4),
                  auto: false),
              kTxt(e ? 'Next number' : 'เลขลำดับถัดไป', _next, digitsOnly: true),
            ]),
          ],
        ]),
        if (_auto)
          kGroup(2, e ? 'Preview' : 'ตัวอย่าง', ImKit.gMore, [
            Row(children: [
              saColoredDocNo(_prefix.text, _suffix, _sep.text, _len, n, size: 22),
              const SizedBox(width: 14),
              Expanded(
                child: Wrap(spacing: 10, runSpacing: 4, children: [
                  for (final (c, l) in [(ImKit.blue, e ? 'prefix' : 'คำนำหน้า'), (ImKit.amber, e ? 'date' : 'วันที่'), (ImKit.ink3, e ? 'separator' : 'อักษรคั่น'), (ImKit.ok, e ? 'running no.' : 'เลขลำดับ')])
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(width: 9, height: 9, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
                      const SizedBox(width: 4),
                      Text(l, style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
                    ]),
                ]),
              ),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final s in samples)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                      color: s.used ? ImKit.redSoft : const Color(0xFFF3F6F9), border: Border.all(color: s.used ? ImKit.red : const Color(0xFFDCE2E8)), borderRadius: BorderRadius.circular(6)),
                  child: Text('${s.docNo}${s.used ? (e ? '  used' : '  ใช้แล้ว') : ''}',
                      style: TextStyle(fontSize: 12.5, fontFamily: 'monospace', color: s.used ? ImKit.red : ImKit.ink2, decoration: s.used ? TextDecoration.lineThrough : null)),
                ),
            ]),
            if (collision) ...[
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                    child: kNote(
                        e
                            ? 'Some next numbers are already used. New documents skip them automatically; the next free number is ${pv!.nextFreeDocNo}.'
                            : 'มีเลขถัดไปบางเลขถูกใช้แล้ว ระบบจะข้ามให้อัตโนมัติ เลขว่างถัดไปคือ ${pv!.nextFreeDocNo}',
                        color: ImKit.red)),
                if (widget.canEdit) kGhost(e ? 'Use next free' : 'ใช้เลขว่างถัดไป', Icons.skip_next, () => _useNextFree()),
              ]),
            ],
            kNote(ro
                ? (e ? 'Numbers shown for today; documents are numbered by their document date' : 'ตัวอย่างตามวันที่วันนี้ เอกสารจริงใช้วันที่ของเอกสาร')
                : (e ? 'Used numbers are checked after saving' : 'ตรวจเลขที่ใช้แล้วหลังบันทึก')),
          ]),
      ]),
    );
  }

  Widget _branchCard() {
    final e = _isEnglish;
    final list = _summary?.branches ?? const <SaModDocBranch>[];
    return kCard(
      title: e ? 'Numbering by branch' : 'เลขที่ของแต่ละสาขา',
      count: e ? '${list.where((b) => b.separate).length} with own numbering' : 'แยกเลข ${list.where((b) => b.separate).length} สาขา',
      trailing: kGhost(e ? 'Branch numbers' : 'เลขที่ของสาขา', Icons.open_in_new,
          () => ImKit.openMenu(context, 'DocNumberBranchSetupScreen', 'เลขที่เอกสารของสาขา', 'Branch Document Numbers', e)),
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Branch' : 'สาขา', 6), KCol(e ? 'Numbering' : 'การออกเลข', 3), KCol(e ? 'Next number' : 'เลขถัดไป', 4), KCol('', 3)],
        [
          for (final b in list)
            [
              kCell('${b.branchCode}  ${b.name(e)}', color: b.isActive ? null : ImKit.ink3),
              b.separate ? ImKit.chip(e ? 'Own' : 'แยกเลข', ImKit.blueSoft, ImKit.blue) : kCell(e ? 'Company' : 'ใช้เลขบริษัท', color: ImKit.ink2),
              kCell(b.separate ? (b.nextDocNo ?? '') : (_summary?.preview?.samples.firstOrNull?.docNo ?? ''), mono: true),
              b.separate && b.collision
                  ? (widget.canEdit
                      ? kGhost(e ? 'Use next free' : 'ใช้เลขว่าง', Icons.skip_next, () => _useNextFree(branchId: b.branchId))
                      : ImKit.chip(e ? 'Used' : 'เลขซ้ำ', ImKit.redSoft, ImKit.red))
                  : kCell(''),
            ],
        ],
        minWidth: 600,
        empty: _summaryLoading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? 'No branches' : 'ไม่มีสาขา'),
      ),
    );
  }

  Widget _usersCard() {
    final e = _isEnglish;
    final s = _summary;
    final list = s?.users ?? const <SaGroupMember>[];
    return kCard(
      title: e ? 'Users with permission (${list.length})' : 'ผู้ใช้ที่มีสิทธิ์ (${list.length})',
      count: e ? 'Read-only' : 'อ่านอย่างเดียว',
      trailing: kGhost(e ? 'User documents' : 'สิทธิ์ประเภทเอกสาร', Icons.open_in_new,
          () => ImKit.openMenu(context, 'UserDocumentScreen', 'สิทธิ์ประเภทเอกสารของผู้ใช้', 'User Documents', e)),
      child: list.isEmpty
          ? kNote(_summaryLoading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? 'No user can use this document type yet' : 'ยังไม่มีผู้ใช้มีสิทธิ์ใช้ประเภทเอกสารนี้'),
              color: _summaryLoading ? ImKit.ink3 : ImKit.amber)
          : Wrap(spacing: 6, runSpacing: 6, children: [
              for (final u in list)
                Tooltip(
                  message: u.fullName,
                  child: ImKit.chip(u.userName, u.status == 'active' ? ImKit.blueSoft : ImKit.ro, u.status == 'active' ? ImKit.blue : ImKit.ink3),
                ),
            ]),
    );
  }

  Widget _refsCard() {
    final e = _isEnglish;
    final s = _summary;
    final refs = s?.refs ?? const <(String, int)>[];
    final docs = s?.docTotal ?? 0;
    return kCard(
      title: e ? 'Where it is used' : 'จุดที่อ้างถึง',
      count: e ? 'Delete is blocked while anything refers to it' : 'ลบไม่ได้ถ้ามีจุดใดอ้างถึง',
      child: docs == 0 && refs.isEmpty
          ? kNote(e ? 'Nothing refers to this document type yet' : 'ยังไม่มีเอกสารหรือการตั้งค่าใดอ้างถึง')
          : Wrap(spacing: 6, runSpacing: 6, children: [
              if (docs > 0) ImKit.chip(e ? '$docs document(s)' : 'เอกสาร $docs ใบ', ImKit.goldSoft, ImKit.amber),
              for (final r in refs) ImKit.chip('${r.$1} ${r.$2}', ImKit.blueSoft, ImKit.blue),
            ]),
    );
  }

  Widget _kpis() {
    final e = _isEnglish;
    final s = _summary;
    if (s == null) return kKpis(const [], loading: _summaryLoading);
    final pv = s.preview;
    final sep = s.branches.where((b) => b.separate).length;
    return kKpis([
      ImKpi(e ? 'Next number' : 'เลขที่ถัดไป', !(pv?.isAuto ?? false) ? (e ? 'manual' : 'ระบุเอง') : (pv!.collision ? pv.nextFreeDocNo : (pv.samples.firstOrNull?.docNo ?? '—')),
          pv?.collision ?? false ? (e ? 'used numbers are skipped' : 'ข้ามเลขที่ใช้แล้ว') : (e ? 'company numbering' : 'เลขของบริษัท'),
          warn: pv?.collision ?? false),
      ImKpi(e ? 'Documents this year' : 'เอกสารปีนี้', '${s.docYear}', e ? '${s.docTotal} in total' : 'ทั้งหมด ${s.docTotal} ใบ'),
      ImKpi(e ? 'Users with permission' : 'ผู้ใช้ที่มีสิทธิ์', '${s.users.length}', s.users.isEmpty ? (e ? 'nobody can use it' : 'ยังไม่มีใครใช้ได้') : (e ? 'can use this type' : 'ใช้ประเภทนี้ได้'),
          warn: s.users.isEmpty && (widget.selected?.isActive ?? false)),
      ImKpi(e ? 'Branches with own numbering' : 'สาขาที่แยกเลข', '$sep', e ? 'of ${s.branches.length} branch(es)' : 'จาก ${s.branches.length} สาขา'),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    if (widget.mode == Mode.none) {
      return kPlaceholder(Icons.description_outlined, e ? 'Select an item on the left, or press "Add header"' : 'เลือกรายการจากด้านซ้าย หรือกด "เพิ่มหัวข้อ"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final saved = !isAdd && widget.selected != null && _isDocType;
    final sdtName = saSysDocTypes(_module)[_sdt];
    return kPage(
      header: kHeaderBar(
        code: isAdd ? null : _code.text,
        title: isAdd
            ? (widget.templateIsCopy
                ? (e ? 'New document type (copy of ${widget.template?.docCode})' : 'ประเภทเอกสารใหม่ (สำเนาจาก ${widget.template?.docCode})')
                : (_isDocType ? (e ? 'New document type' : 'ประเภทเอกสารใหม่') : (e ? 'New header' : 'หัวข้อใหม่')))
            : (e && _en.text.isNotEmpty ? _en.text : _th.text),
        badges: [
          if (!isAdd) ImKit.activeChip(_active, e),
          if (_module.isNotEmpty) ImKit.chip(saModuleName(_module), ImKit.blueSoft, ImKit.blue),
          if (_isDocType && sdtName != null) ImKit.chip('$_sdt $sdtName', ImKit.goldSoft, ImKit.amber),
          if (_isDocType && !_auto) ImKit.chip(e ? 'Manual number' : 'ระบุเลขเอง', ImKit.ro, ImKit.ink2),
          if (!ro) kEditingBadge(),
        ],
        busy: _saving,
        acts: kStdActs(
          saving: _saving,
          onEdit: widget.onEdit,
          onDelete: widget.onDelete,
          onClose: widget.onCancel,
          onCancel: widget.onCancel,
          onSave: _submit,
          extra: [
            if (_isDocType && _module.isNotEmpty)
              DocBarAction(e ? 'System types explained' : 'คำอธิบายประเภทระบบ', () {
                final rows = widget.allRows.where((r) => r.isDocType && r.sysModule == _module);
                showSysDocTypeGuide(context,
                    module: saModuleName(_module),
                    isEnglish: e,
                    docCodesBySdt: SysDocTypeGuideButton.groupDocCodes(rows, (r) => r.sysDocType, (r) => r.docCode),
                    currentSdt: _sdt);
              }, fg: kInk),
            if (widget.onAddChild != null) DocBarAction(e ? '+ Document type' : '＋ ประเภทเอกสาร', widget.onAddChild, fg: kInk),
            if (widget.onCopy != null) DocBarAction(e ? 'Copy as new' : 'สำเนาเป็นรายการใหม่', widget.onCopy, fg: kInk),
          ],
        ),
      ),
      top: saved ? _kpis() : null,
      sections: [
        (0, e ? 'Details' : 'ข้อมูลหลัก', _mainCard()),
        if (_isDocType) (1, e ? 'Numbering' : 'เลขที่', _numberCard()),
        if (saved) (2, e ? 'Branches' : 'สาขา', _branchCard()),
        if (saved) (3, e ? 'Users' : 'ผู้ใช้', _usersCard()),
        if (saved) (4, e ? 'Used by' : 'อ้างถึง', _refsCard()),
      ],
    );
  }
}
