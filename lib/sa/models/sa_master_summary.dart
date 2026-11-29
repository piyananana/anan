// lib/sa/models/sa_master_summary.dart — ข้อมูลสรุปของหน้าจอ SA แบบ B (user 2026-11-29)
double _d(dynamic v) => v == null ? 0 : (v is num ? v.toDouble() : double.tryParse(v.toString()) ?? 0);
int _i(dynamic v) => v == null ? 0 : (v is num ? v.toInt() : int.tryParse(v.toString()) ?? 0);
DateTime? _ts(dynamic v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

/// อ่านข้อความผิดพลาดจาก backend ({message} หรือ {error})
String saErrorText(String body) {
  final m = RegExp(r'"(?:message|error)"\s*:\s*"((?:[^"\\]|\\.)*)"').firstMatch(body);
  return m?.group(1) ?? body;
}

// ─── ผู้ใช้ ──────────────────────────────────────────────────────────────────────
class SaUserUsage {
  final int id;
  final DateTime? lastLoginAt;
  final int login30d;
  final int branchCount;
  final String? defaultBranchCode;
  final int menuCount;
  final int docCount;
  final int groupCount;
  final DateTime? passwordChangedAt;
  const SaUserUsage({
    required this.id,
    this.lastLoginAt,
    required this.login30d,
    required this.branchCount,
    this.defaultBranchCode,
    required this.menuCount,
    required this.docCount,
    required this.groupCount,
    this.passwordChangedAt,
  });
  factory SaUserUsage.fromJson(Map<String, dynamic> j) => SaUserUsage(
        id: _i(j['id']),
        lastLoginAt: _ts(j['last_login_at']),
        login30d: _i(j['login_30d']),
        branchCount: _i(j['branch_count']),
        defaultBranchCode: j['default_branch_code'],
        menuCount: _i(j['menu_count']),
        docCount: _i(j['doc_count']),
        groupCount: _i(j['group_count']),
        passwordChangedAt: _ts(j['password_changed_at']),
      );
}

/// วันที่รหัสผ่านจะหมดอายุ (null = ไม่มีนโยบายหมดอายุ หรือไม่ทราบวันเปลี่ยน)
DateTime? saPasswordExpiry(DateTime? changedAt, int expiryDays) =>
    changedAt == null || expiryDays <= 0 ? null : changedAt.add(Duration(days: expiryDays));

class SaUserUsageSet {
  final int expiryDays;
  final int notifyDays;
  final Map<int, SaUserUsage> users;
  const SaUserUsageSet({required this.expiryDays, required this.notifyDays, required this.users});
  factory SaUserUsageSet.fromJson(Map<String, dynamic> j) => SaUserUsageSet(
        expiryDays: _i(j['password_expiry_days']),
        notifyDays: _i(j['password_notification_days']),
        users: {for (final u in (j['users'] as List? ?? const [])) _i(u['id']): SaUserUsage.fromJson(Map<String, dynamic>.from(u))},
      );
}

class SaApproverRole {
  final String? moduleCode;
  final String? docCategory;
  final String? docType;
  final int level;
  final double? approvalLimit;
  final double? paymentLimit;
  final bool isActive;
  final String? menuNameTh;
  final String? menuNameEn;
  const SaApproverRole(
      {this.moduleCode, this.docCategory, this.docType, required this.level, this.approvalLimit, this.paymentLimit, required this.isActive, this.menuNameTh, this.menuNameEn});
  factory SaApproverRole.fromJson(Map<String, dynamic> j) => SaApproverRole(
        moduleCode: j['module_code'],
        docCategory: j['doc_category'],
        docType: j['doc_type'],
        level: _i(j['approval_level']),
        approvalLimit: j['approval_limit'] == null ? null : _d(j['approval_limit']),
        paymentLimit: j['payment_limit'] == null ? null : _d(j['payment_limit']),
        isActive: j['is_active'] != false,
        menuNameTh: j['menu_name'],
        menuNameEn: j['menu_name_en'],
      );
  String menuName(bool e) => e && (menuNameEn ?? '').isNotEmpty ? menuNameEn! : (menuNameTh ?? docType ?? docCategory ?? moduleCode ?? '');
}

class SaLogin {
  final DateTime? loginAt;
  final DateTime? logoutAt;
  final int durationSeconds;
  final String? dbName;
  final String? ip;
  final String? host;
  final String? logoutType;
  const SaLogin({this.loginAt, this.logoutAt, required this.durationSeconds, this.dbName, this.ip, this.host, this.logoutType});
  factory SaLogin.fromJson(Map<String, dynamic> j) => SaLogin(
        loginAt: _ts(j['login_at']),
        logoutAt: _ts(j['logout_at']),
        durationSeconds: _i(j['duration_seconds']),
        dbName: j['db_name'],
        ip: j['ip_address'],
        host: j['hostname'],
        logoutType: j['logout_type'],
      );
}

class SaUserSummary {
  final List<String> groups;
  final int menuDirect;
  final int menuViaGroup;
  final Map<String, int> docsByModule;
  final int docTotal;
  final List<SaApproverRole> approvals;
  final List<String> salesperson;
  final List<SaLogin> logins;
  final int login30d;
  final DateTime? passwordChangedAt;
  final int expiryDays;
  const SaUserSummary({
    required this.groups,
    required this.menuDirect,
    required this.menuViaGroup,
    required this.docsByModule,
    required this.docTotal,
    required this.approvals,
    required this.salesperson,
    required this.logins,
    required this.login30d,
    this.passwordChangedAt,
    required this.expiryDays,
  });
  factory SaUserSummary.fromJson(Map<String, dynamic> j) => SaUserSummary(
        groups: [for (final g in (j['groups'] as List? ?? const [])) (g['name'] ?? '').toString()],
        menuDirect: _i(j['menu_direct']),
        menuViaGroup: _i(j['menu_via_group']),
        docsByModule: {for (final d in (j['docs'] as List? ?? const [])) (d['sys_module'] ?? '').toString(): _i(d['count'])},
        docTotal: _i(j['doc_total']),
        approvals: [for (final a in (j['approvals'] as List? ?? const [])) SaApproverRole.fromJson(Map<String, dynamic>.from(a))],
        salesperson: [for (final s in (j['salesperson'] as List? ?? const [])) '${s['salesperson_code']} ${s['salesperson_name_thai'] ?? ''}'.trim()],
        logins: [for (final l in (j['logins'] as List? ?? const [])) SaLogin.fromJson(Map<String, dynamic>.from(l))],
        login30d: _i(j['login_30d']),
        passwordChangedAt: _ts(j['password_changed_at']),
        expiryDays: _i(j['password_expiry_days']),
      );
}

// ─── กลุ่ม ───────────────────────────────────────────────────────────────────────
class SaGroupUsage {
  final String id;
  final int memberCount;
  final int menuCount;
  const SaGroupUsage({required this.id, required this.memberCount, required this.menuCount});
  factory SaGroupUsage.fromJson(Map<String, dynamic> j) => SaGroupUsage(id: j['id'].toString(), memberCount: _i(j['member_count']), menuCount: _i(j['menu_count']));
}

class SaGroupMember {
  final int id;
  final String userName;
  final String? firstName;
  final String? lastName;
  final String userType;
  final String status;
  final DateTime? lastLoginAt;
  const SaGroupMember({required this.id, required this.userName, this.firstName, this.lastName, required this.userType, required this.status, this.lastLoginAt});
  String get fullName => '${firstName ?? ''} ${lastName ?? ''}'.trim();
}

class SaGroupModuleMenus {
  final String moduleTh;
  final String? moduleEn;
  final int count;
  final String sampleTh;
  final String? sampleEn;
  const SaGroupModuleMenus({required this.moduleTh, this.moduleEn, required this.count, required this.sampleTh, this.sampleEn});
  String module(bool e) => e && (moduleEn ?? '').isNotEmpty ? moduleEn! : moduleTh;
  String sample(bool e) => e && (sampleEn ?? '').isNotEmpty ? sampleEn! : sampleTh;
}

class SaGroupSummary {
  final int subCount;
  final List<SaGroupMember> members;
  final int memberCountAll;
  final List<SaGroupModuleMenus> menus;
  final int menuCount;
  const SaGroupSummary({required this.subCount, required this.members, required this.memberCountAll, required this.menus, required this.menuCount});
  factory SaGroupSummary.fromJson(Map<String, dynamic> j) => SaGroupSummary(
        subCount: _i(j['sub_count']),
        members: [
          for (final m in (j['members'] as List? ?? const []))
            SaGroupMember(
              id: _i(m['id']),
              userName: m['user_name'] ?? '',
              firstName: m['first_name'],
              lastName: m['last_name'],
              userType: m['user_type'] ?? '',
              status: m['status'] ?? '',
              lastLoginAt: _ts(m['last_login_at']),
            ),
        ],
        memberCountAll: _i(j['member_count_all']),
        menus: [
          for (final m in (j['menus'] as List? ?? const []))
            SaGroupModuleMenus(moduleTh: m['module_th'] ?? '', moduleEn: m['module_en'], count: _i(m['count']), sampleTh: m['sample_th'] ?? '', sampleEn: m['sample_en']),
        ],
        menuCount: _i(j['menu_count']),
      );
}

// ─── ประเภทเอกสารและเลขที่ ─────────────────────────────────────────────────────────
class SaModDocUsage {
  final int id;
  final int docTotal;
  final int docYear;
  final int userCount;
  final int branchCount;
  const SaModDocUsage({required this.id, required this.docTotal, required this.docYear, required this.userCount, required this.branchCount});
  factory SaModDocUsage.fromJson(Map<String, dynamic> j) =>
      SaModDocUsage(id: _i(j['id']), docTotal: _i(j['doc_total']), docYear: _i(j['doc_year']), userCount: _i(j['user_count']), branchCount: _i(j['branch_count']));
}

class SaDocNoSample {
  final int n;
  final String docNo;
  final bool used;
  const SaDocNoSample(this.n, this.docNo, this.used);
}

class SaDocNoFormat {
  final String prefix;
  final String separator;
  final String suffixDate;
  final int runningLength;
  const SaDocNoFormat({required this.prefix, required this.separator, required this.suffixDate, required this.runningLength});
  static SaDocNoFormat? fromJson(dynamic j) => j == null
      ? null
      : SaDocNoFormat(prefix: j['prefix'] ?? '', separator: j['separator'] ?? '', suffixDate: j['suffix_date'] ?? '', runningLength: _i(j['running_length']));
}

class SaDocNoPreview {
  final String source; // company | branch
  final bool isAuto;
  final SaDocNoFormat? format;
  final int next;
  final List<SaDocNoSample> samples;
  final int nextFree;
  final String nextFreeDocNo;
  final bool collision;
  const SaDocNoPreview(
      {required this.source, required this.isAuto, this.format, required this.next, required this.samples, required this.nextFree, required this.nextFreeDocNo, required this.collision});
  static SaDocNoPreview? fromJson(dynamic j) => j == null
      ? null
      : SaDocNoPreview(
          source: j['source'] ?? 'company',
          isAuto: j['is_auto_numbering'] == true,
          format: SaDocNoFormat.fromJson(j['format']),
          next: _i(j['next_running_number']),
          samples: [for (final s in (j['samples'] as List? ?? const [])) SaDocNoSample(_i(s['n']), s['doc_no'] ?? '', s['used'] == true)],
          nextFree: _i(j['next_free']),
          nextFreeDocNo: j['next_free_doc_no'] ?? '',
          collision: j['collision'] == true,
        );
}

class SaModDocBranch {
  final int branchId;
  final String branchCode;
  final String branchNameThai;
  final String? branchNameEng;
  final bool isActive;
  final bool separate;
  final SaDocNoFormat? format;
  final int? next;
  final String? nextDocNo;
  final bool collision;
  final int? nextFree;
  const SaModDocBranch(
      {required this.branchId, required this.branchCode, required this.branchNameThai, this.branchNameEng, required this.isActive, required this.separate, this.format, this.next, this.nextDocNo, required this.collision, this.nextFree});
  factory SaModDocBranch.fromJson(Map<String, dynamic> j) => SaModDocBranch(
        branchId: _i(j['branch_id']),
        branchCode: j['branch_code'] ?? '',
        branchNameThai: j['branch_name_thai'] ?? '',
        branchNameEng: j['branch_name_eng'],
        isActive: j['is_active'] != false,
        separate: j['separate'] == true,
        format: SaDocNoFormat.fromJson(j['format']),
        next: j['next_running_number'] == null ? null : _i(j['next_running_number']),
        nextDocNo: j['next_doc_no'],
        collision: j['collision'] == true,
        nextFree: j['next_free'] == null ? null : _i(j['next_free']),
      );
  String name(bool e) => e && (branchNameEng ?? '').isNotEmpty ? branchNameEng! : branchNameThai;
}

class SaModDocSummary {
  final SaDocNoPreview? preview;
  final int docTotal;
  final int docYear;
  final List<SaModDocBranch> branches;
  final List<SaGroupMember> users;
  final List<(String, int)> refs;
  final int children;
  const SaModDocSummary({this.preview, required this.docTotal, required this.docYear, required this.branches, required this.users, required this.refs, required this.children});
  factory SaModDocSummary.fromJson(Map<String, dynamic> j) => SaModDocSummary(
        preview: SaDocNoPreview.fromJson(j['preview']),
        docTotal: _i(j['doc_total']),
        docYear: _i(j['doc_year']),
        branches: [for (final b in (j['branches'] as List? ?? const [])) SaModDocBranch.fromJson(Map<String, dynamic>.from(b))],
        users: [
          for (final u in (j['users'] as List? ?? const []))
            SaGroupMember(id: _i(u['id']), userName: u['user_name'] ?? '', firstName: u['first_name'], lastName: u['last_name'], userType: '', status: u['status'] ?? ''),
        ],
        refs: [for (final r in (j['refs'] as List? ?? const [])) ((r['label'] ?? '').toString(), _i(r['count']))],
        children: _i(j['children']),
      );
}

/// ภาพรวมเลขที่ของทุกสาขา (หน้าเลขที่เอกสารของสาขา)
class SaDocNoOverviewDoc {
  final int id;
  final String docCode;
  final String nameThai;
  final String? nameEng;
  final String sysModule;
  final String sysDocType;
  const SaDocNoOverviewDoc({required this.id, required this.docCode, required this.nameThai, this.nameEng, required this.sysModule, required this.sysDocType});
  String name(bool e) => e && (nameEng ?? '').isNotEmpty ? nameEng! : nameThai;
}

class SaDocNoOverviewRow {
  final int branchId;
  final int docId;
  final bool separate;
  final SaDocNoFormat? format;
  final int? next;
  final String? nextDocNo;
  final bool collision;
  final int? nextFree;
  const SaDocNoOverviewRow({required this.branchId, required this.docId, required this.separate, this.format, this.next, this.nextDocNo, required this.collision, this.nextFree});
}

class SaDocNoOverview {
  final List<SaDocNoOverviewDoc> docs;
  final List<SaModDocBranch> branches;
  final List<SaDocNoOverviewRow> rows;
  const SaDocNoOverview({required this.docs, required this.branches, required this.rows});
  factory SaDocNoOverview.fromJson(Map<String, dynamic> j) => SaDocNoOverview(
        docs: [
          for (final d in (j['docs'] as List? ?? const []))
            SaDocNoOverviewDoc(
                id: _i(d['id']), docCode: d['doc_code'] ?? '', nameThai: d['doc_name_thai'] ?? '', nameEng: d['doc_name_eng'], sysModule: d['sys_module'] ?? '', sysDocType: d['sys_doc_type'] ?? ''),
        ],
        branches: [
          for (final b in (j['branches'] as List? ?? const []))
            SaModDocBranch(
                branchId: _i(b['id']), branchCode: b['branch_code'] ?? '', branchNameThai: b['branch_name_thai'] ?? '', branchNameEng: b['branch_name_eng'], isActive: b['is_active'] != false, separate: false, collision: false),
        ],
        rows: [
          for (final r in (j['rows'] as List? ?? const []))
            SaDocNoOverviewRow(
              branchId: _i(r['branch_id']),
              docId: _i(r['doc_id']),
              separate: r['separate'] == true,
              format: SaDocNoFormat.fromJson(r['format']),
              next: r['next_running_number'] == null ? null : _i(r['next_running_number']),
              nextDocNo: r['next_doc_no'],
              collision: r['collision'] == true,
              nextFree: r['next_free'] == null ? null : _i(r['next_free']),
            ),
        ],
      );
}

// ─── สิทธิ์เมนู (ผู้ใช้/กลุ่ม) ───────────────────────────────────────────────────────
class SaPermCounts {
  final int menus, canCreate, canEdit, canDelete, canApprove;
  const SaPermCounts({this.menus = 0, this.canCreate = 0, this.canEdit = 0, this.canDelete = 0, this.canApprove = 0});
  factory SaPermCounts.fromJson(Map<String, dynamic> j) => SaPermCounts(
      menus: _i(j['menus']), canCreate: _i(j['can_create']), canEdit: _i(j['can_edit']), canDelete: _i(j['can_delete']), canApprove: _i(j['can_approve']));
}

class SaUserPerm {
  final SaPermCounts counts;
  final int approverQueues;
  final int groupMissing;
  final List<(String, String)> groups; // (id, name)
  const SaUserPerm({this.counts = const SaPermCounts(), this.approverQueues = 0, this.groupMissing = 0, this.groups = const []});
  factory SaUserPerm.fromJson(Map<String, dynamic> j) => SaUserPerm(
        counts: SaPermCounts.fromJson(j),
        approverQueues: _i(j['approver_queues']),
        groupMissing: _i(j['group_missing']),
        groups: [for (final g in (j['groups'] as List? ?? [])) ('${g['id']}', '${g['name'] ?? ''}')],
      );
}

class SaUserPermOverview {
  final int totalMenus;
  final Map<int, SaUserPerm> users;
  const SaUserPermOverview({this.totalMenus = 0, this.users = const {}});
  factory SaUserPermOverview.fromJson(Map<String, dynamic> j) => SaUserPermOverview(
        totalMenus: _i(j['total_menus']),
        users: {for (final u in (j['users'] as List? ?? [])) _i(u['id']): SaUserPerm.fromJson(u)},
      );
}

class SaGroupPerm {
  final SaPermCounts counts;
  final Map<int, int> memberMissing; // user_id → เมนูที่ยังไม่ได้รับ
  const SaGroupPerm({this.counts = const SaPermCounts(), this.memberMissing = const {}});
  int get membersBehind => memberMissing.values.where((n) => n > 0).length;
  factory SaGroupPerm.fromJson(Map<String, dynamic> j) => SaGroupPerm(
        counts: SaPermCounts.fromJson(j),
        memberMissing: {for (final m in (j['members'] as List? ?? [])) _i(m['user_id']): _i(m['missing'])},
      );
}
