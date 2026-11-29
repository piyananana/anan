// lib/cd/screens/cd_vat_rate_screen.dart — ประเภทและอัตราภาษีมูลค่าเพิ่ม แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดประเภทภาษี (อัตรา ช่วงวันที่ จำนวนสินค้า) + ตัวกรอง มีผลวันนี้/หมดอายุ/ยังไม่ถึงวัน
//   ขวา: โหมดดู → แก้ไข / สำเนา / ลบ ที่แถบหัว
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../models/cd_master_summary.dart';
import '../models/cd_vat_rate.dart';
import '../services/cd_vat_rate_service.dart';
import '../widgets/cd_master_base.dart';
import '../widgets/cd_sales_territory_detail_widget.dart' show cdDateStateChip, cdDateText;
import '../widgets/cd_vat_rate_detail_widget.dart';

class VatRateScreen extends StatefulWidget {
  final VoidCallback? onFieldsChanged;
  const VatRateScreen({super.key, this.onFieldsChanged});

  @override
  State<VatRateScreen> createState() => _VatRateScreenState();
}

class _VatRateScreenState extends State<VatRateScreen> with AutomaticKeepAliveClientMixin, CdMasterScreenMixin<VatRate, VatRateScreen> {
  final GlobalKey<_VatListState> _listKey = GlobalKey();
  final GlobalKey<VatRateDetailWidgetState> _detailKey = GlobalKey();
  final _svc = VatRateService();

  @override
  bool get wantKeepAlive => true;
  @override
  GlobalKey get detailKey => _detailKey;
  @override
  bool sameRow(VatRate a, VatRate b) => a.id == b.id;

  Future<void> _onSubmit(VatRate row) async {
    final add = mode == Mode.add;
    final saved = add ? await _svc.addRow(row) : await _svc.updateRow(row);
    savedSnack(add);
    widget.onFieldsChanged?.call();
    showFresh(await _listKey.currentState?.refresh(), saved);
  }

  void _onDelete() {
    final v = selected;
    if (v?.id == null) return;
    confirmDelete(isEn ? 'Delete VAT type "${v!.vatCode}"?' : 'ลบประเภทภาษี "${v!.vatCode} ${v.vatNameTh}" ?', () => _svc.deleteRowChecked(v.id!),
        after: () => _listKey.currentState?.refresh());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    isEn = context.watch<LanguageProvider>().isEnglish;
    final perm = MenuScope.of(context);
    final view = mode == Mode.view;
    final ls = _listKey.currentState;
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
      list: _VatList(key: _listKey, selectedId: mode == Mode.view || mode == Mode.edit ? selected?.id : null, onTap: onView, onLoaded: () => setState(() {})),
      detail: mode == Mode.none
          ? VatRateDetailWidget(key: _detailKey, mode: Mode.none, onSubmit: (_) async {}, onCancel: close, isPlaceholder: true, requestSeq: requestSeq)
          : VatRateDetailWidget(
              key: _detailKey,
              mode: mode,
              selected: mode == Mode.add ? null : selected,
              copyFrom: mode == Mode.add ? copyFrom : null,
              usage: selected == null ? null : ls?.usage[selected!.vatCode],
              itemTotal: ls?.itemTotal ?? 0,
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

class _VatList extends StatefulWidget {
  final int? selectedId;
  final ValueChanged<VatRate> onTap;
  final VoidCallback onLoaded;
  const _VatList({super.key, required this.selectedId, required this.onTap, required this.onLoaded});

  @override
  State<_VatList> createState() => _VatListState();
}

class _VatListState extends State<_VatList> {
  final _search = TextEditingController();
  List<VatRate> _rows = [];
  Map<String, CdVatUsage> usage = {};
  int itemTotal = 0;
  CdDateState? _state;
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

  Future<List<VatRate>?> refresh() async {
    setState(() => _loading = true);
    List<VatRate>? out;
    final svc = VatRateService();
    try {
      out = await svc.fetchRows();
      if (mounted) setState(() => _rows = out!);
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex')));
    }
    try {
      final (n, u) = await svc.fetchUsage();
      if (mounted) {
        setState(() {
          itemTotal = n;
          usage = u;
        });
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
    widget.onLoaded();
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final base = _rows.where((v) => q.isEmpty || v.vatCode.toLowerCase().contains(q) || v.vatNameTh.toLowerCase().contains(q) || (v.vatNameEn ?? '').toLowerCase().contains(q)).toList();
    final shown = base.where((v) => _state == null || cdDateState(v.effectiveDate, v.endDate) == _state).toList()
      ..sort((a, b) {
        final sa = cdDateState(a.effectiveDate, a.endDate).index, sb = cdDateState(b.effectiveDate, b.endDate).index;
        return sa != sb ? sa.compareTo(sb) : a.vatCode.compareTo(b.vatCode);
      });
    int n(CdDateState s) => base.where((v) => cdDateState(v.effectiveDate, v.endDate) == s).length;
    ImMasterFilterChip chip(CdDateState s, String th, String en) =>
        ImMasterFilterChip(label: '${e ? en : th} ${n(s)}', on: _state == s, onTap: () => setState(() => _state = _state == s ? null : s));
    final f = NumberFormat('#,##0');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่อ',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} type(s)' : 'ประเภท ${shown.length} รายการ'),
        filters: [
          ImMasterFilterChip(label: '${e ? 'All' : 'ทั้งหมด'} ${base.length}', on: _state == null, onTap: () => setState(() => _state = null)),
          chip(CdDateState.active, 'มีผลวันนี้', 'In effect'),
          chip(CdDateState.expired, 'หมดอายุ', 'Expired'),
          chip(CdDateState.future, 'ยังไม่ถึงวัน', 'Not yet'),
        ],
      ),
      Expanded(
        child: _loading && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No VAT types found' : 'ไม่พบประเภทภาษี', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final v = shown[i];
                      final st = cdDateState(v.effectiveDate, v.endDate);
                      final u = usage[v.vatCode];
                      return ImMasterListCard(
                        code: v.vatCode,
                        chips: [cdDateStateChip(st, e), if (!v.isActive) ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2)],
                        name: cdName(v.vatNameTh, v.vatNameEn, e),
                        meta: TextSpan(
                            text: [
                          '${NumberFormat('0.##').format(v.rate)}%',
                          v.endDate == null ? '${e ? 'from' : 'ตั้งแต่'} ${cdDateText(v.effectiveDate)}' : '${e ? 'to' : 'ถึง'} ${cdDateText(v.endDate)}',
                          if ((u?.itemCount ?? 0) > 0) (e ? 'items ${f.format(u!.itemCount)}' : 'สินค้า ${f.format(u!.itemCount)}'),
                        ].join(' · ')),
                        selected: widget.selectedId != null && widget.selectedId == v.id,
                        active: v.isActive && st != CdDateState.expired,
                        onTap: () => widget.onTap(v),
                      );
                    },
                  ),
      ),
    ]);
  }
}
