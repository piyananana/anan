// lib/sa/screens/sa_user_menu_screen.dart — สิทธิ์เมนูของผู้ใช้ แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดผู้ใช้ (จำนวนเมนู กลุ่ม เมนูกลุ่มที่ยังไม่ได้รับ) + ตัวกรอง
//   ขวา: ตารางสิทธิ์ตามเมนู เปิดมาเป็นโหมดดู → แก้ไขสิทธิ์ / คัดลอกจากผู้ใช้หรือกลุ่ม / รับสิทธิ์จากกลุ่ม / ลบสิทธิ์ทั้งหมด
//   สิทธิ์ที่มีผลจริงคือสิทธิ์รายคน (sa_user_menu) — กลุ่มคัดลอกให้ตอนเพิ่มสมาชิก หรือกด "รับสิทธิ์จากกลุ่ม"
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_master_summary.dart';
import '../models/sa_menu_permission.dart';
import '../models/sa_user.dart';
import '../services/sa_auth_service.dart';
import '../services/sa_language_provider.dart';
import '../services/sa_menu_service.dart';
import '../services/sa_user_menu_service.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import '../widgets/sa_doc_appbar_actions.dart';
import '../widgets/sa_perm_kit.dart';

class UserMenuScreen extends StatefulWidget {
  final VoidCallback? onExit;
  const UserMenuScreen({super.key, this.onExit});

  @override
  State<UserMenuScreen> createState() => _UserMenuScreenState();
}

class _UserMenuScreenState extends State<UserMenuScreen> with AutomaticKeepAliveClientMixin {
  final GlobalKey<SaUserPickListState> _listKey = GlobalKey();
  final GlobalKey<SaPermDetailState> _detailKey = GlobalKey();
  final _svc = UserMenuService();
  SaMenuIndex? _index;
  SaUserPermOverview _ov = const SaUserPermOverview();
  User? _selected;
  String? _error;
  bool _isEnglish = false;

  @override
  bool get wantKeepAlive => true;

  String get _currentUserType => AuthService().currentUser?.userType ?? 'guest';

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

  Future<void> _onTap(User u) async {
    if (_selected?.id == u.id) return;
    if (!await _confirmLeave()) return;
    setState(() => _selected = u);
  }

  Future<void> _close() async {
    if (!await _confirmLeave()) return;
    setState(() => _selected = null);
  }

  Future<Map<int, MenuPermission>> _groupPerms(User u) async {
    var out = <int, MenuPermission>{};
    for (final (id, _) in _ov.users[u.id]?.groups ?? const <(String, String)>[]) {
      out = saPermsMerge(out, saPermsFromMenus(await MenuService().fetchMenuByGroupId(id)));
    }
    return out;
  }

  Future<void> _pull(User u) async {
    final e = _isEnglish;
    final p = _ov.users[u.id];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Take permissions from groups' : 'รับสิทธิ์จากกลุ่ม'),
        content: Text(e
            ? 'Add the permissions of ${p?.groups.map((g) => g.$2).join(', ')} to ${u.userName}. Existing permissions are kept (nothing is removed).'
            : 'เพิ่มสิทธิ์ของกลุ่ม ${p?.groups.map((g) => g.$2).join(', ')} ให้ ${u.userName} สิทธิ์เดิมยังอยู่ครบ (ไม่มีการเอาสิทธิ์ออก)'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppL10n(e).cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(e ? 'Take permissions' : 'รับสิทธิ์')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final n = await _svc.pullGroups(u.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? '$n menu(s) updated from groups' : 'รับสิทธิ์จากกลุ่มแล้ว $n เมนู')));
      await _loadOverview();
      await _detailKey.currentState?.reload();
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
    final u = _selected;
    final p = u == null ? null : _ov.users[u.id];
    final ix = _index;
    return ImMasterShell(
      isEnglish: e,
      initialListWidth: 330,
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
      list: SaUserPickList(
        key: _listKey,
        currentUserType: _currentUserType,
        selectedId: u?.id,
        onTap: _onTap,
        chipsOf: (x, e) {
          final s = _ov.users[x.id];
          return [
            if ((s?.counts.menus ?? 0) == 0) ImKit.chip(e ? 'No permissions' : 'ไม่มีสิทธิ์', ImKit.redSoft, ImKit.red),
            if ((s?.groupMissing ?? 0) > 0) ImKit.chip(e ? 'Group not granted ${s!.groupMissing}' : 'กลุ่มยังไม่ได้รับ ${s!.groupMissing}', ImKit.goldSoft, ImKit.amber),
          ];
        },
        metaOf: (x, e) {
          final s = _ov.users[x.id];
          return [
            '${s?.counts.menus ?? 0} ${e ? 'menu(s)' : 'เมนู'}',
            if ((s?.groups ?? const []).isNotEmpty) '${e ? 'group' : 'กลุ่ม'} ${s!.groups.map((g) => g.$2).join(', ')}',
          ].join(' · ');
        },
        flags: [
          SaPickFlag('ไม่มีสิทธิ์เมนู', 'No menu permissions', (x) => (_ov.users[x.id]?.counts.menus ?? 0) == 0),
          SaPickFlag('เมนูกลุ่มที่ยังไม่ได้รับ', 'Group menus not granted', (x) => (_ov.users[x.id]?.groupMissing ?? 0) > 0),
        ],
      ),
      detail: _error != null
          ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
          : u == null || ix == null
              ? ImListToggle.placeholder(context, Icons.lock_person_outlined, e ? 'Select a user to see menu permissions' : 'เลือกผู้ใช้เพื่อดูสิทธิ์เมนู')
              : SaPermDetail(
                  key: _detailKey,
                  kind: SaPermKind.user,
                  subjectKey: '${u.id}',
                  code: u.userName,
                  title: '${u.firstName ?? ''} ${u.lastName ?? ''}'.trim().isEmpty ? u.userName : '${u.firstName ?? ''} ${u.lastName ?? ''}'.trim(),
                  index: ix,
                  load: () async => saPermsFromMenus(await MenuService().fetchMenuByUserId(u.id)),
                  loadGroupPerms: (p?.groups ?? const []).isEmpty ? null : () => _groupPerms(u),
                  save: (perms) => _svc.updateUserMenu(u.id, perms),
                  deleteAll: canDelete ? () => _svc.deleteUserMenu(u.id) : null,
                  canEdit: canEdit,
                  onClose: _close,
                  onSaved: _loadOverview,
                  extraActs: [
                    if (canEdit && (p?.groups ?? const []).isNotEmpty)
                      DocBarAction(e ? 'Take from groups' : 'รับสิทธิ์จากกลุ่ม', () => _pull(u), fg: ScreenTheme.of(context).ink),
                  ],
                  extraKpis: (c) => [
                    ImKpi(e ? 'Approve' : 'อนุมัติ', '${c.approve}',
                        e ? 'in ${p?.approverQueues ?? 0} approver queue(s)' : 'อยู่ในคิวผู้อนุมัติ ${p?.approverQueues ?? 0}',
                        warn: (p?.approverQueues ?? 0) > 0 && c.approve == 0),
                    ImKpi(
                      e ? 'Group menus not granted' : 'เมนูกลุ่มที่ยังไม่ได้รับ',
                      '${p?.groupMissing ?? 0}',
                      (p?.groups ?? const []).isEmpty ? (e ? 'not in any group' : 'ไม่อยู่ในกลุ่มใด') : '${e ? 'group' : 'กลุ่ม'} ${p!.groups.map((g) => g.$2).join(', ')}',
                      warn: (p?.groupMissing ?? 0) > 0,
                      onTap: canEdit && (p?.groupMissing ?? 0) > 0 ? () => _pull(u) : null,
                    ),
                  ],
                ),
    );
  }
}
