import 'package:flutter/material.dart';
import '../../sa/utils/sa_menu_theme.dart';
import 'package:provider/provider.dart';
import '../models/gl_dimension.dart';
import '../../sa/services/sa_language_provider.dart';

/// Reusable dimension picker field with searchable dialog.
/// ใช้แทน DropdownButtonFormField สำหรับ GL/AR dimension ทุกหน้าจอ
// ชื่อค่ามิติตามภาษา — ไม่มีชื่ออังกฤษ = ชื่อไทย
String _vName(GlDimensionValue v, bool isEnglish) =>
    isEnglish && (v.valueNameEng ?? '').isNotEmpty ? v.valueNameEng! : v.valueNameThai;

class GlDimensionPickerField extends StatelessWidget {
  final GlDimensionType dimType;
  final List<GlDimensionValue> values;
  final GlDimensionValue? selected;
  final ValueChanged<GlDimensionValue?> onSelected;
  final bool readOnly;
  final bool isDense;         // true = ใน table row / false = ใน card header
  /// กรอบของหัวเอกสาร (ใช้แทนกรอบมาตรฐานเมื่อ isDense = false) — ให้สูง/สีเท่ากับฟิลด์อื่นของหน้าจอนั้น
  final InputDecoration? decoration;
  /// ขนาดตัวอักษรของค่าที่เลือก (แบบไม่ dense) — ให้เท่ากับฟิลด์อื่นของหัวเอกสาร
  final double fontSize;

  const GlDimensionPickerField({
    super.key,
    required this.dimType,
    required this.values,
    required this.selected,
    required this.onSelected,
    this.readOnly = false,
    this.isDense = false,
    this.decoration,
    this.fontSize = 13,
  });

  Future<void> _openDialog(BuildContext context) async {
    final isEnglish = Provider.of<LanguageProvider>(context, listen: false).isEnglish;
    final searchCtrl = TextEditingController();
    // แสดงเฉพาะ leaf nodes (ไม่มีลูก) — parent ไม่สามารถเลือกลงรายการได้
    final parentIds = values.map((v) => v.parentId).whereType<int>().toSet();
    final sorted = values.where((v) => !parentIds.contains(v.id) && v.isActive).toList()
      ..sort((a, b) => a.valueCode.compareTo(b.valueCode));
    List<GlDimensionValue> filtered = List.from(sorted);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDlgState) {
        void doFilter(String q) {
          setDlgState(() {
            if (q.isEmpty) {
              filtered = List.from(sorted);
            } else {
              final lq = q.toLowerCase();
              filtered = sorted.where((v) =>
                  v.valueCode.toLowerCase().contains(lq) ||
                  v.valueNameThai.toLowerCase().contains(lq) ||
                  (v.valueNameEng ?? '').toLowerCase().contains(lq) ||
                  (v.valueNameEng?.toLowerCase().contains(lq) ?? false)).toList();
            }
          });
        }

        final typeLabel = isEnglish ? (dimType.nameEng ?? dimType.nameThai) : dimType.nameThai;

        return AlertDialog(
          title: Row(children: [
            Icon(Icons.tune, size: 20, color: ScreenTheme.of(context).ink),
            const SizedBox(width: 8),
            Text(isEnglish ? 'Select $typeLabel' : 'เลือก${dimType.nameThai}'),
          ]),
          content: SizedBox(
            width: 480,
            height: 400,
            child: Column(children: [
              TextField(
                controller: searchCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: isEnglish ? 'Search Code / Name' : 'ค้นหา รหัส / ชื่อ',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
                onChanged: doFilter,
              ),
              const SizedBox(height: 8),
              // Clear selection option
              if (selected != null)
                InkWell(
                  onTap: () {
                    onSelected(null);
                    Navigator.of(ctx).pop();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Row(children: [
                      const Icon(Icons.clear, size: 16, color: Colors.grey),
                      const SizedBox(width: 8),
                      Text(isEnglish ? '— Clear —' : '— ล้างค่า —', style: TextStyle(color: Colors.grey[600], fontSize: 13)),
                    ]),
                  ),
                ),
              Expanded(
                child: values.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : filtered.isEmpty
                        ? Center(child: Text(isEnglish ? 'No data' : 'ไม่พบข้อมูล', style: const TextStyle(color: Colors.grey)))
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final v = filtered[i];
                              final isSelected = selected?.id == v.id;
                              return ListTile(
                                dense: true,
                                selected: isSelected,
                                selectedTileColor: ScreenTheme.of(context).soft,
                                leading: isSelected
                                    ? Icon(Icons.check_circle, color: ScreenTheme.of(context).ink, size: 18)
                                    : const SizedBox(width: 18),
                                title: Text(
                                  '${v.valueCode}  ${_vName(v, isEnglish)}',
                                  style: const TextStyle(fontSize: 14),
                                ),
                                onTap: () {
                                  onSelected(v);
                                  Navigator.of(ctx).pop();
                                },
                              );
                            },
                          ),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(isEnglish ? 'Close' : 'ปิด')),
          ],
        );
      }),
    );
    searchCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = Provider.of<LanguageProvider>(context, listen: false).isEnglish;
    final hasValue = selected != null;

    // ใน DataTable (isDense=true): ไม่แสดง label เพราะ column header แสดงอยู่แล้ว
    // ใน card header (isDense=false): แสดง label ตามปกติ

    if (readOnly) {
      return InputDecorator(
        decoration: !isDense && decoration != null ? decoration! : InputDecoration(
          labelText: isDense ? null : dimType.nameThai,
          border: isDense ? InputBorder.none : const OutlineInputBorder(),
          isDense: true,
          contentPadding: isDense
              ? const EdgeInsets.symmetric(horizontal: 0, vertical: 2)
              : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
        child: isDense && hasValue
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(selected!.valueCode,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: ScreenTheme.of(context).ink)),
                  Text(_vName(selected!, isEnglish),
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                      overflow: TextOverflow.ellipsis),
                ],
              )
            : Text(
                hasValue ? '${selected!.valueCode} — ${_vName(selected!, isEnglish)}' : '—',
                style: TextStyle(
                  fontSize: fontSize,
                  color: hasValue ? ScreenTheme.of(context).ink : Colors.grey,
                ),
              ),
      );
    }

    // Editable
    return InputDecorator(
      decoration: !isDense && decoration != null ? decoration! : InputDecoration(
        labelText: isDense ? null : dimType.nameThai,
        border: isDense ? const UnderlineInputBorder() : const OutlineInputBorder(),
        enabledBorder: isDense
            ? UnderlineInputBorder(
                borderSide: BorderSide(color: ScreenTheme.of(context).ink, width: 1))
            : const OutlineInputBorder(),
        isDense: true,
        filled: isDense,
        fillColor: Colors.white,
        contentPadding: isDense
            ? const EdgeInsets.symmetric(horizontal: 0, vertical: 2)
            : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: isDense && hasValue
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(selected!.valueCode,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: ScreenTheme.of(context).ink)),
                      Text(_vName(selected!, isEnglish),
                          style: const TextStyle(fontSize: 11, color: Colors.grey),
                          overflow: TextOverflow.ellipsis),
                    ],
                  )
                : Text(
                    hasValue ? '${selected!.valueCode} — ${_vName(selected!, isEnglish)}' : (isEnglish ? '— Not specified —' : '— ไม่ระบุ —'),
                    style: TextStyle(
                      fontSize: fontSize,
                      color: hasValue ? ScreenTheme.of(context).ink : Colors.grey[500],
                      fontWeight: hasValue ? FontWeight.w500 : FontWeight.normal,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
          if (hasValue)
            InkWell(
              onTap: () => onSelected(null),
              borderRadius: BorderRadius.circular(12),
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(Icons.clear, size: 14, color: Colors.grey),
              ),
            ),
          const SizedBox(width: 2),
          InkWell(
            onTap: () => _openDialog(context),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: EdgeInsets.all(2),
              child: Icon(Icons.search, size: 16, color: ScreenTheme.of(context).ink),
            ),
          ),
        ],
      ),
    );
  }
}
