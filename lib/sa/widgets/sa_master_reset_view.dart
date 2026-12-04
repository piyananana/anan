// lib/sa/widgets/sa_master_reset_view.dart — หน้าจอกลางล้างข้อมูลหลักรายโมดูล (GL/AR/AP/CM/IM) แบบ IM design B
// (user 2026-12-01, project_gl_rest_screens_mock): แถบหัวสีธีม + คำเตือน + ตัวเลขสรุป + สำรองล่าสุด,
//   การ์ดตัวเลือกพร้อมจำนวนรายการและผลกระทบ, ตัวเลือกที่ต้องล้างคู่กันเลือกให้อัตโนมัติ (requires),
//   สำรองข้อมูลก่อนล้าง (ติ๊กไว้ตั้งต้น) และพิมพ์ชื่อฐานข้อมูลเพื่อยืนยัน
// ยังบังคับว่าต้องไม่มีธุรกรรมเหมือนเดิม — ธุรกรรมล้างที่หน้าจอ "ล้างธุรกรรมทุกโมดูล" (SaSystemResetScreen)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../screens/sa_doc_number_reset_screen.dart' show SaTypeConfirmDialog;
import '../services/sa_auth_service.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_app_l10n.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import 'sa_backup_before_reset.dart';

/// ตัวเลือกหนึ่งรายการบนหน้าจอล้างข้อมูลหลักรายโมดูล — [bodyKey] คือชื่อ flag ที่ส่งไป backend
class MasterResetOption {
  final String bodyKey;
  final IconData icon;
  final Color color;
  final String titleTh;
  final String titleEn;

  /// บรรทัดย่อยใต้หัวข้อ (มักเป็นจำนวนแถว) — ได้ counts ล่าสุดจาก backend
  final String Function(Map<String, dynamic>? counts, bool isEnglish) subtitle;

  /// คำอธิบายที่แสดงเมื่อเลือก — (ไทย, อังกฤษ)
  final List<(String, String)> details;

  /// ผลกระทบที่ควรรู้ก่อนเลือก (แสดงตลอด สีส้ม) — null = ไม่มี
  final String? Function(Map<String, dynamic>? counts, bool isEnglish)? impact;

  /// ตัวเลือกที่ต้องล้างคู่กัน (เลือกให้อัตโนมัติเมื่อเลือกข้อนี้) — ตาม counts ปัจจุบัน
  final List<String> Function(Map<String, dynamic>? counts)? requires;

  const MasterResetOption({
    required this.bodyKey,
    required this.icon,
    required this.color,
    required this.titleTh,
    required this.titleEn,
    required this.subtitle,
    this.details = const [],
    this.impact,
    this.requires,
  });
}

/// หน้าจอล้างข้อมูลหลัก/การตั้งค่าของโมดูล (ผู้พัฒนาระบบเท่านั้น)
/// ธุรกรรมล้างที่หน้าจอ "ล้างธุรกรรมทุกโมดูล" (SaSystemResetScreen) — backend ตอบ transactions_total
/// ถ้ายังมีธุรกรรมค้าง หน้าจอนี้จะปิดตัวเลือกทั้งหมด
class MasterResetView extends StatefulWidget {
  final String countsUrl;
  final String resetUrl;
  final String descriptionTh;
  final String descriptionEn;
  final List<MasterResetOption> options;

  /// ตัวเลขสรุปเพิ่มเติมของโมดูล (ต่อจาก "ธุรกรรมในระบบ")
  final List<ImKpi> Function(Map<String, dynamic>? counts, bool isEnglish)? kpis;

  const MasterResetView({
    super.key,
    required this.countsUrl,
    required this.resetUrl,
    required this.descriptionTh,
    required this.descriptionEn,
    required this.options,
    this.kpis,
  });

  @override
  State<MasterResetView> createState() => _MasterResetViewState();
}

class _MasterResetViewState extends State<MasterResetView> with ImMasterKit {
  final GlobalKey<SaBackupBeforeResetState> _bkKey = GlobalKey();
  final Set<String> _selected = {};
  final Set<String> _auto = {}; // ที่เลือกให้อัตโนมัติ (ยกเลิกเองไม่ได้จนกว่าจะยกเลิกข้อที่ต้องการ)
  bool _backupFirst = true;
  bool _isLoadingCounts = false;
  bool _isExecuting = false;
  bool _backingUp = false;
  Map<String, dynamic>? _counts;
  String? _error;
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  @override
  void initState() {
    super.initState();
    _loadCounts();
  }

  String _t(String th, String en) => _isEnglish ? en : th;

  int get _transactionsTotal => (_counts?['transactions_total'] as num?)?.toInt() ?? 0;
  bool get _blocked => _transactionsTotal > 0;
  String get _dbName => AuthService().selectedDatabase ?? '';

  Future<void> _loadCounts() async {
    setState(() {
      _isLoadingCounts = true;
      _error = null;
    });
    try {
      final headers = await AuthService().getAuthHeader();
      final res = await http.get(Uri.parse(widget.countsUrl), headers: headers);
      if (res.statusCode == 200) {
        setState(() => _counts = json.decode(res.body));
      } else {
        setState(() => _error = json.decode(res.body)['message'] ?? _t('โหลดข้อมูลไม่สำเร็จ', 'Failed to load data'));
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoadingCounts = false);
    }
  }

  /// คำนวณตัวเลือกที่ต้องล้างคู่กันใหม่ทุกครั้งที่เปลี่ยนการเลือก
  void _toggle(MasterResetOption o) {
    setState(() {
      if (_selected.contains(o.bodyKey)) {
        if (_auto.contains(o.bodyKey)) return; // ยังมีข้อที่ต้องการอยู่
        _selected.remove(o.bodyKey);
      } else {
        _selected.add(o.bodyKey);
      }
      // ล้างที่เลือกอัตโนมัติเดิมแล้วคิดใหม่
      _selected.removeAll(_auto);
      _auto.clear();
      for (final x in widget.options.where((x) => _selected.contains(x.bodyKey))) {
        for (final k in x.requires?.call(_counts) ?? const <String>[]) {
          if (!_selected.contains(k)) _auto.add(k);
        }
      }
      _selected.addAll(_auto);
    });
  }

  bool get _canExecute =>
      (MenuScope.of(context)?.canDelete ?? true) && _counts != null && !_blocked && _selected.isNotEmpty && !_isExecuting && !_backingUp && _dbName.isNotEmpty;

  Future<void> _execute() async {
    final e = _isEnglish;
    final chosen = widget.options.where((o) => _selected.contains(o.bodyKey)).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => SaTypeConfirmDialog(
        title: _t('ล้างข้อมูลหลัก', 'Clear master data'),
        message: [
          _t('ลบถาวร กู้คืนไม่ได้ ในฐานข้อมูล $_dbName:', 'Permanent, cannot be undone, in database $_dbName:'),
          for (final o in chosen) '• ${_t(o.titleTh, o.titleEn)}',
        ].join('\n'),
        extra: Text(
            _backupFirst ? _t('ระบบจะสำรองข้อมูลก่อน แล้วจึงล้าง', 'A backup runs first, then the data is cleared.') : _t('จะล้างโดยไม่สำรองข้อมูลก่อน', 'Clearing without a backup first.'),
            style: TextStyle(color: _backupFirst ? ImKit.ok : ImKit.amber)),
        word: _dbName,
        action: _t('ล้างข้อมูล', 'Clear'),
      ),
    );
    if (ok != true || !mounted) return;

    if (_backupFirst) {
      setState(() => _backingUp = true);
      final done = await (_bkKey.currentState?.backupAndWait() ?? Future.value(false));
      if (!mounted) return;
      setState(() => _backingUp = false);
      if (!done) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_t('สำรองข้อมูลไม่สำเร็จ — ยังไม่ได้ล้างข้อมูล', 'Backup failed — nothing was cleared')),
          backgroundColor: Colors.red,
        ));
        return;
      }
    }

    setState(() => _isExecuting = true);
    try {
      final headers = {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};
      final res = await http.delete(
        Uri.parse(widget.resetUrl),
        headers: headers,
        body: json.encode({for (final o in widget.options) o.bodyKey: _selected.contains(o.bodyKey)}),
      );
      if (!mounted) return;
      final data = json.decode(res.body);
      if (res.statusCode == 200) {
        final errors = (data['errors'] as Map?) ?? const {};
        if (errors.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_t('ดำเนินการสำเร็จ', 'Completed successfully')),
            backgroundColor: Colors.green[700],
            duration: const Duration(seconds: 4),
          ));
        } else {
          await _showErrors(errors);
        }
        _selected.clear();
        _auto.clear();
        await _loadCounts();
      } else {
        final msg = data['message'] ?? _t('เกิดข้อผิดพลาด', 'An error occurred');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e ? 'Failed: $msg' : 'ล้มเหลว: $msg'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 6),
        ));
        if (res.statusCode == 409) await _loadCounts();
      }
    } catch (ex) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_t('เกิดข้อผิดพลาด: $ex', 'Error: $ex')), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isExecuting = false);
    }
  }

  // ขั้นตอนที่ล้มเหลว (ส่วนใหญ่ติด FK เพราะข้อมูลหลักอื่นยังอ้างอิงอยู่) — ขั้นตอนอื่นที่สำเร็จถูกบันทึกแล้ว
  Future<void> _showErrors(Map errors) {
    final l = AppL10n(_isEnglish);
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          Icon(Icons.error_outline, color: Colors.orange[800]),
          const SizedBox(width: 8),
          Text(_t('บางรายการล้างไม่สำเร็จ', 'Some items were not cleared')),
        ]),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_t('รายการอื่นที่เลือกล้างเรียบร้อยแล้ว', 'The other selected items were cleared.')),
            const SizedBox(height: 8),
            for (final e in errors.entries)
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• ${e.key}: ${e.value}', style: const TextStyle(fontSize: 12))),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.close))],
      ),
    );
  }

  Widget _optionCard(MasterResetOption o) {
    final on = _selected.contains(o.bodyKey);
    final auto = _auto.contains(o.bodyKey);
    final impact = o.impact?.call(_counts, _isEnglish);
    return InkWell(
      onTap: _blocked ? null : () => _toggle(o),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: on ? const Color(0xFFFFF8F7) : Colors.white,
          border: Border.all(color: on ? ImKit.red : ImKit.line, width: on ? 1.4 : 1),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(on ? Icons.check_box : Icons.check_box_outline_blank, size: 18, color: _blocked ? Colors.grey : (on ? ImKit.red : ImKit.ink3)),
          const SizedBox(width: 8),
          Icon(o.icon, size: 18, color: _blocked ? Colors.grey : o.color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_t(o.titleTh, o.titleEn), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(o.subtitle(_counts, _isEnglish), style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
              if (auto) ...[
                const SizedBox(height: 3),
                Text(_t('เลือกให้อัตโนมัติ เพราะต้องล้างคู่กับข้อที่เลือก', 'Selected automatically — required by another selection'),
                    style: const TextStyle(fontSize: 11, color: ImKit.red, fontWeight: FontWeight.w600)),
              ],
              if (impact != null) ...[const SizedBox(height: 3), Text(impact, style: const TextStyle(fontSize: 11, color: ImKit.amber))],
              if (on && o.details.isNotEmpty) ...[
                const SizedBox(height: 4),
                for (final d in o.details) Text('• ${_t(d.$1, d.$2)}', style: TextStyle(fontSize: 11.5, color: o.color)),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    final e = _isEnglish;
    final n = NumberFormat('#,##0');
    final busyText = _backingUp ? _t('กำลังสำรองข้อมูล...', 'Backing up...') : (_isExecuting ? _t('กำลังล้างข้อมูล...', 'Clearing...') : null);
    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: ScreenTheme.of(context).bar,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), tooltip: _t('นับใหม่', 'Recount'), onPressed: _isExecuting || _backingUp ? null : _loadCounts),
          const SizedBox(width: 4),
        ],
      ),
      body: kPage(
        header: kHeaderBar(
          title: _t('ล้างข้อมูลหลัก', 'Clear master data'),
          badges: [
            ImKit.chip(_t('ผู้พัฒนาระบบเท่านั้น', 'Developers only'), ImKit.redSoft, ImKit.red),
            if (_dbName.isNotEmpty) Text('${_t('ฐานข้อมูล', 'database')} $_dbName', style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
          acts: const [],
          busy: _isExecuting || _backingUp,
        ),
        top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: ImKit.redSoft, border: Border.all(color: const Color(0xFFF3C0BB)), borderRadius: BorderRadius.circular(9)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.warning_amber_rounded, color: ImKit.red),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_t('ลบถาวร กู้คืนไม่ได้', 'Permanent — cannot be undone'), style: const TextStyle(fontWeight: FontWeight.bold, color: ImKit.red)),
                  const SizedBox(height: 2),
                  Text(_t(widget.descriptionTh, widget.descriptionEn), style: const TextStyle(fontSize: 12.5, color: ImKit.red)),
                  const SizedBox(height: 2),
                  Text(
                      _t('ธุรกรรมทุกโมดูลล้างที่หน้าจอ "ล้างธุรกรรมทุกโมดูล" — ต้องล้างธุรกรรมก่อน จึงจะล้างข้อมูลหลักที่หน้าจอนี้ได้',
                          'Transactions are cleared on the "Reset All Transactions" screen — clear them first before clearing master data here.'),
                      style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          kKpis([
            ImKpi(_t('ธุรกรรมในระบบ', 'Transactions in the system'), _counts == null ? '-' : n.format(_transactionsTotal),
                _blocked ? _t('ต้องเป็น 0 จึงล้างได้ · กดเพื่อไปหน้าล้างธุรกรรม', 'must be 0 to clear · tap to open transaction reset') : _t('ล้างข้อมูลหลักได้', 'master data can be cleared'),
                warn: _blocked,
                onTap: _blocked ? () => ImKit.openMenu(context, 'SaSystemResetScreen', 'ล้างธุรกรรมทุกโมดูล', 'Reset All Transactions', e) : null),
            ...?widget.kpis?.call(_counts, e),
          ], loading: _isLoadingCounts),
          const SizedBox(height: 8),
          SaBackupBeforeReset(key: _bkKey),
          if (_error != null) ...[const SizedBox(height: 8), Text(_error!, style: const TextStyle(color: ImKit.red))],
          if (_blocked) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: ImKit.goldSoft, border: Border.all(color: const Color(0xFFF1D58F)), borderRadius: BorderRadius.circular(8)),
              child: Text(
                _t('ยังมีธุรกรรมในระบบ ${n.format(_transactionsTotal)} รายการ — ล้างข้อมูลหลักไม่ได้จนกว่าจะล้างธุรกรรมที่หน้าจอ "ล้างธุรกรรมทุกโมดูล"',
                    '${n.format(_transactionsTotal)} transaction rows remain — master data cannot be cleared until transactions are cleared on the "Reset All Transactions" screen'),
                style: const TextStyle(color: ImKit.amber, fontSize: 12.5),
              ),
            ),
          ],
        ]),
        sections: [
          (
            0,
            '',
            kCard(
              title: _t('เลือกข้อมูลที่จะล้าง', 'Select data to clear'),
              count: _t('เรียงจากผลกระทบน้อยไปมาก', 'Ordered from least to most impact'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                LayoutBuilder(builder: (c, cons) {
                  final cols = cons.maxWidth >= 1000 ? 3 : (cons.maxWidth >= 620 ? 2 : 1);
                  final w = (cons.maxWidth - 8 * (cols - 1)) / cols;
                  return Wrap(spacing: 8, runSpacing: 8, children: [for (final o in widget.options) SizedBox(width: w, child: _optionCard(o))]);
                }),
                const SizedBox(height: 14),
                const Divider(height: 1, color: ImKit.line),
                const SizedBox(height: 12),
                Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 8, children: [
                  kCk(_t('สำรองข้อมูลก่อนล้าง', 'Back up before clearing'), _backupFirst, _blocked ? null : (v) => setState(() => _backupFirst = v)),
                  Text(_t('ยืนยันโดยพิมพ์ชื่อฐานข้อมูล "$_dbName"', 'Confirm by typing the database name "$_dbName"'), style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
                  ElevatedButton.icon(
                    onPressed: _canExecute ? _execute : null,
                    icon: busyText != null
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.delete_forever, size: 18),
                    label: Text(busyText ?? _t('ล้าง ${_selected.length} รายการ', 'Clear ${_selected.length} items')),
                    style: ElevatedButton.styleFrom(backgroundColor: ImKit.red, foregroundColor: Colors.white, disabledBackgroundColor: Colors.grey[300], minimumSize: const Size(0, 40)),
                  ),
                ]),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
