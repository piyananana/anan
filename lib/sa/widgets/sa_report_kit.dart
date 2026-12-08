// lib/sa/widgets/sa_report_kit.dart — ชุดกลางของหน้ารายงานแบบ B (user 2026-11-30, project_report_kit_coa)
// แม่แบบแรก = รายงานผังบัญชี GL; รายงานข้อมูลหลักของโมดูลอื่นย้ายมาใช้ชุดนี้ภายหลัง
//   ReportShell        แผงเงื่อนไขซ้าย (การ์ด + ปุ่มประมวลผล) + แถบหัวขวา (ปุ่มย่อ/ขยายอยู่หน้าชื่อ) + เนื้อหา
//   ReportFilterCard   การ์ดเงื่อนไขมีเลขกลุ่มและสี
//   ReportSeg / ReportChip / ReportCheck / ReportTabs  ตัวเลือกบนแผงเงื่อนไข
//   ReportPresetBar    เงื่อนไขที่บันทึกไว้ (ต่อผู้ใช้ ต่อรายงาน เก็บในเครื่อง)
//   reportPdfHeader / reportPdfFooter / reportExcelHeader / reportFileName  หัวกระดาษ PDF/Excel มาตรฐาน (ไทย/อังกฤษ)
// สีหน้าจอตามธีมของเมนู (ScreenTheme) — PDF/Excel เป็นขาวดำ/เทา เพื่อพิมพ์ดอทเมตริกซ์และถ่ายเอกสารได้ชัด
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../im/widgets/im_master_kit.dart';
import '../services/sa_auth_service.dart';
import 'sa_kpi_fold.dart';
import '../services/sa_language_provider.dart';
import '../utils/sa_menu_theme.dart';

// ─── โครงหน้า ────────────────────────────────────────────────────────────────
class ReportShell extends StatefulWidget {
  final List<Widget> filters;
  final VoidCallback? onGenerate;
  final bool generating;
  final String title;
  final String condition;
  final List<Widget> actions;
  final Widget body;
  final double filterWidth;
  const ReportShell({
    super.key,
    required this.filters,
    required this.onGenerate,
    this.generating = false,
    required this.title,
    this.condition = '',
    this.actions = const [],
    required this.body,
    this.filterWidth = 300,
  });

  @override
  State<ReportShell> createState() => _ReportShellState();
}

class _ReportShellState extends State<ReportShell> {
  bool _open = true;

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final th = ScreenTheme.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 760;
    final panel = Container(
      color: ImKit.listBg,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(10),
            children: [for (final f in widget.filters) Padding(padding: const EdgeInsets.only(bottom: 10), child: f)],
          ),
        ),
        Container(
          padding: const EdgeInsets.all(10),
          color: const Color(0xFFC3CED3),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: th.bar, padding: const EdgeInsets.symmetric(vertical: 14)),
            onPressed: widget.generating ? null : widget.onGenerate,
            icon: widget.generating
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.play_arrow, size: 18),
            label: Text(widget.generating ? (e ? 'Processing...' : 'กำลังประมวลผล...') : (e ? 'Generate' : 'ประมวลผล')),
          ),
        ),
      ]),
    );
    final header = Container(
      color: th.strip,
      padding: const EdgeInsets.fromLTRB(4, 6, 14, 6),
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(children: [
        if (!narrow)
          IconButton(
            tooltip: _open ? (e ? 'Hide conditions' : 'ย่อเงื่อนไข') : (e ? 'Show conditions' : 'ขยายเงื่อนไข'),
            icon: Icon(_open ? Icons.menu_open : Icons.menu, color: Colors.white),
            onPressed: () => setState(() => _open = !_open),
          ),
        Expanded(
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 2, children: [
            Text(widget.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
            if (widget.condition.isNotEmpty) Text(widget.condition, style: const TextStyle(color: Colors.white, fontSize: 12)),
          ]),
        ),
        Wrap(spacing: 6, children: widget.actions),
      ]),
    );
    final right = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [header, Expanded(child: ColoredBox(color: ImKit.pageBg, child: widget.body))]);
    if (narrow) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SizedBox(height: 320, child: panel), Expanded(child: right)]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: _open ? widget.filterWidth : 0,
        child: ClipRect(child: OverflowBox(alignment: Alignment.topLeft, minWidth: widget.filterWidth, maxWidth: widget.filterWidth, child: panel)),
      ),
      if (_open) Container(width: 5, color: const Color(0xFFBDBDBD)),
      Expanded(child: right),
    ]);
  }
}

/// ปุ่มบนแถบหัวของรายงาน (PDF / Excel)
class ReportBarButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  const ReportBarButton(this.label, this.icon, this.onPressed, {super.key});

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: ScreenTheme.of(context).ink,
          disabledBackgroundColor: Colors.white54,
          visualDensity: VisualDensity.compact,
          textStyle: TextStyle(fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily, fontWeight: FontWeight.w600, fontSize: 12.5),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 16),
        label: Text(label),
      );
}

// ─── ตัวเลือกบนแผงเงื่อนไข ───────────────────────────────────────────────────────
class ReportFilterCard extends StatelessWidget {
  final int no;
  final String title;
  final Color color;
  final List<Widget> children;
  const ReportFilterCard({super.key, required this.no, required this.title, required this.color, required this.children});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border(top: BorderSide(color: color, width: 3), left: const BorderSide(color: Color(0xFFDDE3EA)), right: const BorderSide(color: Color(0xFFDDE3EA)), bottom: const BorderSide(color: Color(0xFFDDE3EA))),
        ),
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Text('$no', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 6),
            Expanded(child: Text(title, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600))),
          ]),
          for (final c in children) ...[const SizedBox(height: 8), c],
        ]),
      );
}

/// ป้ายเล็กเหนือตัวเลือก
class ReportLabel extends StatelessWidget {
  final String text;
  const ReportLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 0), child: Text(text, style: const TextStyle(fontSize: 11, color: ImKit.ink2)));
}

/// ปุ่มแบ่งส่วน เลือกได้ค่าเดียว
class ReportSeg<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  const ReportSeg({super.key, required this.options, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final ink = ScreenTheme.of(context).bar;
    return Container(
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFC9D1CC)), borderRadius: BorderRadius.circular(6)),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        for (final o in options)
          Expanded(
            child: InkWell(
              onTap: () => onChanged(o.$1),
              child: Container(
                color: o.$1 == value ? ink : Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                alignment: Alignment.center,
                child: Text(o.$2,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: o.$1 == value ? Colors.white : ImKit.ink2, fontWeight: o.$1 == value ? FontWeight.w600 : null)),
              ),
            ),
          ),
      ]),
    );
  }
}

/// ชิปเปิด/ปิด
class ReportChip extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const ReportChip(this.label, this.on, this.onTap, {super.key});

  @override
  Widget build(BuildContext context) {
    final ink = ScreenTheme.of(context).bar;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: on ? ink : Colors.white, border: Border.all(color: on ? ink : const Color(0xFFC9D1CC)), borderRadius: BorderRadius.circular(999)),
        child: Text(label, style: TextStyle(fontSize: 12, color: on ? Colors.white : ImKit.ink2, fontWeight: on ? FontWeight.w600 : null)),
      ),
    );
  }
}

/// ช่องติ๊ก + คำอธิบายสั้น
class ReportCheck extends StatelessWidget {
  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool> onChanged;
  const ReportCheck(this.label, this.value, this.onChanged, {super.key, this.hint});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => onChanged(!value),
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Icon(value ? Icons.check_box : Icons.check_box_outline_blank, size: 18, color: value ? ImKit.gParty : const Color(0xFF9AA6A0)),
            const SizedBox(width: 6),
            Flexible(child: Text(label, style: const TextStyle(fontSize: 12.5))),
            if (hint != null) ...[const SizedBox(width: 6), Flexible(child: Text(hint!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: ImKit.ink3)))],
          ]),
        ),
      );
}

/// แท็บ (ตารางบนจอ / ตัวอย่างพิมพ์ / Excel)
class ReportTabs extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  const ReportTabs({super.key, required this.labels, required this.index, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final th = ScreenTheme.of(context);
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (var i = 0; i < labels.length; i++)
        InkWell(
          onTap: () => onChanged(i),
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
            decoration: BoxDecoration(
              color: i == index ? th.soft : Colors.white,
              border: Border.all(color: i == index ? Color.lerp(th.soft, th.ink, 0.3)! : ImKit.line),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(labels[i], style: TextStyle(fontSize: 12.5, color: i == index ? th.ink : ImKit.ink2, fontWeight: i == index ? FontWeight.w600 : null)),
          ),
        ),
    ]);
  }
}

/// แถวตัวเลขสรุป (กดเพื่อกรองได้)
class ReportKpiRow extends StatelessWidget {
  final List<ImKpi> tiles;
  const ReportKpiRow(this.tiles, {super.key});

  @override
  Widget build(BuildContext context) {
    final th = ScreenTheme.of(context);
    Widget tile(ImKpi k) => InkWell(
          onTap: k.onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: k.warn ? const Color(0xFFFFF8F7) : th.soft,
              border: Border.all(color: k.warn ? const Color(0xFFF3C0BB) : Colors.transparent),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(k.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
              Text(k.value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: k.warn ? ImKit.red : th.ink, fontFeatures: const [FontFeature.tabularFigures()])),
              Text(k.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
            ]),
          ),
        );
    if (tiles.isEmpty) return const SizedBox.shrink();
    // ย่อ/ขยายได้ จำต่อหน้าจอ (KpiFold)
    return KpiFold(
      tiles: tiles,
      expanded: LayoutBuilder(builder: (c, cons) {
        final per = cons.maxWidth >= 1000 ? tiles.length : (cons.maxWidth >= 600 ? 3 : 2);
        final w = (cons.maxWidth - 8 * (per - 1)) / per;
        return Wrap(spacing: 8, runSpacing: 8, children: [for (final t in tiles) SizedBox(width: w, child: tile(t))]);
      }),
    );
  }
}

// ─── เงื่อนไขที่บันทึกไว้ ─────────────────────────────────────────────────────────
/// เก็บใน SharedPreferences ต่อผู้ใช้ ต่อรายงาน (ไม่เก็บที่ฐานข้อมูล)
class ReportPresets {
  static String _key(String reportKey) => 'report_presets_${reportKey}_${AuthService().currentUser?.id ?? 0}';

  static Future<Map<String, Map<String, dynamic>>> load(String reportKey) async {
    try {
      final s = (await SharedPreferences.getInstance()).getString(_key(reportKey));
      if (s == null) return {};
      return (jsonDecode(s) as Map).map((k, v) => MapEntry('$k', Map<String, dynamic>.from(v as Map)));
    } catch (_) {
      return {};
    }
  }

  static Future<void> save(String reportKey, Map<String, Map<String, dynamic>> all) async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key(reportKey), jsonEncode(all));
    } catch (_) {}
  }
}

class ReportPresetBar extends StatefulWidget {
  final String reportKey;
  final Map<String, dynamic> Function() current;
  final ValueChanged<Map<String, dynamic>> onApply;
  const ReportPresetBar({super.key, required this.reportKey, required this.current, required this.onApply});

  @override
  State<ReportPresetBar> createState() => _ReportPresetBarState();
}

class _ReportPresetBarState extends State<ReportPresetBar> {
  Map<String, Map<String, dynamic>> _all = {};

  @override
  void initState() {
    super.initState();
    ReportPresets.load(widget.reportKey).then((v) {
      if (mounted) setState(() => _all = v);
    });
  }

  Future<void> _add() async {
    final e = context.read<LanguageProvider>().isEnglish;
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e ? 'Save these conditions' : 'บันทึกเงื่อนไขนี้'),
        content: TextField(controller: c, autofocus: true, decoration: InputDecoration(labelText: e ? 'Name' : 'ชื่อ', border: const OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Cancel' : 'ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(e ? 'Save' : 'บันทึก')),
        ],
      ),
    );
    c.dispose();
    if (name == null || name.isEmpty) return;
    setState(() => _all[name] = widget.current());
    await ReportPresets.save(widget.reportKey, _all);
  }

  Future<void> _remove(String name) async {
    setState(() => _all.remove(name));
    await ReportPresets.save(widget.reportKey, _all);
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final th = ScreenTheme.of(context);
    return Wrap(spacing: 4, runSpacing: 4, children: [
      for (final n in _all.keys)
        InputChip(
          label: Text(n, style: TextStyle(fontSize: 11.5, color: th.ink)),
          backgroundColor: th.soft,
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onPressed: () => widget.onApply(_all[n]!),
          onDeleted: () => _remove(n),
          deleteIconColor: ImKit.ink3,
          tooltip: e ? 'Apply' : 'ใช้เงื่อนไขนี้',
        ),
      ActionChip(
        label: Text(e ? '+ Save these conditions' : '+ บันทึกเงื่อนไขนี้', style: const TextStyle(fontSize: 11.5)),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        onPressed: _add,
      ),
    ]);
  }
}

// ─── หัวกระดาษ PDF / Excel มาตรฐาน ───────────────────────────────────────────────
String reportPrintedAt() => DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

/// หัวกระดาษ: บริษัท | ชื่อรายงาน | หน้า X/Y · เงื่อนไข | พิมพ์โดย · สรุป | พิมพ์เมื่อ · หัวตาราง
pw.Widget reportPdfHeader(pw.Context ctx,
    {required bool isEnglish,
    required String company,
    required String title,
    required String condition,
    required String summary,
    required String userName,
    required String printedAt,
    pw.Widget? tableHeader}) {
  pw.Widget row(String l, String r, {double lf = 10, double rf = 12}) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 3),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Expanded(flex: 9, child: pw.Text(l, style: pw.TextStyle(fontSize: lf))),
          pw.Expanded(flex: 3, child: pw.Text(r, textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: rf))),
        ]),
      );
  return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
    pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
      pw.Expanded(flex: 3, child: pw.Text(company, style: const pw.TextStyle(fontSize: 12))),
      pw.Expanded(flex: 6, child: pw.Text(title, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))),
      pw.Expanded(
          flex: 3,
          child: pw.Text(isEnglish ? 'Page ${ctx.pageNumber}/${ctx.pagesCount}' : 'หน้า ${ctx.pageNumber}/${ctx.pagesCount}',
              textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 12))),
    ]),
    row('* $condition', isEnglish ? 'Printed by $userName' : 'พิมพ์โดย $userName'),
    row('* $summary', isEnglish ? 'Printed $printedAt' : 'พิมพ์เมื่อ $printedAt'),
    pw.SizedBox(height: 6),
    if (tableHeader != null) tableHeader,
  ]);
}

/// ท้ายกระดาษ: ระบบ · ชื่อรายงาน | หน้า X/Y
pw.Widget reportPdfFooter(pw.Context ctx, {required bool isEnglish, required String title}) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 6),
      padding: const pw.EdgeInsets.only(top: 3),
      decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: PdfColors.grey600, width: 0.5))),
      child: pw.Row(children: [
        pw.Expanded(child: pw.Text('ANAN · $title', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800))),
        pw.Text(isEnglish ? 'Page ${ctx.pageNumber}/${ctx.pagesCount}' : 'หน้า ${ctx.pageNumber}/${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800)),
      ]),
    );

/// เขียนหัว 3 บรรทัด (บริษัท / ชื่อรายงาน / เงื่อนไข + พิมพ์โดย + พิมพ์เมื่อ) แล้วหัวตาราง — คืนแถวถัดไป
int reportExcelHeader(Sheet s,
    {required bool isEnglish,
    required String company,
    required String title,
    required String condition,
    required String userName,
    required List<String> columns,
    List<double>? widths}) {
  void cell(int r, int c, String v, {bool bold = false, ExcelColor? bg}) {
    final x = s.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r));
    x.value = TextCellValue(v);
    x.cellStyle = CellStyle(bold: bold, backgroundColorHex: bg ?? ExcelColor.none);
  }

  cell(0, 0, company, bold: true);
  cell(1, 0, title, bold: true);
  cell(2, 0, '* $condition  |  ${isEnglish ? 'Printed by' : 'พิมพ์โดย'} $userName  |  ${isEnglish ? 'Printed' : 'พิมพ์เมื่อ'} ${reportPrintedAt()}');
  final hdr = ExcelColor.fromHexString('#D9E2EC');
  for (var c = 0; c < columns.length; c++) {
    cell(4, c, columns[c], bold: true, bg: hdr);
    if (widths != null && c < widths.length) s.setColumnWidth(c, widths[c]);
  }
  return 5;
}

/// ชื่อไฟล์มาตรฐาน: <ชื่อ>_<yyyyMMdd_HHmm>.xlsx
String reportFileName(String th, String en, bool isEnglish, {String ext = 'xlsx'}) =>
    '${isEnglish ? en : th}_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.$ext';

/// ตรึงแถวบนสุด [rows] แถวของทุกชีต (แพ็กเกจ excel ทำเองไม่ได้ — แก้ XML ของชีตใน xlsx โดยตรง)
/// ผิดพลาดเมื่อไรคืนไฟล์เดิม
List<int> reportExcelFreeze(List<int> bytes, int rows) {
  try {
    final zip = ZipDecoder().decodeBytes(bytes);
    final out = Archive();
    for (final f in zip.files) {
      if (f.isFile && RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(f.name)) {
        var xml = utf8.decode(f.content as List<int>);
        final pane = '<sheetView workbookViewId="0"><pane ySplit="$rows" topLeftCell="A${rows + 1}" activePane="bottomLeft" state="frozen"/>'
            '<selection pane="bottomLeft" activeCell="A${rows + 1}" sqref="A${rows + 1}"/></sheetView>';
        if (xml.contains('<sheetViews>')) {
          xml = xml.replaceFirst(RegExp(r'<sheetViews>[\s\S]*?</sheetViews>'), '<sheetViews>$pane</sheetViews>');
        } else {
          // sheetViews ต้องอยู่หลัง sheetPr/dimension และก่อน sheetFormatPr/cols/sheetData
          final m = RegExp(r'<(sheetFormatPr|cols|sheetData)[\s>/]').firstMatch(xml);
          if (m == null) {
            out.addFile(f);
            continue;
          }
          xml = '${xml.substring(0, m.start)}<sheetViews>$pane</sheetViews>${xml.substring(m.start)}';
        }
        final data = utf8.encode(xml);
        out.addFile(ArchiveFile(f.name, data.length, data));
      } else {
        out.addFile(f);
      }
    }
    return ZipEncoder().encode(out) ?? bytes;
  } catch (_) {
    return bytes;
  }
}

/// เลื่อนได้ทั้งสองแนว โดยแถบเลื่อนแนวนอนติดขอบล่างของกรอบ และแนวตั้งติดขอบขวา (เห็นเสมอ)
/// minWidth = ความกว้างขั้นต่ำของเนื้อหา (null = กว้างตามเนื้อหา) · builder ได้ controller แนวตั้งไปใส่ใน ListView/SingleChildScrollView
class ReportScroll2D extends StatefulWidget {
  final double? minWidth;
  final Widget Function(ScrollController vertical) builder;
  const ReportScroll2D({super.key, this.minWidth, required this.builder});

  @override
  State<ReportScroll2D> createState() => _ReportScroll2DState();
}

class _ReportScroll2DState extends State<ReportScroll2D> {
  final _h = ScrollController();
  final _v = ScrollController();

  @override
  void dispose() {
    _h.dispose();
    _v.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, cons) {
          final w = widget.minWidth == null ? null : (cons.maxWidth > widget.minWidth! ? cons.maxWidth : widget.minWidth!);
          return Scrollbar(
            controller: _v,
            thumbVisibility: true,
            notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
            child: Scrollbar(
              controller: _h,
              thumbVisibility: true,
              notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
              child: ScrollConfiguration(
                // ปิดแถบเลื่อนอัตโนมัติของ scrollable ข้างใน (มิฉะนั้นแถบแนวตั้งไปอยู่ขอบขวาของเนื้อหาที่ล้นจอ)
                behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                child: SingleChildScrollView(
                  controller: _h,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(width: w, height: cons.maxHeight, child: widget.builder(_v)),
                ),
              ),
            ),
          );
        },
      );
}
