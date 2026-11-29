// lib/sa/screens/sa_group_user_management_screen.dart — จัดกลุ่มผู้ใช้ แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: ต้นไม้กลุ่ม (จำนวนสมาชิก สมาชิกที่ยังไม่ได้รับสิทธิ์ครบ)
//   ขวา: ตารางสมาชิก (เพิ่ม/เอาออก) + "ส่งสิทธิ์กลุ่มให้สมาชิกทุกคน"
//   เพิ่มสมาชิก = ผู้ใช้ได้รับสิทธิ์เมนูของกลุ่มรวมกับสิทธิ์เดิม (รวม เพิ่ม/แก้ไข/ลบ/อนุมัติ/พิมพ์/ส่งออก)
//   เอาออก = สิทธิ์เมนูของผู้ใช้ยังอยู่ (แบบเดิม)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_group.dart';
import '../models/sa_master_summary.dart';
import '../models/sa_user.dart';
import '../services/sa_auth_service.dart';
import '../services/sa_group_menu_service.dart';
import '../services/sa_group_user_service.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_scope.dart';
import '../widgets/sa_doc_appbar_actions.dart';
import '../widgets/sa_perm_kit.dart';
import '../widgets/sa_user_master_detail_widget.dart' show saUserTypeLabel;

class GroupUserManagementScreen extends StatefulWidget {
  final VoidCallback? onExit;
  const GroupUserManagementScreen({super.key, this.onExit});

  @override
  State<GroupUserManagementScreen> createState() => _GroupUserManagementScreenState();
}

class _GroupUserManagementScreenState extends State<GroupUserManagementScreen> with AutomaticKeepAliveClientMixin {
  final GlobalKey<SaGroupPickTreeState> _listKey = GlobalKey();
  Map<String, SaGroupPerm> _ov = {};
  Group? _selected;
  int _seq = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadOverview();
  }

  Future<void> _loadOverview() async {
    try {
      final o = await GroupMenuService().fetchOverview();
      if (mounted) setState(() => _ov = o);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    final g = _selected;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 320,
      barActions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: () async {
            await _loadOverview();
            await _listKey.currentState?.refresh();
            setState(() => _seq++);
          },
        ),
      ],
      list: SaGroupPickTree(
        key: _listKey,
        selectedId: g?.id,
        onTap: (x) => setState(() => _selected = x),
        badgeOf: (x, e) => '${_ov[x.id]?.memberMissing.length ?? 0}',
        chipsOf: (x, e) => [
          if ((_ov[x.id]?.membersBehind ?? 0) > 0) ImKit.chip(e ? 'behind ${_ov[x.id]!.membersBehind}' : 'ยังไม่ได้รับ ${_ov[x.id]!.membersBehind}', ImKit.goldSoft, ImKit.amber),
        ],
        flags: [
          SaPickFlag('ไม่มีสมาชิก', 'No members', (x) => (_ov[x.id]?.memberMissing.length ?? 0) == 0),
          SaPickFlag('สมาชิกยังไม่ได้รับสิทธิ์ครบ', 'Members behind', (x) => (_ov[x.id]?.membersBehind ?? 0) > 0),
        ],
      ),
      detail: g == null
          ? ImListToggle.placeholder(context, Icons.group_add_outlined, e ? 'Select a group to manage its members' : 'เลือกกลุ่มเพื่อจัดสมาชิก')
          : _MemberDetail(
              key: ValueKey('${g.id}-$_seq'),
              group: g,
              perm: _ov[g.id],
              onClose: () => setState(() => _selected = null),
              onChanged: () async {
                await _loadOverview();
              },
            ),
    );
  }
}

class _MemberDetail extends StatefulWidget {
  final Group group;
  final SaGroupPerm? perm;
  final VoidCallback onClose;
  final Future<void> Function() onChanged;
  const _MemberDetail({super.key, required this.group, required this.perm, required this.onClose, required this.onChanged});

  @override
  State<_MemberDetail> createState() => _MemberDetailState();
}

class _MemberDetailState extends State<_MemberDetail> with ImMasterKit {
  final _svc = GroupUserService();
  List<User> _all = [];
  bool _loading = true;
  bool _busy = false;
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  Set<String> get _allowed => User.allowedTypesFor(AuthService().currentUser?.userType ?? 'guest').toSet();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await _svc.getGroupUser(widget.group.id!);
      if (mounted) setState(() => _all = rows.where((u) => _allowed.contains(u.userType)).toList()..sort((a, b) => a.userName.compareTo(b.userName)));
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
    if (mounted) setState(() => _loading = false);
  }

  void _snack(String m, {bool err = false}) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: err ? Colors.red : null));
  }

  Future<void> _add() async {
    final e = _isEnglish;
    final picked = await showDialog<List<User>>(context: context, builder: (_) => _AddMembersDialog(candidates: _all.where((u) => !u.isMember).toList()));
    if (picked == null || picked.isEmpty) return;
    setState(() => _busy = true);
    try {
      for (final u in picked) {
        await _svc.createGroupUserByUserId(widget.group.id!, u.id);
      }
      _snack(e ? 'Added ${picked.length} member(s) — they received the group\'s menu permissions' : 'เพิ่มสมาชิก ${picked.length} คน — ได้รับสิทธิ์เมนูของกลุ่มแล้ว');
    } catch (ex) {
      _snack(ex.toString().replaceFirst('Exception: ', ''), err: true);
    }
    await _load();
    await widget.onChanged();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _remove(User u) async {
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Remove member' : 'เอาสมาชิกออก'),
        content: Text(e
            ? 'Remove "${u.userName}" from "${widget.group.name}"? The user keeps the menu permissions already received.'
            : 'เอา "${u.userName}" ออกจากกลุ่ม "${widget.group.name}" ? สิทธิ์เมนูที่ผู้ใช้ได้รับไปแล้วยังอยู่ (แก้ได้ที่หน้าสิทธิ์เมนูของผู้ใช้)'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(e).cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Remove' : 'เอาออก', style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _svc.deleteGroupUserByUserId(widget.group.id!, u.id);
      _snack(e ? 'Removed "${u.userName}"' : 'เอา "${u.userName}" ออกแล้ว');
    } catch (ex) {
      _snack(ex.toString().replaceFirst('Exception: ', ''), err: true);
    }
    await _load();
    await widget.onChanged();
  }

  Future<void> _removeAll() async {
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Remove all members' : 'เอาสมาชิกออกทั้งหมด'),
        content: Text(e ? 'Remove every member from "${widget.group.name}"? Their menu permissions stay.' : 'เอาสมาชิกทุกคนออกจากกลุ่ม "${widget.group.name}" ? สิทธิ์เมนูของผู้ใช้ยังอยู่'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(e).cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Remove all' : 'เอาออกทั้งหมด', style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _svc.deleteGroupUsers(widget.group.id!);
      _snack(e ? 'All members removed' : 'เอาสมาชิกออกทั้งหมดแล้ว');
    } catch (ex) {
      _snack(ex.toString().replaceFirst('Exception: ', ''), err: true);
    }
    await _load();
    await widget.onChanged();
  }

  Future<void> _push() async {
    final e = _isEnglish;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Send group permissions to members' : 'ส่งสิทธิ์กลุ่มให้สมาชิกทุกคน'),
        content: Text(e
            ? 'Add the permissions of "${widget.group.name}" to every member. Their own permissions are kept (nothing is removed).'
            : 'เพิ่มสิทธิ์ของกลุ่ม "${widget.group.name}" ให้สมาชิกทุกคน สิทธิ์รายคนเดิมยังอยู่ครบ (ไม่มีการเอาสิทธิ์ออก)'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(e).cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Send' : 'ส่งสิทธิ์')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final (users, menus) = await GroupMenuService().pushMembers(widget.group.id!);
      _snack(users == 0
          ? (e ? 'All members already had these permissions' : 'สมาชิกทุกคนมีสิทธิ์ครบอยู่แล้ว')
          : (e ? 'Updated $users member(s), $menus menu permission(s)' : 'ส่งสิทธิ์ให้สมาชิก $users คน รวม $menus เมนู'));
    } catch (ex) {
      _snack(ex.toString().replaceFirst('Exception: ', ''), err: true);
    }
    await widget.onChanged();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final perm = MenuScope.of(context);
    final canEdit = perm?.canEdit ?? true;
    final canDelete = perm?.canDelete ?? true;
    final members = _all.where((u) => u.isMember).toList();
    final miss = widget.perm?.memberMissing ?? const <int, int>{};
    final behind = members.where((u) => (miss[u.id] ?? 0) > 0).length;
    return kPage(
      header: kHeaderBar(
        code: e ? 'Group' : 'กลุ่ม',
        title: widget.group.name,
        badges: [if (!widget.group.isActive) ImKit.activeChip(false, e)],
        busy: _busy,
        acts: [
          if (canEdit && members.isNotEmpty) DocBarAction(e ? 'Send group permissions to all' : 'ส่งสิทธิ์กลุ่มให้สมาชิกทุกคน', _busy ? null : _push, fg: kInk),
          if (canDelete && members.isNotEmpty) DocBarAction(e ? 'Remove all' : 'เอาออกทั้งหมด', _busy ? null : _removeAll, fg: ImKit.red),
          DocBarAction(e ? 'Close' : 'ปิด', widget.onClose, fg: kInk),
          if (canEdit) DocBarAction(e ? '+ Add members' : '＋ เพิ่มสมาชิก', _busy ? null : _add, fg: Colors.white, bg: kInk, primary: true),
        ],
      ),
      top: kKpis([
        ImKpi(e ? 'Members' : 'สมาชิก', '${members.length}', e ? 'active users' : 'ผู้ใช้ที่ใช้งาน'),
        ImKpi(e ? 'Group menu permissions' : 'สิทธิ์เมนูของกลุ่ม', '${widget.perm?.counts.menus ?? 0}', e ? 'set on the group permissions screen' : 'ตั้งที่หน้าสิทธิ์ของกลุ่ม'),
        ImKpi(e ? 'Members not up to date' : 'สมาชิกที่ยังไม่ได้รับครบ', '$behind', e ? 'press to send group permissions' : 'กดเพื่อส่งสิทธิ์กลุ่มให้',
            warn: behind > 0, onTap: canEdit && behind > 0 ? _push : null),
      ], loading: _loading),
      sections: [
        (
          0,
          e ? 'Members' : 'สมาชิก',
          kCard(
            title: '${e ? 'Members' : 'สมาชิก'} (${members.length})',
            count: e
                ? 'adding a member = the user gets the group\'s menu permissions on top of their own (incl. add/edit/delete/approve)'
                : 'เพิ่มสมาชิก = ผู้ใช้ได้รับสิทธิ์เมนูของกลุ่มรวมกับสิทธิ์เดิม (รวมเพิ่ม/แก้ไข/ลบ/อนุมัติ)',
            padding: EdgeInsets.zero,
            child: kTable(
              [KCol(e ? 'User' : 'ผู้ใช้', 2), KCol(e ? 'Name' : 'ชื่อ', 3), KCol(e ? 'Type' : 'ประเภท', 2), KCol(e ? 'Group menus not granted' : 'เมนูกลุ่มที่ยังไม่ได้รับ', 2), KCol('', 1)],
              [
                for (final u in members)
                  [
                    kCell(u.userName, bold: true),
                    kCell('${u.firstName ?? ''} ${u.lastName ?? ''}'.trim()),
                    kCell(saUserTypeLabel(u.userType, e)),
                    (miss[u.id] ?? 0) == 0
                        ? ImKit.chip(e ? 'up to date' : 'ครบ', ImKit.okSoft, ImKit.ok)
                        : ImKit.chip('${miss[u.id]} ${e ? 'menu(s)' : 'เมนู'}', ImKit.goldSoft, ImKit.amber),
                    canEdit
                        ? TextButton(onPressed: _busy ? null : () => _remove(u), child: Text(e ? 'Remove' : 'เอาออก', style: const TextStyle(color: ImKit.red, fontSize: 12.5)))
                        : const SizedBox.shrink(),
                  ],
              ],
              minWidth: 620,
              empty: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? 'No members yet — press "+ Add members"' : 'ยังไม่มีสมาชิก — กด "＋ เพิ่มสมาชิก"'),
            ),
          ),
        ),
      ],
    );
  }
}

class _AddMembersDialog extends StatefulWidget {
  final List<User> candidates;
  const _AddMembersDialog({required this.candidates});

  @override
  State<_AddMembersDialog> createState() => _AddMembersDialogState();
}

class _AddMembersDialogState extends State<_AddMembersDialog> {
  final _q = TextEditingController();
  final Set<int> _picked = {};

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _q.text.trim().toLowerCase();
    final rows = widget.candidates.where((u) => q.isEmpty || u.userName.toLowerCase().contains(q) || '${u.firstName ?? ''} ${u.lastName ?? ''}'.toLowerCase().contains(q)).toList();
    return AlertDialog(
      title: Text(e ? 'Add members' : 'เพิ่มสมาชิก'),
      content: SizedBox(
        width: 440,
        height: 420,
        child: Column(children: [
          TextField(
            controller: _q,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(hintText: e ? 'Search user / name' : 'ค้นหา ผู้ใช้ / ชื่อ', prefixIcon: const Icon(Icons.search, size: 18), isDense: true, border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: rows.isEmpty
                ? Center(child: Text(e ? 'No other users' : 'ไม่มีผู้ใช้อื่น', style: const TextStyle(color: ImKit.ink3)))
                : ListView(children: [
                    for (final u in rows)
                      CheckboxListTile(
                        dense: true,
                        value: _picked.contains(u.id),
                        onChanged: (v) => setState(() => v == true ? _picked.add(u.id) : _picked.remove(u.id)),
                        title: Text(u.userName, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${u.firstName ?? ''} ${u.lastName ?? ''}'.trim()),
                        secondary: ImKit.chip(saUserTypeLabel(u.userType, e), ImKit.blueSoft, ImKit.blue),
                      ),
                  ]),
          ),
          Text(e ? 'Each user gets the group\'s menu permissions added to their own.' : 'ผู้ใช้แต่ละคนจะได้รับสิทธิ์เมนูของกลุ่มเพิ่มจากสิทธิ์เดิม',
              style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(AppL10n(e).cancel)),
        FilledButton(
          onPressed: _picked.isEmpty ? null : () => Navigator.pop(context, widget.candidates.where((u) => _picked.contains(u.id)).toList()),
          child: Text(e ? 'Add ${_picked.length}' : 'เพิ่ม ${_picked.length} คน'),
        ),
      ],
    );
  }
}
