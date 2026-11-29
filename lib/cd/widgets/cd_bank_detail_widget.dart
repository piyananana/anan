// lib/cd/widgets/cd_bank_detail_widget.dart — ธนาคารและสาขา แบบ B ของ IM (user 2026-11-29)
//   แถบหัว + ตัวเลขสรุป (สาขาธนาคาร บัญชีของบริษัท เช็คลงวันที่ล่วงหน้าที่ถืออยู่) + ลิงก์ข้ามส่วน
//   ส่วน: ข้อมูลธนาคาร / สาขาธนาคาร (ตาราง กดแถว = แก้ไข, บันทึกทันทีแยกจากฟอร์ม) / บัญชีธนาคารของบริษัท
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../models/cd_bank.dart';
import '../models/cd_bank_branch.dart';
import '../models/cd_master_summary.dart';
import '../services/cd_bank_branch_service.dart';
import '../services/cd_bank_service.dart';
import 'cd_master_base.dart';

class BankDetailWidget extends StatefulWidget {
  final Mode mode;
  final Bank? selected;
  final Future<void> Function(Bank) onSubmit;
  final VoidCallback onCancel;
  final bool isPlaceholder;
  final int requestSeq;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final bool canEditBranches;

  const BankDetailWidget({
    super.key,
    required this.mode,
    this.selected,
    required this.onSubmit,
    required this.onCancel,
    this.isPlaceholder = false,
    this.requestSeq = 0,
    this.onEdit,
    this.onDelete,
    this.canEditBranches = true,
  });

  @override
  State<BankDetailWidget> createState() => BankDetailWidgetState();
}

class BankDetailWidgetState extends State<BankDetailWidget> with ImMasterKit implements CdDirtyCheck {
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _code = TextEditingController();
  final _short = TextEditingController();
  final _nameTh = TextEditingController();
  final _nameEn = TextEditingController();
  final _swift = TextEditingController();
  bool _isActive = true;
  bool _isSaving = false;
  String _snapshot = '';

  List<BankBranch> _branches = [];
  bool _branchLoading = false;
  CdBankSummary? _summary;
  bool _summaryLoading = false;
  int? _loadedFor;

  @override
  bool get isDirty => !kitReadOnly && !widget.isPlaceholder && _fingerprint() != _snapshot;

  @override
  void initState() {
    super.initState();
    _apply();
    _load();
  }

  @override
  void didUpdateWidget(covariant BankDetailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected && widget.mode == oldWidget.mode && widget.requestSeq == oldWidget.requestSeq) return;
    final same = widget.selected?.id != null && widget.selected?.id == oldWidget.selected?.id;
    _apply();
    if (!same) _loadedFor = null;
    _load(force: same && widget.mode == Mode.view);
    kScrollTop();
  }

  @override
  void dispose() {
    for (final c in [_code, _short, _nameTh, _nameEn, _swift]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final d = widget.mode == Mode.add ? null : widget.selected;
    _code.text = d?.bankCode ?? '';
    _short.text = d?.shortName ?? '';
    _nameTh.text = d?.bankNameThai ?? '';
    _nameEn.text = d?.bankNameEng ?? '';
    _swift.text = d?.swiftCode ?? '';
    _isActive = d?.isActive ?? true;
    _snapshot = widget.mode == Mode.add ? '' : _fingerprint();
  }

  Future<void> _load({bool force = false}) async {
    final id = widget.mode == Mode.add ? null : widget.selected?.id;
    if (id == null) {
      _branches = [];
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
      final b = await BankBranchService().fetchRows(bankId: id);
      if (mounted && _loadedFor == id) setState(() => _branches = b..sort((x, y) => (x.branchCode ?? '').compareTo(y.branchCode ?? '')));
    } catch (_) {}
    if (mounted) setState(() => _branchLoading = false);
    try {
      final s = await BankService().fetchSummary(id);
      if (mounted && _loadedFor == id) setState(() => _summary = s);
    } catch (_) {}
    if (mounted) setState(() => _summaryLoading = false);
  }

  Bank _build() => Bank(
        id: widget.mode == Mode.add ? null : widget.selected?.id,
        bankCode: _code.text.trim().toUpperCase(),
        bankNameThai: _nameTh.text.trim(),
        bankNameEng: _nameEn.text.trim(),
        shortName: _short.text.trim().isEmpty ? null : _short.text.trim(),
        swiftCode: _swift.text.trim().isEmpty ? null : _swift.text.trim().toUpperCase(),
        isActive: _isActive,
      );

  String _fingerprint() {
    try {
      return jsonEncode(_build().toJson());
    } catch (_) {
      return '';
    }
  }

  Future<void> _submit() async {
    final e = _isEnglish;
    String? err;
    if (_code.text.trim().isEmpty) {
      err = e ? 'Please enter the bank code' : 'โปรดระบุรหัสธนาคาร';
    } else if (_nameTh.text.trim().isEmpty) {
      err = e ? 'Please enter the Thai name' : 'โปรดระบุชื่อ (ไทย)';
    } else if (_nameEn.text.trim().isEmpty) {
      err = e ? 'Please enter the English name' : 'โปรดระบุชื่อ (อังกฤษ)';
    }
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), backgroundColor: Colors.red));
      return;
    }
    setState(() => _isSaving = true);
    try {
      await widget.onSubmit(_build());
    } catch (ex) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${e ? 'An error occurred' : 'เกิดข้อผิดพลาด'}: ${ex.toString().replaceFirst('Exception: ', '')}'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // ─── สาขาธนาคาร (บันทึกทันที) ──────────────────────────────────────────────────
  Future<void> _editBranch({BankBranch? existing}) async {
    final bankId = widget.selected?.id;
    if (bankId == null) return;
    final e = _isEnglish;
    final code = TextEditingController(text: existing?.branchCode ?? '');
    final name = TextEditingController(text: existing?.branchName ?? '');
    final addr = TextEditingController(text: existing?.branchAddress ?? '');
    var active = existing?.isActive ?? true;
    InputDecoration dec(String l) => InputDecoration(labelText: l, isDense: true, border: const OutlineInputBorder());
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDlg) {
        return AlertDialog(
          title: Text(existing == null ? (e ? 'Add bank branch' : 'เพิ่มสาขาธนาคาร') : (e ? 'Edit bank branch' : 'แก้ไขสาขาธนาคาร')),
          content: SizedBox(
            width: 400,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: code, decoration: dec(e ? 'Branch code' : 'รหัสสาขา')),
              const SizedBox(height: 10),
              TextField(controller: name, autofocus: true, decoration: dec(e ? 'Branch name *' : 'ชื่อสาขา *')),
              const SizedBox(height: 10),
              TextField(controller: addr, maxLines: 2, decoration: dec(e ? 'Address' : 'ที่อยู่สาขา')),
              const SizedBox(height: 6),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: active,
                title: Text(e ? 'Active' : 'ใช้งาน'),
                onChanged: (v) => setDlg(() => active = v ?? true),
              ),
            ]),
          ),
          actions: [
            if (existing != null) TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: Text(e ? 'Delete' : 'ลบ', style: const TextStyle(color: Colors.red))),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty) return;
                Navigator.pop(ctx, 'save');
              },
              child: Text(e ? 'Save' : 'บันทึก'),
            ),
          ],
        );
      }),
    );
    final row = BankBranch(
      id: existing?.id,
      bankId: bankId,
      branchCode: code.text.trim().isEmpty ? null : code.text.trim(),
      branchName: name.text.trim(),
      branchAddress: addr.text.trim().isEmpty ? null : addr.text.trim(),
      isActive: active,
    );
    for (final c in [code, name, addr]) {
      c.dispose();
    }
    if (r == null || !mounted) return;
    final svc = BankBranchService();
    try {
      if (r == 'delete') {
        await svc.deleteRow(existing!.id!);
      } else if (existing == null) {
        await svc.addRow(row);
      } else {
        await svc.updateRow(row);
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r == 'delete' ? (e ? 'Branch deleted' : 'ลบสาขาแล้ว') : (e ? 'Branch saved' : 'บันทึกสาขาแล้ว'))));
      _load(force: true);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
  }

  Widget _mainCard() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    return kCard(
      title: e ? 'Bank details' : 'ข้อมูลธนาคาร',
      trailing: kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Main' : 'ข้อมูลหลัก', ImKit.gDoc, [
          kRow([
            kTxt(e ? 'Bank code *' : 'รหัสธนาคาร *', _code, editable: widget.mode == Mode.add, cap: TextCapitalization.characters),
            kTxt(e ? 'Short name' : 'ชื่อย่อ', _short),
          ]),
          kTxt(e ? 'Name (TH) *' : 'ชื่อ (ไทย) *', _nameTh),
          kTxt(e ? 'Name (EN) *' : 'ชื่อ (อังกฤษ) *', _nameEn),
          kRow([
            kTxt('SWIFT', _swift, cap: TextCapitalization.characters),
            kChecks([kCk(e ? 'Active' : 'ใช้งาน', _isActive, ro ? null : (v) => setState(() => _isActive = v))]),
          ]),
        ]),
      ]),
    );
  }

  Widget _branchesCard() {
    final e = _isEnglish;
    final can = widget.canEditBranches;
    return kCard(
      title: e ? 'Bank branches (${_branches.length})' : 'สาขาธนาคาร (${_branches.length})',
      count: can ? (e ? 'Tap a row to edit · saved immediately' : 'กดที่แถวเพื่อแก้ไข · บันทึกทันที') : null,
      trailing: can ? kGhost(e ? 'Branch' : 'สาขา', Icons.add, () => _editBranch()) : null,
      padding: EdgeInsets.zero,
      child: _branchLoading && _branches.isEmpty
          ? const Padding(padding: EdgeInsets.all(14), child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))))
          : kTable(
              [KCol(e ? 'Code' : 'รหัสสาขา', 2), KCol(e ? 'Branch name' : 'ชื่อสาขา', 5), KCol(e ? 'Address' : 'ที่อยู่', 7), KCol(e ? 'Status' : 'สถานะ', 2)],
              [
                for (final b in _branches)
                  [
                    kCell(b.branchCode ?? '', mono: true),
                    kCell(b.branchName),
                    kCell(b.branchAddress ?? ''),
                    ImKit.activeChip(b.isActive, e),
                  ],
              ],
              onTap: can ? [for (final b in _branches) () => _editBranch(existing: b)] : null,
              minWidth: 600,
              empty: e ? 'No branches yet' : 'ยังไม่มีสาขาธนาคาร',
            ),
    );
  }

  String _acctType(String? t, bool e) => switch (t) {
        'SAVING' => e ? 'Saving' : 'ออมทรัพย์',
        'CURRENT' => e ? 'Current' : 'กระแสรายวัน',
        'FIXED' => e ? 'Fixed' : 'ฝากประจำ',
        _ => t ?? '',
      };

  Widget _accountsCard() {
    final e = _isEnglish;
    final s = _summary;
    final list = s?.accounts ?? const <CdBankAccountRef>[];
    return kCard(
      title: e ? 'Company bank accounts at this bank (${list.length})' : 'บัญชีธนาคารของบริษัทที่ธนาคารนี้ (${list.length})',
      count: e ? 'Read-only' : 'อ่านอย่างเดียว',
      trailing: kGhost(e ? 'Bank accounts' : 'ไปหน้าเลขที่บัญชีธนาคาร', Icons.open_in_new,
          () => ImKit.openMenu(context, 'CmBankAccountScreen', 'เลขที่บัญชีธนาคาร', 'Bank Account No.', e)),
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Code' : 'รหัส', 3), KCol(e ? 'Account name' : 'ชื่อบัญชี', 6), KCol(e ? 'Account no.' : 'เลขที่บัญชี', 4), KCol(e ? 'Type' : 'ประเภท', 4)],
        [
          for (final a in list)
            [
              kCell(a.code, mono: true, color: a.isActive ? null : ImKit.ink3),
              kCell(a.name(e), color: a.isActive ? null : ImKit.ink3),
              kCell(a.number ?? '', mono: true),
              kCell([_acctType(a.accountType, e), if (a.isCheck) (e ? 'cheque' : 'เช็ค')].join(' · ')),
            ],
        ],
        minWidth: 640,
        empty: _summaryLoading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? 'The company has no account at this bank' : 'บริษัทยังไม่มีบัญชีที่ธนาคารนี้'),
      ),
    );
  }

  Widget _kpis() {
    final e = _isEnglish;
    final s = _summary;
    if (s == null) return kKpis(const [], loading: _summaryLoading);
    return kKpis([
      ImKpi(e ? 'Bank branches' : 'สาขาธนาคาร', '${_branches.length}', e ? '${_branches.where((b) => b.isActive).length} active' : 'ใช้งาน ${_branches.where((b) => b.isActive).length}'),
      ImKpi(e ? 'Company accounts' : 'บัญชีของบริษัท', '${s.accounts.length}', e ? '${s.accounts.where((a) => a.isCheck).length} cheque' : 'ใช้เช็ค ${s.accounts.where((a) => a.isCheck).length}'),
      ImKpi(e ? 'Post-dated cheques held' : 'เช็คลงวันที่ล่วงหน้าที่ถืออยู่', '${s.pdcHoldingCount}', NumberFormat('#,##0.00').format(s.pdcHoldingAmount),
          onTap: () => ImKit.openMenu(context, 'CmPostDatedCheckScreen', 'ติดตามสถานะเช็คล่วงหน้า', 'Post-dated Cheques', e)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    if (widget.isPlaceholder) {
      return kPlaceholder(Icons.account_balance_outlined, e ? 'Select a bank on the left, or press "Add bank"' : 'เลือกธนาคารจากรายการด้านซ้าย หรือกด "เพิ่มธนาคาร"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final saved = !isAdd && widget.selected?.id != null;
    final name = e && _nameEn.text.trim().isNotEmpty ? _nameEn.text.trim() : _nameTh.text.trim();
    return kPage(
      header: kHeaderBar(
        code: isAdd ? null : widget.selected?.bankCode,
        title: isAdd ? (e ? 'New bank' : 'ธนาคารใหม่') : name,
        badges: [
          if (!isAdd) ImKit.activeChip(_isActive, e),
          if (_swift.text.trim().isNotEmpty) Text('SWIFT ${_swift.text.trim()}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
          if (!ro) kEditingBadge(),
        ],
        busy: _isSaving,
        acts: kStdActs(saving: _isSaving, onEdit: widget.onEdit, onDelete: widget.onDelete, onClose: widget.onCancel, onCancel: widget.onCancel, onSave: _submit),
      ),
      top: saved ? _kpis() : null,
      sections: [
        (0, e ? 'Main' : 'ข้อมูลหลัก', _mainCard()),
        if (saved) (1, e ? 'Branches' : 'สาขาธนาคาร', _branchesCard()),
        if (saved) (2, e ? 'Company accounts' : 'บัญชีของบริษัท', _accountsCard()),
      ],
    );
  }
}
