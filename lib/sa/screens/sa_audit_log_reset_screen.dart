// lib/sa/screens/sa_audit_log_reset_screen.dart — ล้าง Audit Log แบบ B ของ IM (user 2026-11-29)
//   ตัวเลขสรุปของสิ่งที่จะถูกลบ + ช่วงวันที่ที่เลือกได้ + สำรองก่อนล้าง + กล่องยืนยันที่ต้องพิมพ์ "ยืนยัน"
//   ตรรกะการล้างเหมือนเดิม (DELETE /user_audit_log/reset — ผู้พัฒนาระบบเท่านั้น)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../services/sa_auth_service.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import '../widgets/sa_backup_before_reset.dart';
import 'sa_doc_number_reset_screen.dart' show SaTypeConfirmDialog;

class SaAuditLogResetScreen extends StatefulWidget {
  const SaAuditLogResetScreen({super.key});

  @override
  State<SaAuditLogResetScreen> createState() => _SaAuditLogResetScreenState();
}

class _SaAuditLogResetScreenState extends State<SaAuditLogResetScreen> with ImMasterKit {
  static const String _baseUrl = AppConfig.apiSa;
  final GlobalKey<SaBackupBeforeResetState> _bkKey = GlobalKey();
  DateTime? _dateFrom;
  DateTime? _dateTo;
  String _range = 'all'; // all / 90d / 1y / custom
  Map<String, dynamic>? _counts;
  bool _loading = false;
  bool _executing = false;
  String? _error;
  bool _isEnglish = false;
  final _fmt = DateFormat('dd/MM/yyyy');

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  bool get _isDev => AuthService().currentUser?.userType == 'developer';

  @override
  void initState() {
    super.initState();
    if (_isDev) _loadCounts();
  }

  String? _iso(DateTime? d) => d == null ? null : DateFormat('yyyy-MM-dd').format(d);

  Future<void> _loadCounts() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final headers = await AuthService().getAuthHeader();
      final params = <String, String>{if (_dateFrom != null) 'date_from': _iso(_dateFrom)!, if (_dateTo != null) 'date_to': _iso(_dateTo)!};
      final res = await http.get(Uri.parse('$_baseUrl/user_audit_log/counts').replace(queryParameters: params.isEmpty ? null : params), headers: headers);
      if (res.statusCode == 200) {
        setState(() => _counts = json.decode(res.body));
      } else {
        setState(() => _error = json.decode(res.body)['message'] ?? 'โหลดข้อมูลไม่สำเร็จ');
      }
    } catch (ex) {
      setState(() => _error = '$ex');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setRange(String r) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    setState(() {
      _range = r;
      _dateFrom = null;
      _dateTo = switch (r) { '90d' => today.subtract(const Duration(days: 90)), '1y' => DateTime(today.year - 1, today.month, today.day), _ => null };
    });
    _loadCounts();
  }

  Future<void> _pick(bool from) async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context, initialDate: (from ? _dateFrom : _dateTo) ?? now, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (d == null) return;
    setState(() {
      _range = 'custom';
      if (from) {
        _dateFrom = d;
        if (_dateTo != null && _dateTo!.isBefore(d)) _dateTo = d;
      } else {
        _dateTo = d;
        if (_dateFrom != null && _dateFrom!.isAfter(d)) _dateFrom = d;
      }
    });
    _loadCounts();
  }

  String _rangeText(bool e) {
    if (_dateFrom == null && _dateTo == null) return e ? 'all records' : 'ทั้งหมด';
    if (_dateFrom != null && _dateTo != null) return '${_fmt.format(_dateFrom!)} – ${_fmt.format(_dateTo!)}';
    if (_dateFrom != null) return '${e ? 'from' : 'ตั้งแต่'} ${_fmt.format(_dateFrom!)}';
    return '${e ? 'until' : 'ถึง'} ${_fmt.format(_dateTo!)}';
  }

  Future<void> _execute() async {
    final e = _isEnglish;
    final total = (_counts?['total'] as num?)?.toInt() ?? 0;
    final today = _bkKey.currentState?.backedUpToday ?? false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => SaTypeConfirmDialog(
        title: e ? 'Delete audit log' : 'ลบ Audit Log',
        message: e
            ? 'Permanently delete $total login record(s) (${_rangeText(e)}). This cannot be undone.'
            : 'ลบประวัติการเข้าใช้ $total รายการ (${_rangeText(e)}) อย่างถาวร ยกเลิกไม่ได้',
        extra: today ? null : Text(e ? 'No backup today — consider "Back up first".' : 'วันนี้ยังไม่ได้สำรองข้อมูล — ควรกด "สำรองก่อนล้าง"', style: const TextStyle(color: ImKit.amber)),
        action: e ? 'Delete' : 'ลบข้อมูล',
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _executing = true);
    try {
      final headers = {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};
      final res = await http.delete(Uri.parse('$_baseUrl/user_audit_log/reset'),
          headers: headers, body: json.encode({if (_dateFrom != null) 'date_from': _iso(_dateFrom), if (_dateTo != null) 'date_to': _iso(_dateTo)}));
      if (!mounted) return;
      final data = json.decode(res.body);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(res.statusCode == 200 ? (data['message'] ?? (e ? 'Done' : 'สำเร็จ')) : '${e ? 'Failed' : 'ล้มเหลว'}: ${data['message'] ?? data['error'] ?? res.statusCode}'),
        backgroundColor: res.statusCode == 200 ? Colors.green[700] : Colors.red,
      ));
      await _loadCounts();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _executing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final canDelete = MenuScope.of(context)?.canDelete ?? true;
    final total = (_counts?['total'] as num?)?.toInt() ?? 0;
    final active = (_counts?['active'] as num?)?.toInt() ?? 0;
    Widget body;
    if (!_isDev) {
      body = Center(child: Text(e ? 'For system developers only.' : 'ใช้ได้เฉพาะผู้พัฒนาระบบ', style: const TextStyle(color: ImKit.ink2)));
    } else {
      Widget chip(String label, String r) => Padding(padding: const EdgeInsets.only(right: 6, bottom: 6), child: ImMasterFilterChip(label: label, on: _range == r, onTap: () => _setRange(r)));
      body = kPage(
        header: kHeaderBar(title: e ? 'Clear audit log' : 'ล้าง Audit Log', badges: [ImKit.chip(e ? 'Developers only' : 'ผู้พัฒนาระบบเท่านั้น', ImKit.redSoft, ImKit.red)], acts: [], busy: _executing),
        top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          kKpis([
            ImKpi(e ? 'Rows to delete' : 'แถวที่จะลบ', _loading ? '…' : '$total', _rangeText(e), warn: total > 0),
            ImKpi(e ? 'Not logged out' : 'ยังไม่ได้ Logout', '$active', e ? 'in this range (deleted too)' : 'ในช่วงนี้ (ถูกลบด้วย)'),
          ]),
          const SizedBox(height: 8),
          SaBackupBeforeReset(key: _bkKey),
        ]),
        sections: [
          (
            0,
            e ? 'Range' : 'ช่วงข้อมูล',
            kCard(
              title: e ? 'Login records to delete' : 'ประวัติการเข้าใช้ที่จะถูกลบ',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(children: [
                  chip(e ? 'All' : 'ทั้งหมด', 'all'),
                  chip(e ? 'Older than 90 days' : 'เก่ากว่า 90 วัน', '90d'),
                  chip(e ? 'Older than 1 year' : 'เก่ากว่า 1 ปี', '1y'),
                  Padding(
                    padding: const EdgeInsets.only(right: 6, bottom: 6),
                    child: OutlinedButton.icon(
                      onPressed: () => _pick(true),
                      icon: const Icon(Icons.event, size: 15),
                      label: Text(_range == 'custom' && _dateFrom != null ? '${e ? 'From' : 'ตั้งแต่'} ${_fmt.format(_dateFrom!)}' : (e ? 'From…' : 'ตั้งแต่…')),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 6, bottom: 6),
                    child: OutlinedButton.icon(
                      onPressed: () => _pick(false),
                      icon: const Icon(Icons.event, size: 15),
                      label: Text(_range == 'custom' && _dateTo != null ? '${e ? 'To' : 'ถึง'} ${_fmt.format(_dateTo!)}' : (e ? 'To…' : 'ถึง…')),
                    ),
                  ),
                ]),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: const TextStyle(color: ImKit.red))),
                const SizedBox(height: 8),
                kNote(e
                    ? 'Deletes rows of sa_user_audit_log by login date. Users stay logged in; their open session rows are deleted too.'
                    : 'ลบแถวใน sa_user_audit_log ตามวันที่ Login ผู้ใช้ที่ยังเข้าใช้อยู่ไม่ถูกให้ออก แต่แถวประวัติของรอบนั้นจะถูกลบด้วย'),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: ImKit.red),
                    onPressed: total == 0 || _executing || !canDelete ? null : _execute,
                    icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                    label: Text(_executing ? (e ? 'Deleting...' : 'กำลังลบ...') : (e ? 'Delete $total record(s)' : 'ลบ $total รายการ')),
                  ),
                ),
              ]),
            ),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: ScreenTheme.of(context).bar,
        foregroundColor: Colors.white,
        actions: [IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: _isDev ? _loadCounts : null), const SizedBox(width: 4)],
      ),
      body: body,
    );
  }
}
