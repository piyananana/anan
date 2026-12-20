// lib/sa/widgets/sa_perm_kit.dart — ชิ้นส่วนร่วมของหน้าสิทธิ์ SA แบบ B (user 2026-11-29)
//   SaPermMatrix   ตารางสิทธิ์เมนู แถว = เมนูตามโมดูล คอลัมน์ = ดู/เพิ่ม/แก้ไข/ลบ/อนุมัติ/พิมพ์/ส่งออก
//   SaPermDetail   แผงขวาของหน้าสิทธิ์เมนูผู้ใช้/กลุ่ม (ดูก่อน → แก้ไขสิทธิ์ → บันทึก)
//   SaUserPickList / SaGroupPickTree  แผงซ้ายรายชื่อผู้ใช้ / ต้นไม้กลุ่ม
// สิทธิ์ที่มีผลจริงคือ sa_user_menu เท่านั้น (กลุ่มเป็นแม่แบบ)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_group.dart';
import '../models/sa_menu.dart';
import '../models/sa_menu_permission.dart';
import '../models/sa_user.dart';
import '../services/sa_group_service.dart';
import '../services/sa_language_provider.dart';
import '../services/sa_menu_service.dart';
import '../services/sa_user_service.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_theme.dart';
import 'sa_doc_appbar_actions.dart';
import 'sa_user_master_detail_widget.dart' show saUserTypeLabel;

// ─── สิทธิ์ ─────────────────────────────────────────────────────────────────────
const _flagTh = ['ดู', 'เพิ่ม', 'แก้ไข', 'ลบ', 'อนุมัติ', 'พิมพ์', 'ส่งออก'];
const _flagEn = ['View', 'Add', 'Edit', 'Delete', 'Approve', 'Print', 'Export'];

bool saPermFlag(MenuPermission p, int i) => switch (i) {
      0 => true,
      1 => p.canCreate,
      2 => p.canEdit,
      3 => p.canDelete,
      4 => p.canApprove,
      5 => p.canPrint,
      _ => p.canExport,
    };

MenuPermission _setFlag(MenuPermission p, int i, bool v) => switch (i) {
      1 => p.copyWith(canCreate: v),
      2 => p.copyWith(canEdit: v),
      3 => p.copyWith(canDelete: v),
      4 => p.copyWith(canApprove: v),
      5 => p.copyWith(canPrint: v),
      6 => p.copyWith(canExport: v),
      _ => p,
    };

Map<int, MenuPermission> saPermsFromMenus(List<Menu> menus) => {
      for (final m in menus)
        m.id: MenuPermission(
            menuId: m.id,
            canView: true,
            canCreate: m.canCreate,
            canEdit: m.canEdit,
            canDelete: m.canDelete,
            canApprove: m.canApprove,
            canPrint: m.canPrint,
            canExport: m.canExport),
    };

/// รวมสิทธิ์แบบ "มีอย่างใดอย่างหนึ่งก็ได้"
Map<int, MenuPermission> saPermsMerge(Map<int, MenuPermission> a, Map<int, MenuPermission> b) {
  final out = Map<int, MenuPermission>.from(a);
  b.forEach((id, p) {
    final q = out[id];
    out[id] = q == null
        ? p
        : MenuPermission(
            menuId: id,
            canView: true,
            canCreate: q.canCreate || p.canCreate,
            canEdit: q.canEdit || p.canEdit,
            canDelete: q.canDelete || p.canDelete,
            canApprove: q.canApprove || p.canApprove,
            canPrint: q.canPrint || p.canPrint,
            canExport: q.canExport || p.canExport);
  });
  return out;
}

/// โครงเมนูสำหรับตารางสิทธิ์: โมดูล (เมนูบนสุด) → แถวย่อย (folder/เมนู)
class SaMenuIndex {
  final Map<int, Menu> byId;
  final Map<int?, List<Menu>> kids;
  final List<Menu> modules;
  SaMenuIndex._(this.byId, this.kids, this.modules);

  factory SaMenuIndex(List<Menu> menus) {
    final byId = {for (final m in menus) m.id: m};
    final kids = <int?, List<Menu>>{};
    for (final m in menus) {
      kids.putIfAbsent(byId.containsKey(m.parentId) ? m.parentId : null, () => []).add(m);
    }
    for (final l in kids.values) {
      l.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    }
    return SaMenuIndex._(byId, kids, kids[null] ?? const []);
  }

  bool isFolder(int id) => byId[id]?.menuType == 'folder';

  /// เมนูที่ไม่ใช่ folder ใต้โมดูล (โมดูลที่เป็นเมนูเดี่ยว = ตัวเอง)
  List<Menu> leavesOf(Menu m) {
    if (m.menuType != 'folder') return [m];
    final out = <Menu>[];
    void walk(int id) {
      for (final c in kids[id] ?? const <Menu>[]) {
        c.menuType == 'folder' ? walk(c.id) : out.add(c);
      }
    }

    walk(m.id);
    return out;
  }

  /// แถวใต้โมดูล (เมนู, ระดับ) — folder ย่อยเป็นหัวข้อ
  List<(Menu, int)> rowsOf(Menu m) {
    if (m.menuType != 'folder') return [(m, 1)];
    final out = <(Menu, int)>[];
    void walk(int id, int lv) {
      for (final c in kids[id] ?? const <Menu>[]) {
        out.add((c, lv));
        if (c.menuType == 'folder') walk(c.id, lv + 1);
      }
    }

    walk(m.id, 1);
    return out;
  }

  /// เก็บเฉพาะสิทธิ์เมนู แล้วเติม folder แม่ของเมนูที่ได้สิทธิ์ (เมนูต้นไม้ต้องมี folder แม่)
  Map<int, MenuPermission> withFolders(Map<int, MenuPermission> perms) {
    final out = <int, MenuPermission>{};
    perms.forEach((id, p) {
      if (!isFolder(id)) out[id] = p;
    });
    for (final id in out.keys.toList()) {
      var pid = byId[id]?.parentId;
      while (pid != null && byId.containsKey(pid)) {
        out.putIfAbsent(pid, () => MenuPermission(menuId: pid!));
        pid = byId[pid]?.parentId;
      }
    }
    return out;
  }

  /// ลายนิ้วมือของสิทธิ์ (เฉพาะเมนูที่ไม่ใช่ folder) ใช้ตรวจว่าแก้ไขแล้วหรือยัง
  String fingerprint(Map<int, MenuPermission> perms) {
    final ids = perms.keys.where((id) => !isFolder(id)).toList()..sort();
    return jsonEncode([for (final id in ids) [id, for (var i = 1; i < 7; i++) saPermFlag(perms[id]!, i)]]);
  }

  ({int menus, int create, int edit, int del, int approve}) counts(Map<int, MenuPermission> perms) {
    var n = 0, c = 0, e = 0, d = 0, a = 0;
    perms.forEach((id, p) {
      final m = byId[id];
      if (m == null || m.menuType == 'folder') return;
      n++;
      if (p.canCreate) c++;
      if (p.canEdit) e++;
      if (p.canDelete) d++;
      if (p.canApprove && m.requiresApproval) a++;
    });
    return (menus: n, create: c, edit: e, del: d, approve: a);
  }

  int get leafCount => byId.values.where((m) => m.menuType != 'folder').length;
}

class SaPermMatrix extends StatefulWidget {
  final SaMenuIndex index;
  final Map<int, MenuPermission> perms;
  final bool editing;
  final ValueChanged<Map<int, MenuPermission>> onChanged;

  /// สิทธิ์ของกลุ่ม (รวมทุกกลุ่มของผู้ใช้) — ช่องที่กลุ่มมีแต่ผู้ใช้ยังไม่ได้รับเป็นสีเหลือง
  final Map<int, MenuPermission>? groupPerms;
  const SaPermMatrix({super.key, required this.index, required this.perms, required this.editing, required this.onChanged, this.groupPerms});

  @override
  State<SaPermMatrix> createState() => _SaPermMatrixState();
}

class _SaPermMatrixState extends State<SaPermMatrix> {
  final _search = TextEditingController();
  late bool _onlyGranted;
  final Set<int> _collapsed = {};
  // folder ย่อยในโมดูลที่ย่อไว้ (user 2026-12-20: ไอคอนย่อ/ขยายบรรทัดที่มีเมนูย่อย) — ค่าตั้งต้นขยายทั้งหมด
  final Set<int> _collapsedFolders = {};

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(covariant SaPermMatrix old) {
    super.didUpdateWidget(old);
    if (old.editing != widget.editing) setState(_reset);
  }

  void _reset() {
    _onlyGranted = !widget.editing;
    _collapsed
      ..clear()
      ..addAll(widget.index.modules.where((m) => !widget.index.leavesOf(m).any((l) => widget.perms.containsKey(l.id))).map((m) => m.id));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _applies(Menu m, int i) => i != 4 || m.requiresApproval;

  bool _val(Menu m, int i) {
    final p = widget.perms[m.id];
    return p != null && saPermFlag(p, i);
  }

  bool _groupHas(Menu m, int i) {
    final g = widget.groupPerms?[m.id];
    return g != null && saPermFlag(g, i) && _applies(m, i) && !_val(m, i);
  }

  bool? _tri(List<Menu> leaves, int i) {
    final l = leaves.where((m) => _applies(m, i)).toList();
    if (l.isEmpty) return false;
    final n = l.where((m) => _val(m, i)).length;
    return n == 0 ? false : (n == l.length ? true : null);
  }

  void _set(List<Menu> leaves, int i, bool v) {
    final perms = Map<int, MenuPermission>.from(widget.perms);
    for (final m in leaves) {
      if (!_applies(m, i)) continue;
      if (i == 0) {
        v ? perms.putIfAbsent(m.id, () => MenuPermission(menuId: m.id)) : perms.remove(m.id);
      } else {
        final p = perms[m.id];
        if (v) {
          perms[m.id] = _setFlag(p ?? MenuPermission(menuId: m.id), i, true);
        } else if (p != null) {
          perms[m.id] = _setFlag(p, i, false);
        }
      }
    }
    widget.onChanged(widget.index.withFolders(perms));
  }

  Widget _box(bool? v, {VoidCallback? onTap, bool group = false, bool na = false}) {
    final ink = ScreenTheme.of(context).ink;
    final Widget icon = na
        ? const Text('–', style: TextStyle(color: ImKit.ink3))
        : Icon(v == true ? Icons.check_box : (v == null ? Icons.indeterminate_check_box : Icons.check_box_outline_blank),
            size: 19, color: v == false ? (group ? ImKit.gold : const Color(0xFFB9C2BD)) : ink);
    return SizedBox(
      width: 54,
      child: Center(
        child: onTap == null || na
            ? icon
            : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(4), child: Padding(padding: const EdgeInsets.all(3), child: icon)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final ix = widget.index;
    final ed = widget.editing;
    final q = _search.text.trim().toLowerCase();
    bool hit(Menu m) => q.isEmpty || m.localName(e).toLowerCase().contains(q) || m.localName(!e).toLowerCase().contains(q);
    bool showLeaf(Menu m) => (!_onlyGranted || widget.perms.containsKey(m.id) || (widget.groupPerms?.containsKey(m.id) ?? false)) && hit(m);
    final allLeaves = [for (final m in ix.modules) ...ix.leavesOf(m)];
    final labels = e ? _flagEn : _flagTh;

    Widget head() => Container(
          color: const Color(0xFFF6F8FA),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(children: [
            Expanded(child: Text(e ? 'Menu' : 'เมนู', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
            for (var i = 0; i < 7; i++)
              SizedBox(
                width: 54,
                child: Column(children: [
                  Text(labels[i], style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2)),
                  if (ed) _box(_tri(allLeaves, i), onTap: () => _set(allLeaves, i, _tri(allLeaves, i) != true)),
                ]),
              ),
          ]),
        );

    final rows = <Widget>[];
    for (final mod in ix.modules) {
      final leaves = ix.leavesOf(mod);
      final shownLeaves = leaves.where(showLeaf).toList();
      if (shownLeaves.isEmpty && (_onlyGranted || q.isNotEmpty)) continue;
      final granted = leaves.where((m) => widget.perms.containsKey(m.id)).length;
      final col = _collapsed.contains(mod.id) && q.isEmpty;
      rows.add(InkWell(
        onTap: () => setState(() => _collapsed.contains(mod.id) ? _collapsed.remove(mod.id) : _collapsed.add(mod.id)),
        child: Container(
          decoration: const BoxDecoration(color: Color(0xFFFAFBFA), border: Border(bottom: BorderSide(color: ImKit.line))),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(children: [
            Icon(col ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink2),
            const SizedBox(width: 4),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: mod.localName(e), style: const TextStyle(fontWeight: FontWeight.w600)),
                  TextSpan(
                      text: granted == leaves.length ? ' · ${leaves.length} ${e ? 'menus' : 'เมนู'}' : ' · $granted ${e ? 'of' : 'จาก'} ${leaves.length} ${e ? 'menus' : 'เมนู'}',
                      style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
            for (var i = 0; i < 7; i++)
              _box(_tri(leaves, i), na: !leaves.any((m) => _applies(m, i)), onTap: ed ? () => _set(leaves, i, _tri(leaves, i) != true) : null),
          ]),
        ),
      ));
      if (col) continue;
      final shownIds = shownLeaves.map((m) => m.id).toSet();
      int? hideBelow; // ระดับของ folder ที่ย่อไว้ — ข้ามแถวที่ลึกกว่านี้จนกว่าจะกลับมาระดับเดียวกัน
      for (final (m, lv) in ix.rowsOf(mod)) {
        if (hideBelow != null) {
          if (lv > hideBelow) continue;
          hideBelow = null;
        }
        if (m.menuType == 'folder') {
          final sub = ix.leavesOf(m);
          if (!sub.any((x) => shownIds.contains(x.id))) continue;
          final fc = _collapsedFolders.contains(m.id) && q.isEmpty; // ค้นหาอยู่ = ขยายให้เห็นผล
          if (fc) hideBelow = lv;
          final granted = sub.where((x) => widget.perms.containsKey(x.id)).length;
          rows.add(InkWell(
            onTap: () => setState(() => _collapsedFolders.contains(m.id) ? _collapsedFolders.remove(m.id) : _collapsedFolders.add(m.id)),
            child: Container(
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
              padding: EdgeInsets.fromLTRB(10 + lv * 18.0 - 20, 5, 10, 5),
              child: Row(children: [
                Icon(fc ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink2),
                const SizedBox(width: 2),
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: m.localName(e), style: const TextStyle(fontWeight: FontWeight.w600, color: ImKit.ink2)),
                      if (fc)
                        TextSpan(
                            text: ' · $granted ${e ? 'of' : 'จาก'} ${sub.length} ${e ? 'menus' : 'เมนู'}',
                            style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                for (var i = 0; i < 7; i++)
                  _box(_tri(sub, i), na: !sub.any((x) => _applies(x, i)), onTap: ed ? () => _set(sub, i, _tri(sub, i) != true) : null),
              ]),
            ),
          ));
          continue;
        }
        if (!shownIds.contains(m.id)) continue;
        final missing = [for (var i = 0; i < 7; i++) if (_groupHas(m, i)) i];
        rows.add(Container(
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
          padding: EdgeInsets.fromLTRB(10 + lv * 18.0, 2, 10, 2),
          constraints: const BoxConstraints(minHeight: 32),
          child: Row(children: [
            Expanded(
              child: Row(children: [
                Flexible(child: Text(m.localName(e), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                if (missing.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message: e
                        ? 'The user\'s group has ${missing.map((i) => _flagEn[i]).join(', ')} not granted to the user yet'
                        : 'กลุ่มของผู้ใช้มีสิทธิ์ ${missing.map((i) => _flagTh[i]).join(', ')} ที่ผู้ใช้ยังไม่ได้รับ',
                    child: ImKit.chip(e ? 'group' : 'กลุ่ม', ImKit.goldSoft, ImKit.amber),
                  ),
                ],
              ]),
            ),
            for (var i = 0; i < 7; i++)
              _box(_val(m, i), group: _groupHas(m, i), na: !_applies(m, i), onTap: ed ? () => _set([m], i, !_val(m, i)) : null),
          ]),
        ));
      }
    }

    Widget seg(String label, bool on, VoidCallback tap) => InkWell(
          onTap: tap,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
                color: on ? ScreenTheme.of(context).soft : null,
                border: Border.all(color: on ? ScreenTheme.of(context).ink.withOpacity(0.4) : ImKit.line),
                borderRadius: BorderRadius.circular(999)),
            child: Text(label, style: TextStyle(fontSize: 12, color: on ? ScreenTheme.of(context).ink : ImKit.ink2, fontWeight: on ? FontWeight.w600 : null)),
          ),
        );

    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 220,
            height: 32,
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 12.5),
              decoration: InputDecoration(
                hintText: e ? 'Search menu' : 'ค้นหาเมนู',
                prefixIcon: const Icon(Icons.search, size: 16),
                prefixIconConstraints: const BoxConstraints(minWidth: 30),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          seg(e ? 'Granted only' : 'เฉพาะที่มีสิทธิ์', _onlyGranted, () => setState(() => _onlyGranted = true)),
          seg(e ? 'All menus' : 'ทุกเมนู', !_onlyGranted, () => setState(() => _onlyGranted = false)),
          TextButton(
            onPressed: () => setState(() {
              if (_collapsed.length == ix.modules.length) {
                _collapsed.clear();
                _collapsedFolders.clear(); // ขยายทั้งหมด = ขยาย folder ย่อยด้วย
              } else {
                _collapsed.addAll(ix.modules.map((m) => m.id));
              }
            }),
            child: Text(_collapsed.length == ix.modules.length ? (e ? 'Expand all' : 'ขยายทั้งหมด') : (e ? 'Collapse all' : 'ย่อทั้งหมด'), style: const TextStyle(fontSize: 12)),
          ),
        ]),
      ),
      const Divider(height: 1, color: ImKit.line),
      head(),
      const Divider(height: 1, color: ImKit.line),
      if (rows.isEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(_onlyGranted ? (e ? 'No menu permissions yet — press Edit permissions' : 'ยังไม่มีสิทธิ์เมนู — กด "แก้ไขสิทธิ์" เพื่อเพิ่ม') : (e ? 'No menus found' : 'ไม่พบเมนู'),
              style: const TextStyle(color: ImKit.ink3, fontSize: 12.5)),
        ),
      ...rows,
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
        child: Text(
            e
                ? '"–" = the menu has no approval step (set on the menu screen) · half box = some menus in the module${widget.groupPerms != null ? ' · yellow box = the user\'s group has it' : ''}'
                : '"–" = เมนูนี้ไม่มีการอนุมัติ (ตั้งที่หน้าเมนู) · ช่องครึ่ง = ติ๊กบางเมนูในโมดูล${widget.groupPerms != null ? ' · ช่องเหลือง = กลุ่มของผู้ใช้มีสิทธิ์นี้' : ''}',
            style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
      ),
    ]);
    return LayoutBuilder(builder: (c, cons) => cons.maxWidth >= 640 ? body : ImHScroll(width: 640, child: body));
  }
}

// ─── แผงขวา: สิทธิ์เมนูของผู้ใช้ / กลุ่ม ─────────────────────────────────────────
enum SaPermKind { user, group }

class SaPermDetail extends StatefulWidget {
  final SaPermKind kind;
  final String subjectKey; // user id / group id
  final String code;
  final String title;
  final List<Widget> badges;
  final SaMenuIndex index;
  final Future<Map<int, MenuPermission>> Function() load;
  final Future<Map<int, MenuPermission>> Function()? loadGroupPerms;
  final Future<void> Function(Map<int, MenuPermission>) save;
  final Future<void> Function()? deleteAll;
  final List<ImKpi> Function(({int menus, int create, int edit, int del, int approve}) c) extraKpis;
  final List<DocBarAction> extraActs;
  final bool canEdit;
  final VoidCallback onClose;
  final Future<void> Function()? onSaved;
  const SaPermDetail({
    super.key,
    required this.kind,
    required this.subjectKey,
    required this.code,
    required this.title,
    this.badges = const [],
    required this.index,
    required this.load,
    this.loadGroupPerms,
    required this.save,
    this.deleteAll,
    required this.extraKpis,
    this.extraActs = const [],
    required this.canEdit,
    required this.onClose,
    this.onSaved,
  });

  @override
  State<SaPermDetail> createState() => SaPermDetailState();
}

class SaPermDetailState extends State<SaPermDetail> with ImMasterKit {
  Map<int, MenuPermission> _saved = {};
  Map<int, MenuPermission> _staged = {};
  Map<int, MenuPermission>? _group;
  bool _editing = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  bool _isEnglish = false;
  int _seq = 0;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => !_editing;

  bool get isDirty => _editing && widget.index.fingerprint(_staged) != widget.index.fingerprint(_saved);

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(covariant SaPermDetail old) {
    super.didUpdateWidget(old);
    if (old.subjectKey != widget.subjectKey || old.kind != widget.kind) {
      _editing = false;
      reload();
      kScrollTop();
    }
  }

  Future<void> reload() async {
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final p = await widget.load();
      Map<int, MenuPermission>? g;
      if (widget.loadGroupPerms != null) {
        try {
          g = await widget.loadGroupPerms!();
        } catch (_) {}
      }
      if (!mounted || seq != _seq) return;
      setState(() {
        _saved = p;
        _staged = p;
        _group = g;
        _loading = false;
      });
    } catch (ex) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _loading = false;
        _error = ex.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  /// เริ่มแก้ไขด้วยสิทธิ์ที่เตรียมไว้ (เช่น คัดลอกมา) — ยังไม่บันทึก
  void editWith(Map<int, MenuPermission> perms) => setState(() {
        _editing = true;
        _staged = widget.index.withFolders(perms);
      });

  Future<void> _cancel() async {
    if (isDirty && !await confirmDiscardChanges(context, _isEnglish)) return;
    setState(() {
      _editing = false;
      _staged = _saved;
    });
  }

  Future<void> _save() async {
    final e = _isEnglish;
    final c = widget.index.counts(_staged);
    if (c.menus == 0 && widget.index.counts(_saved).menus > 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(e ? 'Remove all permissions?' : 'ลบสิทธิ์ทั้งหมด?'),
          content: Text(e ? 'No menu is ticked. Saving removes every menu permission of ${widget.code}.' : 'ไม่ได้ติ๊กเมนูใดเลย บันทึกแล้วสิทธิ์เมนูทั้งหมดของ ${widget.code} จะถูกลบ'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(e).cancel)),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppL10n(e).save, style: const TextStyle(color: Colors.red))),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _saving = true);
    try {
      await widget.save(_staged);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Permissions saved' : 'บันทึกสิทธิ์สำเร็จ')));
      setState(() {
        _saving = false;
        _editing = false;
      });
      await reload();
      await widget.onSaved?.call();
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
        title: Text(e ? 'Remove all permissions' : 'ลบสิทธิ์ทั้งหมด'),
        content: Text(e ? 'Remove every menu permission of ${widget.code}?' : 'ลบสิทธิ์เมนูทั้งหมดของ ${widget.code} ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(e).cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppL10n(e).delete, style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.deleteAll!();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Permissions removed' : 'ลบสิทธิ์แล้ว')));
      await reload();
      await widget.onSaved?.call();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
  }

  Future<void> _copy() async {
    final r = await showDialog<Map<int, MenuPermission>>(
      context: context,
      builder: (_) => SaPermCopyDialog(kind: widget.kind, selfKey: widget.subjectKey, current: _editing ? _staged : _saved),
    );
    if (r != null && mounted) editWith(r);
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    if (_loading && _saved.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)));
    final ix = widget.index;
    final c = ix.counts(_staged);
    final acts = _editing
        ? kStdActs(saving: _saving, onClose: widget.onClose, onCancel: _cancel, onSave: _save)
        : <DocBarAction>[
            if (widget.canEdit) DocBarAction(e ? 'Copy from user/group' : 'คัดลอกจากผู้ใช้/กลุ่ม', _copy, fg: kInk),
            ...widget.extraActs,
            if (widget.canEdit && widget.deleteAll != null && c.menus > 0) DocBarAction(e ? 'Remove all' : 'ลบสิทธิ์ทั้งหมด', _deleteAll, fg: ImKit.red),
            DocBarAction(e ? 'Close' : 'ปิด', widget.onClose, fg: kInk),
            if (widget.canEdit) DocBarAction(e ? 'Edit permissions' : 'แก้ไขสิทธิ์', () => setState(() => _editing = true), fg: Colors.white, bg: kInk, primary: true),
          ];
    return kPage(
      header: kHeaderBar(code: widget.code, title: widget.title, badges: [...widget.badges, if (_editing) kEditingBadge()], acts: acts, busy: _saving),
      top: kKpis([
        ImKpi(e ? 'Menus accessible' : 'เมนูที่เข้าได้', '${c.menus}', e ? 'of ${ix.leafCount} menus' : 'จาก ${ix.leafCount} เมนู'),
        ImKpi(e ? 'Add / Edit / Delete' : 'เพิ่ม/แก้ไข/ลบ', '${c.create} / ${c.edit} / ${c.del}', e ? 'menus that change data' : 'เมนูที่แก้ข้อมูลได้'),
        ...widget.extraKpis(c),
      ]),
      sections: [
        (
          0,
          e ? 'Permissions' : 'สิทธิ์ตามเมนู',
          kCard(
            title: e ? 'Permissions by menu' : 'สิทธิ์ตามเมนู',
            count: _editing ? (e ? 'tick a column header or module row to select all' : 'ติ๊กหัวคอลัมน์หรือแถวโมดูลเพื่อเลือกทั้งหมด') : null,
            padding: EdgeInsets.zero,
            child: SaPermMatrix(
              index: ix,
              perms: _staged,
              editing: _editing,
              groupPerms: _group,
              onChanged: (p) => setState(() => _staged = p),
            ),
          ),
        ),
      ],
    );
  }
}

/// เลือกต้นทาง (ผู้ใช้หรือกลุ่ม) แล้วคืนสิทธิ์ที่จะใช้ — ยังไม่บันทึก ผู้ใช้กดบันทึกเองที่แถบหัว
class SaPermCopyDialog extends StatefulWidget {
  final SaPermKind kind;
  final String selfKey;
  final Map<int, MenuPermission> current;
  const SaPermCopyDialog({super.key, required this.kind, required this.selfKey, required this.current});

  @override
  State<SaPermCopyDialog> createState() => _SaPermCopyDialogState();
}

class _SaPermCopyDialogState extends State<SaPermCopyDialog> {
  List<User> _users = [];
  List<Group> _groups = [];
  String? _src; // 'u:<id>' / 'g:<id>'
  bool _replace = true;
  bool _busy = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    () async {
      try {
        final u = await UserService().fetchUsers();
        final g = await GroupService().fetchData();
        if (mounted) {
          setState(() {
            _users = u.where((x) => !(widget.kind == SaPermKind.user && '${x.id}' == widget.selfKey)).toList()..sort((a, b) => a.userName.compareTo(b.userName));
            _groups = g.where((x) => !(widget.kind == SaPermKind.group && x.id == widget.selfKey)).toList()..sort((a, b) => a.name.compareTo(b.name));
          });
        }
      } catch (ex) {
        if (mounted) setState(() => _err = '$ex');
      }
    }();
  }

  Future<void> _go() async {
    final s = _src;
    if (s == null) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final svc = MenuService();
      final menus = s.startsWith('u:') ? await svc.fetchMenuByUserId(int.parse(s.substring(2))) : await svc.fetchMenuByGroupId(s.substring(2));
      final src = saPermsFromMenus(menus);
      if (mounted) Navigator.pop(context, _replace ? src : saPermsMerge(widget.current, src));
    } catch (ex) {
      if (mounted) {
        setState(() {
          _busy = false;
          _err = ex.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final l = AppL10n(e);
    return AlertDialog(
      title: Text(e ? 'Copy menu permissions' : 'คัดลอกสิทธิ์เมนู'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: _src,
            decoration: InputDecoration(labelText: e ? 'Copy from' : 'คัดลอกจาก', border: const OutlineInputBorder(), isDense: true),
            items: [
              for (final u in _users)
                DropdownMenuItem(
                    value: 'u:${u.id}',
                    child: Text('${e ? 'User' : 'ผู้ใช้'} · ${u.userName}  ${('${u.firstName ?? ''} ${u.lastName ?? ''}').trim()}', overflow: TextOverflow.ellipsis)),
              for (final g in _groups) DropdownMenuItem(value: 'g:${g.id}', child: Text('${e ? 'Group' : 'กลุ่ม'} · ${g.name}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: _busy ? null : (v) => setState(() => _src = v),
          ),
          const SizedBox(height: 12),
          RadioListTile<bool>(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: true,
            groupValue: _replace,
            title: Text(e ? 'Replace current permissions' : 'แทนที่สิทธิ์เดิม'),
            onChanged: _busy ? null : (v) => setState(() => _replace = v!),
          ),
          RadioListTile<bool>(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: false,
            groupValue: _replace,
            title: Text(e ? 'Merge with current permissions' : 'รวมกับสิทธิ์เดิม'),
            onChanged: _busy ? null : (v) => setState(() => _replace = v!),
          ),
          Text(e ? 'The copied permissions open in edit mode — press Save to keep them.' : 'สิทธิ์ที่คัดลอกจะเปิดในโหมดแก้ไข กดบันทึกเพื่อยืนยัน',
              style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
          if (_err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err!, style: const TextStyle(color: ImKit.red, fontSize: 12.5))),
        ]),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _src == null || _busy ? null : _go, child: Text(e ? 'Copy' : 'คัดลอก')),
      ],
    );
  }
}

// ─── แผงซ้าย: ผู้ใช้ ────────────────────────────────────────────────────────────
class SaPickFlag<T> {
  final String th, en;
  final bool Function(T) test;
  const SaPickFlag(this.th, this.en, this.test);
}

class SaUserPickList extends StatefulWidget {
  final String currentUserType;
  final int? selectedId;
  final ValueChanged<User> onTap;
  final List<Widget> Function(User u, bool e) chipsOf;
  final String Function(User u, bool e) metaOf;
  final List<SaPickFlag<User>> flags;
  final VoidCallback? onLoaded;
  const SaUserPickList(
      {super.key, required this.currentUserType, required this.selectedId, required this.onTap, required this.chipsOf, required this.metaOf, this.flags = const [], this.onLoaded});

  @override
  State<SaUserPickList> createState() => SaUserPickListState();
}

class SaUserPickListState extends State<SaUserPickList> {
  final _search = TextEditingController();
  List<User> rows = [];
  String? _type;
  int? _flag;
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

  Future<List<User>?> refresh() async {
    setState(() => _loading = true);
    List<User>? out;
    try {
      final allowed = User.allowedTypesFor(widget.currentUserType).toSet();
      out = (await UserService().fetchUsers()).where((u) => allowed.contains(u.userType)).toList();
      if (mounted) setState(() => rows = out!);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
    }
    if (mounted) setState(() => _loading = false);
    widget.onLoaded?.call();
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final base = rows
        .where((u) =>
            (q.isEmpty || u.userName.toLowerCase().contains(q) || '${u.firstName ?? ''} ${u.lastName ?? ''}'.toLowerCase().contains(q)) && (_type == null || u.userType == _type))
        .toList();
    final f = _flag == null || _flag! >= widget.flags.length ? null : widget.flags[_flag!];
    final shown = base.where((u) => f == null || f.test(u)).toList()..sort((a, b) => a.userName.compareTo(b.userName));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search user / name' : 'ค้นหา ผู้ใช้ / ชื่อ',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} user(s)' : 'ผู้ใช้ ${shown.length} คน'),
        filters: [
          ImMasterFilterChip(
              label: e ? 'All' : 'ทั้งหมด',
              on: _flag == null && _type == null,
              onTap: () => setState(() {
                    _flag = null;
                    _type = null;
                  })),
          ImMasterPopupFilter(
            label: e ? 'Type' : 'ประเภท',
            value: _type,
            valueLabel: _type == null ? null : saUserTypeLabel(_type!, e),
            options: [for (final t in User.allowedTypesFor(widget.currentUserType)) (t, saUserTypeLabel(t, e))],
            allLabel: e ? 'All types' : 'ทุกประเภท',
            onChanged: (v) => setState(() => _type = v),
          ),
          for (var i = 0; i < widget.flags.length; i++)
            ImMasterFilterChip(
              label: '${e ? widget.flags[i].en : widget.flags[i].th} ${base.where(widget.flags[i].test).length}',
              on: _flag == i,
              onTap: () => setState(() => _flag = _flag == i ? null : i),
            ),
        ],
      ),
      Expanded(
        child: _loading && rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No users found' : 'ไม่พบผู้ใช้', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final u = shown[i];
                      final full = '${u.firstName ?? ''} ${u.lastName ?? ''}'.trim();
                      final admin = u.userType == 'administrator' || u.userType == 'developer';
                      return ImMasterListCard(
                        code: u.userName,
                        chips: [
                          ImKit.chip(saUserTypeLabel(u.userType, e), admin ? ImKit.purSoft : ImKit.blueSoft, admin ? ImKit.pur : ImKit.blue),
                          ...widget.chipsOf(u, e),
                          if (u.status != 'active') ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
                        ],
                        name: full.isEmpty ? u.userName : full,
                        meta: TextSpan(text: widget.metaOf(u, e)),
                        selected: widget.selectedId == u.id,
                        active: u.status == 'active',
                        onTap: () => widget.onTap(u),
                      );
                    },
                  ),
      ),
    ]);
  }
}

// ─── แผงซ้าย: ต้นไม้กลุ่ม ───────────────────────────────────────────────────────
class SaGroupPickTree extends StatefulWidget {
  final String? selectedId;
  final ValueChanged<Group> onTap;
  final String Function(Group g, bool e) badgeOf;
  final List<Widget> Function(Group g, bool e) chipsOf;
  final List<SaPickFlag<Group>> flags;
  final VoidCallback? onLoaded;
  const SaGroupPickTree(
      {super.key, required this.selectedId, required this.onTap, required this.badgeOf, required this.chipsOf, this.flags = const [], this.onLoaded});

  @override
  State<SaGroupPickTree> createState() => SaGroupPickTreeState();
}

class SaGroupPickTreeState extends State<SaGroupPickTree> {
  final _search = TextEditingController();
  List<Group> rows = [];
  final Set<String> _collapsed = {};
  int? _flag;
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
    try {
      out = await GroupService().fetchData();
      if (mounted) setState(() => rows = out!);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
    }
    if (mounted) setState(() => _loading = false);
    widget.onLoaded?.call();
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final f = _flag == null || _flag! >= widget.flags.length ? null : widget.flags[_flag!];
    final filtering = q.isNotEmpty || f != null;
    final ids = {for (final r in rows) r.id};
    final kids = <String?, List<Group>>{};
    for (final r in rows) {
      kids.putIfAbsent(ids.contains(r.parentId) ? r.parentId : null, () => []).add(r);
    }
    for (final l in kids.values) {
      l.sort((a, b) => a.name.compareTo(b.name));
    }
    final shown = <(Group, int)>[];
    void walk(String? parent, int level) {
      for (final g in kids[parent] ?? const <Group>[]) {
        final keep = (q.isEmpty || g.name.toLowerCase().contains(q)) && (f == null || f.test(g));
        if (!filtering || keep) shown.add((g, filtering ? 0 : level));
        if (filtering || !_collapsed.contains(g.id)) walk(g.id, level + 1);
      }
    }

    walk(null, 0);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search group name' : 'ค้นหา ชื่อกลุ่ม',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${rows.length} group(s)' : 'ทั้งหมด ${rows.length} กลุ่ม'),
        filters: [
          ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _flag == null, onTap: () => setState(() => _flag = null)),
          for (var i = 0; i < widget.flags.length; i++)
            ImMasterFilterChip(
              label: '${e ? widget.flags[i].en : widget.flags[i].th} ${rows.where(widget.flags[i].test).length}',
              on: _flag == i,
              onTap: () => setState(() => _flag = _flag == i ? null : i),
            ),
        ],
      ),
      Expanded(
        child: _loading && rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                        child: Text(rows.isEmpty ? (e ? 'No groups yet — add them on the group screen' : 'ยังไม่มีกลุ่ม — เพิ่มได้ที่หน้ากลุ่มผู้ใช้') : (e ? 'No groups found' : 'ไม่พบกลุ่ม'),
                            textAlign: TextAlign.center, style: const TextStyle(color: ImKit.ink2))))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final (g, level) = shown[i];
                      final sel = widget.selectedId != null && widget.selectedId == g.id;
                      final hasKids = kids.containsKey(g.id);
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
                                  child: hasKids && !filtering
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
                                for (final c in widget.chipsOf(g, e)) Padding(padding: const EdgeInsets.only(left: 4), child: c),
                                const SizedBox(width: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7),
                                  decoration: BoxDecoration(color: const Color(0xFFEEF1F4), borderRadius: BorderRadius.circular(999)),
                                  child: Text(widget.badgeOf(g, e), style: const TextStyle(fontSize: 11, color: ImKit.ink2)),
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
