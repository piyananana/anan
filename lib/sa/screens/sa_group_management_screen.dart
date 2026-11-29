// lib/sa/screens/sa_group_management_screen.dart — กลุ่ม แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: ต้นไม้กลุ่ม (＋ ที่โหนด = กลุ่มย่อย) + ตัวกรอง / ขวา: โหมดดู → แก้ไข / ลบ / ＋ กลุ่มย่อย ที่แถบหัว
//   สมาชิกและสิทธิ์เมนูของกลุ่มแสดงอ่านอย่างเดียว แก้ที่หน้าจัดกลุ่มผู้ใช้และหน้าสิทธิ์ของกลุ่ม
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_anan_module.dart';
import '../models/sa_group.dart';
import '../models/sa_master_summary.dart';
import '../services/sa_group_service.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import '../widgets/sa_doc_appbar_actions.dart';
import '../widgets/sa_user_master_detail_widget.dart' show saUserTypeLabel, saDateTime;

class GroupManagementScreen extends StatefulWidget {
  const GroupManagementScreen({super.key});

  @override
  State<GroupManagementScreen> createState() => _GroupManagementScreenState();
}

class _GroupManagementScreenState extends State<GroupManagementScreen> with AutomaticKeepAliveClientMixin {
  final GlobalKey<_GroupTreeState> _treeKey = GlobalKey();
  final GlobalKey<_GroupDetailState> _detailKey = GlobalKey();
  final _svc = GroupService();
  Mode _mode = Mode.none;
  Group? _selected;
  String? _parentForAdd;
  int _requestSeq = 0;
  bool _isEnglish = false;

  @override
  bool get wantKeepAlive => true;

  Future<bool> _confirmLeave() async {
    final d = _detailKey.currentState;
    if (d != null && d.isDirty) return confirmDiscardChanges(context, _isEnglish);
    return true;
  }

  Future<void> _onAdd({String? parentId}) async {
    if (!await _confirmLeave()) return;
    setState(() {
      _mode = Mode.add;
      _selected = null;
      _parentForAdd = parentId;
      _requestSeq++;
    });
  }

  void _onEdit() => setState(() {
        _mode = Mode.edit;
        _requestSeq++;
      });

  Future<void> _onView(Group g) async {
    if (_mode == Mode.view && _selected?.id == g.id) return;
    if (!await _confirmLeave()) return;
    _show(g);
  }

  void _show(Group g) => setState(() {
        _mode = Mode.view;
        _selected = g;
        _requestSeq++;
      });

  void _close() => setState(() {
        _mode = Mode.none;
        _selected = null;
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

  Future<void> _onSubmit(Group g) async {
    final add = _mode == Mode.add;
    final saved = await _svc.saveGroup(g, isNew: add);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(add ? (_isEnglish ? 'Group added' : 'เพิ่มกลุ่มสำเร็จ') : (_isEnglish ? 'Saved successfully' : 'บันทึกสำเร็จ'))));
    final rows = await _treeKey.currentState?.refresh();
    final fresh = rows?.where((r) => r.id == saved.id).firstOrNull ?? saved;
    if (mounted) _show(fresh);
  }

  Future<void> _onDelete() async {
    final g = _selected;
    if (g?.id == null) return;
    final e = _isEnglish;
    final l = AppL10n(e);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.confirmDelete),
        content: Text(e ? 'Delete group "${g!.name}"? Its menu permissions are removed too.' : 'ลบกลุ่ม "${g!.name}" ? สิทธิ์เมนูของกลุ่มจะถูกลบด้วย'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.delete, style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _svc.deleteChecked(g!.id ?? "");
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
    final all = _treeKey.currentState?.rows ?? const <Group>[];
    return ImMasterShell(
      isEnglish: isEnglish,
      initialListWidth: 300,
      barActions: [
        if (canCreate) ImKit.barButton(context, isEnglish ? 'Add group' : 'เพิ่มกลุ่มหลัก', Icons.add, () => _onAdd(), primary: true),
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
      list: _GroupTree(
        key: _treeKey,
        selectedId: _mode == Mode.view || _mode == Mode.edit ? _selected?.id : null,
        onTap: _onView,
        onAddChild: canCreate ? (g) => _onAdd(parentId: g.id) : null,
        onLoaded: () => setState(() {}),
      ),
      detail: _GroupDetail(
        key: _detailKey,
        mode: _mode,
        selected: _mode == Mode.add ? null : _selected,
        parentForAdd: _mode == Mode.add ? _parentForAdd : null,
        allRows: all,
        requestSeq: _requestSeq,
        onSubmit: _onSubmit,
        onCancel: view ? _close : _onCancel,
        onEdit: view && (perm?.canEdit ?? true) ? _onEdit : null,
        onDelete: view && (perm?.canDelete ?? true) ? _onDelete : null,
        onAddChild: view && canCreate && (_selected?.haveSubGroup ?? false) ? () => _onAdd(parentId: _selected!.id) : null,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// ต้นไม้กลุ่ม (แผงซ้าย)
// ---------------------------------------------------------------------------
class _GroupTree extends StatefulWidget {
  final String? selectedId;
  final ValueChanged<Group> onTap;
  final ValueChanged<Group>? onAddChild;
  final VoidCallback onLoaded;
  const _GroupTree({super.key, required this.selectedId, required this.onTap, this.onAddChild, required this.onLoaded});

  @override
  State<_GroupTree> createState() => _GroupTreeState();
}

enum _GFlag { noMember, canClose, inactive }

class _GroupTreeState extends State<_GroupTree> {
  final _search = TextEditingController();
  List<Group> rows = [];
  Map<String, SaGroupUsage> _usage = {};
  final Set<String> _collapsed = {};
  _GFlag? _flag;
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

  Future<List<Group>?> refresh() async {
    setState(() => _loading = true);
    List<Group>? out;
    final svc = GroupService();
    try {
      out = await svc.fetchData();
      if (mounted) setState(() => rows = out!);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
    }
    try {
      final u = await svc.fetchUsage();
      if (mounted) setState(() => _usage = u);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
    widget.onLoaded();
    return out;
  }

  bool _ok(Group g, _GFlag? f) => switch (f) {
        null => true,
        _GFlag.noMember => (_usage[g.id]?.memberCount ?? 0) == 0,
        _GFlag.canClose => g.canClosePeriod,
        _GFlag.inactive => !g.isActive,
      };

  List<(Group, int)> _flatten(bool Function(Group) keep, bool filtering) {
    final ids = {for (final r in rows) r.id};
    final kids = <String?, List<Group>>{};
    for (final r in rows) {
      kids.putIfAbsent(ids.contains(r.parentId) ? r.parentId : null, () => []).add(r);
    }
    for (final l in kids.values) {
      l.sort((a, b) => a.name.compareTo(b.name));
    }
    final out = <(Group, int)>[];
    void walk(String? parent, int level) {
      for (final g in kids[parent] ?? const <Group>[]) {
        if (!filtering || keep(g)) out.add((g, filtering ? 0 : level));
        if (filtering || !_collapsed.contains(g.id)) walk(g.id, level + 1);
      }
    }

    walk(null, 0);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final filtering = q.isNotEmpty || _flag != null;
    final shown = _flatten((g) => (q.isEmpty || g.name.toLowerCase().contains(q) || (g.description ?? '').toLowerCase().contains(q)) && _ok(g, _flag), filtering);
    final hasKids = {for (final r in rows) r.parentId};
    int n(_GFlag f) => rows.where((g) => _ok(g, f)).length;
    void flag(_GFlag f) => setState(() => _flag = _flag == f ? null : f);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search group name' : 'ค้นหา ชื่อกลุ่ม',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${rows.length} group(s)' : 'ทั้งหมด ${rows.length} กลุ่ม'),
        filters: [
          ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _flag == null, onTap: () => setState(() => _flag = null)),
          ImMasterFilterChip(label: '${e ? 'No members' : 'ไม่มีสมาชิก'} ${n(_GFlag.noMember)}', on: _flag == _GFlag.noMember, onTap: () => flag(_GFlag.noMember)),
          ImMasterFilterChip(label: '${e ? 'Can close periods' : 'ปิดงวดได้'} ${n(_GFlag.canClose)}', on: _flag == _GFlag.canClose, onTap: () => flag(_GFlag.canClose)),
          ImMasterFilterChip(label: '${e ? 'Inactive' : 'หยุดใช้'} ${n(_GFlag.inactive)}', on: _flag == _GFlag.inactive, onTap: () => flag(_GFlag.inactive)),
        ],
      ),
      Expanded(
        child: _loading && rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                        child: Text(rows.isEmpty ? (e ? 'No groups yet — users get permissions individually' : 'ยังไม่มีกลุ่ม — ผู้ใช้ได้สิทธิ์รายคน') : (e ? 'No groups found' : 'ไม่พบกลุ่ม'),
                            textAlign: TextAlign.center, style: const TextStyle(color: ImKit.ink2))))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final (g, level) = shown[i];
                      final sel = widget.selectedId != null && widget.selectedId == g.id;
                      final kids = hasKids.contains(g.id);
                      final u = _usage[g.id];
                      return Padding(
                        padding: EdgeInsets.fromLTRB(8 + level * 18.0, 0, 8, 4),
                        child: Material(
                          color: sel ? ImKit.goldSoft : Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => widget.onTap(g),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                              child: Row(children: [
                                SizedBox(
                                  width: 22,
                                  child: kids && !filtering
                                      ? InkWell(
                                          onTap: () => setState(() => _collapsed.contains(g.id) ? _collapsed.remove(g.id) : _collapsed.add(g.id!)),
                                          child: Icon(_collapsed.contains(g.id) ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink2),
                                        )
                                      : const Icon(Icons.circle, size: 6, color: ImKit.ink3),
                                ),
                                Expanded(
                                  child: Text(g.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: g.isActive ? ScreenTheme.of(context).ink : ImKit.ink3,
                                          decoration: g.isActive ? null : TextDecoration.lineThrough)),
                                ),
                                if (g.canClosePeriod) ...[ImKit.chip(e ? 'close' : 'ปิดงวด', ImKit.goldSoft, ImKit.amber), const SizedBox(width: 4)],
                                Tooltip(
                                  message: e ? 'members' : 'สมาชิก',
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7),
                                    decoration: BoxDecoration(color: const Color(0xFFEEF1F4), borderRadius: BorderRadius.circular(999)),
                                    child: Text('${u?.memberCount ?? 0}', style: const TextStyle(fontSize: 11, color: ImKit.ink2)),
                                  ),
                                ),
                                if (widget.onAddChild != null && sel && g.haveSubGroup)
                                  IconButton(
                                    tooltip: e ? 'Add sub-group' : 'เพิ่มกลุ่มย่อย',
                                    icon: const Icon(Icons.add, size: 16),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                    onPressed: () => widget.onAddChild!(g),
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
// รายละเอียดกลุ่ม (แผงขวา)
// ---------------------------------------------------------------------------
class _GroupDetail extends StatefulWidget {
  final Mode mode;
  final Group? selected;
  final String? parentForAdd;
  final List<Group> allRows;
  final int requestSeq;
  final Future<void> Function(Group) onSubmit;
  final VoidCallback onCancel;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onAddChild;
  const _GroupDetail({
    super.key,
    required this.mode,
    this.selected,
    this.parentForAdd,
    this.allRows = const [],
    required this.requestSeq,
    required this.onSubmit,
    required this.onCancel,
    this.onEdit,
    this.onDelete,
    this.onAddChild,
  });

  @override
  State<_GroupDetail> createState() => _GroupDetailState();
}

class _GroupDetailState extends State<_GroupDetail> with ImMasterKit {
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _name = TextEditingController();
  final _desc = TextEditingController();
  String? _parentId;
  bool _isActive = true;
  bool _haveSub = true;
  bool _canClose = false;
  bool _saving = false;
  String _snapshot = '';
  SaGroupSummary? _summary;
  bool _summaryLoading = false;
  String? _summaryFor;

  bool get isDirty => (widget.mode == Mode.add || widget.mode == Mode.edit) && _fp() != _snapshot;

  @override
  void initState() {
    super.initState();
    _apply();
    _load();
  }

  @override
  void didUpdateWidget(covariant _GroupDetail oldWidget) {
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
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  void _apply() {
    final d = widget.mode == Mode.add ? null : widget.selected;
    _name.text = d?.name ?? '';
    _desc.text = d?.description ?? '';
    _parentId = widget.mode == Mode.add ? widget.parentForAdd : d?.parentId;
    _isActive = d?.isActive ?? true;
    _haveSub = d?.haveSubGroup ?? true;
    _canClose = d?.canClosePeriod ?? false;
    _snapshot = widget.mode == Mode.add ? '' : _fp();
  }

  Future<void> _load({bool force = false}) async {
    final id = widget.mode == Mode.add ? null : widget.selected?.id;
    if (id == null) {
      _summary = null;
      _summaryFor = null;
      return;
    }
    if (!force && _summaryFor == id && _summary != null) return;
    _summaryFor = id;
    _summaryLoading = true;
    try {
      final s = await GroupService().fetchSummary(id);
      if (mounted && _summaryFor == id) setState(() => _summary = s);
    } catch (_) {
      if (mounted && _summaryFor == id) setState(() => _summary = null);
    }
    if (mounted && _summaryFor == id) setState(() => _summaryLoading = false);
  }

  Group _build() => Group(
        id: widget.mode == Mode.add ? null : widget.selected?.id,
        name: _name.text.trim(),
        parentId: _parentId,
        isActive: _isActive,
        haveSubGroup: _haveSub,
        description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
        canClosePeriod: _canClose,
      );

  String _fp() => jsonEncode([_name.text.trim(), _desc.text.trim(), _parentId, _isActive, _haveSub, _canClose]);

  Set<String> _descendants(String id) {
    final out = <String>{id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final g in widget.allRows) {
        if (g.id != null && g.parentId != null && out.contains(g.parentId) && out.add(g.id!)) grew = true;
      }
    }
    return out;
  }

  Future<void> _submit() async {
    final e = _isEnglish;
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Please enter the group name' : 'โปรดระบุชื่อกลุ่ม'), backgroundColor: Colors.red));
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

  Widget _mainCard() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    final blocked = widget.selected?.id == null || widget.mode == Mode.add ? <String>{} : _descendants(widget.selected!.id!);
    final parents = widget.allRows.where((g) => g.id != null && !blocked.contains(g.id) && g.haveSubGroup).toList()..sort((a, b) => a.name.compareTo(b.name));
    return kCard(
      title: e ? 'Group details' : 'ข้อมูลกลุ่ม',
      trailing: kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Main' : 'ข้อมูลหลัก', ImKit.gDoc, [
          kTxt(e ? 'Group name *' : 'ชื่อกลุ่ม *', _name),
          kDd<String?>(
              e ? 'Parent group' : 'กลุ่มแม่',
              _parentId,
              [
                DropdownMenuItem<String?>(value: null, child: Text(e ? '— Top level —' : '— กลุ่มหลัก —')),
                for (final g in parents) DropdownMenuItem<String?>(value: g.id, child: Text(g.name, overflow: TextOverflow.ellipsis)),
              ],
              ro ? null : (v) => setState(() => _parentId = v),
              auto: false),
          kTxt(e ? 'Description' : 'คำอธิบาย', _desc),
          kChecks([
            kCk(e ? 'Can close accounting periods' : 'ปิดงวดบัญชีได้', _canClose, ro ? null : (v) => setState(() => _canClose = v)),
            kCk(e ? 'Allows sub-groups' : 'มีกลุ่มย่อยได้', _haveSub, ro ? null : (v) => setState(() => _haveSub = v)),
            kCk(e ? 'Active' : 'ใช้งาน', _isActive, ro ? null : (v) => setState(() => _isActive = v)),
          ]),
        ]),
      ]),
    );
  }

  Widget _membersCard() {
    final e = _isEnglish;
    final s = _summary;
    final list = s?.members ?? const <SaGroupMember>[];
    return kCard(
      title: e ? 'Members (${list.length})' : 'สมาชิก (${list.length})',
      count: e ? 'Read-only' : 'อ่านอย่างเดียว',
      trailing: kGhost(e ? 'Group users' : 'จัดกลุ่มผู้ใช้', Icons.open_in_new, () => ImKit.openMenu(context, 'GroupUserManagementScreen', 'จัดกลุ่มผู้ใช้', 'Group Users', e)),
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'User' : 'ผู้ใช้', 3), KCol(e ? 'Name' : 'ชื่อ', 6), KCol(e ? 'Type' : 'ประเภท', 3), KCol(e ? 'Last login' : 'เข้าใช้ล่าสุด', 4)],
        [
          for (final m in list)
            [
              kCell(m.userName, mono: true, color: m.status == 'active' ? null : ImKit.ink3),
              kCell(m.fullName),
              kCell(saUserTypeLabel(m.userType, e)),
              kCell(saDateTime(m.lastLoginAt), mono: true),
            ],
        ],
        minWidth: 560,
        empty: _summaryLoading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? 'No members yet' : 'ยังไม่มีสมาชิก'),
      ),
    );
  }

  Widget _menusCard() {
    final e = _isEnglish;
    final s = _summary;
    final list = s?.menus ?? const <SaGroupModuleMenus>[];
    return kCard(
      title: e ? 'Menu permissions (${s?.menuCount ?? 0})' : 'สิทธิ์เมนูของกลุ่ม (${s?.menuCount ?? 0})',
      count: e ? 'Read-only · by module' : 'อ่านอย่างเดียว · ตามโมดูล',
      trailing: kGhost(e ? 'Group permissions' : 'สิทธิ์ของกลุ่ม', Icons.open_in_new, () => ImKit.openMenu(context, 'GroupMenuManagementScreen', 'สิทธิ์ของกลุ่ม', 'Group Permissions', e)),
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Module' : 'โมดูล', 5), KCol(e ? 'Menus' : 'เมนู', 2, num: true), KCol(e ? 'Examples' : 'ตัวอย่าง', 10)],
        [for (final m in list) [kCell(m.module(e)), kCell('${m.count}', mono: true), kCell(m.sample(e))]],
        minWidth: 600,
        empty: _summaryLoading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? 'No menu permissions yet' : 'ยังไม่มีสิทธิ์เมนู'),
      ),
    );
  }

  Widget _kpis() {
    final e = _isEnglish;
    final s = _summary;
    if (s == null) return kKpis(const [], loading: _summaryLoading);
    return kKpis([
      ImKpi(e ? 'Members' : 'สมาชิก', '${s.members.length}', e ? '${s.memberCountAll} incl. sub-groups' : 'รวมกลุ่มย่อย ${s.memberCountAll}'),
      ImKpi(e ? 'Menu permissions' : 'สิทธิ์เมนู', '${s.menuCount}', e ? 'of this group' : 'ของกลุ่มนี้'),
      ImKpi(e ? 'Sub-groups' : 'กลุ่มย่อย', '${s.subCount}', e ? 'all levels' : 'ทุกชั้น'),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    if (widget.mode == Mode.none) {
      return kPlaceholder(Icons.groups_outlined, e ? 'Select a group on the left, or press "Add group"' : 'เลือกกลุ่มจากรายการด้านซ้าย หรือกด "เพิ่มกลุ่มหลัก"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final saved = !isAdd && widget.selected?.id != null;
    final parent = widget.allRows.where((g) => g.id == _parentId).firstOrNull;
    return kPage(
      header: kHeaderBar(
        title: isAdd ? (parent == null ? (e ? 'New group' : 'กลุ่มใหม่') : (e ? 'New sub-group of ${parent.name}' : 'กลุ่มย่อยใหม่ของ ${parent.name}')) : _name.text,
        badges: [
          if (!isAdd) ImKit.activeChip(_isActive, e),
          if (_canClose) ImKit.chip(e ? 'Can close periods' : 'ปิดงวดได้', ImKit.goldSoft, ImKit.amber),
          Text(parent == null ? (e ? 'top level' : 'กลุ่มหลัก') : '${e ? 'under' : 'อยู่ใต้'} ${parent.name}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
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
          extra: [if (widget.onAddChild != null) DocBarAction(e ? '+ Sub-group' : '＋ กลุ่มย่อย', widget.onAddChild, fg: kInk)],
        ),
      ),
      top: saved ? _kpis() : null,
      sections: [
        (0, e ? 'Main' : 'ข้อมูลหลัก', _mainCard()),
        if (saved) (1, e ? 'Members' : 'สมาชิก', _membersCard()),
        if (saved) (2, e ? 'Menus' : 'สิทธิ์เมนู', _menusCard()),
      ],
    );
  }
}
