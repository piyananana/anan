// lib/sa/screens/sa_system_reset_screen.dart — ล้างธุรกรรมทุกโมดูล แบบ B ของ IM (user 2026-11-29)
//   ตัวเลขสรุป (แถวที่จะลบ, สิ่งที่เก็บไว้, สำรองล่าสุด + "สำรองก่อนล้าง") + ตารางธุรกรรมตามโมดูล + ตัวเลือก
//   + กล่องยืนยันที่ต้องพิมพ์ข้อความยืนยันจาก backend — ตรรกะการล้างเหมือนเดิม (POST /system_reset, ผู้พัฒนาระบบเท่านั้น)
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

class SaSystemResetScreen extends StatefulWidget {
  const SaSystemResetScreen({super.key});

  @override
  State<SaSystemResetScreen> createState() => _SaSystemResetScreenState();
}

class _SaSystemResetScreenState extends State<SaSystemResetScreen> with ImMasterKit {
  static const String _baseUrl = AppConfig.apiSa;
  static const Map<String, (String, String)> _groupLabels = {
    'AR': ('ลูกหนี้ (AR) + คำขออนุมัติวงเงิน', 'Accounts Receivable (AR) + credit approvals'),
    'AP': ('เจ้าหนี้ (AP) + รอบจ่ายชำระ', 'Accounts Payable (AP) + payment runs'),
    'CM': ('เงินสดและธนาคาร (CM) + ยอดยกมาธนาคาร', 'Cash Management (CM) + bank opening balances'),
    'IM': ('สินค้าคงคลัง (IM) + ยอดยกมา/นับสต็อก/เปลี่ยนราคา', 'Inventory (IM) + opening/stock count/price change'),
    'MO': ('ใบสั่งผลิต (MO)', 'Manufacturing orders (MO)'),
    'PO': ('ใบขอซื้อ / ใบสั่งซื้อ', 'Purchase requisitions / orders'),
    'SO': ('ใบเสนอราคา / ใบสั่งขาย', 'Quotations / sales orders'),
    'VT': ('ภาษีซื้อ / ภาษีขาย', 'Input / output VAT'),
    'GL': ('บัญชีแยกประเภท (GL) + ยอดสะสม/ปิดงวด/ปิดปี', 'General Ledger (GL) + balances/period/year closing'),
    'SA': ('คิวอนุมัติ, ประวัติถอยเอกสาร, ไฟล์แนบ, Audit Log', 'Approval queue, reverse log, attachments, audit log'),
  };

  final GlobalKey<SaBackupBeforeResetState> _bkKey = GlobalKey();
  final Set<String> _open = {};
  bool _resetDocNumbers = true;
  bool _resetCheckbooks = true;
  Map<String, dynamic>? _counts;
  bool _loading = false;
  bool _executing = false;
  String? _error;
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  bool get _isDev => AuthService().currentUser?.userType == 'developer';
  String get _confirmText => _counts?['confirm_text'] ?? 'RESET ALL';
  List<Map<String, dynamic>> get _groups => ((_counts?['groups'] as List?) ?? const []).cast<Map<String, dynamic>>();
  int get _grandTotal => _groups.fold(0, (s, g) => s + ((g['total'] as num?)?.toInt() ?? 0));

  @override
  void initState() {
    super.initState();
    if (_isDev) _loadCounts();
  }

  Future<void> _loadCounts() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final headers = await AuthService().getAuthHeader();
      final res = await http.get(Uri.parse('$_baseUrl/system_reset/counts'), headers: headers);
      if (res.statusCode == 200) {
        setState(() => _counts = json.decode(res.body));
      } else {
        setState(() => _error = json.decode(res.body)['message'] ?? (_isEnglish ? 'Failed to load data' : 'โหลดข้อมูลไม่สำเร็จ'));
      }
    } catch (ex) {
      setState(() => _error = '$ex');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _execute() async {
    final e = _isEnglish;
    final today = _bkKey.currentState?.backedUpToday ?? false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => SaTypeConfirmDialog(
        title: e ? 'Clear all transactions' : 'ล้างธุรกรรมทุกโมดูล',
        message: [
          e ? 'Permanently delete ${_fmtN(_grandTotal)} row(s) in every module. This cannot be undone.' : 'ลบธุรกรรม ${_fmtN(_grandTotal)} แถวในทุกโมดูลอย่างถาวร ยกเลิกไม่ได้',
          if (_resetDocNumbers) e ? '• Reset document numbers' : '• เริ่มเลขที่เอกสารใหม่',
          if (_resetCheckbooks) e ? '• Reset checkbook numbers' : '• เริ่มเลขเช็คใหม่',
        ].join('\n'),
        extra: today ? null : Text(e ? 'No backup today — consider "Back up first".' : 'วันนี้ยังไม่ได้สำรองข้อมูล — ควรกด "สำรองก่อนล้าง"', style: const TextStyle(color: ImKit.amber)),
        word: _confirmText,
        action: e ? 'Clear' : 'ล้างข้อมูล',
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _executing = true);
    try {
      final headers = {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};
      final res = await http.post(Uri.parse('$_baseUrl/system_reset'),
          headers: headers, body: json.encode({'confirm_text': _confirmText, 'resetDocNumbers': _resetDocNumbers, 'resetCheckbooks': _resetCheckbooks}));
      if (!mounted) return;
      if (res.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e ? 'All transactions have been cleared' : 'ล้างธุรกรรมทุกโมดูลเรียบร้อย'), backgroundColor: Colors.green[700], duration: const Duration(seconds: 4)));
        await _loadCounts();
      } else {
        final msg = json.decode(res.body)['message'] ?? (e ? 'An error occurred' : 'เกิดข้อผิดพลาด');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${e ? 'Failed' : 'ล้มเหลว'}: $msg'), backgroundColor: Colors.red, duration: const Duration(seconds: 8)));
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _executing = false);
    }
  }

  String _fmtN(int n) => NumberFormat('#,##0').format(n);

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final canDelete = MenuScope.of(context)?.canDelete ?? true;
    Widget body;
    if (!_isDev) {
      body = Center(child: Text(e ? 'For system developers only.' : 'ใช้ได้เฉพาะผู้พัฒนาระบบ', style: const TextStyle(color: ImKit.ink2)));
    } else if (_loading && _counts == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      final rows = <Widget>[];
      for (final g in _groups) {
        final code = '${g['code']}';
        final label = _groupLabels[code];
        final total = (g['total'] as num?)?.toInt() ?? 0;
        final tables = ((g['tables'] as List?) ?? const []).cast<Map<String, dynamic>>();
        final open = _open.contains(code);
        rows.add(InkWell(
          onTap: () => setState(() => open ? _open.remove(code) : _open.add(code)),
          child: Container(
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(children: [
              Icon(open ? Icons.expand_more : Icons.chevron_right, size: 18, color: ImKit.ink2),
              const SizedBox(width: 4),
              Expanded(child: Text(label == null ? code : (e ? label.$2 : label.$1), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
              Text(_fmtN(total), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: total > 0 ? ImKit.red : ImKit.ink3, fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ),
        ));
        if (open) {
          for (final t in tables) {
            rows.add(Container(
              padding: const EdgeInsets.fromLTRB(40, 4, 14, 4),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFF3F5F4)))),
              child: Row(children: [
                Expanded(child: Text('${t['table'] ?? ''}', style: const TextStyle(fontSize: 12, color: ImKit.ink2, fontFamily: 'monospace'))),
                Text(_fmtN((t['count'] as num?)?.toInt() ?? 0), style: const TextStyle(fontSize: 12)),
              ]),
            ));
          }
        }
      }
      body = kPage(
        header: kHeaderBar(title: e ? 'Clear transactions in every module' : 'ล้างธุรกรรมทุกโมดูล', badges: [ImKit.chip(e ? 'Developers only' : 'ผู้พัฒนาระบบเท่านั้น', ImKit.redSoft, ImKit.red)], acts: [], busy: _executing),
        top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          kKpis([
            ImKpi(e ? 'Rows to delete' : 'แถวที่จะลบ', _fmtN(_grandTotal), e ? 'every module, in one transaction' : 'ทุกโมดูล ในครั้งเดียว', warn: _grandTotal > 0),
            ImKpi(e ? 'Kept' : 'เก็บไว้', e ? 'Master data' : 'ข้อมูลหลัก', e ? 'accounts, customers, vendors, items, users' : 'ผังบัญชี ลูกค้า ผู้ขาย สินค้า ผู้ใช้'),
          ]),
          const SizedBox(height: 8),
          SaBackupBeforeReset(key: _bkKey),
        ]),
        sections: [
          (
            0,
            e ? 'Transactions' : 'ธุรกรรม',
            kCard(
              title: e ? 'Transactions to delete' : 'ธุรกรรมที่จะถูกลบ',
              count: e ? 'press a module to see its tables' : 'กดโมดูลเพื่อดูตาราง',
              padding: EdgeInsets.zero,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  color: const Color(0xFFF6F8FA),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(children: [
                    Expanded(child: Text(e ? 'Module' : 'โมดูล', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
                    Text(e ? 'Rows' : 'รายการ', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2)),
                  ]),
                ),
                if (_error != null) Padding(padding: const EdgeInsets.all(14), child: Text(_error!, style: const TextStyle(color: ImKit.red))),
                ...rows,
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  child: kNote(e
                      ? 'Includes opening balances, approval queues, reverse logs, document attachments (files too) and the user audit log. Kept: chart of accounts, dimensions, fiscal years/periods, customers, vendors, items, warehouses, BOMs, bank accounts, checkbooks, GL setups, users and menus.'
                      : 'รวมยอดยกมา คิวอนุมัติ ประวัติถอยเอกสาร ไฟล์แนบเอกสาร (รวมไฟล์จริง) และ Audit Log · เก็บไว้: ผังบัญชี มิติ ปีบัญชี/งวด ลูกค้า ผู้ขาย สินค้า คลัง สูตรการผลิต บัญชีธนาคาร สมุดเช็ค การตั้งค่าบัญชี ผู้ใช้ และเมนู'),
                ),
              ]),
            ),
          ),
          (
            1,
            e ? 'Options' : 'ตัวเลือก',
            kCard(
              title: e ? 'Options' : 'ตัวเลือก',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                kChecks([
                  kCk(e ? 'Reset document numbers' : 'เริ่มเลขที่เอกสารใหม่', _resetDocNumbers, (v) => setState(() => _resetDocNumbers = v),
                      tooltip: e
                          ? 'Next running number = 1 for every document type and branch (${_counts?['doc_numbers'] ?? 0} in use)'
                          : 'เลขถัดไป = 1 ทุกประเภทเอกสารและทุกสาขา (ใช้ไปแล้ว ${_counts?['doc_numbers'] ?? 0} รายการ)'),
                  kCk(e ? 'Reset checkbook numbers' : 'เริ่มเลขเช็คใหม่', _resetCheckbooks, (v) => setState(() => _resetCheckbooks = v),
                      tooltip: e
                          ? 'Next check number back to the first number of each book; used-up books become active (${_counts?['checkbooks'] ?? 0} books)'
                          : 'เลขเช็คถัดไปกลับเป็นเลขแรกของเล่ม เล่มที่ใช้หมดกลับมาใช้ได้ (${_counts?['checkbooks'] ?? 0} เล่ม)'),
                ]),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: ImKit.red),
                    onPressed: _counts == null || _executing || !canDelete ? null : _execute,
                    icon: const Icon(Icons.delete_forever_outlined, size: 18),
                    label: Text(_executing ? (e ? 'Clearing...' : 'กำลังล้างข้อมูล...') : (e ? 'Clear all transactions' : 'ล้างธุรกรรมทุกโมดูล')),
                  ),
                ),
                const SizedBox(height: 6),
                kNote(e ? 'You will be asked to type "$_confirmText".' : 'จะต้องพิมพ์ "$_confirmText" เพื่อยืนยัน'),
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
