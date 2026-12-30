// lib/im/widgets/im_print_set_dialog.dart — ชุดพิมพ์จากหน้าธุรกรรม (user 2026-12-30, project_print_set D1-D11)
// กด "พิมพ์" = ฟอร์มของเอกสารเอง + เอกสารที่ส่งต่อ/ต้นทาง ติ๊กเลือกได้ — ฟอร์มผูกตามประเภทเอกสาร (ล็อก)
// - ร่าง/รออนุมัติ/ยกเลิก ดูตัวอย่างได้อย่างเดียว (ลายน้ำ) ไม่นับครั้ง
// - พิมพ์ซ้ำต้องใส่เหตุผลทุกครั้ง · บันทึกประวัติทุกรายการใน transaction เดียวที่ backend
// - แยกงานพิมพ์ตามขนาดกระดาษ (A4 → ขนาดอื่น → กระดาษพิมพ์สำเร็จ) · เช็คพิมพ์ที่หน้าพิมพ์เช็ค
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../../widgets/zoomable_pdf_preview.dart';
import '../models/im_print_form.dart';
import '../services/im_print_form_service.dart';
import '../utils/im_print_form_pdf.dart';
import 'im_master_kit.dart';
import 'im_print_form_runner.dart';

/// เปิดชุดพิมพ์ของเอกสาร — module: IM / AR / AP / CM / GL / PO / PR / QT / SO / MO / NET
Future<void> showImPrintSetDialog(BuildContext context, {required String module, required int recordId}) async {
  final isEnglish = context.read<LanguageProvider>().isEnglish;
  final messenger = ScaffoldMessenger.of(context);
  final svc = ImPrintFormService();
  PrintSet set;
  List<PrintDataSource> sources;
  try {
    set = await svc.fetchPrintSet(module, recordId);
    sources = await svc.fetchSources();
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
    return;
  }
  if (!context.mounted) return;
  if (set.items.isEmpty && set.infos.isEmpty) {
    messenger.showSnackBar(
        SnackBar(content: Text(isEnglish ? 'This document type has no print form' : 'ประเภทเอกสารนี้ยังไม่มีแบบฟอร์มพิมพ์'), backgroundColor: Colors.red));
    return;
  }
  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PrintSetDialog(set: set, sources: {for (final s in sources) s.key: s}),
  );
}

/// หลังโพสต์: เปิดชุดพิมพ์อัตโนมัติถ้าประเภทเอกสารตั้งไว้ (D6 ค่าเริ่มต้นปิด) และผู้ใช้มีสิทธิ์พิมพ์เมนูนี้
Future<void> autoOpenPrintSetAfterPost(BuildContext context, {required String module, required int? recordId}) async {
  if (recordId == null || !(MenuScope.of(context)?.canPrint ?? true)) return;
  if (!await ImPrintFormService().fetchPrintSetAuto(module, recordId)) return;
  if (!context.mounted) return;
  await showImPrintSetDialog(context, module: module, recordId: recordId);
}

class _PrintSetDialog extends StatefulWidget {
  final PrintSet set;
  final Map<String, PrintDataSource> sources;
  const _PrintSetDialog({required this.set, required this.sources});

  @override
  State<_PrintSetDialog> createState() => _PrintSetDialogState();
}

/// งานพิมพ์ 1 งาน = รายการที่ใช้กระดาษขนาดเดียวกัน (ฟอร์มพิมพ์สำเร็จแยกงานต่อฟอร์ม)
class _Job {
  final String key;
  final String labelTh, labelEn;
  final bool preprinted;
  final PdfPageFormat format;
  final List<PrintSetItem> items = [];
  PrintTargetSetting? target; // เลเซอร์/ดอทเมทริกซ์ ของงานนี้ (จำต่อขนาดกระดาษ)
  _Job(this.key, this.labelTh, this.labelEn, this.preprinted, this.format);
}

class _PrintSetDialogState extends State<_PrintSetDialog> {
  final _svc = ImPrintFormService();
  final Map<int, PrintForm> _forms = {};
  final Set<String> _sel = {};
  final Map<String, Set<int>> _copies = {};
  final Map<String, PrintTargetSetting> _targets = {};
  final _reason = TextEditingController();
  bool _busy = true;
  String _error = '';

  bool get _en => context.read<LanguageProvider>().isEnglish;
  String t(String th, String en) => _en ? en : th;
  List<PrintSetItem> get _items => widget.set.items;

  @override
  void initState() {
    super.initState();
    for (final it in _items) {
      if (it.checked && it.usable) _sel.add(it.id());
    }
    _loadForms();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _loadForms() async {
    try {
      for (final id in {
        for (final it in _items)
          if (it.formId != null) it.formId!
      }) {
        _forms[id] = await _svc.fetchForm(id);
      }
      for (final it in _items) {
        final f = _forms[it.formId];
        if (f != null) _copies[it.id()] = {for (var i = 1; i <= f.copies.length; i++) i};
      }
      for (final j in _jobsOf(_items.where((i) => i.usable))) {
        _targets[j.key] = await PrintTargetSetting.load('print_set_${j.key}', defaultPaper: 'DOC');
      }
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  // ── งานพิมพ์ตามกระดาษ (D11) ─────────────────────────────────────────────────
  List<_Job> _jobsOf(Iterable<PrintSetItem> items) {
    final jobs = <String, _Job>{};
    for (final it in items) {
      final f = _forms[it.formId];
      if (f == null) continue;
      final w = f.sheetWidth, h = f.sheetHeight;
      final a4 = (w - 210).abs() < 1 && (h - 297).abs() < 1;
      final size = a4 ? 'A4' : '${w.toStringAsFixed(0)} x ${h.toStringAsFixed(0)} มม.';
      final key = f.isPreprinted ? 'PRE_${f.id}' : 'L_${w.toStringAsFixed(0)}x${h.toStringAsFixed(0)}';
      jobs
          .putIfAbsent(
              key,
              () => _Job(key, f.isPreprinted ? 'กระดาษพิมพ์สำเร็จ ${f.code} ($size)' : 'กระดาษ $size',
                  f.isPreprinted ? 'Pre-printed paper ${f.code} ($size)' : 'Paper ${size.replaceAll('มม.', 'mm')}', f.isPreprinted, printFormPageFormat(f)))
          .items
          .add(it);
    }
    final list = jobs.values.toList();
    // A4 ก่อน → กระดาษเปล่าขนาดอื่น (ใหญ่ไปเล็ก) → กระดาษพิมพ์สำเร็จ
    double area(_Job j) => j.format.width * j.format.height;
    list.sort((a, b) {
      if (a.preprinted != b.preprinted) return a.preprinted ? 1 : -1;
      if (a.key.contains('210x297') != b.key.contains('210x297')) return a.key.contains('210x297') ? -1 : 1;
      return area(b).compareTo(area(a));
    });
    for (final j in list) {
      j.target = _targets[j.key] ?? j.target;
    }
    return list;
  }

  List<PrintSetItem> get _selected => _items.where((i) => _sel.contains(i.id()) && i.usable).toList();
  List<PrintSetItem> get _selPrintable => _selected.where((i) => i.printable).toList();
  List<PrintSetItem> get _reprints => _selPrintable.where((i) => i.printCount > 0).toList();

  bool _copiesOk(PrintSetItem it) {
    final f = _forms[it.formId];
    return f == null || f.isPreprinted || (_copies[it.id()]?.isNotEmpty ?? false);
  }

  String? _copyNames(PrintSetItem it) {
    final f = _forms[it.formId];
    if (f == null) return null;
    return printFormCopyNames(f, (_copies[it.id()] ?? {}).toList()..sort());
  }

  List<PrintFormJob> _pdfJobs(List<PrintSetItem> items, PrintSetData data) => [
        for (final it in items)
          if (_forms[it.formId] != null && widget.sources[it.source] != null && data.docs[it.id()] != null)
            PrintFormJob(
              form: _forms[it.formId]!,
              source: widget.sources[it.source]!,
              data: data.dataFor(it.id()),
              copyNos: (_copies[it.id()] ?? {}).toList()..sort(),
            ),
      ];

  void _err(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: Colors.red));

  // ── ดูตัวอย่าง: ทุกรายการที่ติ๊ก (รวมร่าง) ไม่นับครั้ง ─────────────────────────────
  Future<void> _preview() async {
    final items = _selected;
    if (items.isEmpty) return;
    setState(() => _busy = true);
    try {
      final data = await _svc.fetchPrintSetData(widget.set.module, widget.set.recordId, [
        for (final it in items) {'source': it.source, 'key': it.key}
      ]);
      final user = await printFormUserName();
      if (!mounted) return;
      final jobs = _pdfJobs(items, data);
      if (jobs.isEmpty) return;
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
                  Expanded(
                      child: Text(
                          t('ดูตัวอย่าง ${widget.set.docNo} (${jobs.length} รายการ) — ยังไม่นับเป็นการพิมพ์',
                              'Preview ${widget.set.docNo} (${jobs.length} items) — not counted as printed'),
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                  IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.pop(ctx)),
                ]),
              ),
              Expanded(
                child: ZoomablePdfPreview(
                  documentVersion: DateTime.now().millisecondsSinceEpoch,
                  printKey: 'print_set_preview',
                  defaultDotMatrixPaper: 'DOC',
                  initialPageFormat: printFormPageFormat(jobs.first.form),
                  build: (_) => PrintFormPdf.buildMany(jobs, printedBy: user),
                  allowPrinting: false,
                  allowSharing: false,
                ),
              ),
            ]),
          ),
        ),
      );
    } catch (e) {
      _err('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── พิมพ์จริง: เฉพาะรายการที่พิมพ์ได้ ─────────────────────────────────────────
  Future<void> _print() async {
    final items = _selPrintable;
    if (items.isEmpty) return;
    final reason = _reason.text.trim();
    if (_reprints.isNotEmpty && reason.isEmpty) {
      _err(t('กรุณาระบุเหตุผลการพิมพ์ซ้ำ', 'Please enter a reprint reason'));
      return;
    }
    final noCopy = items.where((i) => !_copiesOk(i)).toList();
    if (noCopy.isNotEmpty) {
      _err(t('เลือกสำเนาของ "${noCopy.first.title(false)}"', 'Select copies for "${noCopy.first.title(true)}"'));
      return;
    }
    final jobs = _jobsOf(items);
    setState(() => _busy = true);
    try {
      final data = await _svc.fetchPrintSetData(
        widget.set.module,
        widget.set.recordId,
        [
          for (final it in items) {'source': it.source, 'key': it.key, 'copies': _copyNames(it)}
        ],
        log: true,
        reason: reason.isEmpty ? null : reason,
      );
      final user = await printFormUserName();
      for (var i = 0; i < jobs.length; i++) {
        final job = jobs[i];
        if (!mounted) return;
        if (i > 0) {
          await showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => AlertDialog(
              title: Text(t('งานพิมพ์ที่ ${i + 1} จาก ${jobs.length}', 'Print job ${i + 1} of ${jobs.length}')),
              content: Text(t('ใส่${job.labelTh} แล้วกดพิมพ์ต่อ\n${job.items.map((x) => '- ${x.title(false)} ${x.docNo}').join('\n')}',
                  'Load ${job.labelEn}, then continue\n${job.items.map((x) => '- ${x.title(true)} ${x.docNo}').join('\n')}')),
              actions: [ElevatedButton(onPressed: () => Navigator.pop(ctx), child: Text(t('พิมพ์ต่อ', 'Continue')))],
            ),
          );
        }
        final target = job.target ?? await PrintTargetSetting.load('print_set_${job.key}', defaultPaper: 'DOC');
        final bytes = await applyPrintTarget(await PrintFormPdf.buildMany(_pdfJobs(job.items, data), printedBy: user), target);
        await Printing.layoutPdf(
            onLayout: (_) async => bytes, name: '${widget.set.docNo}_${i + 1}_${DateTime.now().millisecondsSinceEpoch}', format: job.format);
      }
      for (final j in jobs) {
        await j.target?.save('print_set_${j.key}');
      }
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('ส่งพิมพ์แล้ว ${items.length} รายการ (${jobs.length} งาน)', 'Sent ${items.length} items to print (${jobs.length} jobs)')),
          backgroundColor: Colors.green));
    } on PrintReprintReasonRequired catch (e) {
      // มีคนพิมพ์ไปก่อนระหว่างเปิดกล่อง — ต้องใส่เหตุผล
      _err(t('มีเอกสารที่เพิ่งถูกพิมพ์: ${e.docNos.join(', ')} — ใส่เหตุผลการพิมพ์ซ้ำแล้วกดพิมพ์อีกครั้ง',
          'Already printed meanwhile: ${e.docNos.join(', ')} — enter a reprint reason and print again'));
      if (mounted) setState(() => _forceReason = true);
    } catch (e) {
      _err('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _forceReason = false;

  // ── หน้าจอ ─────────────────────────────────────────────────────────────────
  String _reasonText(PrintSetItem it, bool en) {
    if (it.reason == 'NO_PRINT_RIGHT') return en ? 'No print permission for ${it.ownerModule} documents' : 'ไม่มีสิทธิ์พิมพ์เอกสาร ${it.ownerModule}';
    if (it.reason == 'NO_DOC_TYPE') return en ? 'No permission for this document type' : 'ไม่มีสิทธิ์ประเภทเอกสารนี้';
    if (it.formId == null) {
      return en ? 'No form assigned to this document type — contact the administrator' : 'ประเภทเอกสารนี้ยังไม่ได้ผูกแบบฟอร์ม — แจ้งผู้ดูแลระบบ';
    }
    if (it.mode == 'none') return en ? 'Status ${it.status} cannot be printed' : 'สถานะ ${it.status} พิมพ์ไม่ได้';
    return '';
  }

  Widget _pill(String s, Color fg, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: Text(s, style: TextStyle(fontSize: 11, color: fg, fontWeight: FontWeight.w600)),
      );

  Widget _item(PrintSetItem it, bool en) {
    final f = _forms[it.formId];
    final on = _sel.contains(it.id());
    final why = _reasonText(it, en);
    final df = DateFormat('dd/MM/yyyy HH:mm');
    final hist = it.printCount == 0
        ? (en ? 'Never printed' : 'ยังไม่เคยพิมพ์')
        : (en
            ? 'Printed ${it.printCount}x · last ${it.lastPrintedAt == null ? '-' : df.format(it.lastPrintedAt!)} by ${it.lastPrintedBy}'
            : 'พิมพ์แล้ว ${it.printCount} ครั้ง · ล่าสุด ${it.lastPrintedAt == null ? '-' : df.format(it.lastPrintedAt!)} โดย ${it.lastPrintedBy}');
    final Widget pill = !it.usable
        ? _pill(en ? 'Unavailable' : 'พิมพ์ไม่ได้', ImKit.ink3, ImKit.ro)
        : it.mode == 'preview'
            ? _pill(en ? '${it.watermark} - preview only' : '${it.watermark} · ดูตัวอย่าง', ImKit.amber, ImKit.goldSoft)
            : it.printCount > 0
                ? _pill(en ? 'Reprint' : 'พิมพ์ซ้ำ', ImKit.red, ImKit.redSoft)
                : _pill(en ? 'Print' : 'พิมพ์จริง', ImKit.ok, ImKit.okSoft);
    return Opacity(
      opacity: it.usable ? 1 : 0.55,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Checkbox(
            value: on,
            onChanged: !it.usable || _busy ? null : (v) => setState(() => v == true ? _sel.add(it.id()) : _sel.remove(it.id())),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${it.title(en)}  ${it.docNo}', style: const TextStyle(fontWeight: FontWeight.w600)),
                if (it.formId != null)
                  Row(children: [
                    const Icon(Icons.lock_outline, size: 12, color: ImKit.ink3),
                    const SizedBox(width: 3),
                    Flexible(
                        child: Text('${it.formCode} ${it.formName(en)}',
                            style: const TextStyle(fontSize: 12, color: ImKit.ink2), overflow: TextOverflow.ellipsis)),
                  ]),
                Text(why.isNotEmpty ? why : hist, style: TextStyle(fontSize: 12, color: why.isNotEmpty ? ImKit.red : ImKit.ink3)),
                if (on && it.usable && f != null && !f.isPreprinted && f.copies.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(spacing: 6, runSpacing: 4, children: [
                      for (var i = 1; i <= f.copies.length; i++)
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(f.copies[i - 1].name(en), style: const TextStyle(fontSize: 12)),
                          selected: _copies[it.id()]?.contains(i) ?? false,
                          onSelected: _busy
                              ? null
                              : (v) => setState(() {
                                    final s = _copies.putIfAbsent(it.id(), () => {});
                                    v ? s.add(i) : s.remove(i);
                                  }),
                        ),
                    ]),
                  ),
              ]),
            ),
          ),
          Padding(padding: const EdgeInsets.only(top: 8), child: pill),
        ]),
      ),
    );
  }

  Widget _groupTitle(String s) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 2),
        child: Text(s, style: const TextStyle(fontSize: 12, color: ImKit.ink2, fontWeight: FontWeight.w700, letterSpacing: .3)),
      );

  @override
  Widget build(BuildContext context) {
    final en = context.watch<LanguageProvider>().isEnglish;
    final set = widget.set;
    final bar = ScreenTheme.of(context).bar;
    final groups = [
      ('self', t('เอกสารนี้', 'This document')),
      ('linked', t('เอกสารที่ส่งต่อ', 'Documents it feeds')),
      ('origin', t('เอกสารต้นทาง', 'Source documents')),
    ];
    final printable = _selPrintable;
    final jobs = _jobsOf(printable);
    final needReason = _reprints.isNotEmpty || (_forceReason && printable.isNotEmpty);
    final hasPreviewOnly = _selected.any((i) => i.mode == 'preview');
    final canPrint = !_busy && printable.isNotEmpty && (!needReason || _reason.text.trim().isNotEmpty) && printable.every(_copiesOk);
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 680, maxHeight: MediaQuery.of(context).size.height * 0.9),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: bar,
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(children: [
              const Icon(Icons.print, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(t('พิมพ์ชุดเอกสาร ${set.docNo} · ${set.docNameTh}', 'Print set ${set.docNo} · ${set.docNameEn}'),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
              ),
              IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: _busy ? null : () => Navigator.pop(context)),
            ]),
          ),
          if (_busy && _forms.isEmpty) const LinearProgressIndicator(minHeight: 2),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (_error.isNotEmpty) Text(_error, style: const TextStyle(color: ImKit.red)),
                if (set.status == 'Draft' || set.status == 'Pending')
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: ImKit.goldSoft, borderRadius: BorderRadius.circular(6)),
                    child: Text(
                        t('เอกสารร่าง: ดูตัวอย่างได้จากข้อมูลที่บันทึกล่าสุด (ถ้ามีการแก้ไขค้างอยู่ให้บันทึกก่อน) พิมพ์จริงได้หลังโพสต์',
                            'Draft: preview shows the last saved data (save pending edits first); real printing after posting'),
                        style: const TextStyle(fontSize: 12, color: ImKit.amber)),
                  ),
                for (final g in groups)
                  if (set.items.any((i) => i.group == g.$1)) ...[
                    _groupTitle(g.$2),
                    for (final it in set.items.where((i) => i.group == g.$1)) _item(it, en),
                  ],
                if (set.infos.isNotEmpty) ...[
                  _groupTitle(t('เช็ค (พิมพ์ที่หน้าพิมพ์เช็ค)', 'Cheques (printed on the cheque print screen)')),
                  for (final c in set.infos)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        const Icon(Icons.payments_outlined, size: 18, color: ImKit.ink2),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(
                                t('เช็คเลขที่ ${c.checkNo} ลงวันที่ ${c.checkDate} จำนวน ${NumberFormat('#,##0.00').format(c.amount)}',
                                    'Cheque ${c.checkNo} dated ${c.checkDate} amount ${NumberFormat('#,##0.00').format(c.amount)}'),
                                style: const TextStyle(fontSize: 13))),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () {
                                  if (MenuOpener.open(c.menu)) {
                                    Navigator.pop(context);
                                  } else {
                                    _err(t('ไม่มีสิทธิ์เมนูพิมพ์เช็ค', 'No permission for the cheque print menu'));
                                  }
                                },
                          child: Text(t('เปิดหน้าพิมพ์เช็ค', 'Open cheque printing')),
                        ),
                      ]),
                    ),
                ],
                if (set.links.isNotEmpty) ...[
                  _groupTitle(t('เอกสารต่อเนื่อง / อ้างอิง (พิมพ์ที่หน้าของเอกสารนั้น)', 'Related documents (print from their own screens)')),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    for (final l in set.links)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text('${l.module} ${l.docNo} · ${l.status}', style: const TextStyle(fontSize: 12)),
                      ),
                  ]),
                ],
                if (needReason) ...[
                  const SizedBox(height: 12),
                  if (_reprints.isNotEmpty)
                    Text(
                        t('พิมพ์ซ้ำ: ${_reprints.map((i) => '${i.title(false)} ${i.docNo}').join(', ')}',
                            'Reprint: ${_reprints.map((i) => '${i.title(true)} ${i.docNo}').join(', ')}'),
                        style: const TextStyle(fontSize: 12, color: ImKit.red)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _reason,
                    maxLength: 500,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: t('เหตุผลการพิมพ์ซ้ำ *', 'Reprint reason *'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
                if (jobs.isNotEmpty) ...[
                  _groupTitle(t('งานพิมพ์', 'Print jobs')),
                  for (var i = 0; i < jobs.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text('${i + 1}. ${en ? jobs[i].labelEn : jobs[i].labelTh} · ${jobs[i].items.length} ${t('รายการ', 'items')}',
                            style: const TextStyle(fontSize: 13)),
                        if (jobs[i].target != null)
                          PrintTargetSelector(
                            value: jobs[i].target!,
                            isEnglish: en,
                            onChanged: (v) => setState(() => _targets[jobs[i].key] = v),
                          ),
                      ]),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                        t('ในหน้าต่างพิมพ์ให้ตั้งขนาดเป็น "ขนาดจริง / 100%" (ห้ามย่อให้พอดีหน้า)',
                            'In the print dialog set scale to "Actual size / 100%" (not "Fit to page")'),
                        style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
                  ),
                ],
                if (hasPreviewOnly)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                        t('รายการร่าง/รออนุมัติ/ยกเลิก ดูตัวอย่างได้อย่างเดียว ไม่รวมในการพิมพ์',
                            'Draft/pending/void items are preview only and are not printed'),
                        style: const TextStyle(fontSize: 12, color: ImKit.amber)),
                  ),
              ]),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Row(children: [
              Expanded(
                child: Text(
                    t('เลือก ${_selected.length} รายการ · พิมพ์จริง ${printable.length} · ${jobs.length} งานพิมพ์',
                        '${_selected.length} selected · ${printable.length} to print · ${jobs.length} jobs'),
                    style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
              ),
              TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(t('ปิด', 'Close'))),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                onPressed: _busy || _selected.isEmpty ? null : _preview,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: Text(t('ดูตัวอย่าง', 'Preview')),
              ),
              const SizedBox(width: 6),
              ElevatedButton.icon(
                onPressed: canPrint ? _print : null,
                icon: _busy && _forms.isNotEmpty
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.print, size: 18),
                label: Text(t('พิมพ์', 'Print')),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
