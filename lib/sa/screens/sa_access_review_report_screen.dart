// lib/sa/screens/sa_access_review_report_screen.dart — รายงานทบทวนสิทธิ์ผู้ใช้ (User Access Review) สำหรับผู้ตรวจสอบระบบ
// user 2026-12-06 (project_user_access_review_report, mock https://claude.ai/artifact/PrAvvdChZNPEcKD2f82Hor) ตามที่แนะนำทั้ง 8 ข้อ:
//   หัวข้อ 8 แบบ: ทะเบียนผู้ใช้ / สิทธิ์รายผู้ใช้ / ผู้มีสิทธิ์ตามเมนู / สิทธิ์สูงและผู้อนุมัติ / การแบ่งแยกหน้าที่ (SoD)
//                 / สิทธิ์นอกบทบาทกลุ่ม / ประวัติการเปลี่ยนแปลงสิทธิ์ / ชุด PDF สำหรับผู้ตรวจสอบ (รวมทุกหัวข้อ + ช่องลงนาม)
//   ระดับที่เห็น (ข้อ 5 ตามที่ user ปรับ): developer เห็น developer+admin+user, administrator เห็น admin+user — backend กรองให้
//   กฎ SoD ตั้งเองได้ (sa_sod_rule) พร้อมการควบคุมชดเชยต่อกฎ · ไม่เข้าใช้เกิน N วัน ค่าเริ่มต้น 90
//   ข้อมูลทั้งหมดดึงครั้งเดียว (GET /api/sa/access_review) แล้วคำนวณข้อสังเกตที่หน้าจอ — ประวัติดึงแยกตามช่วงวันที่
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter, rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';
import '../../ar/widgets/ar_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../models/sa_company.dart';
import '../models/sa_menu.dart';
import '../services/sa_access_review_service.dart';
import '../services/sa_auth_service.dart';
import '../services/sa_company_service.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import '../widgets/sa_report_kit.dart';

enum _Sec { users, rights, byMenu, privileged, sod, outside, changes, pack }

const _secTh = {
  _Sec.users: 'ทะเบียนผู้ใช้',
  _Sec.rights: 'สิทธิ์รายผู้ใช้',
  _Sec.byMenu: 'ผู้มีสิทธิ์ตามเมนู',
  _Sec.privileged: 'สิทธิ์สูงและผู้อนุมัติ',
  _Sec.sod: 'การแบ่งแยกหน้าที่',
  _Sec.outside: 'สิทธิ์นอกบทบาทกลุ่ม',
  _Sec.changes: 'ประวัติการเปลี่ยนแปลงสิทธิ์',
  _Sec.pack: 'ชุดสำหรับผู้ตรวจสอบ (PDF)',
};
const _secEn = {
  _Sec.users: 'User register',
  _Sec.rights: 'Rights by user',
  _Sec.byMenu: 'Who can use each menu',
  _Sec.privileged: 'Privileged access & approvers',
  _Sec.sod: 'Segregation of duties',
  _Sec.outside: 'Rights outside the role group',
  _Sec.changes: 'Permission change history',
  _Sec.pack: 'Auditor pack (PDF)',
};
const _secFile = {
  _Sec.users: 'UserRegister',
  _Sec.rights: 'UserRights',
  _Sec.byMenu: 'MenuAccess',
  _Sec.privileged: 'PrivilegedAccess',
  _Sec.sod: 'SegregationOfDuties',
  _Sec.outside: 'RightsOutsideGroup',
  _Sec.changes: 'PermissionChanges',
  _Sec.pack: 'UserAccessReview',
};

// หน้าจอที่ใช้ตั้งผู้ใช้/สิทธิ์ — ผู้ที่เพิ่ม/แก้ไขได้ถือเป็นสิทธิ์สูง
const _permAdminTargets = {
  'UserScreen', 'UserMenuScreen', 'UserDocumentScreen', 'GroupManagementScreen', 'GroupMenuManagementScreen',
  'GroupUserManagementScreen', 'SaModuleApproverScreen', 'PasswordPolicyScreen',
};
const _flagKeys = ['v', 'c', 'e', 'd', 'a', 'p', 'x'];
const _actionKey = {'create': 'c', 'edit': 'e', 'delete': 'd', 'approve': 'a'};

/// ผลของหัวข้อหนึ่ง: คอลัมน์ + แถว + สรุป (ใช้ทั้งตารางบนจอ PDF และ Excel)
class _Out {
  final _Sec sec;
  final List<ArCol> cols;
  final List<ArRow> rows;
  final String summary;
  const _Out(this.sec, this.cols, this.rows, this.summary);
}

class SaAccessReviewReportScreen extends StatefulWidget {
  const SaAccessReviewReportScreen({super.key});
  @override
  State<SaAccessReviewReportScreen> createState() => _SaAccessReviewReportScreenState();
}

class _SaAccessReviewReportScreenState extends State<SaAccessReviewReportScreen> {
  final _svc = AccessReviewService();
  Company? _company;
  String _userName = '';
  bool _loading = true, _generating = false, _generated = false;
  String? _error;
  bool _isEnglish = false;
  int _version = 0;

  // เงื่อนไข
  _Sec _sec = _Sec.users;
  Set<String> _types = {};
  String _status = 'all';
  String? _groupId;
  String? _module;
  final _search = TextEditingController();
  final _dormant = TextEditingController(text: '90');
  bool _onlyFlagged = false;
  bool _showDocs = true, _showBranches = true, _showSource = true, _sign = true;
  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();

  // ข้อมูล
  Map<String, dynamic> _d = {};
  List<Map<String, dynamic>> _changes = [];
  DateTime? _logSince;
  bool _changesLoaded = false;
  String _runCond = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _dormant.dispose();
    super.dispose();
  }

  List<String> get _visibleTypes => [for (final t in (_d['visible_types'] as List? ?? const [])) '$t'];

  Future<void> _load() async {
    try {
      _userName = (await AuthService().getAuthHeader())['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      _d = await _svc.fetch();
      _types = _visibleTypes.toSet();
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      _d = await _svc.fetch();
      if (_sec == _Sec.changes || _sec == _Sec.pack) await _loadChanges();
      if (!mounted) return;
      setState(() {
        _generated = true;
        _runCond = _condText(_isEnglish);
        _version++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _loadChanges() async {
    final j = await _svc.fetchChanges(_from, _to);
    _changes = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    _logSince = _dt(j['log_since']);
    _changesLoaded = true;
  }

  void _pickSection(_Sec s) {
    setState(() {
      _sec = s;
      _version++;
    });
    if (_generated && (s == _Sec.changes || s == _Sec.pack) && !_changesLoaded) _generate();
  }

  // ─── ตัวช่วย ────────────────────────────────────────────────────────────────
  static DateTime? _dt(dynamic v) => v == null || '$v'.isEmpty ? null : DateTime.tryParse('$v')?.toLocal();
  static final _dmy = DateFormat('dd/MM/yyyy');
  static final _dmyhm = DateFormat('dd/MM/yyyy HH:mm');
  String _d1(DateTime? d) => d == null ? '-' : _dmy.format(d);
  int get _dormantDays => int.tryParse(_dormant.text.trim()) ?? 90;

  String _typeLabel(String t, bool e) => switch (t) {
        'developer' => e ? 'Developer' : 'ผู้พัฒนาระบบ',
        'administrator' => e ? 'Administrator' : 'ผู้ดูแลระบบ',
        _ => e ? 'User' : 'ผู้ใช้ทั่วไป',
      };
  String _statusLabel(String s, bool e) => s == 'active' ? (e ? 'Active' : 'ใช้งาน') : (e ? 'Suspended ($s)' : 'ระงับ ($s)');
  String _userLabel(Map u) => '${u['user_name']}  ${'${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.replaceAll(RegExp(r'\s+\.?$'), '').trim()}';
  String _flags(Map? f) => f == null ? '-' : [for (final k in _flagKeys) f[k] == true ? k.toUpperCase() : '-'].join(' ');

  List<Map<String, dynamic>> _list(String k) => [for (final x in (_d[k] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];

  Map<int, Map<String, dynamic>> get _menus => {for (final m in _list('menus')) (m['id'] as num).toInt(): m};
  String _menuName(Map? m, bool e) => m == null ? '-' : '${e ? m['name_en'] : m['name']}';
  String _menuCat(Map? m, bool e) => m == null ? '-' : '${(e ? m['cat_en'] : m['cat']) ?? '-'}';

  Map<int, Map<int, Map<String, dynamic>>> get _rightsByUser {
    final out = <int, Map<int, Map<String, dynamic>>>{};
    for (final r in _list('rights')) {
      (out[(r['user_id'] as num).toInt()] ??= {})[(r['menu_id'] as num).toInt()] = r;
    }
    return out;
  }

  Map<int, List<String>> get _userGroups {
    final out = <int, List<String>>{};
    for (final r in _list('group_users')) {
      (out[(r['user_id'] as num).toInt()] ??= []).add('${r['group_id']}');
    }
    return out;
  }

  Map<String, Map<String, dynamic>> get _groups => {for (final g in _list('groups')) '${g['id']}': g};

  Map<String, Map<int, Map<String, dynamic>>> get _groupMenus {
    final out = <String, Map<int, Map<String, dynamic>>>{};
    for (final r in _list('group_menus')) {
      (out['${r['group_id']}'] ??= {})[(r['menu_id'] as num).toInt()] = r;
    }
    return out;
  }

  /// สิทธิ์จากทุกกลุ่มของผู้ใช้ (OR)
  Map<int, Map<String, bool>> _groupRights(int uid, Map<int, List<String>> ug, Map<String, Map<int, Map<String, dynamic>>> gm) {
    final out = <int, Map<String, bool>>{};
    for (final g in ug[uid] ?? const <String>[]) {
      for (final en in (gm[g] ?? const <int, Map<String, dynamic>>{}).entries) {
        final o = out[en.key] ??= {for (final k in _flagKeys) k: false};
        for (final k in _flagKeys) {
          o[k] = o[k]! || en.value[k] == true;
        }
      }
    }
    return out;
  }

  /// ที่มาของสิทธิ์: group = อยู่ในสิทธิ์กลุ่มครบ, extra = กลุ่มมีเมนูนี้แต่สิทธิ์รายคนมากกว่า, user = กลุ่มไม่มีเมนูนี้
  String _source(Map r, Map<String, bool>? g) {
    if (g == null) return 'user';
    for (final k in _flagKeys) {
      if (r[k] == true && g[k] != true) return 'extra';
    }
    return 'group';
  }

  String _sourceLabel(String s, bool e) => switch (s) {
        'group' => e ? 'Group' : 'กลุ่ม',
        'extra' => e ? 'Group + personal' : 'กลุ่ม + รายคน',
        _ => e ? 'Personal' : 'รายคน',
      };

  bool _has(Map<int, Map<String, dynamic>>? rights, Map<int, Map<String, dynamic>> menus, String target, String actions) {
    if (rights == null) return false;
    final ks = [for (final a in actions.split(',')) _actionKey[a.trim()]].whereType<String>();
    for (final en in rights.entries) {
      if (menus[en.key]?['target_path'] != target) continue;
      if (ks.any((k) => en.value[k] == true)) return true;
    }
    return false;
  }

  /// ผู้ใช้ตามเงื่อนไข (ประเภท สถานะ กลุ่ม คำค้น)
  List<Map<String, dynamic>> _filteredUsers(Map<int, List<String>> ug) {
    final q = _search.text.trim().toLowerCase();
    return [
      for (final u in _list('users'))
        if (_types.contains('${u['user_type']}') &&
            (_status == 'all' || (_status == 'active') == (u['status'] == 'active')) &&
            (_groupId == null || (ug[(u['id'] as num).toInt()] ?? const []).contains(_groupId)) &&
            (q.isEmpty || '${u['user_name']} ${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.toLowerCase().contains(q)))
          u,
    ];
  }

  bool _menuInModule(Map? m) => _module == null || m?['cat'] == _module;

  // ─── ข้อสังเกตรายผู้ใช้ ─────────────────────────────────────────────────────────
  ({bool never, bool dormant, bool pwExpired, bool noGroup, bool privileged, int sod}) _flagsOf(
      Map u, Map<int, List<String>> ug, Map<int, Map<int, Map<String, dynamic>>> rights, Map<int, Map<String, dynamic>> menus) {
    final now = DateTime.now();
    final last = _dt(u['last_login']);
    final pol = _d['policy'] as Map?;
    final exp = (pol?['password_expiry_days'] as num?)?.toInt() ?? 0;
    final pw = _dt(u['password_last_changed_at']) ?? _dt(u['created_at']);
    final uid = (u['id'] as num).toInt();
    var sod = 0;
    for (final r in _list('sod_rules').where((r) => r['is_active'] != false)) {
      if (_has(rights[uid], menus, '${r['a_target']}', '${r['a_actions']}') && _has(rights[uid], menus, '${r['b_target']}', '${r['b_actions']}')) sod++;
    }
    return (
      never: last == null,
      dormant: last == null || now.difference(last).inDays > _dormantDays,
      pwExpired: exp > 0 && (pw == null || now.difference(pw).inDays > exp),
      noGroup: u['user_type'] != 'developer' && (ug[uid] ?? const []).isEmpty,
      privileged: u['user_type'] != 'user',
      sod: sod,
    );
  }

  String _flagText(({bool never, bool dormant, bool pwExpired, bool noGroup, bool privileged, int sod}) f, bool e) => [
        if (f.privileged) e ? 'Privileged' : 'สิทธิ์สูง',
        if (f.never) e ? 'Never logged in' : 'ไม่เคยเข้าใช้' else if (f.dormant) e ? 'No login > $_dormantDays days' : 'ไม่เข้าใช้เกิน $_dormantDays วัน',
        if (f.pwExpired) e ? 'Password expired' : 'รหัสผ่านเกินอายุ',
        if (f.noGroup) e ? 'No group' : 'ไม่มีกลุ่ม',
        if (f.sod > 0) e ? 'SoD conflict ${f.sod} rule(s)' : 'ขัด SoD ${f.sod} กฎ',
      ].join(', ');

  // ─── หัวข้อ 1: ทะเบียนผู้ใช้ ────────────────────────────────────────────────────
  _Out _users(bool e) {
    final ug = _userGroups, groups = _groups, rights = _rightsByUser, menus = _menus;
    final docs = <int, int>{};
    for (final r in _list('docs')) {
      docs[(r['user_id'] as num).toInt()] = (docs[(r['user_id'] as num).toInt()] ?? 0) + 1;
    }
    final br = <int, List<String>>{};
    for (final b in _list('branches')) {
      (br[(b['user_id'] as num).toInt()] ??= []).add('${b['branch_code']}${b['is_default'] == true ? '*' : ''}');
    }
    final rows = <ArRow>[];
    var flagged = 0;
    final users = _filteredUsers(ug);
    for (final u in users) {
      final uid = (u['id'] as num).toInt();
      final f = _flagsOf(u, ug, rights, menus);
      final note = _flagText(f, e);
      final bad = f.never || f.dormant || f.pwExpired || f.noGroup || f.sod > 0;
      if (bad || f.privileged) flagged++;
      if (_onlyFlagged && note.isEmpty) continue;
      rows.add(ArRow(ArRowKind.detail, [
        _userLabel(u),
        _typeLabel('${u['user_type']}', e),
        _statusLabel('${u['status']}', e),
        [for (final g in ug[uid] ?? const <String>[]) '${groups[g]?['name'] ?? g}'].join(', '),
        (rights[uid] ?? const {}).length,
        docs[uid] ?? 0,
        if (_showBranches) (br[uid] ?? const []).join(', '),
        _d1(_dt(u['created_at'])),
        _d1(_dt(u['last_login'])),
        _d1(_dt(u['password_last_changed_at'])),
        note.isEmpty ? (e ? 'OK' : 'ปกติ') : note,
      ], color: bad ? ImKit.red : null));
    }
    return _Out(
        _Sec.users,
        [
          ArCol(e ? 'User' : 'ผู้ใช้', 8),
          ArCol(e ? 'Type' : 'ประเภท', 3.6),
          ArCol(e ? 'Status' : 'สถานะ', 2.6),
          ArCol(e ? 'Groups' : 'กลุ่ม', 5),
          ArCol(e ? 'Menus' : 'เมนู', 2, fmt: ArFmt.int, blankZero: false),
          ArCol(e ? 'Doc types' : 'ประเภทเอกสาร', 2.6, fmt: ArFmt.int, blankZero: false),
          if (_showBranches) ArCol(e ? 'Branches' : 'สาขา', 3),
          ArCol(e ? 'Created' : 'สร้างเมื่อ', 3.2),
          ArCol(e ? 'Last login' : 'เข้าใช้ล่าสุด', 3.2),
          ArCol(e ? 'Password changed' : 'เปลี่ยนรหัสผ่าน', 3.4),
          ArCol(e ? 'Observations' : 'ข้อสังเกต', 11),
        ],
        rows,
        e ? '${users.length} users · $flagged with observations · * = default branch' : 'ผู้ใช้ ${users.length} คน · มีข้อสังเกต $flagged คน · * = สาขาหลัก');
  }

  // ─── หัวข้อ 2: สิทธิ์รายผู้ใช้ ────────────────────────────────────────────────────
  _Out _rights(bool e) {
    final ug = _userGroups, groups = _groups, rights = _rightsByUser, menus = _menus, gm = _groupMenus;
    final docTypes = {for (final d in _list('doc_types')) (d['id'] as num).toInt(): d};
    final docs = <int, List<String>>{};
    for (final r in _list('docs')) {
      final d = docTypes[(r['doc_id'] as num).toInt()];
      if (d != null) (docs[(r['user_id'] as num).toInt()] ??= []).add('${d['doc_code']} ${e ? d['name_en'] : d['name']}');
    }
    final br = <int, List<String>>{};
    for (final b in _list('branches')) {
      (br[(b['user_id'] as num).toInt()] ??= []).add('${b['branch_code']}');
    }
    final rows = <ArRow>[];
    var lines = 0;
    final users = _filteredUsers(ug);
    for (final u in users) {
      final uid = (u['id'] as num).toInt();
      final g = _groupRights(uid, ug, gm);
      final list = (rights[uid] ?? const <int, Map<String, dynamic>>{}).entries.where((x) => _menuInModule(menus[x.key])).toList()
        ..sort((a, b) {
          final ma = menus[a.key], mb = menus[b.key];
          final c = _menuCat(ma, e).compareTo(_menuCat(mb, e));
          return c != 0 ? c : _menuName(ma, e).compareTo(_menuName(mb, e));
        });
      final gn = [for (final x in ug[uid] ?? const <String>[]) '${groups[x]?['name'] ?? x}'].join(', ');
      rows.add(ArRow(ArRowKind.group, [
        '${_userLabel(u)} · ${_typeLabel('${u['user_type']}', e)}${gn.isEmpty ? '' : ' · $gn'} · ${list.length} ${e ? 'menus' : 'เมนู'}'
            '${_showBranches ? ' · ${e ? 'Branches' : 'สาขา'}: ${(br[uid] ?? const []).isEmpty ? '-' : br[uid]!.join(', ')}' : ''}',
        '',
        '',
      ]));
      String? cat;
      for (final en in list) {
        final m = menus[en.key];
        final c = _menuCat(m, e);
        if (c != cat) {
          cat = c;
          rows.add(ArRow(ArRowKind.sub, [c, '', ''], indent: 1));
        }
        lines++;
        rows.add(ArRow(ArRowKind.detail, [_menuName(m, e), _flags(en.value), if (_showSource) _sourceLabel(_source(en.value, g[en.key]), e)], indent: 2));
      }
      if (_showDocs && (docs[uid] ?? const []).isNotEmpty) {
        rows.add(ArRow(ArRowKind.detail, ['${e ? 'Document types' : 'ประเภทเอกสาร'} (${docs[uid]!.length}): ${docs[uid]!.join(', ')}', '', ''], indent: 1, color: ImKit.gDoc));
      }
    }
    return _Out(
        _Sec.rights,
        [ArCol(e ? 'Menu' : 'เมนู', 18), ArCol(e ? 'Rights' : 'สิทธิ์', 6), if (_showSource) ArCol(e ? 'Granted by' : 'ได้จาก', 4.5)],
        rows,
        e
            ? '${users.length} users · $lines menu rights · V view C create E edit D delete A approve P print X export'
            : 'ผู้ใช้ ${users.length} คน · สิทธิ์ $lines รายการ · V ดู C เพิ่ม E แก้ไข D ลบ A อนุมัติ P พิมพ์ X ส่งออก');
  }

  // ─── หัวข้อ 3: ผู้มีสิทธิ์ตามเมนู ───────────────────────────────────────────────
  _Out _byMenu(bool e) {
    final ug = _userGroups, rights = _rightsByUser, menus = _menus;
    final users = {for (final u in _filteredUsers(ug)) (u['id'] as num).toInt(): u};
    final agg = <int, ({int v, int c, int ed, int d, int a, List<String> writers, List<String> approvers})>{};
    for (final uid in users.keys) {
      for (final en in (rights[uid] ?? const <int, Map<String, dynamic>>{}).entries) {
        if (!_menuInModule(menus[en.key])) continue;
        final r = en.value;
        final o = agg[en.key] ?? (v: 0, c: 0, ed: 0, d: 0, a: 0, writers: <String>[], approvers: <String>[]);
        final w = r['c'] == true || r['e'] == true || r['d'] == true;
        if (w) o.writers.add('${users[uid]!['user_name']}');
        if (r['a'] == true) o.approvers.add('${users[uid]!['user_name']}');
        agg[en.key] = (
          v: o.v + (r['v'] == true ? 1 : 0),
          c: o.c + (r['c'] == true ? 1 : 0),
          ed: o.ed + (r['e'] == true ? 1 : 0),
          d: o.d + (r['d'] == true ? 1 : 0),
          a: o.a + (r['a'] == true ? 1 : 0),
          writers: o.writers,
          approvers: o.approvers,
        );
      }
    }
    final ids = agg.keys.toList()
      ..sort((a, b) {
        final c = _menuCat(menus[a], e).compareTo(_menuCat(menus[b], e));
        return c != 0 ? c : _menuName(menus[a], e).compareTo(_menuName(menus[b], e));
      });
    final rows = <ArRow>[];
    String? cat;
    for (final id in ids) {
      final m = menus[id];
      if (_menuCat(m, e) != cat) {
        cat = _menuCat(m, e);
        rows.add(ArRow(ArRowKind.group, [cat, '', '', '', '', '', '', '']));
      }
      final x = agg[id]!;
      if (_onlyFlagged && x.writers.isEmpty && x.approvers.isEmpty) continue;
      rows.add(ArRow(ArRowKind.detail, [
        _menuName(m, e), x.v, x.c, x.ed, x.d, x.a,
        x.writers.join(', '),
        x.approvers.join(', '),
      ], indent: 1));
    }
    return _Out(
        _Sec.byMenu,
        [
          ArCol(e ? 'Menu' : 'เมนู', 11),
          ArCol(e ? 'View' : 'ดู', 1.8, fmt: ArFmt.int),
          ArCol(e ? 'Create' : 'เพิ่ม', 1.8, fmt: ArFmt.int),
          ArCol(e ? 'Edit' : 'แก้ไข', 1.8, fmt: ArFmt.int),
          ArCol(e ? 'Delete' : 'ลบ', 1.8, fmt: ArFmt.int),
          ArCol(e ? 'Approve' : 'อนุมัติ', 1.8, fmt: ArFmt.int),
          ArCol(e ? 'Users who can create/edit/delete' : 'ผู้ที่เพิ่ม/แก้ไข/ลบได้', 16),
          ArCol(e ? 'Approvers' : 'ผู้อนุมัติได้', 7),
        ],
        rows,
        e ? '${ids.length} menus · ${users.length} users' : '${ids.length} เมนู · ผู้ใช้ ${users.length} คน');
  }

  // ─── หัวข้อ 4: สิทธิ์สูงและผู้อนุมัติ ─────────────────────────────────────────────
  _Out _privileged(bool e) {
    final ug = _userGroups, groups = _groups, rights = _rightsByUser, menus = _menus;
    final users = _filteredUsers(ug);
    final rows = <ArRow>[];
    void band(String t) => rows.add(ArRow(ArRowKind.group, [t, '', '', '']));
    var n = 0;
    final top = users.where((u) => u['user_type'] != 'user').toList();
    if (top.isNotEmpty) {
      band(e ? 'Developer / administrator accounts' : 'บัญชีผู้พัฒนาระบบ / ผู้ดูแลระบบ');
      for (final u in top) {
        n++;
        final f = _flagsOf(u, ug, rights, menus);
        final uid = (u['id'] as num).toInt();
        rows.add(ArRow(ArRowKind.detail, [
          _userLabel(u),
          _typeLabel('${u['user_type']}', e),
          u['user_type'] == 'developer'
              ? (e ? 'Bypasses permission checks; sees system development menus' : 'ข้ามการตรวจสิทธิ์ทั้งหมด เห็นเมนูงานพัฒนาระบบ')
              : (e ? 'Manages users, groups and rights; ${(rights[uid] ?? const {}).length} menus' : 'ตั้งผู้ใช้ กลุ่ม และสิทธิ์ได้ · ${(rights[uid] ?? const {}).length} เมนู'),
          [
            if (u['user_type'] == 'developer') e ? 'Should be suspended in production' : 'ควรระงับในฐานข้อมูลใช้งานจริง',
            if (f.noGroup) e ? 'No group' : 'ไม่มีกลุ่ม',
            if (f.never) e ? 'Never logged in' : 'ไม่เคยเข้าใช้',
            if (f.pwExpired) e ? 'Password expired' : 'รหัสผ่านเกินอายุ',
          ].join(', '),
        ], indent: 1, color: f.noGroup || f.pwExpired ? ImKit.red : null));
      }
    }
    final permAdmins = [
      for (final u in users.where((u) => u['user_type'] == 'user'))
        (u, [
          for (final en in (rights[(u['id'] as num).toInt()] ?? const <int, Map<String, dynamic>>{}).entries)
            if (_permAdminTargets.contains(menus[en.key]?['target_path']) && (en.value['c'] == true || en.value['e'] == true || en.value['d'] == true)) _menuName(menus[en.key], e),
        ]),
    ].where((x) => x.$2.isNotEmpty).toList();
    if (permAdmins.isNotEmpty) {
      band(e ? 'Regular users who can change users or rights' : 'ผู้ใช้ทั่วไปที่ตั้งผู้ใช้/สิทธิ์ได้');
      for (final (u, list) in permAdmins) {
        n++;
        rows.add(ArRow(ArRowKind.detail, [_userLabel(u), e ? 'Rights admin' : 'ตั้งสิทธิ์ได้', list.join(', '), e ? 'Review need' : 'ตรวจความจำเป็น'], indent: 1, color: ImKit.red));
      }
    }
    final closeGroups = {for (final g in groups.values.where((g) => g['can_close_period'] == true)) '${g['id']}': '${g['name']}'};
    final closers = [
      for (final u in users)
        (u, [for (final g in ug[(u['id'] as num).toInt()] ?? const <String>[]) if (closeGroups.containsKey(g)) closeGroups[g]!]),
    ].where((x) => x.$2.isNotEmpty).toList();
    if (closers.isNotEmpty) {
      band(e ? 'Approve accounting period close' : 'อนุมัติปิดงวดบัญชี');
      for (final (u, list) in closers) {
        n++;
        rows.add(ArRow(ArRowKind.detail, [_userLabel(u), e ? 'Period close approver' : 'อนุมัติปิดงวด', '${e ? 'Group' : 'กลุ่ม'}: ${list.join(', ')}', ''], indent: 1));
      }
    }
    final approvers = [
      for (final u in users)
        (u, [
          for (final en in (rights[(u['id'] as num).toInt()] ?? const <int, Map<String, dynamic>>{}).entries)
            if (en.value['a'] == true) _menuName(menus[en.key], e),
        ]),
    ].where((x) => x.$2.isNotEmpty).toList();
    if (approvers.isNotEmpty) {
      band(e ? 'Document approve right' : 'สิทธิ์อนุมัติเอกสาร');
      for (final (u, list) in approvers) {
        n++;
        rows.add(ArRow(ArRowKind.detail, [_userLabel(u), e ? 'Approve' : 'อนุมัติ', '${list.length} ${e ? 'menus' : 'เมนู'}: ${list.take(6).join(', ')}${list.length > 6 ? ', ...' : ''}', ''], indent: 1));
      }
    }
    final chain = _list('approvers');
    if (chain.isNotEmpty) {
      band(e ? 'Approval chains' : 'สายอนุมัติเอกสาร');
      final nf = NumberFormat('#,##0.00');
      for (final a in chain) {
        final exists = a['user_exists'] == true;
        final lim = (num.tryParse('${a['approval_limit'] ?? 0}') ?? 0), pay = (num.tryParse('${a['payment_limit'] ?? 0}') ?? 0);
        final where = a['menu_name'] != null ? '${e ? a['menu_name_en'] : a['menu_name']}' : '${e ? 'Module' : 'โมดูล'} ${a['module_code'] ?? '-'}${a['doc_category'] != null ? ' / ${a['doc_category']}' : ''}';
        rows.add(ArRow(ArRowKind.detail, [
          exists ? '${a['user_name']}' : '(id ${a['approver_user_id']})',
          '${e ? 'Level' : 'ระดับ'} ${a['approval_level']}',
          '$where${a['doc_type'] != null ? ' · ${a['doc_type']}' : ''} · ${e ? 'limit' : 'วงเงิน'} ${lim == 0 ? (e ? 'unlimited' : 'ไม่จำกัด') : nf.format(lim)}'
              '${pay == 0 ? '' : ' · ${e ? 'payment limit' : 'วงเงินจ่าย'} ${nf.format(pay)}'}',
          exists ? '' : (e ? 'Approver user no longer exists' : 'ผู้อนุมัติไม่มีในระบบแล้ว'),
        ], indent: 1, color: exists ? null : ImKit.red));
      }
    }
    return _Out(
        _Sec.privileged,
        [ArCol(e ? 'User' : 'ผู้ใช้', 8), ArCol(e ? 'Privilege' : 'ประเภทสิทธิ์สูง', 5), ArCol(e ? 'Details' : 'รายละเอียด', 16), ArCol(e ? 'Observations' : 'ข้อสังเกต', 8)],
        rows,
        e ? '$n privileged entries · ${chain.length} approval chain rows' : 'สิทธิ์สูง $n รายการ · สายอนุมัติ ${chain.length} แถว');
  }

  // ─── หัวข้อ 5: การแบ่งแยกหน้าที่ ────────────────────────────────────────────────
  String _targetName(String t, bool e) {
    final m = _menus.values.where((m) => m['target_path'] == t).firstOrNull;
    return m == null ? t : _menuName(m, e);
  }

  String _actionsLabel(String a, bool e) => [
        for (final x in a.split(','))
          switch (x.trim()) {
            'create' => e ? 'create' : 'เพิ่ม',
            'edit' => e ? 'edit' : 'แก้ไข',
            'delete' => e ? 'delete' : 'ลบ',
            'approve' => e ? 'approve' : 'อนุมัติ',
            _ => x,
          },
      ].join('/');

  _Out _sod(bool e) {
    final ug = _userGroups, rights = _rightsByUser, menus = _menus;
    final users = _filteredUsers(ug);
    final rows = <ArRow>[];
    final topAll = <String>{};
    var conflictUsers = <String>{};
    final rules = _list('sod_rules');
    for (final r in rules) {
      final active = r['is_active'] != false;
      final hit = !active
          ? <Map<String, dynamic>>[]
          : [
              for (final u in users)
                if (_has(rights[(u['id'] as num).toInt()], menus, '${r['a_target']}', '${r['a_actions']}') &&
                    _has(rights[(u['id'] as num).toInt()], menus, '${r['b_target']}', '${r['b_actions']}'))
                  u,
            ];
      final reg = hit.where((u) => u['user_type'] == 'user').map((u) => '${u['user_name']}').toList();
      topAll.addAll(hit.where((u) => u['user_type'] != 'user').map((u) => '${u['user_name']}'));
      conflictUsers.addAll(reg);
      if (_onlyFlagged && reg.isEmpty) continue;
      rows.add(ArRow(ArRowKind.detail, [
        '${r['code']}${active ? '' : (e ? ' (off)' : ' (ปิด)')}',
        '${_targetName('${r['a_target']}', e)} (${_actionsLabel('${r['a_actions']}', e)})',
        '${_targetName('${r['b_target']}', e)} (${_actionsLabel('${r['b_actions']}', e)})',
        '${r['control_note'] ?? ''}',
        reg.length,
        reg.isEmpty ? '-' : reg.join(', '),
      ], color: reg.isNotEmpty && '${r['control_note'] ?? ''}'.trim().isEmpty ? ImKit.red : null));
    }
    if (topAll.isNotEmpty) {
      rows.add(ArRow(ArRowKind.sub, [
        e ? 'Developers/administrators (${topAll.length}) can do both sides of the rules above: ${topAll.join(', ')}' : 'ผู้พัฒนา/ผู้ดูแลระบบ ${topAll.length} คน ทำได้ทั้งสองงานของกฎข้างต้น: ${topAll.join(', ')}',
        '', '', '', '', '',
      ]));
    }
    return _Out(
        _Sec.sod,
        [
          ArCol(e ? 'Rule' : 'กฎ', 3),
          ArCol(e ? 'Duty A' : 'งาน ก', 9),
          ArCol(e ? 'Duty B' : 'งาน ข', 9),
          ArCol(e ? 'Compensating control' : 'การควบคุมชดเชย', 9),
          ArCol(e ? 'Users' : 'ผู้ใช้ทั่วไป', 2.4, fmt: ArFmt.int, blankZero: false),
          ArCol(e ? 'Conflicting users' : 'ผู้ใช้ที่ขัด', 12),
        ],
        rows,
        e
            ? '${rules.length} rules · ${conflictUsers.length} regular users in conflict · red = conflict without a compensating control'
            : '${rules.length} กฎ · ผู้ใช้ทั่วไปที่ขัด ${conflictUsers.length} คน · สีแดง = มีผู้ขัดแต่ยังไม่ระบุการควบคุมชดเชย');
  }

  // ─── หัวข้อ 6: สิทธิ์นอกบทบาทกลุ่ม ──────────────────────────────────────────────
  _Out _outside(bool e) {
    final ug = _userGroups, groups = _groups, rights = _rightsByUser, menus = _menus, gm = _groupMenus;
    final users = _filteredUsers(ug);
    final rows = <ArRow>[];
    var n = 0;
    for (final u in users) {
      final uid = (u['id'] as num).toInt();
      final g = _groupRights(uid, ug, gm);
      final extraMenus = <String>[], extraFlags = <String>[];
      for (final en in (rights[uid] ?? const <int, Map<String, dynamic>>{}).entries) {
        if (!_menuInModule(menus[en.key])) continue;
        final s = _source(en.value, g[en.key]);
        if (s == 'user') extraMenus.add(_menuName(menus[en.key], e));
        if (s == 'extra') extraFlags.add(_menuName(menus[en.key], e));
      }
      final has = extraMenus.isNotEmpty || extraFlags.isNotEmpty;
      if (has) n++;
      if (_onlyFlagged && !has) continue;
      final gn = [for (final x in ug[uid] ?? const <String>[]) '${groups[x]?['name'] ?? x}'].join(', ');
      final sample = [...extraMenus, ...extraFlags.map((x) => '$x (+)')];
      rows.add(ArRow(ArRowKind.detail, [
        _userLabel(u),
        gn.isEmpty ? (e ? '(no group)' : '(ไม่มีกลุ่ม)') : gn,
        g.length,
        extraMenus.length,
        extraFlags.length,
        '${sample.take(8).join(', ')}${sample.length > 8 ? ', ...' : ''}',
      ], color: gn.isEmpty ? ImKit.red : null));
    }
    return _Out(
        _Sec.outside,
        [
          ArCol(e ? 'User' : 'ผู้ใช้', 8),
          ArCol(e ? 'Groups' : 'กลุ่ม', 5),
          ArCol(e ? 'Group menus' : 'เมนูของกลุ่ม', 2.6, fmt: ArFmt.int, blankZero: false),
          ArCol(e ? 'Extra menus' : 'เมนูเพิ่มรายคน', 2.6, fmt: ArFmt.int, blankZero: false),
          ArCol(e ? 'Extra rights' : 'สิทธิ์เพิ่มในเมนูกลุ่ม', 2.8, fmt: ArFmt.int, blankZero: false),
          ArCol(e ? 'Examples ((+) = more rights than the group)' : 'ตัวอย่าง ((+) = สิทธิ์มากกว่ากลุ่ม)', 18),
        ],
        rows,
        e ? '$n of ${users.length} users have rights beyond their groups' : 'ผู้ใช้ $n จาก ${users.length} คน มีสิทธิ์เกินกลุ่ม');
  }

  // ─── หัวข้อ 7: ประวัติการเปลี่ยนแปลงสิทธิ์ ───────────────────────────────────────
  static const _fieldTh = {
    'user_type': 'ประเภทผู้ใช้', 'status': 'สถานะ', 'first_name': 'ชื่อ', 'last_name': 'นามสกุล', 'email': 'อีเมล', 'user_name': 'รหัสผู้ใช้',
    'password_changed': 'เปลี่ยนรหัสผ่าน', 'password_last_changed_at': 'วันเปลี่ยนรหัสผ่าน', 'name': 'ชื่อ', 'is_active': 'ใช้งาน',
    'can_close_period': 'อนุมัติปิดงวด', 'description': 'คำอธิบาย', 'approver_user_id': 'ผู้อนุมัติ', 'approval_level': 'ระดับ',
    'approval_limit': 'วงเงินอนุมัติ', 'payment_limit': 'วงเงินจ่าย', 'is_default': 'สาขาหลัก', 'control_note': 'การควบคุมชดเชย',
  };

  String _val(dynamic v, bool e) => v == null ? '-' : (v is bool ? (v ? (e ? 'yes' : 'ใช่') : (e ? 'no' : 'ไม่')) : '$v');

  /// รายการ / ก่อน / หลัง ของแถวประวัติ
  (String, String, String) _describe(Map l, bool e, Map<int, Map<String, dynamic>> menus, Map<int, Map<String, dynamic>> docTypes) {
    // ชื่อตารางตัด sa_ ออกก่อนเทียบ — สตริง 'sa_xxx' ในหน้าจอทำให้ตัวสร้าง permMap คิดว่าหน้านี้เรียก API นั้น (ได้สิทธิ์เขียนเกินจริง)
    final t = '${l['table_name']}'.replaceFirst('sa_', ''), act = '${l['action']}';
    final o = (l['old_data'] as Map?) ?? const {}, n = (l['new_data'] as Map?) ?? const {};
    final r = n.isNotEmpty ? n : o;
    String flagsOrNone(Map m) => m.isEmpty ? (e ? '(none)' : '(ไม่มี)') : _flags(m.map((k, v) => MapEntry(switch ('$k') {
          'can_view' => 'v', 'can_create' => 'c', 'can_edit' => 'e', 'can_delete' => 'd', 'can_approve' => 'a', 'can_print' => 'p', 'can_export' => 'x', _ => '$k',
        }, v)));
    String diff() {
      final keys = {...o.keys, ...n.keys}.where((k) => k != 'id' && '${o[k]}' != '${n[k]}').toList();
      return keys.map((k) => '${e ? k : (_fieldTh[k] ?? k)}').join(', ');
    }

    String side(Map m) {
      final keys = {...o.keys, ...n.keys}.where((k) => k != 'id' && '${o[k]}' != '${n[k]}').toList();
      return keys.map((k) => k == 'password_changed' ? '' : _val(m[k], e)).where((x) => x.isNotEmpty).join(', ');
    }

    final present = e ? 'granted' : 'มีสิทธิ์';
    switch (t) {
      case 'user_menu':
      case 'group_menu':
        final m = menus[(r['menu_id'] as num?)?.toInt() ?? -1];
        return ('${e ? 'Menu right' : 'สิทธิ์เมนู'}: ${m == null ? '#${r['menu_id']}' : _menuName(m, e)}', act == 'INSERT' ? flagsOrNone(const {}) : flagsOrNone(o), act == 'DELETE' ? flagsOrNone(const {}) : flagsOrNone(n));
      case 'group_user':
        return ('${e ? 'Group membership' : 'สมาชิกกลุ่ม'}: ${l['subject_group'] ?? r['group_id']}', act == 'INSERT' ? '-' : (e ? 'member' : 'เป็นสมาชิก'), act == 'DELETE' ? '-' : (e ? 'member' : 'เป็นสมาชิก'));
      case 'user_document':
        final d = docTypes[(r['doc_id'] as num?)?.toInt() ?? -1];
        return ('${e ? 'Document type' : 'ประเภทเอกสาร'}: ${d == null ? '#${r['doc_id']}' : '${d['doc_code']} ${e ? d['name_en'] : d['name']}'}', act == 'INSERT' ? '-' : present, act == 'DELETE' ? '-' : present);
      case 'user_branch':
        return ('${e ? 'Branch' : 'สาขา'}: ${l['branch_code'] ?? r['branch_id']}', act == 'INSERT' ? '-' : present, act == 'DELETE' ? '-' : present);
      case 'user':
        if (act != 'UPDATE') return (act == 'INSERT' ? (e ? 'User created' : 'สร้างผู้ใช้') : (e ? 'User deleted' : 'ลบผู้ใช้'), act == 'INSERT' ? '-' : _typeLabel('${o['user_type']}', e), act == 'DELETE' ? '-' : _typeLabel('${n['user_type']}', e));
        return ('${e ? 'User' : 'ผู้ใช้'}: ${diff()}', side(o), n['password_changed'] == true && side(n).isEmpty ? (e ? 'password changed' : 'เปลี่ยนรหัสผ่าน') : side(n));
      case 'group':
        if (act != 'UPDATE') return ('${act == 'INSERT' ? (e ? 'Group created' : 'สร้างกลุ่ม') : (e ? 'Group deleted' : 'ลบกลุ่ม')}: ${r['name']}', '-', '-');
        return ('${e ? 'Group' : 'กลุ่ม'} ${r['name']}: ${diff()}', side(o), side(n));
      case 'module_approver':
        if (act != 'UPDATE') return ('${e ? 'Approval chain' : 'สายอนุมัติ'} ${act == 'INSERT' ? (e ? 'added' : 'เพิ่ม') : (e ? 'removed' : 'ลบ')}: ${e ? 'level' : 'ระดับ'} ${r['approval_level']}', act == 'INSERT' ? '-' : 'user ${o['approver_user_id']}', act == 'DELETE' ? '-' : 'user ${n['approver_user_id']}');
        return ('${e ? 'Approval chain' : 'สายอนุมัติ'}: ${diff()}', side(o), side(n));
      case 'password_policy':
        return ('${e ? 'Password policy' : 'นโยบายรหัสผ่าน'}: ${diff()}', side(o), side(n));
      case 'sod_rule':
        if (act != 'UPDATE') return ('${e ? 'SoD rule' : 'กฎแบ่งแยกหน้าที่'} ${r['code']} ${act == 'INSERT' ? (e ? 'added' : 'เพิ่ม') : (e ? 'removed' : 'ลบ')}', '-', '-');
        return ('${e ? 'SoD rule' : 'กฎแบ่งแยกหน้าที่'} ${r['code']}: ${diff()}', side(o), side(n));
    }
    return (t, act, '');
  }

  _Out _changesOut(bool e) {
    final menus = _menus;
    final docTypes = {for (final d in _list('doc_types')) (d['id'] as num).toInt(): d};
    final ug = _userGroups;
    final shown = {for (final u in _filteredUsers(ug)) (u['id'] as num).toInt()};
    final rows = <ArRow>[];
    for (final l in _changes) {
      final uid = (l['user_id'] as num?)?.toInt();
      // แถวของผู้ใช้ที่ถูกกรองออก (ประเภท/สถานะ/กลุ่ม/คำค้น) ไม่แสดง — แถวที่ไม่ผูกผู้ใช้ (กลุ่ม นโยบาย กฎ) แสดงเสมอ
      if (uid != null && l['subject_user'] != null && !shown.contains(uid)) continue;
      final (item, before, after) = _describe(l, e, menus, docTypes);
      final by = l['changed_by_hidden'] == true
          ? (e ? '(higher-level user)' : '(ผู้ใช้ระดับสูงกว่า)')
          : l['changed_by'] == null
              ? (e ? 'Direct DB change (${l['db_user'] ?? ''})' : 'แก้ในฐานข้อมูลโดยตรง (${l['db_user'] ?? ''})')
              : '${l['changed_by_name'] ?? l['changed_by']}';
      final subject = l['subject_user'] != null
          ? '${l['subject_user']} ${l['subject_first'] ?? ''}'.trim()
          : l['subject_group'] != null
              ? '${e ? 'Group' : 'กลุ่ม'} ${l['subject_group']}'
              : (uid != null ? '(id $uid)' : '-');
      rows.add(ArRow(ArRowKind.detail, [_dmyhm.format(_dt(l['changed_at']) ?? DateTime(2000)), by, subject, item, before, after],
          color: l['changed_by'] == null ? ImKit.amber : null));
    }
    final since = _logSince == null ? (e ? 'no changes logged yet' : 'ยังไม่มีบันทึก') : _dmy.format(_logSince!);
    return _Out(
        _Sec.changes,
        [
          ArCol(e ? 'Date/time' : 'วันเวลา', 4),
          ArCol(e ? 'Changed by' : 'ผู้เปลี่ยน', 4.5),
          ArCol(e ? 'User / group' : 'ผู้ใช้/กลุ่ม', 5.5),
          ArCol(e ? 'Item' : 'รายการ', 11),
          ArCol(e ? 'Before' : 'ก่อน', 6.5),
          ArCol(e ? 'After' : 'หลัง', 6.5),
        ],
        rows,
        e ? '${rows.length} changes · logging since $since' : 'เปลี่ยนแปลง ${rows.length} รายการ · เริ่มบันทึก $since');
  }

  // ─── หัวข้อ 8: สรุปชุดผู้ตรวจสอบ + นโยบายรหัสผ่าน ─────────────────────────────────
  _Out _policy(bool e) {
    final p = (_d['policy'] as Map?) ?? const {};
    String yn(dynamic v) => v == true ? (e ? 'Yes' : 'ใช่') : (e ? 'No' : 'ไม่');
    final minLen = (p['min_length'] as num?)?.toInt() ?? 0;
    final weak = [p['require_uppercase'], p['require_lowercase'], p['require_digits'], p['require_special_chars']].where((x) => x == true).length < 3;
    final rows = <ArRow>[
      ArRow(ArRowKind.detail, [e ? 'Minimum length' : 'ความยาวขั้นต่ำ', '$minLen', minLen < 8 ? (e ? 'Below 8' : 'ต่ำกว่า 8') : ''], color: minLen < 8 ? ImKit.red : null),
      ArRow(ArRowKind.detail, [e ? 'Upper / lower case / digits / special' : 'ตัวพิมพ์ใหญ่ / เล็ก / ตัวเลข / อักขระพิเศษ',
        '${yn(p['require_uppercase'])} / ${yn(p['require_lowercase'])} / ${yn(p['require_digits'])} / ${yn(p['require_special_chars'])}',
        weak ? (e ? 'Weak complexity' : 'ความซับซ้อนต่ำ') : ''], color: weak ? ImKit.red : null),
      ArRow(ArRowKind.detail, [e ? 'Password history' : 'ห้ามใช้รหัสผ่านซ้ำย้อนหลัง', '${p['password_history_count'] ?? '-'}', '']),
      ArRow(ArRowKind.detail, [e ? 'Password expiry (days)' : 'อายุรหัสผ่าน (วัน)', '${p['password_expiry_days'] ?? '-'}', '']),
      ArRow(ArRowKind.detail, [e ? 'Force change on expiry' : 'บังคับเปลี่ยนเมื่อหมดอายุ', yn(p['force_password_change_on_expiry']), '']),
      ArRow(ArRowKind.detail, [e ? 'Session timeout (minutes)' : 'หมดเวลาเมื่อไม่ใช้งาน (นาที)', '${p['session_timeout_minutes'] ?? '-'}', '']),
      ArRow(ArRowKind.detail, [e ? 'Single session per user' : 'ล็อกอินได้ทีละเครื่อง', yn(p['single_session_mode']), '']),
    ];
    return _Out(_Sec.pack, [ArCol(e ? 'Password & session policy' : 'นโยบายรหัสผ่านและการเข้าใช้', 12), ArCol(e ? 'Setting' : 'ค่าที่ตั้ง', 10), ArCol(e ? 'Observations' : 'ข้อสังเกต', 8)], rows,
        e ? 'Password policy' : 'นโยบายรหัสผ่าน');
  }

  _Out _packSummary(bool e, Map<_Sec, _Out> outs, List<ImKpi> kpis) {
    String obs(_Sec s) => switch (s) {
          _Sec.users => kpis.skip(2).take(2).map((k) => '${k.label} ${k.value}').join(', '),
          _Sec.privileged => e
              ? '${outs[s]!.rows.where((r) => r.color == ImKit.red).length} rows need attention'
              : 'ต้องตรวจ ${outs[s]!.rows.where((r) => r.color == ImKit.red).length} แถว',
          _Sec.sod => outs[s]!.summary,
          _Sec.outside => outs[s]!.summary,
          _Sec.changes => outs[s]!.summary,
          _ => '',
        };
    final rows = <ArRow>[
      for (final s in [_Sec.users, _Sec.privileged, _Sec.sod, _Sec.outside, _Sec.changes, _Sec.rights])
        ArRow(ArRowKind.detail, [e ? _secEn[s]! : _secTh[s]!, outs[s]!.rows.where((r) => r.kind == ArRowKind.detail).length, obs(s)]),
      ArRow(ArRowKind.detail, [e ? 'Password & session policy' : 'นโยบายรหัสผ่านและการเข้าใช้', 7, outs[_Sec.pack]!.rows.where((r) => r.color == ImKit.red).map((r) => '${r.cells[2]}').join(', ')]),
    ];
    return _Out(_Sec.pack, [ArCol(e ? 'Section' : 'หัวข้อ', 9), ArCol(e ? 'Rows' : 'จำนวนแถว', 3, fmt: ArFmt.int, blankZero: false), ArCol(e ? 'Observations' : 'ข้อสังเกต', 20)], rows,
        e ? 'Auditor pack: summary, sections, rights appendix and sign-off' : 'ชุดผู้ตรวจสอบ: สรุป รายหัวข้อ ภาคผนวกสิทธิ์รายผู้ใช้ และช่องลงนาม');
  }

  // ─── KPI ────────────────────────────────────────────────────────────────────
  List<ImKpi> _kpis(bool e) {
    final ug = _userGroups, rights = _rightsByUser, menus = _menus;
    final users = _filteredUsers(ug);
    final fs = [for (final u in users) (u, _flagsOf(u, ug, rights, menus))];
    final active = users.where((u) => u['status'] == 'active').length;
    final dev = users.where((u) => u['user_type'] == 'developer').length, adm = users.where((u) => u['user_type'] == 'administrator').length;
    final dorm = fs.where((x) => x.$2.dormant).length, never = fs.where((x) => x.$2.never).length;
    final pw = fs.where((x) => x.$2.pwExpired).length;
    final sod = fs.where((x) => x.$1['user_type'] == 'user' && x.$2.sod > 0).length;
    final orphan = _list('approvers').where((a) => a['user_exists'] != true).length;
    final exp = ((_d['policy'] as Map?)?['password_expiry_days'] as num?)?.toInt() ?? 0;
    return [
      ImKpi(e ? 'Users' : 'ผู้ใช้ทั้งหมด', '${users.length}', e ? 'active $active · suspended ${users.length - active}' : 'ใช้งาน $active · ระงับ ${users.length - active}', onTap: () => _pickSection(_Sec.users)),
      ImKpi(e ? 'Privileged' : 'สิทธิ์สูง', '${dev + adm}', [if (_types.contains('administrator')) '${e ? 'admin' : 'ผู้ดูแล'} $adm', if (_types.contains('developer')) '${e ? 'developer' : 'ผู้พัฒนา'} $dev'].join(' · '),
          warn: dev + adm > 0, onTap: () => _pickSection(_Sec.privileged)),
      ImKpi(e ? 'No login > $_dormantDays days' : 'ไม่เข้าใช้เกิน $_dormantDays วัน', '$dorm', e ? 'never logged in $never' : 'ไม่เคยเข้าใช้ $never', warn: dorm > 0, onTap: () => _pickSection(_Sec.users)),
      ImKpi(e ? 'Password expired' : 'รหัสผ่านเกินอายุ', '$pw', exp > 0 ? (e ? 'policy $exp days' : 'นโยบาย $exp วัน') : (e ? 'no expiry policy' : 'ไม่ได้กำหนดอายุ'), warn: pw > 0, onTap: () => _pickSection(_Sec.users)),
      ImKpi(e ? 'SoD conflicts' : 'ขัดหลักแบ่งแยกหน้าที่', '$sod', e ? 'regular users' : 'ผู้ใช้ทั่วไป', warn: sod > 0, onTap: () => _pickSection(_Sec.sod)),
      ImKpi(e ? 'Approvers not found' : 'ผู้อนุมัติที่ไม่มีผู้ใช้', '$orphan', e ? 'in approval chains' : 'ในสายอนุมัติ', warn: orphan > 0, onTap: () => _pickSection(_Sec.privileged)),
    ];
  }

  _Out _build(_Sec s, bool e) => switch (s) {
        _Sec.users => _users(e),
        _Sec.rights => _rights(e),
        _Sec.byMenu => _byMenu(e),
        _Sec.privileged => _privileged(e),
        _Sec.sod => _sod(e),
        _Sec.outside => _outside(e),
        _Sec.changes => _changesOut(e),
        _Sec.pack => _policy(e),
      };

  // ─── PDF ───────────────────────────────────────────────────────────────────
  Future<Uint8List> _pdf(PdfPageFormat _, List<_Out> outs, {required bool e, required String condition, bool summaryFirst = false}) async {
    final doc = pw.Document();
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));
    final company = _company?.displayName(e) ?? '';
    final printedAt = reportPrintedAt();
    pw.Widget c(String s, {bool b = false, bool right = false, double pad = 0, PdfColor? color}) => pw.Padding(
        padding: pw.EdgeInsets.fromLTRB(3 + pad, 2, 3, 2),
        child: pw.Text(s, textAlign: right ? pw.TextAlign.right : pw.TextAlign.left, style: pw.TextStyle(fontSize: 10, fontWeight: b ? pw.FontWeight.bold : null, color: color)));
    pw.Widget sign() => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 36),
          child: pw.Row(children: [
            for (final l in e ? ['Prepared by', 'Reviewed by', 'Approved by'] : ['ผู้จัดทำ', 'ผู้ตรวจทาน', 'ผู้อนุมัติ'])
              pw.Expanded(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 18),
                  child: pw.Column(children: [
                    pw.Container(height: 0.6, color: PdfColors.grey800),
                    pw.SizedBox(height: 3),
                    pw.Text(l, style: const pw.TextStyle(fontSize: 11)),
                    pw.SizedBox(height: 14),
                    pw.Text(e ? 'Date ........................' : 'วันที่ ........................', style: const pw.TextStyle(fontSize: 10)),
                  ]),
                ),
              ),
          ]),
        );
    final base = dotMatrixPage(PdfPageFormat.a4.landscape);
    for (var k = 0; k < outs.length; k++) {
      final o = outs[k];
      final widths = {for (var i = 0; i < o.cols.length; i++) i: pw.FlexColumnWidth(o.cols[i].width)};
      final header = pw.Table(columnWidths: widths, border: pw.TableBorder.all(color: PdfColors.grey700, width: 0.5), children: [
        pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey300), children: [for (final col in o.cols) c(col.label, b: true, right: col.num)]),
      ]);
      final rows = <pw.TableRow>[
        for (final r in o.rows)
          pw.TableRow(
            decoration: r.kind == ArRowKind.group
                ? const pw.BoxDecoration(color: PdfColors.grey200)
                : const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 0.2, color: PdfColors.grey400))),
            children: [
              for (var i = 0; i < o.cols.length; i++)
                c(arFmt(i < r.cells.length ? r.cells[i] : null, o.cols[i]),
                    b: r.kind != ArRowKind.detail, right: o.cols[i].num, pad: i == 0 ? r.indent * 8.0 : 0, color: r.color == ImKit.red ? PdfColors.red800 : null),
            ],
          ),
      ];
      final title = summaryFirst && k == 0
          ? (e ? 'User Access Review' : 'รายงานทบทวนสิทธิ์ผู้ใช้')
          : (summaryFirst ? '${e ? 'User Access Review' : 'รายงานทบทวนสิทธิ์ผู้ใช้'} - ${e ? _secEn[o.sec]! : (o.sec == _Sec.pack ? (e ? 'Policy' : 'นโยบายรหัสผ่าน') : _secTh[o.sec]!)}' : (e ? _secEn[o.sec]! : _secTh[o.sec]!));
      final last = k == outs.length - 1;
      doc.addPage(pw.MultiPage(
        pageFormat: base,
        theme: pw.ThemeData.withFont(base: font, bold: bold),
        margin: const pw.EdgeInsets.all(20),
        header: (ctx) => reportPdfHeader(ctx,
            isEnglish: e, company: company, title: title, condition: condition, summary: o.summary, userName: _userName, printedAt: printedAt, tableHeader: header),
        footer: (ctx) => reportPdfFooter(ctx, isEnglish: e, title: title),
        build: (ctx) => [
          if (rows.isEmpty) pw.Text(e ? 'No data' : 'ไม่มีข้อมูล') else pw.Table(columnWidths: widths, children: rows),
          // ช่องลงนาม: ชุดผู้ตรวจ = หน้าสรุป, หัวข้อเดียว = ท้ายรายงาน
          if (_sign && ((summaryFirst && k == 0) || (!summaryFirst && last))) sign(),
        ],
      ));
    }
    return doc.save();
  }

  // ─── เงื่อนไข ─────────────────────────────────────────────────────────────────
  String _condText(bool e) {
    final groups = _groups;
    return [
      '${e ? 'Data as of' : 'ข้อมูล ณ'} ${_dmyhm.format(DateTime.now())}',
      _types.length == _visibleTypes.length ? (e ? 'All user types' : 'ทุกประเภทผู้ใช้') : _types.map((t) => _typeLabel(t, e)).join(', '),
      if (_status != 'all') _status == 'active' ? (e ? 'Active' : 'ใช้งาน') : (e ? 'Suspended' : 'ระงับ'),
      if (_groupId != null) '${e ? 'Group' : 'กลุ่ม'} ${groups[_groupId]?['name'] ?? ''}',
      if (_module != null) '${e ? 'Module' : 'โมดูล'} $_module',
      if (_search.text.trim().isNotEmpty) '"${_search.text.trim()}"',
      if (_sec == _Sec.changes || _sec == _Sec.pack) '${e ? 'Changes' : 'ประวัติ'} ${_dmy.format(_from)} - ${_dmy.format(_to)}',
    ].join('  |  ');
  }

  Map<String, dynamic> _presetNow() => {
        'sec': _sec.name, 'types': _types.toList(), 'status': _status, 'group': _groupId, 'module': _module, 'q': _search.text,
        'dormant': _dormant.text, 'only': _onlyFlagged, 'docs': _showDocs, 'br': _showBranches, 'src': _showSource, 'sign': _sign,
      };
  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _sec = _Sec.values.where((s) => s.name == p['sec']).firstOrNull ?? _sec;
      _types = {for (final t in (p['types'] as List? ?? const [])) if (_visibleTypes.contains('$t')) '$t'};
      if (_types.isEmpty) _types = _visibleTypes.toSet();
      _status = '${p['status'] ?? 'all'}';
      _groupId = p['group'] as String?;
      _module = p['module'] as String?;
      _search.text = '${p['q'] ?? ''}';
      _dormant.text = '${p['dormant'] ?? '90'}';
      _onlyFlagged = p['only'] == true;
      _showDocs = p['docs'] != false;
      _showBranches = p['br'] != false;
      _showSource = p['src'] != false;
      _sign = p['sign'] != false;
    });
    _generate();
  }

  void _touch(VoidCallback f) => setState(() {
        f();
        _version++;
        if (_generated) _runCond = _condText(_isEnglish);
      });

  static const _fs = TextStyle(fontSize: 12.5);

  List<Widget> _filters(bool e) {
    final th = ScreenTheme.of(context);
    final cats = <String>{for (final m in _list('menus')) if (m['cat'] != null) '${m['cat']}'}.toList()..sort();
    final catEn = {for (final m in _list('menus')) '${m['cat']}': '${m['cat_en'] ?? m['cat']}'};
    final groups = _list('groups');
    InputDecoration deco(String hint) => InputDecoration(
        isDense: true, hintText: hint, border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10));
    return [
      ReportFilterCard(no: 1, title: e ? 'Report section' : 'หัวข้อรายงาน', color: th.ink, children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final s in _Sec.values)
            InkWell(
              onTap: () => _pickSection(s),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                decoration: BoxDecoration(color: s == _sec ? th.bar : null, borderRadius: BorderRadius.circular(6)),
                child: Text(e ? _secEn[s]! : _secTh[s]!,
                    style: TextStyle(fontSize: 12.5, color: s == _sec ? Colors.white : null, fontWeight: s == _sec ? FontWeight.w600 : null)),
              ),
            ),
        ]),
      ]),
      ReportFilterCard(no: 2, title: e ? 'Conditions' : 'เงื่อนไข', color: ImKit.gDoc, children: [
        ReportLabel(e ? 'User type' : 'ประเภทผู้ใช้'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (final t in _visibleTypes)
            ReportChip(_typeLabel(t, e), _types.contains(t), () => _touch(() {
                  if (_types.contains(t)) {
                    if (_types.length > 1) _types.remove(t);
                  } else {
                    _types.add(t);
                  }
                })),
        ]),
        ReportLabel(e ? 'Status' : 'สถานะ'),
        ReportSeg<String>(
            options: [('all', e ? 'All' : 'ทั้งหมด'), ('active', e ? 'Active' : 'ใช้งาน'), ('inactive', e ? 'Suspended' : 'ระงับ')],
            value: _status,
            onChanged: (v) => _touch(() => _status = v)),
        ReportLabel(e ? 'Group' : 'กลุ่ม'),
        DropdownButtonFormField<String?>(
          value: _groupId,
          isExpanded: true,
          decoration: deco(''),
          items: [
            DropdownMenuItem(value: null, child: Text(e ? 'All groups' : 'ทุกกลุ่ม', style: _fs)),
            for (final g in groups) DropdownMenuItem(value: '${g['id']}', child: Text('${g['name']}', overflow: TextOverflow.ellipsis, style: _fs)),
          ],
          onChanged: (v) => _touch(() => _groupId = v),
        ),
        ReportLabel(e ? 'Module (menu rights)' : 'โมดูล (สิทธิ์เมนู)'),
        DropdownButtonFormField<String?>(
          value: _module,
          isExpanded: true,
          decoration: deco(''),
          items: [
            DropdownMenuItem(value: null, child: Text(e ? 'All modules' : 'ทุกโมดูล', style: _fs)),
            for (final c in cats) DropdownMenuItem(value: c, child: Text(e ? catEn[c]! : c, overflow: TextOverflow.ellipsis, style: _fs)),
          ],
          onChanged: (v) => _touch(() => _module = v),
        ),
        ReportLabel(e ? 'User code / name' : 'รหัส / ชื่อผู้ใช้'),
        TextField(controller: _search, decoration: deco(e ? 'All users' : 'ทุกผู้ใช้'), style: const TextStyle(fontSize: 12.5), onChanged: (_) => _touch(() {})),
        if (_sec == _Sec.changes || _sec == _Sec.pack) ...[
          ReportLabel(e ? 'Change history from - to' : 'ประวัติการเปลี่ยนแปลง ตั้งแต่ - ถึง'),
          Row(children: [
            Expanded(child: ArDateField('', _from, (d) => setState(() { _from = d ?? _from; _changesLoaded = false; }))),
            const SizedBox(width: 6),
            Expanded(child: ArDateField('', _to, (d) => setState(() { _to = d ?? _to; _changesLoaded = false; }))),
          ]),
        ],
      ]),
      ReportFilterCard(no: 3, title: e ? 'Observation criteria' : 'เกณฑ์ข้อสังเกต', color: ImKit.gFin, children: [
        ReportLabel(e ? 'No login for more than (days)' : 'ไม่เข้าใช้เกิน (วัน)'),
        TextField(
          controller: _dormant,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: deco('90'),
          style: const TextStyle(fontSize: 12.5),
          onChanged: (_) => _touch(() {}),
        ),
        ReportCheck(e ? 'Only rows with observations' : 'แสดงเฉพาะแถวที่มีข้อสังเกต', _onlyFlagged, (v) => _touch(() => _onlyFlagged = v)),
        Text(e ? 'Password age follows the password policy.' : 'อายุรหัสผ่านตามนโยบายรหัสผ่านของระบบ', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
      ]),
      ReportFilterCard(no: 4, title: e ? 'Details shown' : 'รายละเอียดที่แสดง', color: ImKit.gMore, children: [
        ReportCheck(e ? 'Document type rights' : 'สิทธิ์ประเภทเอกสาร', _showDocs, (v) => _touch(() => _showDocs = v)),
        ReportCheck(e ? 'Branches' : 'สาขาที่เข้าถึงได้', _showBranches, (v) => _touch(() => _showBranches = v)),
        ReportCheck(e ? 'Source of each right (group / personal)' : 'ที่มาของสิทธิ์ (กลุ่ม / รายคน)', _showSource, (v) => _touch(() => _showSource = v)),
        ReportCheck(e ? 'Sign-off block on PDF' : 'ช่องลงนามท้าย PDF', _sign, (v) => _touch(() => _sign = v)),
      ]),
      ReportFilterCard(no: 5, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gParty, children: [
        ReportPresetBar(reportKey: 'sa_access_review', current: _presetNow, onApply: _applyPreset),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'User Access Review' : 'รายงานทบทวนสิทธิ์ผู้ใช้'));
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
              : ReportShell(
                  title: '$title - ${e ? _secEn[_sec] : _secTh[_sec]}',
                  condition: _generated ? _runCond : '',
                  generating: _generating,
                  onGenerate: _generate,
                  filters: _filters(e),
                  body: !_generated
                      ? Center(child: Text(e ? 'Choose a section and conditions, then press Generate' : 'เลือกหัวข้อและเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _result(e, menu),
                ),
    );
  }

  Widget _result(bool e, Menu? menu) {
    final canPrint = menu?.canPrint ?? true, canExport = menu?.canExport ?? true;
    final kpis = _kpis(e);
    final secTitle = e ? _secEn[_sec]! : _secTh[_sec]!;
    if (_sec == _Sec.pack) {
      final outs = {for (final s in [_Sec.users, _Sec.privileged, _Sec.sod, _Sec.outside, _Sec.changes, _Sec.rights, _Sec.pack]) s: _build(s, e)};
      final sum = _packSummary(e, outs, kpis);
      return ArReportResult(
        key: ValueKey('ar_${_sec.name}'),
        kpis: kpis,
        cols: sum.cols,
        rows: sum.rows,
        title: secTitle,
        fileTh: 'รายงานทบทวนสิทธิ์ผู้ใช้',
        fileEn: _secFile[_sec]!,
        condition: _runCond,
        summary: sum.summary,
        company: _company,
        userName: _userName,
        isEnglish: e,
        version: _version,
        canPrint: canPrint,
        canExport: false,
        pdfBuilder: (f) => _pdf(f, [sum, outs[_Sec.users]!, outs[_Sec.privileged]!, outs[_Sec.sod]!, outs[_Sec.outside]!, outs[_Sec.pack]!, outs[_Sec.changes]!, outs[_Sec.rights]!],
            e: e, condition: _runCond, summaryFirst: true),
      );
    }
    final o = _build(_sec, e);
    return ArReportResult(
      key: ValueKey('ar_${_sec.name}'),
      kpis: kpis,
      cols: o.cols,
      rows: o.rows,
      title: secTitle,
      fileTh: 'รายงานทบทวนสิทธิ์_$secTitle',
      fileEn: _secFile[_sec]!,
      condition: _runCond,
      summary: o.summary,
      company: _company,
      userName: _userName,
      isEnglish: e,
      version: _version,
      canPrint: canPrint,
      canExport: canExport,
      emptyText: _sec == _Sec.changes ? (e ? 'No permission changes in this period' : 'ไม่มีการเปลี่ยนแปลงสิทธิ์ในช่วงนี้') : '',
      toolbar: _sec == _Sec.sod
          ? Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => _editRules(e, menu),
                icon: const Icon(Icons.rule, size: 16),
                label: Text(e ? 'Manage SoD rules & compensating controls' : 'จัดการกฎและการควบคุมชดเชย'),
              ),
            )
          : null,
      pdfBuilder: (f) => _pdf(f, [o], e: e, condition: _runCond),
    );
  }

  // ─── หน้าต่างจัดการกฎแบ่งแยกหน้าที่ ─────────────────────────────────────────────
  Future<void> _editRules(bool e, Menu? menu) async {
    final canC = menu?.canCreate ?? false, canE = menu?.canEdit ?? false, canD = menu?.canDelete ?? false;
    final targets = <String, String>{};
    for (final m in _list('menus')) {
      final t = '${m['target_path']}';
      targets.putIfAbsent(t, () => '${_menuCat(m, e)} > ${_menuName(m, e)}');
    }
    final sortedTargets = targets.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    var changed = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final rules = _list('sod_rules');
        Future<void> edit(Map<String, dynamic>? r) async {
          final saved = await _ruleForm(ctx, e, r, sortedTargets);
          if (saved != true) return;
          changed = true;
          _d = await _svc.fetch();
          setD(() {});
        }

        return AlertDialog(
          title: Text(e ? 'Segregation of duties rules' : 'กฎแบ่งแยกหน้าที่'),
          content: SizedBox(
            width: 760,
            child: rules.isEmpty
                ? Text(e ? 'No rules yet' : 'ยังไม่มีกฎ')
                : ListView(shrinkWrap: true, children: [
                    for (final r in rules)
                      ListTile(
                        dense: true,
                        title: Text('${r['code']}  ${e && '${r['name_en'] ?? ''}'.isNotEmpty ? r['name_en'] : r['name_th']}${r['is_active'] == false ? (e ? '  (off)' : '  (ปิด)') : ''}'),
                        subtitle: Text(
                            '${targets[r['a_target']] ?? r['a_target']} (${_actionsLabel('${r['a_actions']}', e)})  /  ${targets[r['b_target']] ?? r['b_target']} (${_actionsLabel('${r['b_actions']}', e)})'
                            '${'${r['control_note'] ?? ''}'.isEmpty ? '' : '\n${e ? 'Control' : 'การควบคุมชดเชย'}: ${r['control_note']}'}'),
                        trailing: Wrap(children: [
                          IconButton(tooltip: e ? 'Edit' : 'แก้ไข', icon: const Icon(Icons.edit, size: 18), onPressed: canE ? () => edit(r) : null),
                          IconButton(
                            tooltip: e ? 'Delete' : 'ลบ',
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: !canD
                                ? null
                                : () async {
                                    final ok = await showDialog<bool>(
                                      context: ctx,
                                      builder: (c2) => AlertDialog(
                                        title: Text(e ? 'Delete rule ${r['code']}?' : 'ลบกฎ ${r['code']}?'),
                                        actions: [
                                          TextButton(onPressed: () => Navigator.pop(c2, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
                                          FilledButton(onPressed: () => Navigator.pop(c2, true), child: Text(e ? 'Delete' : 'ลบ')),
                                        ],
                                      ),
                                    );
                                    if (ok != true) return;
                                    try {
                                      await _svc.deleteRule((r['id'] as num).toInt());
                                      changed = true;
                                      _d = await _svc.fetch();
                                      setD(() {});
                                    } catch (ex) {
                                      if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
                                    }
                                  },
                          ),
                        ]),
                      ),
                  ]),
          ),
          actions: [
            if (canC) TextButton.icon(onPressed: () => edit(null), icon: const Icon(Icons.add), label: Text(e ? 'Add rule' : 'เพิ่มกฎ')),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Close' : 'ปิด')),
          ],
        );
      }),
    );
    if (changed && mounted) setState(() => _version++);
  }

  Future<bool?> _ruleForm(BuildContext ctx, bool e, Map<String, dynamic>? r, List<MapEntry<String, String>> targets) {
    final code = TextEditingController(text: '${r?['code'] ?? ''}');
    final nameTh = TextEditingController(text: '${r?['name_th'] ?? ''}');
    final nameEn = TextEditingController(text: '${r?['name_en'] ?? ''}');
    final note = TextEditingController(text: '${r?['control_note'] ?? ''}');
    String? aT = r?['a_target'] as String?, bT = r?['b_target'] as String?;
    final aA = {...'${r?['a_actions'] ?? 'create'}'.split(',').where((x) => x.isNotEmpty)};
    final bA = {...'${r?['b_actions'] ?? 'create'}'.split(',').where((x) => x.isNotEmpty)};
    var active = r?['is_active'] != false;
    String? err;
    var busy = false;
    Widget side(String label, String? t, ValueChanged<String?> onT, Set<String> acts, StateSetter set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            value: targets.any((x) => x.key == t) ? t : null,
            isExpanded: true,
            decoration: InputDecoration(isDense: true, border: const OutlineInputBorder(), labelText: e ? 'Screen' : 'หน้าจอ'),
            items: [for (final x in targets) DropdownMenuItem(value: x.key, child: Text(x.value, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))],
            onChanged: (v) => set(() => onT(v)),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 6, children: [
            for (final a in _actionKey.keys)
              FilterChip(
                label: Text(_actionsLabel(a, e)),
                selected: acts.contains(a),
                onSelected: (v) => set(() => v ? acts.add(a) : acts.remove(a)),
              ),
          ]),
        ]);
    final res = showDialog<bool>(
      context: ctx,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        return AlertDialog(
          title: Text(r == null ? (e ? 'Add SoD rule' : 'เพิ่มกฎแบ่งแยกหน้าที่') : (e ? 'Edit SoD rule' : 'แก้ไขกฎแบ่งแยกหน้าที่')),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  SizedBox(width: 130, child: TextField(controller: code, decoration: InputDecoration(labelText: e ? 'Code' : 'รหัส', border: const OutlineInputBorder(), isDense: true))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: nameTh, decoration: const InputDecoration(labelText: 'ชื่อกฎ (ไทย)', border: OutlineInputBorder(), isDense: true))),
                ]),
                const SizedBox(height: 8),
                TextField(controller: nameEn, decoration: const InputDecoration(labelText: 'Rule name (English)', border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 12),
                side(e ? 'Duty A' : 'งาน ก', aT, (v) => aT = v, aA, set),
                const SizedBox(height: 12),
                side(e ? 'Duty B' : 'งาน ข', bT, (v) => bT = v, bA, set),
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  maxLines: 3,
                  decoration: InputDecoration(
                      labelText: e ? 'Compensating control' : 'การควบคุมชดเชย',
                      hintText: e ? 'e.g. Chief accountant reviews the payment report weekly' : 'เช่น หัวหน้าบัญชีตรวจรายงานการจ่ายชำระทุกสัปดาห์',
                      border: const OutlineInputBorder()),
                ),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(e ? 'Active' : 'ใช้งาน'), value: active, onChanged: (v) => set(() => active = v)),
                if (err != null) Text(err!, style: const TextStyle(color: ImKit.red)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      set(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        await _svc.saveRule({
                          if (r != null) 'id': r['id'],
                          'code': code.text.trim(),
                          'name_th': nameTh.text.trim(),
                          'name_en': nameEn.text.trim(),
                          'a_target': aT,
                          'a_actions': [for (final a in _actionKey.keys) if (aA.contains(a)) a].join(','),
                          'b_target': bT,
                          'b_actions': [for (final a in _actionKey.keys) if (bA.contains(a)) a].join(','),
                          'control_note': note.text.trim(),
                          'is_active': active,
                          'sort_order': r?['sort_order'] ?? (_list('sod_rules').length + 1) * 10,
                        });
                        if (c.mounted) Navigator.pop(c, true);
                      } catch (ex) {
                        set(() {
                          busy = false;
                          err = ex.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: Text(e ? 'Save' : 'บันทึก'),
            ),
          ],
        );
      }),
    );
    res.whenComplete(() {
      for (final x in [code, nameTh, nameEn, note]) {
        x.dispose();
      }
    });
    return res;
  }
}

