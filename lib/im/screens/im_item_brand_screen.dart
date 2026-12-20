// lib/im/screens/im_item_brand_screen.dart — ยี่ห้อสินค้า (user 2026-12-20 รายงานวิเคราะห์การขาย ระยะ 3: มิติยี่ห้อ)
//   แบบ B เหมือนกลุ่มราคา: ซ้ายการ์ด / ขวารายละเอียด; คลิกการ์ด = ดู, แก้ไข/ลบที่แถบหัว
//   ใช้กับ: หน้าข้อมูลสินค้า (ช่องยี่ห้อ) · นำเข้าสินค้า (brand_code) · รายงานวิเคราะห์การขาย (มิติ/ตัวกรองยี่ห้อ)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../models/im_item_brand.dart';
import '../services/im_item_brand_service.dart';
import '../widgets/im_item_brand_detail_widget.dart';
import '../widgets/im_item_brand_list_widget.dart';
import '../widgets/im_master_kit.dart';

class ImItemBrandScreen extends StatefulWidget {
  final VoidCallback onFieldsChanged;
  final VoidCallback? onExit;

  const ImItemBrandScreen({super.key, required this.onFieldsChanged, this.onExit});

  @override
  State<ImItemBrandScreen> createState() => _ImItemBrandScreenState();
}

class _ImItemBrandScreenState extends State<ImItemBrandScreen> with AutomaticKeepAliveClientMixin {
  final GlobalKey<ImItemBrandListWidgetState> _listKey = GlobalKey();
  final GlobalKey<ImItemBrandDetailWidgetState> _detailKey = GlobalKey();
  final _svc = ImItemBrandService();

  Mode _mode = Mode.none;
  ImItemBrand? _selected;
  int _requestSeq = 0;

  @override
  bool get wantKeepAlive => true;

  bool get _isEnglish => Provider.of<LanguageProvider>(context, listen: false).isEnglish;

  Future<bool> _confirmLeave() async {
    final d = _detailKey.currentState;
    if (d != null && d.isDirty) return confirmDiscardChanges(context, _isEnglish);
    return true;
  }

  void _set(Mode m, ImItemBrand? row) => setState(() {
        _mode = m;
        _selected = row;
        _requestSeq++;
      });

  Future<void> _onAdd() async {
    if (await _confirmLeave()) _set(Mode.add, null);
  }

  Future<void> _onView(ImItemBrand row) async {
    if (_mode == Mode.view && _selected?.id == row.id) return;
    if (await _confirmLeave()) _set(Mode.view, row);
  }

  Future<void> _onCancel() async {
    if (!await _confirmLeave()) return;
    if (_mode == Mode.edit && _selected != null) {
      _set(Mode.view, _selected);
    } else {
      _set(Mode.none, null);
    }
  }

  Future<void> _onDelete() async {
    final row = _selected;
    if (row == null) return;
    final e = _isEnglish;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(e ? 'Confirm Delete' : 'ยืนยันการลบ'),
        content: Text(e
            ? 'Delete brand "${row.brandCode} ${row.displayName(e)}"?'
            : 'คุณแน่ใจหรือไม่ที่จะลบยี่ห้อ "${row.brandCode} ${row.brandNameTh}" ?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(e ? 'Delete' : 'ลบ', style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await _svc.deleteRow(row.id);
      _listKey.currentState?.refresh();
      _set(Mode.none, null);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e ? 'Deleted successfully' : 'ลบสำเร็จ')));
    } catch (ex) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      }
    }
  }

  Future<void> _onSubmit(ImItemBrand row) async {
    final e = _isEnglish;
    try {
      final saved = _mode == Mode.add ? await _svc.addRow(row) : await _svc.updateRow(row);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_mode == Mode.add ? (e ? 'Added successfully' : 'เพิ่มสำเร็จ') : (e ? 'Saved successfully' : 'บันทึกสำเร็จ'))));
      }
      _listKey.currentState?.refresh();
      widget.onFieldsChanged();
      if (mounted) _set(Mode.view, saved);
    } catch (ex) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    final perm = MenuScope.of(context);
    final canCreate = perm?.canCreate ?? true;
    final canEdit = perm?.canEdit ?? true;
    final canDelete = perm?.canDelete ?? true;
    final view = _mode == Mode.view;
    return ImMasterShell(
      isEnglish: e,
      barActions: [
        if (canCreate) ImKit.barButton(context, e ? 'Add brand' : 'เพิ่มยี่ห้อ', Icons.add, _onAdd, primary: true),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: e ? 'Refresh' : 'รีเฟรชรายการ',
          onPressed: () async {
            if (!await _confirmLeave()) return;
            _listKey.currentState?.refresh();
            _set(_selected != null && _mode != Mode.add ? Mode.view : Mode.none, _mode == Mode.add ? null : _selected);
          },
        ),
      ],
      list: ImItemBrandListWidget(
        key: _listKey,
        selectedId: _mode == Mode.view || _mode == Mode.edit ? _selected?.id : null,
        onView: _onView,
      ),
      detail: ImItemBrandDetailWidget(
        key: _detailKey,
        mode: _mode,
        selected: _mode == Mode.add ? null : _selected,
        isPlaceholder: _mode == Mode.none,
        onSubmit: _onSubmit,
        onCancel: view ? () => _set(Mode.none, null) : _onCancel,
        onEdit: view && canEdit ? () => _set(Mode.edit, _selected) : null,
        onDelete: view && canDelete ? _onDelete : null,
        requestSeq: _requestSeq,
      ),
    );
  }
}
