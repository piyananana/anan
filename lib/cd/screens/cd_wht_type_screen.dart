// lib/cd/screens/cd_wht_type_screen.dart — ประเภทและอัตราภาษีหัก ณ ที่จ่าย แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดประเภท (อัตรา จำนวนครั้งที่ใช้ปีนี้) + ตัวกรอง ยังไม่ระบุประเภทเงินได้/หมดอายุ
//   ขวา: โหมดดู → แก้ไข / สำเนา / ลบ ที่แถบหัว
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../models/cd_master_summary.dart';
import '../models/cd_wht_type.dart';
import '../services/cd_wht_type_service.dart';
import '../widgets/cd_master_base.dart';
import '../widgets/cd_wht_type_detail_widget.dart';

class CdWhtTypeScreen extends StatefulWidget {
  final VoidCallback? onFieldsChanged;
  const CdWhtTypeScreen({super.key, this.onFieldsChanged});

  @override
  State<CdWhtTypeScreen> createState() => _CdWhtTypeScreenState();
}

class _CdWhtTypeScreenState extends State<CdWhtTypeScreen> with AutomaticKeepAliveClientMixin, CdMasterScreenMixin<CdWhtType, CdWhtTypeScreen> {
  final GlobalKey<_WhtListState> _listKey = GlobalKey();
  final GlobalKey<CdWhtTypeDetailWidgetState> _detailKey = GlobalKey();
  final _svc = CdWhtTypeService();

  @override
  bool get wantKeepAlive => true;
  @override
  GlobalKey get detailKey => _detailKey;
  @override
  bool sameRow(CdWhtType a, CdWhtType b) => a.id == b.id;

  Future<void> _onSubmit(CdWhtType row) async {
    final add = mode == Mode.add;
    final saved = add ? await _svc.addRow(row) : await _svc.updateRow(row);
    savedSnack(add);
    widget.onFieldsChanged?.call();
    showFresh(await _listKey.currentState?.refresh(), saved);
  }

  void _onDelete() {
    final w = selected;
    if (w?.id == null) return;
    confirmDelete(isEn ? 'Delete withholding type "${w!.whtCode}"?' : 'ลบประเภทภาษีหัก ณ ที่จ่าย "${w!.whtCode} ${w.whtName}" ?', () => _svc.deleteRowChecked(w.id!),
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
      list: _WhtList(key: _listKey, selectedId: mode == Mode.view || mode == Mode.edit ? selected?.id : null, onTap: onView, onLoaded: () => setState(() {})),
      detail: mode == Mode.none
          ? CdWhtTypeDetailWidget(key: _detailKey, mode: Mode.none, onSubmit: (_) async {}, onCancel: close, isPlaceholder: true, requestSeq: requestSeq)
          : CdWhtTypeDetailWidget(
              key: _detailKey,
              mode: mode,
              selected: mode == Mode.add ? null : selected,
              copyFrom: mode == Mode.add ? copyFrom : null,
              usage: selected?.id == null ? null : _listKey.currentState?.usage[selected!.id],
              onSubmit: _onSubmit,
              onCancel: view ? close : onCancel,
              onEdit: view && (perm?.canEdit ?? true) ? onEdit : null,
              onDelete: view && (perm?.canDelete ?? true) ? _onDelete : null,
              onCopy: view && (perm?.canCreate ?? true) ? onCopy : null,
              requestSeq: requestSeq,
            ),
    );
  }
}

class _WhtList extends StatefulWidget {
  final int? selectedId;
  final ValueChanged<CdWhtType> onTap;
  final VoidCallback onLoaded;
  const _WhtList({super.key, required this.selectedId, required this.onTap, required this.onLoaded});

  @override
  State<_WhtList> createState() => _WhtListState();
}

enum _WFlag { noIncomeType, expired, inactive }

class _WhtListState extends State<_WhtList> {
  final _search = TextEditingController();
  List<CdWhtType> _rows = [];
  Map<int, CdWhtUsage> usage = {};
  _WFlag? _flag;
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

  Future<List<CdWhtType>?> refresh() async {
    setState(() => _loading = true);
    List<CdWhtType>? out;
    final svc = CdWhtTypeService();
    try {
      out = await svc.fetchRows();
      if (mounted) setState(() => _rows = out!);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
    }
    try {
      final u = await svc.fetchUsage();
      if (mounted) setState(() => usage = u);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
    widget.onLoaded();
    return out;
  }

  bool _ok(CdWhtType w, _WFlag? f) => switch (f) {
        null => true,
        _WFlag.noIncomeType => (w.incomeType ?? '').isEmpty,
        _WFlag.expired => cdDateState(w.effectiveDate, w.endDate) == CdDateState.expired,
        _WFlag.inactive => !w.isActive,
      };

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final base = _rows.where((w) => q.isEmpty || w.whtCode.toLowerCase().contains(q) || w.whtName.toLowerCase().contains(q) || (w.whtNameEn ?? '').toLowerCase().contains(q)).toList();
    final shown = base.where((w) => _ok(w, _flag)).toList()..sort((a, b) => a.whtCode.compareTo(b.whtCode));
    int n(_WFlag f) => base.where((w) => _ok(w, f)).length;
    void flag(_WFlag f) => setState(() => _flag = _flag == f ? null : f);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่อ',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} type(s)' : 'ประเภท ${shown.length} รายการ'),
        filters: [
          ImMasterFilterChip(label: '${e ? 'All' : 'ทั้งหมด'} ${base.length}', on: _flag == null, onTap: () => setState(() => _flag = null)),
          ImMasterFilterChip(label: '${e ? 'No income type' : 'ยังไม่ระบุประเภทเงินได้'} ${n(_WFlag.noIncomeType)}', on: _flag == _WFlag.noIncomeType, onTap: () => flag(_WFlag.noIncomeType)),
          ImMasterFilterChip(label: '${e ? 'Expired' : 'หมดอายุ'} ${n(_WFlag.expired)}', on: _flag == _WFlag.expired, onTap: () => flag(_WFlag.expired)),
          ImMasterFilterChip(label: '${e ? 'Inactive' : 'หยุดใช้'} ${n(_WFlag.inactive)}', on: _flag == _WFlag.inactive, onTap: () => flag(_WFlag.inactive)),
        ],
      ),
      Expanded(
        child: _loading && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No withholding types found' : 'ไม่พบประเภทภาษีหัก ณ ที่จ่าย', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final w = shown[i];
                      final u = usage[w.id];
                      final expired = cdDateState(w.effectiveDate, w.endDate) == CdDateState.expired;
                      return ImMasterListCard(
                        code: w.whtCode,
                        chips: [
                          if ((w.incomeType ?? '').isEmpty) ImKit.chip(e ? 'No income type' : 'ยังไม่ระบุประเภทเงินได้', ImKit.goldSoft, ImKit.amber),
                          if (expired) ImKit.chip(e ? 'Expired' : 'หมดอายุ', ImKit.redSoft, ImKit.red),
                          if (!w.isActive) ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
                        ],
                        name: cdName(w.whtName, w.whtNameEn, e),
                        meta: TextSpan(
                            text: [
                          '${NumberFormat('0.##').format(w.whtRate)}%',
                          if ((u?.count ?? 0) > 0) (e ? 'used ${u!.count} times this year' : 'ใช้ปีนี้ ${u!.count} ครั้ง'),
                        ].join(' · ')),
                        selected: widget.selectedId != null && widget.selectedId == w.id,
                        active: w.isActive && !expired,
                        onTap: () => widget.onTap(w),
                      );
                    },
                  ),
      ),
    ]);
  }
}
