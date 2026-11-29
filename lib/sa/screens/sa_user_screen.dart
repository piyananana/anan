// lib/sa/screens/sa_user_screen.dart — ผู้ใช้ แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดผู้ใช้ (ประเภท เข้าใช้ล่าสุด สาขาหลัก รหัสผ่านใกล้หมดอายุ) + ตัวกรอง
//   ขวา: โหมดดู → แก้ไข / ตั้งรหัสผ่านใหม่ / สำเนาสิทธิ์เป็นผู้ใช้ใหม่ / ลบ ที่แถบหัว
//   เห็นและจัดการได้เฉพาะประเภทผู้ใช้ที่เท่ากับหรือต่ำกว่าผู้ใช้ที่ล็อกอินอยู่ (แบบเดิม)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_anan_module.dart';
import '../models/sa_master_summary.dart';
import '../models/sa_user.dart';
import '../services/sa_auth_service.dart';
import '../services/sa_language_provider.dart';
import '../services/sa_user_service.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_scope.dart';
import '../widgets/sa_doc_appbar_actions.dart';
import '../widgets/sa_user_master_detail_widget.dart';

class UserScreen extends StatefulWidget {
  const UserScreen({super.key});

  @override
  State<UserScreen> createState() => _UserScreenState();
}

class _UserScreenState extends State<UserScreen> with AutomaticKeepAliveClientMixin {
  final GlobalKey<_UserListState> _listKey = GlobalKey();
  final GlobalKey<UserMasterDetailWidgetState> _detailKey = GlobalKey();
  final _svc = UserService();
  Mode _mode = Mode.none;
  User? _selected;
  User? _copyFrom;
  int _requestSeq = 0;
  bool _isEnglish = false;

  String get _currentUserType => AuthService().currentUser?.userType ?? 'guest';

  @override
  bool get wantKeepAlive => true;

  Future<bool> _confirmLeave() async {
    final d = _detailKey.currentState;
    if (d != null && d.isDirty) return confirmDiscardChanges(context, _isEnglish);
    return true;
  }

  Future<void> _onAdd() async {
    if (!await _confirmLeave()) return;
    setState(() {
      _mode = Mode.add;
      _selected = null;
      _copyFrom = null;
      _requestSeq++;
    });
  }

  void _onCopy() {
    final s = _selected;
    if (s == null) return;
    setState(() {
      _mode = Mode.add;
      _selected = null;
      _copyFrom = s;
      _requestSeq++;
    });
  }

  void _onEdit() => setState(() {
        _mode = Mode.edit;
        _copyFrom = null;
        _requestSeq++;
      });

  Future<void> _onView(User u) async {
    if (_mode == Mode.view && _selected?.id == u.id) return;
    if (!await _confirmLeave()) return;
    _show(u);
  }

  void _show(User u) => setState(() {
        _mode = Mode.view;
        _selected = u;
        _copyFrom = null;
        _requestSeq++;
      });

  void _close() => setState(() {
        _mode = Mode.none;
        _selected = null;
        _copyFrom = null;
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

  User? _lastSaved;

  Future<User> _onSubmit(User u, {int? copyFromUserId}) async {
    final add = _mode == Mode.add;
    final saved = await _svc.saveUser(u, isNew: add, copyFromUserId: copyFromUserId);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(add ? (_isEnglish ? 'User added' : 'เพิ่มผู้ใช้สำเร็จ') : (_isEnglish ? 'Saved successfully' : 'บันทึกสำเร็จ'))));
    _lastSaved = saved;
    return saved;
  }

  // หลังบันทึก (รวมสาขา) หรือตั้งรหัสผ่านใหม่ — โหลดรายการใหม่แล้วแสดงผู้ใช้นั้น
  Future<void> _afterSave() async {
    final rows = await _listKey.currentState?.refresh();
    final target = _lastSaved ?? _selected;
    _lastSaved = null;
    if (target == null || !mounted) return;
    final fresh = rows?.where((r) => r.id == target.id).firstOrNull ?? target;
    _show(fresh);
  }

  Future<void> _onDelete() async {
    final u = _selected;
    if (u == null) return;
    final e = _isEnglish;
    final l = AppL10n(e);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.confirmDelete),
        content: Text(e
            ? 'Delete user "${u.userName}"? Their menu/document permissions and group memberships are removed too.'
            : 'ลบผู้ใช้ "${u.userName}" ? สิทธิ์เมนู สิทธิ์ประเภทเอกสาร และการเป็นสมาชิกกลุ่มของผู้ใช้นี้จะถูกลบด้วย'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.delete, style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _svc.deleteUserChecked(u.id);
      _listKey.currentState?.refresh();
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
    final canEdit = perm?.canEdit ?? true;
    final canDelete = perm?.canDelete ?? true;
    final view = _mode == Mode.view;
    final me = AuthService().currentUser?.id;
    return ImMasterShell(
      isEnglish: isEnglish,
      initialListWidth: 330,
      barActions: [
        if (canCreate) ImKit.barButton(context, isEnglish ? 'Add user' : 'เพิ่มผู้ใช้', Icons.add, _onAdd, primary: true),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: isEnglish ? 'Refresh' : 'รีเฟรชรายการ',
          onPressed: () async {
            if (!await _confirmLeave()) return;
            final rows = await _listKey.currentState?.refresh();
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
      list: _UserList(key: _listKey, currentUserType: _currentUserType, selectedId: _mode == Mode.view || _mode == Mode.edit ? _selected?.id : null, onTap: _onView, onLoaded: () => setState(() {})),
      detail: _mode == Mode.none
          ? UserMasterDetailWidget(
              key: _detailKey, mode: Mode.none, currentUserType: _currentUserType, onSubmit: _onSubmit, onCancel: _close, isPlaceholder: true, requestSeq: _requestSeq)
          : UserMasterDetailWidget(
              key: _detailKey,
              mode: _mode,
              selected: _mode == Mode.add ? null : _selected,
              copyFrom: _mode == Mode.add ? _copyFrom : null,
              usage: _listKey.currentState?.usage,
              currentUserType: _currentUserType,
              onSubmit: _onSubmit,
              onSaved: _afterSave,
              onCancel: view ? _close : _onCancel,
              onEdit: view && canEdit ? _onEdit : null,
              onDelete: view && canDelete && _selected?.id != me ? _onDelete : null,
              onCopy: view && canCreate ? _onCopy : null,
              requestSeq: _requestSeq,
            ),
    );
  }
}

class _UserList extends StatefulWidget {
  final String currentUserType;
  final int? selectedId;
  final ValueChanged<User> onTap;
  final VoidCallback onLoaded;
  const _UserList({super.key, required this.currentUserType, required this.selectedId, required this.onTap, required this.onLoaded});

  @override
  State<_UserList> createState() => _UserListState();
}

enum _UFlag { pwSoon, idle, noBranch, inactive }

class _UserListState extends State<_UserList> {
  final _search = TextEditingController();
  List<User> _rows = [];
  SaUserUsageSet? usage;
  String? _type;
  _UFlag? _flag;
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
    final svc = UserService();
    try {
      final allowed = User.allowedTypesFor(widget.currentUserType).toSet();
      out = (await svc.fetchUsers()).where((u) => allowed.contains(u.userType)).toList();
      if (mounted) setState(() => _rows = out!);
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

  int? _daysLeft(User u) {
    final s = usage;
    if (s == null) return null;
    final exp = saPasswordExpiry(s.users[u.id]?.passwordChangedAt, s.expiryDays);
    return exp?.difference(DateTime.now()).inDays;
  }

  bool _ok(User u, _UFlag? f) {
    final x = usage?.users[u.id];
    return switch (f) {
      null => true,
      _UFlag.pwSoon => (_daysLeft(u) ?? 9999) <= (usage?.notifyDays ?? 7),
      _UFlag.idle => x?.lastLoginAt == null || DateTime.now().difference(x!.lastLoginAt!).inDays > 30,
      _UFlag.noBranch => (x?.branchCount ?? 0) == 0,
      _UFlag.inactive => u.status != 'active',
    };
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final base = _rows
        .where((u) =>
            (q.isEmpty || u.userName.toLowerCase().contains(q) || '${u.firstName ?? ''} ${u.lastName ?? ''}'.toLowerCase().contains(q) || (u.email ?? '').toLowerCase().contains(q)) &&
            (_type == null || u.userType == _type))
        .toList();
    final shown = base.where((u) => _ok(u, _flag)).toList()..sort((a, b) => a.userName.compareTo(b.userName));
    int n(_UFlag f) => base.where((u) => _ok(u, f)).length;
    void flag(_UFlag f) => setState(() => _flag = _flag == f ? null : f);
    final types = User.allowedTypesFor(widget.currentUserType);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search user / name / email' : 'ค้นหา ผู้ใช้ / ชื่อ / อีเมล',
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
            options: [for (final t in types) (t, saUserTypeLabel(t, e))],
            allLabel: e ? 'All types' : 'ทุกประเภท',
            onChanged: (v) => setState(() => _type = v),
          ),
          ImMasterFilterChip(label: '${e ? 'Password expiring' : 'รหัสผ่านใกล้หมดอายุ'} ${n(_UFlag.pwSoon)}', on: _flag == _UFlag.pwSoon, onTap: () => flag(_UFlag.pwSoon)),
          ImMasterFilterChip(label: '${e ? 'No login 30 days' : 'ไม่ได้เข้าใช้ 30 วัน'} ${n(_UFlag.idle)}', on: _flag == _UFlag.idle, onTap: () => flag(_UFlag.idle)),
          ImMasterFilterChip(label: '${e ? 'No branch' : 'ไม่มีสาขา'} ${n(_UFlag.noBranch)}', on: _flag == _UFlag.noBranch, onTap: () => flag(_UFlag.noBranch)),
          ImMasterFilterChip(label: '${e ? 'Inactive' : 'หยุดใช้'} ${n(_UFlag.inactive)}', on: _flag == _UFlag.inactive, onTap: () => flag(_UFlag.inactive)),
        ],
      ),
      Expanded(
        child: _loading && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No users found' : 'ไม่พบผู้ใช้', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final u = shown[i];
                      final x = usage?.users[u.id];
                      final days = _daysLeft(u);
                      final full = '${u.firstName ?? ''} ${u.lastName ?? ''}'.trim();
                      final admin = u.userType == 'administrator' || u.userType == 'developer';
                      return ImMasterListCard(
                        code: u.userName,
                        chips: [
                          ImKit.chip(saUserTypeLabel(u.userType, e), admin ? const Color(0xFFEFE8FB) : ImKit.blueSoft, admin ? const Color(0xFF5B3B9A) : ImKit.blue),
                          if (days != null && days <= (usage?.notifyDays ?? 7))
                            ImKit.chip(days < 0 ? (e ? 'Password expired' : 'รหัสผ่านหมดอายุ') : (e ? 'Password in $days d' : 'รหัสผ่านหมดใน $days วัน'), ImKit.goldSoft, ImKit.amber),
                          if ((x?.branchCount ?? 0) == 0) ImKit.chip(e ? 'No branch' : 'ไม่มีสาขา', ImKit.redSoft, ImKit.red),
                          if (u.status != 'active') ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
                        ],
                        name: full.isEmpty ? u.userName : full,
                        meta: TextSpan(
                            text: [
                          x?.lastLoginAt == null ? (e ? 'never logged in' : 'ยังไม่เคยเข้าใช้') : '${e ? 'last login' : 'เข้าใช้ล่าสุด'} ${saDateTime(x!.lastLoginAt)}',
                          if (x?.defaultBranchCode != null) x!.defaultBranchCode!,
                        ].join(' · ')),
                        selected: widget.selectedId != null && widget.selectedId == u.id,
                        active: u.status == 'active',
                        onTap: () => widget.onTap(u),
                      );
                    },
                  ),
      ),
    ]);
  }
}
