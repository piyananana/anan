// lib/im/screens/im_print_form_print_screen.dart — หน้าจอพิมพ์แบบฟอร์ม (ใช้ร่วมทุกแหล่งข้อมูล) แบบ B (IM ส่วนที่ 5, 2026-12-03)
// ลงทะเบียนเป็นเมนูแยกต่อแหล่งข้อมูล (เช่น ImPrintSalesInvoiceScreen = ใบส่งสินค้า/ใบกำกับภาษี) เพื่อคุมสิทธิ์ตามเมนู
// ซ้าย = เงื่อนไข (ฟอร์ม ประเภทเอกสาร ช่วงวันที่/เลขที่) + รายการเอกสาร (ป้ายยังไม่พิมพ์ / พิมพ์ x ครั้ง / รอตั้งหนี้ / ร่าง) ติ๊กได้หลายใบ
// ขวา = ตัวเลขสรุป + สำเนาที่พิมพ์ + แท็บตัวอย่างพิมพ์ของใบที่คลิก / ประวัติการพิมพ์ของใบนั้น
// พิมพ์ซ้ำต้องใส่เหตุผล (บันทึกในประวัติ) · ดูตัวอย่างไม่นับครั้ง · เอกสารภายในพิมพ์ร่างได้ (ลายน้ำ "ร่าง" ไม่นับครั้ง)
// ค้นเจอเกิน 2,000 ใบ แสดง 2,000 ใบแรกพร้อมแจ้งให้แคบเงื่อนไข
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../utils/date_utils.dart';
import '../../widgets/zoomable_pdf_preview.dart';
import '../models/im_print_form.dart';
import '../services/im_print_form_service.dart';
import '../utils/im_print_form_pdf.dart';
import '../widgets/im_master_kit.dart';
import '../widgets/im_print_form_runner.dart';

class ImPrintFormPrintScreen extends StatefulWidget {
  final String dataSource;
  const ImPrintFormPrintScreen({super.key, required this.dataSource});

  @override
  State<ImPrintFormPrintScreen> createState() => _ImPrintFormPrintScreenState();
}

class _ImPrintFormPrintScreenState extends State<ImPrintFormPrintScreen> with ImMasterKit {
  final _svc = ImPrintFormService();

  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  bool _loading = true;
  bool _searching = false;
  bool _busy = false;
  PrintDataSource? _source;
  List<PrintForm> _forms = [];
  PrintForm? _form; // ฟอร์มเต็ม (รวมสำเนา/รูป)
  List<PrintDocType> _docTypes = [];
  final Set<int> _docTypeIds = {};
  final _docNoFrom = TextEditingController();
  final _docNoTo = TextEditingController();
  DateTime? _dateFrom;
  DateTime? _dateTo;
  bool _includeDraft = false;
  final Set<int> _copyNos = {};

  List<PrintDocRow> _rows = [];
  bool _truncated = false;
  int _limit = 2000;
  final Set<String> _selected = {};
  bool _searched = false;
  String _filter = 'all'; // all / new / printed / pending / draft

  // ใบที่คลิกดู (ตัวอย่าง + ประวัติ)
  String? _focusKey;
  int _tab = 0; // 0 = ตัวอย่าง, 1 = ประวัติการพิมพ์
  PrintData? _focusData;
  List<PrintLogEntry> _focusLog = [];
  bool _focusLoading = false;
  int _focusVersion = 0;

  String t(String th, String en) => _isEnglish ? en : th;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _dateFrom = DateTime(now.year, now.month, 1);
    _dateTo = DateTime(now.year, now.month, now.day);
    _init();
  }

  @override
  void dispose() {
    _docNoFrom.dispose();
    _docNoTo.dispose();
    super.dispose();
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: error ? Colors.red : Colors.green));
  }

  Future<void> _init() async {
    try {
      final sources = await _svc.fetchSources();
      final src = sources.where((s) => s.key == widget.dataSource).firstOrNull;
      if (src == null) throw Exception('ไม่พบแหล่งข้อมูล ${widget.dataSource}');
      final forms = await _svc.fetchForms(dataSource: src.key, activeOnly: true);
      final types = await _svc.fetchDocTypes(src.key);
      if (!mounted) return;
      setState(() {
        _source = src;
        _forms = forms;
        _docTypes = types;
        _docTypeIds.addAll(types.map((d) => d.id));
      });
      final def = forms.where((f) => f.isDefault).firstOrNull ?? forms.firstOrNull;
      if (def != null) await _selectForm(def.id!);
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _selectForm(int id) async {
    try {
      final f = await _svc.fetchForm(id);
      if (!mounted) return;
      setState(() {
        _form = f;
        _copyNos
          ..clear()
          ..addAll([for (var i = 1; i <= f.copies.length; i++) i]);
      });
      // บางแหล่งข้อมูลแสดงเอกสารตามฟอร์ม (ใบรับเงินมัดจำ มี VAT / ไม่มี VAT) — ค้นหาใหม่เมื่อเปลี่ยนฟอร์ม
      if (_searched) {
        await _search();
      } else {
        _loadFocus();
      }
    } catch (e) {
      _snack('$e', error: true);
    }
  }

  Future<void> _search() async {
    final src = _source;
    if (src == null) return;
    if (_docTypeIds.isEmpty) {
      _snack(t('กรุณาเลือกประเภทเอกสาร', 'Please select a document type'), error: true);
      return;
    }
    setState(() => _searching = true);
    try {
      final res = await _svc.fetchDocs(
        src.key,
        docIds: _docTypeIds.toList(),
        docNoFrom: _docNoFrom.text.trim(),
        docNoTo: _docNoTo.text.trim(),
        dateFrom: _dateFrom == null ? null : formatLocalDate(_dateFrom!),
        dateTo: _dateTo == null ? null : formatLocalDate(_dateTo!),
        includeDraft: src.allowDraft && _includeDraft,
        formId: _form?.id,
      );
      if (!mounted) return;
      setState(() {
        _rows = res.docs;
        _truncated = res.truncated;
        _limit = res.limit;
        _searched = true;
        // ค่าเริ่มต้นเลือกทุกใบที่ยังไม่เคยพิมพ์ (ไม่รวมร่าง)
        _selected
          ..clear()
          ..addAll(res.docs.where((r) => r.printCount == 0 && !r.isDraft).map((r) => r.key));
        if (_focusKey != null && !res.docs.any((r) => r.key == _focusKey)) {
          _focusKey = null;
          _focusData = null;
          _focusLog = [];
        }
      });
      _loadFocus();
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  // ตัวอย่าง + ประวัติของใบที่คลิก (ไม่นับครั้ง)
  Future<void> _loadFocus() async {
    final key = _focusKey;
    final f = _form;
    final src = _source;
    if (key == null || f == null || src == null) return;
    setState(() => _focusLoading = true);
    try {
      final parts = key.split(':');
      final data = await _svc.fetchPrintData(src.key, [key], formId: f.id);
      final log = await _svc.fetchPrintLog(parts[0], int.parse(parts[1]));
      if (!mounted || _focusKey != key) return;
      setState(() {
        _focusData = data;
        _focusLog = log;
        _focusVersion++;
      });
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _focusLoading = false);
    }
  }

  void _focus(PrintDocRow r) {
    if (_focusKey == r.key) return;
    setState(() {
      _focusKey = r.key;
      _focusData = null;
      _focusLog = [];
    });
    _loadFocus();
  }

  List<PrintDocRow> get _visible => _rows.where((r) => switch (_filter) {
        'new' => r.printCount == 0 && !r.isDraft,
        'printed' => r.printCount > 0,
        'pending' => _isPending(r),
        'draft' => r.isDraft,
        _ => true,
      }).toList();

  bool _isPending(PrintDocRow r) => r.status == 'Delivered' || r.status == 'Received';

  List<PrintDocRow> get _selectedRows => _rows.where((r) => _selected.contains(r.key)).toList();
  List<int> get _copies => _copyNos.toList()..sort();

  bool _canPrint() {
    final f = _form;
    if (f == null) {
      _snack(t('กรุณาเลือกแบบฟอร์ม', 'Please select a form'), error: true);
      return false;
    }
    if (_selected.isEmpty) {
      _snack(t('กรุณาเลือกเอกสาร', 'Please select documents'), error: true);
      return false;
    }
    if (!f.isPreprinted && _copyNos.isEmpty) {
      _snack(t('กรุณาเลือกสำเนาที่จะพิมพ์', 'Please select copies to print'), error: true);
      return false;
    }
    return true;
  }

  Future<void> _preview() async {
    if (!_canPrint()) return;
    final f = _form!;
    setState(() => _busy = true);
    try {
      final data = await _svc.fetchPrintData(_source!.key, _selectedRows.map((r) => r.key).toList(), formId: f.id);
      final user = await printFormUserName();
      if (!mounted) return;
      showPrintFormPdf(
        context,
        t('ดูตัวอย่าง (${data.docs.length} เอกสาร) — ยังไม่นับเป็นการพิมพ์', 'Preview (${data.docs.length} documents) — not counted as printed'),
        f,
        (_) => PrintFormPdf.build(form: f, source: _source!, data: data, printedBy: user, copyNos: f.isPreprinted ? null : _copies),
        allowPrinting: false,
      );
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // พิมพ์ทดสอบตำแหน่ง: ข้อมูลตัวอย่าง + กรอบแดงของทุกชิ้นงาน — พิมพ์ลงกระดาษเปล่าแล้ววางทาบฟอร์มจริง
  void _testPrint() {
    final f = _form;
    if (f == null) {
      _snack(t('กรุณาเลือกแบบฟอร์ม', 'Please select a form'), error: true);
      return;
    }
    final data = PrintData(company: const {}, docs: [samplePrintDoc(_source!, _isEnglish, lineCount: 50)]);
    showPrintFormPdf(
      context,
      t('พิมพ์ทดสอบตำแหน่ง (ข้อมูลตัวอย่าง + กรอบชิ้นงาน)', 'Alignment test (sample data + element boxes)'),
      f,
      (_) => PrintFormPdf.build(form: f, source: _source!, data: data, printedBy: '', copyNos: f.isPreprinted ? null : _copies.take(1).toList(), guide: true),
      allowPrinting: true,
    );
  }

  Future<void> _print() async {
    if (!_canPrint()) return;
    final f = _form!;
    // ร่าง/รออนุมัติ ดูตัวอย่างได้อย่างเดียว ไม่รวมในการพิมพ์จริง (D3 2026-12-30)
    final rows = _selectedRows.where((r) => !r.isDraft).toList();
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('เอกสารร่าง/รออนุมัติดูตัวอย่างได้อย่างเดียว พิมพ์จริงได้หลังอนุมัติหรือโพสต์',
              'Drafts / pending documents are preview only; print after approval or posting')),
          backgroundColor: Colors.red));
      return;
    }
    final c = await confirmPrintForm(
      context,
      form: f,
      docCount: rows.length,
      copyNos: _copies,
      reprintDocNos: rows.where((r) => r.printCount > 0 && !r.isDraft).map((r) => r.docNo).toList(),
      draftCount: _selectedRows.where((r) => r.isDraft).length,
    );
    if (c == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final ok = await runPrintForm(context, source: _source!, form: f, keys: rows.map((r) => r.key).toList(), copyNos: _copies, confirm: c);
      if (ok) await _search();
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDate(bool from) async {
    final d = await showDatePicker(
      context: context,
      initialDate: (from ? _dateFrom : _dateTo) ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => from ? _dateFrom = d : _dateTo = d);
  }

  String _dmy(String ymd) => formatPrintDate(ymd, 'dmy_be');
  String _money(PrintDocRow r) => formatPrintNumber(r.totalAmount, 'money', '') + (r.isBaseCurrency ? '' : ' ${r.currencyCode}');

  @override
  Widget build(BuildContext context) {
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    return ImMasterShell(
      isEnglish: _isEnglish,
      initialListWidth: 360,
      barActions: [
        IconButton(
          tooltip: t('ค้นหาใหม่', 'Refresh'),
          icon: const Icon(Icons.refresh),
          onPressed: _searching ? null : _search,
        ),
      ],
      list: _buildList(),
      detail: _buildDetail(),
    );
  }

  // ── ซ้าย: เงื่อนไข + รายการเอกสาร ──────────────────────────────────────────
  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        border: const OutlineInputBorder(),
      );

  Widget _buildList() {
    final src = _source;
    final f = _form;
    final visible = _visible;
    final allSel = visible.isNotEmpty && visible.every((r) => _selected.contains(r.key));
    final nNew = _rows.where((r) => r.printCount == 0 && !r.isDraft).length;
    final nPrinted = _rows.where((r) => r.printCount > 0).length;
    final nPending = _rows.where(_isPending).length;
    final nDraft = _rows.where((r) => r.isDraft).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Flexible(
        flex: 0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.5),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DropdownButtonFormField<int>(
                value: _forms.any((x) => x.id == f?.id) ? f?.id : null,
                isExpanded: true,
                decoration: _dec(t('แบบฟอร์ม', 'Form')),
                items: [
                  for (final x in _forms)
                    DropdownMenuItem(
                      value: x.id,
                      child: Text('${x.code}  ${x.name(_isEnglish)}${x.isDefault ? ' *' : ''}', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) _selectForm(v);
                },
              ),
              if (_forms.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(t('ยังไม่มีแบบฟอร์มที่ใช้งานของแหล่งข้อมูลนี้ — สร้างที่หน้าจอออกแบบฟอร์ม', 'No active form for this data source — create one in the form designer'),
                      style: const TextStyle(fontSize: 12, color: ImKit.red)),
                ),
              const SizedBox(height: 8),
              Text(t('ประเภทเอกสาร', 'Document types'), style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
              const SizedBox(height: 4),
              if (_docTypes.isEmpty)
                Text(t('ไม่มีสิทธิ์ประเภทเอกสาร', 'No permitted document types'), style: const TextStyle(fontSize: 12, color: ImKit.red)),
              Wrap(spacing: 4, runSpacing: 4, children: [
                for (final d in _docTypes)
                  Tooltip(
                    message: d.name(_isEnglish),
                    child: ImMasterFilterChip(
                      label: d.module == 'IM' ? d.docCode : '${d.module}: ${d.docCode}',
                      on: _docTypeIds.contains(d.id),
                      onTap: () => setState(() => _docTypeIds.contains(d.id) ? _docTypeIds.remove(d.id) : _docTypeIds.add(d.id)),
                    ),
                  ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: _dateBox(t('วันที่จาก', 'Date from'), _dateFrom, () => _pickDate(true), () => setState(() => _dateFrom = null))),
                const SizedBox(width: 6),
                Expanded(child: _dateBox(t('ถึง', 'To'), _dateTo, () => _pickDate(false), () => setState(() => _dateTo = null))),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: TextField(controller: _docNoFrom, style: const TextStyle(fontSize: 13), decoration: _dec(t('เลขที่จาก', 'Doc no. from')))),
                const SizedBox(width: 6),
                Expanded(child: TextField(controller: _docNoTo, style: const TextStyle(fontSize: 13), decoration: _dec(t('ถึง', 'To')))),
              ]),
              if (src?.allowDraft == true)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(t('รวมเอกสารร่าง/รออนุมัติ (ดูตัวอย่างได้อย่างเดียว)', 'Include drafts / pending (preview only)'),
                      style: const TextStyle(fontSize: 12.5)),
                  value: _includeDraft,
                  onChanged: (v) => setState(() => _includeDraft = v == true),
                ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: _searching ? null : _search,
                style: ElevatedButton.styleFrom(backgroundColor: kInk, foregroundColor: Colors.white),
                icon: _searching
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.search, size: 18),
                label: Text(t('ค้นหาเอกสาร', 'Find documents')),
              ),
            ]),
          ),
        ),
      ),
      if (_searched) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            ImMasterFilterChip(label: '${t('ทั้งหมด', 'All')} ${_rows.length}', on: _filter == 'all', onTap: () => setState(() => _filter = 'all')),
            ImMasterFilterChip(label: '${t('ยังไม่พิมพ์', 'Not printed')} $nNew', on: _filter == 'new', onTap: () => setState(() => _filter = 'new')),
            ImMasterFilterChip(label: '${t('พิมพ์แล้ว', 'Printed')} $nPrinted', on: _filter == 'printed', onTap: () => setState(() => _filter = 'printed')),
            if (nPending > 0)
              ImMasterFilterChip(label: '${t('รอตั้งหนี้', 'Not billed')} $nPending', on: _filter == 'pending', onTap: () => setState(() => _filter = 'pending')),
            if (nDraft > 0)
              ImMasterFilterChip(label: '${t('ร่าง', 'Draft')} $nDraft', on: _filter == 'draft', onTap: () => setState(() => _filter = 'draft')),
          ]),
        ),
        if (_truncated)
          Container(
            margin: const EdgeInsets.fromLTRB(10, 2, 10, 4),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: ImKit.goldSoft, borderRadius: BorderRadius.circular(6)),
            child: Text(
                t('พบเกิน ${NumberFormat('#,##0').format(_limit)} ใบ แสดงเฉพาะ ${NumberFormat('#,##0').format(_limit)} ใบแรก — กรุณาแคบช่วงวันที่หรือเลขที่',
                    'More than ${NumberFormat('#,##0').format(_limit)} documents found; only the first ${NumberFormat('#,##0').format(_limit)} are shown — narrow the date or number range'),
                style: const TextStyle(fontSize: 12, color: ImKit.amber)),
          ),
        Row(children: [
          const SizedBox(width: 4),
          Checkbox(
            value: allSel,
            onChanged: visible.isEmpty
                ? null
                : (v) => setState(() {
                      for (final r in visible) {
                        v == true ? _selected.add(r.key) : _selected.remove(r.key);
                      }
                    }),
          ),
          Expanded(
            child: Text(t('เลือก ${_selected.length} จาก ${_rows.length} ใบ', 'Selected ${_selected.length} of ${_rows.length}'),
                style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
          ),
        ]),
      ],
      Expanded(
        child: !_searched
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(t('กำหนดเงื่อนไขแล้วกดค้นหาเอกสาร', 'Set the filters and press Find'),
                      textAlign: TextAlign.center, style: const TextStyle(color: ImKit.ink3, fontSize: 12.5)),
                ),
              )
            : visible.isEmpty
                ? Center(child: Text(t('ไม่พบเอกสาร', 'No documents'), style: const TextStyle(color: ImKit.ink3, fontSize: 12.5)))
                : ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (_, i) => _docCard(visible[i]),
                  ),
      ),
    ]);
  }

  Widget _dateBox(String label, DateTime? d, VoidCallback onTap, VoidCallback onClear) => InkWell(
        onTap: onTap,
        child: InputDecorator(
          decoration: _dec(label).copyWith(
            suffixIcon: d == null
                ? const Icon(Icons.calendar_today, size: 16)
                : IconButton(icon: const Icon(Icons.clear, size: 16), onPressed: onClear, visualDensity: VisualDensity.compact),
          ),
          child: Text(d == null ? '' : formatPrintDate(formatLocalDate(d), 'dmy_be'), style: const TextStyle(fontSize: 13)),
        ),
      );

  Widget _statusChip(PrintDocRow r) {
    if (r.isDraft) return ImKit.chip(t(r.status == 'Pending' ? 'รออนุมัติ' : 'ร่าง', r.status == 'Pending' ? 'Pending' : 'Draft'), ImKit.goldSoft, ImKit.amber);
    if (r.printCount > 0) return ImKit.chip(t('พิมพ์ ${r.printCount} ครั้ง', 'Printed ${r.printCount}x'), ImKit.blueSoft, ImKit.blue);
    return ImKit.chip(t('ยังไม่พิมพ์', 'Not printed'), ImKit.okSoft, ImKit.ok);
  }

  Widget _docCard(PrintDocRow r) {
    final sel = _selected.contains(r.key);
    final focus = _focusKey == r.key;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _focus(r),
          child: Container(
            padding: const EdgeInsets.fromLTRB(2, 4, 10, 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: focus ? ImKit.gold : Colors.transparent, width: focus ? 1.5 : 1),
              boxShadow: focus ? [BoxShadow(color: ImKit.gold.withOpacity(0.25), spreadRadius: 2)] : null,
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Checkbox(
                value: sel,
                visualDensity: VisualDensity.compact,
                onChanged: (v) => setState(() => v == true ? _selected.add(r.key) : _selected.remove(r.key)),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Text(r.docNo, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk, fontFeatures: const [FontFeature.tabularFigures()])),
                      ),
                      if (_isPending(r)) ...[ImKit.chip(t('รอตั้งหนี้', 'Not billed'), ImKit.purSoft, ImKit.pur), const SizedBox(width: 4)],
                      _statusChip(r),
                    ]),
                    const SizedBox(height: 2),
                    Text('${r.customerCode}  ${r.partyName(_isEnglish)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                    const SizedBox(height: 2),
                    Text('${r.docCode} · ${_dmy(r.docDate)} · ${_money(r)}', maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ── ขวา: สรุป + สำเนา + ตัวอย่าง / ประวัติ ─────────────────────────────────
  Widget _buildDetail() {
    final f = _form;
    final sel = _selectedRows;
    final reprints = sel.where((r) => r.printCount > 0 && !r.isDraft).length;
    final drafts = sel.where((r) => r.isDraft).length;
    final nNew = _rows.where((r) => r.printCount == 0 && !r.isDraft).length;
    final copies = f == null ? 0 : (f.isPreprinted ? 1 : _copyNos.length);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      kHeaderBar(
        title: t('เลือก ${sel.length} ใบ', 'Selected ${sel.length}'),
        badges: [
          if (f != null)
            ImKit.chip(f.isPreprinted ? t('ดอทเมทริกซ์ ชุดเดียว', 'Dot matrix, one set') : t('เลเซอร์ $copies สำเนา · ${sel.length * copies} แผ่น+', 'Laser $copies copies · ${sel.length * copies}+ sheets'),
                Colors.white, kInk),
        ],
        busy: _busy,
        acts: [
          DocBarAction.secondary(t('ทดสอบตำแหน่ง', 'Alignment test'), _busy ? null : _testPrint, kInk),
          DocBarAction.secondary(t('ดูตัวอย่าง', 'Preview'), _busy ? null : _preview, kInk),
          DocBarAction(t('พิมพ์ ${sel.length} ใบ', 'Print ${sel.length}'), _busy || sel.isEmpty ? null : _print,
              fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true),
        ],
      ),
      Expanded(
        child: ColoredBox(
          color: ImKit.pageBg,
          child: ListView(padding: const EdgeInsets.all(14), children: [
            kKpis([
              ImKpi(t('เลือกพิมพ์', 'Selected'), '${sel.length}', t('จาก ${_rows.length} ใบในช่วง', 'of ${_rows.length} in range')),
              ImKpi(t('ยังไม่เคยพิมพ์', 'Never printed'), '$nNew', t('กดเพื่อกรอง', 'Tap to filter'), onTap: () => setState(() => _filter = 'new')),
              ImKpi(t('พิมพ์ซ้ำในที่เลือก', 'Reprints selected'), '$reprints', t('ต้องใส่เหตุผลเมื่อพิมพ์ซ้ำ', 'Reason required'), warn: reprints > 0),
              if (drafts > 0)
                ImKpi(t('ร่างในที่เลือก', 'Drafts selected'), '$drafts', t('ดูตัวอย่างได้ ไม่รวมในการพิมพ์', 'Preview only, not printed'))
              else
                ImKpi(t('สำเนาที่พิมพ์', 'Copies'), '$copies',
                    f == null ? '' : (f.isPreprinted ? t('ฟอร์มพิมพ์ทับ', 'Pre-printed') : _copies.map((n) => f.copies[n - 1].name(_isEnglish)).join(', '))),
            ]),
            if (f != null && !f.isPreprinted) ...[
              const SizedBox(height: 12),
              kCard(
                title: t('สำเนาที่พิมพ์', 'Copies to print'),
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  for (var i = 1; i <= f.copies.length; i++)
                    FilterChip(
                      label: Text(f.copies[i - 1].name(_isEnglish)),
                      selected: _copyNos.contains(i),
                      onSelected: (v) => setState(() => v ? _copyNos.add(i) : _copyNos.remove(i)),
                    ),
                ]),
              ),
            ],
            const SizedBox(height: 12),
            _focusPanel(),
          ]),
        ),
      ),
    ]);
  }

  Widget _focusPanel() {
    final row = _rows.where((r) => r.key == _focusKey).firstOrNull;
    final f = _form;
    Widget tabBtn(int i, String label) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ImMasterFilterChip(label: label, on: _tab == i, onTap: () => setState(() => _tab = i)),
        );
    return kCard(
      title: row == null ? t('ตัวอย่าง / ประวัติการพิมพ์', 'Preview / print history') : '${row.docNo}  ${row.partyName(_isEnglish)}',
      count: row == null ? null : (row.printCount == 0 ? t('ยังไม่เคยพิมพ์', 'never printed') : t('พิมพ์แล้ว ${row.printCount} ครั้ง', 'printed ${row.printCount}x')),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        tabBtn(0, t('ตัวอย่าง', 'Preview')),
        tabBtn(1, '${t('ประวัติการพิมพ์', 'Print history')}${_focusLog.isEmpty ? '' : ' ${_focusLog.length}'}'),
      ]),
      padding: EdgeInsets.zero,
      child: row == null
          ? Padding(
              padding: const EdgeInsets.all(24),
              child: Text(t('คลิกเอกสารในรายการซ้ายเพื่อดูตัวอย่างและประวัติการพิมพ์', 'Click a document on the left to see its preview and print history'),
                  style: const TextStyle(color: ImKit.ink3, fontSize: 12.5)),
            )
          : _focusLoading && _focusData == null
              ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
              : _tab == 0
                  ? (f == null || _focusData == null
                      ? Padding(padding: const EdgeInsets.all(24), child: Text(t('ยังไม่ได้เลือกแบบฟอร์ม', 'No form selected')))
                      : SizedBox(
                          height: 640,
                          child: FutureBuilder<String>(
                            future: printFormUserName(),
                            builder: (_, snap) => ZoomablePdfPreview(
                              documentVersion: _focusVersion,
                              printKey: 'print_form_${f.id}',
                              defaultDotMatrixPaper: 'DOC',
                              initialPageFormat: printFormPageFormat(f),
                              build: (_) => PrintFormPdf.build(form: f, source: _source!, data: _focusData!, printedBy: snap.data ?? '',
                                  copyNos: f.isPreprinted ? null : _copies),
                              allowPrinting: false,
                              allowSharing: false,
                            ),
                          ),
                        ))
                  : _historyTable(),
    );
  }

  Widget _historyTable() {
    final fmt = DateFormat('dd/MM/yyyy HH:mm');
    String dt(DateTime? d) => d == null ? '' : fmt.format(DateTime(d.year + (_isEnglish ? 0 : 543), d.month, d.day, d.hour, d.minute));
    return kTable(
      [
        KCol(t('ครั้งที่', 'No.'), 1, num: true),
        KCol(t('วันเวลา', 'Date/time'), 3),
        KCol(t('ผู้พิมพ์', 'Printed by'), 2),
        KCol(t('ฟอร์ม', 'Form'), 3),
        KCol(t('สำเนา', 'Copies'), 3),
        KCol(t('เหตุผลพิมพ์ซ้ำ', 'Reprint reason'), 4),
      ],
      [
        for (final l in _focusLog)
          [
            kCell('${l.printNo}', mono: true),
            kCell(dt(l.printedAt), mono: true),
            kCell(l.printedBy),
            kCell(l.formName),
            kCell(l.copies),
            Tooltip(message: l.reason, child: kCell(l.reason)),
          ],
      ],
      minWidth: 720,
      empty: t('ยังไม่เคยพิมพ์ (ดูตัวอย่างและพิมพ์ร่างไม่บันทึกประวัติ)', 'Never printed (previews and draft prints are not logged)'),
    );
  }
}
