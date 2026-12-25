import 'dart:convert';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';

/// นโยบายการจ่ายชำระเจ้าหนี้ (ตาราง ap_payment_policy แถวเดียว — utils/apPaymentPolicy.js)
class ApPaymentPolicy {
  /// 'S' เล็ก / 'M' กลาง / 'L' ใหญ่
  final String controlLevel;

  /// ใบจ่ายชำระรายใบยอดจ่ายสุทธิไม่เกินค่านี้ Post ได้โดยไม่ต้องอนุมัติ (0 = ต้องอนุมัติทุกใบ)
  final double noApprovalMaxAmount;

  /// ผู้จัดทำอนุมัติเอกสารจ่ายของตัวเองได้
  final bool allowSelfApprove;
  final String? updatedBy;
  final DateTime? updatedAt;

  /// ชุดค่าเริ่มต้นของแต่ละระดับ (มาจาก backend)
  final Map<String, ({double max, bool self})> presets;

  const ApPaymentPolicy({
    this.controlLevel = 'M',
    this.noApprovalMaxAmount = 0,
    this.allowSelfApprove = false,
    this.updatedBy,
    this.updatedAt,
    this.presets = const {},
  });

  /// ใบจ่ายชำระยอดนี้ไม่ต้องขออนุมัติ
  bool underNoApprovalLimit(double amount) =>
      noApprovalMaxAmount > 0 && (amount * 100).round() / 100 <= noApprovalMaxAmount;

  factory ApPaymentPolicy.fromJson(Map<String, dynamic> j) {
    final presets = <String, ({double max, bool self})>{};
    final p = j['presets'];
    if (p is Map) {
      p.forEach((k, v) {
        if (v is Map) {
          presets['$k'] = (max: double.tryParse('${v['no_approval_max_amount']}') ?? 0, self: v['allow_self_approve'] == true);
        }
      });
    }
    return ApPaymentPolicy(
      controlLevel: (j['control_level'] ?? 'M').toString(),
      noApprovalMaxAmount: double.tryParse('${j['no_approval_max_amount']}') ?? 0,
      allowSelfApprove: j['allow_self_approve'] == true,
      updatedBy: j['updated_by']?.toString(),
      updatedAt: j['updated_at'] == null ? null : DateTime.tryParse(j['updated_at'].toString())?.toLocal(),
      presets: presets,
    );
  }

  Map<String, dynamic> toJson() => {
        'control_level': controlLevel,
        'no_approval_max_amount': noApprovalMaxAmount,
        'allow_self_approve': allowSelfApprove,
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
}
