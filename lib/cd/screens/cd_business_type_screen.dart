// lib/cd/screens/cd_business_type_screen.dart — ประเภทธุรกิจ แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดประเภท (จำนวนลูกค้า / ผู้ขาย) + ตัวกรอง / ขวา: โหมดดู → แก้ไข / ลบ ที่แถบหัว
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../models/cd_business_type.dart';
import '../models/cd_master_summary.dart';
import '../services/cd_business_type_service.dart';
import '../widgets/cd_business_type_detail_widget.dart';
import '../widgets/cd_master_base.dart';

class BusinessTypeScreen extends StatefulWidget {
  final VoidCallback? onFieldsChanged;
  const BusinessTypeScreen({super.key, this.onFieldsChanged});

  @override
  State<BusinessTypeScreen> createState() => _BusinessTypeScreenState();
}

class _BusinessTypeScreenState extends State<BusinessTypeScreen>
    with AutomaticKeepAliveClientMixin, CdMasterScreenMixin<BusinessType, BusinessTypeScreen> {
  final GlobalKey<_BtListState> _listKey = GlobalKey();
  final GlobalKey<BusinessTypeDetailWidgetState> _detailKey = GlobalKey();
  final _svc = BusinessTypeService();

  @override
  bool get wantKeepAlive => true;
  @override
  GlobalKey get detailKey => _detailKey;
  @override
  bool sameRow(BusinessType a, BusinessType b) => a.id == b.id;

  Future<void> _onSubmit(BusinessType row) async {
    final add = mode == Mode.add;
    final saved = add ? await _svc.addRow(row) : await _svc.updateRow(row);
    savedSnack(add);
    widget.onFieldsChanged?.call();
    showFresh(await _listKey.currentState?.refresh(), saved);
  }

  void _onDelete() {
    final b = selected;
    if (b?.id == null) return;
    confirmDelete(
        isEn ? 'Delete business type "${b!.businessTypeCode} ${b.businessTypeNameEng}"?' : 'ลบประเภทธุรกิจ "${b!.businessTypeCode} ${b.businessTypeNameThai}" ?',
        () => _svc.deleteRowChecked(b.id!),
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
      initialListWidth: 320,
      barActions: [
        if (perm?.canCreate ?? true) ImKit.barButton(context, isEn ? 'Add type' : 'เพิ่มประเภท', Icons.add, onAdd, primary: true),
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
      list: _BtList(key: _listKey, selectedId: mode == Mode.view || mode == Mode.edit ? selected?.id : null, onTap: onView),
      detail: mode == Mode.none
          ? BusinessTypeDetailWidget(key: _detailKey, mode: Mode.none, onSubmit: (_) async {}, onCancel: close, isPlaceholder: true, requestSeq: requestSeq)
          : BusinessTypeDetailWidget(
              key: _detailKey,
              mode: mode,
              selected: mode == Mode.add ? null : selected,
              onSubmit: _onSubmit,
              onCancel: view ? close : onCancel,
              onEdit: view && (perm?.canEdit ?? true) ? onEdit : null,
              onDelete: view && (perm?.canDelete ?? true) ? _onDelete : null,
              requestSeq: requestSeq,
            ),
    );
  }
}

class _BtList extends StatefulWidget {
  final int? selectedId;
  final ValueChanged<BusinessType> onTap;
  const _BtList({super.key, required this.selectedId, required this.onTap});

  @override
  State<_BtList> createState() => _BtListState();
}

enum _BtFlag { unused, inactive }

class _BtListState extends State<_BtList> {
  final _search = TextEditingController();
  List<BusinessType> _rows = [];
  Map<int, CdPartyCount> _usage = {};
  _BtFlag? _flag;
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

  Future<List<BusinessType>?> refresh() async {
    setState(() => _loading = true);
    List<BusinessType>? out;
    final svc = BusinessTypeService();
    try {
      out = await svc.fetchRows();
      if (mounted) setState(() => _rows = out!);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
    }
    try {
      final u = await svc.fetchUsage();
      if (mounted) setState(() => _usage = u);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
    return out;
  }

  bool _ok(BusinessType b, _BtFlag? f) {
    final u = _usage[b.id];
    return switch (f) {
      null => true,
      _BtFlag.unused => (u?.customerCount ?? 0) + (u?.vendorCount ?? 0) == 0,
      _BtFlag.inactive => !b.isActive,
    };
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final base = _rows
        .where((b) =>
            q.isEmpty ||
            b.businessTypeCode.toLowerCase().contains(q) ||
            b.businessTypeNameThai.toLowerCase().contains(q) ||
            b.businessTypeNameEng.toLowerCase().contains(q))
        .toList();
    final shown = base.where((b) => _ok(b, _flag)).toList()..sort((a, b) => a.businessTypeCode.compareTo(b.businessTypeCode));
    int n(_BtFlag f) => base.where((b) => _ok(b, f)).length;
    void flag(_BtFlag f) => setState(() => _flag = _flag == f ? null : f);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่อ',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} type(s)' : 'ประเภท ${shown.length} รายการ'),
        filters: [
          ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _flag == null, onTap: () => setState(() => _flag = null)),
          ImMasterFilterChip(label: '${e ? 'No customers/vendors' : 'ไม่มีลูกค้า/ผู้ขาย'} ${n(_BtFlag.unused)}', on: _flag == _BtFlag.unused, onTap: () => flag(_BtFlag.unused)),
          ImMasterFilterChip(label: '${e ? 'Inactive' : 'หยุดใช้'} ${n(_BtFlag.inactive)}', on: _flag == _BtFlag.inactive, onTap: () => flag(_BtFlag.inactive)),
        ],
      ),
      Expanded(
        child: _loading && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No business types found' : 'ไม่พบประเภทธุรกิจ', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final b = shown[i];
                      final u = _usage[b.id];
                      final used = (u?.customerCount ?? 0) + (u?.vendorCount ?? 0) > 0;
                      return ImMasterListCard(
                        code: b.businessTypeCode,
                        chips: [
                          if (!used) ImKit.chip(e ? 'Unused' : 'ไม่มีใช้', ImKit.ro, ImKit.ink2),
                          if (!b.isActive) ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
                        ],
                        name: cdName(b.businessTypeNameThai, b.businessTypeNameEng, e),
                        meta: TextSpan(
                            text: used
                                ? (e ? 'customers ${u?.customerCount ?? 0} · vendors ${u?.vendorCount ?? 0}' : 'ลูกค้า ${u?.customerCount ?? 0} · ผู้ขาย ${u?.vendorCount ?? 0}')
                                : '—'),
                        selected: widget.selectedId != null && widget.selectedId == b.id,
                        active: b.isActive,
                        onTap: () => widget.onTap(b),
                      );
                    },
                  ),
      ),
    ]);
  }
}
