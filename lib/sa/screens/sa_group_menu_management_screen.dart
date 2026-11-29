// lib/sa/screens/sa_group_menu_management_screen.dart — สิทธิ์ของกลุ่ม แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: ต้นไม้กลุ่ม (จำนวนเมนู สมาชิกที่ยังไม่ได้รับครบ)
//   ขวา: ตารางสิทธิ์ตามเมนูแบบเดียวกับหน้าสิทธิ์ผู้ใช้ + "ส่งสิทธิ์กลุ่มให้สมาชิกทุกคน"
//   กลุ่มเป็นแม่แบบ: แก้สิทธิ์กลุ่มแล้วสมาชิกเดิมยังไม่ได้รับ จนกว่าจะส่งสิทธิ์ให้ (รวมกับสิทธิ์เดิม ไม่เอาสิทธิ์ออก)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_group.dart';
import '../models/sa_master_summary.dart';
import '../services/sa_group_menu_service.dart';
import '../services/sa_language_provider.dart';
import '../services/sa_menu_service.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import '../widgets/sa_doc_appbar_actions.dart';
import '../widgets/sa_perm_kit.dart';

class GroupMenuManagementScreen extends StatefulWidget {
  final VoidCallback? onExit;
  const GroupMenuManagementScreen({super.key, this.onExit});

  @override
  State<GroupMenuManagementScreen> createState() => _GroupMenuManagementScreenState();
}

class _GroupMenuManagementScreenState extends State<GroupMenuManagementScreen> with AutomaticKeepAliveClientMixin {
  final GlobalKey<SaGroupPickTreeState> _listKey = GlobalKey();
  final GlobalKey<SaPermDetailState> _detailKey = GlobalKey();
  final _svc = GroupMenuService();
  SaMenuIndex? _index;
  Map<String, SaGroupPerm> _ov = {};
  Group? _selected;
  String? _error;
  bool _isEnglish = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadMenus();
    _loadOverview();
  }

  Future<void> _loadMenus() async {
    try {
      final m = await MenuService().fetchMenus();
      if (mounted) setState(() => _index = SaMenuIndex(m));
    } catch (ex) {
      if (mounted) setState(() => _error = ex.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _loadOverview() async {
    try {
      final o = await _svc.fetchOverview();
      if (mounted) setState(() => _ov = o);
    } catch (_) {}
  }

  Future<bool> _confirmLeave() async {
    final d = _detailKey.currentState;
    if (d != null && d.isDirty) return confirmDiscardChanges(context, _isEnglish);
    return true;
  }

  Future<void> _onTap(Group g) async {
    if (_selected?.id == g.id) return;
    if (!await _confirmLeave()) return;
    setState(() => _selected = g);
  }

  Future<void> _close() async {
    if (!await _confirmLeave()) return;
    setState(() => _selected = null);
  }

  Future<void> _push(Group g, {bool afterSave = false}) async {
    final e = _isEnglish;
    final s = _ov[g.id];
    final members = s?.memberMissing.length ?? 0;
    if (members == 0) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Send group permissions to members' : 'ส่งสิทธิ์กลุ่มให้สมาชิกทุกคน'),
        content: Text([
          if (afterSave) e ? 'Group permissions saved. Existing members do not get the change until it is sent.' : 'บันทึกสิทธิ์กลุ่มแล้ว สมาชิกเดิมจะยังไม่ได้รับจนกว่าจะส่งสิทธิ์ให้',
          e
              ? 'Add the permissions of "${g.name}" to its $members member(s). Their own permissions are kept (nothing is removed).'
              : 'เพิ่มสิทธิ์ของกลุ่ม "${g.name}" ให้สมาชิก $members คน สิทธิ์รายคนเดิมยังอยู่ครบ (ไม่มีการเอาสิทธิ์ออก)',
        ].join('\n\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(afterSave ? (e ? 'Later' : 'ไว้ทีหลัง') : AppL10n(e).cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Send to members' : 'ส่งให้สมาชิก')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final (users, menus) = await _svc.pushMembers(g.id!);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(users == 0
              ? (e ? 'All members already had these permissions' : 'สมาชิกทุกคนมีสิทธิ์ครบอยู่แล้ว')
              : (e ? 'Updated $users member(s), $menus menu permission(s)' : 'ส่งสิทธิ์ให้สมาชิก $users คน รวม $menus เมนู'))));
      await _loadOverview();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final perm = MenuScope.of(context);
    final canEdit = perm?.canEdit ?? true;
    final canDelete = perm?.canDelete ?? true;
    final g = _selected;
    final s = g == null ? null : _ov[g.id];
    final ix = _index;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 320,
      barActions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรช',
          onPressed: () async {
            if (!await _confirmLeave()) return;
            await _loadMenus();
            await _loadOverview();
            await _listKey.currentState?.refresh();
            await _detailKey.currentState?.reload();
          },
        ),
      ],
      list: SaGroupPickTree(
        key: _listKey,
        selectedId: g?.id,
        onTap: _onTap,
        badgeOf: (x, e) => '${_ov[x.id]?.counts.menus ?? 0} ${e ? 'menus' : 'เมนู'}',
        chipsOf: (x, e) => [
          if ((_ov[x.id]?.membersBehind ?? 0) > 0) ImKit.chip(e ? 'members behind ${_ov[x.id]!.membersBehind}' : 'สมาชิกยังไม่ได้รับ ${_ov[x.id]!.membersBehind}', ImKit.goldSoft, ImKit.amber),
        ],
        flags: [
          SaPickFlag('ไม่มีสิทธิ์เมนู', 'No permissions', (x) => (_ov[x.id]?.counts.menus ?? 0) == 0),
          SaPickFlag('สมาชิกยังไม่ได้รับ', 'Members behind', (x) => (_ov[x.id]?.membersBehind ?? 0) > 0),
        ],
      ),
      detail: _error != null
          ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
          : g == null || ix == null
              ? ImListToggle.placeholder(context, Icons.groups_outlined, e ? 'Select a group to see its menu permissions' : 'เลือกกลุ่มเพื่อดูสิทธิ์เมนู')
              : SaPermDetail(
                  key: _detailKey,
                  kind: SaPermKind.group,
                  subjectKey: g.id ?? '',
                  code: e ? 'Group' : 'กลุ่ม',
                  title: g.name,
                  badges: [if (!g.isActive) ImKit.activeChip(false, e)],
                  index: ix,
                  load: () async => saPermsFromMenus(await MenuService().fetchMenuByGroupId(g.id)),
                  save: (perms) => _svc.updateGroupMenu(g.id, perms),
                  deleteAll: canDelete ? () => _svc.deleteGroupMenu(g.id) : null,
                  canEdit: canEdit,
                  onClose: _close,
                  onSaved: () async {
                    await _loadOverview();
                    if (mounted && canEdit && (_ov[g.id]?.membersBehind ?? 0) > 0) await _push(g, afterSave: true);
                  },
                  extraActs: [
                    if (canEdit && (s?.memberMissing.length ?? 0) > 0)
                      DocBarAction(e ? 'Send to all members' : 'ส่งสิทธิ์ให้สมาชิกทุกคน', () => _push(g), fg: ScreenTheme.of(context).ink),
                  ],
                  extraKpis: (c) => [
                    ImKpi(e ? 'Members' : 'สมาชิก', '${s?.memberMissing.length ?? 0}', e ? 'manage on the group members screen' : 'จัดที่หน้าจัดกลุ่มผู้ใช้'),
                    ImKpi(
                      e ? 'Members not up to date' : 'สมาชิกที่ยังไม่ได้รับครบ',
                      '${s?.membersBehind ?? 0}',
                      e ? 'press to send group permissions' : 'กดเพื่อส่งสิทธิ์กลุ่มให้',
                      warn: (s?.membersBehind ?? 0) > 0,
                      onTap: canEdit && (s?.membersBehind ?? 0) > 0 ? () => _push(g) : null,
                    ),
                  ],
                ),
    );
  }
}
