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
import 'im_print_set_dialog.dart';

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
                child: Text(t('$draftCount เอกสารเป็นร่าง/รออนุมัติ — ไม่รวมในการพิมพ์ (ดูตัวอย่างได้อย่างเดียว)',
                    '$draftCount documents are drafts / pending — not printed (preview only)'),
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

/// ปุ่ม "พิมพ์" ในหน้าเอกสาร = ชุดพิมพ์ (ฟอร์มของเอกสาร + เอกสารที่ส่งต่อ) — user 2026-12-30 (im_print_set_dialog.dart)
Future<void> showImQuickPrintDialog(BuildContext context, {String module = 'IM', required int recordId}) =>
    showImPrintSetDialog(context, module: module, recordId: recordId);
