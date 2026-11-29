// lib/cd/screens/cd_currency_screen.dart — สกุลเงินและอัตราแลกเปลี่ยน แบบ B ของ IM (user 2026-11-29)
//   ซ้าย: การ์ดสกุลเงิน (สัญลักษณ์ อัตราตั้งต้น เอกสารปีนี้) + ตัวกรอง / ขวา: โหมดดู → แก้ไข / ลบ ที่แถบหัว
//   บันทึกแล้วล้างค่าสกุลเงินหลักที่จำไว้ (CurrencyService.baseCode) เพื่อให้ทุกหน้าจอใช้ค่าล่าสุด
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../models/cd_currency.dart';
import '../models/cd_master_summary.dart';
import '../services/cd_currency_service.dart';
import '../widgets/cd_currency_detail_widget.dart';
import '../widgets/cd_master_base.dart';

class CurrencyScreen extends StatefulWidget {
  final VoidCallback? onFieldsChanged;
  const CurrencyScreen({super.key, this.onFieldsChanged});

  @override
  State<CurrencyScreen> createState() => _CurrencyScreenState();
}

class _CurrencyScreenState extends State<CurrencyScreen> with AutomaticKeepAliveClientMixin, CdMasterScreenMixin<Currency, CurrencyScreen> {
  final GlobalKey<_CurListState> _listKey = GlobalKey();
  final GlobalKey<CurrencyDetailWidgetState> _detailKey = GlobalKey();
  final _svc = CurrencyService();

  @override
  bool get wantKeepAlive => true;
  @override
  GlobalKey get detailKey => _detailKey;
  @override
  bool sameRow(Currency a, Currency b) => a.id == b.id;

  Future<void> _onSubmit(Currency row) async {
    final add = mode == Mode.add;
    final saved = add ? await _svc.addRow(row) : await _svc.updateRow(row);
    savedSnack(add);
    // สกุลเงินหลักอาจเปลี่ยน — โหลด CurrencyService.baseCode ใหม่ให้ทุกหน้าจอใช้ค่าล่าสุด
    final cs = CurrencyService()..clearBaseCurrencyCache();
    await cs.getBaseCurrencyCode();
    widget.onFieldsChanged?.call();
    showFresh(await _listKey.currentState?.refresh(), saved);
  }

  void _onDelete() {
    final c = selected;
    if (c?.id == null) return;
    confirmDelete(isEn ? 'Delete currency "${c!.currencyCode}"?' : 'ลบสกุลเงิน "${c!.currencyCode} ${c.currencyNameThai}" ?', () => _svc.deleteRowChecked(c.id!),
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
        if (perm?.canCreate ?? true) ImKit.barButton(context, isEn ? 'Add currency' : 'เพิ่มสกุลเงิน', Icons.add, onAdd, primary: true),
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
      list: _CurList(key: _listKey, selectedId: mode == Mode.view || mode == Mode.edit ? selected?.id : null, onTap: onView, onLoaded: () => setState(() {})),
      detail: mode == Mode.none
          ? CurrencyDetailWidget(key: _detailKey, mode: Mode.none, onSubmit: (_) async {}, onCancel: close, isPlaceholder: true, requestSeq: requestSeq)
          : CurrencyDetailWidget(
              key: _detailKey,
              mode: mode,
              selected: mode == Mode.add ? null : selected,
              usage: selected == null ? null : _listKey.currentState?.usage[selected!.currencyCode],
              onSubmit: _onSubmit,
              onCancel: view ? close : onCancel,
              onEdit: view && (perm?.canEdit ?? true) ? onEdit : null,
              onDelete: view && (perm?.canDelete ?? true) && !(selected?.baseCurrencyFlag ?? false) ? _onDelete : null,
              requestSeq: requestSeq,
            ),
    );
  }
}

class _CurList extends StatefulWidget {
  final int? selectedId;
  final ValueChanged<Currency> onTap;
  final VoidCallback onLoaded;
  const _CurList({super.key, required this.selectedId, required this.onTap, required this.onLoaded});

  @override
  State<_CurList> createState() => _CurListState();
}

enum _CuFlag { used, inactive }

class _CurListState extends State<_CurList> {
  final _search = TextEditingController();
  List<Currency> _rows = [];
  Map<String, CdCurrencyUsage> usage = {};
  _CuFlag? _flag;
  bool _activeOnly = true;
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

  Future<List<Currency>?> refresh() async {
    setState(() => _loading = true);
    List<Currency>? out;
    final svc = CurrencyService();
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

  bool _ok(Currency c, _CuFlag? f) => switch (f) {
        null => !_activeOnly || c.isActive,
        _CuFlag.used => (usage[c.currencyCode]?.docTotal ?? 0) > 0,
        _CuFlag.inactive => !c.isActive,
      };

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _search.text.trim().toLowerCase();
    final base = _rows
        .where((c) => q.isEmpty || c.currencyCode.toLowerCase().contains(q) || c.currencyNameThai.toLowerCase().contains(q) || c.currencyNameEng.toLowerCase().contains(q))
        .toList();
    final shown = base.where((c) => _ok(c, _flag)).toList()
      ..sort((a, b) {
        if (a.baseCurrencyFlag != b.baseCurrencyFlag) return a.baseCurrencyFlag ? -1 : 1;
        return a.currencyCode.compareTo(b.currencyCode);
      });
    int n(_CuFlag f) => base.where((c) => _ok(c, f)).length;
    final rf = NumberFormat('#,##0.######');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _search,
        hint: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่อ',
        onSearch: (_) => setState(() {}),
        countText: _loading ? (e ? 'Loading...' : 'กำลังโหลด...') : (e ? '${shown.length} currencies' : 'สกุลเงิน ${shown.length} สกุล'),
        filters: [
          ImMasterFilterChip(
              label: '${e ? 'Active' : 'ใช้งาน'} ${base.where((c) => c.isActive).length}',
              on: _flag == null && _activeOnly,
              onTap: () => setState(() {
                    _flag = null;
                    _activeOnly = true;
                  })),
          ImMasterFilterChip(
              label: '${e ? 'All' : 'ทั้งหมด'} ${base.length}',
              on: _flag == null && !_activeOnly,
              onTap: () => setState(() {
                    _flag = null;
                    _activeOnly = false;
                  })),
          ImMasterFilterChip(label: '${e ? 'Has documents' : 'มีเอกสาร'} ${n(_CuFlag.used)}', on: _flag == _CuFlag.used, onTap: () => setState(() => _flag = _flag == _CuFlag.used ? null : _CuFlag.used)),
          ImMasterFilterChip(label: '${e ? 'Inactive' : 'หยุดใช้'} ${n(_CuFlag.inactive)}', on: _flag == _CuFlag.inactive, onTap: () => setState(() => _flag = _flag == _CuFlag.inactive ? null : _CuFlag.inactive)),
        ],
      ),
      Expanded(
        child: _loading && _rows.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No currencies found' : 'ไม่พบสกุลเงิน', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 2, bottom: 12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final c = shown[i];
                      final u = usage[c.currencyCode];
                      return ImMasterListCard(
                        code: '${c.currencyCode}${(c.symbol ?? '').isEmpty ? '' : '  ${c.symbol}'}',
                        chips: [
                          if (c.baseCurrencyFlag) ImKit.chip(e ? 'Base' : 'สกุลหลัก', ImKit.okSoft, ImKit.ok),
                          if (!c.isActive) ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
                        ],
                        name: cdName(c.currencyNameThai, c.currencyNameEng, e),
                        meta: TextSpan(
                            text: [
                          rf.format(c.baseRate),
                          if ((u?.docTotal ?? 0) > 0) (e ? 'docs ${u!.docTotal}' : 'เอกสาร ${u!.docTotal}'),
                          if ((u?.vendorCount ?? 0) > 0 && !c.baseCurrencyFlag) (e ? 'vendors ${u!.vendorCount}' : 'ผู้ขาย ${u!.vendorCount}'),
                        ].join(' · ')),
                        selected: widget.selectedId != null && widget.selectedId == c.id,
                        active: c.isActive,
                        onTap: () => widget.onTap(c),
                      );
                    },
                  ),
      ),
    ]);
  }
}
