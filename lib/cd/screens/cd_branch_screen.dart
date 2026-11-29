// lib/cd/screens/cd_branch_screen.dart — สาขา แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดสาขา (จังหวัด ผู้ใช้ คลัง) + ตัวกรอง / ขวา: โหมดดู → แก้ไข / สำเนา / ลบ ที่แถบหัว
//   ปุ่มย่อ/ขยายรายการอยู่หน้าชื่อบนแถบหัวแผงขวา (ImListToggle ผ่าน ImMasterShell)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_app_l10n.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../models/cd_branch.dart';
import '../models/cd_master_summary.dart';
import '../services/cd_branch_service.dart';
import '../widgets/cd_branch_detail_widget.dart';

class BranchScreen extends StatefulWidget {
  final VoidCallback? onFieldsChanged;
  const BranchScreen({super.key, this.onFieldsChanged});

  @override
  State<BranchScreen> createState() => _BranchScreenState();
}

class _BranchScreenState extends State<BranchScreen> with AutomaticKeepAliveClientMixin {
  final GlobalKey<_BranchListState> _listKey = GlobalKey();
  final GlobalKey<BranchDetailWidgetState> _detailKey = GlobalKey();
  Mode _mode = Mode.none;
  Branch? _selected;
  Branch? _copyFrom;
  int _requestSeq = 0;
  bool _isEnglish = false;
  final _svc = BranchService();

  @override
  bool get wantKeepAlive => true;

  Future<bool> _confirmLeave() async {
    final d = _detailKey.currentState;
    if (d != null && d.isDirty) return confirmDiscardChanges(context, _isEnglish);
    return true;
  }

  Future<void> _onAdd() async {
    if (!await _confirmLeave()) return;
    setState(() {
      _mode = Mode.add;
      _selected = null;
      _copyFrom = null;
      _requestSeq++;
    });
  }

  void _onCopy() {
    final src = _selected;
    if (src == null) return;
    setState(() {
      _mode = Mode.add;
      _selected = null;
      _copyFrom = src;
      _requestSeq++;
    });
  }

  void _onEdit() => setState(() {
        _mode = Mode.edit;
        _copyFrom = null;
        _requestSeq++;
      });

  Future<void> _onView(Branch row) async {
    if (_mode == Mode.view && _selected?.id == row.id) return;
    if (!await _confirmLeave()) return;
    _show(row);
  }

  void _show(Branch row) => setState(() {
        _mode = Mode.view;
        _selected = row;
        _copyFrom = null;
        _requestSeq++;
      });

  void _close() => setState(() {
        _mode = Mode.none;
        _selected = null;
        _copyFrom = null;
        _requestSeq++;
      });

  Future<void> _onCancel() async {
    if (!await _confirmLeave()) return;
    if (_mode == Mode.edit && _selected != null) {
      _show(_selected!);
    } else {
      _close();
    }
  }

  Future<void> _onSubmit(Branch row) async {
    final e = _isEnglish;
    final saved = _mode == Mode.add ? await _svc.addRow(row) : await _svc.updateRow(row);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Saved successfully' : 'บันทึกสำเร็จ')));
    widget.onFieldsChanged?.call();
    final rows = await _listKey.currentState?.refresh();
    final fresh = rows?.where((r) => r.id == saved.id).firstOrNull ?? saved;
    if (mounted) _show(fresh);
  }

  Future<void> _onDelete() async {
    final row = _selected;
    if (row?.id == null) return;
    final e = _isEnglish;
    final l = AppL10n(e);
    final name = e && row!.branchNameEng.isNotEmpty ? row.branchNameEng : row!.branchNameThai;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.confirmDelete),
        content: Text(e ? 'Delete branch "${row.branchCode} $name"?' : 'ลบสาขา "${row.branchCode} $name" ?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(l.cancel)),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(l.delete, style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _svc.deleteRow(row.id!);
      _listKey.currentState?.refresh();
      _close();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Deleted successfully' : 'ลบสำเร็จ')));
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    final perm = MenuScope.of(context);
    final canCreate = perm?.canCreate ?? true;
    final canEdit = perm?.canEdit ?? true;
    final canDelete = perm?.canDelete ?? true;
    final view = _mode == Mode.view;
    return ImMasterShell(
      isEnglish: isEnglish,
      initialListWidth: 320,
      barActions: [
        if (canCreate) ImKit.barButton(context, isEnglish ? 'Add branch' : 'เพิ่มสาขา', Icons.add, _onAdd, primary: true),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: isEnglish ? 'Refresh' : 'รีเฟรชรายการ',
          onPressed: () async {
            if (!await _confirmLeave()) return;
            final rows = await _listKey.currentState?.refresh();
            final cur = _selected;
            if (cur != null && _mode != Mode.add) {
              final fresh = rows?.where((r) => r.id == cur.id).firstOrNull;
              fresh == null ? _close() : _show(fresh);
            } else {
              _close();
            }
          },
        ),
      ],
      list: _BranchList(key: _listKey, selectedId: _mode == Mode.view || _mode == Mode.edit ? _selected?.id : null, onTap: _onView),
      detail: _mode == Mode.none
          ? BranchDetailWidget(key: _detailKey, mode: Mode.none, onSubmit: (_) async {}, onCancel: _close, isPlaceholder: true, requestSeq: _requestSeq)
          : BranchDetailWidget(
              key: _detailKey,
              mode: _mode,
              selected: _mode == Mode.add ? null : _selected,
              copyFrom: _mode == Mode.add ? _copyFrom : null,
              onSubmit: _onSubmit,
              onCancel: view ? _close : _onCancel,
              onEdit: view && canEdit ? _onEdit : null,
              onDelete: view && canDelete ? _onDelete : null,
              onCopy: view && canCreate ? _onCopy : null,
              requestSeq: _requestSeq,
            ),
    );
  }
}

class _BranchList extends StatefulWidget {
  final int? selectedId;
  final ValueChanged<Branch> onTap;
  const _BranchList({super.key, required this.selectedId, required this.onTap});

  @override
  State<_BranchList> createState() => _BranchListState();
}

enum _BrFlag { noUser, inactive }

class _BranchListState extends State<_BranchList> {
  final _search = TextEditingController();
  List<Branch> _rows = [];
  Map<int, CdBranchUsage> _usage = {};
  _BrFlag? _flag;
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

  Future<List<Branch>?> refresh() async {
    setState(() => _loading = true);
    List<Branch>? out;
    final svc = BranchService();
    try {
      out = await svc.fetchRows();
      if (mounted) setState(() => _rows = out!);
    } catch (ex) {
      if (mounted) {
        final en = Provider.of<LanguageProvider>(context, listen: false).isEnglish;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(en ? 'Failed to load data: $ex' : 'ไม่สามารถโหลดข้อมูลได้: $ex')));
      }
    }
    try {
      final u = await svc.fetchUsage();
      if (mounted) setState(() => _usage = u);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
    return out;
  }

  bool _ok(Branch b, _BrFlag? f) => switch (f) {
        null => true,
        _BrFlag.noUser => (_usage[b.id]?.userCount ?? 0) == 0,
        _BrFlag.inactive => !b.isActive,
      };

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final base = _rows
        .where((b) =>
            q.isEmpty ||
            b.branchCode.toLowerCase().contains(q) ||
            b.branchNameThai.toLowerCase().contains(q) ||
            b.branchNameEng.toLowerCase().contains(q) ||
            (b.addressProvince ?? '').toLowerCase().contains(q))
        .toList();
    final shown = base.where((b) => _ok(b, _flag)).toList()..sort((a, b) => a.branchCode.compareTo(b.branchCode));
    int n(_BrFlag f) => base.where((b) => _ok(b, f)).length;
    void flag(_BrFlag f) => setState(() => _flag = _flag == f ? null : f);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search code / name / province' : 'ค้นหา รหัส / ชื่อ / จังหวัด',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} branch(es)' : 'สาขา ${shown.length} แห่ง'),
        filters: [
          ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _flag == null, onTap: () => setState(() => _flag = null)),
          ImMasterFilterChip(label: '${e ? 'No users' : 'ไม่มีผู้ใช้'} ${n(_BrFlag.noUser)}', on: _flag == _BrFlag.noUser, onTap: () => flag(_BrFlag.noUser)),
          ImMasterFilterChip(label: '${e ? 'Inactive' : 'หยุดใช้'} ${n(_BrFlag.inactive)}', on: _flag == _BrFlag.inactive, onTap: () => flag(_BrFlag.inactive)),
        ],
      ),
      Expanded(
        child: _loading && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No branches found' : 'ไม่พบสาขา', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final b = shown[i];
                      final u = _usage[b.id];
                      return ImMasterListCard(
                        code: b.branchCode,
                        chips: [
                          if ((u?.userCount ?? 0) == 0) ImKit.chip(e ? 'No users' : 'ไม่มีผู้ใช้', ImKit.ro, ImKit.ink2),
                          if (!b.isActive) ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
                        ],
                        name: e && b.branchNameEng.isNotEmpty ? b.branchNameEng : b.branchNameThai,
                        meta: TextSpan(
                            text: [
                          if ((b.addressProvince ?? '').isNotEmpty) b.addressProvince!,
                          if ((u?.userCount ?? 0) > 0) (e ? 'users ${u!.userCount}' : 'ผู้ใช้ ${u!.userCount}'),
                          if ((u?.warehouseCount ?? 0) > 0) (e ? 'warehouses ${u!.warehouseCount}' : 'คลัง ${u!.warehouseCount}'),
                        ].join(' · ')),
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
