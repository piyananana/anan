// lib/cd/screens/cd_sales_territory_screen.dart — เขตการขาย แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: ต้นไม้เขตการขาย (＋ ที่โหนด = เพิ่มเขตย่อย) + ตัวกรอง / ขวา: โหมดดู → แก้ไข / ลบ / ＋ เขตย่อย ที่แถบหัว
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../models/cd_master_summary.dart';
import '../models/cd_sales_territory.dart';
import '../services/cd_sales_territory_service.dart';
import '../widgets/cd_master_base.dart';
import '../widgets/cd_sales_territory_detail_widget.dart';

class SalesTerritoryScreen extends StatefulWidget {
  final VoidCallback? onFieldsChanged;
  const SalesTerritoryScreen({super.key, this.onFieldsChanged});

  @override
  State<SalesTerritoryScreen> createState() => _SalesTerritoryScreenState();
}

class _SalesTerritoryScreenState extends State<SalesTerritoryScreen>
    with AutomaticKeepAliveClientMixin, CdMasterScreenMixin<SalesTerritory, SalesTerritoryScreen> {
  final GlobalKey<_TerritoryTreeState> _listKey = GlobalKey();
  final GlobalKey<SalesTerritoryDetailWidgetState> _detailKey = GlobalKey();
  final _svc = SalesTerritoryService();

  @override
  bool get wantKeepAlive => true;
  @override
  GlobalKey get detailKey => _detailKey;
  @override
  bool sameRow(SalesTerritory a, SalesTerritory b) => a.id == b.id;

  Future<void> _addChild(SalesTerritory parent) async {
    if (!await confirmLeave()) return;
    setState(() {
      mode = Mode.add;
      selected = null;
      copyFrom = SalesTerritory(territoryCode: '', territoryNameThai: '', parentId: parent.id);
      requestSeq++;
    });
  }

  Future<void> _onSubmit(SalesTerritory row) async {
    final add = mode == Mode.add;
    final saved = add ? await _svc.addRow(row) : await _svc.updateRow(row);
    savedSnack(add);
    widget.onFieldsChanged?.call();
    showFresh(await _listKey.currentState?.refresh(), saved);
  }

  void _onDelete() {
    final t = selected;
    if (t?.id == null) return;
    confirmDelete(isEn ? 'Delete territory "${t!.territoryCode}"?' : 'ลบเขตการขาย "${t!.territoryCode} ${t.territoryNameThai}" ?', () => _svc.deleteRowChecked(t.id!),
        after: () => _listKey.currentState?.refresh());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    isEn = context.watch<LanguageProvider>().isEnglish;
    final perm = MenuScope.of(context);
    final canCreate = perm?.canCreate ?? true;
    final view = mode == Mode.view;
    final all = _listKey.currentState?.rows ?? const <SalesTerritory>[];
    return ImMasterShell(
      isEnglish: isEn,
      initialListWidth: 320,
      barActions: [
        if (canCreate) ImKit.barButton(context, isEn ? 'Add territory' : 'เพิ่มเขตหลัก', Icons.add, onAdd, primary: true),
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
      list: _TerritoryTree(
        key: _listKey,
        selectedId: mode == Mode.view || mode == Mode.edit ? selected?.id : null,
        onTap: onView,
        onAddChild: canCreate ? _addChild : null,
        onLoaded: () => setState(() {}),
      ),
      detail: mode == Mode.none
          ? SalesTerritoryDetailWidget(key: _detailKey, mode: Mode.none, onSubmit: (_) async {}, onCancel: close, isPlaceholder: true, requestSeq: requestSeq)
          : SalesTerritoryDetailWidget(
              key: _detailKey,
              mode: mode,
              selected: mode == Mode.add ? null : selected,
              template: mode == Mode.add ? copyFrom : null,
              allRows: all,
              onSubmit: _onSubmit,
              onCancel: view ? close : onCancel,
              onEdit: view && (perm?.canEdit ?? true) ? onEdit : null,
              onDelete: view && (perm?.canDelete ?? true) ? _onDelete : null,
              onAddChild: view && canCreate && selected != null ? () => _addChild(selected!) : null,
              requestSeq: requestSeq,
            ),
    );
  }
}

class _TerritoryTree extends StatefulWidget {
  final int? selectedId;
  final ValueChanged<SalesTerritory> onTap;
  final ValueChanged<SalesTerritory>? onAddChild;
  final VoidCallback onLoaded;
  const _TerritoryTree({super.key, required this.selectedId, required this.onTap, this.onAddChild, required this.onLoaded});

  @override
  State<_TerritoryTree> createState() => _TerritoryTreeState();
}

enum _TFlag { noSalesperson, expired }

class _TerritoryTreeState extends State<_TerritoryTree> {
  final _search = TextEditingController();
  List<SalesTerritory> rows = [];
  Map<int, CdTerritoryUsage> _usage = {};
  final Set<int> _collapsed = {};
  _TFlag? _flag;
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

  Future<List<SalesTerritory>?> refresh() async {
    setState(() => _loading = true);
    List<SalesTerritory>? out;
    final svc = SalesTerritoryService();
    try {
      out = await svc.fetchRows();
      if (mounted) setState(() => rows = out!);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
    }
    try {
      final u = await svc.fetchUsage();
      if (mounted) setState(() => _usage = u);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
    widget.onLoaded();
    return out;
  }

  bool _ok(SalesTerritory t, _TFlag? f) => switch (f) {
        null => true,
        _TFlag.noSalesperson => (_usage[t.id]?.salespersonCount ?? 0) == 0,
        _TFlag.expired => cdDateState(t.effectiveDateFrom, t.effectiveDateTo) == CdDateState.expired || !t.isActive,
      };

  // เรียงเป็นต้นไม้: (แถว, ระดับ)
  List<(SalesTerritory, int)> _flatten(bool Function(SalesTerritory) keep, bool filtering) {
    final ids = {for (final r in rows) r.id};
    final kids = <int?, List<SalesTerritory>>{};
    for (final r in rows) {
      final p = ids.contains(r.parentId) ? r.parentId : null;
      kids.putIfAbsent(p, () => []).add(r);
    }
    for (final l in kids.values) {
      l.sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.territoryCode.compareTo(b.territoryCode));
    }
    final out = <(SalesTerritory, int)>[];
    void walk(int? parent, int level) {
      for (final t in kids[parent] ?? const <SalesTerritory>[]) {
        if (filtering) {
          if (keep(t)) out.add((t, 0));
        } else {
          out.add((t, level));
        }
        if (filtering || !_collapsed.contains(t.id)) walk(t.id, level + 1);
      }
    }

    walk(null, 0);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    bool match(SalesTerritory t) =>
        (q.isEmpty || t.territoryCode.toLowerCase().contains(q) || t.territoryNameThai.toLowerCase().contains(q) || (t.territoryNameEng ?? '').toLowerCase().contains(q)) &&
        _ok(t, _flag);
    final filtering = q.isNotEmpty || _flag != null;
    final shown = _flatten(match, filtering);
    final hasKids = {for (final r in rows) r.parentId};
    int n(_TFlag f) => rows.where((t) => _ok(t, f)).length;
    void flag(_TFlag f) => setState(() => _flag = _flag == f ? null : f);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่อ',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${rows.length} territories' : 'ทั้งหมด ${rows.length} เขต'),
        filters: [
          ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _flag == null, onTap: () => setState(() => _flag = null)),
          ImMasterFilterChip(label: '${e ? 'No salesperson' : 'ไม่มีพนักงานขาย'} ${n(_TFlag.noSalesperson)}', on: _flag == _TFlag.noSalesperson, onTap: () => flag(_TFlag.noSalesperson)),
          ImMasterFilterChip(label: '${e ? 'Expired / inactive' : 'หมดอายุ/หยุดใช้'} ${n(_TFlag.expired)}', on: _flag == _TFlag.expired, onTap: () => flag(_TFlag.expired)),
        ],
      ),
      Expanded(
        child: _loading && rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No territories found' : 'ไม่พบเขตการขาย', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final (t, level) = shown[i];
                      final sel = widget.selectedId != null && widget.selectedId == t.id;
                      final kids = hasKids.contains(t.id);
                      final u = _usage[t.id];
                      final st = cdDateState(t.effectiveDateFrom, t.effectiveDateTo);
                      final dim = !t.isActive || st == CdDateState.expired;
                      return Padding(
                        padding: EdgeInsets.fromLTRB(8 + level * 18.0, 0, 8, 4),
                        child: Material(
                          color: sel ? ImKit.goldSoft : Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => widget.onTap(t),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                              child: Row(children: [
                                SizedBox(
                                  width: 22,
                                  child: kids && !filtering
                                      ? InkWell(
                                          onTap: () => setState(() => _collapsed.contains(t.id) ? _collapsed.remove(t.id) : _collapsed.add(t.id!)),
                                          child: Icon(_collapsed.contains(t.id) ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink2),
                                        )
                                      : const Icon(Icons.circle, size: 6, color: ImKit.ink3),
                                ),
                                Text(t.territoryCode, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: dim ? ImKit.ink3 : ScreenTheme.of(context).ink)),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(cdName(t.territoryNameThai, t.territoryNameEng, e),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12.5, color: dim ? ImKit.ink3 : null, decoration: dim ? TextDecoration.lineThrough : null)),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7),
                                  decoration: BoxDecoration(color: const Color(0xFFEEF1F4), borderRadius: BorderRadius.circular(999)),
                                  child: Text('${u?.salespersonCount ?? 0}', style: const TextStyle(fontSize: 11, color: ImKit.ink2)),
                                ),
                                if (widget.onAddChild != null && sel)
                                  IconButton(
                                    tooltip: e ? 'Add sub-territory' : 'เพิ่มเขตย่อย',
                                    icon: const Icon(Icons.add, size: 16),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                    onPressed: () => widget.onAddChild!(t),
                                  ),
                              ]),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
      ),
    ]);
  }
}
