// lib/cd/widgets/cd_business_type_detail_widget.dart — ประเภทธุรกิจ แบบ B ของ IM (user 2026-11-29)
//   แถบหัว + ตัวเลขสรุป (ลูกค้า / ผู้ขาย) + ข้อมูลประเภทธุรกิจ + ตารางลูกค้าและผู้ขายในประเภทนี้
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../models/cd_business_type.dart';
import '../models/cd_master_summary.dart';
import '../services/cd_business_type_service.dart';
import 'cd_master_base.dart';

class BusinessTypeDetailWidget extends StatefulWidget {
  final Mode mode;
  final BusinessType? selected;
  final Future<void> Function(BusinessType) onSubmit;
  final VoidCallback onCancel;
  final bool isPlaceholder;
  final int requestSeq;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const BusinessTypeDetailWidget({
    super.key,
    required this.mode,
    this.selected,
    required this.onSubmit,
    required this.onCancel,
    this.isPlaceholder = false,
    this.requestSeq = 0,
    this.onEdit,
    this.onDelete,
  });

  @override
  State<BusinessTypeDetailWidget> createState() => BusinessTypeDetailWidgetState();
}

class BusinessTypeDetailWidgetState extends State<BusinessTypeDetailWidget> with ImMasterKit implements CdDirtyCheck {
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _code = TextEditingController();
  final _nameTh = TextEditingController();
  final _nameEn = TextEditingController();
  final _desc = TextEditingController();
  bool _isActive = true;
  bool _isSaving = false;
  String _snapshot = '';
  CdBusinessTypeSummary? _summary;
  bool _summaryLoading = false;
  int? _summaryFor;

  @override
  bool get isDirty => !kitReadOnly && !widget.isPlaceholder && _fingerprint() != _snapshot;

  @override
  void initState() {
    super.initState();
    _apply();
    _loadSummary();
  }

  @override
  void didUpdateWidget(covariant BusinessTypeDetailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected && widget.mode == oldWidget.mode && widget.requestSeq == oldWidget.requestSeq) return;
    final same = widget.selected?.id != null && widget.selected?.id == oldWidget.selected?.id;
    _apply();
    if (!same) _summaryFor = null;
    _loadSummary(force: same && widget.mode == Mode.view);
    kScrollTop();
  }

  @override
  void dispose() {
    for (final c in [_code, _nameTh, _nameEn, _desc]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final d = widget.mode == Mode.add ? null : widget.selected;
    _code.text = d?.businessTypeCode ?? '';
    _nameTh.text = d?.businessTypeNameThai ?? '';
    _nameEn.text = d?.businessTypeNameEng ?? '';
    _desc.text = d?.description ?? '';
    _isActive = d?.isActive ?? true;
    _snapshot = widget.mode == Mode.add ? '' : _fingerprint();
  }

  Future<void> _loadSummary({bool force = false}) async {
    final id = widget.mode == Mode.add ? null : widget.selected?.id;
    if (id == null) {
      _summary = null;
      _summaryFor = null;
      return;
    }
    if (!force && _summaryFor == id && _summary != null) return;
    _summaryFor = id;
    _summaryLoading = true;
    try {
      final s = await BusinessTypeService().fetchSummary(id);
      if (mounted && _summaryFor == id) setState(() => _summary = s);
    } catch (_) {
      if (mounted && _summaryFor == id) setState(() => _summary = null);
    }
    if (mounted && _summaryFor == id) setState(() => _summaryLoading = false);
  }

  BusinessType _build() => BusinessType(
        id: widget.mode == Mode.add ? null : widget.selected?.id,
        businessTypeCode: _code.text.trim().toUpperCase(),
        businessTypeNameThai: _nameTh.text.trim(),
        businessTypeNameEng: _nameEn.text.trim(),
        description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
        isActive: _isActive,
      );

  String _fingerprint() {
    try {
      final j = _build().toJson()..removeWhere((k, _) => k.endsWith('_at') || k.endsWith('_by'));
      return jsonEncode(j);
    } catch (_) {
      return '';
    }
  }

  Future<void> _submit() async {
    final e = _isEnglish;
    String? err;
    if (_code.text.trim().isEmpty) {
      err = e ? 'Please enter the code' : 'โปรดระบุรหัส';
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

  Widget _mainCard() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    return kCard(
      title: e ? 'Business type details' : 'ข้อมูลประเภทธุรกิจ',
      trailing: kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Main' : 'ข้อมูลหลัก', ImKit.gDoc, [
          kTxt(e ? 'Code *' : 'รหัส *', _code, editable: widget.mode == Mode.add, cap: TextCapitalization.characters),
          kTxt(e ? 'Name (TH) *' : 'ชื่อ (ไทย) *', _nameTh),
          kTxt(e ? 'Name (EN) *' : 'ชื่อ (อังกฤษ) *', _nameEn),
          kTxt(e ? 'Description' : 'คำอธิบาย', _desc),
          kChecks([kCk(e ? 'Active' : 'ใช้งาน', _isActive, ro ? null : (v) => setState(() => _isActive = v))]),
        ]),
      ]),
    );
  }

  Widget _partiesCard() {
    final e = _isEnglish;
    final s = _summary;
    if (s == null) {
      return kCard(
          title: e ? 'Customers and vendors' : 'ลูกค้าและผู้ขายในประเภทนี้',
          child: _summaryLoading
              ? const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
              : kNote(e ? 'Could not load' : 'โหลดข้อมูลไม่ได้'));
    }
    final rows = <List<Widget>>[
      for (final c in s.customers.rows)
        [ImKit.chip(e ? 'Customer' : 'ลูกค้า', ImKit.blueSoft, ImKit.blue), kCell(c.code, mono: true, color: c.isActive ? null : ImKit.ink3), kCell(c.name(e), color: c.isActive ? null : ImKit.ink3), kCell(c.groupCode ?? '', mono: true)],
      for (final v in s.vendors.rows)
        [ImKit.chip(e ? 'Vendor' : 'ผู้ขาย', const Color(0xFFEFE8FB), const Color(0xFF5B3B9A)), kCell(v.code, mono: true, color: v.isActive ? null : ImKit.ink3), kCell(v.name(e), color: v.isActive ? null : ImKit.ink3), kCell(v.groupCode ?? '', mono: true)],
    ];
    return kCard(
      title: e ? 'Customers and vendors' : 'ลูกค้าและผู้ขายในประเภทนี้',
      count: e ? 'Read-only · first 20 of each' : 'อ่านอย่างเดียว · 20 รายแรกของแต่ละฝั่ง',
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Side' : 'ฝั่ง', 2), KCol(e ? 'Code' : 'รหัส', 3), KCol(e ? 'Name' : 'ชื่อ', 9), KCol(e ? 'Group' : 'กลุ่ม', 2)],
        rows,
        minWidth: 600,
        empty: e ? 'No customer or vendor uses this business type' : 'ยังไม่มีลูกค้าหรือผู้ขายในประเภทนี้',
      ),
    );
  }

  Widget _kpis() {
    final e = _isEnglish;
    final s = _summary;
    if (s == null) return kKpis(const [], loading: _summaryLoading);
    return kKpis([
      ImKpi(e ? 'Customers' : 'ลูกค้า', '${s.customers.total}', e ? '${s.customers.active} active' : 'ใช้งาน ${s.customers.active}',
          onTap: () => ImKit.openMenu(context, 'ArCustomerScreen', 'ข้อมูลลูกค้า', 'Customers', e)),
      ImKpi(e ? 'Vendors' : 'ผู้ขาย', '${s.vendors.total}', e ? '${s.vendors.active} active' : 'ใช้งาน ${s.vendors.active}',
          onTap: () => ImKit.openMenu(context, 'ApVendorScreen', 'ข้อมูลผู้ขาย', 'Vendors', e)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    if (widget.isPlaceholder) {
      return kPlaceholder(Icons.category_outlined, e ? 'Select a business type on the left, or press "Add type"' : 'เลือกประเภทธุรกิจจากรายการด้านซ้าย หรือกด "เพิ่มประเภท"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final saved = !isAdd && widget.selected?.id != null;
    return kPage(
      header: kHeaderBar(
        code: isAdd ? null : widget.selected?.businessTypeCode,
        title: isAdd ? (e ? 'New business type' : 'ประเภทธุรกิจใหม่') : cdName(_nameTh.text, _nameEn.text, e),
        badges: [if (!isAdd) ImKit.activeChip(_isActive, e), if (!ro) kEditingBadge()],
        busy: _isSaving,
        acts: kStdActs(saving: _isSaving, onEdit: widget.onEdit, onDelete: widget.onDelete, onClose: widget.onCancel, onCancel: widget.onCancel, onSave: _submit),
      ),
      top: saved ? _kpis() : null,
      sections: [
        (0, e ? 'Main' : 'ข้อมูลหลัก', _mainCard()),
        if (saved) (1, e ? 'Customers / vendors' : 'ลูกค้าและผู้ขาย', _partiesCard()),
      ],
    );
  }
}
