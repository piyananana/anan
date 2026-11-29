// lib/cd/screens/cd_bank_screen.dart — ธนาคารและสาขา แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดธนาคาร (SWIFT จำนวนสาขา บัญชีของบริษัท) + ตัวกรอง / ขวา: โหมดดู → แก้ไข / ลบ ที่แถบหัว
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../models/cd_bank.dart';
import '../models/cd_master_summary.dart';
import '../services/cd_bank_service.dart';
import '../widgets/cd_bank_detail_widget.dart';
import '../widgets/cd_master_base.dart';

class BankScreen extends StatefulWidget {
  final VoidCallback? onFieldsChanged;
  const BankScreen({super.key, this.onFieldsChanged});

  @override
  State<BankScreen> createState() => _BankScreenState();
}

class _BankScreenState extends State<BankScreen> with AutomaticKeepAliveClientMixin, CdMasterScreenMixin<Bank, BankScreen> {
  final GlobalKey<_BankListState> _listKey = GlobalKey();
  final GlobalKey<BankDetailWidgetState> _detailKey = GlobalKey();
  final _svc = BankService();

  @override
  bool get wantKeepAlive => true;
  @override
  GlobalKey get detailKey => _detailKey;
  @override
  bool sameRow(Bank a, Bank b) => a.id == b.id;

  Future<void> _onSubmit(Bank row) async {
    final add = mode == Mode.add;
    final saved = add ? await _svc.addRow(row) : await _svc.updateRow(row);
    savedSnack(add);
    widget.onFieldsChanged?.call();
    showFresh(await _listKey.currentState?.refresh(), saved);
  }

  void _onDelete() {
    final b = selected;
    if (b?.id == null) return;
    confirmDelete(isEn ? 'Delete bank "${b!.bankCode} ${cdName(b.bankNameThai, b.bankNameEng, true)}"?' : 'ลบธนาคาร "${b!.bankCode} ${b.bankNameThai}" ? (สาขาของธนาคารจะถูกลบด้วย)',
        () => _svc.deleteRowChecked(b.id!), after: () => _listKey.currentState?.refresh());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    isEn = context.watch<LanguageProvider>().isEnglish;
    final perm = MenuScope.of(context);
    final canCreate = perm?.canCreate ?? true;
    final canEdit = perm?.canEdit ?? true;
    final canDelete = perm?.canDelete ?? true;
    final view = mode == Mode.view;
    return ImMasterShell(
      isEnglish: isEn,
      initialListWidth: 320,
      barActions: [
        if (canCreate) ImKit.barButton(context, isEn ? 'Add bank' : 'เพิ่มธนาคาร', Icons.add, onAdd, primary: true),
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
      list: _BankList(key: _listKey, selectedId: mode == Mode.view || mode == Mode.edit ? selected?.id : null, onTap: onView),
      detail: mode == Mode.none
          ? BankDetailWidget(key: _detailKey, mode: Mode.none, onSubmit: (_) async {}, onCancel: close, isPlaceholder: true, requestSeq: requestSeq)
          : BankDetailWidget(
              key: _detailKey,
              mode: mode,
              selected: mode == Mode.add ? null : selected,
              onSubmit: _onSubmit,
              onCancel: view ? close : onCancel,
              onEdit: view && canEdit ? onEdit : null,
              onDelete: view && canDelete ? _onDelete : null,
              canEditBranches: canEdit,
              requestSeq: requestSeq,
            ),
    );
  }
}

class _BankList extends StatefulWidget {
  final int? selectedId;
  final ValueChanged<Bank> onTap;
  const _BankList({super.key, required this.selectedId, required this.onTap});

  @override
  State<_BankList> createState() => _BankListState();
}

enum _BkFlag { hasAccount, inactive }

class _BankListState extends State<_BankList> {
  final _search = TextEditingController();
  List<Bank> _rows = [];
  Map<int, CdBankUsage> _usage = {};
  _BkFlag? _flag;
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

  Future<List<Bank>?> refresh() async {
    setState(() => _loading = true);
    List<Bank>? out;
    final svc = BankService();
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

  bool _ok(Bank b, _BkFlag? f) => switch (f) {
        null => true,
        _BkFlag.hasAccount => (_usage[b.id]?.companyAccountCount ?? 0) > 0,
        _BkFlag.inactive => !b.isActive,
      };

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final base = _rows
        .where((b) =>
            q.isEmpty ||
            b.bankCode.toLowerCase().contains(q) ||
            b.bankNameThai.toLowerCase().contains(q) ||
            b.bankNameEng.toLowerCase().contains(q) ||
            (b.shortName ?? '').toLowerCase().contains(q) ||
            (b.swiftCode ?? '').toLowerCase().contains(q))
        .toList();
    final shown = base.where((b) => _ok(b, _flag)).toList()..sort((a, b) => a.bankCode.compareTo(b.bankCode));
    int n(_BkFlag f) => base.where((b) => _ok(b, f)).length;
    void flag(_BkFlag f) => setState(() => _flag = _flag == f ? null : f);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search code / name / SWIFT' : 'ค้นหา รหัส / ชื่อ / SWIFT',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} bank(s)' : 'ธนาคาร ${shown.length} แห่ง'),
        filters: [
          ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _flag == null, onTap: () => setState(() => _flag = null)),
          ImMasterFilterChip(label: '${e ? 'Company has accounts' : 'บริษัทมีบัญชี'} ${n(_BkFlag.hasAccount)}', on: _flag == _BkFlag.hasAccount, onTap: () => flag(_BkFlag.hasAccount)),
          ImMasterFilterChip(label: '${e ? 'Inactive' : 'หยุดใช้'} ${n(_BkFlag.inactive)}', on: _flag == _BkFlag.inactive, onTap: () => flag(_BkFlag.inactive)),
        ],
      ),
      Expanded(
        child: _loading && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No banks found' : 'ไม่พบธนาคาร', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final b = shown[i];
                      final u = _usage[b.id];
                      final acc = u?.companyAccountCount ?? 0;
                      return ImMasterListCard(
                        code: b.bankCode,
                        chips: [
                          if (acc > 0) ImKit.chip(e ? 'Company accounts $acc' : 'บริษัทมีบัญชี $acc', ImKit.blueSoft, ImKit.blue),
                          if (!b.isActive) ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
                        ],
                        name: cdName(b.bankNameThai, b.bankNameEng, e),
                        meta: TextSpan(
                            text: [
                          if ((b.swiftCode ?? '').isNotEmpty) b.swiftCode!,
                          if ((u?.branchCount ?? 0) > 0) (e ? '${u!.branchCount} branch(es)' : 'สาขา ${u!.branchCount}'),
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
