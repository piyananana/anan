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
import '../services/sa_auth_service.dart';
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
  String _uiFont = FontProvider.defaultFont;
  // หมายเลขเครื่อง → สัญญาบำรุงรักษา (user 2026-12-20): ผลปุ่ม "ตรวจสอบ" ของข้อความใน _serial ณ ตอนกด
  Map<String, dynamic>? _verify;
  String? _verifiedText;
  bool _verifying = false;
  List<Map<String, dynamic>> _serialLog = const [];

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

  String _fp() => jsonEncode([for (final c in _ctrls) c.text.trim(), _startDate?.toIso8601String(), _uiFont]);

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
    _verify = null;
    _verifiedText = null;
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
    try {
      final log = await _svc.fetchSerialLog();
      if (mounted) setState(() => _serialLog = log);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  /// หมายเลขเครื่องในช่องต่างจากที่บันทึกไว้ (ตัดช่องว่าง/ขีด ไม่สนตัวพิมพ์)
  static String _snKey(String? s) => (s ?? '').toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  bool get _serialChanged => _serial.text.trim().isNotEmpty && _snKey(_serial.text) != _snKey(_company?.serialNumber);

  Future<bool> _verifySerial() async {
    final text = _serial.text.trim();
    if (text.isEmpty) return false;
    setState(() => _verifying = true);
    try {
      final r = await _svc.verifySerial(text, _taxId.text.trim());
      if (!mounted) return false;
      setState(() {
        _verify = r;
        _verifiedText = text;
      });
      return r['status'] == 'verified';
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      return false;
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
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
    // หมายเลขเครื่องใหม่ต้องตรวจผ่านก่อนบันทึก (backend ตรวจซ้ำ)
    if (_serialChanged && !await _verifySerial()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e ? 'The serial number did not pass verification — see the result under the field' : 'หมายเลขเครื่องตรวจสอบไม่ผ่าน — ดูผลใต้ช่องหมายเลขเครื่อง'),
            backgroundColor: Colors.red));
      }
      return;
    }
    if (!mounted) return;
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
      // แถบเตือนสัญญาบำรุงรักษาหน้า Home ใช้ข้อมูลบริษัทใน AuthService
      if (mounted) context.read<AuthService>().setCompany(_company);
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
    final c = _company;
    final days = c?.maintenanceDaysLeft;
    return kCard(
      title: e ? 'System and license' : 'ระบบและสัญญา',
      trailing: _taxId.text.trim().isEmpty
          ? null
          : Text('${e ? 'Tax ID of this company' : 'เลขประจำตัวผู้เสียภาษีของบริษัทนี้'}: ${_taxId.text.trim()}', style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
      child: kGroups([
        kGroup(1, e ? 'Serial number' : 'หมายเลขเครื่อง', ImKit.gDoc, [
          TextField(
            controller: _serial,
            readOnly: ro,
            minLines: 2,
            maxLines: 4,
            style: const TextStyle(fontSize: 13.5, fontFamily: 'monospace', height: 1.5),
            decoration: kDec(e ? 'Serial number (from the ANAN provider — paste the whole code)' : 'หมายเลขเครื่อง (ได้รับจากผู้ให้บริการ ANAN — คัดลอกมาวางทั้งชุด)', editable: !ro),
            onChanged: (_) => setState(() {}),
          ),
          if (!ro)
            Row(children: [
              FilledButton.icon(
                onPressed: _verifying || _serial.text.trim().isEmpty ? null : _verifySerial,
                icon: _verifying
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.verified_user_outlined, size: 18),
                label: Text(e ? 'Verify' : 'ตรวจสอบ'),
                style: FilledButton.styleFrom(backgroundColor: ImKit.bar),
              ),
              const SizedBox(width: 10),
              Expanded(child: kNote(e ? 'A new serial number can be saved only after it passes verification' : 'หมายเลขเครื่องใหม่บันทึกได้เมื่อตรวจสอบผ่านเท่านั้น')),
            ]),
          _serialResult(),
        ]),
        kGroup(2, e ? 'Maintenance contract' : 'สัญญาบำรุงรักษา', ImKit.gMore, [
          kDate(e ? 'System start date' : 'วันที่เริ่มใช้งานระบบ', _startDate, ro ? null : (d) => setState(() => _startDate = d)),
          kRow([
            kDate(e ? 'Contract from' : 'สัญญาบำรุงรักษาเริ่ม', c?.maintenanceStartDate, null),
            kDate(e ? 'Contract until' : 'สัญญาบำรุงรักษาถึง', c?.maintenanceContractDate, null),
          ]),
          kNote(
            days == null
                ? (e ? 'Calculated from the serial number — cannot be edited' : 'คำนวณจากหมายเลขเครื่อง — แก้ไขเองไม่ได้')
                : '${days < 0 ? (e ? 'Expired ${-days} days ago' : 'หมดอายุแล้ว ${-days} วัน') : (e ? '$days days left' : 'เหลือ $days วัน')} · '
                    '${e ? 'calculated from the serial number — cannot be edited' : 'คำนวณจากหมายเลขเครื่อง — แก้ไขเองไม่ได้'}',
            color: days != null && days <= 30 ? ImKit.red : ImKit.ink3,
          ),
        ]),
        kGroup(3, e ? 'System font' : 'ฟอนต์ของระบบ', ImKit.gFin, [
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

  static String _ymd(dynamic s) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('${s ?? ''}');
    return m == null ? '' : '${m[3]}/${m[2]}/${m[1]}';
  }

  /// กล่องผลการตรวจหมายเลขเครื่อง — ผลปุ่ม "ตรวจสอบ" ของข้อความในช่อง หรือสถานะของหมายเลขที่บันทึกไว้
  Widget _serialResult() {
    final e = _isEnglish;
    final c = _company;
    final text = _serial.text.trim();
    final fresh = _verify != null && _verifiedText == text;
    String status;
    String? snTax, start, end;
    int? issue;
    if (fresh) {
      status = '${_verify!['status']}';
      snTax = _verify!['tax_id'] as String?;
      start = _ymd(_verify!['start_date']);
      end = _ymd(_verify!['end_date']);
      issue = (_verify!['issue_no'] as num?)?.toInt();
    } else if (_serialChanged) {
      return kNote(e ? 'New serial number — press Verify to check it' : 'หมายเลขเครื่องใหม่ — กด "ตรวจสอบ" เพื่อดูผล', color: ImKit.blue);
    } else if (c == null) {
      return const SizedBox.shrink();
    } else {
      status = c.serialStatus;
      snTax = c.serialTaxId;
      start = c.maintenanceStartDate == null ? null : DateFormat('dd/MM/yyyy').format(c.maintenanceStartDate!);
      end = c.maintenanceContractDate == null ? null : DateFormat('dd/MM/yyyy').format(c.maintenanceContractDate!);
      issue = c.serialIssueNo;
    }
    final ownTax = _taxId.text.trim().replaceAll(RegExp(r'\D'), '');
    late final Color bg, fg, line;
    late final IconData icon;
    late final String title;
    String detail;
    switch (status) {
      case 'verified':
        (bg, fg, line, icon) = (ImKit.okSoft, ImKit.ok, const Color(0xFFB7DCC3), Icons.check_circle_outline);
        title = e ? 'Valid serial number — issued by the ANAN provider' : 'หมายเลขเครื่องถูกต้อง — ออกโดยผู้ให้บริการ ANAN';
        detail = e
            ? 'Tax ID $snTax matches this company · contract $start – $end · issue $issue'
            : 'เลขผู้เสียภาษี $snTax ตรงกับบริษัท · สัญญา $start – $end · ออกรหัสครั้งที่ $issue';
      case 'mismatch':
        (bg, fg, line, icon) = (ImKit.redSoft, ImKit.red, const Color(0xFFF1C0BA), Icons.highlight_off);
        title = e ? 'This serial number was issued to another company' : 'หมายเลขเครื่องนี้ออกให้บริษัทอื่น';
        detail = e
            ? 'In the code: $snTax · this company: $ownTax — ask the provider for this company\'s code'
            : 'ในรหัส: $snTax · บริษัทนี้: $ownTax — ติดต่อผู้ให้บริการเพื่อขอรหัสของบริษัทนี้';
      case 'invalid':
        (bg, fg, line, icon) = (ImKit.redSoft, ImKit.red, const Color(0xFFF1C0BA), Icons.highlight_off);
        title = e ? 'Invalid serial number' : 'หมายเลขเครื่องไม่ถูกต้อง';
        detail = e
            ? 'Wrong format or the signature does not match (copied incompletely or a character was changed) — copy the whole code again'
            : 'รูปแบบไม่ถูกต้อง หรือลายเซ็นไม่ตรง (คัดลอกมาไม่ครบ หรือมีการแก้ตัวอักษร) — คัดลอกใหม่ทั้งชุด';
      default:
        (bg, fg, line, icon) = (ImKit.goldSoft, ImKit.amber, const Color(0xFFF0D68E), Icons.warning_amber_rounded);
        title = e ? 'No verified serial number yet' : 'ยังไม่มีหมายเลขเครื่องที่ตรวจสอบได้';
        detail = end == null
            ? (e ? 'Enter the serial number from the ANAN provider' : 'ใส่หมายเลขเครื่องที่ได้รับจากผู้ให้บริการ ANAN')
            : (e ? 'Using the previously recorded date $end for now — enter a serial number to update it' : 'ใช้วันที่ที่บันทึกไว้เดิม $end ไปก่อน — ใส่หมายเลขเครื่องเพื่อปรับปรุง');
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: bg, border: Border.all(color: line), borderRadius: BorderRadius.circular(8)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: fg, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: fg, fontSize: 13.5)),
            const SizedBox(height: 2),
            Text(detail, style: const TextStyle(fontSize: 12.5, color: Colors.black87)),
          ]),
        ),
      ]),
    );
  }

  Widget _serialLogCard() {
    final e = _isEnglish;
    String short(dynamic s) {
      final t = '${s ?? ''}';
      return t.length <= 24 ? t : '${t.substring(0, 12)}…${t.substring(t.length - 5)}';
    }

    String at(dynamic s) {
      final d = DateTime.tryParse('${s ?? ''}');
      return d == null ? '' : DateFormat('dd/MM/yyyy HH:mm').format(d.toLocal());
    }

    return kCard(
      title: e ? 'Serial number history' : 'ประวัติหมายเลขเครื่อง',
      count: '${_serialLog.length}',
      child: kTable(
        [
          KCol(e ? 'Saved at' : 'วันที่บันทึก', 3),
          KCol(e ? 'By' : 'ผู้บันทึก', 2),
          KCol(e ? 'Issue' : 'ครั้งที่', 1, num: true),
          KCol(e ? 'Until (old)' : 'สัญญาถึง (เดิม)', 2),
          KCol(e ? 'Until (new)' : 'สัญญาถึง (ใหม่)', 2),
          KCol(e ? 'Serial number' : 'หมายเลขเครื่อง', 4),
        ],
        [
          for (final r in _serialLog)
            [
              kCell(at(r['created_at'])),
              kCell('${r['created_by'] ?? ''}'),
              kCell('${r['issue_no'] ?? ''}', mono: true),
              kCell(r['old_end_date'] == null ? (e ? '(entered manually / none)' : '(ใส่วันที่เอง / ไม่มี)') : _ymd(r['old_end_date']),
                  color: r['old_end_date'] == null ? ImKit.ink3 : null),
              kCell(_ymd(r['new_end_date']), bold: true),
              Tooltip(message: '${r['serial_number'] ?? ''}', child: kCell(short(r['serial_number']), color: ImKit.ink2)),
            ],
        ],
        minWidth: 760,
        empty: e ? 'No serial number entered yet' : 'ยังไม่มีการใส่หมายเลขเครื่อง',
      ),
    );
  }

  Widget _kpis() {
    final e = _isEnglish;
    final s = _summary;
    int n(String k) => (s?[k] as num?)?.toInt() ?? 0;
    final c = _company;
    final maint = c?.maintenanceContractDate;
    final days = c?.maintenanceDaysLeft;
    final verified = c?.serialStatus == 'verified';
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
        c?.serialBroken == true
            ? (e ? 'serial number invalid' : 'หมายเลขเครื่องไม่ถูกต้อง')
            : '${days == null ? (e ? 'not set' : 'ยังไม่ได้ระบุ') : (days < 0 ? (e ? 'expired' : 'หมดอายุแล้ว') : (e ? '$days days left' : 'เหลือ $days วัน'))}'
                ' · ${verified ? (e ? 'verified' : 'ตรวจสอบแล้ว') : (e ? 'not verified' : 'ยังไม่ตรวจสอบ')}',
        warn: !verified || days == null || days <= 30,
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
          if (!_isNew) (3, e ? 'Serial history' : 'ประวัติหมายเลขเครื่อง', _serialLogCard()),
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
