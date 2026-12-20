// lib/im/widgets/im_item_brand_detail_widget.dart — รายละเอียดยี่ห้อสินค้า (2026-12-20)
//   ข้อมูลหลัก / เพิ่มเติม + การ์ดสินค้าของยี่ห้อนี้ (อ่านอย่างเดียว) — แบบเดียวกับกลุ่มราคา
//   รหัสยี่ห้อแก้ไม่ได้หลังสร้าง · ลบได้เฉพาะยี่ห้อที่ยังไม่มีสินค้า (backend ตรวจ)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../models/im_item.dart';
import '../models/im_item_brand.dart';
import '../services/im_item_service.dart';
import 'im_master_kit.dart';

class ImItemBrandDetailWidget extends StatefulWidget {
  final Mode mode;
  final ImItemBrand? selected;
  final Future<void> Function(ImItemBrand) onSubmit;
  final VoidCallback onCancel;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final bool isPlaceholder;
  final int requestSeq;

  const ImItemBrandDetailWidget({
    super.key,
    required this.mode,
    this.selected,
    required this.onSubmit,
    required this.onCancel,
    this.onEdit,
    this.onDelete,
    this.isPlaceholder = false,
    this.requestSeq = 0,
  });

  @override
  State<ImItemBrandDetailWidget> createState() => ImItemBrandDetailWidgetState();
}

class ImItemBrandDetailWidgetState extends State<ImItemBrandDetailWidget> with ImMasterKit {
  final _codeCtrl = TextEditingController();
  final _nameThCtrl = TextEditingController();
  final _nameEnCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  bool _isActive = true;
  bool _isSaving = false;
  bool _isEnglish = false;

  List<ImItem>? _items;
  int _itemSeq = 0;
  String _snapshot = '';

  bool get _isReadOnly => widget.mode == Mode.view || widget.mode == Mode.none;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => _isReadOnly;

  bool get isDirty => !_isReadOnly && !widget.isPlaceholder && _fingerprint() != _snapshot;

  @override
  void initState() {
    super.initState();
    _apply();
  }

  @override
  void didUpdateWidget(covariant ImItemBrandDetailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected || widget.mode != oldWidget.mode || widget.requestSeq != oldWidget.requestSeq) _apply();
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameThCtrl.dispose();
    _nameEnCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _apply() {
    final b = widget.mode == Mode.add ? null : widget.selected;
    _codeCtrl.text = b?.brandCode ?? '';
    _nameThCtrl.text = b?.brandNameTh ?? '';
    _nameEnCtrl.text = b?.brandNameEn ?? '';
    _descCtrl.text = b?.description ?? '';
    _isActive = b?.isActive ?? true;
    _items = null;
    _itemSeq++;
    if (b != null && b.id != 0) _loadItems(b.id);
    kScrollTop();
    _snapshot = _fingerprint();
  }

  Future<void> _loadItems(int brandId) async {
    final seq = ++_itemSeq;
    try {
      final rows = await ImItemService().fetchRows(brandId: brandId);
      if (mounted && seq == _itemSeq) setState(() => _items = rows);
    } catch (_) {
      if (mounted && seq == _itemSeq) setState(() => _items = const []);
    }
  }

  ImItemBrand _build() => ImItemBrand(
        id: widget.mode == Mode.edit ? widget.selected!.id : 0,
        brandCode: _codeCtrl.text.trim().toUpperCase(),
        brandNameTh: _nameThCtrl.text.trim(),
        brandNameEn: _nameEnCtrl.text.trim().isEmpty ? null : _nameEnCtrl.text.trim(),
        description: _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
        isActive: _isActive,
      );

  String _fingerprint() => docFingerprint(_build().toJson());

  Future<void> _save() async {
    final e = _isEnglish;
    String? err;
    if (_codeCtrl.text.trim().isEmpty) {
      err = e ? 'Please enter the brand code' : 'กรุณาป้อนรหัสยี่ห้อ';
    } else if (_nameThCtrl.text.trim().isEmpty) {
      err = e ? 'Please enter the brand name (Thai)' : 'กรุณาป้อนชื่อยี่ห้อ (ไทย)';
    }
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), backgroundColor: Colors.red));
      return;
    }
    setState(() => _isSaving = true);
    try {
      await widget.onSubmit(_build());
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _mainCard() {
    final e = _isEnglish;
    final ed = !_isReadOnly;
    return kCard(
      title: e ? 'Brand Information' : 'ข้อมูลยี่ห้อสินค้า',
      trailing: _isReadOnly ? null : kLegend(withAuto: false),
      child: kGroups([
        kGroup(1, e ? 'Main Information' : 'ข้อมูลหลัก', ImKit.gDoc, [
          kRow([
            kTxt(widget.mode == Mode.add ? (e ? 'Brand Code *' : 'รหัสยี่ห้อ *') : (e ? 'Brand Code' : 'รหัสยี่ห้อ'), _codeCtrl,
                editable: widget.mode == Mode.add, cap: TextCapitalization.characters),
            const SizedBox.shrink(),
          ]),
          kRow([
            kTxt(e ? 'Brand Name (Thai) *' : 'ชื่อยี่ห้อ (ไทย) *', _nameThCtrl),
            kTxt(e ? 'Brand Name (English)' : 'ชื่อยี่ห้อ (อังกฤษ)', _nameEnCtrl),
          ]),
        ]),
        kGroup(2, e ? 'More' : 'เพิ่มเติม', ImKit.gMore, [
          kTxt(e ? 'Description' : 'คำอธิบาย', _descCtrl),
          kChecks([kCk(e ? 'Active' : 'ใช้งาน', _isActive, ed ? (v) => setState(() => _isActive = v) : null)]),
        ]),
      ]),
    );
  }

  Widget _itemsCard() {
    final e = _isEnglish;
    final items = _items;
    return kCard(
      title: e ? 'Items of This Brand' : 'สินค้าของยี่ห้อนี้',
      count: items == null ? null : (e ? 'Read-only · ${items.length} item(s)' : 'อ่านอย่างเดียว · ${items.length} รายการ'),
      trailing: kGhost(e ? 'Open Items' : 'ไปหน้าสินค้า', Icons.open_in_new,
          () => ImKit.openMenu(context, 'ImItemScreen', 'สินค้า', 'Items', e)),
      padding: EdgeInsets.zero,
      child: items == null
          ? const Padding(padding: EdgeInsets.all(14), child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))))
          : kTable([
              KCol(e ? 'Item code' : 'รหัสสินค้า', 3),
              KCol(e ? 'Item name' : 'ชื่อสินค้า', 6),
              KCol(e ? 'Category' : 'หมวดหมู่', 4),
              KCol(e ? 'Status' : 'สถานะ', 2),
            ], [
              for (final it in items)
                [
                  kCell(it.itemCode, mono: true),
                  kCell(e && (it.itemNameEn ?? '').isNotEmpty ? it.itemNameEn! : it.itemNameTh),
                  kCell(it.categoryCode == null ? '' : '${it.categoryCode}  ${it.categoryName ?? ''}'),
                  ImKit.activeChip(it.isActive, e),
                ],
            ], minWidth: 640, empty: e ? 'No item uses this brand yet — set the brand on the Items screen' : 'ยังไม่มีสินค้าของยี่ห้อนี้ — กำหนดยี่ห้อที่หน้าข้อมูลสินค้า'),
    );
  }

  @override
  Widget build(BuildContext context) {
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    final e = _isEnglish;
    if (widget.isPlaceholder) {
      return kPlaceholder(Icons.local_offer_outlined, e ? 'Select a brand on the left to view its data' : 'เลือกยี่ห้อทางซ้ายเพื่อดูข้อมูล');
    }
    final saved = widget.mode != Mode.add && widget.selected != null;
    return kPage(
      header: kHeaderBar(
        code: saved ? widget.selected!.brandCode : null,
        title: saved ? widget.selected!.displayName(e) : (e ? 'Add Brand' : 'เพิ่มยี่ห้อสินค้า'),
        badges: [
          if (widget.mode == Mode.edit) kEditingBadge(),
          if (saved) ImKit.activeChip(_isActive, e),
        ],
        acts: kStdActs(saving: _isSaving, onEdit: widget.onEdit, onDelete: widget.onDelete, onClose: widget.onCancel,
            onCancel: widget.onCancel, onSave: _save),
        busy: _isSaving,
      ),
      sections: [
        (0, e ? 'Main' : 'ข้อมูลหลัก', _mainCard()),
        if (saved) (1, e ? 'Items of this brand' : 'สินค้าของยี่ห้อนี้', _itemsCard()),
      ],
    );
  }
}
