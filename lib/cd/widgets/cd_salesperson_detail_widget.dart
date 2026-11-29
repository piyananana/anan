// lib/cd/widgets/cd_salesperson_detail_widget.dart — พนักงานขาย แบบ B ของ IM (user 2026-11-29)
//   แถบหัว + ตัวเลขสรุป (ยอดขายเดือนนี้ ค่าคอมโดยประมาณ ลูกค้าที่ดูแล เขตการขาย) + ลิงก์ข้ามส่วน
//   ส่วน: ข้อมูลพนักงานขาย (3 กลุ่มสี) / เขตการขาย (ตาราง กดแถว = ตั้งเป็นเขตหลัก / เอาออก) / ลูกค้าที่ดูแล
//   ยอดขาย = ส่วนแบ่งก่อน VAT ของเอกสาร AR ที่ Post แล้ว (ตั้งหนี้/เพิ่มหนี้ บวก, ลดหนี้ ลบ)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/models/sa_user.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/services/sa_user_service.dart';
import '../models/cd_branch.dart';
import '../models/cd_master_summary.dart';
import '../models/cd_sales_territory.dart';
import '../models/cd_salesperson.dart';
import '../services/cd_branch_service.dart';
import '../services/cd_sales_territory_service.dart';
import '../services/cd_salesperson_service.dart';
import 'cd_master_base.dart';
import 'cd_sales_territory_detail_widget.dart' show cdDateStateChip;

class SalespersonDetailWidget extends StatefulWidget {
  final Mode mode;
  final Salesperson? selected;
  final Future<void> Function(Salesperson) onSubmit;
  final VoidCallback onCancel;
  final bool isPlaceholder;
  final int requestSeq;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const SalespersonDetailWidget({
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
  State<SalespersonDetailWidget> createState() => SalespersonDetailWidgetState();
}

class SalespersonDetailWidgetState extends State<SalespersonDetailWidget> with ImMasterKit implements CdDirtyCheck {
  bool _isEnglish = false;

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => widget.mode == Mode.view;

  final _code = TextEditingController();
  final _nameTh = TextEditingController();
  final _nameEn = TextEditingController();
  final _taxId = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _address = TextEditingController();
  final _commission = TextEditingController();
  String _type = 'EMPLOYEE';
  int? _branchId;
  String? _branchName;
  int? _userId;
  String? _userName;
  DateTime? _from;
  DateTime? _to;
  bool _isActive = true;
  List<SalespersonTerritory> _territories = [];

  bool _isSaving = false;
  String _snapshot = '';
  CdSalespersonSummary? _summary;
  bool _summaryLoading = false;
  int? _summaryFor;

  static final _money = NumberFormat('#,##0.00');

  @override
  bool get isDirty => !kitReadOnly && !widget.isPlaceholder && _fingerprint() != _snapshot;

  @override
  void initState() {
    super.initState();
    _apply();
    _loadSummary();
  }

  @override
  void didUpdateWidget(covariant SalespersonDetailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected && widget.mode == oldWidget.mode && widget.requestSeq == oldWidget.requestSeq) return;
    final same = widget.selected?.id != null && widget.selected?.id == oldWidget.selected?.id;
    final onlyFull = same && widget.mode == oldWidget.mode && widget.requestSeq == oldWidget.requestSeq;
    _apply();
    if (!same) _summaryFor = null;
    _loadSummary(force: !onlyFull && same && widget.mode == Mode.view);
    if (!onlyFull) kScrollTop();
  }

  @override
  void dispose() {
    for (final c in [_code, _nameTh, _nameEn, _taxId, _phone, _email, _address, _commission]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final d = widget.mode == Mode.add ? null : widget.selected;
    _code.text = d?.salespersonCode ?? '';
    _nameTh.text = d?.salespersonNameThai ?? '';
    _nameEn.text = d?.salespersonNameEng ?? '';
    _taxId.text = d?.taxId ?? '';
    _phone.text = d?.phone ?? '';
    _email.text = d?.email ?? '';
    _address.text = d?.address ?? '';
    _commission.text = NumberFormat('0.####').format(d?.commissionRate ?? 0);
    _type = d?.salespersonType ?? 'EMPLOYEE';
    _branchId = d?.branchId;
    _branchName = d?.branchNameThai;
    _userId = d?.userId;
    _userName = d?.userNameRef;
    _from = d?.effectiveDateFrom;
    _to = d?.effectiveDateTo;
    _isActive = d?.isActive ?? true;
    _territories = List.from(d?.territories ?? const <SalespersonTerritory>[]);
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
      final s = await SalespersonService().fetchSummary(id);
      if (mounted && _summaryFor == id) setState(() => _summary = s);
    } catch (_) {
      if (mounted && _summaryFor == id) setState(() => _summary = null);
    }
    if (mounted && _summaryFor == id) setState(() => _summaryLoading = false);
  }

  String? _t(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Salesperson _build() => Salesperson(
        id: widget.mode == Mode.add ? null : widget.selected?.id,
        salespersonCode: _code.text.trim().toUpperCase(),
        salespersonNameThai: _nameTh.text.trim(),
        salespersonNameEng: _t(_nameEn),
        salespersonType: _type,
        taxId: _t(_taxId),
        branchId: _branchId,
        userId: _userId,
        phone: _t(_phone),
        email: _t(_email),
        address: _t(_address),
        commissionRate: double.tryParse(_commission.text.trim()) ?? 0,
        effectiveDateFrom: _from,
        effectiveDateTo: _to,
        isActive: _isActive,
        territories: _territories,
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
      err = e ? 'Please enter the salesperson code' : 'โปรดระบุรหัสพนักงานขาย';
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

  // ─── ตัวเลือก ──────────────────────────────────────────────────────────────────
  Future<T?> _pick<T>(String title, List<T> items, String Function(T) label, String Function(T) search) async {
    final e = _isEnglish;
    var q = '';
    return showDialog<T>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final ql = q.toLowerCase();
        final list = items.where((x) => ql.isEmpty || search(x).toLowerCase().contains(ql)).toList();
        return AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 480,
            height: 440,
            child: Column(children: [
              TextField(
                autofocus: true,
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: e ? 'Search' : 'ค้นหา', isDense: true, border: const OutlineInputBorder()),
                onChanged: (v) => setD(() => q = v.trim()),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: list.isEmpty
                    ? Center(child: Text(e ? 'No data found' : 'ไม่พบข้อมูล'))
                    : ListView.builder(itemCount: list.length, itemBuilder: (_, i) => ListTile(dense: true, title: Text(label(list[i])), onTap: () => Navigator.pop(ctx, list[i]))),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Close' : 'ปิด'))],
        );
      }),
    );
  }

  Future<void> _pickBranch() async {
    final e = _isEnglish;
    List<Branch> all;
    try {
      all = (await BranchService().fetchRows()).where((b) => b.isActive).toList()..sort((a, b) => a.branchCode.compareTo(b.branchCode));
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
      return;
    }
    if (!mounted) return;
    final b = await _pick<Branch>(e ? 'Select branch' : 'เลือกสาขา', all, (b) => '${b.branchCode} ${cdName(b.branchNameThai, b.branchNameEng, e)}',
        (b) => '${b.branchCode} ${b.branchNameThai} ${b.branchNameEng}');
    if (b != null) {
      setState(() {
        _branchId = b.id;
        _branchName = b.branchNameThai;
      });
    }
  }

  Future<void> _pickUser() async {
    final e = _isEnglish;
    List<User> all;
    try {
      all = (await UserService().fetchUsers()).where((u) => u.status.toLowerCase() == 'active').toList()..sort((a, b) => a.userName.compareTo(b.userName));
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
      return;
    }
    if (!mounted) return;
    String full(User u) => '${u.firstName ?? ''} ${u.lastName ?? ''}'.trim();
    final u = await _pick<User>(e ? 'Select user' : 'เลือกผู้ใช้', all, (u) => full(u).isEmpty ? u.userName : '${u.userName} · ${full(u)}', (u) => '${u.userName} ${full(u)}');
    if (u != null) {
      setState(() {
        _userId = u.id;
        _userName = u.userName;
      });
    }
  }

  Future<void> _addTerritory() async {
    final e = _isEnglish;
    List<SalesTerritory> all;
    try {
      all = await SalesTerritoryService().fetchActiveRows();
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
      return;
    }
    final chosen = _territories.map((t) => t.territoryId).toSet();
    final avail = all.where((t) => t.id != null && !chosen.contains(t.id)).toList()..sort((a, b) => a.territoryCode.compareTo(b.territoryCode));
    if (!mounted) return;
    final t = await _pick<SalesTerritory>(e ? 'Add territory' : 'เพิ่มเขตการขาย', avail, (t) => '${t.territoryCode} ${cdName(t.territoryNameThai, t.territoryNameEng, e)}',
        (t) => '${t.territoryCode} ${t.territoryNameThai} ${t.territoryNameEng ?? ''}');
    if (t != null) {
      setState(() => _territories.add(SalespersonTerritory(territoryId: t.id!, territoryCode: t.territoryCode, territoryNameThai: t.territoryNameThai, isPrimary: _territories.isEmpty)));
    }
  }

  Future<void> _territoryMenu(int i) async {
    final e = _isEnglish;
    final r = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!_territories[i].isPrimary) ListTile(leading: const Icon(Icons.star_outline), title: Text(e ? 'Set as main territory' : 'ตั้งเป็นเขตหลัก'), onTap: () => Navigator.pop(ctx, 'main')),
          ListTile(leading: const Icon(Icons.delete_outline, color: Colors.red), title: Text(e ? 'Remove' : 'เอาออก', style: const TextStyle(color: Colors.red)), onTap: () => Navigator.pop(ctx, 'remove')),
        ]),
      ),
    );
    if (r == 'main') {
      setState(() {
        for (var k = 0; k < _territories.length; k++) {
          _territories[k] = _territories[k].copyWith(isPrimary: k == i);
        }
      });
    } else if (r == 'remove') {
      setState(() {
        final removed = _territories.removeAt(i);
        if (removed.isPrimary && _territories.isNotEmpty) _territories[0] = _territories[0].copyWith(isPrimary: true);
      });
    }
  }

  // ─── การ์ด ───────────────────────────────────────────────────────────────────
  String _typeLabel(String t, bool e) => e ? const {'EMPLOYEE': 'Internal employee', 'INDIVIDUAL': 'External individual', 'COMPANY': 'Company'}[t] ?? t : salespersonTypeOptions[t] ?? t;

  Widget _mainCard() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    return kCard(
      title: e ? 'Salesperson details' : 'ข้อมูลพนักงานขาย',
      trailing: kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Main' : 'ข้อมูลหลัก', ImKit.gDoc, [
          kRow([
            kTxt(e ? 'Code *' : 'รหัส *', _code, editable: widget.mode == Mode.add, cap: TextCapitalization.characters),
            kDd<String>(e ? 'Type' : 'ประเภท', _type, [for (final k in salespersonTypeOptions.keys) DropdownMenuItem(value: k, child: Text(_typeLabel(k, e)))],
                ro ? null : (v) => setState(() => _type = v ?? 'EMPLOYEE'), auto: false),
          ]),
          kTxt(e ? 'Name (TH) *' : 'ชื่อ (ไทย) *', _nameTh),
          kTxt(e ? 'Name (EN)' : 'ชื่อ (อังกฤษ)', _nameEn),
          kFk(
            label: e ? 'System user' : 'ผู้ใช้ในระบบ',
            text: _userName,
            hasValue: _userId != null,
            onSearch: _pickUser,
            onClear: () => setState(() {
              _userId = null;
              _userName = null;
            }),
          ),
          kNote(e ? 'Documents created by this user default to this salesperson' : 'เอกสารขายที่ผู้ใช้นี้สร้าง ระบบใส่พนักงานขายนี้ให้เป็นค่าตั้งต้น'),
        ]),
        kGroup(2, e ? 'Commission and effective dates' : 'ค่าคอมและการมีผล', ImKit.gFin, [
          kRow([
            kTxt(e ? 'Commission %' : 'ค่าคอม %', _commission, numeric: true),
            kFk(
              label: e ? 'Branch' : 'สาขา',
              text: _branchName,
              hasValue: _branchId != null,
              onSearch: _pickBranch,
              onClear: () => setState(() {
                _branchId = null;
                _branchName = null;
              }),
            ),
          ]),
          kRow([
            kDate(e ? 'Effective from' : 'มีผลตั้งแต่', _from, ro ? null : (d) => setState(() => _from = d)),
            kDate(e ? 'To' : 'ถึง', _to, ro ? null : (d) => setState(() => _to = d)),
          ]),
          kChecks([kCk(e ? 'Active' : 'ใช้งาน', _isActive, ro ? null : (v) => setState(() => _isActive = v))]),
        ]),
        kGroup(3, e ? 'Contact' : 'ข้อมูลติดต่อ', ImKit.gParty, [
          kRow([kTxt(e ? 'Phone' : 'โทรศัพท์', _phone), kTxt(e ? 'Email' : 'อีเมล', _email)]),
          kTxt(e ? 'Tax ID' : 'เลขผู้เสียภาษี', _taxId, digitsOnly: true),
          kTxt(e ? 'Address' : 'ที่อยู่', _address),
        ]),
      ]),
    );
  }

  Widget _territoriesCard() {
    final e = _isEnglish;
    final ro = kitReadOnly;
    String d(DateTime? x) => x == null ? '' : '${x.day.toString().padLeft(2, '0')}/${x.month.toString().padLeft(2, '0')}/${x.year}';
    return kCard(
      title: e ? 'Sales territories (${_territories.length})' : 'เขตการขาย (${_territories.length})',
      count: ro ? null : (e ? 'Tap a row to set as main or remove' : 'กดที่แถวเพื่อตั้งเป็นเขตหลักหรือเอาออก'),
      trailing: ro ? null : kGhost(e ? 'Territory' : 'เขต', Icons.add, _addTerritory),
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Territory' : 'เขต', 8), KCol(e ? 'Main' : 'เขตหลัก', 2), KCol(e ? 'Effective' : 'มีผล', 5)],
        [
          for (final t in _territories)
            [
              kCell('${t.territoryCode ?? ''} ${t.territoryNameThai ?? ''}'.trim()),
              t.isPrimary ? ImKit.chip(e ? 'Main' : 'หลัก', ImKit.okSoft, ImKit.ok) : kCell(''),
              kCell(t.effectiveDateFrom == null && t.effectiveDateTo == null ? '' : '${d(t.effectiveDateFrom)} – ${d(t.effectiveDateTo)}', mono: true),
            ],
        ],
        onTap: ro ? null : [for (var i = 0; i < _territories.length; i++) () => _territoryMenu(i)],
        minWidth: 520,
        empty: e ? 'No territory yet' : 'ยังไม่มีเขตการขาย',
      ),
    );
  }

  Widget _customersCard() {
    final e = _isEnglish;
    final s = _summary;
    final list = s?.customers ?? const <CdSalespersonCustomer>[];
    return kCard(
      title: e ? 'Customers (${s?.customerCount ?? 0})' : 'ลูกค้าที่ดูแล (${s?.customerCount ?? 0})',
      count: (s?.customerCount ?? 0) > list.length ? (e ? 'Read-only · first ${list.length}' : 'อ่านอย่างเดียว · ${list.length} รายแรก') : (e ? 'Read-only' : 'อ่านอย่างเดียว'),
      trailing: kGhost(e ? 'Customers' : 'ข้อมูลลูกค้า', Icons.open_in_new, () => ImKit.openMenu(context, 'ArCustomerScreen', 'ข้อมูลลูกค้า', 'Customers', e)),
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Code' : 'รหัส', 3), KCol(e ? 'Customer' : 'ชื่อลูกค้า', 8), KCol(e ? 'Territory' : 'เขต', 2), KCol(e ? 'Share' : 'ส่วนแบ่ง', 2, num: true)],
        [
          for (final c in list)
            [
              kCell(c.code, mono: true, color: c.isActive ? null : ImKit.ink3),
              Row(children: [
                Flexible(child: kCell(c.name(e), color: c.isActive ? null : ImKit.ink3)),
                if (c.isPrimary) ...[const SizedBox(width: 4), ImKit.chip(e ? 'main' : 'หลัก', ImKit.okSoft, ImKit.ok)],
              ]),
              kCell(c.territoryCode ?? '', mono: true),
              kCell(c.sharePercent == null ? '' : '${NumberFormat('0.##').format(c.sharePercent)}%', mono: true),
            ],
        ],
        minWidth: 600,
        empty: _summaryLoading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? 'No customer assigned' : 'ยังไม่มีลูกค้าที่ดูแล'),
      ),
    );
  }

  Widget _kpis() {
    final e = _isEnglish;
    final s = _summary;
    if (s == null) return kKpis(const [], loading: _summaryLoading);
    final rate = double.tryParse(_commission.text.trim()) ?? 0;
    final main = _territories.where((t) => t.isPrimary).firstOrNull;
    return kKpis([
      ImKpi(e ? 'Sales this month' : 'ยอดขายเดือนนี้', _money.format(s.monthSales),
          e ? 'share before VAT · ${s.monthDocCount} AR doc(s)' : 'ส่วนแบ่งก่อน VAT · เอกสาร AR ${s.monthDocCount} ใบ'),
      ImKpi(e ? 'Estimated commission' : 'ค่าคอมโดยประมาณ', _money.format(s.monthSales * rate / 100),
          e ? '${NumberFormat('0.##').format(rate)}% of this month' : '${NumberFormat('0.##').format(rate)}% ของยอดเดือนนี้'),
      ImKpi(e ? 'Customers' : 'ลูกค้าที่ดูแล', '${s.customerCount}', e ? 'main salesperson for ${s.primaryCustomerCount}' : 'เป็นพนักงานหลัก ${s.primaryCustomerCount}'),
      ImKpi(e ? 'Territories' : 'เขตการขาย', '${_territories.length}', main == null ? (e ? 'no main territory' : 'ยังไม่มีเขตหลัก') : '${e ? 'main' : 'เขตหลัก'} ${main.territoryCode ?? ''}'),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final e = isEnglish;
    if (widget.isPlaceholder) {
      return kPlaceholder(Icons.badge_outlined, e ? 'Select a salesperson on the left, or press "Add salesperson"' : 'เลือกพนักงานขายจากรายการด้านซ้าย หรือกด "เพิ่มพนักงานขาย"');
    }
    final ro = kitReadOnly;
    final isAdd = widget.mode == Mode.add;
    final saved = !isAdd && widget.selected?.id != null;
    return kPage(
      header: kHeaderBar(
        code: isAdd ? null : widget.selected?.salespersonCode,
        title: isAdd ? (e ? 'New salesperson' : 'พนักงานขายใหม่') : cdName(_nameTh.text, _nameEn.text, e),
        badges: [
          if (!isAdd) _isActive ? cdDateStateChip(cdDateState(_from, _to), e) : ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
          ImKit.chip(_typeLabel(_type, e), ImKit.blueSoft, ImKit.blue),
          if (!ro) kEditingBadge(),
        ],
        busy: _isSaving,
        acts: kStdActs(saving: _isSaving, onEdit: widget.onEdit, onDelete: widget.onDelete, onClose: widget.onCancel, onCancel: widget.onCancel, onSave: _submit),
      ),
      top: saved ? _kpis() : null,
      sections: [
        (0, e ? 'Main' : 'ข้อมูลหลัก', _mainCard()),
        (1, e ? 'Territories' : 'เขตการขาย', _territoriesCard()),
        if (saved) (2, e ? 'Customers' : 'ลูกค้า', _customersCard()),
      ],
    );
  }
}
