// lib/sa/widgets/sa_user_master_detail_widget.dart — ผู้ใช้ แบบ B ของ IM (user 2026-11-29)
//   แถบหัว (ตั้งรหัสผ่านใหม่ / สำเนาสิทธิ์เป็นผู้ใช้ใหม่) + ตัวเลขสรุป (เข้าใช้ล่าสุด รหัสผ่านหมดอายุ สิทธิ์เมนู เอกสาร/ผู้อนุมัติ)
//   ส่วน: ข้อมูลผู้ใช้ / สาขาที่เข้าใช้ได้ (ตาราง บันทึกพร้อมฟอร์ม) / สิทธิ์และบทบาท / การเข้าใช้ 10 ครั้งล่าสุด
//   รหัสผ่านที่ตั้งให้ต้องผ่านนโยบายความปลอดภัยรหัสผ่าน (backend ตรวจ)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../cd/models/cd_branch.dart';
import '../../cd/services/cd_branch_service.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_anan_module.dart';
import '../models/sa_master_summary.dart';
import '../models/sa_user.dart';
import '../models/sa_user_branch.dart';
import '../services/sa_language_provider.dart';
import '../services/sa_user_branch_service.dart';
import '../services/sa_user_service.dart';
import 'sa_doc_appbar_actions.dart';

String saUserTypeLabel(String t, bool e) => switch (t) {
      'developer' => e ? 'Developer' : 'ผู้พัฒนาระบบ',
      'administrator' => e ? 'Administrator' : 'ผู้ดูแลระบบ',
      'user' => e ? 'User' : 'ผู้ใช้',
      'guest' => e ? 'Guest' : 'ผู้เยี่ยมชม',
      _ => t,
    };

String saDateTime(DateTime? d) => d == null ? '' : DateFormat('dd/MM/yyyy HH:mm').format(d);
String saDate(DateTime? d) => d == null ? '' : DateFormat('dd/MM/yyyy').format(d);

class UserMasterDetailWidget extends StatefulWidget {
  final Mode mode;
  final User? selected;
  final User? copyFrom;
  final SaUserUsageSet? usage;
  final String currentUserType;
  final Future<User> Function(User user, {int? copyFromUserId}) onSubmit;
  final VoidCallback onCancel;
  final bool isPlaceholder;
  final int requestSeq;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onCopy;
  final VoidCallback? onSaved;

  const UserMasterDetailWidget({
    super.key,
    required this.mode,
    this.selected,
    this.copyFrom,
    this.usage,
    required this.currentUserType,
    required this.onSubmit,
    required this.onCancel,
    this.isPlaceholder = false,
    this.requestSeq = 0,
    this.onEdit,
    this.onDelete,
    this.onCopy,
    this.onSaved,
  });

  @override
  State<UserMasterDetailWidget> createState() => UserMasterDetailWidgetState();
}

class UserMasterDetailWidgetState extends State<UserMasterDetailWidget> with ImMasterKit {
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _userName = TextEditingController();
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  String _status = 'active';
  String _type = 'user';
  bool _isSaving = false;
  bool _showPw = false;
  String _snapshot = '';

  List<UserBranch> _branches = [];
  String _branchSnap = '';
  bool _branchLoading = false;
  SaUserSummary? _summary;
  bool _summaryLoading = false;
  int? _loadedFor;

  bool get isDirty => !kitReadOnly && !widget.isPlaceholder && (_fingerprint() != _snapshot || _branchFp() != _branchSnap);
  bool get _isCopy => widget.mode == Mode.add && widget.copyFrom != null;
  List<String> get _types => User.allowedTypesFor(widget.currentUserType);

  @override
  void initState() {
    super.initState();
    _apply();
    _load();
  }

  @override
  void didUpdateWidget(covariant UserMasterDetailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected && widget.mode == oldWidget.mode && widget.requestSeq == oldWidget.requestSeq && widget.copyFrom == oldWidget.copyFrom) return;
    final same = widget.selected?.id != null && widget.selected?.id == oldWidget.selected?.id;
    _apply();
    if (!same) _loadedFor = null;
    _load(force: same && widget.mode != Mode.add);
    kScrollTop();
  }

  @override
  void dispose() {
    for (final c in [_userName, _first, _last, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final copy = _isCopy;
    final d = widget.mode == Mode.add ? widget.copyFrom : widget.selected;
    _userName.text = copy ? '' : (d?.userName ?? '');
    _first.text = copy ? '' : (d?.firstName ?? '');
    _last.text = copy ? '' : (d?.lastName ?? '');
    _email.text = copy ? '' : (d?.email ?? '');
    _password.clear();
    _showPw = false;
    _status = copy ? 'active' : (d?.status ?? 'active');
    final t = d?.userType ?? 'user';
    _type = _types.contains(t) ? t : (_types.contains('user') ? 'user' : _types.last);
    if (widget.mode == Mode.add) _branches = [];
    _snapshot = widget.mode == Mode.add ? '' : _fingerprint();
    _branchSnap = _branchFp();
  }

  Future<void> _load({bool force = false}) async {
    final id = widget.mode == Mode.add ? null : widget.selected?.id;
    if (id == null || id <= 0) {
      _summary = null;
      _loadedFor = null;
      return;
    }
    if (!force && _loadedFor == id) return;
    _loadedFor = id;
    setState(() {
      _branchLoading = true;
      _summaryLoading = true;
    });
    try {
      final b = await UserBranchService().fetchByUserId(id);
      if (mounted && _loadedFor == id) {
        setState(() => _branches = b);
        _branchSnap = _branchFp();
      }
    } catch (_) {}
    if (mounted) setState(() => _branchLoading = false);
    try {
      final s = await UserService().fetchSummary(id);
      if (mounted && _loadedFor == id) setState(() => _summary = s);
    } catch (_) {}
    if (mounted) setState(() => _summaryLoading = false);
  }

  User _build() => User(
        id: widget.mode == Mode.add ? 0 : (widget.selected?.id ?? 0),
        userName: _userName.text.trim(),
        firstName: _first.text.trim(),
        lastName: _last.text.trim(),
        email: _email.text.trim(),
        password: _password.text.isEmpty ? null : _password.text,
        status: _status,
        userType: _type,
      );

  String _fingerprint() => jsonEncode([_userName.text.trim(), _first.text.trim(), _last.text.trim(), _email.text.trim(), _status, _type, _password.text]);
  String _branchFp() => jsonEncode([for (final b in _branches) '${b.branchId}:${b.isDefault}']);

  Future<void> _submit() async {
    final e = _isEnglish;
    final isAdd = widget.mode == Mode.add;
    String? err;
    if (_userName.text.trim().isEmpty) {
      err = e ? 'Please enter the user name' : 'โปรดระบุชื่อผู้ใช้';
    } else if (isAdd && _password.text.isEmpty) {
      err = e ? 'Please enter a password' : 'โปรดระบุรหัสผ่าน';
    } else if (_email.text.trim().isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim())) {
      err = e ? 'Invalid email' : 'รูปแบบอีเมลไม่ถูกต้อง';
    }
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), backgroundColor: Colors.red));
      return;
    }
    setState(() => _isSaving = true);
    try {
      final saved = await widget.onSubmit(_build(), copyFromUserId: _isCopy ? widget.copyFrom!.id : null);
      // สาขาบันทึกพร้อมฟอร์ม (ผู้ใช้ใหม่จากสำเนา: backend คัดลอกสาขาให้แล้ว)
      if (!isAdd && _branchFp() != _branchSnap) {
        await UserBranchService().updateByUserId(saved.id, _branches);
      }
      widget.onSaved?.call();
    } catch (ex) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${e ? 'Save failed' : 'บันทึกไม่สำเร็จ'}: ${ex.toString().replaceFirst('Exception: ', '')}'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // ตั้งรหัสผ่านใหม่ (ผู้ดูแล) — บันทึกทันที
  Future<void> _resetPassword() async {
    final e = _isEnglish;
    final u = widget.selected;
    if (u == null) return;
    final p1 = TextEditingController();
    final p2 = TextEditingController();
    var show = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        InputDecoration dec(String l) => InputDecoration(
              labelText: l,
              isDense: true,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(icon: Icon(show ? Icons.visibility_off : Icons.visibility, size: 18), onPressed: () => setD(() => show = !show)),
            );
        return AlertDialog(
          title: Text(e ? 'Set a new password for ${u.userName}' : 'ตั้งรหัสผ่านใหม่ให้ ${u.userName}'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: p1, obscureText: !show, autofocus: true, decoration: dec(e ? 'New password' : 'รหัสผ่านใหม่')),
              const SizedBox(height: 10),
              TextField(controller: p2, obscureText: !show, decoration: dec(e ? 'Confirm password' : 'ยืนยันรหัสผ่าน')),
              const SizedBox(height: 8),
              Text(e ? 'Must meet the password security policy' : 'ต้องผ่านนโยบายความปลอดภัยรหัสผ่าน', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(
              onPressed: () {
                if (p1.text.isEmpty || p1.text != p2.text) {
                  ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(e ? 'Passwords do not match' : 'รหัสผ่านไม่ตรงกัน')));
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: Text(e ? 'Save' : 'บันทึก'),
            ),
          ],
        );
      }),
    );
    final pw = p1.text;
    p1.dispose();
    p2.dispose();
    if (ok != true || !mounted) return;
    try {
      await UserService().saveUser(User(
        id: u.id,
        userName: u.userName,
        firstName: u.firstName,
        lastName: u.lastName,
        email: u.email,
        password: pw,
        status: u.status,
        userType: u.userType,
      ));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Password changed' : 'ตั้งรหัสผ่านใหม่แล้ว')));
      _load(force: true);
      widget.onSaved?.call();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
  }

  Future<void> _addBranch() async {
    final e = _isEnglish;
    List<Branch> all;
    try {
      all = await BranchService().fetchRows();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
      return;
    }
    final taken = {for (final b in _branches) b.branchId};
    final avail = all.where((b) => b.isActive && b.id != null && !taken.contains(b.id)).toList()..sort((a, b) => a.branchCode.compareTo(b.branchCode));
    if (!mounted) return;
    final b = await showDialog<Branch>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(e ? 'Add branch' : 'เพิ่มสาขา'),
        children: [
          if (avail.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(e ? 'No more branches' : 'ไม่มีสาขาให้เพิ่มแล้ว')),
          for (final x in avail)
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, x), child: Text('${x.branchCode}  ${e && x.branchNameEng.isNotEmpty ? x.branchNameEng : x.branchNameThai}')),
        ],
      ),
    );
    if (b == null) return;
    setState(() => _branches.add(UserBranch(
        id: 0, userId: widget.selected?.id ?? 0, branchId: b.id!, branchCode: b.branchCode, branchNameThai: b.branchNameThai, isDefault: _branches.isEmpty)));
  }

  Future<void> _branchMenu(int i) async {
    final e = _isEnglish;
    final r = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!_branches[i].isDefault) ListTile(leading: const Icon(Icons.star_outline), title: Text(e ? 'Set as main branch' : 'ตั้งเป็นสาขาหลัก'), onTap: () => Navigator.pop(ctx, 'main')),
          ListTile(leading: const Icon(Icons.delete_outline, color: Colors.red), title: Text(e ? 'Remove' : 'เอาออก', style: const TextStyle(color: Colors.red)), onTap: () => Navigator.pop(ctx, 'remove')),
        ]),
      ),
    );
    if (r == 'main') {
      setState(() {
        for (var k = 0; k < _branches.length; k++) {
          _branches[k] = _branches[k].copyWith(isDefault: k == i);
        }
      });
    } else if (r == 'remove') {
      setState(() {
        final was = _branches.removeAt(i).isDefault;
        if (was && _branches.isNotEmpty) _branches[0] = _branches[0].copyWith(isDefault: true);
      });
    }
  }

  // ─── การ์ด ───────────────────────────────────────────────────────────────────
  Widget _mainCard() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final changed = widget.usage?.users[widget.selected?.id]?.passwordChangedAt;
    return kCard(
      title: e ? 'User details' : 'ข้อมูลผู้ใช้',
      trailing: kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Main' : 'ข้อมูลหลัก', ImKit.gDoc, [
          kRow([
            kTxt(e ? 'User name *' : 'ชื่อผู้ใช้ *', _userName, editable: isAdd),
            kDd<String>(e ? 'User type' : 'ประเภทผู้ใช้', _type, [for (final t in _types) DropdownMenuItem(value: t, child: Text(saUserTypeLabel(t, e)))],
                ro ? null : (v) => setState(() => _type = v ?? 'user'), auto: false),
          ]),
          kRow([kTxt(e ? 'First name' : 'ชื่อ', _first), kTxt(e ? 'Last name' : 'นามสกุล', _last)]),
          kTxt(e ? 'Email' : 'อีเมล', _email),
        ]),
        kGroup(2, e ? 'Status and password' : 'สถานะและรหัสผ่าน', ImKit.gMore, [
          kRow([
            kDd<String>(e ? 'Status' : 'สถานะ', _status,
                [DropdownMenuItem(value: 'active', child: Text(e ? 'Active' : 'ใช้งาน')), DropdownMenuItem(value: 'inactive', child: Text(e ? 'Inactive' : 'หยุดใช้'))],
                ro ? null : (v) => setState(() => _status = v ?? 'active'), auto: false),
            if (!ro)
              // เพิ่มผู้ใช้ = บังคับ / แก้ไข = เว้นว่างคือใช้รหัสเดิม (ผู้ดูแลรีเซ็ตให้ผู้ใช้ที่ลืมรหัสผ่าน)
              TextField(
                controller: _password,
                obscureText: !_showPw,
                style: const TextStyle(fontSize: ImKit.font),
                decoration: kDec(isAdd ? (e ? 'Password *' : 'รหัสผ่าน *') : (e ? 'New password' : 'รหัสผ่านใหม่'),
                    suffixIcon: IconButton(
                      icon: Icon(_showPw ? Icons.visibility_off : Icons.visibility, size: 18),
                      tooltip: _showPw ? (e ? 'Hide' : 'ซ่อน') : (e ? 'Show' : 'แสดง'),
                      onPressed: () => setState(() => _showPw = !_showPw),
                    )),
                onChanged: (_) => setState(() {}),
              )
            else
              InputDecorator(
                decoration: kDec(e ? 'Password last changed' : 'เปลี่ยนรหัสผ่านล่าสุด', editable: false),
                child: Text(changed == null ? '-' : saDate(changed), style: const TextStyle(fontSize: ImKit.font)),
              ),
          ]),
          kNote(isAdd
              ? (e ? 'The password must meet the password security policy' : 'รหัสผ่านต้องผ่านนโยบายความปลอดภัยรหัสผ่าน')
              : !ro
                  ? (e
                      ? 'Leave blank to keep the current password. A new password must meet the password security policy${changed == null ? '' : ' (last changed ${saDate(changed)})'}'
                      : 'เว้นว่างไว้เพื่อใช้รหัสผ่านเดิม รหัสผ่านใหม่ต้องผ่านนโยบายความปลอดภัยรหัสผ่าน${changed == null ? '' : ' (เปลี่ยนล่าสุด ${saDate(changed)})'}')
                  : (e ? 'To reset a forgotten password, press Edit or "Set new password" in the header' : 'รีเซ็ตรหัสผ่านที่ผู้ใช้ลืมได้จากปุ่ม "แก้ไข" หรือ "ตั้งรหัสผ่านใหม่" ที่แถบหัว')),
          if (_isCopy)
            kNote(e
                ? 'Branches, menu and document permissions and groups are copied from ${widget.copyFrom!.userName} on save'
                : 'บันทึกแล้วระบบคัดลอกสาขา สิทธิ์เมนู สิทธิ์ประเภทเอกสาร และกลุ่ม จาก ${widget.copyFrom!.userName} (ไม่รวมสิทธิ์อนุมัติ)',
                color: ImKit.blue),
        ]),
      ]),
    );
  }

  Widget _branchesCard() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    return kCard(
      title: e ? 'Branches (${_branches.length})' : 'สาขาที่เข้าใช้ได้ (${_branches.length})',
      count: ro ? (e ? 'One main branch' : 'มีสาขาหลัก 1 สาขา') : (e ? 'Tap a row to set main or remove · saved with the form' : 'กดที่แถวเพื่อตั้งสาขาหลักหรือเอาออก · บันทึกพร้อมฟอร์ม'),
      trailing: ro ? null : kGhost(e ? 'Branch' : 'สาขา', Icons.add, _addBranch),
      padding: EdgeInsets.zero,
      child: _branchLoading && _branches.isEmpty
          ? const Padding(padding: EdgeInsets.all(14), child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))))
          : kTable(
              [KCol(e ? 'Branch' : 'สาขา', 10), KCol(e ? 'Main' : 'สาขาหลัก', 3)],
              [
                for (final b in _branches) [kCell('${b.branchCode}  ${b.branchNameThai}'), b.isDefault ? ImKit.chip(e ? 'Main' : 'หลัก', ImKit.okSoft, ImKit.ok) : kCell('')],
              ],
              onTap: ro ? null : [for (var i = 0; i < _branches.length; i++) () => _branchMenu(i)],
              minWidth: 420,
              empty: e ? 'No branch assigned — the user cannot open branch documents' : 'ยังไม่ได้กำหนดสาขา — ผู้ใช้จะเปิดเอกสารตามสาขาไม่ได้',
            ),
    );
  }

  Widget _rolesCard() {
    final e = _isEnglish;
    final s = _summary;
    if (s == null) {
      return kCard(
          title: e ? 'Permissions and roles' : 'สิทธิ์และบทบาท',
          child: _summaryLoading ? const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))) : kNote(e ? 'Could not load' : 'โหลดข้อมูลไม่ได้'));
    }
    final money = NumberFormat('#,##0');
    Widget link(String th, String en, String target) => kGhost(e ? en : th, Icons.open_in_new, () => ImKit.openMenu(context, target, th, en, e));
    final rows = <List<Widget>>[
      [kCell(e ? 'Groups' : 'กลุ่ม'), kCell(s.groups.isEmpty ? (e ? 'none' : 'ไม่มี') : s.groups.join(' · ')), link('จัดกลุ่มผู้ใช้', 'Group users', 'GroupUserManagementScreen')],
      [
        kCell(e ? 'Menu permissions' : 'สิทธิ์เมนู'),
        kCell(s.menuViaGroup == 0
            ? (e ? '${s.menuDirect} menu(s)' : '${s.menuDirect} เมนู')
            : (e
                ? '${s.menuDirect} menu(s) · ${s.menuViaGroup} more in the user\'s groups not granted yet'
                : '${s.menuDirect} เมนู · กลุ่มของผู้ใช้มีอีก ${s.menuViaGroup} เมนูที่ผู้ใช้ยังไม่ได้รับ'),
            color: s.menuViaGroup == 0 ? null : ImKit.amber),
        link('สิทธิ์เมนูของผู้ใช้', 'User menus', 'UserMenuScreen'),
      ],
      [
        kCell(e ? 'Document types' : 'ประเภทเอกสาร'),
        kCell(s.docTotal == 0 ? (e ? 'none' : 'ไม่มี') : '${s.docTotal} (${s.docsByModule.entries.map((x) => '${saModuleName(x.key)} ${x.value}').join(' · ')})'),
        link('สิทธิ์ประเภทเอกสารของผู้ใช้', 'User documents', 'UserDocumentScreen'),
      ],
      [
        kCell(e ? 'Approver' : 'ผู้อนุมัติ'),
        Text(
            s.approvals.isEmpty
                ? (e ? 'none' : 'ไม่มี')
                : s.approvals
                    .take(6)
                    .map((a) => '${a.menuName(e)} ${e ? 'level' : 'ระดับ'} ${a.level}${a.approvalLimit != null && a.approvalLimit! > 0 ? ' (${money.format(a.approvalLimit)})' : ''}')
                    .join(' · ') + (s.approvals.length > 6 ? ' …' : ''),
            style: const TextStyle(fontSize: 12.5)),
        link('สิทธิ์การอนุมัติและลายเซ็น', 'Approvers', 'SaModuleApproverScreen'),
      ],
      [kCell(e ? 'Salesperson' : 'พนักงานขาย'), kCell(s.salesperson.isEmpty ? (e ? 'none' : 'ไม่มี') : s.salesperson.join(' · ')), link('พนักงานขาย', 'Salesperson', 'SalespersonScreen')],
    ];
    return kCard(
      title: e ? 'Permissions and roles' : 'สิทธิ์และบทบาท',
      count: e ? 'Read-only · edit on the permission screens' : 'อ่านอย่างเดียว · แก้ที่หน้าสิทธิ์',
      padding: EdgeInsets.zero,
      child: kTable([KCol(e ? 'Topic' : 'เรื่อง', 3), KCol(e ? 'Details' : 'รายละเอียด', 10), KCol('', 4)], rows, rowMinHeight: 44, minWidth: 700),
    );
  }

  String _logoutLabel(String? t, bool e) => switch (t) {
        'normal' || 'manual' || 'logout' => e ? 'Logged out' : 'ออกเอง',
        'timeout' => e ? 'Timed out' : 'หมดเวลา',
        'forced' || 'kicked' => e ? 'Forced' : 'ถูกให้ออก',
        null => '',
        _ => t,
      };

  Widget _loginsCard() {
    final e = _isEnglish;
    final s = _summary;
    final list = s?.logins ?? const <SaLogin>[];
    return kCard(
      title: e ? 'Latest 10 logins' : 'การเข้าใช้ 10 ครั้งล่าสุด',
      count: e ? 'Read-only' : 'อ่านอย่างเดียว',
      trailing: kGhost(e ? 'Audit log' : 'ตรวจสอบการเข้าใช้งาน', Icons.open_in_new, () => ImKit.openMenu(context, 'SaUserAuditLogScreen', 'ตรวจสอบการเข้าใช้งาน', 'User Audit Log', e)),
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Login' : 'เข้า', 4), KCol(e ? 'Logout' : 'ออก', 4), KCol(e ? 'Minutes' : 'นาที', 2, num: true), KCol(e ? 'Database' : 'ฐานข้อมูล', 3), KCol(e ? 'Host / IP' : 'เครื่อง / IP', 4), KCol(e ? 'How' : 'วิธีออก', 2)],
        [
          for (final l in list)
            [
              kCell(saDateTime(l.loginAt), mono: true),
              kCell(saDateTime(l.logoutAt), mono: true),
              kCell(l.durationSeconds == 0 ? '' : '${(l.durationSeconds / 60).round()}', mono: true),
              kCell(l.dbName ?? ''),
              kCell([l.host ?? '', l.ip ?? ''].where((x) => x.isNotEmpty).join(' · ')),
              kCell(_logoutLabel(l.logoutType, e)),
            ],
        ],
        minWidth: 760,
        empty: e ? 'No logins recorded' : 'ยังไม่มีประวัติการเข้าใช้',
      ),
    );
  }

  Widget _kpis() {
    final e = _isEnglish;
    final s = _summary;
    if (s == null) return kKpis(const [], loading: _summaryLoading);
    final exp = saPasswordExpiry(s.passwordChangedAt, s.expiryDays);
    final days = exp == null ? null : exp.difference(DateTime.now()).inDays;
    final last = s.logins.isEmpty ? null : s.logins.first.loginAt;
    return kKpis([
      ImKpi(e ? 'Last login' : 'เข้าใช้ล่าสุด', last == null ? '—' : saDate(last),
          last == null ? (e ? 'never' : 'ยังไม่เคย') : '${DateFormat('HH:mm').format(last)} · ${e ? '${s.login30d} in 30 days' : '${s.login30d} ครั้งใน 30 วัน'}'),
      ImKpi(
          e ? 'Password expires' : 'รหัสผ่านหมดอายุ',
          days == null ? '—' : (days < 0 ? (e ? 'expired' : 'หมดอายุแล้ว') : (e ? 'in $days days' : 'อีก $days วัน')),
          s.passwordChangedAt == null ? (e ? 'change date unknown' : 'ไม่ทราบวันเปลี่ยน') : '${e ? 'changed' : 'เปลี่ยนล่าสุด'} ${saDate(s.passwordChangedAt)}',
          warn: days != null && days <= (widget.usage?.notifyDays ?? 7)),
      ImKpi(e ? 'Menu permissions' : 'สิทธิ์เมนู', '${s.menuDirect}',
          s.menuViaGroup == 0 ? (e ? 'in effect' : 'ที่มีผลจริง') : (e ? '${s.menuViaGroup} group menu(s) not granted' : 'เมนูของกลุ่มที่ยังไม่ได้รับ ${s.menuViaGroup}'),
          warn: s.menuViaGroup > 0),
      ImKpi(e ? 'Document types / approver' : 'ประเภทเอกสาร / ผู้อนุมัติ', '${s.docTotal} / ${s.approvals.length}',
          s.approvals.isEmpty ? (e ? 'not an approver' : 'ไม่ได้เป็นผู้อนุมัติ') : (e ? 'approver in ${s.approvals.length} place(s)' : 'เป็นผู้อนุมัติ ${s.approvals.length} จุด')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    if (widget.isPlaceholder) {
      return kPlaceholder(Icons.person_outline, e ? 'Select a user on the left, or press "Add user"' : 'เลือกผู้ใช้จากรายการด้านซ้าย หรือกด "เพิ่มผู้ใช้"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final saved = !isAdd && (widget.selected?.id ?? 0) > 0;
    final full = '${_first.text} ${_last.text}'.trim();
    return kPage(
      header: kHeaderBar(
        code: isAdd ? null : widget.selected?.userName,
        title: isAdd ? (_isCopy ? (e ? 'New user (permissions of ${widget.copyFrom!.userName})' : 'ผู้ใช้ใหม่ (สิทธิ์จาก ${widget.copyFrom!.userName})') : (e ? 'New user' : 'ผู้ใช้ใหม่')) : (full.isEmpty ? _userName.text : full),
        badges: [
          if (!isAdd) ImKit.activeChip(_status == 'active', e),
          ImKit.chip(saUserTypeLabel(_type, e), ImKit.blueSoft, ImKit.blue),
          if (!ro) kEditingBadge(),
        ],
        busy: _isSaving,
        acts: kStdActs(
          saving: _isSaving,
          onEdit: widget.onEdit,
          onDelete: widget.onDelete,
          onClose: widget.onCancel,
          onCancel: widget.onCancel,
          onSave: _submit,
          extra: [
            if (ro && saved && widget.onEdit != null) DocBarAction(e ? 'Set new password' : 'ตั้งรหัสผ่านใหม่', _resetPassword, fg: kInk),
            if (widget.onCopy != null) DocBarAction(e ? 'Copy permissions as new user' : 'สำเนาสิทธิ์เป็นผู้ใช้ใหม่', widget.onCopy, fg: kInk),
          ],
        ),
      ),
      top: saved ? _kpis() : null,
      sections: [
        (0, e ? 'Main' : 'ข้อมูลหลัก', _mainCard()),
        if (!isAdd) (1, e ? 'Branches' : 'สาขา', _branchesCard()),
        if (saved) (2, e ? 'Permissions' : 'สิทธิ์', _rolesCard()),
        if (saved) (3, e ? 'Logins' : 'การเข้าใช้', _loginsCard()),
      ],
    );
  }
}

/// ชื่อย่อโมดูลจากรหัส sys_module ('11' → AR) — อ่านจากวงเล็บท้ายชื่อใน sysModules
String saModuleName(String code) {
  final n = sysModules[code];
  final m = n == null ? null : RegExp(r'\(([A-Z]+)\)\s*$').firstMatch(n);
  return m?.group(1) ?? (code.isEmpty ? '-' : code);
}
