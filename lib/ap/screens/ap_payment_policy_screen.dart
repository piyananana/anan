import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../sa/services/sa_auth_service.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../services/ap_payment_policy_service.dart';

/// นโยบายการจ่าย — ระดับการควบคุม เล็ก/กลาง/ใหญ่ + เกณฑ์ยอดไม่ต้องอนุมัติ + ผู้จัดทำอนุมัติเองได้หรือไม่
/// (ข้อเสนอออกแบบการจ่ายชำระใหม่ เฟส 1, ผู้ใช้เลือก 2026-12-25 — ค่าเริ่มต้นระดับกลาง)
class ApPaymentPolicyScreen extends StatefulWidget {
  const ApPaymentPolicyScreen({super.key});

  @override
  State<ApPaymentPolicyScreen> createState() => _ApPaymentPolicyScreenState();
}

class _ApPaymentPolicyScreenState extends State<ApPaymentPolicyScreen> with ImMasterKit {
  final _service = ApPaymentPolicyService();
  final _maxCtrl = TextEditingController();
  final _holdCtrl = TextEditingController();
  static final _money = NumberFormat('#,##0.00');
  static final _dtFmt = DateFormat('dd/MM/yyyy HH:mm');

  bool _isEnglish = false;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _editing = false;

  ApPaymentPolicy? _policy;
  String _level = 'M';
  bool _self = false;
  bool _releaser = false;
  bool _bankApproval = false;
  List<ApPolicyUser> _releasers = [];

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => !_editing;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _maxCtrl.dispose();
    _holdCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final e = _isEnglish;
    setState(() => _isLoading = true);
    try {
      final p = await _service.fetch();
      _policy = p;
      _apply(p);
      _editing = false;
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e ? 'Error: $err' : 'เกิดข้อผิดพลาด: $err'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _apply(ApPaymentPolicy p) {
    _level = p.controlLevel;
    _self = p.allowSelfApprove;
    _maxCtrl.text = p.noApprovalMaxAmount == 0 ? '0' : _money.format(p.noApprovalMaxAmount);
    _releaser = p.requireReleaser;
    _bankApproval = p.bankChangeApproval;
    _holdCtrl.text = '${p.bankChangeHoldDays}';
    _releasers = [...p.releasers];
  }

  int get _holdDays => int.tryParse(_holdCtrl.text.trim()) ?? 0;

  double get _max => double.tryParse(_maxCtrl.text.replaceAll(',', '').trim()) ?? 0;

  // เลือกระดับ = ใช้ชุดค่าเริ่มต้นของระดับนั้น (ปรับรายข้อต่อได้)
  void _pickLevel(String lv) {
    final preset = _policy?.presets[lv];
    setState(() {
      _level = lv;
      if (preset != null) {
        _self = preset.self;
        _maxCtrl.text = preset.max == 0 ? '0' : _money.format(preset.max);
        _releaser = preset.releaser;
        _bankApproval = preset.bankApproval;
        _holdCtrl.text = '${preset.holdDays}';
      }
    });
  }

  Future<void> _save() async {
    final e = _isEnglish;
    final raw = _maxCtrl.text.replaceAll(',', '').trim();
    final v = double.tryParse(raw.isEmpty ? '0' : raw);
    if (v == null || v < 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e ? 'Enter a valid amount (0 or more)' : 'กรุณาระบุยอดเงินให้ถูกต้อง (0 ขึ้นไป)'), backgroundColor: Colors.red));
      return;
    }
    if (_releaser && _releasers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e ? 'Choose at least one releaser' : 'ต้องเลือกผู้ปล่อยจ่ายอย่างน้อย 1 คน'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _isSaving = true);
    try {
      final saved = await _savePolicy(ApPaymentPolicy(
        controlLevel: _level,
        noApprovalMaxAmount: v,
        allowSelfApprove: _self,
        requireReleaser: _releaser,
        bankChangeApproval: _bankApproval,
        bankChangeHoldDays: _bankApproval ? _holdDays.clamp(0, 90) : 0,
        releasers: _releasers,
      ));
      _policy = saved;
      _apply(saved);
      _editing = false;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Saved successfully' : 'บันทึกสำเร็จ')));
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e ? 'Save failed: $err' : 'บันทึกล้มเหลว: $err'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // บันทึกนโยบาย — อยู่ในหน้านี้เท่านั้น (permMap ผูก PUT กับเมนูนโยบายการจ่ายเมนูเดียว)
  Future<ApPaymentPolicy> _savePolicy(ApPaymentPolicy p) async {
    final auth = AuthService();
    final res = await http.put(Uri.parse('${AppConfig.apiAp}/ap_payment_policy'),
        headers: await auth.getAuthHeader(), body: jsonEncode(p.toJson()));
    if (res.statusCode == 200) return ApPaymentPolicy.fromJson(json.decode(res.body) as Map<String, dynamic>);
    if (res.statusCode == 401) {
      auth.logout();
      throw Exception('Unauthorized');
    }
    String msg = res.body;
    try {
      msg = (json.decode(res.body) as Map)['message']?.toString() ?? msg;
    } catch (_) {}
    throw Exception(msg);
  }

  // เพิ่มผู้ปล่อยจ่าย — เลือกจากผู้ใช้ที่ใช้งานอยู่
  Future<void> _addReleasers() async {
    final e = _isEnglish;
    List<ApPolicyUser> users;
    try {
      users = await _service.fetchUsers();
    } catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$err'), backgroundColor: Colors.red));
      return;
    }
    if (!mounted) return;
    final have = _releasers.map((r) => r.id).toSet();
    final picked = await showDialog<List<ApPolicyUser>>(
      context: context,
      builder: (ctx) => _UserPickDialog(users: users.where((u) => !have.contains(u.id)).toList(), isEnglish: e),
    );
    if (picked == null || picked.isEmpty) return;
    setState(() => _releasers = [..._releasers, ...picked]..sort((a, b) => a.userName.compareTo(b.userName)));
  }

  void _cancel() {
    final p = _policy;
    setState(() {
      if (p != null) _apply(p);
      _editing = false;
    });
  }

  String _levelName(String lv, bool e) => switch (lv) {
        'S' => e ? 'Small' : 'เล็ก',
        'L' => e ? 'Large' : 'ใหญ่',
        _ => e ? 'Medium' : 'กลาง',
      };

  String _levelFor(String lv, bool e) => switch (lv) {
        'S' => e ? 'Accounting team of 1-3 people. Pay invoice by invoice; approve only large amounts.' : 'ฝ่ายบัญชี 1-3 คน จ่ายรายใบ อนุมัติเฉพาะยอดสูง',
        'L' => e
            ? 'Separate accounting and finance teams. Multi-step approval by amount; the preparer never approves.'
            : 'แยกฝ่ายบัญชีกับฝ่ายการเงิน อนุมัติหลายขั้นตามวงเงิน ผู้จัดทำอนุมัติเองไม่ได้',
        _ => e
            ? 'A chief accountant or manager approves. Every payment is approved; the preparer never approves.'
            : 'มีหัวหน้าบัญชีหรือผู้จัดการอนุมัติ อนุมัติทุกใบ ผู้จัดทำอนุมัติเองไม่ได้',
      };

  Widget _levelCard(String lv, bool e) {
    final on = _level == lv;
    final theme = ScreenTheme.of(context);
    final preset = _policy?.presets[lv];
    final presetText = preset == null
        ? ''
        : [
            preset.max > 0
                ? (e ? 'No approval up to ${_money.format(preset.max)}' : 'ไม่ต้องอนุมัติถ้าไม่เกิน ${_money.format(preset.max)}')
                : (e ? 'Approve every payment' : 'อนุมัติทุกใบ'),
            preset.self ? (e ? 'preparer may approve' : 'ผู้จัดทำอนุมัติเองได้') : (e ? 'preparer may not approve' : 'ผู้จัดทำอนุมัติเองไม่ได้'),
            if (preset.releaser) e ? 'separate releaser' : 'แยกผู้ปล่อยจ่าย',
            if (preset.bankApproval)
              e ? 'vendor bank change approval, ${preset.holdDays}-day hold' : 'เปลี่ยนบัญชีผู้ขายต้องอนุมัติ พักโอน ${preset.holdDays} วัน',
          ].join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: _editing ? () => _pickLevel(lv) : null,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: on ? theme.soft : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: on ? theme.ink : ImKit.line, width: on ? 2 : 1),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(on ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 18, color: on ? theme.ink : ImKit.ink3),
            const SizedBox(width: 6),
            Text(_levelName(lv, e), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            if (lv == 'M') ...[const SizedBox(width: 8), ImKit.chip(e ? 'Default' : 'ค่าเริ่มต้น', ImKit.blueSoft, ImKit.blue)],
          ]),
          const SizedBox(height: 6),
          Text(_levelFor(lv, e), style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
          if (presetText.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(presetText, style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
          ],
        ]),
      ),
    );
  }

  Widget _buildLevelCard(bool e) => kCard(
        title: e ? 'Control level' : 'ระดับการควบคุม',
        count: _editing
            ? (e ? 'Choosing a level fills in its defaults below' : 'เลือกระดับแล้วระบบใส่ค่าเริ่มต้นให้ ปรับรายข้อต่อได้')
            : null,
        child: LayoutBuilder(builder: (c, cons) {
          final cards = [for (final lv in const ['S', 'M', 'L']) _levelCard(lv, e)];
          if (cons.maxWidth < 640) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final w in cards) Padding(padding: const EdgeInsets.only(bottom: 8), child: w),
            ]);
          }
          return IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < cards.length; i++) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: cards[i])],
            ]),
          );
        }),
      );

  Widget _buildApprovalCard(bool e) {
    final ro = kitReadOnly;
    return kCard(
      title: e ? 'Approval rules' : 'กฎการอนุมัติ',
      child: kGroups([
        kGroup(1, e ? 'Single payments' : 'ใบจ่ายชำระรายใบ', ImKit.gDoc, [
          kRow([
            TextField(
              controller: _maxCtrl,
              readOnly: ro,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: ImKit.font, fontFeatures: [FontFeature.tabularFigures()]),
              decoration: kDec(e ? 'Post without approval when net payment is at most' : 'Post ได้โดยไม่ต้องอนุมัติ ถ้ายอดจ่ายสุทธิไม่เกิน',
                  editable: !ro),
              onChanged: (_) => setState(() {}),
            ),
          ]),
          kNote(
              _max > 0
                  ? (e
                      ? 'Payments up to ${_money.format(_max)} (base currency, after WHT and deductions) can be posted straight away. Larger payments need approval as before.'
                      : 'ใบจ่ายชำระยอดจ่ายสุทธิ (สกุลเงินหลัก หลังหัก ณ ที่จ่ายและหักต่างๆ) ไม่เกิน ${_money.format(_max)} Post ได้ทันที ยอดที่สูงกว่าต้องขออนุมัติเหมือนเดิม')
                  : (e
                      ? '0 = every payment needs approval, unless it references a posted payment notice or an approved payment run.'
                      : '0 = ใบจ่ายชำระต้องขออนุมัติทุกใบ ยกเว้นอ้างอิงใบแจ้งชำระที่ Post แล้ว หรือใบขออนุมัติจ่ายที่อนุมัติแล้ว'),
              color: ImKit.ink2),
        ]),
        kGroup(2, e ? 'Who may approve' : 'ผู้อนุมัติ', ImKit.gParty, [
          kChecks([
            kCk(e ? 'The preparer may approve their own document' : 'ผู้จัดทำอนุมัติเอกสารของตัวเองได้', _self,
                ro ? null : (v) => setState(() => _self = v)),
          ]),
          kNote(
              _self
                  ? (e
                      ? 'The preparer stays in the approval queue when they are a menu approver.'
                      : 'ถ้าผู้จัดทำเป็นผู้อนุมัติของเมนูด้วย ระบบให้อนุมัติเอกสารของตัวเองได้')
                  : (e
                      ? 'The preparer is left out of the approval queue. If they are the only approver, sending for approval is refused. Applies to AP transactions (payment notice / payment), payment runs and bulk payments.'
                      : 'ระบบตัดผู้จัดทำออกจากคิวอนุมัติ ถ้าผู้อนุมัติมีเพียงผู้จัดทำ จะส่งขออนุมัติไม่ได้ ใช้กับธุรกรรมเจ้าหนี้ (ใบแจ้งชำระ/ใบจ่ายชำระ) ใบขออนุมัติจ่าย และจ่ายชำระทีละหลายราย'),
              color: ImKit.ink2),
        ]),
      ]),
    );
  }

  Widget _buildReleaseCard(bool e) {
    final ro = kitReadOnly;
    return kCard(
      title: e ? 'Release and vendor bank accounts' : 'การปล่อยจ่ายและบัญชีผู้ขาย',
      child: kGroups([
        kGroup(3, e ? 'Releaser' : 'ผู้ปล่อยจ่าย', ImKit.gParty, [
          kChecks([
            kCk(e ? 'A separate releaser must send approved payment runs for payment' : 'ต้องมีผู้ปล่อยจ่ายแยก (ส่งชำระใบขออนุมัติจ่ายที่อนุมัติแล้ว)', _releaser,
                ro ? null : (v) => setState(() => _releaser = v)),
          ]),
          if (_releaser) ...[
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final u in _releasers)
                InputChip(
                  label: Text(u.label, style: const TextStyle(fontSize: 12.5)),
                  onDeleted: ro ? null : () => setState(() => _releasers = _releasers.where((x) => x.id != u.id).toList()),
                ),
              if (_releasers.isEmpty)
                Text(e ? 'No releaser yet' : 'ยังไม่มีผู้ปล่อยจ่าย', style: const TextStyle(fontSize: 12.5, color: ImKit.red)),
              if (!ro)
                TextButton.icon(
                  onPressed: _addReleasers,
                  icon: const Icon(Icons.person_add_alt, size: 18),
                  label: Text(e ? 'Add releaser' : 'เพิ่มผู้ปล่อยจ่าย'),
                ),
            ]),
          ],
          kNote(
              _releaser
                  ? (e
                      ? 'Only the people listed can send approved payment runs for payment and create or cancel bank files, and never for a run they prepared or approved.'
                      : 'เฉพาะผู้ที่อยู่ในรายชื่อเท่านั้นที่ส่งชำระใบขออนุมัติจ่ายที่อนุมัติแล้ว และสร้าง/ยกเลิกไฟล์โอนได้ โดยต้องไม่ใช่ผู้จัดทำหรือผู้อนุมัติของใบนั้น')
                  : (e
                      ? 'Anyone with access can send an approved payment run for payment.'
                      : 'ผู้มีสิทธิ์เมนูส่งชำระใบขออนุมัติจ่ายที่อนุมัติแล้วได้'),
              color: ImKit.ink2),
        ]),
        kGroup(4, e ? 'Vendor bank account changes' : 'เปลี่ยนบัญชีรับเงินของผู้ขาย', ImKit.gDoc, [
          kChecks([
            kCk(e ? 'A change needs approval by someone else' : 'เปลี่ยนบัญชีต้องให้ผู้อื่นอนุมัติ', _bankApproval,
                ro ? null : (v) => setState(() => _bankApproval = v)),
          ]),
          if (_bankApproval)
            kRow([
              TextField(
                controller: _holdCtrl,
                readOnly: ro,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: ImKit.font),
                decoration: kDec(e ? 'Hold transfers to the new account for (days)' : 'พักการโอนเข้าบัญชีใหม่ (วัน) หลังอนุมัติ', editable: !ro),
                onChanged: (_) => setState(() {}),
              ),
            ]),
          kNote(
              _bankApproval
                  ? (e
                      ? 'Until approved, and for $_holdDays day(s) after, transfers to that vendor are blocked. Cheques and cash are not affected. Rejecting restores the old account.'
                      : 'ระหว่างรออนุมัติ และอีก $_holdDays วันหลังอนุมัติ โอนเงินให้ผู้ขายรายนั้นไม่ได้ (เช็ค/เงินสดจ่ายได้) ถ้าไม่อนุมัติ ระบบคืนบัญชีเดิมให้')
                  : (e
                      ? 'Changes take effect immediately. Every change is still logged in Payment Release Center.'
                      : 'เปลี่ยนแล้วใช้ได้ทันที ระบบยังเก็บประวัติทุกครั้งในหน้า "ศูนย์ปล่อยจ่าย"'),
              color: ImKit.ink2),
        ]),
      ]),
    );
  }

  Widget? _kpis(bool e) {
    final p = _policy;
    if (p == null) return null;
    return kKpis([
      ImKpi(e ? 'Control level' : 'ระดับการควบคุม', _levelName(p.controlLevel, e), e ? 'saved setting' : 'ค่าที่บันทึกไว้'),
      ImKpi(e ? 'No approval up to' : 'ไม่ต้องอนุมัติถ้าไม่เกิน', p.noApprovalMaxAmount > 0 ? _money.format(p.noApprovalMaxAmount) : '-',
          p.noApprovalMaxAmount > 0 ? (e ? 'single payments' : 'ใบจ่ายชำระรายใบ') : (e ? 'every payment is approved' : 'อนุมัติทุกใบ')),
      ImKpi(e ? 'Preparer approves own' : 'ผู้จัดทำอนุมัติเอง', p.allowSelfApprove ? (e ? 'Allowed' : 'ได้') : (e ? 'Not allowed' : 'ไม่ได้'),
          e ? 'all AP payment approvals' : 'ทุกเอกสารอนุมัติจ่าย AP'),
      ImKpi(e ? 'Last changed' : 'แก้ไขล่าสุด', p.updatedAt == null ? '-' : _dtFmt.format(p.updatedAt!),
          p.updatedBy ?? (e ? 'system default' : 'ค่าเริ่มต้นของระบบ')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final canEdit = MenuScope.of(context)?.canEdit ?? true;

    Widget body;
    if (_isLoading && _policy == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      final acts = _editing
          ? [
              DocBarAction(e ? 'Cancel' : 'ยกเลิก', _isSaving ? null : _cancel, fg: ScreenTheme.of(context).ink),
              DocBarAction(_isSaving ? (e ? 'Saving...' : 'กำลังบันทึก...') : (e ? 'Save' : 'บันทึก'), _isSaving ? null : _save,
                  fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
            ]
          : [
              if (canEdit)
                DocBarAction(e ? 'Edit' : 'แก้ไข', () => setState(() => _editing = true),
                    fg: Colors.white, bg: ScreenTheme.of(context).ink, primary: true),
            ];
      body = kPage(
        header: kHeaderBar(
          title: e ? 'Payment policy' : 'นโยบายการจ่าย',
          badges: [
            if (_editing) kEditingBadge(),
            ImKit.chip('${e ? 'Level' : 'ระดับ'} ${_levelName(_level, e)}', ImKit.blueSoft, ImKit.blue),
          ],
          acts: acts,
          busy: _isSaving,
        ),
        top: _kpis(e),
        sections: [
          (0, e ? 'Level' : 'ระดับ', _buildLevelCard(e)),
          (1, e ? 'Approval' : 'การอนุมัติ', _buildApprovalCard(e)),
          (2, e ? 'Release' : 'ปล่อยจ่าย', _buildReleaseCard(e)),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: ScreenTheme.of(context).bar,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: e ? 'Refresh' : 'รีเฟรช',
            onPressed: _isSaving
                ? null
                : () async {
                    if (_editing && !await confirmDiscardChanges(context, e)) return;
                    _load();
                  },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: body,
    );
  }
}

/// เลือกผู้ใช้หลายคน (ผู้ปล่อยจ่าย)
class _UserPickDialog extends StatefulWidget {
  final List<ApPolicyUser> users;
  final bool isEnglish;
  const _UserPickDialog({required this.users, required this.isEnglish});

  @override
  State<_UserPickDialog> createState() => _UserPickDialogState();
}

class _UserPickDialogState extends State<_UserPickDialog> {
  String _q = '';
  final Set<int> _sel = {};

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final q = _q.toLowerCase();
    final rows = widget.users.where((u) => q.isEmpty || u.label.toLowerCase().contains(q)).toList();
    return AlertDialog(
      title: Text(e ? 'Add releasers' : 'เพิ่มผู้ปล่อยจ่าย'),
      content: SizedBox(
        width: 460,
        height: 420,
        child: Column(children: [
          TextField(
            autofocus: true,
            decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search, size: 20),
                hintText: e ? 'Search user name' : 'ค้นหาชื่อผู้ใช้',
                isDense: true,
                border: const OutlineInputBorder()),
            onChanged: (v) => setState(() => _q = v.trim()),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: rows.length,
              itemBuilder: (_, i) {
                final u = rows[i];
                return CheckboxListTile(
                  dense: true,
                  value: _sel.contains(u.id),
                  title: Text(u.userName, style: const TextStyle(fontSize: 13.5)),
                  subtitle: u.fullName.trim().isEmpty ? null : Text(u.fullName, style: const TextStyle(fontSize: 12)),
                  onChanged: (v) => setState(() => v == true ? _sel.add(u.id) : _sel.remove(u.id)),
                );
              },
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(e ? 'Cancel' : 'ยกเลิก')),
        ElevatedButton(
          onPressed: _sel.isEmpty ? null : () => Navigator.pop(context, widget.users.where((u) => _sel.contains(u.id)).toList()),
          child: Text(e ? 'Add ${_sel.length}' : 'เพิ่ม ${_sel.length} คน'),
        ),
      ],
    );
  }
}
