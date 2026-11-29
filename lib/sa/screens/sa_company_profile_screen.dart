// screens/sa_company_profile_screen.dart — องค์กร/บริษัท แบบ B ของ IM (user 2026-11-29)
//   หน้าเดียวไม่มีรายการซ้าย: โหมดดูก่อน → แก้ไข / ตัวเลขสรุป (สาขา ผู้ใช้ สกุลเงินหลัก สัญญาบำรุงรักษา)
//   ช่องสำคัญที่ยังว่างแสดงเป็นสีแดง · ที่อยู่เลือกจากรหัสไปรษณีย์ · โลโก้และฟอนต์ของระบบเหมือนเดิม
import 'dart:convert';
import 'dart:io' show File;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:provider/provider.dart';
import '../../cd/models/cd_zipcode.dart';
import '../../cd/widgets/cd_zipcode_list_widget.dart';
import '../../im/widgets/im_master_kit.dart';
import '../models/sa_company.dart';
import '../services/sa_company_service.dart';
import '../services/sa_font_provider.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import '../utils/sa_platform_file_picker.dart';
import '../widgets/sa_doc_appbar_actions.dart';

class CompanyProfileScreen extends StatefulWidget {
  final VoidCallback? onExit;
  const CompanyProfileScreen({super.key, this.onExit});

  @override
  State<CompanyProfileScreen> createState() => _CompanyProfileScreenState();
}

class _CompanyProfileScreenState extends State<CompanyProfileScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  final _svc = CompanyService();
  bool _isEnglish = false;
  bool _editing = false;
  bool _loading = false;
  bool _saving = false;
  Company? _company;
  Map<String, dynamic>? _summary;
  PickedPlatformFile? _logo;
  Uint8List? _logoBytes;
  String _snapshot = '';

  @override
  bool get wantKeepAlive => true;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => !_editing;

  final _thai = TextEditingController();
  final _eng = TextEditingController();
  final _taxId = TextEditingController();
  final _no = TextEditingController();
  final _building = TextEditingController();
  final _alley = TextEditingController();
  final _road = TextEditingController();
  final _subDistrict = TextEditingController();
  final _district = TextEditingController();
  final _province = TextEditingController();
  final _country = TextEditingController();
  final _zip = TextEditingController();
  final _phone = TextEditingController();
  final _fax = TextEditingController();
  final _email = TextEditingController();
  final _website = TextEditingController();
  final _contact = TextEditingController();
  final _serial = TextEditingController();
  DateTime? _startDate;
  DateTime? _maintDate;
  String _uiFont = FontProvider.defaultFont;

  List<TextEditingController> get _ctrls =>
      [_thai, _eng, _taxId, _no, _building, _alley, _road, _subDistrict, _district, _province, _country, _zip, _phone, _fax, _email, _website, _contact, _serial];

  bool get isDirty => _editing && (_fp() != _snapshot || _logo != null);
  bool get _isNew => _company?.id == null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctrls) {
      c.dispose();
    }
    super.dispose();
  }

  String _fp() => jsonEncode([for (final c in _ctrls) c.text.trim(), _startDate?.toIso8601String(), _maintDate?.toIso8601String(), _uiFont]);

  void _apply(Company? c) {
    _thai.text = c?.thaiName ?? '';
    _eng.text = c?.englishName ?? '';
    _taxId.text = c?.taxIdNumber ?? '';
    _no.text = c?.addressNo ?? '';
    _building.text = c?.addressBuildingVillage ?? '';
    _alley.text = c?.addressAlley ?? '';
    _road.text = c?.addressRoad ?? '';
    _subDistrict.text = c?.addressSubDistrict ?? '';
    _district.text = c?.addressDistrict ?? '';
    _province.text = c?.addressProvince ?? '';
    _country.text = c?.addressCountry ?? '';
    _zip.text = c?.addressZipCode ?? '';
    _phone.text = c?.phoneNumber ?? '';
    _fax.text = c?.faxNumber ?? '';
    _email.text = c?.email ?? '';
    _website.text = c?.website ?? '';
    _contact.text = c?.primaryContactPerson ?? '';
    _serial.text = c?.serialNumber ?? '';
    _startDate = c?.startDate;
    _maintDate = c?.maintenanceContractDate;
    _uiFont = FontProvider.normalize(c?.uiFont ?? FontProvider.defaultFont);
    _logo = null;
    _logoBytes = null;
    _snapshot = _fp();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final c = await _svc.fetchCompany();
      if (mounted) {
        setState(() {
          _company = c;
          _apply(c);
          _editing = c == null; // ยังไม่มีข้อมูลบริษัท → เปิดแก้ไขเลย
        });
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
    try {
      final s = await _svc.fetchSummary();
      if (mounted) setState(() => _summary = s);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickLogo() async {
    final f = await PlatformImagePicker.pickImage();
    if (f == null) return;
    Uint8List? b = f.bytes;
    if (b == null && f.path != null) {
      try {
        b = await File(f.path!).readAsBytes();
      } catch (_) {}
    }
    setState(() {
      _logo = f;
      _logoBytes = b;
    });
  }

  String? _nz(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _save() async {
    final e = _isEnglish;
    String? err;
    if (_thai.text.trim().isEmpty) {
      err = e ? 'Please enter the Thai name' : 'กรุณาป้อนชื่อภาษาไทย';
    } else if (_taxId.text.trim().isEmpty) {
      err = e ? 'Please enter the tax ID' : 'กรุณาป้อนเลขประจำตัวผู้เสียภาษี';
    } else if (_email.text.trim().isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim())) {
      err = e ? 'Invalid email' : 'รูปแบบอีเมลไม่ถูกต้อง';
    }
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), backgroundColor: Colors.red));
      return;
    }
    setState(() => _saving = true);
    try {
      final c = Company(
        id: _company?.id,
        thaiName: _thai.text.trim(),
        englishName: _nz(_eng),
        addressNo: _nz(_no),
        addressBuildingVillage: _nz(_building),
        addressAlley: _nz(_alley),
        addressRoad: _nz(_road),
        addressSubDistrict: _nz(_subDistrict),
        addressDistrict: _nz(_district),
        addressProvince: _nz(_province),
        addressCountry: _nz(_country),
        addressZipCode: _nz(_zip),
        taxIdNumber: _nz(_taxId),
        logoUrl: _company?.logoUrl,
        startDate: _startDate,
        maintenanceContractDate: _maintDate,
        serialNumber: _nz(_serial),
        phoneNumber: _nz(_phone),
        faxNumber: _nz(_fax),
        email: _nz(_email),
        website: _nz(_website),
        primaryContactPerson: _nz(_contact),
        isActive: _company?.isActive ?? true,
        uiFont: _uiFont,
      );
      if (_isNew) {
        await _svc.createCompany(c, logoFile: _logo);
      } else {
        await _svc.updateCompany(c, logoFile: _logo);
      }
      // ใช้ฟอนต์ใหม่ทันทีในเครื่องนี้ (เครื่องอื่นเปลี่ยนตามเมื่อเปิดแอป/login ใหม่)
      await FontProvider().apply(_uiFont);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Saved successfully' : 'บันทึกสำเร็จ')));
      _editing = false;
      await _load();
    } catch (ex) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('${e ? 'Save failed' : 'บันทึกไม่สำเร็จ'}: ${ex.toString().replaceFirst('Exception: ', '')}'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _cancel() async {
    if (isDirty && !await confirmDiscardChanges(context, _isEnglish)) return;
    if (_isNew) {
      setState(() => _apply(null));
      return;
    }
    setState(() {
      _apply(_company);
      _editing = false;
    });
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

  // ช่องสำคัญที่ยังว่าง (แสดงสีแดง)
  List<(TextEditingController, String, String)> get _important => [
        (_eng, 'ชื่อภาษาอังกฤษ', 'English name'),
        (_taxId, 'เลขประจำตัวผู้เสียภาษี', 'Tax ID'),
        (_no, 'เลขที่', 'Address no.'),
        (_province, 'จังหวัด', 'Province'),
        (_zip, 'รหัสไปรษณีย์', 'Zip code'),
        (_phone, 'โทรศัพท์', 'Phone'),
        (_email, 'อีเมล', 'Email'),
      ];
  List<String> _missing(bool e) => [
        for (final m in _important)
          if (m.$1.text.trim().isEmpty) e ? m.$3 : m.$2,
        if ((_company?.logoUrl ?? '').isEmpty && _logo == null) e ? 'Logo' : 'โลโก้',
      ];

  Widget _req(String label, TextEditingController c, {bool digits = false}) {
    final empty = c.text.trim().isEmpty;
    final f = kTxt(label, c, digitsOnly: digits);
    if (!empty) return f;
    return Container(
      decoration: BoxDecoration(border: Border.all(color: ImKit.red, width: 1.2), borderRadius: BorderRadius.circular(6)),
      child: f,
    );
  }

  Widget _logoBox() {
    final e = _isEnglish;
    final url = _company?.logoUrl;
    Widget img;
    if (_logoBytes != null) {
      img = Image.memory(_logoBytes!, fit: BoxFit.contain);
    } else if (_logo != null) {
      img = const Icon(Icons.image, size: 40, color: ImKit.ink3);
    } else if ((url ?? '').isNotEmpty) {
      img = Image.network(url!, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, color: ImKit.ink3));
    } else {
      img = const Icon(Icons.business, size: 40, color: ImKit.ink3);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      Container(
        width: 96,
        height: 96,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: (url ?? '').isEmpty && _logo == null ? ImKit.red : const Color(0xFFD5DCE3)), borderRadius: BorderRadius.circular(8)),
        child: img,
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e ? 'Used on printed forms and report headers' : 'ใช้บนแบบฟอร์มพิมพ์และหัวรายงาน', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
          if (_logo != null) Text(e ? 'New logo is uploaded on save' : 'โลโก้ใหม่จะอัปโหลดเมื่อบันทึก', style: const TextStyle(fontSize: 12, color: ImKit.blue)),
          if (!kitReadOnly) ...[const SizedBox(height: 6), kGhost(e ? 'Choose logo' : 'เลือกโลโก้', Icons.image_outlined, _pickLogo)],
        ]),
      ),
    ]);
  }

  Widget _mainCard() {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Company details' : 'ข้อมูลบริษัท',
      trailing: kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Name and tax' : 'ชื่อและภาษี', ImKit.gDoc, [
          kRow([kTxt(e ? 'Thai name *' : 'ชื่อภาษาไทย *', _thai), _req(e ? 'English name' : 'ชื่อภาษาอังกฤษ', _eng)]),
          kRow([_req(e ? 'Tax ID *' : 'เลขประจำตัวผู้เสียภาษี *', _taxId, digits: true), kTxt(e ? 'Contact person' : 'ผู้ติดต่อหลัก', _contact)]),
        ]),
        kGroup(2, e ? 'Logo' : 'โลโก้', ImKit.gMore, [_logoBox()]),
      ]),
    );
  }

  Widget _addressCard() {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Address and contact' : 'ที่อยู่และการติดต่อ',
      trailing: kitReadOnly ? null : kGhost(e ? 'Pick from zip code' : 'เลือกจากรหัสไปรษณีย์', Icons.search, _pickZip),
      child: kGroups([
        kGroup(1, e ? 'Address' : 'ที่อยู่', ImKit.gDoc, [
          kRow([_req(e ? 'No.' : 'เลขที่', _no), kTxt(e ? 'Building / village' : 'อาคาร / หมู่บ้าน', _building)]),
          kRow([kTxt(e ? 'Alley' : 'ซอย', _alley), kTxt(e ? 'Road' : 'ถนน', _road)]),
          kRow([kTxt(e ? 'Sub-district' : 'แขวง / ตำบล', _subDistrict), kTxt(e ? 'District' : 'เขต / อำเภอ', _district)]),
          kRow([_req(e ? 'Province' : 'จังหวัด', _province), _req(e ? 'Zip code' : 'รหัสไปรษณีย์', _zip, digits: true)]),
          kTxt(e ? 'Country' : 'ประเทศ', _country),
        ]),
        kGroup(2, e ? 'Contact' : 'การติดต่อ', ImKit.gMore, [
          kRow([_req(e ? 'Phone' : 'โทรศัพท์', _phone), kTxt(e ? 'Fax' : 'แฟกซ์', _fax)]),
          kRow([_req(e ? 'Email' : 'อีเมล', _email), kTxt(e ? 'Website' : 'เว็บไซต์', _website)]),
        ]),
      ]),
    );
  }

  Widget _systemCard() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    const sample = 'ข้อมูลเอกสาร 1,234,567.89  ABC abc';
    return kCard(
      title: e ? 'System and license' : 'ระบบและสัญญา',
      child: kGroups([
        kGroup(1, e ? 'License' : 'สัญญา', ImKit.gDoc, [
          kRow([
            kDate(e ? 'Start date' : 'วันที่เริ่มใช้งาน', _startDate, ro ? null : (d) => setState(() => _startDate = d)),
            kDate(e ? 'Maintenance contract until' : 'สัญญาบำรุงรักษาถึง', _maintDate, ro ? null : (d) => setState(() => _maintDate = d)),
          ]),
          kTxt(e ? 'Serial number' : 'หมายเลขเครื่อง (Serial)', _serial),
        ]),
        kGroup(2, e ? 'System font' : 'ฟอนต์ของระบบ', ImKit.gMore, [
          for (final f in FontProvider.fonts.entries)
            RadioListTile<String>(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: f.key,
              groupValue: _uiFont,
              onChanged: ro ? null : (v) => setState(() => _uiFont = v ?? FontProvider.defaultFont),
              title: Text(f.value, style: TextStyle(fontFamily: f.key, fontWeight: FontWeight.w600)),
              subtitle: Text(sample, style: TextStyle(fontFamily: f.key, fontSize: 14, color: Colors.black87)),
            ),
          kNote(e
              ? 'Applies to every screen for all users (PDF reports keep their own font). Other users see it after reopening the app or logging in again.'
              : 'ใช้กับทุกหน้าจอของผู้ใช้ทุกคน (รายงาน PDF ใช้ฟอนต์ของตัวเอง) ผู้ใช้อื่นเห็นฟอนต์ใหม่เมื่อเปิดแอปหรือ login ใหม่'),
        ]),
      ]),
    );
  }

  Widget _kpis() {
    final e = _isEnglish;
    final s = _summary;
    int n(String k) => (s?[k] as num?)?.toInt() ?? 0;
    final maint = _company?.maintenanceContractDate;
    final days = maint == null ? null : maint.difference(DateTime.now()).inDays;
    final miss = _missing(e);
    return kKpis([
      ImKpi(e ? 'Branches' : 'สาขา', '${n('branch_count')}', e ? '${n('active_branch_count')} active' : 'ใช้งาน ${n('active_branch_count')}',
          onTap: () => ImKit.openMenu(context, 'BranchScreen', 'สาขา', 'Branch', e)),
      ImKpi(e ? 'Users' : 'ผู้ใช้', '${n('active_user_count')}', e ? '${n('login_30d_user_count')} logged in within 30 days' : 'เข้าใช้ใน 30 วัน ${n('login_30d_user_count')} คน',
          onTap: () => ImKit.openMenu(context, 'UserScreen', 'ผู้ใช้', 'User', e)),
      ImKpi(e ? 'Base currency' : 'สกุลเงินหลัก', (s?['base_currency'] as String?) ?? '—', e ? 'from currency setup' : 'ตามที่ตั้งในสกุลเงิน', warn: s != null && s['base_currency'] == null),
      ImKpi(
        e ? 'Maintenance contract' : 'สัญญาบำรุงรักษา',
        maint == null ? '—' : DateFormat('dd/MM/yyyy').format(maint),
        days == null ? (e ? 'not set' : 'ยังไม่ได้ระบุ') : (days < 0 ? (e ? 'expired' : 'หมดอายุแล้ว') : (e ? '$days days left' : 'เหลือ $days วัน')),
        warn: days == null || days <= 30,
      ),
      ImKpi(e ? 'Missing fields' : 'ข้อมูลที่ยังไม่ครบ', '${miss.length}', miss.isEmpty ? (e ? 'complete' : 'ครบแล้ว') : miss.take(3).join(' · '), warn: miss.isNotEmpty),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final canEdit = MenuScope.of(context)?.canEdit ?? true;
    final ink = ScreenTheme.of(context).ink;
    Widget body;
    if (_loading && _company == null && !_editing) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      final miss = _missing(e);
      final acts = _editing
          ? [
              DocBarAction(e ? 'Cancel' : 'ยกเลิก', _saving ? null : _cancel, fg: ink),
              DocBarAction(_saving ? (e ? 'Saving...' : 'กำลังบันทึก...') : (e ? 'Save' : 'บันทึก'), _saving ? null : _save,
                  fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
            ]
          : [if (canEdit) DocBarAction(e ? 'Edit' : 'แก้ไข', () => setState(() => _editing = true), fg: Colors.white, bg: ink, primary: true)];
      body = kPage(
        header: kHeaderBar(
          title: _thai.text.isEmpty ? (e ? 'New company' : 'บริษัทใหม่') : (_company?.displayName(e) ?? _thai.text),
          badges: [
            if (_taxId.text.isNotEmpty) Text('${e ? 'Tax ID' : 'เลขภาษี'} ${_taxId.text}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
            miss.isEmpty
                ? ImKit.chip(e ? 'Complete' : 'ข้อมูลครบ', ImKit.okSoft, ImKit.ok)
                : ImKit.chip(e ? '${miss.length} missing' : 'ยังไม่ครบ ${miss.length} ช่อง', ImKit.redSoft, ImKit.red),
            if (_editing) kEditingBadge(),
          ],
          acts: acts,
          busy: _saving,
        ),
        top: _isNew ? null : _kpis(),
        sections: [
          (0, e ? 'Company' : 'บริษัท', _mainCard()),
          (1, e ? 'Address' : 'ที่อยู่', _addressCard()),
          (2, e ? 'System' : 'ระบบ', _systemCard()),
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
            onPressed: _saving
                ? null
                : () async {
                    if (isDirty && !await confirmDiscardChanges(context, e)) return;
                    _editing = false;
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
