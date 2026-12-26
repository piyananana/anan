import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';

/// ชุดค่าเริ่มต้นของระดับการควบคุม (มาจาก backend utils/apPaymentPolicy.js PRESETS)
class ApPaymentPolicyPreset {
  final double max;
  final bool self;
  final bool releaser;
  final bool bankApproval;
  final int holdDays;
  const ApPaymentPolicyPreset({this.max = 0, this.self = false, this.releaser = false, this.bankApproval = false, this.holdDays = 0});
}

/// ผู้ใช้ (ผู้ปล่อยจ่าย / ตัวเลือกผู้ปล่อยจ่าย)
class ApPolicyUser {
  final int id;
  final String userName;
  final String fullName;
  const ApPolicyUser(this.id, this.userName, this.fullName);
  String get label => fullName.trim().isEmpty ? userName : '$userName  $fullName';
  factory ApPolicyUser.fromJson(Map<String, dynamic> j) => ApPolicyUser(
        int.tryParse('${j['user_id'] ?? j['id']}') ?? 0,
        (j['user_name'] ?? '').toString(),
        (j['full_name'] ?? '').toString(),
      );
}

/// นโยบายการจ่ายชำระเจ้าหนี้ (ตาราง ap_payment_policy แถวเดียว — utils/apPaymentPolicy.js)
class ApPaymentPolicy {
  /// 'S' เล็ก / 'M' กลาง / 'L' ใหญ่
  final String controlLevel;

  /// ใบจ่ายชำระรายใบยอดจ่ายสุทธิไม่เกินค่านี้ Post ได้โดยไม่ต้องอนุมัติ (0 = ต้องอนุมัติทุกใบ)
  final double noApprovalMaxAmount;

  /// ผู้จัดทำอนุมัติเอกสารจ่ายของตัวเองได้
  final bool allowSelfApprove;

  /// เฟส 3: ส่งชำระ (ปล่อยจ่าย) ใบขออนุมัติจ่ายได้เฉพาะผู้ปล่อยจ่าย ที่ไม่ใช่ผู้จัดทำ/ผู้อนุมัติ
  final bool requireReleaser;

  /// เฟส 3: เปลี่ยนบัญชีรับเงินของผู้ขายต้องอนุมัติ + พักโอนกี่วัน
  final bool bankChangeApproval;
  final int bankChangeHoldDays;
  final List<ApPolicyUser> releasers;
  final String? updatedBy;
  final DateTime? updatedAt;

  /// ชุดค่าเริ่มต้นของแต่ละระดับ (มาจาก backend)
  final Map<String, ApPaymentPolicyPreset> presets;

  const ApPaymentPolicy({
    this.controlLevel = 'M',
    this.noApprovalMaxAmount = 0,
    this.allowSelfApprove = false,
    this.requireReleaser = false,
    this.bankChangeApproval = false,
    this.bankChangeHoldDays = 0,
    this.releasers = const [],
    this.updatedBy,
    this.updatedAt,
    this.presets = const {},
  });

  /// ใบจ่ายชำระยอดนี้ไม่ต้องขออนุมัติ
  bool underNoApprovalLimit(double amount) =>
      noApprovalMaxAmount > 0 && (amount * 100).round() / 100 <= noApprovalMaxAmount;

  factory ApPaymentPolicy.fromJson(Map<String, dynamic> j) {
    final presets = <String, ApPaymentPolicyPreset>{};
    final p = j['presets'];
    if (p is Map) {
      p.forEach((k, v) {
        if (v is Map) {
          presets['$k'] = ApPaymentPolicyPreset(
            max: double.tryParse('${v['no_approval_max_amount']}') ?? 0,
            self: v['allow_self_approve'] == true,
            releaser: v['require_releaser'] == true,
            bankApproval: v['bank_change_approval'] == true,
            holdDays: int.tryParse('${v['bank_change_hold_days']}') ?? 0,
          );
        }
      });
    }
    return ApPaymentPolicy(
      controlLevel: (j['control_level'] ?? 'M').toString(),
      noApprovalMaxAmount: double.tryParse('${j['no_approval_max_amount']}') ?? 0,
      allowSelfApprove: j['allow_self_approve'] == true,
      requireReleaser: j['require_releaser'] == true,
      bankChangeApproval: j['bank_change_approval'] == true,
      bankChangeHoldDays: int.tryParse('${j['bank_change_hold_days']}') ?? 0,
      releasers: [for (final r in (j['releasers'] as List? ?? const [])) ApPolicyUser.fromJson(r as Map<String, dynamic>)],
      updatedBy: j['updated_by']?.toString(),
      updatedAt: j['updated_at'] == null ? null : DateTime.tryParse(j['updated_at'].toString())?.toLocal(),
      presets: presets,
    );
  }

  Map<String, dynamic> toJson() => {
        'control_level': controlLevel,
        'no_approval_max_amount': noApprovalMaxAmount,
        'allow_self_approve': allowSelfApprove,
        'require_releaser': requireReleaser,
        'bank_change_approval': bankChangeApproval,
        'bank_change_hold_days': bankChangeHoldDays,
        'releaser_ids': [for (final r in releasers) r.id],
      };
}

/// อ่านอย่างเดียว — หน้าธุรกรรมเจ้าหนี้ใช้ตรวจเกณฑ์ยอดไม่ต้องอนุมัติ
/// (การบันทึกอยู่ในหน้านโยบายการจ่ายเท่านั้น เพื่อให้สิทธิ์แก้ไขนโยบายผูกกับเมนูนั้นเมนูเดียวใน permMap)
class ApPaymentPolicyService {
  final String _baseUrl = AppConfig.apiAp;
  final AuthService _auth = AuthService();

  Future<ApPaymentPolicy> fetch() async {
    final headers = await _auth.getAuthHeader();
    final res = await http.get(Uri.parse('$_baseUrl/ap_payment_policy'), headers: headers);
    if (res.statusCode == 200) return ApPaymentPolicy.fromJson(json.decode(res.body) as Map<String, dynamic>);
    if (res.statusCode == 401) {
      _auth.logout();
      throw Exception('Unauthorized');
    }
    throw Exception('โหลดนโยบายการจ่ายล้มเหลว: ${res.statusCode}');
  }

  /// ผู้ใช้ที่ใช้งานอยู่ — ตัวเลือกผู้ปล่อยจ่าย
  Future<List<ApPolicyUser>> fetchUsers() async {
    final headers = await _auth.getAuthHeader();
    final res = await http.get(Uri.parse('$_baseUrl/ap_payment_policy/users'), headers: headers);
    if (res.statusCode != 200) throw Exception('โหลดรายชื่อผู้ใช้ล้มเหลว: ${res.statusCode}');
    return [for (final x in (json.decode(res.body) as List)) ApPolicyUser.fromJson(x as Map<String, dynamic>)];
  }
}
