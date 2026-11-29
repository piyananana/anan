// lib/cd/widgets/cd_master_base.dart — ส่วนกลางของหน้าจอข้อมูลทั่วไป (CD) แบบ B ของ IM (user 2026-11-29)
//   CdMasterScreenMixin: สถานะหน้าจอ (ดู/แก้ไข/เพิ่ม/สำเนา) + เตือนเมื่อออกโดยยังไม่บันทึก + ยืนยันการลบ
//   CdDirtyCheck: ให้ state ของรายละเอียดบอกว่ามีการแก้ที่ยังไม่บันทึก
import 'package:flutter/material.dart';
import '../../sa/models/sa_anan_module.dart';
import '../../sa/utils/sa_app_l10n.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';

abstract class CdDirtyCheck {
  bool get isDirty;
}

mixin CdMasterScreenMixin<T, W extends StatefulWidget> on State<W> {
  Mode mode = Mode.none;
  T? selected;
  T? copyFrom;
  int requestSeq = 0;
  bool isEn = false;

  GlobalKey get detailKey;

  Future<bool> confirmLeave() async {
    final Object? d = detailKey.currentState;
    if (d is CdDirtyCheck && d.isDirty) return confirmDiscardChanges(context, isEn);
    return true;
  }

  Future<void> onAdd() async {
    if (!await confirmLeave()) return;
    setState(() {
      mode = Mode.add;
      selected = null;
      copyFrom = null;
      requestSeq++;
    });
  }

  void onCopy() {
    final src = selected;
    if (src == null) return;
    setState(() {
      mode = Mode.add;
      selected = null;
      copyFrom = src;
      requestSeq++;
    });
  }

  void onEdit() {
    if (selected == null) return;
    setState(() {
      mode = Mode.edit;
      copyFrom = null;
      requestSeq++;
    });
  }

  bool sameRow(T a, T b);

  Future<void> onView(T row) async {
    final cur = selected;
    if (mode == Mode.view && cur != null && sameRow(cur, row)) return;
    if (!await confirmLeave()) return;
    show(row);
  }

  void show(T row) => setState(() {
        mode = Mode.view;
        selected = row;
        copyFrom = null;
        requestSeq++;
      });

  void close() => setState(() {
        mode = Mode.none;
        selected = null;
        copyFrom = null;
        requestSeq++;
      });

  Future<void> onCancel() async {
    if (!await confirmLeave()) return;
    final cur = selected;
    if (mode == Mode.edit && cur != null) {
      show(cur);
    } else {
      close();
    }
  }

  /// แสดงรายการล่าสุดหลังบันทึก/รีเฟรช (หาแถวเดิมจากรายการใหม่)
  void showFresh(List<T>? rows, T saved) {
    final fresh = rows?.where((r) => sameRow(r, saved)).firstOrNull ?? saved;
    if (mounted) show(fresh);
  }

  Future<void> confirmDelete(String message, Future<void> Function() delete, {VoidCallback? after}) async {
    final l = AppL10n(isEn);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.confirmDelete),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(l.cancel)),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(l.delete, style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await delete();
      after?.call();
      close();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(isEn ? 'Deleted successfully' : 'ลบสำเร็จ')));
    } catch (ex) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      }
    }
  }

  void savedSnack(bool added) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(added ? (isEn ? 'Added successfully' : 'เพิ่มสำเร็จ') : (isEn ? 'Saved successfully' : 'บันทึกสำเร็จ'))));
  }
}

/// สำหรับส่วนรายละเอียด: ชื่อตามภาษา
String cdName(String? th, String? en, bool e) => e && (en ?? '').isNotEmpty ? en! : (th ?? '');

/// ปุ่ม "สำเนาเป็นรายการใหม่" ที่แถบหัว
DocBarAction cdCopyAction(bool e, String th, String en, VoidCallback onCopy, Color ink) => DocBarAction(e ? en : th, onCopy, fg: ink);
