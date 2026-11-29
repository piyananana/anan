// lib/cd/widgets/cd_zipcode_detail_widget.dart — ตำบล อำเภอ จังหวัด รหัสไปรษณีย์ แบบ B ของ IM (user 2026-11-29)
//   แถบหัว + ตัวเลขสรุป (ตำบลในอำเภอ / ในจังหวัด / ที่ใช้รหัสไปรษณีย์เดียวกัน) + ข้อมูลพื้นที่
//   + ตารางตำบลอื่นที่ใช้รหัสไปรษณีย์เดียวกัน (กดแถว = เปิด) — คำนวณจากรายการทั้งหมดที่โหลดในแผงซ้าย
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../models/cd_zipcode.dart';
import 'cd_master_base.dart';

class ZipcodeDetailWidget extends StatefulWidget {
  final Mode mode;
  final Zipcode? selected;
  final List<Zipcode> allRows;
  final Future<void> Function(Zipcode) onSubmit;
  final VoidCallback onCancel;
  final bool isPlaceholder;
  final int requestSeq;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final ValueChanged<Zipcode>? onOpen;

  const ZipcodeDetailWidget({
    super.key,
    required this.mode,
    this.selected,
    this.allRows = const [],
    required this.onSubmit,
    required this.onCancel,
    this.isPlaceholder = false,
    this.requestSeq = 0,
    this.onEdit,
    this.onDelete,
    this.onOpen,
  });

  @override
  State<ZipcodeDetailWidget> createState() => ZipcodeDetailWidgetState();
}

class ZipcodeDetailWidgetState extends State<ZipcodeDetailWidget> with ImMasterKit implements CdDirtyCheck {
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _sub = TextEditingController();
  final _district = TextEditingController();
  final _province = TextEditingController();
  final _zip = TextEditingController();
  bool _isSaving = false;
  String _snapshot = '';

  @override
  bool get isDirty => !kitReadOnly && !widget.isPlaceholder && _fingerprint() != _snapshot;

  @override
  void initState() {
    super.initState();
    _apply();
  }

  @override
  void didUpdateWidget(covariant ZipcodeDetailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected && widget.mode == oldWidget.mode && widget.requestSeq == oldWidget.requestSeq) return;
    _apply();
    kScrollTop();
  }

  @override
  void dispose() {
    for (final c in [_sub, _district, _province, _zip]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final d = widget.mode == Mode.add ? null : widget.selected;
    _sub.text = d?.subDistrict ?? '';
    _district.text = d?.district ?? '';
    _province.text = d?.province ?? '';
    _zip.text = d?.zipcode ?? '';
    _snapshot = widget.mode == Mode.add ? '' : _fingerprint();
  }

  Zipcode _build() => Zipcode(
        id: widget.mode == Mode.add ? null : widget.selected?.id,
        subDistrict: _sub.text.trim(),
        district: _district.text.trim(),
        province: _province.text.trim(),
        zipcode: _zip.text.trim(),
      );

  String _fingerprint() => jsonEncode([_sub.text.trim(), _district.text.trim(), _province.text.trim(), _zip.text.trim()]);

  Future<void> _submit() async {
    final e = _isEnglish;
    String? err;
    if ([_sub, _district, _province, _zip].any((c) => c.text.trim().isEmpty)) {
      err = e ? 'Please fill in every field' : 'โปรดระบุให้ครบทุกช่อง';
    } else if (!RegExp(r'^\d{5}$').hasMatch(_zip.text.trim())) {
      err = e ? 'Zipcode must be 5 digits' : 'รหัสไปรษณีย์ต้องเป็นตัวเลข 5 หลัก';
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
    return kCard(
      title: e ? 'Area details' : 'ข้อมูลพื้นที่',
      trailing: kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Main' : 'ข้อมูลหลัก', ImKit.gDoc, [
          kRow([kTxt(e ? 'Sub-district *' : 'ตำบล/แขวง *', _sub), kTxt(e ? 'District *' : 'อำเภอ/เขต *', _district)]),
          kRow([kTxt(e ? 'Province *' : 'จังหวัด *', _province), kTxt(e ? 'Zipcode *' : 'รหัสไปรษณีย์ *', _zip, digitsOnly: true)]),
        ]),
      ]),
    );
  }

  Widget _sameZipCard() {
    final e = _isEnglish;
    final cur = widget.selected;
    final others = widget.allRows.where((z) => z.zipcode == _zip.text.trim() && z.id != cur?.id).toList()
      ..sort((a, b) => '${a.province}${a.district}${a.subDistrict}'.compareTo('${b.province}${b.district}${b.subDistrict}'));
    return kCard(
      title: e ? 'Other sub-districts with zipcode ${_zip.text} (${others.length})' : 'ตำบลอื่นที่ใช้รหัสไปรษณีย์ ${_zip.text} (${others.length})',
      count: e ? 'Tap a row to open' : 'กดที่แถวเพื่อเปิด',
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Sub-district' : 'ตำบล', 5), KCol(e ? 'District' : 'อำเภอ', 5), KCol(e ? 'Province' : 'จังหวัด', 5)],
        [for (final z in others) [kCell(z.subDistrict), kCell(z.district), kCell(z.province)]],
        onTap: widget.onOpen == null ? null : [for (final z in others) () => widget.onOpen!(z)],
        minWidth: 480,
        empty: e ? 'No other sub-district uses this zipcode' : 'ไม่มีตำบลอื่นใช้รหัสไปรษณีย์นี้',
      ),
    );
  }

  Widget _kpis() {
    final e = _isEnglish;
    final all = widget.allRows;
    final inDistrict = all.where((z) => z.province == _province.text.trim() && z.district == _district.text.trim()).length;
    final inProvince = all.where((z) => z.province == _province.text.trim()).toList();
    final districts = {for (final z in inProvince) z.district}.length;
    final sameZip = all.where((z) => z.zipcode == _zip.text.trim()).length;
    return kKpis([
      ImKpi(e ? 'In this district' : 'ในอำเภอนี้', '$inDistrict', e ? 'sub-districts' : 'ตำบล'),
      ImKpi(e ? 'In this province' : 'ในจังหวัดนี้', '${inProvince.length}', e ? '$districts districts' : '$districts อำเภอ'),
      ImKpi(e ? 'Same zipcode' : 'รหัสไปรษณีย์เดียวกัน', '$sameZip', e ? 'sub-districts using ${_zip.text}' : 'ตำบลที่ใช้ ${_zip.text}'),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    if (widget.isPlaceholder) {
      return kPlaceholder(Icons.place_outlined, e ? 'Select an area on the left, or press "Add"' : 'เลือกพื้นที่จากรายการด้านซ้าย หรือกด "เพิ่ม"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final saved = !isAdd && widget.selected?.id != null;
    return kPage(
      header: kHeaderBar(
        code: isAdd ? null : widget.selected?.zipcode,
        title: isAdd ? (e ? 'New area' : 'พื้นที่ใหม่') : _sub.text,
        badges: [
          if (!isAdd) Text('${_district.text} · ${_province.text}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
          if (!ro) kEditingBadge(),
        ],
        busy: _isSaving,
        acts: kStdActs(saving: _isSaving, onEdit: widget.onEdit, onDelete: widget.onDelete, onClose: widget.onCancel, onCancel: widget.onCancel, onSave: _submit),
      ),
      top: saved ? _kpis() : null,
      sections: [
        (0, e ? 'Main' : 'ข้อมูลหลัก', _mainCard()),
        if (saved) (1, e ? 'Same zipcode' : 'รหัสไปรษณีย์เดียวกัน', _sameZipCard()),
      ],
    );
  }
}
