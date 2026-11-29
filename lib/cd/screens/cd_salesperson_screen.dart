// lib/cd/screens/cd_salesperson_screen.dart — พนักงานขาย แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดพนักงานขาย (ประเภท เขตหลัก ค่าคอม ลูกค้า) + ตัวกรอง เขต/ประเภท/ไม่มีเขต/หมดอายุ
//   ขวา: โหมดดู → แก้ไข / ลบ ที่แถบหัว (โหลดข้อมูลเต็มพร้อมเขตการขายก่อนแก้ไข)
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../models/cd_master_summary.dart';
import '../models/cd_sales_territory.dart';
import '../models/cd_salesperson.dart';
import '../services/cd_sales_territory_service.dart';
import '../services/cd_salesperson_service.dart';
import '../widgets/cd_master_base.dart';
import '../widgets/cd_salesperson_detail_widget.dart';

class SalespersonScreen extends StatefulWidget {
  final VoidCallback? onFieldsChanged;
  const SalespersonScreen({super.key, this.onFieldsChanged});

  @override
  State<SalespersonScreen> createState() => _SalespersonScreenState();
}

class _SalespersonScreenState extends State<SalespersonScreen> with AutomaticKeepAliveClientMixin, CdMasterScreenMixin<Salesperson, SalespersonScreen> {
  final GlobalKey<_SpListState> _listKey = GlobalKey();
  final GlobalKey<SalespersonDetailWidgetState> _detailKey = GlobalKey();
  final _svc = SalespersonService();
  bool _fullLoaded = false;

  @override
  bool get wantKeepAlive => true;
  @override
  GlobalKey get detailKey => _detailKey;
  @override
  bool sameRow(Salesperson a, Salesperson b) => a.id == b.id;

  @override
  void show(Salesperson row) {
    super.show(row);
    _fullLoaded = false;
    _fetchFull(row);
  }

  Future<void> _fetchFull(Salesperson row) async {
    if (row.id == null) return;
    try {
      final full = await _svc.fetchRow(row.id!);
      if (!mounted || selected?.id != row.id || mode != Mode.view) return;
      setState(() {
        selected = full;
        _fullLoaded = true;
      });
    } catch (_) {}
  }

  Future<void> _onSubmit(Salesperson row) async {
    final add = mode == Mode.add;
    final saved = add ? await _svc.addRow(row) : await _svc.updateRow(row);
    savedSnack(add);
    widget.onFieldsChanged?.call();
    showFresh(await _listKey.currentState?.refresh(), saved);
  }

  void _onDelete() {
    final s = selected;
    if (s?.id == null) return;
    confirmDelete(isEn ? 'Delete salesperson "${s!.salespersonCode}"?' : 'ลบพนักงานขาย "${s!.salespersonCode} ${s.salespersonNameThai}" ?', () => _svc.deleteRowChecked(s.id!),
        after: () => _listKey.currentState?.refresh());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    isEn = context.watch<LanguageProvider>().isEnglish;
    final perm = MenuScope.of(context);
    final view = mode == Mode.view;
    return ImMasterShell(
      isEnglish: isEn,
      initialListWidth: 330,
      barActions: [
        if (perm?.canCreate ?? true) ImKit.barButton(context, isEn ? 'Add salesperson' : 'เพิ่มพนักงานขาย', Icons.add, onAdd, primary: true),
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
      list: _SpList(key: _listKey, selectedId: mode == Mode.view || mode == Mode.edit ? selected?.id : null, onTap: onView),
      detail: mode == Mode.none
          ? SalespersonDetailWidget(key: _detailKey, mode: Mode.none, onSubmit: (_) async {}, onCancel: close, isPlaceholder: true, requestSeq: requestSeq)
          : SalespersonDetailWidget(
              key: _detailKey,
              mode: mode,
              selected: mode == Mode.add ? null : selected,
              onSubmit: _onSubmit,
              onCancel: view ? close : onCancel,
              onEdit: view && (perm?.canEdit ?? true) ? (_fullLoaded ? onEdit : null) : null,
              onDelete: view && (perm?.canDelete ?? true) ? _onDelete : null,
              requestSeq: requestSeq,
            ),
    );
  }
}

class _SpList extends StatefulWidget {
  final int? selectedId;
  final ValueChanged<Salesperson> onTap;
  const _SpList({super.key, required this.selectedId, required this.onTap});

  @override
  State<_SpList> createState() => _SpListState();
}

enum _SpFlag { noTerritory, expired }

class _SpListState extends State<_SpList> {
  final _search = TextEditingController();
  List<Salesperson> _rows = [];
  Map<int, CdSalespersonUsage> _usage = {};
  List<SalesTerritory> _territories = [];
  String? _type;
  int? _territoryId;
  _SpFlag? _flag;
  bool _loading = false;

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

  Future<List<Salesperson>?> refresh() async {
    setState(() => _loading = true);
    List<Salesperson>? out;
    final svc = SalespersonService();
    try {
      out = await svc.fetchRows();
      if (mounted) setState(() => _rows = out!);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
    }
    try {
      final u = await svc.fetchUsage();
      final t = await SalesTerritoryService().fetchRows();
      if (mounted) {
        setState(() {
          _usage = u;
          _territories = t..sort((a, b) => a.territoryCode.compareTo(b.territoryCode));
        });
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
    return out;
  }

  bool _ok(Salesperson s, _SpFlag? f) => switch (f) {
        null => true,
        _SpFlag.noTerritory => (_usage[s.id]?.territoryCount ?? 0) == 0,
        _SpFlag.expired => !s.isActive || cdDateState(s.effectiveDateFrom, s.effectiveDateTo) == CdDateState.expired,
      };

  String _typeLabel(String t, bool e) => e ? const {'EMPLOYEE': 'Employee', 'INDIVIDUAL': 'Individual', 'COMPANY': 'Company'}[t] ?? t : salespersonTypeOptions[t] ?? t;

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final base = _rows
        .where((s) =>
            (q.isEmpty ||
                s.salespersonCode.toLowerCase().contains(q) ||
                s.salespersonNameThai.toLowerCase().contains(q) ||
                (s.salespersonNameEng ?? '').toLowerCase().contains(q) ||
                (s.userNameRef ?? '').toLowerCase().contains(q)) &&
            (_type == null || s.salespersonType == _type) &&
            (_territoryId == null || (_usage[s.id]?.territoryIds.contains(_territoryId) ?? false)))
        .toList();
    final shown = base.where((s) => _ok(s, _flag)).toList()..sort((a, b) => a.salespersonCode.compareTo(b.salespersonCode));
    int n(_SpFlag f) => base.where((s) => _ok(s, f)).length;
    void flag(_SpFlag f) => setState(() => _flag = _flag == f ? null : f);
    final terr = _territories.where((t) => t.id == _territoryId).firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search code / name / user' : 'ค้นหา รหัส / ชื่อ / ผู้ใช้',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} salesperson(s)' : 'พนักงานขาย ${shown.length} คน'),
        filters: [
          ImMasterFilterChip(
              label: e ? 'All' : 'ทั้งหมด',
              on: _flag == null && _type == null && _territoryId == null,
              onTap: () => setState(() {
                    _flag = null;
                    _type = null;
                    _territoryId = null;
                  })),
          ImMasterPopupFilter(
            label: e ? 'Territory' : 'เขต',
            value: _territoryId?.toString(),
            valueLabel: terr?.territoryCode,
            options: [for (final t in _territories) ('${t.id}', '${t.territoryCode} ${cdName(t.territoryNameThai, t.territoryNameEng, e)}')],
            allLabel: e ? 'All territories' : 'ทุกเขต',
            onChanged: (v) => setState(() => _territoryId = v == null ? null : int.tryParse(v)),
          ),
          ImMasterPopupFilter(
            label: e ? 'Type' : 'ประเภท',
            value: _type,
            valueLabel: _type == null ? null : _typeLabel(_type!, e),
            options: [for (final k in salespersonTypeOptions.keys) (k, _typeLabel(k, e))],
            allLabel: e ? 'All types' : 'ทุกประเภท',
            onChanged: (v) => setState(() => _type = v),
          ),
          ImMasterFilterChip(label: '${e ? 'No territory' : 'ไม่มีเขต'} ${n(_SpFlag.noTerritory)}', on: _flag == _SpFlag.noTerritory, onTap: () => flag(_SpFlag.noTerritory)),
          ImMasterFilterChip(label: '${e ? 'Expired / inactive' : 'หมดอายุ/หยุดใช้'} ${n(_SpFlag.expired)}', on: _flag == _SpFlag.expired, onTap: () => flag(_SpFlag.expired)),
        ],
      ),
      Expanded(
        child: _loading && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No salespersons found' : 'ไม่พบพนักงานขาย', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final s = shown[i];
                      final u = _usage[s.id];
                      final expired = !s.isActive || cdDateState(s.effectiveDateFrom, s.effectiveDateTo) == CdDateState.expired;
                      return ImMasterListCard(
                        code: s.salespersonCode,
                        chips: [
                          ImKit.chip(_typeLabel(s.salespersonType, e), s.salespersonType == 'EMPLOYEE' ? ImKit.blueSoft : ImKit.ro, s.salespersonType == 'EMPLOYEE' ? ImKit.blue : ImKit.ink2),
                          if ((u?.territoryCount ?? 0) == 0) ImKit.chip(e ? 'No territory' : 'ไม่มีเขต', ImKit.goldSoft, ImKit.amber),
                          if (expired) ImKit.chip(e ? 'Expired' : 'หมดอายุ', ImKit.redSoft, ImKit.red),
                        ],
                        name: cdName(s.salespersonNameThai, s.salespersonNameEng, e),
                        meta: TextSpan(
                            text: [
                          if (u?.mainTerritoryCode != null) u!.mainTerritoryCode!,
                          '${e ? 'commission' : 'ค่าคอม'} ${NumberFormat('0.##').format(s.commissionRate)}%',
                          if ((u?.customerCount ?? 0) > 0) (e ? 'customers ${u!.customerCount}' : 'ลูกค้า ${u!.customerCount}'),
                        ].join(' · ')),
                        selected: widget.selectedId != null && widget.selectedId == s.id,
                        active: !expired,
                        onTap: () => widget.onTap(s),
                      );
                    },
                  ),
      ),
    ]);
  }
}
