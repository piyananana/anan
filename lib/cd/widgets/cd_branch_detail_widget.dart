// lib/cd/widgets/cd_branch_detail_widget.dart — สาขา แบบ B ของ IM (user 2026-11-29)
//   แถบหัว + ตัวเลขสรุป (ผู้ใช้ คลัง เอกสารปีนี้ เลขที่เอกสารของสาขา) + ลิงก์ข้ามส่วน
//   ส่วน: ข้อมูลสาขา (ข้อมูลหลัก / ที่อยู่ เลือกจากรหัสไปรษณีย์) / การใช้งานสาขา
//   สำเนาเป็นสาขาใหม่: ไม่คัดลอกรหัส
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../models/cd_branch.dart';
import '../models/cd_master_summary.dart';
import '../models/cd_zipcode.dart';
import '../services/cd_branch_service.dart';
import 'cd_zipcode_list_widget.dart';

class BranchDetailWidget extends StatefulWidget {
  final Mode mode;
  final Branch? selected;
  final Branch? copyFrom;
  final Future<void> Function(Branch) onSubmit;
  final VoidCallback onCancel;
  final bool isPlaceholder;
  // เพิ่มขึ้นทุกครั้งที่หน้าจอหลักเปลี่ยน mode — บังคับเคลียร์ฟอร์มแม้ mode/selected ซ้ำเดิม
  final int requestSeq;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onCopy;

  const BranchDetailWidget({
    super.key,
    required this.mode,
    this.selected,
    this.copyFrom,
    required this.onSubmit,
    required this.onCancel,
    this.isPlaceholder = false,
    this.requestSeq = 0,
    this.onEdit,
    this.onDelete,
    this.onCopy,
  });

  @override
  State<BranchDetailWidget> createState() => BranchDetailWidgetState();
}

class BranchDetailWidgetState extends State<BranchDetailWidget> with ImMasterKit {
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _code = TextEditingController();
  final _nameTh = TextEditingController();
  final _nameEn = TextEditingController();
  final _addrNo = TextEditingController();
  final _building = TextEditingController();
  final _soi = TextEditingController();
  final _road = TextEditingController();
  final _subDistrict = TextEditingController();
  final _district = TextEditingController();
  final _province = TextEditingController();
  final _country = TextEditingController();
  final _zip = TextEditingController();
  final _phone = TextEditingController();
  final _fax = TextEditingController();
  final _contact = TextEditingController();
  bool _isActive = true;
  final _taxNo = TextEditingController();
  int? _vatBranchId;
  List<Branch> _taxBranches = [];

  bool _isSaving = false;
  String _snapshot = '';
  CdBranchSummary? _summary;
  bool _summaryLoading = false;
  int? _summaryFor;

  List<TextEditingController> get _ctrls =>
      [_code, _nameTh, _nameEn, _addrNo, _building, _soi, _road, _subDistrict, _district, _province, _country, _zip, _phone, _fax, _contact, _taxNo];

  bool get isDirty => !kitReadOnly && !widget.isPlaceholder && _fingerprint() != _snapshot;
  bool get _isCopy => widget.mode == Mode.add && widget.copyFrom != null;

  @override
  void initState() {
    super.initState();
    _applyCurrent();
    _loadSummary();
    _loadTaxBranches();
  }

  // สาขาที่มีเลขที่สาขาตาม ภ.พ.20 — ให้เลือก "ภาษีไปรวมที่"
  Future<void> _loadTaxBranches() async {
    try {
      final rows = await BranchService().fetchRows();
      if (mounted) setState(() => _taxBranches = rows.where((b) => (b.taxBranchNo ?? '').isNotEmpty).toList());
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant BranchDetailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected &&
        widget.mode == oldWidget.mode &&
        widget.requestSeq == oldWidget.requestSeq &&
        widget.copyFrom == oldWidget.copyFrom) {
      return;
    }
    final sameRecord = widget.selected?.id != null && widget.selected?.id == oldWidget.selected?.id;
    _applyCurrent();
    if (!sameRecord) _summaryFor = null;
    _loadSummary(force: sameRecord && widget.mode == Mode.view);
    kScrollTop();
  }

  @override
  void dispose() {
    for (final c in _ctrls) {
      c.dispose();
    }
    super.dispose();
  }

  void _applyCurrent() {
    final copy = _isCopy;
    final d = widget.mode == Mode.add ? widget.copyFrom : widget.selected;
    _code.text = copy ? '' : (d?.branchCode ?? '');
    _nameTh.text = d?.branchNameThai ?? '';
    _nameEn.text = d?.branchNameEng ?? '';
    _addrNo.text = d?.addressNo ?? '';
    _building.text = d?.addressBuildingVillage ?? '';
    _soi.text = d?.addressSoi ?? '';
    _road.text = d?.addressRoad ?? '';
    _subDistrict.text = d?.addressSubDistrict ?? '';
    _district.text = d?.addressDistrict ?? '';
    _province.text = d?.addressProvince ?? '';
    _country.text = d?.addressCountry ?? '';
    _zip.text = d?.addressZipCode ?? '';
    _phone.text = d?.phoneNumber ?? '';
    _fax.text = d?.faxNumber ?? '';
    _contact.text = d?.primaryContactPerson ?? '';
    _isActive = copy ? true : (d?.isActive ?? true);
    _taxNo.text = copy ? '' : (d?.taxBranchNo ?? '');
    _vatBranchId = d?.vatBranchId;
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
      final s = await BranchService().fetchSummary(id);
      if (mounted && _summaryFor == id) setState(() => _summary = s);
    } catch (_) {
      if (mounted && _summaryFor == id) setState(() => _summary = null);
    }
    if (mounted && _summaryFor == id) setState(() => _summaryLoading = false);
  }

  String? _t(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Branch _build() => Branch(
        id: widget.mode == Mode.add ? null : widget.selected?.id,
        branchCode: _code.text.trim().toUpperCase(),
        branchNameThai: _nameTh.text.trim(),
        branchNameEng: _nameEn.text.trim(),
        isActive: _isActive,
        addressNo: _t(_addrNo),
        addressBuildingVillage: _t(_building),
        addressSoi: _t(_soi),
        addressRoad: _t(_road),
        addressSubDistrict: _t(_subDistrict),
        addressDistrict: _t(_district),
        addressProvince: _t(_province),
        addressCountry: _t(_country),
        addressZipCode: _t(_zip),
        phoneNumber: _t(_phone),
        faxNumber: _t(_fax),
        primaryContactPerson: _t(_contact),
        taxBranchNo: _taxNo.text.trim().isEmpty ? null : _taxNo.text.trim().padLeft(5, '0'),
        vatBranchId: _taxNo.text.trim().isEmpty ? _vatBranchId : null,
      );

  String _fingerprint() {
    try {
      final j = _build().toJson()..remove('created_at')..remove('updated_at');
      return jsonEncode(j);
    } catch (_) {
      return '';
    }
  }

  Future<void> _submit() async {
    final e = _isEnglish;
    String? err;
    if (_code.text.trim().isEmpty) {
      err = e ? 'Please enter the branch code' : 'โปรดระบุรหัสสาขา';
    } else if (_nameTh.text.trim().isEmpty) {
      err = e ? 'Please enter the Thai name' : 'โปรดระบุชื่อ (ไทย)';
    }
    if (err == null && _taxNo.text.trim().isNotEmpty && !RegExp(r'^[0-9]{1,5}$').hasMatch(_taxNo.text.trim())) {
      err = e ? 'PP.20 branch no. must be up to 5 digits' : 'เลขที่สาขาตาม ภ.พ.20 ต้องเป็นตัวเลขไม่เกิน 5 หลัก';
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

  void _pickZip() {
    ZipcodeListWidget.search(context, onSelected: (Zipcode z) {
      setState(() {
        _subDistrict.text = z.subDistrict;
        _district.text = z.district;
        _province.text = z.province;
        _zip.text = z.zipcode;
      });
    });
  }

  Widget _mainCard() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    final area = [_subDistrict.text, _district.text, _province.text].where((x) => x.trim().isNotEmpty).join(' · ');
    return kCard(
      title: e ? 'Branch details' : 'ข้อมูลสาขา',
      trailing: kLegend(),
      child: kGroups([
        kGroup(1, e ? 'Main' : 'ข้อมูลหลัก', ImKit.gDoc, [
          kRow([
            kTxt(e ? 'Branch code *' : 'รหัสสาขา *', _code, editable: widget.mode == Mode.add, cap: TextCapitalization.characters),
            kTxt(e ? 'Primary contact' : 'ผู้ติดต่อหลัก', _contact),
          ]),
          kTxt(e ? 'Name (TH) *' : 'ชื่อ (ไทย) *', _nameTh),
          kTxt(e ? 'Name (EN)' : 'ชื่อ (อังกฤษ)', _nameEn),
          kRow([kTxt(e ? 'Phone' : 'โทรศัพท์', _phone), kTxt(e ? 'Fax' : 'แฟกซ์', _fax)]),
          kChecks([kCk(e ? 'Active' : 'ใช้งาน', _isActive, ro ? null : (v) => setState(() => _isActive = v))]),
        ]),
        kGroup(2, e ? 'Address' : 'ที่อยู่', ImKit.gParty, [
          kRow([kTxt(e ? 'No.' : 'เลขที่', _addrNo), kTxt(e ? 'Building / village' : 'อาคาร / หมู่บ้าน', _building)]),
          kRow([kTxt(e ? 'Lane (soi)' : 'ซอย', _soi), kTxt(e ? 'Road' : 'ถนน', _road)]),
          kRow([
            kFk(
              label: e ? 'Zipcode' : 'รหัสไปรษณีย์',
              text: _zip.text,
              hasValue: _zip.text.trim().isNotEmpty,
              onSearch: _pickZip,
              onClear: () => setState(() {
                _zip.clear();
                _subDistrict.clear();
                _district.clear();
                _province.clear();
              }),
            ),
            InputDecorator(
              decoration: kDec(e ? 'Sub-district · district · province' : 'ตำบล · อำเภอ · จังหวัด', auto: true, editable: false),
              child: Text(area.isEmpty ? '—' : area, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: ImKit.font)),
            ),
          ], [2, 3]),
          kTxt(e ? 'Country' : 'ประเทศ', _country),
          kNote(e ? 'Choose the zipcode to fill sub-district, district and province' : 'เลือกรหัสไปรษณีย์ ระบบเติมตำบล อำเภอ จังหวัด ให้'),
        ]),
        _taxGroup(),
      ]),
    );
  }

  // สถานประกอบการตาม ภ.พ.20 (2026-12-04, project_vt_redesign) — รายงานภาษีซื้อ/ขายแยกตามสถานประกอบการ
  Widget _taxGroup() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    final hasNo = _taxNo.text.trim().isNotEmpty;
    final no = hasNo ? _taxNo.text.trim().padLeft(5, '0') : '';
    final others = _taxBranches.where((b) => widget.mode == Mode.add || b.id != widget.selected?.id).toList();
    return kGroup(3, e ? 'VAT establishment (PP.20)' : 'สถานประกอบการตาม ภ.พ.20', ImKit.gFin, [
      kRow([
        TextField(
          controller: _taxNo,
          readOnly: ro,
          keyboardType: TextInputType.number,
          maxLength: 5,
          style: const TextStyle(fontSize: ImKit.font),
          decoration: kDec(e ? 'PP.20 branch no. (00000 = head office)' : 'เลขที่สาขาตาม ภ.พ.20 (00000 = สำนักงานใหญ่)', editable: !ro).copyWith(counterText: ''),
          onChanged: (_) => setState(() {}),
        ),
        kDd<int?>(
          e ? 'VAT reported under' : 'รายงานภาษีไปรวมที่',
          hasNo ? null : _vatBranchId,
          [
            DropdownMenuItem<int?>(value: null, child: Text(e ? 'Head office' : 'สำนักงานใหญ่')),
            for (final b in others)
              DropdownMenuItem<int?>(value: b.id, child: Text('${b.branchCode} · ${b.taxBranchNo}', overflow: TextOverflow.ellipsis)),
          ],
          ro || hasNo ? null : (v) => setState(() => _vatBranchId = v),
          auto: false,
        ),
      ]),
      kNote(hasNo
          ? (no == '00000'
              ? (e ? 'Head office — VAT reports show "Head office"' : 'สำนักงานใหญ่ — รายงานภาษีแสดง "สำนักงานใหญ่"')
              : (e ? 'Registered branch $no — has its own VAT report' : 'สาขาที่ $no — มีรายงานภาษีของสาขาเอง'))
          : (e ? 'Not a registered establishment (e.g. warehouse) — its VAT goes to the one chosen' : 'ไม่ได้จดเป็นสถานประกอบการ (เช่น คลัง) — ภาษีของสาขานี้ไปรวมกับที่เลือก')),
    ]);
  }

  Widget _usageCard() {
    final e = _isEnglish;
    final s = _summary;
    if (s == null) {
      return kCard(
          title: e ? 'Branch usage' : 'การใช้งานสาขา',
          child: _summaryLoading
              ? const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
              : kNote(e ? 'Could not load' : 'โหลดข้อมูลไม่ได้'));
    }
    String list(List<CdCodeName> xs) => xs.isEmpty ? '' : xs.map((x) => '${x.code} ${x.name(e)}${x.isActive ? '' : (e ? ' (inactive)' : ' (หยุดใช้)')}').join(' · ');
    return kCard(
      title: e ? 'Branch usage' : 'การใช้งานสาขา',
      count: e ? 'Read-only' : 'อ่านอย่างเดียว',
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Type' : 'ประเภท', 3), KCol(e ? 'Items' : 'รายการ', 12)],
        [
          [kCell(e ? 'Warehouses (${s.warehouses.length})' : 'คลังสินค้า (${s.warehouses.length})'), Text(list(s.warehouses).isEmpty ? '—' : list(s.warehouses), style: const TextStyle(fontSize: 12.5))],
          [kCell(e ? 'Bank accounts (${s.bankAccounts.length})' : 'บัญชีธนาคาร (${s.bankAccounts.length})'), Text(list(s.bankAccounts).isEmpty ? '—' : list(s.bankAccounts), style: const TextStyle(fontSize: 12.5))],
          [kCell(e ? 'Users' : 'ผู้ใช้'), kCell(e ? '${s.userCount} (default branch for ${s.defaultUserCount})' : '${s.userCount} คน (เป็นสาขาหลัก ${s.defaultUserCount} คน)')],
        ],
        rowMinHeight: 44,
        minWidth: 560,
      ),
    );
  }

  Widget _kpis() {
    final e = _isEnglish;
    final s = _summary;
    if (s == null) return kKpis(const [], loading: _summaryLoading);
    final f = NumberFormat('#,##0');
    return kKpis([
      ImKpi(e ? 'Users with access' : 'ผู้ใช้ที่เข้าสาขานี้ได้', f.format(s.userCount), e ? 'default branch for ${s.defaultUserCount}' : 'เป็นสาขาหลัก ${s.defaultUserCount}'),
      ImKpi(e ? 'Warehouses' : 'คลังสินค้า', '${s.warehouses.length}', e ? 'bank accounts ${s.bankAccounts.length}' : 'บัญชีธนาคาร ${s.bankAccounts.length}'),
      ImKpi(e ? 'Documents this year' : 'เอกสารปีนี้', f.format(s.docTotal),
          s.docs.isEmpty ? (e ? 'none yet' : 'ยังไม่มี') : s.docs.take(4).map((d) => '${d.module} ${f.format(d.count)}').join(' · ')),
      ImKpi(e ? 'Branch doc numbers' : 'เลขที่เอกสารของสาขา', '${s.docNumberCount}', e ? 'document types numbered separately' : 'ประเภทเอกสารที่ตั้งเลขแยก',
          onTap: () => ImKit.openMenu(context, 'DocNumberBranchSetupScreen', 'ประเภทเอกสารและเลขที่ของสาขา', 'Branch Document Numbers', e)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    if (widget.isPlaceholder) {
      return kPlaceholder(Icons.store_mall_directory_outlined, e ? 'Select a branch on the left, or press "Add branch"' : 'เลือกสาขาจากรายการด้านซ้าย หรือกด "เพิ่มสาขา"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final saved = !isAdd && widget.selected?.id != null;
    final name = e && _nameEn.text.trim().isNotEmpty ? _nameEn.text.trim() : _nameTh.text.trim();
    return kPage(
      header: kHeaderBar(
        code: isAdd ? null : widget.selected?.branchCode,
        title: isAdd
            ? (_isCopy ? (e ? 'New branch (copy of ${widget.copyFrom!.branchCode})' : 'สาขาใหม่ (สำเนาจาก ${widget.copyFrom!.branchCode})') : (e ? 'New branch' : 'สาขาใหม่'))
            : name,
        badges: [
          if (!isAdd) ImKit.activeChip(_isActive, e),
          if (_province.text.trim().isNotEmpty) Text('${_province.text} ${_zip.text}'.trim(), style: const TextStyle(color: Colors.white70, fontSize: 12)),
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
          extra: [if (widget.onCopy != null) DocBarAction(e ? 'Copy as new' : 'สำเนาเป็นสาขาใหม่', widget.onCopy, fg: kInk)],
        ),
      ),
      top: saved ? _kpis() : null,
      sections: [
        (0, e ? 'Main' : 'ข้อมูลหลัก', _mainCard()),
        if (saved) (1, e ? 'Usage' : 'การใช้งาน', _usageCard()),
      ],
    );
  }
}
