// lib/sa/screens/sa_user_document_screen.dart — สิทธิ์ประเภทเอกสารของผู้ใช้ แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดผู้ใช้ (จำนวนประเภทเอกสารตามโมดูล) + ตัวกรอง
//   ขวา: ประเภทเอกสารแยกตามโมดูล ติ๊กทั้งโมดูลได้ เปิดมาเป็นโหมดดู → แก้ไขสิทธิ์ / คัดลอกจากผู้ใช้อื่น / ลบสิทธิ์ทั้งหมด
//   เตือนเมื่อให้สิทธิ์เอกสารของโมดูลแต่ผู้ใช้ไม่มีสิทธิ์เมนูธุรกรรมของโมดูลนั้น
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_module_document.dart';
import '../models/sa_user.dart';
import '../services/sa_auth_service.dart';
import '../services/sa_language_provider.dart';
import '../services/sa_module_document_service.dart';
import '../services/sa_user_document_service.dart';
import '../services/sa_user_service.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_scope.dart';
import '../widgets/sa_doc_appbar_actions.dart';
import '../widgets/sa_perm_kit.dart';
import '../widgets/sa_user_master_detail_widget.dart' show saModuleName;
import 'sa_module_document_screen.dart' show saSysDocTypes;

class SaUserDocOverview {
  final int totalDocs;
  final Map<String, List<String>> moduleMenus; // sys_module → ชื่อเมนูธุรกรรม
  final Map<int, (int, Map<String, int>, List<String>)> users; // id → (จำนวน, ตามโมดูล, โมดูลที่ไม่มีเมนู)
  const SaUserDocOverview({this.totalDocs = 0, this.moduleMenus = const {}, this.users = const {}});
}

class UserDocumentScreen extends StatefulWidget {
  final VoidCallback? onExit;
  const UserDocumentScreen({super.key, this.onExit});

  @override
  State<UserDocumentScreen> createState() => _UserDocumentScreenState();
}

class _UserDocumentScreenState extends State<UserDocumentScreen> with AutomaticKeepAliveClientMixin {
  final GlobalKey<SaUserPickListState> _listKey = GlobalKey();
  final GlobalKey<_DocPermDetailState> _detailKey = GlobalKey();
  List<ModuleDocument> _docs = [];
  SaUserDocOverview _ov = const SaUserDocOverview();
  User? _selected;
  bool _isEnglish = false;

  @override
  bool get wantKeepAlive => true;

  String get _currentUserType => AuthService().currentUser?.userType ?? 'guest';

  @override
  void initState() {
    super.initState();
    _loadDocs();
    _loadOverview();
  }

  Future<void> _loadDocs() async {
    try {
      final d = await ModuleDocumentService().fetchRows();
      if (mounted) setState(() => _docs = d);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
  }

  Future<void> _loadOverview() async {
    try {
      final j = await UserDocumentService().fetchOverview();
      final mm = <String, List<String>>{};
      (j['module_menus'] as Map? ?? {}).forEach((k, v) {
        mm['$k'] = [for (final m in (v as List)) _isEnglish && '${m['name_en'] ?? ''}'.isNotEmpty ? '${m['name_en']}' : '${m['name'] ?? ''}'];
      });
      final users = <int, (int, Map<String, int>, List<String>)>{};
      for (final u in (j['users'] as List? ?? [])) {
        users[(u['id'] as num).toInt()] = (
          (u['docs'] as num?)?.toInt() ?? 0,
          {for (final e in ((u['by_module'] as Map?) ?? {}).entries) '${e.key}': (e.value as num).toInt()},
          [for (final m in (u['missing_menu_modules'] as List? ?? [])) '$m'],
        );
      }
      if (mounted) setState(() => _ov = SaUserDocOverview(totalDocs: (j['total_docs'] as num?)?.toInt() ?? 0, moduleMenus: mm, users: users));
    } catch (_) {}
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
    final perm = MenuScope.of(context);
    final u = _selected;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 330,
      barActions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: () async {
            if (!await _confirmLeave()) return;
            await _loadDocs();
            await _loadOverview();
            await _listKey.currentState?.refresh();
            await _detailKey.currentState?.reload();
          },
        ),
      ],
      list: SaUserPickList(
        key: _listKey,
        currentUserType: _currentUserType,
        selectedId: u?.id,
        onTap: (x) async {
          if (_selected?.id == x.id) return;
          if (!await _confirmLeave()) return;
          setState(() => _selected = x);
        },
        chipsOf: (x, e) {
          final s = _ov.users[x.id];
          return [
            if ((s?.$1 ?? 0) == 0) ImKit.chip(e ? 'No document types' : 'ไม่มีสิทธิ์เอกสาร', ImKit.redSoft, ImKit.red),
            if ((s?.$3 ?? const []).isNotEmpty) ImKit.chip(e ? 'No menu ${s!.$3.length}' : 'ไม่มีเมนู ${s!.$3.length}', ImKit.goldSoft, ImKit.amber),
          ];
        },
        metaOf: (x, e) {
          final s = _ov.users[x.id];
          final mods = (s?.$2.entries.toList() ?? [])..sort((a, b) => a.key.compareTo(b.key));
          return ['${s?.$1 ?? 0} ${e ? 'type(s)' : 'ประเภท'}', for (final m in mods) '${saModuleName(m.key)} ${m.value}'].join(' · ');
        },
        flags: [
          SaPickFlag('ไม่มีสิทธิ์เอกสาร', 'No document types', (x) => (_ov.users[x.id]?.$1 ?? 0) == 0),
          SaPickFlag('ไม่มีสิทธิ์เมนูของโมดูล', 'Missing module menu', (x) => (_ov.users[x.id]?.$3 ?? const []).isNotEmpty),
        ],
      ),
      detail: u == null || _docs.isEmpty
          ? ImListToggle.placeholder(context, Icons.description_outlined, e ? 'Select a user to see document type permissions' : 'เลือกผู้ใช้เพื่อดูสิทธิ์ประเภทเอกสาร')
          : _DocPermDetail(
              key: _detailKey,
              user: u,
              docs: _docs,
              missingMenuModules: _ov.users[u.id]?.$3 ?? const [],
              moduleMenus: _ov.moduleMenus,
              canEdit: perm?.canEdit ?? true,
              canDelete: perm?.canDelete ?? true,
              onClose: () async {
                if (!await _confirmLeave()) return;
                setState(() => _selected = null);
              },
              onSaved: _loadOverview,
            ),
    );
  }
}

class _DocPermDetail extends StatefulWidget {
  final User user;
  final List<ModuleDocument> docs;
  final List<String> missingMenuModules;
  final Map<String, List<String>> moduleMenus;
  final bool canEdit;
  final bool canDelete;
  final VoidCallback onClose;
  final Future<void> Function() onSaved;
  const _DocPermDetail(
      {super.key,
      required this.user,
      required this.docs,
      required this.missingMenuModules,
      required this.moduleMenus,
      required this.canEdit,
      required this.canDelete,
      required this.onClose,
      required this.onSaved});

  @override
  State<_DocPermDetail> createState() => _DocPermDetailState();
}

class _DocPermDetailState extends State<_DocPermDetail> with ImMasterKit {
  Set<int> _saved = {};
  Set<int> _staged = {};
  bool _editing = false;
  bool _loading = true;
  bool _saving = false;
  bool _onlyGranted = true;
  bool _isEnglish = false;
  int _seq = 0;
  final Set<int> _collapsed = {};

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => !_editing;

  Map<int, ModuleDocument> get _byId => {for (final d in widget.docs) d.id: d};
  bool _isLeaf(ModuleDocument d) => d.sysDocType.isNotEmpty;
  Set<int> _leaves(Set<int> ids) => ids.where((id) => _byId[id] != null && _isLeaf(_byId[id]!)).toSet();

  bool get isDirty {
    if (!_editing) return false;
    final a = _leaves(_saved), b = _leaves(_staged);
    return a.length != b.length || !a.containsAll(b);
  }

  /// โมดูล = หัวข้อที่มีประเภทเอกสารอยู่ใต้ (ไม่ใช่ราก)
  List<(ModuleDocument, List<ModuleDocument>)> get _modules {
    final kids = <int?, List<ModuleDocument>>{};
    for (final d in widget.docs) {
      kids.putIfAbsent(d.parentId, () => []).add(d);
    }
    for (final l in kids.values) {
      l.sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.docCode.compareTo(b.docCode));
    }
    final out = <(ModuleDocument, List<ModuleDocument>)>[];
    void walk(int? parent) {
      for (final d in kids[parent] ?? const <ModuleDocument>[]) {
        if (_isLeaf(d)) continue;
        final leaves = (kids[d.id] ?? const <ModuleDocument>[]).where(_isLeaf).toList();
        if (leaves.isNotEmpty) out.add((d, leaves));
        walk(d.id);
      }
    }

    walk(null);
    return out;
  }

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(covariant _DocPermDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.id != widget.user.id) {
      _editing = false;
      reload();
      kScrollTop();
    }
  }

  Future<void> reload() async {
    final seq = ++_seq;
    setState(() => _loading = true);
    try {
      final rows = await ModuleDocumentService().fetchRowsByUserId(widget.user.id);
      if (!mounted || seq != _seq) return;
      final ids = rows.map((r) => r.id).toSet();
      setState(() {
        _saved = ids;
        _staged = ids;
        _loading = false;
        _onlyGranted = true;
        _collapsed.clear();
      });
    } catch (ex) {
      if (!mounted || seq != _seq) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
  }

  /// เติมหัวข้อแม่ของประเภทเอกสารที่ได้สิทธิ์ (แบบเดิมของต้นไม้)
  Set<int> _withParents(Set<int> leaves) {
    final out = {...leaves};
    for (final id in leaves) {
      var p = _byId[id]?.parentId;
      while (p != null && _byId.containsKey(p)) {
        out.add(p);
        p = _byId[p]?.parentId;
      }
    }
    return out;
  }

  void _set(Iterable<ModuleDocument> docs, bool v) => setState(() {
        final l = _leaves(_staged);
        for (final d in docs) {
          v ? l.add(d.id) : l.remove(d.id);
        }
        _staged = _withParents(l);
      });

  Future<void> _save() async {
    final e = _isEnglish;
    setState(() => _saving = true);
    try {
      final l = _leaves(_staged);
      if (l.isEmpty) {
        await UserDocumentService().deleteRowsByUserId(widget.user.id);
      } else {
        await UserDocumentService().updateRowsByUserId(widget.user.id, _withParents(l));
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Permissions saved' : 'บันทึกสิทธิ์สำเร็จ')));
      setState(() {
        _saving = false;
        _editing = false;
      });
      await reload();
      await widget.onSaved();
    } catch (ex) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
  }

  Future<void> _deleteAll() async {
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Remove all document type permissions' : 'ลบสิทธิ์ประเภทเอกสารทั้งหมด'),
        content: Text(e ? 'Remove every document type permission of ${widget.user.userName}?' : 'ลบสิทธิ์ประเภทเอกสารทั้งหมดของ ${widget.user.userName} ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(e).cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppL10n(e).delete, style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await UserDocumentService().deleteRowsByUserId(widget.user.id);
      await reload();
      await widget.onSaved();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
  }

  Future<void> _copy() async {
    final e = _isEnglish;
    final users = await showDialog<(int, bool)>(context: context, builder: (_) => _CopyFromUserDialog(selfId: widget.user.id));
    if (users == null) return;
    try {
      final src = (await ModuleDocumentService().fetchRowsByUserId(users.$1)).map((r) => r.id).toSet();
      if (!mounted) return;
      setState(() {
        _editing = true;
        _onlyGranted = false;
        _staged = _withParents(_leaves(users.$2 ? src : {..._staged, ...src}));
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Copied — press Save to keep' : 'คัดลอกแล้ว — กดบันทึกเพื่อยืนยัน')));
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
  }

  Widget _box(bool? v, VoidCallback? onTap) {
    final icon = Icon(v == true ? Icons.check_box : (v == null ? Icons.indeterminate_check_box : Icons.check_box_outline_blank),
        size: 19, color: v == false ? const Color(0xFFB9C2BD) : kInk);
    return onTap == null ? icon : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(4), child: Padding(padding: const EdgeInsets.all(3), child: icon));
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    if (_loading && _saved.isEmpty) return const Center(child: CircularProgressIndicator());
    final mods = _modules;
    final granted = _leaves(_staged);
    final total = mods.fold<int>(0, (s, m) => s + m.$2.length);
    final modsWithDocs = mods.where((m) => m.$2.any((d) => granted.contains(d.id))).length;
    final missing = widget.missingMenuModules;
    final acts = _editing
        ? kStdActs(
            saving: _saving,
            onClose: widget.onClose,
            onCancel: () async {
              if (isDirty && !await confirmDiscardChanges(context, e)) return;
              setState(() {
                _editing = false;
                _staged = _saved;
                _onlyGranted = true;
              });
            },
            onSave: _save)
        : <DocBarAction>[
            if (widget.canEdit) DocBarAction(e ? 'Copy from another user' : 'คัดลอกจากผู้ใช้อื่น', _copy, fg: kInk),
            if (widget.canDelete && granted.isNotEmpty) DocBarAction(e ? 'Remove all' : 'ลบสิทธิ์ทั้งหมด', _deleteAll, fg: ImKit.red),
            DocBarAction(e ? 'Close' : 'ปิด', widget.onClose, fg: kInk),
            if (widget.canEdit)
              DocBarAction(e ? 'Edit permissions' : 'แก้ไขสิทธิ์', () => setState(() {
                    _editing = true;
                    _onlyGranted = false;
                  }), fg: Colors.white, bg: kInk, primary: true),
          ];
    final rows = <Widget>[];
    for (final (m, leaves) in mods) {
      final shown = leaves.where((d) => !_onlyGranted || granted.contains(d.id)).toList();
      if (shown.isEmpty) continue;
      final n = leaves.where((d) => granted.contains(d.id)).length;
      final tri = n == 0 ? false : (n == leaves.length ? true : null);
      final col = _collapsed.contains(m.id);
      final noMenu = missing.contains(m.sysModule) && n > 0;
      rows.add(InkWell(
        onTap: () => setState(() => col ? _collapsed.remove(m.id) : _collapsed.add(m.id)),
        child: Container(
          decoration: const BoxDecoration(color: Color(0xFFFAFBFA), border: Border(bottom: BorderSide(color: ImKit.line))),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          child: Row(children: [
            Icon(col ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink2),
            const SizedBox(width: 4),
            Expanded(
              child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${e && m.docNameEng.isNotEmpty ? m.docNameEng : m.docNameThai} (${saModuleName(m.sysModule)})', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                Text('$n ${e ? 'of' : 'จาก'} ${leaves.length}', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
                if (noMenu)
                  Tooltip(
                    message: e
                        ? 'The user has no access to ${(widget.moduleMenus[m.sysModule] ?? const []).join(', ')} — grant it on the user menu permission screen'
                        : 'ผู้ใช้ไม่มีสิทธิ์เมนู ${(widget.moduleMenus[m.sysModule] ?? const []).join(', ')} — ให้สิทธิ์ที่หน้าสิทธิ์เมนูของผู้ใช้',
                    child: ImKit.chip(e ? 'No transaction menu access' : 'ไม่มีสิทธิ์เมนูธุรกรรมของโมดูลนี้', ImKit.goldSoft, ImKit.amber),
                  ),
              ]),
            ),
            SizedBox(width: 60, child: Center(child: _box(tri, _editing ? () => _set(leaves, tri != true) : null))),
          ]),
        ),
      ));
      if (col) continue;
      final sdt = saSysDocTypes(m.sysModule);
      for (final d in shown) {
        rows.add(Container(
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
          padding: const EdgeInsets.fromLTRB(40, 3, 14, 3),
          constraints: const BoxConstraints(minHeight: 32),
          child: Row(children: [
            SizedBox(width: 70, child: kCell(d.docCode, bold: true, mono: true)),
            Expanded(flex: 3, child: kCell(e && d.docNameEng.isNotEmpty ? d.docNameEng : d.docNameThai)),
            Expanded(flex: 2, child: kCell('${d.sysDocType} ${sdt[d.sysDocType] ?? ''}'.trim(), color: ImKit.ink2)),
            Expanded(flex: 1, child: d.isActive ? const SizedBox.shrink() : ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2)),
            SizedBox(width: 60, child: Center(child: _box(granted.contains(d.id), _editing ? () => _set([d], !granted.contains(d.id)) : null))),
          ]),
        ));
      }
    }
    Widget seg(String label, bool on, VoidCallback tap) => Padding(
          padding: const EdgeInsets.only(left: 6),
          child: InkWell(
            onTap: tap,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: on ? kTheme.soft : null, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(999)),
              child: Text(label, style: TextStyle(fontSize: 12, color: on ? kInk : ImKit.ink2, fontWeight: on ? FontWeight.w600 : null)),
            ),
          ),
        );
    final full = '${widget.user.firstName ?? ''} ${widget.user.lastName ?? ''}'.trim();
    return kPage(
      header: kHeaderBar(code: widget.user.userName, title: full.isEmpty ? widget.user.userName : full, badges: [if (_editing) kEditingBadge()], acts: acts, busy: _saving),
      top: kKpis([
        ImKpi(e ? 'Document types' : 'ประเภทเอกสารที่ใช้ได้', '${granted.length}', e ? 'of $total types' : 'จาก $total ประเภท'),
        ImKpi(e ? 'Modules' : 'โมดูล', '$modsWithDocs', e ? 'with at least one type' : 'ที่มีสิทธิ์อย่างน้อย 1 ประเภท'),
        ImKpi(e ? 'No transaction menu' : 'ไม่มีสิทธิ์เมนูธุรกรรม', '${missing.length}',
            missing.isEmpty ? (e ? 'menus match' : 'สิทธิ์เมนูครบ') : missing.map(saModuleName).join(', '),
            warn: missing.isNotEmpty),
      ]),
      sections: [
        (
          0,
          e ? 'Document types' : 'ประเภทเอกสาร',
          kCard(
            title: '${e ? 'Document types allowed' : 'ประเภทเอกสารที่ใช้ได้'} (${granted.length})',
            count: e ? 'by module' : 'ตามโมดูล',
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              seg(e ? 'Granted only' : 'เฉพาะที่มีสิทธิ์', _onlyGranted, () => setState(() => _onlyGranted = true)),
              seg(e ? 'All types' : 'ทุกประเภท', !_onlyGranted, () => setState(() => _onlyGranted = false)),
            ]),
            padding: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                color: const Color(0xFFF6F8FA),
                padding: const EdgeInsets.fromLTRB(40, 8, 14, 8),
                child: Row(children: [
                  SizedBox(width: 70, child: Text(e ? 'Code' : 'รหัส', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
                  Expanded(flex: 3, child: Text(e ? 'Document type' : 'ประเภทเอกสาร', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
                  Expanded(flex: 2, child: Text(e ? 'System type' : 'ประเภทของระบบ', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
                  Expanded(flex: 1, child: Text(e ? 'Note' : 'หมายเหตุ', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
                  SizedBox(width: 60, child: Center(child: Text(e ? 'Allowed' : 'ใช้ได้', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2)))),
                ]),
              ),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(e ? 'No document type permissions yet — press Edit permissions' : 'ยังไม่มีสิทธิ์ประเภทเอกสาร — กด "แก้ไขสิทธิ์" เพื่อเพิ่ม',
                      style: const TextStyle(color: ImKit.ink3, fontSize: 12.5)),
                ),
              ...rows,
            ]),
          ),
        ),
      ],
    );
  }
}

class _CopyFromUserDialog extends StatefulWidget {
  final int selfId;
  const _CopyFromUserDialog({required this.selfId});

  @override
  State<_CopyFromUserDialog> createState() => _CopyFromUserDialogState();
}

class _CopyFromUserDialogState extends State<_CopyFromUserDialog> {
  List<User> _users = [];
  int? _src;
  bool _replace = true;

  @override
  void initState() {
    super.initState();
    () async {
      try {
        final allowed = User.allowedTypesFor(AuthService().currentUser?.userType ?? 'guest').toSet();
        final u = await UserService().fetchUsers();
        if (mounted) setState(() => _users = u.where((x) => x.id != widget.selfId && allowed.contains(x.userType)).toList()..sort((a, b) => a.userName.compareTo(b.userName)));
      } catch (_) {}
    }();
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    return AlertDialog(
      title: Text(e ? 'Copy document type permissions' : 'คัดลอกสิทธิ์ประเภทเอกสาร'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<int>(
            isExpanded: true,
            value: _src,
            decoration: InputDecoration(labelText: e ? 'Copy from user' : 'คัดลอกจากผู้ใช้', border: const OutlineInputBorder(), isDense: true),
            items: [for (final u in _users) DropdownMenuItem(value: u.id, child: Text('${u.userName}  ${('${u.firstName ?? ''} ${u.lastName ?? ''}').trim()}', overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() => _src = v),
          ),
          RadioListTile<bool>(dense: true, contentPadding: EdgeInsets.zero, value: true, groupValue: _replace, title: Text(e ? 'Replace current permissions' : 'แทนที่สิทธิ์เดิม'), onChanged: (v) => setState(() => _replace = v!)),
          RadioListTile<bool>(dense: true, contentPadding: EdgeInsets.zero, value: false, groupValue: _replace, title: Text(e ? 'Merge with current permissions' : 'รวมกับสิทธิ์เดิม'), onChanged: (v) => setState(() => _replace = v!)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(AppL10n(e).cancel)),
        FilledButton(onPressed: _src == null ? null : () => Navigator.pop(context, (_src!, _replace)), child: Text(e ? 'Copy' : 'คัดลอก')),
      ],
    );
  }
}
