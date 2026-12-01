// lib/sa/widgets/sa_import_kit.dart — ชุดหน้าจอนำเข้าข้อมูลกลาง (user 2026-12-01, project_gl_rest_screens_mock)
// ใช้กับหน้านำเข้าผังบัญชี/ยอดยกมา GL ก่อน แล้วค่อยใช้กับหน้านำเข้าของ AR/AP/IM/CM ภายหลัง
//   - ImportTemplatePanel: แผงซ้าย (ImMasterShell) คอลัมน์ในเทมเพลต + รหัสอ้างอิงที่ใช้ได้
//   - ImportSteps: แถบ 4 ขั้น เลือกไฟล์ → ตรวจสอบ → ดูผลตรวจ → นำเข้า
//   - ImportFileCard: ไฟล์ที่เลือก + ปุ่มเลือกไฟล์/ตรวจสอบ
//   - ImportPills: แท็บผลตรวจ
//   - importPickFile / importErrorsExcel: เลือกไฟล์ / ส่งออกรายการที่ผิดเป็น Excel
import 'dart:typed_data';

import 'package:excel/excel.dart' hide Border, TextSpan;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../utils/file_download.dart';
import '../utils/sa_menu_theme.dart';
import 'sa_report_kit.dart';

/// ไฟล์ที่เลือก (xlsx/xls/csv)
class ImportFile {
  final String name;
  final Uint8List bytes;
  final String ext;
  const ImportFile(this.name, this.bytes, this.ext);
  String get mime => ext == 'csv' ? 'text/csv' : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
}

Future<ImportFile?> importPickFile() async {
  final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx', 'xls', 'csv'], withData: true);
  final f = r?.files.firstOrNull;
  if (f == null || f.bytes == null) return null;
  return ImportFile(f.name, f.bytes!, (f.extension ?? '').toLowerCase());
}

/// คอลัมน์ในเทมเพลต (จาก backend: key, label, label_en, required, example)
class ImportTemplateSheet {
  final String title;
  final List<Map<String, dynamic>> columns;
  const ImportTemplateSheet(this.title, this.columns);
}

/// กลุ่มรหัสอ้างอิง (code, label)
class ImportRefGroup {
  final String title;
  final List<(String, String)> items;
  const ImportRefGroup(this.title, this.items);
}

class ImportTemplatePanel extends StatelessWidget {
  final bool isEnglish;
  final String note;
  final List<ImportTemplateSheet> sheets;
  final List<ImportRefGroup> refs;
  final List<Widget> extra;
  final VoidCallback onDownload;
  const ImportTemplatePanel(
      {super.key, required this.isEnglish, required this.note, required this.sheets, required this.refs, this.extra = const [], required this.onDownload});

  Widget _card(Color c, String title, List<Widget> children) => Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFDDE3EA))),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(height: 3, color: c),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: c)),
              const SizedBox(height: 6),
              ...children,
            ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final ink = ScreenTheme.of(context).ink;
    return ListView(padding: const EdgeInsets.all(10), children: [
      OutlinedButton.icon(
        onPressed: onDownload,
        icon: const Icon(Icons.download, size: 16),
        label: Text(e ? 'Download template' : 'ดาวน์โหลดเทมเพลต'),
        style: OutlinedButton.styleFrom(foregroundColor: ink, backgroundColor: Colors.white, minimumSize: const Size(0, 36)),
      ),
      const SizedBox(height: 6),
      Text(note, style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
      const SizedBox(height: 10),
      for (final s in sheets) ...[
        _card(ImKit.gDoc, '${s.title} (${s.columns.length})', [
          for (final c in s.columns)
            Tooltip(
              message: [
                (e ? (c['label_en'] ?? c['label']) : c['label'])?.toString() ?? '',
                if ((c['example'] ?? '').toString().isNotEmpty) '${e ? 'e.g.' : 'เช่น'} ${c['example']}',
              ].join('\n'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Expanded(
                    child: Text('${c['key'] ?? ''}',
                        overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: ink, fontFamily: 'monospace')),
                  ),
                  (c['required'] as bool? ?? false)
                      ? ImKit.chip(e ? 'required' : 'จำเป็น', ImKit.redSoft, ImKit.red)
                      : ImKit.chip(e ? 'optional' : 'ไม่บังคับ', ImKit.ro, ImKit.gMore),
                ]),
              ),
            ),
          if (s.columns.isEmpty) Text(e ? 'Loading…' : 'กำลังโหลด…', style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ]),
        const SizedBox(height: 10),
      ],
      if (refs.isNotEmpty)
        _card(ImKit.gParty, e ? 'Allowed reference codes' : 'รหัสอ้างอิงที่ใช้ได้', [
          for (final g in refs) ...[
            Text(g.title, style: const TextStyle(fontSize: 11, color: ImKit.ink2)),
            const SizedBox(height: 3),
            Wrap(spacing: 4, runSpacing: 4, children: [
              for (final it in g.items.take(40))
                Tooltip(message: it.$2, child: ImKit.chip(it.$1, ImKit.ro, ImKit.ink2)),
              if (g.items.length > 40) Text('+${g.items.length - 40}', style: const TextStyle(fontSize: 11, color: ImKit.ink3)),
              if (g.items.isEmpty) const Text('—', style: TextStyle(fontSize: 11, color: ImKit.ink3)),
            ]),
            const SizedBox(height: 8),
          ],
        ]),
      ...extra,
    ]);
  }
}

/// แถบขั้นตอนนำเข้า: 0 เลือกไฟล์, 1 ตรวจสอบ, 2 ดูผลตรวจ, 3 นำเข้า — current = ขั้นที่กำลังทำ
class ImportSteps extends StatelessWidget {
  final bool isEnglish;
  final int current;
  final List<String> subs; // คำอธิบายใต้แต่ละขั้น
  const ImportSteps({super.key, required this.isEnglish, required this.current, required this.subs});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final ink = ScreenTheme.of(context).ink;
    final names = [e ? 'Select file' : 'เลือกไฟล์', e ? 'Validate' : 'ตรวจสอบ', e ? 'Review' : 'ดูผลตรวจ', e ? 'Import' : 'นำเข้า'];
    Widget box(int i) {
      final done = i < current;
      final cur = i == current;
      return Container(
        padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
        decoration: BoxDecoration(
          color: done ? const Color(0xFFF6FBF7) : Colors.white,
          border: Border.all(color: cur ? ink : ImKit.line, width: cur ? 1.6 : 1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(children: [
          Container(
            width: 22, height: 22, alignment: Alignment.center,
            decoration: BoxDecoration(color: done ? ImKit.ok : (cur ? ink : ImKit.ro), borderRadius: BorderRadius.circular(11)),
            child: done
                ? const Icon(Icons.check, size: 14, color: Colors.white)
                : Text('${i + 1}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: cur ? Colors.white : ImKit.ink2)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(names[i], style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              Text(i < subs.length ? subs[i] : '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: cur ? ink : ImKit.ink3)),
            ]),
          ),
        ]),
      );
    }

    return LayoutBuilder(builder: (c, cons) {
      final cols = cons.maxWidth >= 640 ? 4 : 2;
      final w = (cons.maxWidth - 6 * (cols - 1)) / cols;
      return Wrap(spacing: 6, runSpacing: 6, children: [for (var i = 0; i < 4; i++) SizedBox(width: w, child: box(i))]);
    });
  }
}

/// การ์ดไฟล์: ชื่อไฟล์ + ปุ่มเลือกไฟล์ + ปุ่มตรวจสอบ
class ImportFileCard extends StatelessWidget {
  final bool isEnglish;
  final String? fileName;
  final bool validating;
  final bool validated;
  final VoidCallback onPick;
  final VoidCallback? onValidate;
  const ImportFileCard(
      {super.key, required this.isEnglish, required this.fileName, required this.validating, required this.validated, required this.onPick, this.onValidate});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final ink = ScreenTheme.of(context).ink;
    final ext = (fileName ?? '').contains('.') ? fileName!.split('.').last.toUpperCase() : '';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xFFB8C2C7), width: 1.5), borderRadius: BorderRadius.circular(10)),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 10, children: [
        Container(
          width: 40, height: 40, alignment: Alignment.center,
          decoration: BoxDecoration(color: fileName == null ? ImKit.ro : ImKit.okSoft, borderRadius: BorderRadius.circular(8)),
          child: fileName == null
              ? const Icon(Icons.upload_file, color: ImKit.ink3)
              : Text(ext, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: ImKit.ok)),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 180, maxWidth: 420),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(fileName ?? (e ? 'No file selected yet' : 'ยังไม่ได้เลือกไฟล์'),
                overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: fileName == null ? ImKit.ink3 : null)),
            Text(e ? 'Supports .xlsx, .xls, .csv' : 'รองรับไฟล์ .xlsx .xls .csv', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
          ]),
        ),
        OutlinedButton.icon(
          onPressed: validating ? null : onPick,
          icon: const Icon(Icons.folder_open, size: 16),
          label: Text(fileName == null ? (e ? 'Select file' : 'เลือกไฟล์') : (e ? 'Choose another file' : 'เลือกไฟล์ใหม่')),
          style: OutlinedButton.styleFrom(foregroundColor: ink, minimumSize: const Size(0, 36)),
        ),
        ElevatedButton.icon(
          onPressed: validating || fileName == null ? null : onValidate,
          icon: validating
              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.fact_check_outlined, size: 16),
          label: Text(validated ? (e ? 'Validate again' : 'ตรวจสอบอีกครั้ง') : (e ? 'Validate' : 'ตรวจสอบ')),
          style: ElevatedButton.styleFrom(backgroundColor: ink, foregroundColor: Colors.white, minimumSize: const Size(0, 36)),
        ),
      ]),
    );
  }
}

/// แท็บผลตรวจ (ปุ่มแคปซูล)
class ImportPills extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  final Set<int> warn;
  const ImportPills({super.key, required this.labels, required this.selected, required this.onChanged, this.warn = const {}});

  @override
  Widget build(BuildContext context) {
    final t = ScreenTheme.of(context);
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (var i = 0; i < labels.length; i++)
        InkWell(
          onTap: () => onChanged(i),
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
            decoration: BoxDecoration(
              color: selected == i ? t.soft : Colors.white,
              border: Border.all(color: selected == i ? Color.lerp(t.soft, t.ink, 0.3)! : ImKit.line),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(labels[i],
                style: TextStyle(
                    fontSize: 12.5,
                    color: warn.contains(i) ? ImKit.red : (selected == i ? t.ink : ImKit.ink2),
                    fontWeight: selected == i ? FontWeight.w600 : null)),
          ),
        ),
    ]);
  }
}

/// ส่งออกรายการที่ผิดเป็น Excel — rows = [ (sheet?, แถว, อ้างอิง, คอลัมน์, ข้อความ) ]
Future<void> importErrorsExcel({
  required bool isEnglish,
  required String company,
  required String userName,
  required String titleTh,
  required String titleEn,
  required String fileName,
  required List<(String, String, String, String, String)> rows,
  bool withSheet = false,
}) async {
  final e = isEnglish;
  final ex = Excel.createExcel();
  ex.rename('Sheet1', 'Errors');
  final s = ex['Errors'];
  final cols = [
    if (withSheet) 'Sheet',
    e ? 'Row' : 'แถวที่',
    e ? 'Reference' : 'อ้างอิง',
    e ? 'Column' : 'คอลัมน์',
    e ? 'Error' : 'ข้อผิดพลาด',
  ];
  var r = reportExcelHeader(s,
      isEnglish: e,
      company: company,
      title: e ? titleEn : titleTh,
      condition: '${e ? 'File' : 'ไฟล์'} $fileName · ${rows.length} ${e ? 'errors' : 'รายการ'}',
      userName: userName,
      columns: cols,
      widths: [if (withSheet) 10, 8, 18, 22, 70]);
  for (final x in rows) {
    final v = [if (withSheet) x.$1, x.$2, x.$3, x.$4, x.$5];
    for (var c = 0; c < v.length; c++) {
      s.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r)).value = TextCellValue(v[c]);
    }
    r++;
  }
  final bytes = ex.encode();
  if (bytes == null) return;
  await downloadFile(reportExcelFreeze(bytes, 5), reportFileName('${titleTh}_ข้อผิดพลาด', '${titleEn}_Errors', e));
}
