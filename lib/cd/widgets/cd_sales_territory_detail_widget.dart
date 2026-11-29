// lib/cd/widgets/cd_sales_territory_detail_widget.dart — เขตการขาย แบบ B ของ IM (user 2026-11-29)
//   แถบหัว (+ เขตย่อย) + ตัวเลขสรุป (เขตย่อย พนักงานขาย ลูกค้า รวมเขตย่อย) + ข้อมูลเขต + พนักงานขายในเขต
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../models/cd_master_summary.dart';
import '../models/cd_sales_territory.dart';
import '../services/cd_sales_territory_service.dart';
import 'cd_master_base.dart';

String cdDateText(DateTime? d) => d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

Widget cdDateStateChip(CdDateState s, bool e) => switch (s) {
      CdDateState.active => ImKit.chip(e ? 'In effect' : 'มีผล', ImKit.okSoft, ImKit.ok),
      CdDateState.expired => ImKit.chip(e ? 'Expired' : 'หมดอายุ', ImKit.redSoft, ImKit.red),
      CdDateState.future => ImKit.chip(e ? 'Not yet' : 'ยังไม่ถึงวัน', ImKit.goldSoft, ImKit.amber),
    };

class SalesTerritoryDetailWidget extends StatefulWidget {
  final Mode mode;
  final SalesTerritory? selected;
  final SalesTerritory? template; // เพิ่มเขตย่อย: parentId ตั้งไว้แล้ว
  final List<SalesTerritory> allRows;
  final Future<void> Function(SalesTerritory) onSubmit;
  final VoidCallback onCancel;
  final bool isPlaceholder;
  final int requestSeq;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onAddChild;

  const SalesTerritoryDetailWidget({
    super.key,
    required this.mode,
    this.selected,
    this.template,
    this.allRows = const [],
    required this.onSubmit,
    required this.onCancel,
    this.isPlaceholder = false,
    this.requestSeq = 0,
    this.onEdit,
    this.onDelete,
    this.onAddChild,
  });

  @override
  State<SalesTerritoryDetailWidget> createState() => SalesTerritoryDetailWidgetState();
}

class SalesTerritoryDetailWidgetState extends State<SalesTerritoryDetailWidget> with ImMasterKit implements CdDirtyCheck {
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _code = TextEditingController();
  final _nameTh = TextEditingController();
  final _nameEn = TextEditingController();
  final _sort = TextEditingController();
  final _desc = TextEditingController();
  int? _parentId;
  DateTime? _from;
  DateTime? _to;
  bool _isActive = true;
  bool _isSaving = false;
  String _snapshot = '';
  CdTerritorySummary? _summary;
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
  void didUpdateWidget(covariant SalesTerritoryDetailWidget oldWidget) {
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
    for (final c in [_code, _nameTh, _nameEn, _sort, _desc]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final d = widget.mode == Mode.add ? null : widget.selected;
    _code.text = d?.territoryCode ?? '';
    _nameTh.text = d?.territoryNameThai ?? '';
    _nameEn.text = d?.territoryNameEng ?? '';
    _sort.text = '${d?.sortOrder ?? 0}';
    _desc.text = d?.description ?? '';
    _parentId = widget.mode == Mode.add ? widget.template?.parentId : d?.parentId;
    _from = d?.effectiveDateFrom;
    _to = d?.effectiveDateTo;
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
      final s = await SalesTerritoryService().fetchSummary(id);
      if (mounted && _summaryFor == id) setState(() => _summary = s);
    } catch (_) {
      if (mounted && _summaryFor == id) setState(() => _summary = null);
    }
    if (mounted && _summaryFor == id) setState(() => _summaryLoading = false);
  }

  SalesTerritory _build() => SalesTerritory(
        id: widget.mode == Mode.add ? null : widget.selected?.id,
        territoryCode: _code.text.trim().toUpperCase(),
        territoryNameThai: _nameTh.text.trim(),
        territoryNameEng: _nameEn.text.trim().isEmpty ? null : _nameEn.text.trim(),
        parentId: _parentId,
        sortOrder: int.tryParse(_sort.text.trim()) ?? 0,
        description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
        effectiveDateFrom: _from,
        effectiveDateTo: _to,
        isActive: _isActive,
      );

  String _fingerprint() {
    try {
      return jsonEncode(_build().toJson());
    } catch (_) {
      return '';
    }
  }

  // เขตแม่ที่เลือกได้: ไม่ใช่ตัวเองหรือเขตย่อยของตัวเอง (กันวน)
  Set<int> _descendants(int id) {
    final out = <int>{id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final t in widget.allRows) {
        if (t.id != null && t.parentId != null && out.contains(t.parentId) && out.add(t.id!)) grew = true;
      }
    }
    return out;
  }

  Future<void> _submit() async {
    final e = _isEnglish;
    String? err;
    if (_code.text.trim().isEmpty) {
      err = e ? 'Please enter the territory code' : 'โปรดระบุรหัสเขต';
    } else if (_nameTh.text.trim().isEmpty) {
      err = e ? 'Please enter the Thai name' : 'โปรดระบุชื่อ (ไทย)';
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
    final blocked = widget.selected?.id == null || widget.mode == Mode.add ? <int>{} : _descendants(widget.selected!.id!);
    final parents = widget.allRows.where((t) => t.id != null && !blocked.contains(t.id)).toList()..sort((a, b) => a.territoryCode.compareTo(b.territoryCode));
    return kCard(
      title: e ? 'Territory details' : 'ข้อมูลเขตการขาย',
      trailing: kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Main' : 'ข้อมูลหลัก', ImKit.gDoc, [
          kRow([
            kTxt(e ? 'Territory code *' : 'รหัสเขต *', _code, editable: widget.mode == Mode.add, cap: TextCapitalization.characters),
            kDd<int?>(
                e ? 'Parent territory' : 'เขตแม่',
                _parentId,
                [
                  DropdownMenuItem<int?>(value: null, child: Text(e ? '— Top level —' : '— เขตหลัก —')),
                  for (final t in parents) DropdownMenuItem<int?>(value: t.id, child: Text('${t.territoryCode} ${cdName(t.territoryNameThai, t.territoryNameEng, e)}', overflow: TextOverflow.ellipsis)),
                ],
                ro ? null : (v) => setState(() => _parentId = v),
                auto: false),
          ]),
          kTxt(e ? 'Name (TH) *' : 'ชื่อ (ไทย) *', _nameTh),
          kTxt(e ? 'Name (EN)' : 'ชื่อ (อังกฤษ)', _nameEn),
          kRow([
            kDate(e ? 'Effective from' : 'มีผลตั้งแต่', _from, ro ? null : (d) => setState(() => _from = d)),
            kDate(e ? 'To' : 'ถึง', _to, ro ? null : (d) => setState(() => _to = d)),
            kTxt(e ? 'Sort order' : 'ลำดับ', _sort, digitsOnly: true, numeric: true),
          ], [3, 3, 2]),
          kTxt(e ? 'Description' : 'คำอธิบาย', _desc),
          kChecks([kCk(e ? 'Active' : 'ใช้งาน', _isActive, ro ? null : (v) => setState(() => _isActive = v))]),
        ]),
      ]),
    );
  }

  Widget _salespeopleCard() {
    final e = _isEnglish;
    final s = _summary;
    final list = s?.salespeople ?? const <CdTerritorySalesperson>[];
    return kCard(
      title: e ? 'Salespersons in this territory (${list.length})' : 'พนักงานขายในเขตนี้ (${list.length})',
      count: e ? 'Set on the salesperson screen' : 'ตั้งที่หน้าพนักงานขาย',
      trailing: kGhost(e ? 'Salespersons' : 'ไปหน้าพนักงานขาย', Icons.open_in_new, () => ImKit.openMenu(context, 'SalespersonScreen', 'พนักงานขาย', 'Salesperson', e)),
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Code' : 'รหัส', 3), KCol(e ? 'Name' : 'ชื่อ', 7), KCol(e ? 'Main territory' : 'เขตหลัก', 2), KCol(e ? 'Effective' : 'มีผล', 5)],
        [
          for (final p in list)
            [
              kCell(p.code, mono: true, color: p.isActive ? null : ImKit.ink3),
              kCell(p.name(e), color: p.isActive ? null : ImKit.ink3),
              p.isPrimary ? ImKit.chip(e ? 'Main' : 'หลัก', ImKit.okSoft, ImKit.ok) : kCell(''),
              kCell([p.dateFrom ?? '', p.dateTo ?? ''].any((x) => x.isNotEmpty) ? '${_ymd(p.dateFrom)} – ${_ymd(p.dateTo)}' : '', mono: true),
            ],
        ],
        minWidth: 600,
        empty: _summaryLoading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? 'No salesperson in this territory' : 'ยังไม่มีพนักงานขายในเขตนี้'),
      ),
    );
  }

  String _ymd(String? s) {
    if (s == null || s.length < 10) return '';
    return '${s.substring(8, 10)}/${s.substring(5, 7)}/${s.substring(0, 4)}';
  }

  Widget _kpis() {
    final e = _isEnglish;
    final s = _summary;
    if (s == null) return kKpis(const [], loading: _summaryLoading);
    return kKpis([
      ImKpi(e ? 'Sub-territories' : 'เขตย่อย', '${s.subCount}', e ? 'all levels' : 'ทุกชั้น'),
      ImKpi(e ? 'Salespersons' : 'พนักงานขาย', '${s.salespeople.length}', e ? '${s.salespersonCountAll} incl. sub-territories' : 'รวมเขตย่อย ${s.salespersonCountAll}'),
      ImKpi(e ? 'Customers' : 'ลูกค้า', '${s.customerCount}', e ? '${s.customerCountAll} incl. sub-territories' : 'รวมเขตย่อย ${s.customerCountAll}'),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    if (widget.isPlaceholder) {
      return kPlaceholder(Icons.map_outlined, e ? 'Select a territory on the left, or press "Add territory"' : 'เลือกเขตการขายจากรายการด้านซ้าย หรือกด "เพิ่มเขตหลัก"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final saved = !isAdd && widget.selected?.id != null;
    final parent = widget.allRows.where((t) => t.id == _parentId).firstOrNull;
    final subCount = widget.allRows.where((t) => t.parentId != null && t.parentId == widget.selected?.id).length;
    return kPage(
      header: kHeaderBar(
        code: isAdd ? null : widget.selected?.territoryCode,
        title: isAdd ? (parent == null ? (e ? 'New territory' : 'เขตการขายใหม่') : (e ? 'New sub-territory of ${parent.territoryCode}' : 'เขตย่อยใหม่ของ ${parent.territoryCode}')) : cdName(_nameTh.text, _nameEn.text, e),
        badges: [
          if (!isAdd) _isActive ? cdDateStateChip(cdDateState(_from, _to), e) : ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
          Text(
              [
                parent == null ? (e ? 'top level' : 'เขตหลัก') : '${e ? 'under' : 'อยู่ใต้'} ${parent.territoryCode}',
                if (saved && subCount > 0) (e ? '$subCount sub-territory(ies)' : '$subCount เขตย่อย'),
              ].join(' · '),
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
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
          extra: [if (widget.onAddChild != null) DocBarAction(e ? '+ Sub-territory' : '＋ เขตย่อย', widget.onAddChild, fg: kInk)],
        ),
      ),
      top: saved ? _kpis() : null,
      sections: [
        (0, e ? 'Main' : 'ข้อมูลหลัก', _mainCard()),
        if (saved) (1, e ? 'Salespersons' : 'พนักงานขาย', _salespeopleCard()),
      ],
    );
  }
}
