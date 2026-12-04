// lib/cd/widgets/cd_vat_rate_detail_widget.dart — ประเภทและอัตราภาษีมูลค่าเพิ่ม แบบ B ของ IM (user 2026-11-29)
//   แถบหัว (สถานะ มีผล/หมดอายุ/ยังไม่ถึงวัน ตามวันที่) + ตัวเลขสรุป (อัตรา สินค้าที่ใช้เป็นค่าตั้งต้น บรรทัดเอกสารปีนี้)
//   บัญชี GL แสดงอ่านอย่างเดียว: ไม่ได้ใช้ลงบัญชี — ระบบใช้บัญชีภาษีจากหน้าเชื่อมบัญชี GL ของแต่ละโมดูล (ข้อมูลเดิมไม่ลบ)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../models/cd_master_summary.dart';
import '../models/cd_vat_rate.dart';
import 'cd_master_base.dart';
import 'cd_sales_territory_detail_widget.dart' show cdDateStateChip, cdDateText;

class VatRateDetailWidget extends StatefulWidget {
  final Mode mode;
  final VatRate? selected;
  final VatRate? copyFrom;
  final CdVatUsage? usage;
  final int itemTotal;
  final Future<void> Function(VatRate) onSubmit;
  final VoidCallback onCancel;
  final bool isPlaceholder;
  final int requestSeq;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onCopy;

  const VatRateDetailWidget({
    super.key,
    required this.mode,
    this.selected,
    this.copyFrom,
    this.usage,
    this.itemTotal = 0,
    required this.onSubmit,
    required this.onCancel,
    this.isPlaceholder = false,
    this.requestSeq = 0,
    this.onEdit,
    this.onDelete,
    this.onCopy,
  });

  @override
  State<VatRateDetailWidget> createState() => VatRateDetailWidgetState();
}

class VatRateDetailWidgetState extends State<VatRateDetailWidget> with ImMasterKit implements CdDirtyCheck {
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _code = TextEditingController();
  final _nameTh = TextEditingController();
  final _nameEn = TextEditingController();
  final _rate = TextEditingController();
  final _remark = TextEditingController();
  DateTime? _from;
  DateTime? _to;
  bool _isActive = true;
  bool _isExempt = false;
  int? _glId;
  bool _isSaving = false;
  String _snapshot = '';

  @override
  bool get isDirty => !kitReadOnly && !widget.isPlaceholder && _fingerprint() != _snapshot;
  bool get _isCopy => widget.mode == Mode.add && widget.copyFrom != null;

  @override
  void initState() {
    super.initState();
    _apply();
  }

  @override
  void didUpdateWidget(covariant VatRateDetailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected && widget.mode == oldWidget.mode && widget.requestSeq == oldWidget.requestSeq && widget.copyFrom == oldWidget.copyFrom) return;
    _apply();
    kScrollTop();
  }

  @override
  void dispose() {
    for (final c in [_code, _nameTh, _nameEn, _rate, _remark]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final copy = _isCopy;
    final d = widget.mode == Mode.add ? widget.copyFrom : widget.selected;
    _code.text = copy ? '' : (d?.vatCode ?? '');
    _nameTh.text = d?.vatNameTh ?? '';
    _nameEn.text = d?.vatNameEn ?? '';
    _rate.text = d == null ? '7' : NumberFormat('0.####').format(d.rate);
    _remark.text = d?.remark ?? '';
    _from = copy ? null : (d?.effectiveDate ?? (widget.mode == Mode.add ? DateTime.now() : null));
    _to = copy ? null : d?.endDate;
    _isActive = copy ? true : (d?.isActive ?? true);
    _isExempt = d?.isExempt ?? false;
    _glId = copy ? null : d?.glAccountId;
    _snapshot = widget.mode == Mode.add ? '' : _fingerprint();
  }

  VatRate _build() => VatRate(
        id: widget.mode == Mode.add ? null : widget.selected?.id,
        vatCode: _code.text.trim().toUpperCase(),
        vatNameTh: _nameTh.text.trim(),
        vatNameEn: _nameEn.text.trim().isEmpty ? null : _nameEn.text.trim(),
        rate: double.tryParse(_rate.text.trim()) ?? 0,
        effectiveDate: _from ?? DateTime.now(),
        endDate: _to,
        isActive: _isActive,
        isExempt: _isExempt && (double.tryParse(_rate.text.trim()) ?? 0) == 0,
        remark: _remark.text.trim().isEmpty ? null : _remark.text.trim(),
        glAccountId: _glId,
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
    final rate = double.tryParse(_rate.text.trim());
    if (_code.text.trim().isEmpty) {
      err = e ? 'Please enter the VAT code' : 'โปรดระบุรหัส';
    } else if (_nameTh.text.trim().isEmpty) {
      err = e ? 'Please enter the Thai name' : 'โปรดระบุชื่อ (ไทย)';
    } else if (rate == null || rate < 0 || rate > 100) {
      err = e ? 'Rate must be 0-100' : 'อัตราต้องอยู่ระหว่าง 0-100';
    } else if (_from == null) {
      err = e ? 'Please choose the effective date' : 'โปรดระบุวันที่มีผล';
    } else if (_to != null && _to!.isBefore(_from!)) {
      err = e ? 'The end date is before the effective date' : 'วันสิ้นสุดอยู่ก่อนวันที่มีผล';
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
    final gl = widget.mode == Mode.add || widget.selected?.glAccountId == null ? '' : '${widget.selected?.glAccountCode ?? ''} ${widget.selected?.glAccountName ?? ''}'.trim();
    return kCard(
      title: e ? 'VAT details' : 'ข้อมูลภาษีมูลค่าเพิ่ม',
      trailing: kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Main' : 'ข้อมูลหลัก', ImKit.gDoc, [
          kRow([
            kTxt(e ? 'Code *' : 'รหัส *', _code, editable: widget.mode == Mode.add, cap: TextCapitalization.characters),
            kTxt(e ? 'Rate % *' : 'อัตรา % *', _rate, numeric: true),
          ]),
          kTxt(e ? 'Name (TH) *' : 'ชื่อ (ไทย) *', _nameTh),
          kTxt(e ? 'Name (EN)' : 'ชื่อ (อังกฤษ)', _nameEn),
          kRow([
            kDate(e ? 'Effective from *' : 'มีผลตั้งแต่ *', _from, ro ? null : (d) => setState(() => _from = d)),
            kDate(e ? 'To' : 'ถึง', _to, ro ? null : (d) => setState(() => _to = d)),
          ]),
          kTxt(e ? 'Remark' : 'หมายเหตุ', _remark),
          kChecks([
            kCk(e ? 'Active' : 'ใช้งาน', _isActive, ro ? null : (v) => setState(() => _isActive = v)),
            // ยกเว้นภาษี — เฉพาะอัตรา 0 (รายงานภาษีขาย/ภ.พ.30 แยกจากยอดขาย 0%)
            kCk(e ? 'VAT exempt (not 0%)' : 'ยกเว้นภาษี (ไม่ใช่ 0%)', _isExempt,
                ro || (double.tryParse(_rate.text.trim()) ?? 0) != 0 ? null : (v) => setState(() => _isExempt = v),
                tooltip: e ? 'Only for rate 0 — VAT reports show exempt sales separately from 0% sales' : 'ใช้กับอัตรา 0 เท่านั้น — รายงานภาษีขายแยกยอดขายยกเว้นจากยอดขาย 0%'),
          ]),
          kNote(e ? 'Documents store this code per line and the rate effective on the document date' : 'เอกสารเก็บรหัสนี้ต่อบรรทัด และใช้อัตราที่มีผล ณ วันที่ของเอกสาร'),
        ]),
        kGroup(2, e ? 'GL account' : 'บัญชี GL', ImKit.gMore, [
          InputDecorator(
            decoration: kDec(e ? 'GL account' : 'บัญชี GL', editable: false),
            child: Text(gl.isEmpty ? (e ? '— Not specified —' : '— ไม่ระบุ —') : gl, style: const TextStyle(fontSize: ImKit.font)),
          ),
          kNote(
              e
                  ? 'Not used for posting — the system uses the input/output VAT accounts on each module\'s GL setup screen'
                  : 'ไม่ได้ใช้ลงบัญชี — ระบบใช้บัญชีภาษีซื้อ/ภาษีขาย จากหน้าเชื่อมบัญชี GL ของแต่ละโมดูล',
              color: ImKit.red),
        ]),
      ]),
    );
  }

  Widget _kpis() {
    final e = _isEnglish;
    final u = widget.usage;
    final f = NumberFormat('#,##0');
    return kKpis([
      ImKpi(e ? 'Rate' : 'อัตรา', '${NumberFormat('0.00').format(double.tryParse(_rate.text) ?? 0)}%',
          _to == null ? (e ? 'from ${cdDateText(_from)}, no end date' : 'ตั้งแต่ ${cdDateText(_from)} ไม่มีวันสิ้นสุด') : '${cdDateText(_from)} – ${cdDateText(_to)}'),
      ImKpi(e ? 'Items using it as default' : 'สินค้าที่ตั้งเป็นค่าตั้งต้น', f.format(u?.itemCount ?? 0), e ? 'of ${f.format(widget.itemTotal)} items' : 'จาก ${f.format(widget.itemTotal)} รายการ'),
      ImKpi(e ? 'Document lines this year' : 'บรรทัดเอกสารปีนี้', f.format(u?.lineTotal ?? 0),
          (u?.lines.isEmpty ?? true) ? (e ? 'none yet' : 'ยังไม่มี') : u!.lines.entries.map((x) => '${x.key} ${f.format(x.value)}').join(' · ')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    if (widget.isPlaceholder) {
      return kPlaceholder(Icons.percent, e ? 'Select a VAT type on the left, or press "Add type"' : 'เลือกประเภทภาษีจากรายการด้านซ้าย หรือกด "เพิ่มประเภท"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final saved = !isAdd && widget.selected?.id != null;
    return kPage(
      header: kHeaderBar(
        code: isAdd ? null : widget.selected?.vatCode,
        title: isAdd ? (_isCopy ? (e ? 'New VAT type (copy of ${widget.copyFrom!.vatCode})' : 'ประเภทใหม่ (สำเนาจาก ${widget.copyFrom!.vatCode})') : (e ? 'New VAT type' : 'ประเภทภาษีใหม่')) : cdName(_nameTh.text, _nameEn.text, e),
        badges: [
          if (!isAdd) _isActive ? cdDateStateChip(cdDateState(_from, _to), e) : ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
          Text('${NumberFormat('0.00').format(double.tryParse(_rate.text) ?? 0)}%', style: const TextStyle(color: Colors.white70, fontSize: 12)),
          if (!ro) kEditingBadge(),
        ],
        busy: _isSaving,
        acts: kStdActs(
          saving: _isSaving,
          onEdit: widget.onEdit,
          onDelete: widget.onDelete,
          onClose: widget.onCancel,
          onCancel: widget.onCancel,
          onSave: _submit,
          extra: [if (widget.onCopy != null) DocBarAction(e ? 'Copy as new' : 'สำเนาเป็นประเภทใหม่', widget.onCopy, fg: kInk)],
        ),
      ),
      top: saved ? _kpis() : null,
      sections: [(0, e ? 'Main' : 'ข้อมูลหลัก', _mainCard())],
    );
  }
}
