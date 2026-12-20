// lib/im/widgets/im_item_brand_list_widget.dart — รายการยี่ห้อสินค้า (2026-12-20)
//   หน้าจอยี่ห้อสินค้า: การ์ดพร้อมจำนวนสินค้า + กรองยังไม่ใช้/หยุดใช้ (แบบเดียวกับกลุ่มราคา)
//   ImItemBrandListWidget.search: กล่องเลือกยี่ห้อ (หน้าข้อมูลสินค้า) — แสดงเฉพาะที่ใช้งาน
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/services/sa_language_provider.dart';
import '../models/im_item_brand.dart';
import '../services/im_item_brand_service.dart';
import 'im_master_kit.dart';

class ImItemBrandListWidget extends StatefulWidget {
  final int? selectedId;
  final void Function(ImItemBrand) onView;

  const ImItemBrandListWidget({super.key, this.selectedId, required this.onView});

  @override
  State<ImItemBrandListWidget> createState() => ImItemBrandListWidgetState();

  /// กล่องเลือกยี่ห้อที่ใช้งาน — คืนยี่ห้อที่เลือกผ่าน [onSelected]
  static Future<void> search(BuildContext context, {required void Function(ImItemBrand) onSelected}) async {
    final e = Provider.of<LanguageProvider>(context, listen: false).isEnglish;
    final picked = await showDialog<ImItemBrand>(context: context, builder: (_) => _BrandPickDialog(isEnglish: e));
    if (picked != null) onSelected(picked);
  }
}

class ImItemBrandListWidgetState extends State<ImItemBrandListWidget> {
  final _searchCtrl = TextEditingController();
  final _svc = ImItemBrandService();
  String _searchQuery = '';
  List<ImItemBrand> _list = [];
  bool _isLoading = false;
  String? _statusFilter; // unused | inactive

  @override
  void initState() {
    super.initState();
    _fetchList();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchList() async {
    setState(() => _isLoading = true);
    try {
      final rows = await _svc.fetchRows(withUsage: true);
      if (mounted) setState(() { _list = rows; _isLoading = false; });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void refresh() => _fetchList();

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final q = _searchQuery.trim().toUpperCase();
    final searched = q.isEmpty
        ? _list
        : _list.where((b) => b.brandCode.toUpperCase().contains(q) || b.brandNameTh.toUpperCase().contains(q) || (b.brandNameEn ?? '').toUpperCase().contains(q)).toList();
    final unused = searched.where((b) => b.itemCount == 0).length;
    final inactive = searched.where((b) => !b.isActive).length;
    final display = searched.where((b) => switch (_statusFilter) {
          'unused' => b.itemCount == 0,
          'inactive' => !b.isActive,
          _ => true,
        }).toList();
    void toggle(String f) => setState(() => _statusFilter = _statusFilter == f ? null : f);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _searchCtrl,
        hint: e ? 'Search code / brand name' : 'ค้นหา รหัส / ชื่อยี่ห้อ',
        onSearch: (v) => setState(() => _searchQuery = v),
        filters: [
          ImMasterFilterChip(label: e ? 'All' : 'ทั้งหมด', on: _statusFilter == null, onTap: () => setState(() => _statusFilter = null)),
          ImMasterFilterChip(label: e ? 'Not used $unused' : 'ยังไม่ใช้ $unused', on: _statusFilter == 'unused', onTap: () => toggle('unused')),
          ImMasterFilterChip(label: e ? 'Inactive $inactive' : 'หยุดใช้ $inactive', on: _statusFilter == 'inactive', onTap: () => toggle('inactive')),
        ],
        countText: e ? 'Showing ${display.length} of ${_list.length} brand(s)' : 'แสดง ${display.length} จาก ${_list.length} รายการ',
      ),
      Expanded(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : display.isEmpty
                ? Center(child: Text(e ? 'No brand found' : 'ไม่พบยี่ห้อสินค้า', style: const TextStyle(color: ImKit.ink2)))
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 10),
                    itemCount: display.length,
                    itemBuilder: (context, i) {
                      final b = display[i];
                      return ImMasterListCard(
                        code: b.brandCode,
                        active: b.isActive,
                        chips: [
                          if (!b.isActive) ImKit.chip(e ? 'Inactive' : 'หยุดใช้', ImKit.redSoft, ImKit.red),
                          if (b.itemCount == 0) ImKit.chip(e ? 'Not used' : 'ยังไม่ใช้', ImKit.ro, ImKit.gMore),
                        ],
                        name: b.displayName(e),
                        meta: b.itemCount == 0
                            ? TextSpan(text: e ? 'No item yet' : 'ยังไม่มีสินค้า')
                            : TextSpan(children: [
                                TextSpan(text: '${b.itemCount}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black87)),
                                TextSpan(text: e ? ' item(s)' : ' รายการสินค้า'),
                                if (b.activeItemCount != b.itemCount)
                                  TextSpan(text: e ? ' · ${b.activeItemCount} active' : ' · ใช้งาน ${b.activeItemCount}'),
                              ]),
                        selected: widget.selectedId == b.id,
                        onTap: () => widget.onView(b),
                      );
                    },
                  ),
      ),
    ]);
  }
}

class _BrandPickDialog extends StatefulWidget {
  final bool isEnglish;
  const _BrandPickDialog({required this.isEnglish});

  @override
  State<_BrandPickDialog> createState() => _BrandPickDialogState();
}

class _BrandPickDialogState extends State<_BrandPickDialog> {
  List<ImItemBrand>? _list;
  String? _err;
  String _q = '';

  @override
  void initState() {
    super.initState();
    ImItemBrandService().fetchActiveRows().then((l) {
      if (mounted) setState(() => _list = l);
    }).catchError((Object ex) {
      if (mounted) setState(() => _err = ex.toString().replaceFirst('Exception: ', ''));
    });
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final q = _q.trim().toUpperCase();
    final rows = [
      for (final b in _list ?? const <ImItemBrand>[])
        if (q.isEmpty || b.brandCode.toUpperCase().contains(q) || b.brandNameTh.toUpperCase().contains(q) || (b.brandNameEn ?? '').toUpperCase().contains(q)) b,
    ];
    return AlertDialog(
      title: Text(e ? 'Select Brand' : 'เลือกยี่ห้อสินค้า', style: const TextStyle(fontWeight: FontWeight.bold)),
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      content: SizedBox(
        width: 420,
        height: 480,
        child: Column(children: [
          TextField(
            autofocus: true,
            decoration: InputDecoration(
              hintText: e ? 'Search (code / name)' : 'ค้นหา (รหัส / ชื่อ)',
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _err != null
                ? Center(child: Text(_err!, style: const TextStyle(color: Colors.red)))
                : _list == null
                    ? const Center(child: CircularProgressIndicator())
                    : rows.isEmpty
                        ? Center(child: Text(e ? 'No active brand — add one in the Item Brands menu' : 'ไม่พบยี่ห้อที่ใช้งาน — เพิ่มได้ที่เมนูยี่ห้อสินค้า', textAlign: TextAlign.center))
                        : ListView.separated(
                            itemCount: rows.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, i) => ListTile(
                              dense: true,
                              leading: const Icon(Icons.local_offer_outlined, size: 20),
                              title: Text('${rows[i].brandCode}  ${rows[i].displayName(e)}'),
                              onTap: () => Navigator.pop(context, rows[i]),
                            ),
                          ),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(e ? 'Close' : 'ปิด', style: const TextStyle(color: Colors.red)))],
    );
  }
}
