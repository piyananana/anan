// lib/im/widgets/im_print_form_runner.dart — ขั้นตอนพิมพ์แบบฟอร์มที่ใช้ร่วมกัน (หน้าพิมพ์เอกสาร + กล่องพิมพ์ด่วนจากหน้าเอกสาร)
// - ยืนยันการพิมพ์: เครื่องพิมพ์ (เลเซอร์/ดอทเมทริกซ์) + เหตุผลพิมพ์ซ้ำ (บังคับเมื่อมีเอกสารที่เคยพิมพ์แล้ว)
// - พิมพ์: ดึงข้อมูล (log = true บันทึกประวัติ) → สร้าง PDF → หน้าต่างพิมพ์ — เอกสารร่างพิมพ์ลายน้ำ "ร่าง" ไม่นับครั้ง
// - ดูตัวอย่าง: ไม่นับครั้ง
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../../widgets/zoomable_pdf_preview.dart';
import '../models/im_print_form.dart';
import '../services/im_print_form_service.dart';
import '../utils/im_print_form_pdf.dart';
import 'im_master_kit.dart';

/// ขนาดแผ่นที่ส่งเข้าเครื่องพิมพ์ (2 ใบต่อแผ่น = สูง 2 เท่าของหน้าฟอร์ม)
PdfPageFormat printFormPageFormat(PrintForm f) => PdfPageFormat(f.sheetWidth * PdfPageFormat.mm, f.sheetHeight * PdfPageFormat.mm);

Future<String> printFormUserName() async => (await AuthService().getCurrentUser())?.userName ?? '';

/// ชื่อสำเนาที่เลือก (คั่นด้วย , ) — PREPRINTED = null (พิมพ์ชุดเดียว)
String? printFormCopyNames(PrintForm f, List<int> copyNos) =>
    f.isPreprinted ? null : copyNos.where((n) => n >= 1 && n <= f.copies.length).map((n) => f.copies[n - 1].nameTh).join(', ');

/// หน้าต่างแสดง PDF (ดูตัวอย่าง / ทดสอบตำแหน่ง)
void showPrintFormPdf(BuildContext context, String title, PrintForm f, LayoutCallback build, {required bool allowPrinting}) {
  final bar = ScreenTheme.of(context).bar;
  showDialog(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: 900,
        height: MediaQuery.of(ctx).size.height * 0.9,
        child: Column(children: [
          Container(
            color: bar,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(children: [
              Expanded(child: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
              IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.pop(ctx)),
            ]),
          ),
          Expanded(
            child: ZoomablePdfPreview(
              documentVersion: DateTime.now().millisecondsSinceEpoch,
              printKey: 'print_form_${f.id}',
              defaultDotMatrixPaper: 'DOC',
              initialPageFormat: printFormPageFormat(f),
              build: build,
              allowPrinting: allowPrinting,
              allowSharing: false,
            ),
          ),
        ]),
      ),
    ),
  );
}

/// ผลยืนยันการพิมพ์
class PrintConfirmResult {
  final PrintTargetSetting target;
  final String reason;
  const PrintConfirmResult(this.target, this.reason);
}

/// กล่องยืนยันการพิมพ์ — reprintDocNos ไม่ว่าง = ต้องใส่เหตุผลพิมพ์ซ้ำ
Future<PrintConfirmResult?> confirmPrintForm(
  BuildContext context, {
  required PrintForm form,
  required int docCount,
  required List<int> copyNos,
  List<String> reprintDocNos = const [],
  int draftCount = 0,
}) async {
  final isEnglish = context.read<LanguageProvider>().isEnglish;
  String t(String th, String en) => isEnglish ? en : th;
  final targetKey = 'print_form_${form.id}';
  // ฟอร์มพิมพ์ทับ (dot matrix) เริ่มต้น "ตามเอกสาร" (ไม่ย่อ — ตำแหน่งต้องตรงฟอร์ม)
  var target = await PrintTargetSetting.load(targetKey, defaultPaper: 'DOC');
  if (!context.mounted) return null;
  final reasonCtrl = TextEditingController();
  final needReason = reprintDocNos.isNotEmpty;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
      final canPrint = !needReason || reasonCtrl.text.trim().isNotEmpty;
      return AlertDialog(
        title: Text(t('ยืนยันการพิมพ์', 'Confirm printing')),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('พิมพ์ $docCount เอกสาร ด้วยแบบฟอร์ม "${form.nameTh}"', 'Print $docCount documents with form "${form.name(true)}"')),
            if (!form.isPreprinted)
              Text(t('สำเนา: ${copyNos.map((n) => form.copies[n - 1].nameTh).join(', ')}',
                  'Copies: ${copyNos.map((n) => form.copies[n - 1].name(true)).join(', ')}')),
            if (draftCount > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(t('$draftCount เอกสารเป็นร่าง — พิมพ์ลายน้ำ "ร่าง" และไม่นับครั้งการพิมพ์',
                    '$draftCount documents are drafts — printed with a "DRAFT" watermark and not counted'),
                    style: const TextStyle(color: ImKit.amber)),
              ),
            if (needReason) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 6),
                child: Text(
                    t('เคยพิมพ์แล้ว ${reprintDocNos.length} เอกสาร (${reprintDocNos.take(5).join(', ')}${reprintDocNos.length > 5 ? ', ...' : ''}) — บันทึกเป็นการพิมพ์ซ้ำ',
                        '${reprintDocNos.length} documents were printed before (${reprintDocNos.take(5).join(', ')}${reprintDocNos.length > 5 ? ', ...' : ''}) — logged as reprints'),
                    style: const TextStyle(color: ImKit.red)),
              ),
              TextField(
                controller: reasonCtrl,
                autofocus: true,
                maxLength: 500,
                decoration: InputDecoration(
                  labelText: t('เหตุผลการพิมพ์ซ้ำ *', 'Reprint reason *'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) => setD(() {}),
              ),
            ],
            const SizedBox(height: 8),
            PrintTargetSelector(value: target, isEnglish: isEnglish, onChanged: (v) => setD(() => target = v)),
            const SizedBox(height: 8),
            if (form.twoPerSheet)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                    t('2 ใบต่อแผ่น: กระดาษ ${form.sheetWidth.toStringAsFixed(0)} x ${form.sheetHeight.toStringAsFixed(1)} มม. (ครึ่งบน/ครึ่งล่าง)',
                        '2 per sheet: paper ${form.sheetWidth.toStringAsFixed(0)} x ${form.sheetHeight.toStringAsFixed(1)} mm (top/bottom half)'),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            Text(t('ในหน้าต่างพิมพ์ให้ตั้งขนาดเป็น "ขนาดจริง / 100%" (ห้ามย่อให้พอดีหน้า)', 'In the print dialog set scale to "Actual size / 100%" (not "Fit to page")'),
                style: const TextStyle(fontSize: 12)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('ยกเลิก', 'Cancel'))),
          ElevatedButton(onPressed: canPrint ? () => Navigator.pop(ctx, true) : null, child: Text(t('พิมพ์', 'Print'))),
        ],
      );
    }),
  );
  final reason = reasonCtrl.text.trim();
  reasonCtrl.dispose();
  if (ok != true) return null;
  await target.save(targetKey);
  return PrintConfirmResult(target, reason);
}

/// พิมพ์จริง (บันทึกประวัติ) — คืน true เมื่อส่งเข้าหน้าต่างพิมพ์แล้ว
/// backend ปฏิเสธเพราะไม่มีเหตุผลพิมพ์ซ้ำ (มีคนพิมพ์ไปก่อนระหว่างนั้น) → ถามเหตุผลแล้วลองใหม่ครั้งเดียว
Future<bool> runPrintForm(
  BuildContext context, {
  required PrintDataSource source,
  required PrintForm form,
  required List<String> keys,
  required List<int> copyNos,
  required PrintConfirmResult confirm,
}) async {
  final svc = ImPrintFormService();
  final copies = printFormCopyNames(form, copyNos);
  PrintData data;
  try {
    data = await svc.fetchPrintData(source.key, keys, formId: form.id, log: true, copies: copies, reason: confirm.reason);
  } on PrintReprintReasonRequired catch (e) {
    if (!context.mounted) return false;
    final again = await confirmPrintForm(context, form: form, docCount: keys.length, copyNos: copyNos, reprintDocNos: e.docNos);
    if (again == null) return false;
    data = await svc.fetchPrintData(source.key, keys, formId: form.id, log: true, copies: copies, reason: again.reason);
  }
  final user = await printFormUserName();
  final bytes = await applyPrintTarget(
      await PrintFormPdf.build(form: form, source: source, data: data, printedBy: user, copyNos: form.isPreprinted ? null : copyNos),
      confirm.target);
  await Printing.layoutPdf(onLayout: (_) async => bytes, name: '${form.code}_${DateTime.now().millisecondsSinceEpoch}', format: printFormPageFormat(form));
  return true;
}

/// ปุ่ม "พิมพ์" ในหน้าเอกสาร: กล่องพิมพ์ด่วน — แหล่งข้อมูลตามประเภทเอกสาร, ฟอร์มเริ่มต้นของประเภทเอกสาร,
/// ใช้สิทธิ์เมนูพิมพ์ของแหล่งข้อมูลนั้น (ไม่มีสิทธิ์ = แจ้งเตือน)
Future<void> showImQuickPrintDialog(BuildContext context, {String module = 'IM', required int recordId}) async {
  final isEnglish = context.read<LanguageProvider>().isEnglish;
  String t(String th, String en) => isEnglish ? en : th;
  final messenger = ScaffoldMessenger.of(context);
  void snack(String m, {bool error = true}) =>
      messenger.showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red : Colors.green));
  final svc = ImPrintFormService();
  PrintDocInfo info;
  PrintDataSource? source;
  try {
    info = await svc.fetchForDoc(module, recordId);
    if (info.source != null && info.allowed) {
      source = (await svc.fetchSources()).where((s) => s.key == info.source).firstOrNull;
    }
  } catch (e) {
    snack('$e');
    return;
  }
  if (!context.mounted) return;
  if (!info.allowed || source == null) {
    snack(switch (info.reason) {
      'NO_SOURCE' => t('ประเภทเอกสารนี้ยังไม่มีแบบฟอร์มพิมพ์', 'This document type has no print form'),
      'NO_MENU' => t('ไม่มีสิทธิ์เมนูพิมพ์ "${info.sourceName(false)}"', 'No permission for the print menu "${info.sourceName(true)}"'),
      'NO_DOC_TYPE' => t('ไม่มีสิทธิ์ประเภทเอกสารนี้', 'No permission for this document type'),
      _ => t('พิมพ์ไม่ได้', 'Cannot print'),
    });
    return;
  }
  if (!info.printable) {
    snack(t('เอกสารสถานะ ${info.status} ยังพิมพ์ไม่ได้ (ต้องโพสต์แล้ว)', 'A ${info.status} document cannot be printed yet (must be posted)'));
    return;
  }
  if (info.forms.isEmpty && info.formNote.isNotEmpty) {
    snack(t('${info.formNote} — สร้างที่หน้าจอออกแบบฟอร์ม', 'No form fits this document (e.g. tax invoice vs. non-VAT) — create one in the form designer'));
    return;
  }
  if (info.forms.isEmpty) {
    snack(t('ยังไม่มีแบบฟอร์มของ "${info.sourceName(false)}" — สร้างที่หน้าจอออกแบบฟอร์ม', 'No form for "${info.sourceName(true)}" yet — create one in the form designer'));
    return;
  }
  await showDialog(
    context: context,
    builder: (_) => _QuickPrintDialog(info: info, source: source!),
  );
}

class _QuickPrintDialog extends StatefulWidget {
  final PrintDocInfo info;
  final PrintDataSource source;
  const _QuickPrintDialog({required this.info, required this.source});

  @override
  State<_QuickPrintDialog> createState() => _QuickPrintDialogState();
}

class _QuickPrintDialogState extends State<_QuickPrintDialog> {
  final _svc = ImPrintFormService();
  PrintForm? _form;
  int? _formId;
  final Set<int> _copyNos = {};
  bool _busy = false;
  late int _printCount = widget.info.printCount;

  bool get _en => context.read<LanguageProvider>().isEnglish;
  String t(String th, String en) => _en ? en : th;

  @override
  void initState() {
    super.initState();
    _formId = widget.info.defaultFormId ?? widget.info.forms.first.id;
    _load();
  }

  Future<void> _load() async {
    final id = _formId;
    if (id == null) return;
    setState(() => _busy = true);
    try {
      final f = await _svc.fetchForm(id);
      if (!mounted) return;
      setState(() {
        _form = f;
        _copyNos
          ..clear()
          ..addAll([for (var i = 1; i <= f.copies.length; i++) i]);
      });
    } catch (e) {
      _err('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _err(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: Colors.red));

  List<int> get _copies => _copyNos.toList()..sort();

  Future<void> _preview() async {
    final f = _form;
    if (f == null) return;
    setState(() => _busy = true);
    try {
      final data = await _svc.fetchPrintData(widget.source.key, [widget.info.key], formId: f.id);
      final user = await printFormUserName();
      if (!mounted) return;
      showPrintFormPdf(context, t('ดูตัวอย่าง ${widget.info.docNo} — ยังไม่นับเป็นการพิมพ์', 'Preview ${widget.info.docNo} — not counted as printed'), f,
          (_) => PrintFormPdf.build(form: f, source: widget.source, data: data, printedBy: user, copyNos: f.isPreprinted ? null : _copies),
          allowPrinting: false);
    } catch (e) {
      _err('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _print() async {
    final f = _form;
    if (f == null) return;
    if (!f.isPreprinted && _copyNos.isEmpty) {
      _err(t('กรุณาเลือกสำเนาที่จะพิมพ์', 'Please select copies to print'));
      return;
    }
    final draft = widget.info.isDraft;
    final c = await confirmPrintForm(context, form: f, docCount: 1, copyNos: _copies,
        reprintDocNos: !draft && _printCount > 0 ? [widget.info.docNo] : const [], draftCount: draft ? 1 : 0);
    if (c == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final ok = await runPrintForm(context, source: widget.source, form: f, keys: [widget.info.key], copyNos: _copies, confirm: c);
      if (ok && mounted) {
        if (!draft) _printCount++;
        Navigator.pop(context);
      }
    } catch (e) {
      _err('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    final f = _form;
    final info = widget.info;
    Widget label(String s) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(s, style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
        );
    return AlertDialog(
      title: Text(t('พิมพ์ ${info.docNo}', 'Print ${info.docNo}')),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(info.sourceName(isEnglish), style: const TextStyle(fontWeight: FontWeight.w600)),
          label(t('แบบฟอร์ม', 'Form')),
          DropdownButtonFormField<int>(
            value: _formId,
            isExpanded: true,
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
            items: [
              for (final x in info.forms)
                DropdownMenuItem(
                  value: x.id,
                  child: Text('${x.code}  ${x.name(isEnglish)}${x.id == info.defaultFormId ? t('  (เริ่มต้น)', '  (default)') : ''}',
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _busy
                ? null
                : (v) {
                    _formId = v;
                    _load();
                  },
          ),
          if (f != null && !f.isPreprinted) ...[
            label(t('สำเนา', 'Copies')),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (var i = 1; i <= f.copies.length; i++)
                FilterChip(
                  label: Text(f.copies[i - 1].name(isEnglish)),
                  selected: _copyNos.contains(i),
                  onSelected: (v) => setState(() => v ? _copyNos.add(i) : _copyNos.remove(i)),
                ),
            ]),
          ],
          label(t('ครั้งนี้', 'This print')),
          Text(
            info.isDraft
                ? t('เอกสารร่าง — พิมพ์ลายน้ำ "ร่าง" ไม่นับครั้ง', 'Draft — printed with a "DRAFT" watermark, not counted')
                : _printCount == 0
                    ? t('ครั้งแรก', 'First print')
                    : t('พิมพ์ซ้ำครั้งที่ $_printCount — ต้องใส่เหตุผล', 'Reprint #$_printCount — reason required'),
            style: TextStyle(color: info.isDraft || _printCount > 0 ? ImKit.amber : ImKit.ok, fontWeight: FontWeight.w600),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('ปิด', 'Close'))),
        OutlinedButton.icon(onPressed: _busy || f == null ? null : _preview, icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
            label: Text(t('ดูตัวอย่าง', 'Preview'))),
        ElevatedButton.icon(
          onPressed: _busy || f == null ? null : _print,
          icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.print, size: 18),
          label: Text(t('พิมพ์', 'Print')),
        ),
      ],
    );
  }
}
