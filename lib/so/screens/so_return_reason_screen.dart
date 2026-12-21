// lib/so/screens/so_return_reason_screen.dart — รหัสเหตุผลฝั่งขาย แบบ B ของ IM (user 2026-12-19/20 รายงานวิเคราะห์การขาย ระยะ 3)
//   SoReturnReasonScreen = เหตุผลการคืนสินค้า/ลดหนี้ · SoLostReasonScreen = เหตุผลที่ไม่ได้งาน (ใบเสนอราคา) — หน้าจอเดียวกัน ต่างที่ SoReasonKind
//   ซ้าย: การ์ดเหตุผล (กลุ่มสาเหตุ + จำนวนเอกสารที่ใช้) + ตัวกรอง / ขวา: โหมดดู → แก้ไข / ลบ ที่แถบหัว
//   รหัสแก้ไม่ได้หลังสร้าง · ลบได้เฉพาะที่ยังไม่มีเอกสารใช้ (ที่ใช้แล้วให้ปิดการใช้งาน)
//   คืน: ใบรับคืน/ลดหนี้ IM '35'/'40' และใบลดหนี้ AR '50'/'55' · backend: /so/return_reason (utils/returnReason.js)
//   ไม่ได้งาน: ปิดใบเสนอราคาที่ยังสั่งไม่ครบ · backend: /so/lost_reason (utils/lostReason.js)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:anan/config/api_http.dart' as http;
import '../../sa/services/sa_auth_service.dart';
import '../../cd/widgets/cd_master_base.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../widgets/so_return_reason.dart';

// เพิ่ม/แก้/ลบ อยู่ในไฟล์นี้เท่านั้น — หน้าเอกสารใช้ไฟล์ร่วมเฉพาะอ่าน
// (url มาจาก SoReasonKind ตัวสร้างตารางสิทธิ์อ่านไม่ออก — ผูกกับเมนูด้วย EXTRA ใน anan_backend/config/permRules.js)
Future<ReturnReason> _saveReason(SoReasonKind k, ReturnReason r) async {
  final h = {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};
  final res = r.id == null
      ? await http.post(Uri.parse(k.url), headers: h, body: jsonEncode(r.toJson()))
      : await http.put(Uri.parse('${k.url}/${r.id}'), headers: h, body: jsonEncode(r.toJson()));
  if (res.statusCode != 200 && res.statusCode != 201) throw Exception(ReturnReasonService().err(res));
  ReturnReasonService.clearCache();
  return ReturnReason.fromJson(Map<String, dynamic>.from(jsonDecode(res.body) as Map));
}

Future<void> _deleteReason(SoReasonKind k, int id) async {
  final h = await AuthService().getAuthHeader();
  final res = await http.delete(Uri.parse('${k.url}/$id'), headers: h);
  if (res.statusCode != 204 && res.statusCode != 200) throw Exception(ReturnReasonService().err(res));
  ReturnReasonService.clearCache();
}

/// ข้อความต่างตามชนิด: คืน / ไม่ได้งาน
/// ฝั่งซื้อ (poRet) ใช้ข้อความ "ส่งคืน" แทน "คืน" ของฝั่งขาย
String _kt(SoReasonKind k, bool e, String retTh, String retEn, String lostTh, String lostEn) => k.isLost
    ? (e ? lostEn : lostTh)
    : k.isPoRet
        ? (e ? retEn.replaceFirst('return', 'vendor return') : retTh.replaceFirst('การคืน', 'การส่งคืน'))
        : (e ? retEn : retTh);

class SoLostReasonScreen extends SoReturnReasonScreen {
  const SoLostReasonScreen({super.key}) : super(kind: SoReasonKind.lost);
}

/// เหตุผลการส่งคืนสินค้าให้ผู้ขาย (user 2026-12-21 วิเคราะห์การจัดซื้อ ระยะ 3) — IM '15'/'20', AP '30'/'55'
class PoReturnReasonScreen extends SoReturnReasonScreen {
  const PoReturnReasonScreen({super.key}) : super(kind: SoReasonKind.poRet);
}

class SoReturnReasonScreen extends StatefulWidget {
  final SoReasonKind kind;
  const SoReturnReasonScreen({super.key, this.kind = SoReasonKind.ret});
  @override
  State<SoReturnReasonScreen> createState() => _State();
}

class _State extends State<SoReturnReasonScreen> with AutomaticKeepAliveClientMixin, CdMasterScreenMixin<ReturnReason, SoReturnReasonScreen> {
  final GlobalKey<_ListState> _listKey = GlobalKey();
  final GlobalKey<_DetailState> _detailKey = GlobalKey();

  @override
  bool get wantKeepAlive => true;
  @override
  GlobalKey get detailKey => _detailKey;
  @override
  bool sameRow(ReturnReason a, ReturnReason b) => a.id == b.id;

  Future<void> _onSubmit(ReturnReason row) async {
    final add = mode == Mode.add;
    final saved = await _saveReason(widget.kind, row);
    savedSnack(add);
    showFresh(await _listKey.currentState?.refresh(), saved);
  }

  void _onDelete() {
    final r = selected;
    if (r?.id == null) return;
    confirmDelete(isEn ? 'Delete reason "${r!.code} ${r.name(true)}"?' : 'ลบเหตุผล "${r!.code} ${r.nameTh}" ?', () => _deleteReason(widget.kind, r.id!), after: () => _listKey.currentState?.refresh());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    isEn = context.watch<LanguageProvider>().isEnglish;
    final perm = MenuScope.of(context);
    final view = mode == Mode.view;
    return ImMasterShell(
      isEnglish: isEn,
      initialListWidth: 340,
      barActions: [
        if (perm?.canCreate ?? true) ImKit.barButton(context, isEn ? 'Add reason' : 'เพิ่มเหตุผล', Icons.add, onAdd, primary: true),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: isEn ? 'Refresh' : 'รีเฟรชรายการ',
          onPressed: () async {
            if (!await confirmLeave()) return;
            final rows = await _listKey.currentState?.refresh();
            final cur = selected;
            cur != null && mode != Mode.add ? showFresh(rows, cur) : close();
          },
        ),
      ],
      list: _List(key: _listKey, kind: widget.kind, selectedId: mode == Mode.view || mode == Mode.edit ? selected?.id : null, onTap: onView),
      detail: mode == Mode.none
          ? _Detail(key: _detailKey, kind: widget.kind, mode: Mode.none, onSubmit: (_) async {}, onCancel: close, isPlaceholder: true, requestSeq: requestSeq)
          : _Detail(
              key: _detailKey,
              kind: widget.kind,
              mode: mode,
              selected: mode == Mode.add ? null : selected,
              onSubmit: _onSubmit,
              onCancel: view ? close : onCancel,
              onEdit: view && (perm?.canEdit ?? true) ? onEdit : null,
              onDelete: view && (perm?.canDelete ?? true) && (selected?.docs ?? 0) == 0 ? _onDelete : null,
              requestSeq: requestSeq,
            ),
    );
  }
}

class _List extends StatefulWidget {
  final SoReasonKind kind;
  final int? selectedId;
  final ValueChanged<ReturnReason> onTap;
  const _List({super.key, required this.kind, required this.selectedId, required this.onTap});
  @override
  State<_List> createState() => _ListState();
}

class _ListState extends State<_List> {
  final _search = TextEditingController();
  List<ReturnReason> _rows = [];
  String? _cat; // null = ทุกกลุ่ม
  bool _inactiveOnly = false, _loading = false;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<List<ReturnReason>?> refresh() async {
    setState(() => _loading = true);
    List<ReturnReason>? out;
    try {
      out = await ReturnReasonService(widget.kind).fetchAll();
      if (mounted) setState(() => _rows = out!);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', ''))));
    }
    if (mounted) setState(() => _loading = false);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final k = widget.kind;
    final q = _search.text.trim().toLowerCase();
    final base = _rows.where((r) => q.isEmpty || r.code.toLowerCase().contains(q) || r.nameTh.toLowerCase().contains(q) || r.nameEn.toLowerCase().contains(q)).toList();
    final shown = base.where((r) => (_cat == null || r.category == _cat) && (!_inactiveOnly || !r.isActive)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่อ',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} reason(s)' : 'เหตุผล ${shown.length} รายการ'),
        filters: [
          ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _cat == null && !_inactiveOnly, onTap: () => setState(() {
            _cat = null;
            _inactiveOnly = false;
          })),
          for (final c in k.categories)
            if (base.any((r) => r.category == c))
              ImMasterFilterChip(label: '${k.categoryName(c, e)} ${base.where((r) => r.category == c).length}', on: _cat == c, onTap: () => setState(() => _cat = _cat == c ? null : c)),
          ImMasterFilterChip(label: '${e ? 'Inactive' : 'หยุดใช้'} ${base.where((r) => !r.isActive).length}', on: _inactiveOnly, onTap: () => setState(() => _inactiveOnly = !_inactiveOnly)),
        ],
      ),
      Expanded(
        child: _loading && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(_kt(k, e, 'ไม่พบเหตุผลการคืน', 'No return reasons found', 'ไม่พบเหตุผลที่ไม่ได้งาน', 'No lost reasons found'), style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final r = shown[i];
                      return ImMasterListCard(
                        code: r.code,
                        chips: [
                          ImKit.chip(k.categoryName(r.category, e), ImKit.blueSoft, ImKit.blue),
                          if (!r.isActive) ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
                        ],
                        name: r.name(e),
                        meta: TextSpan(text: r.docs == 0 ? (e ? 'not used yet' : 'ยังไม่มีเอกสารใช้') : (e ? 'used on ${r.docs} document(s)' : 'ใช้ในเอกสาร ${r.docs} ใบ')),
                        selected: widget.selectedId != null && widget.selectedId == r.id,
                        active: r.isActive,
                        onTap: () => widget.onTap(r),
                      );
                    },
                  ),
      ),
    ]);
  }
}

class _Detail extends StatefulWidget {
  final SoReasonKind kind;
  final Mode mode;
  final ReturnReason? selected;
  final Future<void> Function(ReturnReason) onSubmit;
  final VoidCallback onCancel;
  final bool isPlaceholder;
  final int requestSeq;
  final VoidCallback? onEdit, onDelete;
  const _Detail({super.key, required this.kind, required this.mode, this.selected, required this.onSubmit, required this.onCancel, this.isPlaceholder = false, this.requestSeq = 0, this.onEdit, this.onDelete});
  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> with ImMasterKit implements CdDirtyCheck {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _code = TextEditingController(), _nameTh = TextEditingController(), _nameEn = TextEditingController(), _desc = TextEditingController(), _sort = TextEditingController();
  String _cat = 'other';
  bool _active = true, _saving = false;
  String _snapshot = '';

  @override
  bool get isDirty => !kitReadOnly && !widget.isPlaceholder && _fingerprint() != _snapshot;

  @override
  void initState() {
    super.initState();
    _apply();
  }

  @override
  void didUpdateWidget(covariant _Detail old) {
    super.didUpdateWidget(old);
    if (widget.selected == old.selected && widget.mode == old.mode && widget.requestSeq == old.requestSeq) return;
    _apply();
    kScrollTop();
  }

  @override
  void dispose() {
    for (final c in [_code, _nameTh, _nameEn, _desc, _sort]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final d = widget.mode == Mode.add ? null : widget.selected;
    _code.text = d?.code ?? '';
    _nameTh.text = d?.nameTh ?? '';
    _nameEn.text = d?.nameEn ?? '';
    _desc.text = d?.description ?? '';
    _sort.text = '${d?.sortOrder ?? 0}';
    _cat = d?.category ?? 'other';
    _active = d?.isActive ?? true;
    _snapshot = widget.mode == Mode.add ? '' : _fingerprint();
  }

  ReturnReason _build() => ReturnReason(
        id: widget.mode == Mode.add ? null : widget.selected?.id,
        code: _code.text.trim().toUpperCase(),
        nameTh: _nameTh.text.trim(),
        nameEn: _nameEn.text.trim(),
        category: _cat,
        description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
        sortOrder: int.tryParse(_sort.text.trim()) ?? 0,
        isActive: _active,
      );

  String _fingerprint() => jsonEncode(_build().toJson());

  Future<void> _submit() async {
    final e = _isEnglish;
    final err = _code.text.trim().isEmpty
        ? (e ? 'Please enter the code' : 'โปรดระบุรหัส')
        : _nameTh.text.trim().isEmpty
            ? (e ? 'Please enter the Thai name' : 'โปรดระบุชื่อ (ไทย)')
            : null;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), backgroundColor: Colors.red));
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.onSubmit(_build());
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final k = widget.kind;
    if (widget.isPlaceholder) {
      return kPlaceholder(k.isLost ? Icons.thumb_down_alt_outlined : Icons.assignment_return_outlined, e ? 'Select a reason on the left, or press "Add reason"' : 'เลือกเหตุผลจากรายการด้านซ้าย หรือกด "เพิ่มเหตุผล"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final s = widget.selected;
    return kPage(
      header: kHeaderBar(
        code: isAdd ? null : s?.code,
        title: isAdd ? _kt(k, e, 'เหตุผลการคืนใหม่', 'New return reason', 'เหตุผลที่ไม่ได้งานใหม่', 'New lost reason') : cdName(_nameTh.text, _nameEn.text, e),
        badges: [if (!isAdd) ImKit.activeChip(_active, e), if (!ro) kEditingBadge()],
        busy: _saving,
        acts: kStdActs(saving: _saving, onEdit: widget.onEdit, onDelete: widget.onDelete, onClose: widget.onCancel, onCancel: widget.onCancel, onSave: _submit),
      ),
      top: isAdd || s == null
          ? null
          : kKpis(k.isLost
              ? [
                  ImKpi(e ? 'Closed quotes' : 'ใบเสนอราคาที่ปิด', '${s.quoteDocs}', e ? 'not fully ordered' : 'ยังสั่งไม่ครบ'),
                  ImKpi(e ? 'Value not won' : 'มูลค่าที่ไม่ได้งาน', NumberFormat('#,##0.00').format(s.lostValue), e ? 'part not ordered (base currency)' : 'ส่วนที่ไม่ได้ออกใบสั่งขาย (สกุลเงินหลัก)'),
                ]
              : k.isPoRet
                  ? [
                      ImKpi(e ? 'Vendor returns / credit notes (IM)' : 'ใบส่งคืน/ลดหนี้ผู้ขาย (IM)', '${s.imDocs}', e ? 'documents' : 'ใบ'),
                      ImKpi(e ? 'AP credit notes' : 'ใบลดหนี้ (AP)', '${s.arDocs}', e ? 'incl. those created from IM' : 'รวมที่สร้างจาก IM'),
                    ]
                  : [
                      ImKpi(e ? 'Stock returns / credit notes (IM)' : 'ใบรับคืน/ลดหนี้ (IM)', '${s.imDocs}', e ? 'documents' : 'ใบ'),
                      ImKpi(e ? 'AR credit notes' : 'ใบลดหนี้ (AR)', '${s.arDocs}', e ? 'incl. those created from IM' : 'รวมที่สร้างจาก IM'),
                    ]),
      sections: [
        (
          0,
          e ? 'Main' : 'ข้อมูลหลัก',
          kCard(
            title: _kt(k, e, 'ข้อมูลเหตุผลการคืน', 'Return reason details', 'ข้อมูลเหตุผลที่ไม่ได้งาน', 'Lost reason details'),
            trailing: kLegend(withAuto: false),
            child: kGroups([
              kGroup(1, e ? 'Main' : 'ข้อมูลหลัก', ImKit.gDoc, [
                kTxt(e ? 'Code *' : 'รหัส *', _code, editable: isAdd, cap: TextCapitalization.characters),
                kTxt(e ? 'Name (TH) *' : 'ชื่อ (ไทย) *', _nameTh),
                kTxt(e ? 'Name (EN)' : 'ชื่อ (อังกฤษ)', _nameEn),
                kDd<String>(e ? 'Cause group' : 'กลุ่มสาเหตุ', _cat, [for (final c in k.categories) DropdownMenuItem(value: c, child: Text(k.categoryName(c, e)))],
                    ro ? null : (v) => setState(() => _cat = v ?? 'other'),
                    auto: false),
                kTxt(e ? 'Sort order' : 'ลำดับในรายการ', _sort, digitsOnly: true),
                kTxt(e ? 'Description' : 'คำอธิบาย', _desc),
                kChecks([kCk(e ? 'Active' : 'ใช้งาน', _active, ro ? null : (v) => setState(() => _active = v))]),
                kNote(e
                    ? 'The code cannot be changed after saving. A reason already used on documents cannot be deleted; make it inactive instead.'
                    : 'รหัสแก้ไม่ได้หลังบันทึก · เหตุผลที่มีเอกสารใช้แล้วลบไม่ได้ ให้ปิดการใช้งานแทน'),
              ]),
            ]),
          ),
        ),
      ],
    );
  }
}
