// lib/cd/widgets/cd_wht_type_detail_widget.dart — ประเภทและอัตราภาษีหัก ณ ที่จ่าย แบบ B ของ IM (user 2026-11-29)
//   แถบหัว (สถานะตามวันที่) + ตัวเลขสรุป (อัตรา ใช้ในเอกสารปีนี้ ภาษีที่หักปีนี้) + เตือนประเภทเงินได้ที่ยังไม่ระบุ
//   บัญชี GL แสดงอ่านอย่างเดียว: ไม่ได้ใช้ลงบัญชี — ระบบใช้บัญชีภาษีหัก ณ ที่จ่ายจากหน้าเชื่อมบัญชี GL ของแต่ละโมดูล
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../models/cd_master_summary.dart';
import '../models/cd_wht_type.dart';
import 'cd_master_base.dart';
import 'cd_sales_territory_detail_widget.dart' show cdDateStateChip;

class CdWhtTypeDetailWidget extends StatefulWidget {
  final Mode mode;
  final CdWhtType? selected;
  final CdWhtType? copyFrom;
  final CdWhtUsage? usage;
  final Future<void> Function(CdWhtType) onSubmit;
  final VoidCallback onCancel;
  final bool isPlaceholder;
  final int requestSeq;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onCopy;

  const CdWhtTypeDetailWidget({
    super.key,
    required this.mode,
    this.selected,
    this.copyFrom,
    this.usage,
    required this.onSubmit,
    required this.onCancel,
    this.isPlaceholder = false,
    this.requestSeq = 0,
    this.onEdit,
    this.onDelete,
    this.onCopy,
  });

  @override
  State<CdWhtTypeDetailWidget> createState() => CdWhtTypeDetailWidgetState();
}

class CdWhtTypeDetailWidgetState extends State<CdWhtTypeDetailWidget> with ImMasterKit implements CdDirtyCheck {
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _code = TextEditingController();
  final _nameTh = TextEditingController();
  final _nameEn = TextEditingController();
  final _rate = TextEditingController();
  final _desc = TextEditingController();
  String? _incomeType;
  DateTime? _from;
  DateTime? _to;
  bool _isActive = true;
  int? _glId;
  bool _isSaving = false;
  String _snapshot = '';

  static final _money = NumberFormat('#,##0.00');

  @override
  bool get isDirty => !kitReadOnly && !widget.isPlaceholder && _fingerprint() != _snapshot;
  bool get _isCopy => widget.mode == Mode.add && widget.copyFrom != null;

  @override
  void initState() {
    super.initState();
    _apply();
  }

  @override
  void didUpdateWidget(covariant CdWhtTypeDetailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected && widget.mode == oldWidget.mode && widget.requestSeq == oldWidget.requestSeq && widget.copyFrom == oldWidget.copyFrom) return;
    _apply();
    kScrollTop();
  }

  @override
  void dispose() {
    for (final c in [_code, _nameTh, _nameEn, _rate, _desc]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final copy = _isCopy;
    final d = widget.mode == Mode.add ? widget.copyFrom : widget.selected;
    _code.text = copy ? '' : (d?.whtCode ?? '');
    _nameTh.text = d?.whtName ?? '';
    _nameEn.text = d?.whtNameEn ?? '';
    _rate.text = d == null ? '3' : NumberFormat('0.####').format(d.whtRate);
    _desc.text = d?.description ?? '';
    _incomeType = d?.incomeType;
    _from = copy ? null : d?.effectiveDate;
    _to = copy ? null : d?.endDate;
    _isActive = copy ? true : (d?.isActive ?? true);
    _glId = copy ? null : d?.glAccountId;
    _snapshot = widget.mode == Mode.add ? '' : _fingerprint();
  }

  CdWhtType _build() => CdWhtType(
        id: widget.mode == Mode.add ? null : widget.selected?.id,
        whtCode: _code.text.trim().toUpperCase(),
        whtName: _nameTh.text.trim(),
        whtNameEn: _nameEn.text.trim().isEmpty ? null : _nameEn.text.trim(),
        incomeType: _incomeType,
        whtRate: double.tryParse(_rate.text.trim()) ?? 0,
        glAccountId: _glId,
        description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
        isActive: _isActive,
        effectiveDate: _from,
        endDate: _to,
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
      err = e ? 'Please enter the code' : 'โปรดระบุรหัส';
    } else if (_nameTh.text.trim().isEmpty) {
      err = e ? 'Please enter the Thai name' : 'โปรดระบุชื่อ (ไทย)';
    } else if (rate == null || rate < 0 || rate > 100) {
      err = e ? 'Rate must be 0-100' : 'อัตราต้องอยู่ระหว่าง 0-100';
    } else if (_from != null && _to != null && _to!.isBefore(_from!)) {
      err = e ? 'The end date is before the start date' : 'วันสิ้นสุดอยู่ก่อนวันเริ่ม';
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
    final types = {...whtIncomeTypeOptions, if (_incomeType != null) _incomeType!};
    return kCard(
      title: e ? 'Withholding tax details' : 'ข้อมูลภาษีหัก ณ ที่จ่าย',
      trailing: kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Main' : 'ข้อมูลหลัก', ImKit.gDoc, [
          kRow([
            kTxt(e ? 'Code *' : 'รหัส *', _code, editable: widget.mode == Mode.add, cap: TextCapitalization.characters),
            kTxt(e ? 'Rate % *' : 'อัตรา % *', _rate, numeric: true),
          ]),
          kTxt(e ? 'Name (TH) *' : 'ชื่อ (ไทย) *', _nameTh),
          kTxt(e ? 'Name (EN)' : 'ชื่อ (อังกฤษ)', _nameEn),
          kDd<String?>(
              e ? 'Income type (section)' : 'ประเภทเงินได้ (มาตรา)',
              _incomeType,
              [
                DropdownMenuItem<String?>(value: null, child: Text(e ? '— Not specified —' : '— ไม่ระบุ —')),
                for (final t in types) DropdownMenuItem<String?>(value: t, child: Text(t, overflow: TextOverflow.ellipsis)),
              ],
              ro ? null : (v) => setState(() => _incomeType = v),
              auto: false),
          kNote(
              _incomeType == null
                  ? (e ? 'Income type not set — used on the PND withholding reports' : 'ยังไม่ระบุประเภทเงินได้ — ใช้ในรายงาน ภ.ง.ด.')
                  : (e ? 'Used on the PND withholding reports' : 'ใช้ในรายงาน ภ.ง.ด.'),
              color: _incomeType == null ? ImKit.amber : ImKit.ink3),
          kRow([
            kDate(e ? 'Effective from' : 'มีผลตั้งแต่', _from, ro ? null : (d) => setState(() => _from = d)),
            kDate(e ? 'To' : 'ถึง', _to, ro ? null : (d) => setState(() => _to = d)),
          ]),
          kTxt(e ? 'Description' : 'คำอธิบาย', _desc),
          kChecks([kCk(e ? 'Active' : 'ใช้งาน', _isActive, ro ? null : (v) => setState(() => _isActive = v))]),
        ]),
        kGroup(2, e ? 'GL account' : 'บัญชี GL', ImKit.gMore, [
          InputDecorator(
            decoration: kDec(e ? 'GL account' : 'บัญชี GL', editable: false),
            child: Text(gl.isEmpty ? (e ? '— Not specified —' : '— ไม่ระบุ —') : gl, style: const TextStyle(fontSize: ImKit.font)),
          ),
          kNote(
              e
                  ? 'Not used for posting — the system uses the withholding tax accounts on each module\'s GL setup screen'
                  : 'ไม่ได้ใช้ลงบัญชี — ระบบใช้บัญชีภาษีหัก ณ ที่จ่ายจากหน้าเชื่อมบัญชี GL ของแต่ละโมดูล',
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
      ImKpi(e ? 'Rate' : 'อัตรา', '${NumberFormat('0.00').format(double.tryParse(_rate.text) ?? 0)}%', _to == null ? (e ? 'no end date' : 'ไม่มีวันสิ้นสุด') : cdDateStateLabel(cdDateState(_from, _to), e)),
      ImKpi(e ? 'Used in documents this year' : 'ใช้ในเอกสารปีนี้', f.format(u?.count ?? 0),
          (u?.byModule.isEmpty ?? true) ? (e ? 'none yet' : 'ยังไม่มี') : u!.byModule.entries.map((x) => '${x.key} ${f.format(x.value)}').join(' · ')),
      ImKpi(e ? 'Tax withheld this year' : 'ภาษีที่หักปีนี้', _money.format(u?.whtAmount ?? 0),
          e ? 'on income ${_money.format(u?.baseAmount ?? 0)}' : 'จากเงินได้ ${_money.format(u?.baseAmount ?? 0)}'),
    ]);
  }

  String cdDateStateLabel(CdDateState s, bool e) => switch (s) {
        CdDateState.active => e ? 'in effect' : 'มีผล',
        CdDateState.expired => e ? 'expired' : 'หมดอายุ',
        CdDateState.future => e ? 'not yet effective' : 'ยังไม่ถึงวัน',
      };

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    if (widget.isPlaceholder) {
      return kPlaceholder(Icons.receipt_long_outlined, e ? 'Select a withholding type on the left, or press "Add type"' : 'เลือกประเภทภาษีหัก ณ ที่จ่ายจากรายการด้านซ้าย หรือกด "เพิ่มประเภท"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final saved = !isAdd && widget.selected?.id != null;
    return kPage(
      header: kHeaderBar(
        code: isAdd ? null : widget.selected?.whtCode,
        title: isAdd ? (_isCopy ? (e ? 'New type (copy of ${widget.copyFrom!.whtCode})' : 'ประเภทใหม่ (สำเนาจาก ${widget.copyFrom!.whtCode})') : (e ? 'New withholding type' : 'ประเภทภาษีหัก ณ ที่จ่ายใหม่')) : cdName(_nameTh.text, _nameEn.text, e),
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
