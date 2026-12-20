// lib/sa/widgets/sa_maintenance_banner.dart — แถบเตือนสัญญาบำรุงรักษาใต้แถบบนของหน้า Home
// user 2026-12-20 (project_company_serial_ma): แสดงกับผู้ใช้ทุกคน (ผู้ดูแลระบบอาจนาน ๆ ครั้งจึงจะล็อกอิน)
//   เหลือ ≤ 30 วัน = สีเหลือง · หมดอายุแล้ว / หมายเลขเครื่องไม่ถูกต้อง = สีแดง · ใช้งานระบบได้ตามปกติเสมอ
//   "ซ่อนวันนี้" ซ่อนเฉพาะผู้ใช้คนนั้นถึงสิ้นวัน (SharedPreferences) · ผู้ดูแลระบบเห็นปุ่มไปหน้าองค์กร/บริษัท
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../im/widgets/im_master_kit.dart';
import '../services/sa_auth_service.dart';

class MaintenanceBanner extends StatefulWidget {
  final bool isEnglish;
  /// เปิดหน้าองค์กร/บริษัท — null = ผู้ใช้ไม่มีเมนูนี้
  final VoidCallback? onOpenCompany;
  const MaintenanceBanner({super.key, required this.isEnglish, this.onOpenCompany});

  /// เริ่มเตือนเมื่อเหลือไม่เกินกี่วัน
  static const warnDays = 30;

  @override
  State<MaintenanceBanner> createState() => _MaintenanceBannerState();
}

class _MaintenanceBannerState extends State<MaintenanceBanner> {
  String? _hiddenOn; // วันที่ (yyyy-MM-dd) ที่ผู้ใช้กด "ซ่อนวันนี้"
  bool _loaded = false;

  static String _today() => DateFormat('yyyy-MM-dd').format(DateTime.now());

  String _key(AuthService a) => 'ma_banner_hidden_${a.selectedDatabase ?? ''}_${a.currentUser?.id ?? 0}';

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final v = prefs.getString(_key(context.read<AuthService>()));
      setState(() {
        _hiddenOn = v;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _hideToday() async {
    final key = _key(context.read<AuthService>());
    setState(() => _hiddenOn = _today());
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, _today());
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final c = auth.company;
    if (!_loaded || c == null || _hiddenOn == _today()) return const SizedBox.shrink();
    final e = widget.isEnglish;
    final days = c.maintenanceDaysLeft;
    final end = c.maintenanceContractDate == null ? '' : DateFormat('dd/MM/yyyy').format(c.maintenanceContractDate!);
    String title, detail;
    bool red;
    if (c.serialBroken) {
      red = true;
      title = e ? 'The ANAN maintenance contract cannot be verified — the serial number is invalid' : 'ตรวจสอบสัญญาบำรุงรักษาระบบ ANAN ไม่ได้ — หมายเลขเครื่องไม่ถูกต้อง';
      detail = e
          ? 'The system still works normally — please tell the system administrator to enter the serial number from the provider again'
          : 'ระบบยังใช้งานได้ตามปกติ — กรุณาแจ้งผู้ดูแลระบบให้ใส่หมายเลขเครื่องที่ได้รับจากผู้ให้บริการอีกครั้ง';
    } else if (days == null || days > MaintenanceBanner.warnDays) {
      return const SizedBox.shrink();
    } else if (days < 0) {
      red = true;
      title = e ? 'The ANAN maintenance contract expired on $end' : 'สัญญาบำรุงรักษาระบบ ANAN หมดอายุแล้วตั้งแต่วันที่ $end';
      detail = e
          ? 'The system still works normally, but updates and support are no longer provided — please tell the system administrator to renew'
          : 'ระบบยังใช้งานได้ตามปกติ แต่จะไม่ได้รับการปรับปรุงและบริการช่วยเหลือ — กรุณาแจ้งผู้ดูแลระบบเพื่อต่ออายุ';
    } else {
      red = false;
      final left = days == 0 ? (e ? 'today' : 'วันนี้') : (e ? 'in $days days' : 'อีก $days วัน');
      title = e ? 'The ANAN maintenance contract expires on $end ($left)' : 'สัญญาบำรุงรักษาระบบ ANAN จะหมดอายุวันที่ $end ($left)';
      detail = e
          ? 'Please tell the system administrator or the responsible team to contact the provider and renew the contract'
          : 'กรุณาแจ้งผู้ดูแลระบบหรือฝ่ายที่รับผิดชอบ เพื่อติดต่อผู้ให้บริการต่ออายุสัญญา';
    }
    final bg = red ? ImKit.redSoft : ImKit.goldSoft;
    final fg = red ? ImKit.red : ImKit.amber;
    final line = red ? const Color(0xFFF1C0BA) : const Color(0xFFF0D68E);
    final admin = auth.isAdmin && widget.onOpenCompany != null;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: bg, border: Border.all(color: line), borderRadius: BorderRadius.circular(8)),
      child: Row(children: [
        Icon(red ? Icons.error_outline : Icons.warning_amber_rounded, color: fg, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: fg, fontSize: 13.5)),
            Text(detail, style: const TextStyle(fontSize: 12.5, color: Colors.black87)),
          ]),
        ),
        if (admin) ...[
          const SizedBox(width: 8),
          TextButton(
            onPressed: widget.onOpenCompany,
            style: TextButton.styleFrom(foregroundColor: fg),
            child: Text(e ? 'Open company profile' : 'ไปที่หน้าองค์กร/บริษัท'),
          ),
        ],
        const SizedBox(width: 6),
        OutlinedButton(
          onPressed: _hideToday,
          style: OutlinedButton.styleFrom(foregroundColor: fg, side: BorderSide(color: line)),
          child: Text(e ? 'Hide today' : 'ซ่อนวันนี้'),
        ),
      ]),
    );
  }
}
