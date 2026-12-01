// lib/gl/screens/gl_financial_report_builder_screen.dart — สร้างแบบงบการเงินอื่นๆ แบบ IM design B (user 2026-12-01, project_gl_rest_screens_mock)
//   ซ้าย = การ์ดงบ + ค้นหา/กรอง (ใช้งาน/ปิดใช้/มีปัญหา); ขวา = ตัวเลขสรุป (บรรทัด/คอลัมน์/บัญชีไม่อยู่ในงบ/นับซ้ำ/สูตรผิด)
//   + แท็บ บรรทัด/คอลัมน์/ตั้งค่างบ/ตัวอย่างงบ; แก้บรรทัดในแผงด้านขวาของตาราง (ไม่เด้ง dialog) พร้อมตัวอย่างยอดของบรรทัด
//   คอลัมน์ของรายงาน/คอลัมน์เฉพาะบรรทัด/การแทนค่าเฉพาะช่องยังใช้ dialog เดิม; คัดลอกเป็นงบใหม่ = ส่งออก+นำเข้า JSON
import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_app_l10n.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../cd/models/cd_branch.dart';
import '../../cd/services/cd_branch_service.dart';
import '../models/gl_account.dart';
import '../models/gl_dimension.dart';
import '../services/gl_account_service.dart';
import '../services/gl_financial_report_builder_service.dart';
import '../services/gl_dimension_service.dart';
import '../services/gl_financial_report_service.dart';
import '../services/gl_period_service.dart';
import '../models/gl_period.dart';
import '../widgets/gl_fin_report_table_view.dart';
import '../widgets/gl_fin_report_drill_dialog.dart';
import '../../utils/file_download.dart';
import '../widgets/gl_dimension_picker_field.dart';

class FinancialReportBuilderScreen extends StatefulWidget {
  const FinancialReportBuilderScreen({super.key});

  @override
  State<FinancialReportBuilderScreen> createState() => _FinancialReportBuilderScreenState();
}

class _FinancialReportBuilderScreenState extends State<FinancialReportBuilderScreen> with ImMasterKit {
  final FinancialReportBuilderService _service = FinancialReportBuilderService();
  final AccountService _accountService = AccountService();
  final GlDimensionService _dimService = GlDimensionService();
  final FinancialReportService _reportService = FinancialReportService();
  final PeriodService _periodService = PeriodService();

  List<Account> _accounts = [];
  List<GlDimensionType> _dimTypes = [];
  Map<String, List<GlDimensionValue>> _dimValues = {};
  List<Map<String, dynamic>> _reports = [];
  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _reportCols = []; // คอลัมน์ระดับรายงาน (gl_fin_report_col)
  List<Branch> _branches = [];
  Map<String, dynamic>? _selectedReport;
  bool _isLoadingReports = false;
  bool _isLoadingRows = false;

  // ตัวอย่างงบ (เรียก engine จริงด้วยงวดที่เลือก) — รีเฟรชทุกครั้งที่บันทึกบรรทัด/คอลัมน์
  List<FiscalYear> _previewYears = [];
  List<PostingPeriod> _previewPeriods = [];
  FiscalYear? _previewYear;
  PostingPeriod? _previewPeriod;
  Map<String, dynamic>? _previewData;
  String? _previewError;
  bool _previewLoading = false;
  int _previewSeq = 0; // กันผลของการเรียกเก่าทับผลใหม่

  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => false;

  // หน้าจอแบบใหม่ (2026-12-01)
  final _searchCtrl = TextEditingController();
  String _search = '';
  String _filter = 'all'; // all / active / inactive / problem
  int _tab = 0; // 0 บรรทัด, 1 คอลัมน์, 2 ตั้งค่างบ, 3 ตัวอย่างงบ
  _RowDraft? _draft; // บรรทัดที่เปิดในแผงแก้ไข
  bool _savingRow = false;
  List<String>? _unmapped; // บัญชีลงรายการที่ไม่อยู่ในบรรทัดใด
  List<String>? _multi; // บัญชีที่อยู่หลายบรรทัด (นับซ้ำ)
  bool _canCreate = true;
  bool _canEdit = true;
  bool _canDelete = true;

  @override
  void initState() {
    super.initState();
    _loadReports();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _draft?.dispose();
    super.dispose();
  }

  Future<void> _loadReports() async {
    final isEnglish = _isEnglish;
    setState(() => _isLoadingReports = true);
    try {
      final results = await Future.wait([
        _service.fetchReports(),
        _accountService.fetchRows(),
        _dimService.fetchActiveTypes(),
        // backend ไม่มี /cd_branch/active — โหลดทั้งหมดแล้วกรอง active ตอนแสดง dropdown
        // โหลดสาขาล้มเหลวไม่ควรทำให้ทั้งหน้าจอใช้งานไม่ได้
        BranchService().fetchRows().catchError((_) => <Branch>[]),
      ]);
      final accounts = (results[1] as List<Account>)
        ..sort((a, b) => a.accountCode.compareTo(b.accountCode));
      final types = results[2] as List<GlDimensionType>;
      // โหลด dimension values ทุก type
      final valResults = await Future.wait(
        types.map((t) => _dimService.fetchValuesByType(t.typeCode)),
      );
      setState(() {
        _reports   = results[0] as List<Map<String, dynamic>>;
        _accounts  = accounts;
        _dimTypes  = types;
        _branches  = (results[3] as List<Branch>)
          ..sort((a, b) => a.branchCode.compareTo(b.branchCode));
        for (int i = 0; i < types.length; i++) {
          _dimValues[types[i].typeCode] = valResults[i];
        }
      });
    } catch (e) {
      _showError(isEnglish ? 'Failed to load reports: $e' : 'โหลดรายการล้มเหลว: $e');
    } finally {
      setState(() => _isLoadingReports = false);
    }
  }

  Future<void> _loadRows(int reportId) async {
    final isEnglish = _isEnglish;
    setState(() => _isLoadingRows = true);
    try {
      final results = await Future.wait([
        _service.fetchRows(reportId),
        _service.fetchReportCols(reportId),
      ]);
      setState(() {
        _rows = results[0];
        _reportCols = results[1];
      });
    } catch (e) {
      _showError(isEnglish ? 'Failed to load rows: $e' : 'โหลดบรรทัดล้มเหลว: $e');
    } finally {
      setState(() => _isLoadingRows = false);
    }
    // ตัวอย่างงบ (ใช้กับสูตรผิด/ตัวอย่างยอดของบรรทัด/แท็บตัวอย่าง) + ตรวจผังบัญชี คำนวณทุกครั้งที่โหลดบรรทัด
    _refreshPreview();
    _loadMappingStats(reportId);
  }

  // ===== PREVIEW =====
  /// ปี/งวดของตัวอย่างงบ — โหลดครั้งแรกที่เปิดงบ (ปีปัจจุบัน งวดของวันนี้)
  Future<void> _ensurePreviewPeriod() async {
    if (_previewYears.isEmpty) {
      try {
        final years = (await _periodService.fetchFiscalYears())
          ..sort((a, b) => b.yearStartDate.compareTo(a.yearStartDate));
        // ปีปัจจุบันถ้ามี ไม่งั้นปีล่าสุด
        final now = DateTime.now();
        final current = years.where((y) => !now.isBefore(y.yearStartDate) && !now.isAfter(y.yearEndDate)).firstOrNull;
        setState(() => _previewYears = years);
        final year = current ?? years.firstOrNull;
        if (year != null) await _selectPreviewYear(year, refresh: false);
      } catch (e) {
        setState(() => _previewError = '$e');
      }
    }
  }

  Future<void> _selectPreviewYear(FiscalYear year, {bool refresh = true}) async {
    final periods = (await _periodService.fetchPostingPeriodsByFiscalYearId(year.id))
      ..sort((a, b) => a.periodNumber.compareTo(b.periodNumber));
    final now = DateTime.now();
    setState(() {
      _previewYear = year;
      _previewPeriods = periods;
      // งวดของวันนี้ถ้าอยู่ในปีนี้ ไม่งั้นงวดสุดท้าย
      _previewPeriod = periods.where((p) => !now.isBefore(p.periodStartDate) && !now.isAfter(p.periodEndDate)).firstOrNull
          ?? periods.lastOrNull;
    });
    if (refresh) _refreshPreview();
  }

  Future<void> _refreshPreview() async {
    if (_selectedReport == null || _previewPeriod == null) return;
    final seq = ++_previewSeq;
    setState(() => _previewLoading = true);
    try {
      final data = await _reportService.generateReport(
        _selectedReport!['id'], _previewPeriod!.id, isEnglish: _isEnglish, preview: true);
      if (!mounted || seq != _previewSeq) return;
      setState(() { _previewData = data; _previewError = null; });
    } catch (e) {
      if (!mounted || seq != _previewSeq) return;
      setState(() { _previewData = null; _previewError = '$e'; });
    } finally {
      if (mounted && seq == _previewSeq) setState(() => _previewLoading = false);
    }
  }

  /// ตัวแปรในข้อความ — แทนด้วยค่าจริงแบบเดียวกับหน้าดูงบ (ชื่อบริษัท/ผู้พิมพ์/งวด ฯลฯ มาจาก engine)
  /// ตัวอย่างแสดงหน้าเดียว จึงแทน $pageNumber / $pageCount ด้วย 1
  String _previewText(String text) {
    if (!text.contains(r'$')) return text;
    return finReportApplyVariables(
        text
            .replaceAll(r'$reportName', _previewData?['report_name']?.toString() ?? '')
            .replaceAll(r'$printDate', DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now()))
            .replaceAll(r'$pageNumber', '1')
            .replaceAll(r'$pageCount', '1'),
        _previewData);
  }

  /// ปุ่มท้ายช่องข้อความ — เลือกตัวแปร ($periodEndDate ฯลฯ) แล้วแทรกที่ตำแหน่งเคอร์เซอร์
  Widget _varsButton(BuildContext ctx, TextEditingController ctrl, {bool columnHeader = false}) {
    final isEnglish = _isEnglish;
    return IconButton(
      icon: const Icon(Icons.data_object, size: 18),
      tooltip: isEnglish ? 'Insert variable' : 'แทรกตัวแปร',
      onPressed: () async {
        final vars = finReportVariableHelp().where((v) => columnHeader || !v.$1.startsWith(r'$col')).toList();
        final picked = await showDialog<String>(
          context: ctx,
          builder: (dctx) => SimpleDialog(
            title: Text(isEnglish ? 'Insert variable' : 'แทรกตัวแปร'),
            children: vars.map((v) => SimpleDialogOption(
              onPressed: () => Navigator.pop(dctx, v.$1.split(' ').first),
              child: Row(children: [
                SizedBox(width: 190, child: Text(v.$1, style: const TextStyle(fontFamily: 'monospace', fontSize: 13))),
                Expanded(child: Text(isEnglish ? v.$3 : v.$2, style: const TextStyle(fontSize: 13))),
              ]),
            )).toList(),
          ),
        );
        if (picked == null) return;
        final text = ctrl.text;
        final sel = ctrl.selection;
        final start = sel.isValid ? sel.start : text.length;
        final end = sel.isValid ? sel.end : text.length;
        ctrl.value = TextEditingValue(
          text: text.replaceRange(start, end, picked),
          selection: TextSelection.collapsed(offset: start + picked.length),
        );
      },
    );
  }

  Widget _buildPreviewPanel() {
    final isEnglish = _isEnglish;
    final errors = (_previewData?['formula_errors'] as List?) ?? const [];
    return Container(
      decoration: BoxDecoration(border: Border(left: BorderSide(color: Colors.grey.shade400))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: Colors.blueGrey.shade50,
            padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
            child: Row(children: [
              Text(isEnglish ? 'Preview' : 'ตัวอย่างงบ', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButton<int>(
                  isExpanded: true,
                  isDense: true,
                  value: _previewYear?.id,
                  hint: Text(isEnglish ? 'Year' : 'ปี'),
                  items: _previewYears.map((y) => DropdownMenuItem(value: y.id, child: Text(y.fyCode, style: const TextStyle(fontSize: 13)))).toList(),
                  onChanged: (id) => _selectPreviewYear(_previewYears.firstWhere((y) => y.id == id)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: DropdownButton<int>(
                  isExpanded: true,
                  isDense: true,
                  value: _previewPeriod?.id,
                  hint: Text(isEnglish ? 'Period' : 'งวด'),
                  items: _previewPeriods.map((p) => DropdownMenuItem(value: p.id, child: Text(p.periodName, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (id) {
                    setState(() => _previewPeriod = _previewPeriods.firstWhere((p) => p.id == id));
                    _refreshPreview();
                  },
                ),
              ),
              IconButton(
                icon: _previewLoading
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh, size: 18),
                tooltip: isEnglish ? 'Refresh' : 'รีเฟรช',
                onPressed: _previewLoading ? null : _refreshPreview,
              ),
            ]),
          ),
          if (errors.isNotEmpty)
            Container(
              color: Colors.red.shade50,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                (isEnglish ? '${errors.length} formula error(s): ' : 'สูตรผิด ${errors.length} ช่อง: ') +
                    errors.take(3).map((e) => '(${e['row_code'] ?? 'R${e['row_seq_no']}'}, C${e['column_seq_no']}) ${e['code']}').join('  '),
                style: TextStyle(fontSize: 12, color: Colors.red.shade900),
              ),
            ),
          Expanded(
            child: _previewError != null
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_previewError!, style: const TextStyle(color: Colors.red)),
                  )
                : _previewData == null
                    ? Center(child: Text(
                        _previewPeriod == null ? (isEnglish ? 'Select a period' : 'เลือกงวด') : '',
                        style: const TextStyle(color: Colors.grey)))
                    : FinReportTableView(
                        reportData: _previewData!,
                        resolveText: _previewText,
                        padding: const EdgeInsets.all(8),
                        fontScale: 0.9,
                        drillTooltip: isEnglish ? 'Click to see accounts' : 'คลิกเพื่อดูรายบัญชี',
                        pageBreakLabel: isEnglish ? 'New page' : 'ขึ้นหน้าใหม่',
                        onDrill: (row, cell) {
                          final reportId = _selectedReport?['id'];
                          final period = _previewPeriod;
                          if (reportId == null || period == null || row['row_id'] == null) return;
                          showFinReportDrillDialog(
                            context,
                            rowId: row['row_id'],
                            colSeqNo: cell['seq_no'],
                            accountCode: row['account_code'] as String?,
                            isEnglish: _isEnglish,
                            fetch: (drill) => _reportService.generateReport(
                                reportId, period.id, isEnglish: _isEnglish, preview: true, drill: drill),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red),
    );
  }

  void _showSuccess(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.green[700]),
    );
  }

  // ===== REPORT DIALOG =====
  void _showReportDialog([Map<String, dynamic>? report]) {
    final isEnglish = context.read<LanguageProvider>().isEnglish;
    final l = AppL10n(isEnglish);
    final isEdit = report != null;
    final codeCtrl = TextEditingController(text: report?['report_code'] ?? '');
    final nameCtrl = TextEditingController(text: report?['report_name_thai'] ?? '');
    final nameEnCtrl = TextEditingController(text: report?['report_name_eng'] ?? '');
    bool isActive = report?['is_active'] ?? true;
    bool parenthesis = report?['parenthesis_for_minus'] ?? true;
    String orientation = report?['page_orientation'] ?? 'PORTRAIT';
    int amountUnit = report?['amount_unit'] ?? 1;
    int decimalPlaces = report?['decimal_places'] ?? 2;
    final marginTopCtrl = TextEditingController(text: (report?['margin_top'] ?? 30).toString());
    final marginRightCtrl = TextEditingController(text: (report?['margin_right'] ?? 30).toString());
    final marginBottomCtrl = TextEditingController(text: (report?['margin_bottom'] ?? 30).toString());
    final marginLeftCtrl = TextEditingController(text: (report?['margin_left'] ?? 30).toString());

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isEdit
              ? (isEnglish ? 'Edit Financial Report' : 'แก้ไขงบการเงิน')
              : (isEnglish ? 'Add New Financial Report' : 'เพิ่มงบการเงินใหม่')),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              // เว้นด้านบนให้ป้ายชื่อช่อง (floating label) ของช่องแรกไม่ถูกตัดตอนคลิก
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: codeCtrl,
                    decoration: InputDecoration(labelText: isEnglish ? 'Code (report_code)' : 'รหัส (report_code)', border: const OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(labelText: isEnglish ? 'Report Name (Thai)' : 'ชื่องบการเงิน (ภาษาไทย)', border: const OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameEnCtrl,
                    decoration: InputDecoration(labelText: isEnglish ? 'Report Name (English)' : 'ชื่องบการเงิน (ภาษาอังกฤษ)', border: const OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: orientation,
                    decoration: InputDecoration(labelText: isEnglish ? 'Page Orientation' : 'การวางแนวหน้ากระดาษ', border: const OutlineInputBorder()),
                    items: [
                      DropdownMenuItem(value: 'PORTRAIT', child: Text(isEnglish ? 'PORTRAIT' : 'PORTRAIT (แนวตั้ง)')),
                      DropdownMenuItem(value: 'LANDSCAPE', child: Text(isEnglish ? 'LANDSCAPE' : 'LANDSCAPE (แนวนอน)')),
                    ],
                    onChanged: (v) => setDialogState(() => orientation = v!),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      flex: 3,
                      child: DropdownButtonFormField<int>(
                        isExpanded: true,
                        value: amountUnit,
                        decoration: InputDecoration(labelText: isEnglish ? 'Amount unit' : 'หน่วยจำนวนเงิน', border: const OutlineInputBorder()),
                        items: [
                          DropdownMenuItem(value: 1, child: Text(isEnglish ? 'Baht' : 'บาท')),
                          DropdownMenuItem(value: 1000, child: Text(isEnglish ? 'Thousand Baht' : 'พันบาท')),
                          DropdownMenuItem(value: 1000000, child: Text(isEnglish ? 'Million Baht' : 'ล้านบาท')),
                        ],
                        onChanged: (v) => setDialogState(() {
                          amountUnit = v!;
                          // พันบาท/ล้านบาท ปกติแสดงไม่มีทศนิยม
                          decimalPlaces = v == 1 ? 2 : 0;
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<int>(
                        isExpanded: true,
                        value: decimalPlaces,
                        decoration: InputDecoration(labelText: isEnglish ? 'Decimals' : 'ทศนิยม', border: const OutlineInputBorder()),
                        items: [for (int d = 0; d <= 4; d++) DropdownMenuItem(value: d, child: Text('$d'))],
                        onChanged: (v) => setDialogState(() => decimalPlaces = v!),
                      ),
                    ),
                  ]),
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 4),
                    child: Text(
                      isEnglish
                          ? r'Balances are divided by the unit before formulas run. Show the unit in a header row with $amountUnit'
                          : r'ยอดบัญชีหารด้วยหน่วยก่อนคำนวณสูตร — แสดงหน่วยในบรรทัดหัวงบด้วยตัวแปร $amountUnit',
                      style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: marginTopCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Margin Top', border: OutlineInputBorder()))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: marginRightCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Right', border: OutlineInputBorder()))),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: marginBottomCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Margin Bottom', border: OutlineInputBorder()))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: marginLeftCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Left', border: OutlineInputBorder()))),
                  ]),
                  const SizedBox(height: 4),
                  SwitchListTile(
                    title: Text(isEnglish ? 'Active (is_active)' : 'ใช้งาน (is_active)'),
                    value: isActive,
                    onChanged: (v) => setDialogState(() => isActive = v),
                    dense: true,
                  ),
                  SwitchListTile(
                    title: Text(isEnglish ? 'Show negative values in parentheses' : 'แสดงค่าติดลบในวงเล็บ'),
                    value: parenthesis,
                    onChanged: (v) => setDialogState(() => parenthesis = v),
                    dense: true,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.cancel)),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.deepOrange[900], foregroundColor: Colors.white),
              onPressed: () async {
                final data = {
                  'report_code': codeCtrl.text.trim(),
                  'report_name_thai': nameCtrl.text.trim(),
                  'report_name_eng': nameEnCtrl.text.trim(),
                  'is_active': isActive,
                  'parenthesis_for_minus': parenthesis,
                  'page_orientation': orientation,
                  'amount_unit': amountUnit,
                  'decimal_places': decimalPlaces,
                  'margin_top': int.tryParse(marginTopCtrl.text) ?? 30,
                  'margin_right': int.tryParse(marginRightCtrl.text) ?? 30,
                  'margin_bottom': int.tryParse(marginBottomCtrl.text) ?? 30,
                  'margin_left': int.tryParse(marginLeftCtrl.text) ?? 30,
                };
                try {
                  if (isEdit) {
                    final updated = await _service.updateReport(report['id'], data);
                    if (_selectedReport?['id'] == report['id']) {
                      setState(() => _selectedReport = updated);
                    }
                  } else {
                    await _service.createReport(data);
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _loadReports();
                  _showSuccess(isEdit
                      ? (isEnglish ? 'Updated successfully' : 'แก้ไขเรียบร้อย')
                      : (isEnglish ? 'Added successfully' : 'เพิ่มเรียบร้อย'));
                } catch (e) {
                  _showError(isEnglish ? 'An error occurred: $e' : 'เกิดข้อผิดพลาด: $e');
                }
              },
              child: Text(isEdit ? l.save : l.add),
            ),
          ],
        ),
      ),
    );
  }

  // ===== EXPORT / IMPORT / TEMPLATES =====
  Future<void> _exportReport(Map<String, dynamic> report) async {
    final isEnglish = _isEnglish;
    try {
      final data = await _service.exportReport(report['id']);
      final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
      final savedPath = await downloadFile(bytes, '${report['report_code']}.json');
      _showSuccess(isEnglish
          ? 'Exported ${report['report_code']}.json${savedPath != null ? ' to $savedPath' : ''}'
          : 'ส่งออก ${report['report_code']}.json แล้ว${savedPath != null ? ' ที่ $savedPath' : ''}');
    } catch (e) {
      _showError(isEnglish ? 'Export failed: $e' : 'ส่งออกไม่สำเร็จ: $e');
    }
  }

  Future<void> _importFromFile() async {
    final isEnglish = _isEnglish;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    final bytes = picked?.files.firstOrNull?.bytes;
    if (bytes == null) return;
    Map<String, dynamic> data;
    try {
      data = Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)));
    } catch (_) {
      _showError(isEnglish ? 'The file is not valid JSON' : 'ไฟล์ไม่ใช่ JSON ที่ถูกต้อง');
      return;
    }
    if (data['format'] != 'anan.gl_fin_report') {
      _showError(isEnglish ? 'This is not an ANAN financial report file' : 'ไฟล์นี้ไม่ใช่แบบงบการเงินของ ANAN');
      return;
    }
    final rep = Map<String, dynamic>.from(data['report'] ?? const {});
    _showImportDialog(
      title: isEnglish ? 'Import Report from File' : 'นำเข้าแบบงบจากไฟล์',
      data: data,
      code: rep['report_code'] ?? '',
      nameThai: rep['report_name_thai'] ?? '',
      nameEng: rep['report_name_eng'] ?? '',
    );
  }

  Future<void> _showTemplatePicker() async {
    final isEnglish = _isEnglish;
    final l = AppL10n(isEnglish);
    List<Map<String, dynamic>> templates;
    try {
      templates = await _service.fetchTemplates();
    } catch (e) {
      _showError(isEnglish ? 'Failed to load templates: $e' : 'โหลดแม่แบบไม่สำเร็จ: $e');
      return;
    }
    if (!mounted) return;
    String tr(Map t, String key) {
      final String en = t['${key}_eng'] ?? '';
      return isEnglish && en.isNotEmpty ? en : (t['${key}_thai'] ?? en);
    }

    final chosen = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEnglish ? 'Create from Template' : 'สร้างงบจากแม่แบบ'),
        content: SizedBox(
          width: 520,
          child: templates.isEmpty
              ? Text(isEnglish ? 'No templates available' : 'ไม่มีแม่แบบ')
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: templates.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final t = templates[i];
                    return ListTile(
                      leading: Icon(Icons.article_outlined, color: Colors.deepOrange[900]),
                      title: Text(tr(t, 'name'), style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('${tr(t, 'description')}\n'
                          '${isEnglish ? 'Rows' : 'จำนวนบรรทัด'}: ${t['row_count']}'),
                      isThreeLine: true,
                      onTap: () => Navigator.pop(ctx, t),
                    );
                  },
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.cancel))],
      ),
    );
    if (chosen == null) return;
    _showImportDialog(
      title: '${isEnglish ? 'Create from Template' : 'สร้างงบจากแม่แบบ'}: ${tr(chosen, 'name')}',
      templateId: chosen['id'],
      code: chosen['report_code'] ?? '',
      nameThai: (chosen['name_thai'] ?? '').toString().replaceAll(RegExp(r'\s*\(.*\)$'), ''),
      nameEng: (chosen['name_eng'] ?? '').toString().replaceAll(RegExp(r'\s*\(.*\)$'), ''),
    );
  }

  /// ตั้งรหัส/ชื่องบใหม่ก่อนสร้าง (รหัสงบต้องไม่ซ้ำ)
  void _showImportDialog({
    required String title,
    Map<String, dynamic>? data,
    String? templateId,
    required String code,
    required String nameThai,
    required String nameEng,
  }) {
    final isEnglish = _isEnglish;
    final l = AppL10n(isEnglish);
    final codeCtrl = TextEditingController(text: code);
    final nameThCtrl = TextEditingController(text: nameThai);
    final nameEnCtrl = TextEditingController(text: nameEng);
    bool busy = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: codeCtrl, decoration: InputDecoration(labelText: isEnglish ? 'New report code' : 'รหัสงบใหม่', border: const OutlineInputBorder())),
              const SizedBox(height: 10),
              TextField(controller: nameThCtrl, decoration: InputDecoration(labelText: isEnglish ? 'Report Name (Thai)' : 'ชื่องบการเงิน (ภาษาไทย)', border: const OutlineInputBorder())),
              const SizedBox(height: 10),
              TextField(controller: nameEnCtrl, decoration: InputDecoration(labelText: isEnglish ? 'Report Name (English)' : 'ชื่องบการเงิน (ภาษาอังกฤษ)', border: const OutlineInputBorder())),
            ]),
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: Text(l.cancel)),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.deepOrange[900], foregroundColor: Colors.white),
              onPressed: busy
                  ? null
                  : () async {
                      if (codeCtrl.text.trim().isEmpty) {
                        _showError(isEnglish ? 'Please enter a report code' : 'กรุณาระบุรหัสงบ');
                        return;
                      }
                      setDlgState(() => busy = true);
                      try {
                        final result = await _service.importReport(
                          data: data,
                          templateId: templateId,
                          reportCode: codeCtrl.text.trim(),
                          reportNameThai: nameThCtrl.text.trim(),
                          reportNameEng: nameEnCtrl.text.trim(),
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _afterImport(result);
                      } on FinReportValidationException catch (e) {
                        setDlgState(() => busy = false);
                        _showError(switch (e.code) {
                          'DUPLICATE_CODE' => isEnglish ? 'This report code already exists' : 'รหัสงบนี้มีอยู่แล้ว',
                          'INVALID_FILE' => isEnglish ? 'The file content is invalid: ${e.message}' : 'ข้อมูลในไฟล์ไม่ถูกต้อง: ${e.message}',
                          _ => e.localized(isEnglish),
                        });
                      } catch (e) {
                        setDlgState(() => busy = false);
                        _showError(isEnglish ? 'Import failed: $e' : 'นำเข้าไม่สำเร็จ: $e');
                      }
                    },
              child: Text(isEnglish ? 'Create' : 'สร้างงบ'),
            ),
          ],
        ),
      ),
    );
  }

  /// เปิดงบที่สร้างใหม่ แล้วแจ้งสิ่งที่ต้องทำต่อ (บรรทัดที่ยังไม่เลือกบัญชี, รหัสที่ไม่มีในฐานนี้)
  Future<void> _afterImport(Map<String, dynamic> result) async {
    final isEnglish = _isEnglish;
    final report = Map<String, dynamic>.from(result['report']);
    await _loadReports();
    await _selectReport(report);
    final warnings = (result['warnings'] as List?) ?? const [];
    final emptyRows = (result['empty_account_rows'] as List?) ?? const [];
    if (warnings.isEmpty && emptyRows.isEmpty) {
      _showSuccess(isEnglish ? 'Report ${report['report_code']} created' : 'สร้างงบ ${report['report_code']} แล้ว');
      return;
    }
    if (!mounted) return;
    String warningText(Map w) {
      final what = switch (w['code']) {
        'BRANCH_NOT_FOUND' => isEnglish ? 'branch' : 'สาขา',
        'DIM_NOT_FOUND' => isEnglish ? 'dimension' : 'มิติ',
        _ => isEnglish ? 'header account' : 'หัวบัญชี',
      };
      return '${w['where']}: ${isEnglish ? 'no $what' : 'ไม่มี$what'} ${w['value']} ${isEnglish ? 'in this database (left empty)' : 'ในฐานข้อมูลนี้ (เว้นว่างไว้)'}';
    }

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEnglish ? 'Report ${report['report_code']} created — next steps' : 'สร้างงบ ${report['report_code']} แล้ว — สิ่งที่ต้องทำต่อ'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              if (emptyRows.isNotEmpty) ...[
                Text(isEnglish
                    ? '${emptyRows.length} rows have no accounts yet — edit each row, or use "Check Chart Mapping" to see which accounts are not in the report:'
                    : 'มี ${emptyRows.length} บรรทัดที่ยังไม่ได้เลือกบัญชี — แก้ไขทีละบรรทัด หรือกด "ตรวจผังบัญชี" เพื่อดูว่าบัญชีใดยังไม่อยู่ในงบ:'),
                const SizedBox(height: 4),
                Text(emptyRows.join(', '), style: TextStyle(fontSize: 12, color: Colors.grey[700])),
                const SizedBox(height: 12),
              ],
              ...warnings.map((w) => Text('• ${warningText(w as Map)}', style: TextStyle(fontSize: 13, color: Colors.orange[900]))),
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppL10n(isEnglish).close))],
      ),
    );
  }

  // ===== ROW DIALOG =====
  /// [headersOnly] = เลือกหัวบัญชี (ใช้เฉพาะเงื่อนไข "ทั้งกลุ่มใต้หัวบัญชี") — ปกติแสดงเฉพาะบัญชีลงรายการได้
  Future<Account?> _pickAccountInDialog(BuildContext ctx, Account? current, {bool headersOnly = false}) async {
    final isEnglish = context.read<LanguageProvider>().isEnglish;
    final l = AppL10n(isEnglish);
    final searchCtrl = TextEditingController();
    final postable = _accounts.where((a) => a.isActive && a.isNormalAccount != headersOnly).toList();
    List<Account> filtered = List.from(postable);
    Account? picked;

    await showDialog(
      context: ctx,
      builder: (ctx2) => StatefulBuilder(builder: (ctx2, setDlgState) {
        void doFilter(String q) {
          setDlgState(() {
            if (q.isEmpty) {
              filtered = List.from(postable);
            } else {
              final lq = q.toLowerCase();
              filtered = postable
                  .where((a) =>
                      a.accountCode.toLowerCase().contains(lq) ||
                      a.accountNameThai.toLowerCase().contains(lq) ||
                      a.accountNameEng.toLowerCase().contains(lq))
                  .toList();
            }
          });
        }

        return AlertDialog(
          title: Text(headersOnly
              ? (isEnglish ? 'Select Header Account' : 'เลือกหัวบัญชี')
              : (isEnglish ? 'Select Account Code' : 'เลือกรหัสบัญชี')),
          content: SizedBox(
            width: 520,
            height: 420,
            child: Column(
              children: [
                TextField(
                  controller: searchCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: isEnglish ? 'Search code / name' : 'ค้นหา รหัส / ชื่อบัญชี',
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onChanged: doFilter,
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(child: Text(isEnglish ? 'No accounts found' : 'ไม่พบบัญชี'))
                      : ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (_, i) {
                            final a = filtered[i];
                            final isSelected = current?.id == a.id;
                            return ListTile(
                              dense: true,
                              selected: isSelected,
                              selectedTileColor: Colors.deepOrange.shade50,
                              leading: isSelected
                                  ? Icon(Icons.check_circle,
                                      color: Colors.deepOrange[900], size: 18)
                                  : const SizedBox(width: 18),
                              title: Row(
                                children: [
                                  SizedBox(
                                    width: 90,
                                    child: Text(
                                      a.accountCode,
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: Colors.deepOrange[900]),
                                    ),
                                  ),
                                  Expanded(child: Text(isEnglish && a.accountNameEng.isNotEmpty
                                      ? a.accountNameEng
                                      : a.accountNameThai)),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.grey.shade200,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      accountTypeLabel(a.accountType, isEnglish),
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.grey),
                                    ),
                                  ),
                                ],
                              ),
                              onTap: () {
                                picked = a;
                                Navigator.of(ctx2).pop();
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx2).pop(),
              child: Text(l.close),
            ),
          ],
        );
      }),
    );
    searchCtrl.dispose();
    return picked;
  }

  // ===== ROW HELPERS (row_kind / ชื่อบรรทัด / เส้น) =====
  String _rowKindLabel(String kind, bool isEnglish) {
    switch (kind) {
      case 'HEADING':
        return isEnglish ? 'HEADING (label only)' : 'HEADING (หัวข้อ ไม่มียอด)';
      case 'TOTAL':
        return isEnglish ? 'TOTAL (sum of rows added into it)' : 'TOTAL (รวมบรรทัดที่เลือกรวมเข้ามา)';
      case 'FORMULA':
        return isEnglish ? 'FORMULA (calculated from other rows)' : 'FORMULA (คำนวณจากบรรทัดอื่น)';
      case 'BLANK':
        return isEnglish ? 'BLANK (empty line)' : 'BLANK (บรรทัดว่าง)';
      default:
        return isEnglish ? 'ACCOUNTS (balance of an account range)' : 'ACCOUNTS (ยอดจากช่วงบัญชี)';
    }
  }

  String _rowLabelOf(Map<String, dynamic> r, bool isEnglish) {
    final String th = r['label_thai'] ?? '';
    final String en = r['label_eng'] ?? '';
    return isEnglish && en.isNotEmpty ? en : (th.isNotEmpty ? th : en);
  }

  Widget _lineStyleDropdown(String label, String value, bool isEnglish, ValueChanged<String> onChanged) {
    return DropdownButtonFormField<String>(
      isExpanded: true,
      value: value,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      items: [
        DropdownMenuItem(value: 'NONE', child: Text(isEnglish ? 'None' : 'ไม่มี')),
        DropdownMenuItem(value: 'SINGLE', child: Text(isEnglish ? 'Single line' : 'เส้นเดี่ยว')),
        DropdownMenuItem(value: 'DOUBLE', child: Text(isEnglish ? 'Double line' : 'เส้นคู่')),
      ],
      onChanged: (v) => onChanged(v!),
    );
  }

  // ===== ACCOUNT SELECTIONS (gl_fin_report_row_acct) =====
  static const _acctSelTypes = ['RANGE', 'UNDER_HEADER', 'ACCOUNT_TYPE'];

  String _acctSelTypeLabel(String type, bool isEnglish) {
    switch (type) {
      case 'UNDER_HEADER':
        return isEnglish ? 'Accounts under header' : 'ทั้งกลุ่มใต้หัวบัญชี';
      case 'ACCOUNT_TYPE':
        return isEnglish ? 'Account type' : 'ประเภทบัญชี';
      default:
        return isEnglish ? 'Account range' : 'ช่วงบัญชี';
    }
  }

  String _accountDisplay(String? code, bool isEnglish) {
    if (code == null || code.isEmpty) return '';
    final a = _accounts.where((x) => x.accountCode == code).firstOrNull;
    if (a == null) return code;
    return '$code — ${isEnglish && a.accountNameEng.isNotEmpty ? a.accountNameEng : a.accountNameThai}';
  }

  /// สรุปเงื่อนไขสั้นๆ เช่น "4100..4199", "ใต้ 41", "ยกเว้น 4102..4102"
  String _acctSelSummary(Map<String, dynamic> s, bool isEnglish) {
    final prefix = s['is_exclude'] == true ? (isEnglish ? 'except ' : 'ยกเว้น ') : '';
    switch (s['sel_type']) {
      case 'UNDER_HEADER':
        return '$prefix${isEnglish ? 'under' : 'ใต้'} ${s['header_account_code']}';
      case 'ACCOUNT_TYPE':
        return '$prefix${accountTypeLabel(s['account_type'] ?? '', isEnglish)}';
      default:
        return '$prefix${s['account_from']}..${s['account_to']}';
    }
  }

  /// เงื่อนไขของบรรทัด — บรรทัดเก่าที่ยังไม่มีในตารางใหม่ ใช้ช่วงเดิม account_from/account_to
  List<Map<String, dynamic>> _rowAcctSels(Map<String, dynamic>? row) {
    final list = [for (final a in (row?['accounts'] as List? ?? const [])) Map<String, dynamic>.from(a)];
    final String from = row?['account_from'] ?? '';
    final String to = row?['account_to'] ?? '';
    if (list.isEmpty && from.isNotEmpty && to.isNotEmpty) {
      list.add({'sel_type': 'RANGE', 'is_exclude': false, 'account_from': from, 'account_to': to});
    }
    return list;
  }

  /// บัญชีลงรายการที่ตรงเงื่อนไข (ตรรกะเดียวกับ backend utils/finReportAccounts.js)
  Set<String> _resolveAcctCodes(List<Map<String, dynamic>> sels) {
    final childrenOf = <int, List<Account>>{};
    for (final a in _accounts) {
      if (a.parentId != null) childrenOf.putIfAbsent(a.parentId!, () => []).add(a);
    }
    Set<String> match(Map<String, dynamic> s) {
      switch (s['sel_type']) {
        case 'UNDER_HEADER':
          final root = _accounts.where((a) => a.accountCode == s['header_account_code']).firstOrNull;
          final out = <String>{};
          final stack = [if (root != null) root];
          final seen = <int>{};
          while (stack.isNotEmpty) {
            final a = stack.removeLast();
            if (!seen.add(a.id)) continue;
            out.add(a.accountCode);
            stack.addAll(childrenOf[a.id] ?? const []);
          }
          return out;
        case 'ACCOUNT_TYPE':
          return _accounts.where((a) => a.accountType == s['account_type']).map((a) => a.accountCode).toSet();
        default:
          final String from = s['account_from'] ?? '';
          final String to = s['account_to'] ?? '';
          if (from.isEmpty || to.isEmpty) return {};
          // account_to รวมบัญชีลูกที่ขึ้นต้นด้วยรหัสนั้นด้วย
          return _accounts
              .where((a) => a.accountCode.compareTo(from) >= 0 &&
                  (a.accountCode.compareTo(to) <= 0 || a.accountCode.startsWith(to)))
              .map((a) => a.accountCode)
              .toSet();
      }
    }

    final out = <String>{
      for (final s in sels.where((s) => s['is_exclude'] != true)) ...match(s),
    };
    for (final s in sels.where((s) => s['is_exclude'] == true)) {
      out.removeAll(match(s));
    }
    final posting = _accounts.where((a) => a.isNormalAccount).map((a) => a.accountCode).toSet();
    return out.intersection(posting);
  }

  Widget _acctPickField(BuildContext ctx, {
    required String label,
    required String? code,
    required bool isEnglish,
    required ValueChanged<String?> onChanged,
    bool headersOnly = false,
  }) {
    final hasCode = code != null && code.isNotEmpty;
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      ),
      child: Row(children: [
        Expanded(
          child: Text(
            hasCode ? _accountDisplay(code, isEnglish) : (isEnglish ? '— Select —' : '— เลือก —'),
            style: TextStyle(fontSize: 13, fontWeight: hasCode ? FontWeight.bold : FontWeight.normal, color: hasCode ? null : Colors.grey),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        IconButton(
          icon: Icon(Icons.search, color: Colors.deepOrange[900], size: 18),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
          onPressed: () async {
            final current = _accounts.where((a) => a.accountCode == code).firstOrNull;
            final picked = await _pickAccountInDialog(ctx, current, headersOnly: headersOnly);
            if (picked != null) onChanged(picked.accountCode);
          },
        ),
      ]),
    );
  }

  Widget _acctSelLine(BuildContext ctx, List<Map<String, dynamic>> sels, int i, bool isEnglish, VoidCallback refresh) {
    final s = sels[i];
    final String type = s['sel_type'] ?? 'RANGE';
    final bool exclude = s['is_exclude'] == true;
    Widget body;
    if (type == 'UNDER_HEADER') {
      body = _acctPickField(ctx,
          label: isEnglish ? 'Header account (includes all accounts under it)' : 'หัวบัญชี (รวมทุกบัญชีที่อยู่ใต้หัวนี้)',
          code: s['header_account_code'],
          isEnglish: isEnglish,
          headersOnly: true,
          onChanged: (c) { s['header_account_code'] = c; refresh(); });
    } else if (type == 'ACCOUNT_TYPE') {
      body = DropdownButtonFormField<String>(
        isExpanded: true,
        isDense: true,
        value: s['account_type'],
        decoration: InputDecoration(
          labelText: _acctSelTypeLabel(type, isEnglish),
          isDense: true,
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        ),
        items: accountTypeOptions.keys
            .map((k) => DropdownMenuItem(value: k, child: Text(accountTypeLabel(k, isEnglish), style: const TextStyle(fontSize: 13))))
            .toList(),
        onChanged: (v) { s['account_type'] = v; refresh(); },
      );
    } else {
      body = Row(children: [
        Expanded(child: _acctPickField(ctx, label: isEnglish ? 'From' : 'ตั้งแต่', code: s['account_from'], isEnglish: isEnglish,
            onChanged: (c) { s['account_from'] = c; if ((s['account_to'] ?? '').isEmpty) s['account_to'] = c; refresh(); })),
        const SizedBox(width: 6),
        Expanded(child: _acctPickField(ctx, label: isEnglish ? 'To' : 'ถึง', code: s['account_to'], isEnglish: isEnglish,
            onChanged: (c) { s['account_to'] = c; refresh(); })),
      ]);
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: exclude ? Colors.red[50] : Colors.green[50],
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: exclude ? Colors.red[200]! : Colors.green[200]!),
      ),
      child: Row(children: [
        Tooltip(
          message: isEnglish ? 'Click to switch include / exclude' : 'คลิกเพื่อสลับ รวม / ยกเว้น',
          child: InkWell(
            onTap: () { s['is_exclude'] = !exclude; refresh(); },
            child: Container(
              width: 56,
              padding: const EdgeInsets.symmetric(vertical: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: exclude ? Colors.red[700] : Colors.green[700],
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                exclude ? (isEnglish ? 'Except' : 'ยกเว้น') : (isEnglish ? 'Include' : 'รวม'),
                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(child: body),
        IconButton(
          icon: const Icon(Icons.close, color: Colors.red, size: 18),
          tooltip: isEnglish ? 'Remove condition' : 'ลบเงื่อนไข',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28),
          onPressed: () { sels.removeAt(i); refresh(); },
        ),
      ]),
    );
  }

  Widget _buildAcctSelEditor(BuildContext ctx, List<Map<String, dynamic>> sels, bool isEnglish, VoidCallback refresh) {
    final matched = _resolveAcctCodes(sels);
    final hasInclude = sels.any((s) => s['is_exclude'] != true);
    return InputDecorator(
      decoration: InputDecoration(
        labelText: isEnglish ? 'Accounts in this row' : 'บัญชีในบรรทัดนี้',
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < sels.length; i++) _acctSelLine(ctx, sels, i, isEnglish, refresh),
          Wrap(spacing: 4, children: [
            for (final t in _acctSelTypes)
              TextButton.icon(
                icon: const Icon(Icons.add, size: 16),
                label: Text(_acctSelTypeLabel(t, isEnglish), style: const TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(foregroundColor: Colors.deepOrange[900], visualDensity: VisualDensity.compact),
                onPressed: () {
                  sels.add({'sel_type': t, 'is_exclude': false, if (t == 'ACCOUNT_TYPE') 'account_type': 'ASSET'});
                  refresh();
                },
              ),
          ]),
          Text(
            !hasInclude
                ? (isEnglish ? 'Add at least one include condition — exclusions are subtracted from it' : 'เพิ่มเงื่อนไข "รวม" อย่างน้อย 1 เงื่อนไข — เงื่อนไข "ยกเว้น" จะหักออกจากบัญชีที่รวมไว้')
                : (isEnglish ? '${matched.length} posting accounts selected' : 'ได้บัญชีลงรายการ ${matched.length} บัญชี'),
            style: TextStyle(fontSize: 12, color: hasInclude && matched.isNotEmpty ? Colors.grey[700] : Colors.red[700]),
          ),
        ],
      ),
    );
  }

  // ===== CHECK CHART MAPPING =====
  /// บัญชีลงรายการที่ไม่อยู่ในบรรทัดใด (ยอดหายจากงบ) และที่อยู่หลายบรรทัด (ยอดนับซ้ำ)
  Future<void> _showAccountMappingDialog() async {
    final isEnglish = context.read<LanguageProvider>().isEnglish;
    final l = AppL10n(isEnglish);
    final reportId = _selectedReport!['id'] as int;
    List<Map<String, dynamic>> mapping;
    try {
      mapping = await _service.fetchAccountMapping(reportId);
    } catch (e) {
      _showError(isEnglish ? 'Check failed: $e' : 'ตรวจไม่สำเร็จ: $e');
      return;
    }
    if (!mounted) return;
    List rowsOf(Map<String, dynamic> a) => a['rows'] as List? ?? const [];
    // เริ่มจากประเภทบัญชีที่รายงานนี้ใช้อยู่ (งบฐานะการเงินไม่ต้องเห็นรายได้/ค่าใช้จ่ายที่ไม่ได้ใส่)
    final usedTypes = mapping.where((a) => rowsOf(a).isNotEmpty).map((a) => a['account_type'] as String).toSet();
    final types = usedTypes.isEmpty ? accountTypeOptions.keys.toSet() : usedTypes;

    String nameOf(Map<String, dynamic> a) {
      final String en = a['account_name_eng'] ?? '';
      return isEnglish && en.isNotEmpty ? en : (a['account_name_thai'] ?? '');
    }

    String rowRef(Map r) {
      final label = _rowLabelOf(Map<String, dynamic>.from(r), isEnglish);
      return '${r['row_code'] ?? 'R${r['row_seq_no']}'}${label.isEmpty ? '' : ' $label'}';
    }

    Widget accountTile(Map<String, dynamic> a, {bool showRows = false}) {
      final rows = rowsOf(a);
      final dimNote = rows.any((r) => r['has_dims'] == true);
      return ListTile(
        dense: true,
        title: Row(children: [
          SizedBox(width: 90, child: Text(a['account_code'], style: TextStyle(fontWeight: FontWeight.bold, color: Colors.deepOrange[900]))),
          Expanded(child: Text(nameOf(a), overflow: TextOverflow.ellipsis)),
          Text(accountTypeLabel(a['account_type'] ?? '', isEnglish), style: const TextStyle(fontSize: 11, color: Colors.grey)),
        ]),
        subtitle: showRows
            ? Text(
                '${rows.map((r) => rowRef(r)).join('  |  ')}'
                '${dimNote ? (isEnglish ? '\n(some rows filter by dimension — may be split on purpose)' : '\n(มีบรรทัดที่กรองมิติ — อาจตั้งใจแยกตามมิติ)') : ''}',
                style: TextStyle(fontSize: 12, color: dimNote ? Colors.blueGrey : Colors.red[700]),
              )
            : null,
      );
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDlgState) {
        final shown = mapping.where((a) => types.contains(a['account_type'])).toList();
        final unmapped = shown.where((a) => rowsOf(a).isEmpty).toList();
        final multi = shown.where((a) => rowsOf(a).length > 1).toList();
        Widget list(List<Map<String, dynamic>> items, String emptyText, {bool showRows = false}) => items.isEmpty
            ? Center(child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.check_circle, color: Colors.green[700]),
                const SizedBox(width: 6),
                Text(emptyText),
              ]))
            : ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) => accountTile(items[i], showRows: showRows),
              );
        return AlertDialog(
          title: Text(isEnglish ? 'Check Chart Mapping' : 'ตรวจผังบัญชีกับงบ'),
          content: SizedBox(
            width: 680,
            height: 480,
            child: DefaultTabController(
              length: 2,
              child: Column(children: [
                Wrap(spacing: 6, children: [
                  for (final t in accountTypeOptions.keys)
                    FilterChip(
                      label: Text(accountTypeLabel(t, isEnglish)),
                      selected: types.contains(t),
                      onSelected: (v) => setDlgState(() => v ? types.add(t) : types.remove(t)),
                    ),
                ]),
                TabBar(
                  labelColor: Colors.deepOrange[900],
                  indicatorColor: Colors.deepOrange[900],
                  tabs: [
                    Tab(text: '${isEnglish ? 'Not in any row' : 'ไม่อยู่ในบรรทัดใด'} (${unmapped.length})'),
                    Tab(text: '${isEnglish ? 'In more than one row' : 'อยู่หลายบรรทัด'} (${multi.length})'),
                  ],
                ),
                Expanded(
                  child: TabBarView(children: [
                    list(unmapped, isEnglish ? 'Every account is in the report' : 'ทุกบัญชีอยู่ในงบแล้ว'),
                    list(multi, isEnglish ? 'No account is counted twice' : 'ไม่มีบัญชีที่นับซ้ำ', showRows: true),
                  ]),
                ),
                Text(
                  isEnglish
                      ? 'Active posting accounts only. Balances of accounts not in any row are missing from the report; accounts in several rows are counted more than once.'
                      : 'ตรวจเฉพาะบัญชีลงรายการที่ใช้งาน — บัญชีที่ไม่อยู่ในบรรทัดใด ยอดจะหายจากงบ ส่วนบัญชีที่อยู่หลายบรรทัด ยอดจะถูกนับซ้ำ',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ]),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.close))],
        );
      }),
    );
  }

  // ===== ROW EDITOR (แผงด้านขวาของตารางบรรทัด แทน dialog — user 2026-12-01) =====
  int get _nextRowSeq => _rows.isEmpty
      ? 10
      : (_rows.map((r) => (r['row_seq_no'] as int?) ?? 0).reduce((a, b) => a > b ? a : b) + 10);

  /// เปิดบรรทัดในแผงแก้ไข (row = null → บรรทัดใหม่) — มีการแก้ค้างอยู่ให้ยืนยันก่อน
  Future<void> _openRow(Map<String, dynamic>? row) async {
    if (_draft != null && _draft!.dirty(_dimTypes) && !await confirmDiscardChanges(context, _isEnglish)) return;
    final dimPicks = <int, GlDimensionValue?>{};
    for (final t in _dimTypes) {
      final storedId = row?['dim${t.slotNo}_id'] as int?;
      if (storedId != null) {
        dimPicks[t.slotNo] = (_dimValues[t.typeCode] ?? []).cast<GlDimensionValue?>().firstWhere((v) => v?.id == storedId, orElse: () => null);
      }
    }
    setState(() => _draft = _RowDraft(row, _nextRowSeq, _rowAcctSels(row), dimPicks)..snap(_dimTypes));
  }

  void _closeRow() {
    _draft?.dispose();
    setState(() => _draft = null);
  }

  Future<void> _saveRow() async {
    final d = _draft;
    if (d == null) return;
    final isEnglish = _isEnglish;
    setState(() => _savingRow = true);
    try {
      final data = d.toData(_dimTypes);
      if (!d.isEdit) data['report_id'] = _selectedReport!['id'];
      Map<String, dynamic>? saved;
      if (d.isEdit) {
        await _service.updateRow(d.row!['id'], data);
      } else {
        saved = await _service.createRow(data);
      }
      final keepId = d.isEdit ? d.row!['id'] : saved?['id'];
      await _loadRows(_selectedReport!['id']);
      _showSuccess(d.isEdit ? (isEnglish ? 'Row updated successfully' : 'แก้ไขบรรทัดเรียบร้อย') : (isEnglish ? 'Row added successfully' : 'เพิ่มบรรทัดเรียบร้อย'));
      // เปิดบรรทัดเดิมต่อ (ข้อมูลใหม่จาก server) — บรรทัดใหม่ที่ไม่ทราบ id ปิดแผง
      final again = keepId == null ? null : _rows.where((r) => r['id'] == keepId).firstOrNull;
      _draft?.dispose();
      _draft = null;
      if (again != null) {
        await _openRow(again);
      } else if (mounted) {
        setState(() {});
      }
    } on FinReportValidationException catch (e) {
      _showError(e.localized(isEnglish, forRow: true));
    } catch (e) {
      _showError(isEnglish ? 'An error occurred: $e' : 'เกิดข้อผิดพลาด: $e');
    } finally {
      if (mounted) setState(() => _savingRow = false);
    }
  }

  Future<void> _deleteRow(Map<String, dynamic> row) async {
    final isEnglish = _isEnglish;
    final l = AppL10n(isEnglish);
    final seqNo = row['row_seq_no'] ?? 0;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.confirmDelete),
        content: Text(isEnglish
            ? 'Do you want to delete row $seqNo and all columns in this row?'
            : 'ต้องการลบบรรทัดที่ $seqNo และคอลัมน์ทั้งหมดในบรรทัดนี้?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.delete),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await _service.deleteRow(row['id']);
      if (_draft?.row?['id'] == row['id']) _closeRow();
      await _loadRows(_selectedReport!['id']);
      _showSuccess(isEnglish ? 'Row deleted successfully' : 'ลบบรรทัดเรียบร้อย');
    } on FinReportValidationException catch (e) {
      _showError(e.localized(isEnglish, forRow: true));
    } catch (e) {
      _showError(isEnglish ? 'Delete failed: $e' : 'ลบไม่สำเร็จ: $e');
    }
  }

  /// ช่องกรอกของบรรทัด (ย้ายมาจาก dialog เดิม — ตรรกะเดิมทั้งหมด)
  Widget _rowForm(BuildContext ctx, _RowDraft d, VoidCallback refresh) {
    final isEnglish = _isEnglish;
    final row = d.row;
    final totalRows = _rows.where((r) => r['row_kind'] == 'TOTAL' && r['row_code'] != null && r['id'] != row?['id']).toList();
    final otherRowCodes = _rows.where((r) => r['row_code'] != null && r['id'] != row?['id']).map((r) => r['row_code'] as String).join('  ');
    final hf = d.isHeaderFooter;
    InputDecoration dec(String label, {String? helper, String? hint, Widget? suffix}) => InputDecoration(
        labelText: label, helperText: helper, hintText: hint, helperMaxLines: 3, suffixIcon: suffix, isDense: true, border: const OutlineInputBorder());
    const gap = SizedBox(height: 10);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: d.seqCtrl,
              keyboardType: TextInputType.number,
              decoration: dec(isEnglish ? 'Row sequence (R no.)' : 'ลำดับบรรทัด (เลข R)'),
            ),
          ),
          if (!hf) ...[
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: d.codeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: dec(isEnglish ? 'Row code (used in formulas)' : 'รหัสบรรทัด (ใช้ในสูตร)', hint: 'REV_TOTAL'),
              ),
            ),
          ],
        ]),
        gap,
        DropdownButtonFormField<String>(
          isExpanded: true,
          value: d.rowType,
          decoration: dec(isEnglish ? 'Row type' : 'ประเภทบรรทัด'),
          items: [
            DropdownMenuItem(value: 'HEADER', child: Text(isEnglish ? 'Report heading text' : 'ข้อความหัวงบ')),
            DropdownMenuItem(value: 'BODY', child: Text(isEnglish ? 'Body' : 'เนื้อหา')),
            DropdownMenuItem(value: 'FOOTER', child: Text(isEnglish ? 'Report footer text' : 'ข้อความท้ายงบ')),
          ],
          onChanged: (v) {
            d.rowType = v!;
            refresh();
          },
        ),
        gap,
        if (!hf) ...[
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: d.rowKind,
            decoration: dec(isEnglish ? 'Row kind' : 'ชนิดบรรทัด'),
            items: ['ACCOUNTS', 'HEADING', 'TOTAL', 'FORMULA', 'BLANK'].map((k) => DropdownMenuItem(value: k, child: Text(_rowKindLabel(k, isEnglish)))).toList(),
            onChanged: (v) {
              d.rowKind = v!;
              refresh();
            },
          ),
          gap,
        ],
        if (hf || d.rowKind != 'BLANK') ...[
          TextField(
              controller: d.labelThCtrl,
              decoration: dec(hf ? (isEnglish ? 'Text (Thai)' : 'ข้อความ (ไทย)') : (isEnglish ? 'Row label (Thai)' : 'ชื่อบรรทัด (ไทย)'), suffix: _varsButton(ctx, d.labelThCtrl))),
          gap,
          TextField(
              controller: d.labelEnCtrl,
              decoration: dec(hf ? (isEnglish ? 'Text (English)' : 'ข้อความ (อังกฤษ)') : (isEnglish ? 'Row label (English)' : 'ชื่อบรรทัด (อังกฤษ)'), suffix: _varsButton(ctx, d.labelEnCtrl))),
          gap,
        ],
        if (hf) ...[
          Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 120,
              child: DropdownButtonFormField<int>(
                isExpanded: true,
                value: d.fontSize,
                decoration: dec(isEnglish ? 'Font size' : 'ขนาดตัวอักษร'),
                items: ({8, 9, 10, 11, 12, 14, 16, 18, 20, 24, d.fontSize}.toList()..sort()).map((s) => DropdownMenuItem(value: s, child: Text('$s'))).toList(),
                onChanged: (v) {
                  d.fontSize = v!;
                  refresh();
                },
              ),
            ),
            FilterChip(
              avatar: const Icon(Icons.format_bold, size: 18),
              label: Text(isEnglish ? 'Bold' : 'ตัวหนา'),
              selected: d.isBold,
              onSelected: (v) {
                d.isBold = v;
                refresh();
              },
            ),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 'LEFT', icon: const Icon(Icons.format_align_left, size: 18), tooltip: isEnglish ? 'Left' : 'ชิดซ้าย'),
                ButtonSegment(value: 'CENTER', icon: const Icon(Icons.format_align_center, size: 18), tooltip: isEnglish ? 'Center' : 'กึ่งกลาง'),
                ButtonSegment(value: 'RIGHT', icon: const Icon(Icons.format_align_right, size: 18), tooltip: isEnglish ? 'Right' : 'ชิดขวา'),
              ],
              selected: {d.textAlign},
              onSelectionChanged: (v) {
                d.textAlign = v.first;
                refresh();
              },
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4, bottom: 10),
            child: Text(
              isEnglish
                  ? 'Heading/footer rows print as one full-width line of text — report columns are not used.'
                  : 'บรรทัดหัวงบ/ท้ายงบพิมพ์เป็นข้อความเต็มความกว้างบรรทัดเดียว ไม่ใช้คอลัมน์ของรายงาน',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3),
            ),
          ),
        ],
        if (!hf) ...[
          TextField(controller: d.indentCtrl, keyboardType: TextInputType.number, decoration: dec(isEnglish ? 'Indent' : 'ย่อหน้า')),
          gap,
          if (d.canAddIntoTotal) ...[
            if (totalRows.isEmpty)
              InputDecorator(
                decoration: dec(isEnglish ? 'Add into total row' : 'รวมเข้าบรรทัดยอดรวม'),
                child: Text(
                  isEnglish ? 'No TOTAL rows yet — add a TOTAL row with a row code first' : 'ยังไม่มีบรรทัดยอดรวม — เพิ่มบรรทัดชนิด TOTAL ที่มีรหัสบรรทัดก่อน',
                  style: const TextStyle(fontSize: 12, color: ImKit.ink3),
                ),
              )
            else
              Row(children: [
                SizedBox(
                  width: 120,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: d.parentOp,
                    decoration: dec(isEnglish ? 'Total row' : 'บรรทัดยอดรวม'),
                    items: [
                      DropdownMenuItem(value: 'ADD', child: Text(isEnglish ? 'Add into' : 'รวมเข้า')),
                      DropdownMenuItem(value: 'SUBTRACT', child: Text(isEnglish ? 'Subtract from' : 'หักจาก')),
                    ],
                    onChanged: (v) {
                      d.parentOp = v!;
                      refresh();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    isExpanded: true,
                    value: totalRows.any((r) => r['row_code'] == d.parentCode) ? d.parentCode : null,
                    decoration: dec(d.parentOp == 'SUBTRACT' ? (isEnglish ? 'Subtract from total row' : 'หักจากบรรทัดยอดรวม') : (isEnglish ? 'Add into total row' : 'รวมเข้าบรรทัดยอดรวม')),
                    items: [
                      DropdownMenuItem<String?>(value: null, child: Text(isEnglish ? '— None —' : '— ไม่รวม —')),
                      ...totalRows.map((r) => DropdownMenuItem<String?>(
                            value: r['row_code'],
                            child: Text('${r['row_code']}  ${_rowLabelOf(r, isEnglish)}', overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: (v) {
                      d.parentCode = v;
                      refresh();
                    },
                  ),
                ),
              ]),
            gap,
          ],
        ],
        if (!hf && d.rowKind == 'FORMULA') ...[
          TextField(
            controller: d.rowFormulaCtrl,
            decoration: dec(
              isEnglish ? 'Row formula (every amount column)' : 'สูตรของบรรทัด (คำนวณทุกคอลัมน์ตัวเลข)',
              hint: 'REV_TOTAL - COGS_TOTAL',
              helper: otherRowCodes.isEmpty
                  ? (isEnglish ? 'Give other rows a row code first' : 'ตั้งรหัสให้บรรทัดอื่นก่อน')
                  : '${isEnglish ? 'Rows' : 'บรรทัด'}: $otherRowCodes   ${isEnglish ? 'specific column' : 'ระบุคอลัมน์'}: REV_TOTAL[CUR]   ABS ROUND MIN MAX',
            ),
          ),
          gap,
        ],
        DropdownButtonFormField<String>(
          isExpanded: true,
          value: d.printControl,
          decoration: dec(isEnglish ? 'Print' : 'การแสดงผล'),
          items: [
            DropdownMenuItem(value: 'SHOW', child: Text(isEnglish ? 'Show' : 'แสดง')),
            DropdownMenuItem(value: 'HIDE', child: Text(isEnglish ? 'Hide (helper row for formulas)' : 'ซ่อน (บรรทัดช่วยคำนวณ)')),
          ],
          onChanged: (v) {
            d.printControl = v!;
            refresh();
          },
        ),
        if (!hf && d.rowKind == 'ACCOUNTS') ...[
          gap,
          _buildAcctSelEditor(ctx, d.acctSels, isEnglish, refresh),
          gap,
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: d.expandMode,
            decoration: dec(
              isEnglish ? 'Print accounts as' : 'รูปแบบการพิมพ์บัญชี',
              helper: isEnglish
                  ? 'Accounts with zero in every column are not printed. Formulas/totals still use the row amount.'
                  : 'บัญชีที่ยอดเป็นศูนย์ทุกคอลัมน์จะไม่พิมพ์ สูตร/บรรทัดยอดรวมยังใช้ยอดรวมของบรรทัดนี้',
            ),
            items: [
              DropdownMenuItem(value: 'NONE', child: Text(isEnglish ? 'Row label only (no breakdown)' : 'ใช้ชื่อบรรทัด (ไม่แตกย่อย)')),
              DropdownMenuItem(value: 'DETAIL', child: Text(isEnglish ? 'Break down into accounts' : 'แตกเป็นบัญชีย่อยพร้อมยอด')),
              DropdownMenuItem(value: 'DETAIL_TOTAL', child: Text(isEnglish ? 'Break down + total line' : 'แตกเป็นบัญชีย่อย + บรรทัดรวม')),
            ],
            onChanged: (v) {
              d.expandMode = v!;
              refresh();
            },
          ),
          gap,
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: d.normalSign,
            decoration: dec(isEnglish ? 'Normal sign' : 'เครื่องหมายปกติ'),
            items: [
              DropdownMenuItem(value: 'DEBIT', child: Text(isEnglish ? 'Debit' : 'เดบิต')),
              DropdownMenuItem(value: 'CREDIT', child: Text(isEnglish ? 'Credit' : 'เครดิต')),
            ],
            onChanged: (v) {
              d.normalSign = v!;
              refresh();
            },
          ),
          if (_dimTypes.isNotEmpty) ...[
            gap,
            Text(isEnglish ? 'Filter by dimension (optional)' : 'กรองมิติ (เลือกเฉพาะที่ต้องการ)', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
            const SizedBox(height: 6),
            for (final t in _dimTypes)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: GlDimensionPickerField(
                  dimType: t,
                  values: _dimValues[t.typeCode] ?? [],
                  selected: d.dimPicks[t.slotNo],
                  isDense: false,
                  onSelected: (val) {
                    d.dimPicks[t.slotNo] = val;
                    refresh();
                  },
                ),
              ),
          ],
        ],
        if (!hf && d.rowKind != 'BLANK') ...[
          gap,
          Row(children: [
            Expanded(child: _lineStyleDropdown(isEnglish ? 'Line above amounts' : 'เส้นเหนือยอดเงิน', d.lineAbove, isEnglish, (v) {
              d.lineAbove = v;
              refresh();
            })),
            const SizedBox(width: 8),
            Expanded(child: _lineStyleDropdown(isEnglish ? 'Line below amounts' : 'เส้นใต้ยอดเงิน', d.lineBelow, isEnglish, (v) {
              d.lineBelow = v;
              refresh();
            })),
          ]),
          gap,
          kChecks([
            kCk(isEnglish ? 'Bold row' : 'ตัวหนาทั้งบรรทัด', d.isBold, (v) {
              d.isBold = v;
              refresh();
            }),
            kCk(isEnglish ? 'Hide when all amounts are zero' : 'ไม่พิมพ์ถ้ายอดเป็นศูนย์ทุกคอลัมน์', d.hideIfZero, (v) {
              d.hideIfZero = v;
              refresh();
            }),
          ]),
        ],
        if (!hf) ...[
          const SizedBox(height: 6),
          kChecks([
            kCk(isEnglish ? 'Start a new page before this row (PDF)' : 'ขึ้นหน้าใหม่ก่อนบรรทัดนี้ (PDF)', d.pageBreakBefore, (v) {
              d.pageBreakBefore = v;
              refresh();
            }),
          ]),
        ],
      ],
    );
  }

  // ===== COLUMN DIALOG =====
  void _showColumnDialog(int rowId, [Map<String, dynamic>? col]) {
    final isEnglish = context.read<LanguageProvider>().isEnglish;
    final l = AppL10n(isEnglish);
    final isEdit = col != null;
    final seqCtrl = TextEditingController(text: isEdit ? (col['column_seq_no'] ?? '').toString() : '');
    String colType = col?['column_type'] ?? 'TEXT';
    final descCtrl = TextEditingController(text: col?['description_thai'] ?? '');
    final descEnCtrl = TextEditingController(text: col?['description_eng'] ?? '');
    final dataTypeCtrl = TextEditingController(text: col?['data_type'] ?? '');
    final flexCtrl = TextEditingController(text: (col?['column_flex'] ?? 1).toString());
    final indentCtrl = TextEditingController(text: (col?['indent_level'] ?? 0).toString());
    final fontSizeCtrl = TextEditingController(text: (col?['font_size'] ?? 10).toString());
    String fontWeight = col?['font_weight'] ?? 'NORMAL';
    String textAlign = col?['text_align'] ?? 'LEFT';
    final offsetCtrl = TextEditingController(text: (col?['period_offset'] ?? 0).toString());
    final formulaCtrl = TextEditingController(text: col?['formula_text'] ?? '');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isEdit
              ? (isEnglish ? 'Edit Column' : 'แก้ไขคอลัมน์')
              : (isEnglish ? 'Add New Column' : 'เพิ่มคอลัมน์ใหม่')),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              // เว้นด้านบนให้ป้ายชื่อช่อง (floating label) ของช่องแรกไม่ถูกตัดตอนคลิก
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(children: [
                    Expanded(child: TextField(controller: seqCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: isEnglish ? 'Sequence (column_seq_no)' : 'ลำดับ (column_seq_no)', border: const OutlineInputBorder()))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: flexCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: isEnglish ? 'Flex (flex)' : 'สัดส่วน (flex)', border: const OutlineInputBorder()))),
                  ]),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: colType,
                    decoration: InputDecoration(labelText: isEnglish ? 'Column Type (column_type)' : 'ประเภทคอลัมน์ (column_type)', border: const OutlineInputBorder()),
                    items: [
                      DropdownMenuItem(value: 'TEXT', child: Text(isEnglish ? 'TEXT' : 'TEXT (ข้อความ)')),
                      DropdownMenuItem(value: 'MTD', child: Text(isEnglish ? 'MTD (Monthly)' : 'MTD (ยอดรายเดือน)')),
                      DropdownMenuItem(value: 'YTD', child: Text(isEnglish ? 'YTD (Cumulative)' : 'YTD (ยอดสะสม)')),
                      DropdownMenuItem(value: 'FORMULA', child: Text(isEnglish ? 'FORMULA' : 'FORMULA (สูตรคำนวณ)')),
                      DropdownMenuItem(value: 'DIVIDER', child: Text(isEnglish ? 'DIVIDER (Line)' : 'DIVIDER (เส้นคั่น)')),
                    ],
                    onChanged: (v) => setDialogState(() => colType = v!),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    decoration: InputDecoration(labelText: isEnglish ? 'Text (Thai)' : 'ข้อความ (ไทย)', border: const OutlineInputBorder(), suffixIcon: _varsButton(ctx, descCtrl)),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descEnCtrl,
                    decoration: InputDecoration(labelText: isEnglish ? 'Text (English)' : 'ข้อความ (อังกฤษ)', border: const OutlineInputBorder(), suffixIcon: _varsButton(ctx, descEnCtrl)),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: dataTypeCtrl,
                    decoration: InputDecoration(labelText: isEnglish ? 'data_type (e.g. = for double line)' : 'data_type (เช่น = สำหรับเส้นคู่)', border: const OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: indentCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'indent_level', border: OutlineInputBorder()))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: fontSizeCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'font_size', border: OutlineInputBorder()))),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        value: fontWeight,
                        decoration: const InputDecoration(labelText: 'font_weight', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'NORMAL', child: Text('NORMAL')),
                          DropdownMenuItem(value: 'BOLD', child: Text('BOLD')),
                          DropdownMenuItem(value: 'ITALIC', child: Text('ITALIC')),
                        ],
                        onChanged: (v) => setDialogState(() => fontWeight = v!),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        value: textAlign,
                        decoration: const InputDecoration(labelText: 'text_align', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'LEFT', child: Text('LEFT')),
                          DropdownMenuItem(value: 'CENTER', child: Text('CENTER')),
                          DropdownMenuItem(value: 'RIGHT', child: Text('RIGHT')),
                        ],
                        onChanged: (v) => setDialogState(() => textAlign = v!),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  TextField(
                    controller: offsetCtrl,
                    keyboardType: const TextInputType.numberWithOptions(signed: true),
                    decoration: InputDecoration(labelText: isEnglish ? 'period_offset (MTD/YTD only)' : 'period_offset (MTD/YTD เท่านั้น)', border: const OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: formulaCtrl,
                    decoration: InputDecoration(
                      labelText: isEnglish ? 'formula_text (FORMULA only)' : 'formula_text (FORMULA เท่านั้น)',
                      helperText: isEnglish
                          ? 'e.g. REV_TOTAL - COGS (row codes), [CUR] * 2, (R100, C20)   operators + - * / ( )   functions ABS ROUND MIN MAX'
                          : 'เช่น REV_TOTAL - COGS (รหัสบรรทัด), [CUR] * 2, (R100, C20)   เครื่องหมาย + - * / ( )   ฟังก์ชัน ABS ROUND MIN MAX',
                      helperMaxLines: 2,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.cancel)),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.deepOrange[900], foregroundColor: Colors.white),
              onPressed: () async {
                final data = {
                  if (!isEdit) 'row_id': rowId,
                  'column_seq_no': int.tryParse(seqCtrl.text) ?? 0,
                  'column_type': colType,
                  'description_thai': descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
                  'description_eng': descEnCtrl.text.trim().isEmpty ? null : descEnCtrl.text.trim(),
                  'data_type': dataTypeCtrl.text.trim().isEmpty ? null : dataTypeCtrl.text.trim(),
                  'column_flex': int.tryParse(flexCtrl.text) ?? 1,
                  'indent_level': int.tryParse(indentCtrl.text) ?? 0,
                  'font_size': int.tryParse(fontSizeCtrl.text) ?? 10,
                  'font_weight': fontWeight,
                  'text_align': textAlign,
                  'period_offset': int.tryParse(offsetCtrl.text) ?? 0,
                  'formula_text': formulaCtrl.text.trim().isEmpty ? null : formulaCtrl.text.trim(),
                };
                try {
                  if (isEdit) {
                    await _service.updateColumn(col['id'], data);
                  } else {
                    await _service.createColumn(data);
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _loadRows(_selectedReport!['id']);
                  _showSuccess(isEdit
                      ? (isEnglish ? 'Column updated successfully' : 'แก้ไขคอลัมน์เรียบร้อย')
                      : (isEnglish ? 'Column added successfully' : 'เพิ่มคอลัมน์เรียบร้อย'));
                } on FinReportValidationException catch (e) {
                  _showError(e.localized(isEnglish));
                } catch (e) {
                  _showError(isEnglish ? 'An error occurred: $e' : 'เกิดข้อผิดพลาด: $e');
                }
              },
              child: Text(isEdit ? l.save : l.add),
            ),
          ],
        ),
      ),
    );
  }

  // ===== REPORT COLUMN DIALOG (gl_fin_report_col — ใช้กับทุกบรรทัด) =====
  String _periodRangeLabel(String range, bool isEnglish) {
    switch (range) {
      case 'QTD':
        return isEnglish ? 'QTD (Quarter to date)' : 'QTD (สะสมต้นไตรมาส)';
      case 'YTD':
        return isEnglish ? 'YTD (Year to date)' : 'YTD (สะสมต้นปี)';
      case 'FULL_YEAR':
        return isEnglish ? 'Full year' : 'ทั้งปีบัญชี';
      default:
        return isEnglish ? 'MTD (Period)' : 'MTD (ยอดงวดนี้)';
    }
  }

  /// ข้อความสั้นอธิบายคอลัมน์ เช่น "YTD -1Y" หรือ "= [CUR] - [PY]"
  String _reportColSummary(Map<String, dynamic> rc) {
    if (rc['col_kind'] == 'CALC') return '= ${rc['formula_text'] ?? ''}';
    if (rc['col_kind'] == 'LABEL') return _isEnglish ? 'row labels' : 'ชื่อบรรทัด';
    final parts = <String>[rc['period_range'] ?? 'MTD'];
    final int oy = rc['offset_years'] ?? 0;
    final int op = rc['offset_periods'] ?? 0;
    if (oy != 0) parts.add('${oy > 0 ? '+' : ''}${oy}Y');
    if (op != 0) parts.add('${op > 0 ? '+' : ''}${op}P');
    if (rc['branch_id'] != null) {
      final b = _branches.where((x) => x.id == rc['branch_id']).firstOrNull;
      parts.add('@${b?.branchCode ?? rc['branch_id']}');
    }
    return parts.join(' ');
  }

  void _showReportColDialog([Map<String, dynamic>? rc]) {
    final isEnglish = context.read<LanguageProvider>().isEnglish;
    final l = AppL10n(isEnglish);
    final isEdit = rc != null;
    final int nextSeq = _reportCols.isEmpty
        ? 10
        : (_reportCols.map((c) => c['col_seq_no'] as int).reduce((a, b) => a > b ? a : b) + 10);
    final seqCtrl = TextEditingController(text: (rc?['col_seq_no'] ?? nextSeq).toString());
    final codeCtrl = TextEditingController(text: rc?['col_code'] ?? '');
    final headerThCtrl = TextEditingController(text: rc?['header_thai'] ?? '');
    final headerEnCtrl = TextEditingController(text: rc?['header_eng'] ?? '');
    String kind = rc?['col_kind'] ?? 'AMOUNT';
    String range = rc?['period_range'] ?? 'MTD';
    final offsetYearsCtrl = TextEditingController(text: (rc?['offset_years'] ?? 0).toString());
    final offsetPeriodsCtrl = TextEditingController(text: (rc?['offset_periods'] ?? 0).toString());
    final formulaCtrl = TextEditingController(text: rc?['formula_text'] ?? '');
    int? branchId = rc?['branch_id'];
    bool excludeClosing = rc?['exclude_closing_entries'] ?? true;
    bool isHidden = rc?['is_hidden'] ?? false;
    final flexCtrl = TextEditingController(text: (rc?['column_flex'] ?? 1).toString());
    final fontSizeCtrl = TextEditingController(text: (rc?['font_size'] ?? 10).toString());
    String fontWeight = rc?['font_weight'] ?? 'NORMAL';
    String textAlign = rc?['text_align'] ?? 'RIGHT';
    final Map<int, GlDimensionValue?> dimPicks = {};
    for (final t in _dimTypes) {
      final storedId = rc?['dim${t.slotNo}_id'] as int?;
      if (storedId != null) {
        dimPicks[t.slotNo] = (_dimValues[t.typeCode] ?? []).cast<GlDimensionValue?>()
            .firstWhere((v) => v?.id == storedId, orElse: () => null);
      }
    }
    final otherCodes = _reportCols
        .where((c) => c['id'] != rc?['id'])
        .map((c) => '[${c['col_code']}]')
        .join('  ');

    Future<void> save(BuildContext ctx) async {
      final data = {
        if (!isEdit) 'report_id': _selectedReport!['id'],
        'col_seq_no': int.tryParse(seqCtrl.text.trim()),
        'col_code': codeCtrl.text.trim().toUpperCase(),
        'header_thai': headerThCtrl.text.trim().isEmpty ? null : headerThCtrl.text.trim(),
        'header_eng': headerEnCtrl.text.trim().isEmpty ? null : headerEnCtrl.text.trim(),
        'col_kind': kind,
        'period_range': range,
        'offset_years': int.tryParse(offsetYearsCtrl.text.trim()) ?? 0,
        'offset_periods': int.tryParse(offsetPeriodsCtrl.text.trim()) ?? 0,
        'formula_text': kind == 'CALC' ? formulaCtrl.text.trim() : null,
        'branch_id': kind == 'AMOUNT' ? branchId : null,
        for (final t in _dimTypes)
          'dim${t.slotNo}_id': kind == 'AMOUNT' ? dimPicks[t.slotNo]?.id : null,
        'exclude_closing_entries': excludeClosing,
        'column_flex': int.tryParse(flexCtrl.text.trim()) ?? 1,
        'text_align': textAlign,
        'font_weight': fontWeight,
        'font_size': int.tryParse(fontSizeCtrl.text.trim()) ?? 10,
        'is_hidden': isHidden,
      };
      try {
        if (isEdit) {
          await _service.updateReportCol(rc['id'], data);
        } else {
          await _service.createReportCol(data);
        }
        if (ctx.mounted) Navigator.pop(ctx);
        await _loadRows(_selectedReport!['id']);
        _showSuccess(isEdit
            ? (isEnglish ? 'Column updated successfully' : 'แก้ไขคอลัมน์เรียบร้อย')
            : (isEnglish ? 'Column added successfully' : 'เพิ่มคอลัมน์เรียบร้อย'));
      } on FinReportValidationException catch (e) {
        _showError(e.localized(isEnglish));
      } catch (e) {
        _showError(isEnglish ? 'An error occurred: $e' : 'เกิดข้อผิดพลาด: $e');
      }
    }

    Future<void> delete(BuildContext ctx) async {
      final confirm = await showDialog<bool>(
        context: ctx,
        builder: (c) => AlertDialog(
          title: Text(l.confirmDelete),
          content: Text(isEnglish
              ? 'Delete column [${rc!['col_code']}] from every row of this report?'
              : 'ต้องการลบคอลัมน์ [${rc!['col_code']}] ออกจากทุกบรรทัดของรายงานนี้?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(c, true),
              child: Text(l.delete),
            ),
          ],
        ),
      );
      if (confirm != true) return;
      try {
        await _service.deleteReportCol(rc!['id']);
        if (ctx.mounted) Navigator.pop(ctx);
        await _loadRows(_selectedReport!['id']);
        _showSuccess(isEnglish ? 'Column deleted successfully' : 'ลบคอลัมน์เรียบร้อย');
      } on FinReportValidationException catch (e) {
        _showError(e.localized(isEnglish));
      } catch (e) {
        _showError(isEnglish ? 'Delete failed: $e' : 'ลบไม่สำเร็จ: $e');
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isEdit
              ? (isEnglish ? 'Edit Report Column (all rows)' : 'แก้ไขคอลัมน์ของรายงาน (ใช้กับทุกบรรทัด)')
              : (isEnglish ? 'Add Report Column (all rows)' : 'เพิ่มคอลัมน์ของรายงาน (ใช้กับทุกบรรทัด)')),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              // เว้นด้านบนให้ป้ายชื่อช่อง (floating label) ของช่องแรกไม่ถูกตัดตอนคลิก
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(children: [
                    Expanded(child: TextField(controller: seqCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: isEnglish ? 'Sequence (C no.)' : 'ลำดับ (เลข C)', border: const OutlineInputBorder()))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: codeCtrl,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          labelText: isEnglish ? 'Code (used in formulas)' : 'รหัส (ใช้ในสูตร)',
                          hintText: 'CUR, PY, VAR',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  TextField(controller: headerThCtrl, decoration: InputDecoration(labelText: isEnglish ? 'Header (Thai)' : 'หัวคอลัมน์ (ไทย)', border: const OutlineInputBorder(), suffixIcon: _varsButton(ctx, headerThCtrl, columnHeader: true))),
                  const SizedBox(height: 10),
                  TextField(
                    controller: headerEnCtrl,
                    decoration: InputDecoration(
                      labelText: isEnglish ? 'Header (English)' : 'หัวคอลัมน์ (อังกฤษ)',
                      helperText: isEnglish
                          ? r'Variables: $colPeriodName  $colPeriodEndDate  $colFiscalYear (period of this column)'
                          : r'ตัวแปร: $colPeriodName  $colPeriodEndDate  $colFiscalYear (งวดของคอลัมน์นี้)',
                      border: const OutlineInputBorder(),
                      suffixIcon: _varsButton(ctx, headerEnCtrl, columnHeader: true),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: kind,
                    decoration: InputDecoration(labelText: isEnglish ? 'Column Kind' : 'ชนิดคอลัมน์', border: const OutlineInputBorder()),
                    items: [
                      DropdownMenuItem(value: 'LABEL', child: Text(isEnglish ? 'LABEL (row labels)' : 'LABEL (ชื่อบรรทัด)')),
                      DropdownMenuItem(value: 'AMOUNT', child: Text(isEnglish ? 'AMOUNT (balance from GL)' : 'AMOUNT (ยอดจากบัญชี)')),
                      DropdownMenuItem(value: 'CALC', child: Text(isEnglish ? 'CALC (formula from other columns)' : 'CALC (คำนวณจากคอลัมน์อื่น)')),
                    ],
                    onChanged: (v) => setDialogState(() {
                      // ชื่อบรรทัดปกติชิดซ้ายและกว้างกว่าคอลัมน์ตัวเลข
                      if (v == 'LABEL' && kind != 'LABEL' && !isEdit) {
                        textAlign = 'LEFT';
                        if (flexCtrl.text.trim() == '1') flexCtrl.text = '4';
                      }
                      kind = v!;
                    }),
                  ),
                  const SizedBox(height: 10),
                  if (kind == 'AMOUNT') ...[
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: range,
                      decoration: InputDecoration(labelText: isEnglish ? 'Period Range' : 'ช่วงงวด', border: const OutlineInputBorder()),
                      items: ['MTD', 'QTD', 'YTD', 'FULL_YEAR']
                          .map((r) => DropdownMenuItem(value: r, child: Text(_periodRangeLabel(r, isEnglish))))
                          .toList(),
                      onChanged: (v) => setDialogState(() => range = v!),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: offsetYearsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(signed: true),
                          decoration: InputDecoration(labelText: isEnglish ? 'Year offset (-1 = prior year)' : 'เลื่อนปี (-1 = ปีก่อน)', border: const OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: offsetPeriodsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(signed: true),
                          decoration: InputDecoration(labelText: isEnglish ? 'Period offset (-1 = prior period)' : 'เลื่อนงวด (-1 = งวดก่อน)', border: const OutlineInputBorder()),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int?>(
                      isExpanded: true,
                      value: _branches.any((b) => b.id == branchId) ? branchId : null,
                      decoration: InputDecoration(labelText: isEnglish ? 'Branch (this column only)' : 'สาขา (เฉพาะคอลัมน์นี้)', border: const OutlineInputBorder()),
                      items: [
                        DropdownMenuItem<int?>(value: null, child: Text(isEnglish ? '— All Branches —' : '— ทุกสาขา —')),
                        ..._branches.where((b) => b.isActive || b.id == branchId).map((b) => DropdownMenuItem<int?>(
                              value: b.id,
                              child: Text('${b.branchCode}  ${isEnglish && b.branchNameEng.isNotEmpty ? b.branchNameEng : b.branchNameThai}'),
                            )),
                      ],
                      onChanged: (v) => setDialogState(() => branchId = v),
                    ),
                    if (_dimTypes.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      ..._dimTypes.map((t) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: GlDimensionPickerField(
                              dimType: t,
                              values: _dimValues[t.typeCode] ?? [],
                              selected: dimPicks[t.slotNo],
                              isDense: false,
                              onSelected: (val) => setDialogState(() => dimPicks[t.slotNo] = val),
                            ),
                          )),
                    ],
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(isEnglish ? 'Exclude year-end closing entries' : 'ไม่รวมรายการปิดบัญชีสิ้นปี'),
                      subtitle: Text(isEnglish
                          ? 'Keep on so P&L does not show zero after year-end closing'
                          : 'ควรเปิดไว้ ไม่เช่นนั้นงบกำไรขาดทุนงวดสุดท้ายจะเป็นศูนย์หลังปิดบัญชี'),
                      value: excludeClosing,
                      onChanged: (v) => setDialogState(() => excludeClosing = v),
                    ),
                  ] else if (kind == 'CALC') ...[
                    TextField(
                      controller: formulaCtrl,
                      decoration: InputDecoration(
                        labelText: isEnglish ? 'Formula' : 'สูตรคำนวณ',
                        hintText: '[CUR] - [PY]',
                        helperText: otherCodes.isEmpty
                            ? (isEnglish ? 'Add AMOUNT columns first' : 'เพิ่มคอลัมน์ AMOUNT ก่อน')
                            : '${isEnglish ? 'Columns' : 'คอลัมน์'}: $otherCodes   ABS ROUND MIN MAX\n'
                              '${isEnglish ? '% of revenue' : '% ของรายได้'}: [CUR] / REV_TOTAL[CUR] * 100',
                        helperMaxLines: 2,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(children: [
                    Expanded(child: TextField(controller: flexCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: isEnglish ? 'Width (flex)' : 'ความกว้าง (flex)', border: const OutlineInputBorder()))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: fontSizeCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'font_size', border: OutlineInputBorder()))),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        value: fontWeight,
                        decoration: const InputDecoration(labelText: 'font_weight', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'NORMAL', child: Text('NORMAL')),
                          DropdownMenuItem(value: 'BOLD', child: Text('BOLD')),
                          DropdownMenuItem(value: 'ITALIC', child: Text('ITALIC')),
                        ],
                        onChanged: (v) => setDialogState(() => fontWeight = v!),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        value: textAlign,
                        decoration: const InputDecoration(labelText: 'text_align', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'LEFT', child: Text('LEFT')),
                          DropdownMenuItem(value: 'CENTER', child: Text('CENTER')),
                          DropdownMenuItem(value: 'RIGHT', child: Text('RIGHT')),
                        ],
                        onChanged: (v) => setDialogState(() => textAlign = v!),
                      ),
                    ),
                  ]),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(isEnglish ? 'Hidden (helper column for formulas)' : 'ซ่อน (คอลัมน์ช่วยคำนวณ ไม่แสดงผล)'),
                    value: isHidden,
                    onChanged: (v) => setDialogState(() => isHidden = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (isEdit && _canDelete)
              TextButton(
                onPressed: () => delete(ctx),
                child: Text(l.delete, style: const TextStyle(color: Colors.red)),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.cancel)),
            if (isEdit ? _canEdit : _canCreate)
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.deepOrange[900], foregroundColor: Colors.white),
                onPressed: () => save(ctx),
                child: Text(isEdit ? l.save : l.add),
              ),
          ],
        ),
      ),
    );
  }

  /// ลากวางบรรทัด → backend ตั้งเลขบรรทัดใหม่ 10, 20, 30, ... และแก้ (Rn, Cm) ในสูตรให้ตรง
  Future<void> _onReorderRows(int oldIndex, int newIndex) async {
    final isEnglish = _isEnglish;
    if (newIndex > oldIndex) newIndex--;
    if (newIndex == oldIndex) return;
    final reordered = List<Map<String, dynamic>>.from(_rows);
    reordered.insert(newIndex, reordered.removeAt(oldIndex));
    setState(() => _rows = reordered);
    try {
      final result = await _service.reorderRows(
          _selectedReport!['id'], reordered.map((r) => r['id'] as int).toList());
      final int fixed = result['formulas_updated'] ?? 0;
      _showSuccess(isEnglish
          ? 'Rows renumbered${fixed > 0 ? ' — $fixed formula(s) updated to the new row numbers' : ''}'
          : 'เรียงบรรทัดใหม่แล้ว${fixed > 0 ? ' — แก้เลขบรรทัดในสูตร $fixed สูตร' : ''}');
    } catch (e) {
      _showError(isEnglish ? 'Reorder failed: $e' : 'เรียงบรรทัดไม่สำเร็จ: $e');
    }
    await _loadRows(_selectedReport!['id']);
  }

  /// ลากวางคอลัมน์ของรายงาน → backend แจกเลข C เดิมใหม่ตามลำดับ ย้ายช่องแทนค่าตาม และแก้ (Rn, Cm) ในสูตร
  Future<void> _onReorderReportCols(int oldIndex, int newIndex) async {
    final isEnglish = _isEnglish;
    if (newIndex > oldIndex) newIndex--;
    if (newIndex == oldIndex) return;
    final reordered = List<Map<String, dynamic>>.from(_reportCols);
    reordered.insert(newIndex, reordered.removeAt(oldIndex));
    setState(() => _reportCols = reordered);
    try {
      final result = await _service.reorderReportCols(
          _selectedReport!['id'], reordered.map((c) => c['id'] as int).toList());
      final int fixed = result['formulas_updated'] ?? 0;
      _showSuccess(isEnglish
          ? 'Columns reordered${fixed > 0 ? ' — $fixed formula(s) updated to the new column numbers' : ''}'
          : 'สลับตำแหน่งคอลัมน์แล้ว${fixed > 0 ? ' — แก้เลขคอลัมน์ในสูตร $fixed สูตร' : ''}');
    } catch (e) {
      _showError(isEnglish ? 'Reorder failed: $e' : 'สลับตำแหน่งคอลัมน์ไม่สำเร็จ: $e');
    }
    await _loadRows(_selectedReport!['id']);
  }

  // ===== CELL OVERRIDE (คอลัมน์รายบรรทัดที่ seq ตรงกับคอลัมน์ของรายงาน) =====
  /// แทนค่าเฉพาะช่อง (บรรทัดนี้ × คอลัมน์ของรายงานนี้) ด้วยสูตร/ตัวเลข หรือข้อความ/ช่องว่าง
  /// บรรทัดอื่นยังใช้คอลัมน์ของรายงานตามเดิม — engine ใช้ความกว้าง/การจัดวางของคอลัมน์รายงานให้ตรงแนว
  void _showOverrideDialog(Map<String, dynamic> row, Map<String, dynamic> rc, [Map<String, dynamic>? existing]) {
    final isEnglish = _isEnglish;
    final l = AppL10n(isEnglish);
    final isEdit = existing != null;
    String mode = existing?['column_type'] == 'TEXT' ? 'TEXT' : 'FORMULA';
    final formulaCtrl = TextEditingController(text: existing?['formula_text'] ?? '');
    final textThCtrl = TextEditingController(text: existing?['description_thai'] ?? '');
    final textEnCtrl = TextEditingController(text: existing?['description_eng'] ?? '');
    final String cellRef = '${row['row_code'] ?? 'R${row['row_seq_no']}'}[${rc['col_code']}]';

    Future<void> save(BuildContext ctx) async {
      String? nz(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
      if (mode == 'FORMULA' && nz(formulaCtrl) == null) {
        _showError(isEnglish ? 'Enter a number or a formula' : 'กรุณาใส่ตัวเลขหรือสูตร');
        return;
      }
      final data = {
        if (!isEdit) 'row_id': row['id'],
        'column_seq_no': rc['col_seq_no'],
        'column_type': mode,
        'formula_text': mode == 'FORMULA' ? nz(formulaCtrl) : null,
        'description_thai': mode == 'TEXT' ? nz(textThCtrl) : null,
        'description_eng': mode == 'TEXT' ? nz(textEnCtrl) : null,
        'data_type': null,
        'column_flex': rc['column_flex'] ?? 1,
        'indent_level': 0,
        'font_size': rc['font_size'] ?? 10,
        'font_weight': rc['font_weight'] ?? 'NORMAL',
        'text_align': rc['text_align'] ?? 'RIGHT',
        'period_offset': 0,
      };
      try {
        if (isEdit) {
          await _service.updateColumn(existing['id'], data);
        } else {
          await _service.createColumn(data);
        }
        if (ctx.mounted) Navigator.pop(ctx);
        await _loadRows(_selectedReport!['id']);
        _showSuccess(isEnglish ? 'Cell override saved' : 'บันทึกการแทนค่าช่องเรียบร้อย');
      } on FinReportValidationException catch (e) {
        _showError(e.localized(isEnglish));
      } catch (e) {
        _showError(isEnglish ? 'An error occurred: $e' : 'เกิดข้อผิดพลาด: $e');
      }
    }

    Future<void> remove(BuildContext ctx) async {
      try {
        await _service.deleteColumn(existing!['id']);
        if (ctx.mounted) Navigator.pop(ctx);
        await _loadRows(_selectedReport!['id']);
        _showSuccess(isEnglish ? 'Cell uses the report column again' : 'ช่องนี้กลับไปใช้คอลัมน์ของรายงานแล้ว');
      } on FinReportValidationException catch (e) {
        _showError(e.localized(isEnglish));
      } catch (e) {
        _showError(isEnglish ? 'Delete failed: $e' : 'ลบไม่สำเร็จ: $e');
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isEnglish ? 'Override cell $cellRef' : 'แทนค่าเฉพาะช่อง $cellRef'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isEnglish
                      ? 'Only this cell changes. Other rows keep using report column [${rc['col_code']}].'
                      : 'เปลี่ยนเฉพาะช่องนี้ บรรทัดอื่นยังใช้คอลัมน์ของรายงาน [${rc['col_code']}] ตามเดิม',
                  style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'FORMULA', icon: const Icon(Icons.functions, size: 16), label: Text(isEnglish ? 'Number / formula' : 'ตัวเลข / สูตร')),
                    ButtonSegment(value: 'TEXT', icon: const Icon(Icons.text_fields, size: 16), label: Text(isEnglish ? 'Text / blank' : 'ข้อความ / ว่าง')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (v) => setDialogState(() => mode = v.first),
                ),
                const SizedBox(height: 12),
                if (mode == 'FORMULA')
                  TextField(
                    controller: formulaCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: isEnglish ? 'Number or formula' : 'ตัวเลขหรือสูตร',
                      helperText: isEnglish
                          ? 'e.g. 0, 125000, SALES[CUR] * 0.07, [PY] (another column of this row)'
                          : 'เช่น 0, 125000, SALES[CUR] * 0.07, [PY] (คอลัมน์อื่นของบรรทัดนี้)',
                      helperMaxLines: 2,
                      border: const OutlineInputBorder(),
                    ),
                  )
                else ...[
                  TextField(
                    controller: textThCtrl,
                    decoration: InputDecoration(labelText: isEnglish ? 'Text (Thai)' : 'ข้อความ (ไทย)', border: const OutlineInputBorder(), suffixIcon: _varsButton(ctx, textThCtrl)),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: textEnCtrl,
                    decoration: InputDecoration(
                      labelText: isEnglish ? 'Text (English)' : 'ข้อความ (อังกฤษ)',
                      helperText: isEnglish ? 'Leave both empty for a blank cell' : 'เว้นว่างทั้งสองช่อง = ช่องว่าง',
                      border: const OutlineInputBorder(),
                      suffixIcon: _varsButton(ctx, textEnCtrl),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (isEdit && _canDelete)
              TextButton(
                onPressed: () => remove(ctx),
                child: Text(isEnglish ? 'Remove override' : 'ยกเลิกการแทนค่า', style: const TextStyle(color: Colors.red)),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.cancel)),
            if (_canEdit)
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.deepOrange[900], foregroundColor: Colors.white),
                onPressed: () => save(ctx),
                child: Text(l.save),
              ),
          ],
        ),
      ),
    );
  }

  // ===== KPI: ตรวจผังบัญชี (บัญชีไม่อยู่ในงบ / นับซ้ำ) — คำนวณตอนเปิดงบ =====
  Future<void> _loadMappingStats(int reportId) async {
    try {
      final mapping = await _service.fetchAccountMapping(reportId);
      if (!mounted || _selectedReport?['id'] != reportId) return;
      List rowsOf(Map<String, dynamic> a) => a['rows'] as List? ?? const [];
      final used = mapping.where((a) => rowsOf(a).isNotEmpty).map((a) => a['account_type'] as String).toSet();
      final shown = used.isEmpty ? mapping : mapping.where((a) => used.contains(a['account_type'])).toList();
      setState(() {
        _unmapped = shown.where((a) => rowsOf(a).isEmpty).map((a) => '${a['account_code']}').toList();
        _multi = shown.where((a) => rowsOf(a).length > 1).map((a) => '${a['account_code']}').toList();
      });
    } catch (_) {
      if (mounted) setState(() => _unmapped = _multi = null);
    }
  }

  /// เลือกงบจากรายการซ้าย
  Future<void> _selectReport(Map<String, dynamic> r) async {
    if (_draft != null && _draft!.dirty(_dimTypes) && !await confirmDiscardChanges(context, _isEnglish)) return;
    _draft?.dispose();
    setState(() {
      _draft = null;
      _selectedReport = r;
      _rows = [];
      _reportCols = [];
      _previewData = null;
      _previewError = null;
      _unmapped = _multi = null;
    });
    kScrollTop();
    await _ensurePreviewPeriod();
    await _loadRows(r['id']);
  }

  /// คัดลอกงบเป็นงบใหม่ — ส่งออก JSON แล้วนำเข้าเป็นรหัสใหม่ (ใช้ API เดิม)
  Future<void> _copyReport(Map<String, dynamic> report) async {
    final isEnglish = _isEnglish;
    try {
      final data = await _service.exportReport(report['id']);
      if (!mounted) return;
      _showImportDialog(
        title: isEnglish ? 'Copy as new report' : 'คัดลอกเป็นงบใหม่',
        data: data,
        code: '${report['report_code']}-COPY',
        nameThai: '${report['report_name_thai'] ?? ''} (สำเนา)',
        nameEng: (report['report_name_eng'] ?? '').toString().isEmpty ? '' : '${report['report_name_eng']} (copy)',
      );
    } catch (e) {
      _showError(isEnglish ? 'Copy failed: $e' : 'คัดลอกไม่สำเร็จ: $e');
    }
  }

  String _repName(Map<String, dynamic> r) {
    final String en = r['report_name_eng'] ?? '';
    return _isEnglish && en.isNotEmpty ? en : (r['report_name_thai'] ?? en);
  }

  String _unitLabel(dynamic u) => switch ((u as num?)?.toInt() ?? 1) {
        1000 => _isEnglish ? 'thousand baht' : 'พันบาท',
        1000000 => _isEnglish ? 'million baht' : 'ล้านบาท',
        _ => _isEnglish ? 'baht' : 'บาท',
      };

  String _orientLabel(dynamic o) => o == 'LANDSCAPE' ? (_isEnglish ? 'landscape' : 'แนวนอน') : (_isEnglish ? 'portrait' : 'แนวตั้ง');

  bool _hasProblem(Map<String, dynamic> r) =>
      ((r['empty_account_rows'] as num?) ?? 0) > 0 ||
      (_selectedReport?['id'] == r['id'] && ((_unmapped?.isNotEmpty ?? false) || (_multi?.isNotEmpty ?? false) || _formulaErrors.isNotEmpty));

  List get _formulaErrors => (_previewData?['formula_errors'] as List?) ?? const [];

  // ===== LEFT PANEL =====
  Widget _buildLeftPanel() {
    final e = _isEnglish;
    final q = _search.trim().toLowerCase();
    final shown = _reports.where((r) {
      if (_filter == 'active' && r['is_active'] != true) return false;
      if (_filter == 'inactive' && r['is_active'] == true) return false;
      if (_filter == 'problem' && !_hasProblem(r)) return false;
      if (q.isEmpty) return true;
      return '${r['report_code']} ${r['report_name_thai'] ?? ''} ${r['report_name_eng'] ?? ''}'.toLowerCase().contains(q);
    }).toList();
    final nActive = _reports.where((r) => r['is_active'] == true).length;
    final nProblem = _reports.where(_hasProblem).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ImMasterListHeader(
        searchCtrl: _searchCtrl,
        hint: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่องบ',
        onSearch: (v) => setState(() => _search = v),
        filters: [
          ImMasterFilterChip(label: '${e ? 'All' : 'ทั้งหมด'} ${_reports.length}', on: _filter == 'all', onTap: () => setState(() => _filter = 'all')),
          ImMasterFilterChip(label: '${e ? 'Active' : 'ใช้งาน'} $nActive', on: _filter == 'active', onTap: () => setState(() => _filter = 'active')),
          ImMasterFilterChip(
              label: '${e ? 'Inactive' : 'ปิดใช้'} ${_reports.length - nActive}', on: _filter == 'inactive', onTap: () => setState(() => _filter = 'inactive')),
          ImMasterFilterChip(
              label: '${e ? 'Issues' : 'มีปัญหา'} $nProblem', on: _filter == 'problem', fg: nProblem > 0 ? ImKit.red : null, onTap: () => setState(() => _filter = 'problem')),
        ],
        countText: e ? '${shown.length} reports' : '${shown.length} งบ',
      ),
      Expanded(
        child: _isLoadingReports && _reports.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : shown.isEmpty
                ? Center(child: Text(e ? 'No reports' : 'ไม่พบงบ', style: const TextStyle(color: ImKit.ink3)))
                : ListView(children: [
                    for (final r in shown)
                      ImMasterListCard(
                        code: '${r['report_code']}',
                        chips: [
                          ImKit.activeChip(r['is_active'] == true, e),
                          if (((r['empty_account_rows'] as num?) ?? 0) > 0)
                            ImKit.chip(e ? '${r['empty_account_rows']} rows w/o accounts' : 'ไม่มีบัญชี ${r['empty_account_rows']}', ImKit.redSoft, ImKit.red),
                          if (_selectedReport?['id'] == r['id'] && _formulaErrors.isNotEmpty)
                            ImKit.chip(e ? 'Formula errors ${_formulaErrors.length}' : 'สูตรผิด ${_formulaErrors.length}', ImKit.redSoft, ImKit.red),
                        ],
                        name: _repName(r),
                        meta: TextSpan(
                            text: [
                          _orientLabel(r['page_orientation']),
                          _unitLabel(r['amount_unit']),
                          if (r['row_count'] != null) e ? '${r['row_count']} rows' : '${r['row_count']} บรรทัด',
                          if (r['col_count'] != null) e ? '${r['col_count']} columns' : '${r['col_count']} คอลัมน์',
                        ].join(' · ')),
                        selected: _selectedReport?['id'] == r['id'],
                        active: r['is_active'] == true,
                        onTap: () => _selectReport(r),
                      ),
                  ]),
      ),
    ]);
  }

  // ===== RIGHT PANEL =====
  List<ImKpi> _kpis() {
    final e = _isEnglish;
    int n(String t) => _rows.where((r) => (r['row_type'] ?? 'BODY') == t).length;
    final codes = _reportCols.where((c) => c['is_hidden'] != true).map((c) => '${c['col_code']}').join(' · ');
    final errs = _formulaErrors;
    return [
      ImKpi(e ? 'Rows' : 'บรรทัด', '${_rows.length}',
          e ? 'header ${n('HEADER')} · body ${n('BODY')} · footer ${n('FOOTER')}' : 'หัว ${n('HEADER')} · เนื้อหา ${n('BODY')} · ท้าย ${n('FOOTER')}',
          onTap: () => setState(() => _tab = 0)),
      ImKpi(e ? 'Columns' : 'คอลัมน์', '${_reportCols.length}', codes.isEmpty ? '-' : codes, onTap: () => setState(() => _tab = 1)),
      ImKpi(e ? 'Accounts not in report' : 'บัญชีที่ไม่อยู่ในงบ', _unmapped == null ? '-' : '${_unmapped!.length}',
          _unmapped == null ? (e ? 'checking…' : 'กำลังตรวจ…') : (_unmapped!.isEmpty ? (e ? 'every account is in a row' : 'ทุกบัญชีอยู่ในงบ') : _unmapped!.take(4).join(', ')),
          warn: (_unmapped?.isNotEmpty ?? false), onTap: _showAccountMappingDialog),
      ImKpi(e ? 'Accounts counted twice' : 'บัญชีนับซ้ำ', _multi == null ? '-' : '${_multi!.length}',
          _multi == null ? '' : (_multi!.isEmpty ? (e ? 'no account in two rows' : 'ไม่มีบัญชีอยู่หลายบรรทัด') : _multi!.take(4).join(', ')),
          warn: (_multi?.isNotEmpty ?? false), onTap: _showAccountMappingDialog),
      ImKpi(e ? 'Formula errors' : 'สูตรผิด', _previewData == null ? '-' : '${errs.length}',
          _previewData == null
              ? (_previewPeriod == null ? (e ? 'no period to test' : 'ไม่มีงวดให้ทดสอบ') : (e ? 'calculating…' : 'กำลังคำนวณ…'))
              : (errs.isEmpty
                  ? '${e ? 'tested with' : 'ทดสอบกับงวด'} ${_previewPeriod?.periodName ?? ''}'
                  : errs.take(2).map((x) => '${x['row_code'] ?? 'R${x['row_seq_no']}'} ${x['code']}').join(', ')),
          warn: errs.isNotEmpty, onTap: () => setState(() => _tab = 3)),
    ];
  }

  Widget _tabs() {
    final e = _isEnglish;
    final labels = [
      '${e ? 'Rows' : 'บรรทัด'} ${_rows.length}',
      '${e ? 'Columns' : 'คอลัมน์'} ${_reportCols.length}',
      e ? 'Report settings' : 'ตั้งค่างบ',
      e ? 'Preview' : 'ตัวอย่างงบ',
    ];
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (var i = 0; i < labels.length; i++)
        InkWell(
          onTap: () {
            setState(() => _tab = i);
            if (i == 3 && _previewData == null) _refreshPreview();
          },
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
            decoration: BoxDecoration(
              color: _tab == i ? kTheme.soft : Colors.white,
              border: Border.all(color: _tab == i ? Color.lerp(kTheme.soft, kInk, 0.3)! : ImKit.line),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(labels[i], style: TextStyle(fontSize: 12.5, color: _tab == i ? kInk : ImKit.ink2, fontWeight: _tab == i ? FontWeight.w600 : null)),
          ),
        ),
    ]);
  }

  Widget _buildRightPanel() {
    final e = _isEnglish;
    final rep = _selectedReport;
    if (rep == null) {
      return kPlaceholder(Icons.description_outlined, e ? 'Select a financial report from the list' : 'เลือกงบการเงินจากรายการด้านซ้าย');
    }
    final cond = [
      _orientLabel(rep['page_orientation']),
      '${e ? 'unit' : 'หน่วย'} ${_unitLabel(rep['amount_unit'])}',
      '${e ? 'decimals' : 'ทศนิยม'} ${rep['decimal_places'] ?? 2}',
      if (rep['parenthesis_for_minus'] != false) e ? 'negatives in ( )' : 'ค่าติดลบในวงเล็บ',
    ].join(' · ');
    return kPage(
      header: kHeaderBar(
        code: '${rep['report_code']}',
        title: _repName(rep),
        badges: [
          ImKit.activeChip(rep['is_active'] == true, e),
          Text(cond, style: const TextStyle(color: Colors.white, fontSize: 12)),
        ],
        acts: [
          DocBarAction(e ? 'Check chart' : 'ตรวจผังบัญชี', _showAccountMappingDialog, fg: kInk),
          DocBarAction(e ? 'Export JSON' : 'ส่งออก JSON', () => _exportReport(rep), fg: kInk),
          if (_canCreate) DocBarAction(e ? 'Copy as new' : 'คัดลอกเป็นงบใหม่', () => _copyReport(rep), fg: kInk),
          if (_canEdit) DocBarAction(e ? 'Edit settings' : 'แก้ไขการตั้งค่า', () => _showReportDialog(rep), fg: Colors.white, bg: kInk, primary: true),
        ],
      ),
      top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        kKpis(_kpis(), loading: _isLoadingRows),
        const SizedBox(height: 12),
        _tabs(),
      ]),
      sections: [
        (0, '', switch (_tab) {
          0 => _rowsTab(),
          1 => _colsTab(),
          2 => _settingsTab(rep),
          _ => _previewTab(),
        }),
      ],
    );
  }

  // ----- แท็บบรรทัด: ตารางจัดกลุ่ม หัวงบ/เนื้อหา/ท้ายงบ + แผงแก้ไขด้านขวา -----
  String _rowSource(Map<String, dynamic> row) {
    final e = _isEnglish;
    final kind = row['row_kind'] ?? 'ACCOUNTS';
    final type = row['row_type'] ?? 'BODY';
    final parts = <String>[];
    if (type != 'BODY') {
      parts.add('${{'LEFT': e ? 'left' : 'ชิดซ้าย', 'RIGHT': e ? 'right' : 'ชิดขวา'}[row['text_align']] ?? (e ? 'center' : 'กลาง')} · ${e ? 'size' : 'ขนาด'} ${row['font_size'] ?? 10}${row['is_bold'] == true ? (e ? ' · bold' : ' · ตัวหนา') : ''}');
    } else if (kind == 'ACCOUNTS') {
      final s = _rowAcctSels(row).map((x) => _acctSelSummary(x, e)).join(', ');
      parts.add(s.isEmpty ? (e ? 'no accounts yet' : 'ยังไม่ได้เลือกบัญชี') : s);
    } else if (kind == 'TOTAL') {
      final n = _rows.where((r) => r['parent_row_code'] != null && r['parent_row_code'] == row['row_code']).length;
      parts.add(e ? 'sum of $n rows' : 'รวม $n บรรทัด');
    } else if (kind == 'FORMULA') {
      parts.add('= ${row['row_formula'] ?? ''}');
    }
    if (row['parent_row_code'] != null) {
      parts.add(row['parent_op'] == 'SUBTRACT' ? '${e ? 'subtract from' : 'หักจาก'} ${row['parent_row_code']}' : '${e ? 'into' : 'รวมเข้า'} ${row['parent_row_code']}');
    }
    final ov = (row['columns'] as List? ?? const []).length;
    if (ov > 0) parts.add(e ? '$ov cell overrides' : 'แทนค่า $ov ช่อง');
    return parts.join(' · ');
  }

  (String, Color, Color) _kindChip(String kind) {
    final e = _isEnglish;
    return switch (kind) {
      'HEADING' => (e ? 'Heading' : 'หัวข้อ', ImKit.ro, ImKit.ink2),
      'TOTAL' => (e ? 'Total' : 'รวม', ImKit.okSoft, ImKit.ok),
      'FORMULA' => (e ? 'Formula' : 'สูตร', ImKit.purSoft, ImKit.pur),
      'BLANK' => (e ? 'Blank' : 'ว่าง', Colors.white, ImKit.ink3),
      _ => (e ? 'Accounts' : 'บัญชี', ImKit.blueSoft, ImKit.blue),
    };
  }

  Widget _rowTile(Map<String, dynamic> row, int index) {
    final e = _isEnglish;
    final type = row['row_type'] ?? 'BODY';
    final kind = type == 'BODY' ? (row['row_kind'] ?? 'ACCOUNTS') : 'TEXT';
    final chip = kind == 'TEXT' ? (e ? 'Text' : 'ข้อความ', ImKit.ro, ImKit.ink2) : _kindChip(kind);
    final selected = _draft?.row?['id'] == row['id'];
    final label = _rowLabelOf(row, e);
    final hidden = row['print_control'] == 'HIDE';
    final emptyAcc = kind == 'ACCOUNTS' && !_rowAcctSels(row).any((s) => s['is_exclude'] != true);
    final flags = <String>[
      if (hidden) e ? 'hidden' : 'ซ่อน',
      if (kind == 'ACCOUNTS' && row['expand_mode'] == 'DETAIL') e ? 'breakdown' : 'แตกรายบัญชี',
      if (kind == 'ACCOUNTS' && row['expand_mode'] == 'DETAIL_TOTAL') e ? 'breakdown + total' : 'แตก + รวม',
      if (row['line_above'] != null && row['line_above'] != 'NONE') e ? 'line above' : 'เส้นเหนือ',
      if (row['line_below'] == 'DOUBLE') e ? 'double line below' : 'เส้นคู่ใต้' else if (row['line_below'] == 'SINGLE') e ? 'line below' : 'เส้นใต้',
      if (row['page_break_before'] == true) e ? 'new page' : 'ขึ้นหน้าใหม่',
    ];
    return Material(
      color: selected ? kTheme.soft : Colors.white,
      child: InkWell(
        onTap: () => _openRow(row),
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 6, 10, 6),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
          child: Row(children: [
            if (_canEdit)
              ReorderableDragStartListener(
                index: index,
                child: const MouseRegion(cursor: SystemMouseCursors.grab, child: Padding(padding: EdgeInsets.all(4), child: Icon(Icons.drag_indicator, size: 18, color: ImKit.ink3))),
              )
            else
              const SizedBox(width: 26),
            SizedBox(width: 38, child: Text('${row['row_seq_no'] ?? ''}', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2, fontFeatures: [FontFeature.tabularFigures()]))),
            SizedBox(
              width: 110,
              child: Text(row['row_code'] ?? '', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk)),
            ),
            SizedBox(
              width: 74,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: chip.$2, borderRadius: BorderRadius.circular(5), border: kind == 'BLANK' ? Border.all(color: ImKit.line) : null),
                  child: Text(chip.$1, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: chip.$3)),
                ),
              ),
            ),
            Expanded(
              flex: 4,
              child: Padding(
                padding: EdgeInsets.only(left: ((row['indent_level'] as int?) ?? 0) * 12.0),
                child: Text(
                  kind == 'BLANK' ? '' : (label.isEmpty ? (e ? '(no label)' : '(ไม่มีชื่อ)') : label),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: row['is_bold'] == true || kind == 'HEADING' ? FontWeight.w600 : null,
                      color: hidden || label.isEmpty ? ImKit.ink3 : null),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 4,
              child: Text(_rowSource(row), overflow: TextOverflow.ellipsis, maxLines: 1, style: TextStyle(fontSize: 11.5, color: emptyAcc ? ImKit.red : ImKit.ink2)),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: Text(flags.join(' · '), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _rowsTable() {
    final e = _isEnglish;
    // จัดกลุ่มตามประเภทบรรทัด — ลากย้ายได้ภายในรายการทั้งหมด (เลขบรรทัดใหม่ตามลำดับ)
    final groups = <String, String>{'HEADER': e ? 'Report heading' : 'หัวงบ', 'BODY': e ? 'Body' : 'เนื้อหา', 'FOOTER': e ? 'Report footer' : 'ท้ายงบ'};
    // หัวกลุ่มอยู่ในแถวแรกของกลุ่ม — ลำดับในรายการลากตรงกับบรรทัดจริง 1:1
    final items = <Widget>[];
    for (var i = 0; i < _rows.length; i++) {
      final t = (_rows[i]['row_type'] ?? 'BODY') as String;
      final first = i == 0 || (_rows[i - 1]['row_type'] ?? 'BODY') != t;
      final tile = _rowTile(_rows[i], i);
      if (!first) {
        items.add(KeyedSubtree(key: ValueKey(_rows[i]['id']), child: tile));
        continue;
      }
      final cnt = _rows.where((r) => (r['row_type'] ?? 'BODY') == t).length;
      items.add(Column(key: ValueKey(_rows[i]['id']), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: const Color(0xFFF3F5F6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text('${groups[t] ?? t}  ·  ${e ? '$cnt rows' : '$cnt บรรทัด'}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2)),
        ),
        tile,
      ]));
    }
    final head = Container(
      padding: const EdgeInsets.fromLTRB(30, 8, 10, 8),
      decoration: const BoxDecoration(color: Color(0xFFF6F8FA), border: Border(bottom: BorderSide(color: Color(0xFFDDE3EA)))),
      child: Row(children: [
        SizedBox(width: 38, child: Text('R', style: _th)),
        SizedBox(width: 110, child: Text(e ? 'Code' : 'รหัส', style: _th)),
        SizedBox(width: 74, child: Text(e ? 'Kind' : 'ชนิด', style: _th)),
        Expanded(flex: 4, child: Text(e ? 'Label' : 'ชื่อบรรทัด', style: _th)),
        const SizedBox(width: 8),
        Expanded(flex: 4, child: Text(e ? 'Amount from' : 'ที่มาของยอด', style: _th)),
        const SizedBox(width: 8),
        Expanded(flex: 2, child: Text(e ? 'Print' : 'การพิมพ์', style: _th)),
      ]),
    );
    return kCard(
      title: e ? 'Report rows' : 'บรรทัดของงบ',
      count: e ? 'Drag to move · click to edit on the right' : 'ลากเพื่อย้าย · คลิกเพื่อแก้ในแผงด้านขวา',
      trailing: _canCreate ? kGhost(e ? 'Add row' : 'เพิ่มบรรทัด', Icons.add, () => _openRow(null)) : null,
      padding: EdgeInsets.zero,
      child: _isLoadingRows && _rows.isEmpty
          ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          : _rows.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(e ? 'No rows yet — click "Add row" to start' : 'ยังไม่มีบรรทัด กด "เพิ่มบรรทัด" เพื่อเริ่ม', style: const TextStyle(color: ImKit.ink3)),
                )
              : LayoutBuilder(
                  builder: (c, cons) {
                    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      head,
                      ReorderableListView(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        onReorder: _onReorderRows,
                        children: items,
                      ),
                    ]);
                    return cons.maxWidth >= 720 ? body : ImHScroll(width: 720, child: body);
                  },
                ),
    );
  }

  static const _th = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2);

  /// ตัวอย่างยอดของบรรทัดนี้จากผลคำนวณล่าสุด (engine ด้วยงวดที่เลือกในแท็บตัวอย่าง)
  Widget _rowMiniPreview(Map<String, dynamic> row) {
    final e = _isEnglish;
    final data = (_previewData?['data'] as List?) ?? const [];
    final lines = data.where((x) => x is Map && x['row_id'] == row['id']).take(8).toList();
    if (_previewData == null) {
      return kNote(e ? 'Amounts appear after the preview is calculated.' : 'ยอดจะแสดงเมื่อคำนวณตัวอย่างแล้ว');
    }
    if (lines.isEmpty) return kNote(e ? 'This row is not printed in the preview.' : 'บรรทัดนี้ไม่ได้พิมพ์ในตัวอย่าง');
    final fmt = FinReportTableView.numberFormat(_previewData);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${e ? 'Preview' : 'ตัวอย่าง'} · ${_previewPeriod?.periodName ?? ''}', style: const TextStyle(fontSize: 11, color: ImKit.ink3)),
        const SizedBox(height: 4),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              for (final c in (l['columns'] as List? ?? const []))
                if (c['type'] != 'DIVIDER')
                  Expanded(
                    flex: (c['flex'] as int?) ?? 1,
                    child: Text(
                      c['type'] == 'TEXT'
                          ? _previewText(c['value']?.toString() ?? '')
                          : (c['error'] != null ? '#ERR' : fmt.format(double.tryParse('${c['value'] ?? 0}') ?? 0)),
                      overflow: TextOverflow.ellipsis,
                      textAlign: c['type'] == 'TEXT' ? TextAlign.left : TextAlign.right,
                      style: TextStyle(fontSize: 12, color: c['error'] != null ? ImKit.red : null, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ),
            ]),
          ),
      ]),
    );
  }

  /// ช่องของบรรทัด: คอลัมน์ของรายงาน (แทนค่าเฉพาะช่องได้) + คอลัมน์เฉพาะบรรทัดแบบเดิม
  Widget _rowCells(Map<String, dynamic> row) {
    final e = _isEnglish;
    final own = [for (final c in (row['columns'] as List? ?? const [])) Map<String, dynamic>.from(c)];
    final rcSeqs = _reportCols.map((c) => c['col_seq_no']).toSet();
    final legacy = own.where((c) => !rcSeqs.contains(c['column_seq_no'])).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(e ? 'Cells of this row' : 'ช่องของบรรทัดนี้', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      for (final rc in _reportCols.where((c) => c['col_kind'] != 'LABEL'))
        Builder(builder: (_) {
          final ov = own.where((c) => c['column_seq_no'] == rc['col_seq_no']).firstOrNull;
          final what = ov == null
              ? (e ? 'uses report column' : 'ใช้คอลัมน์ของรายงาน')
              : (ov['column_type'] == 'TEXT'
                  ? '${e ? 'text' : 'ข้อความ'}: ${ov['description_thai'] ?? (e ? '(blank)' : '(ว่าง)')}'
                  : '= ${ov['formula_text'] ?? ''}');
          return InkWell(
            onTap: _canEdit ? () => _showOverrideDialog(row, rc, ov) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                SizedBox(width: 70, child: Text('[${rc['col_code']}]', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kInk))),
                Expanded(child: Text(what, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: ov == null ? ImKit.ink3 : ImKit.amber))),
                if (_canEdit) Text(ov == null ? (e ? 'override' : 'แทนค่า') : (e ? 'edit' : 'แก้'), style: TextStyle(fontSize: 11.5, color: kInk, decoration: TextDecoration.underline)),
              ]),
            ),
          );
        }),
      for (final c in legacy)
        InkWell(
          onTap: () => _showColumnDialog(row['id'], c),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(width: 70, child: Text('C${c['column_seq_no']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
              Expanded(
                child: Text('${c['column_type']}${c['formula_text'] != null ? ' = ${c['formula_text']}' : (c['description_thai'] != null ? ' ${c['description_thai']}' : '')}',
                    overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
              ),
              Text(e ? 'row column' : 'คอลัมน์เฉพาะบรรทัด', style: const TextStyle(fontSize: 11, color: ImKit.ink3)),
            ]),
          ),
        ),
      if (_canCreate)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _showColumnDialog(row['id']),
            icon: const Icon(Icons.add, size: 16),
            label: Text(e ? 'Add a column for this row only' : 'เพิ่มคอลัมน์เฉพาะบรรทัดนี้', style: const TextStyle(fontSize: 12)),
            style: TextButton.styleFrom(foregroundColor: kInk, visualDensity: VisualDensity.compact),
          ),
        ),
    ]);
  }

  Widget _rowPanel() {
    final e = _isEnglish;
    final d = _draft!;
    final row = d.row;
    final title = row == null ? (e ? 'New row' : 'เพิ่มบรรทัดใหม่') : '${e ? 'Edit row' : 'แก้ไขบรรทัด'} R${row['row_seq_no']}${row['row_code'] != null ? ' ${row['row_code']}' : ''}';
    final canSave = row == null ? _canCreate : _canEdit;
    return kCard(
      title: title,
      trailing: IconButton(
        icon: const Icon(Icons.close, size: 18),
        tooltip: e ? 'Close' : 'ปิด',
        visualDensity: VisualDensity.compact,
        onPressed: () async {
          if (d.dirty(_dimTypes) && !await confirmDiscardChanges(context, e)) return;
          _closeRow();
        },
      ),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _rowForm(context, d, () => setState(() {})),
        if (row != null && !d.isHeaderFooter) ...[
          const SizedBox(height: 12),
          _rowMiniPreview(row),
          const SizedBox(height: 10),
          _rowCells(row),
        ],
        const SizedBox(height: 12),
        Row(children: [
          if (row != null && _canDelete)
            TextButton(onPressed: _savingRow ? null : () => _deleteRow(row), child: Text(e ? 'Delete' : 'ลบ', style: const TextStyle(color: ImKit.red))),
          const Spacer(),
          TextButton(
            onPressed: _savingRow
                ? null
                : () async {
                    if (d.dirty(_dimTypes) && !await confirmDiscardChanges(context, e)) return;
                    _closeRow();
                  },
            child: Text(e ? 'Cancel' : 'ยกเลิก'),
          ),
          const SizedBox(width: 6),
          if (canSave)
            ElevatedButton(
              onPressed: _savingRow ? null : _saveRow,
              style: ElevatedButton.styleFrom(backgroundColor: kInk, foregroundColor: Colors.white),
              child: Text(_savingRow ? (e ? 'Saving...' : 'กำลังบันทึก...') : (row == null ? (e ? 'Add' : 'เพิ่ม') : (e ? 'Save' : 'บันทึก'))),
            ),
        ]),
      ]),
    );
  }

  Widget _rowsTab() => LayoutBuilder(builder: (c, cons) {
        final table = _rowsTable();
        if (_draft == null) return table;
        final panel = _rowPanel();
        if (cons.maxWidth < 1000) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [panel, const SizedBox(height: 12), table]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: table),
          const SizedBox(width: 12),
          SizedBox(width: 400, child: panel),
        ]);
      });

  // ----- แท็บคอลัมน์ของรายงาน -----
  Widget _colsTab() {
    final e = _isEnglish;
    (String, Color, Color) kindChip(String k) => switch (k) {
          'LABEL' => (e ? 'Label' : 'ชื่อบรรทัด', ImKit.goldSoft, ImKit.amber),
          'CALC' => (e ? 'Formula' : 'สูตร', ImKit.purSoft, ImKit.pur),
          _ => (e ? 'Amount' : 'ยอดเงิน', ImKit.blueSoft, ImKit.blue),
        };
    String header(Map<String, dynamic> rc) {
      final String en = rc['header_eng'] ?? '';
      return e && en.isNotEmpty ? en : (rc['header_thai'] ?? en);
    }

    return kCard(
      title: e ? 'Report columns' : 'คอลัมน์ของรายงาน',
      count: e ? 'Used by every row · drag to reorder · click to edit' : 'ใช้กับทุกบรรทัด · ลากเพื่อสลับตำแหน่ง · คลิกเพื่อแก้ไข',
      trailing: _canCreate ? kGhost(e ? 'Add column' : 'เพิ่มคอลัมน์', Icons.view_column_outlined, () => _showReportColDialog()) : null,
      padding: EdgeInsets.zero,
      child: _reportCols.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Text(e ? 'No report columns yet — amounts are defined per row' : 'ยังไม่มีคอลัมน์ของรายงาน — กำหนดยอดแยกทีละบรรทัด', style: const TextStyle(color: ImKit.ink3)),
            )
          : LayoutBuilder(builder: (c, cons) {
              final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(30, 8, 12, 8),
                  decoration: const BoxDecoration(color: Color(0xFFF6F8FA), border: Border(bottom: BorderSide(color: Color(0xFFDDE3EA)))),
                  child: Row(children: [
                    SizedBox(width: 44, child: Text('C', style: _th)),
                    SizedBox(width: 90, child: Text(e ? 'Code' : 'รหัส', style: _th)),
                    SizedBox(width: 84, child: Text(e ? 'Kind' : 'ชนิด', style: _th)),
                    Expanded(flex: 3, child: Text(e ? 'Header' : 'หัวคอลัมน์', style: _th)),
                    Expanded(flex: 3, child: Text(e ? 'Amount' : 'ยอด/สูตร', style: _th)),
                    SizedBox(width: 60, child: Text(e ? 'Width' : 'กว้าง', style: _th, textAlign: TextAlign.right)),
                    SizedBox(width: 70, child: Text(e ? 'Shown' : 'แสดง', style: _th, textAlign: TextAlign.right)),
                  ]),
                ),
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorder: _onReorderReportCols,
                  children: [
                    for (var i = 0; i < _reportCols.length; i++)
                      Material(
                        key: ValueKey(_reportCols[i]['id']),
                        color: Colors.white,
                        child: InkWell(
                          onTap: () => _showReportColDialog(_reportCols[i]),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
                            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                            child: Builder(builder: (_) {
                              final rc = _reportCols[i];
                              final k = kindChip(rc['col_kind'] ?? 'AMOUNT');
                              return Row(children: [
                                if (_canEdit && _reportCols.length > 1)
                                  ReorderableDragStartListener(
                                    index: i,
                                    child: const MouseRegion(
                                        cursor: SystemMouseCursors.grab, child: Padding(padding: EdgeInsets.all(4), child: Icon(Icons.drag_indicator, size: 18, color: ImKit.ink3))),
                                  )
                                else
                                  const SizedBox(width: 26),
                                SizedBox(width: 44, child: Text('${rc['col_seq_no']}', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2))),
                                SizedBox(width: 90, child: Text('${rc['col_code']}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk))),
                                SizedBox(width: 84, child: Align(alignment: Alignment.centerLeft, child: ImKit.chip(k.$1, k.$2, k.$3))),
                                Expanded(flex: 3, child: Text(header(rc), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                                Expanded(flex: 3, child: Text(_reportColSummary(rc), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: ImKit.ink2))),
                                SizedBox(width: 60, child: Text('${rc['column_flex'] ?? 1}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
                                SizedBox(
                                  width: 70,
                                  child: Text(rc['is_hidden'] == true ? (e ? 'hidden' : 'ซ่อน') : (e ? 'yes' : 'แสดง'),
                                      textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: rc['is_hidden'] == true ? ImKit.ink3 : ImKit.ok)),
                                ),
                              ]);
                            }),
                          ),
                        ),
                      ),
                  ],
                ),
              ]);
              return cons.maxWidth >= 720 ? body : ImHScroll(width: 720, child: body);
            }),
    );
  }

  // ----- แท็บตั้งค่างบ (ดูอย่างเดียว แก้ผ่านปุ่มแก้ไขการตั้งค่า) -----
  Widget _settingsTab(Map<String, dynamic> rep) {
    final e = _isEnglish;
    Widget kv(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 170, child: Text(k, style: const TextStyle(fontSize: 12.5, color: ImKit.ink2))),
            Expanded(child: Text(v.isEmpty ? '—' : v, style: const TextStyle(fontSize: 12.5))),
          ]),
        );
    return kCard(
      title: e ? 'Report settings' : 'ตั้งค่างบ',
      trailing: _canEdit ? kGhost(e ? 'Edit settings' : 'แก้ไขการตั้งค่า', Icons.edit_outlined, () => _showReportDialog(rep)) : null,
      child: kGroups([
        kGroup(1, e ? 'Report' : 'งบ', ImKit.gDoc, [
          kv(e ? 'Code' : 'รหัส', '${rep['report_code']}'),
          kv(e ? 'Name (Thai)' : 'ชื่อ (ไทย)', '${rep['report_name_thai'] ?? ''}'),
          kv(e ? 'Name (English)' : 'ชื่อ (อังกฤษ)', '${rep['report_name_eng'] ?? ''}'),
          kv(e ? 'Status' : 'สถานะ', rep['is_active'] == true ? (e ? 'Active' : 'ใช้งาน') : (e ? 'Inactive' : 'ปิดใช้')),
        ]),
        kGroup(2, e ? 'Amounts and page' : 'ตัวเลขและหน้ากระดาษ', ImKit.gFin, [
          kv(e ? 'Amount unit' : 'หน่วยจำนวนเงิน', _unitLabel(rep['amount_unit'])),
          kv(e ? 'Decimals' : 'ทศนิยม', '${rep['decimal_places'] ?? 2}'),
          kv(e ? 'Negative numbers' : 'ค่าติดลบ', rep['parenthesis_for_minus'] != false ? (e ? 'in parentheses' : 'ในวงเล็บ') : (e ? 'with minus sign' : 'เครื่องหมายลบ')),
          kv(e ? 'Orientation' : 'แนวกระดาษ', _orientLabel(rep['page_orientation'])),
          kv(e ? 'Margins (T R B L)' : 'ขอบกระดาษ (บน ขวา ล่าง ซ้าย)',
              '${rep['margin_top'] ?? 30} · ${rep['margin_right'] ?? 30} · ${rep['margin_bottom'] ?? 30} · ${rep['margin_left'] ?? 30}'),
        ]),
      ]),
    );
  }

  // ----- แท็บตัวอย่างงบ -----
  Widget _previewTab() {
    final e = _isEnglish;
    return kCard(
      title: e ? 'Preview' : 'ตัวอย่างงบ',
      count: e ? 'Calculated with real balances · click an amount to see its accounts' : 'คำนวณจากยอดจริง · คลิกตัวเลขเพื่อดูรายบัญชี',
      padding: EdgeInsets.zero,
      child: SizedBox(height: 620, child: _buildPreviewPanel()),
    );
  }

  // ===== BUILD =====
  @override
  Widget build(BuildContext context) {
    final isEnglish = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = isEnglish;
    _canCreate = MenuScope.of(context)?.canCreate ?? true;
    _canEdit = MenuScope.of(context)?.canEdit ?? true;
    _canDelete = MenuScope.of(context)?.canDelete ?? true;
    return ImMasterShell(
      isEnglish: isEnglish,
      initialListWidth: 320,
      barActions: [
        if (_canCreate) ...[
          ImKit.barButton(context, isEnglish ? 'From template' : 'สร้างจากแม่แบบ', Icons.article_outlined, _showTemplatePicker),
          ImKit.barButton(context, isEnglish ? 'Import JSON' : 'นำเข้า JSON', Icons.upload_file, _importFromFile),
          ImKit.barButton(context, isEnglish ? 'Add report' : 'เพิ่มงบ', Icons.add, () => _showReportDialog(), primary: true),
        ],
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: isEnglish ? 'Refresh list' : 'รีเฟรชรายการ',
          onPressed: () async {
            await _loadReports();
            if (_selectedReport != null) await _loadRows(_selectedReport!['id']);
          },
        ),
      ],
      list: _buildLeftPanel(),
      detail: _buildRightPanel(),
    );
  }
}

/// ค่าที่กำลังแก้ของบรรทัด (แผงแก้ไขบรรทัด) — ตรรกะ/ค่าตั้งต้นเดียวกับ dialog เดิม
class _RowDraft {
  final Map<String, dynamic>? row;
  final TextEditingController seqCtrl, codeCtrl, labelThCtrl, labelEnCtrl, indentCtrl, rowFormulaCtrl;
  String rowKind, parentOp, rowType, textAlign, printControl, normalSign, expandMode, lineAbove, lineBelow;
  String? parentCode;
  bool isBold, hideIfZero, pageBreakBefore;
  int fontSize;
  final List<Map<String, dynamic>> acctSels;
  final Map<int, GlDimensionValue?> dimPicks;
  final int? branchId;
  String _snapshot = '';

  _RowDraft(this.row, int nextSeq, this.acctSels, this.dimPicks)
      : seqCtrl = TextEditingController(text: '${row?['row_seq_no'] ?? nextSeq}'),
        codeCtrl = TextEditingController(text: row?['row_code'] ?? ''),
        labelThCtrl = TextEditingController(text: row?['label_thai'] ?? ''),
        labelEnCtrl = TextEditingController(text: row?['label_eng'] ?? ''),
        indentCtrl = TextEditingController(text: '${row?['indent_level'] ?? 0}'),
        rowFormulaCtrl = TextEditingController(text: row?['row_formula'] ?? ''),
        rowKind = row?['row_kind'] ?? 'ACCOUNTS',
        parentOp = row?['parent_op'] ?? 'ADD',
        rowType = row?['row_type'] ?? 'BODY',
        textAlign = row?['text_align'] ?? 'CENTER',
        printControl = row?['print_control'] ?? 'SHOW',
        normalSign = row?['normal_sign'] ?? 'DEBIT',
        expandMode = row?['expand_mode'] ?? 'NONE',
        lineAbove = row?['line_above'] ?? 'NONE',
        lineBelow = row?['line_below'] ?? 'NONE',
        parentCode = row?['parent_row_code'],
        isBold = row?['is_bold'] ?? false,
        hideIfZero = row?['hide_if_zero'] ?? false,
        pageBreakBefore = row?['page_break_before'] ?? false,
        fontSize = (row?['font_size'] as int?) ?? 10,
        branchId = row?['branch_id'] as int?;

  bool get isEdit => row != null;
  bool get isHeaderFooter => rowType == 'HEADER' || rowType == 'FOOTER';
  bool get canAddIntoTotal => !isHeaderFooter && const ['ACCOUNTS', 'TOTAL', 'FORMULA'].contains(rowKind);

  Map<String, dynamic> toData(List<GlDimensionType> dimTypes) {
    // บรรทัดหัวงบ/ท้ายงบเป็นข้อความล้วน — backend บังคับ HEADING และล้างบรรทัดยอดรวมเช่นกัน
    final kind = isHeaderFooter ? 'HEADING' : rowKind;
    String? nz(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    return {
      'row_seq_no': int.tryParse(seqCtrl.text) ?? 0,
      'row_code': nz(codeCtrl)?.toUpperCase(),
      'row_kind': kind,
      'label_thai': nz(labelThCtrl),
      'label_eng': nz(labelEnCtrl),
      'indent_level': isHeaderFooter ? 0 : (int.tryParse(indentCtrl.text.trim()) ?? 0),
      'parent_row_code': canAddIntoTotal ? parentCode : null,
      'parent_op': canAddIntoTotal && parentCode != null ? parentOp : 'ADD',
      'font_size': fontSize,
      'text_align': textAlign,
      'row_formula': kind == 'FORMULA' ? rowFormulaCtrl.text.trim() : null,
      'is_bold': isBold,
      'hide_if_zero': hideIfZero,
      'page_break_before': !isHeaderFooter && pageBreakBefore,
      'expand_mode': kind == 'ACCOUNTS' ? expandMode : 'NONE',
      'line_above': lineAbove,
      'line_below': lineBelow,
      'row_type': rowType,
      'print_control': printControl,
      // เงื่อนไขบัญชี/มิติ ใช้เฉพาะบรรทัด ACCOUNTS (backend ล้างช่วงเดิม account_from/to ให้)
      'accounts': kind == 'ACCOUNTS' ? acctSels : const [],
      'normal_sign': normalSign,
      'branch_id': branchId,
      for (final t in dimTypes) 'dim${t.slotNo}_id': kind == 'ACCOUNTS' ? dimPicks[t.slotNo]?.id : null,
    };
  }

  void snap(List<GlDimensionType> dimTypes) => _snapshot = jsonEncode(toData(dimTypes));
  bool dirty(List<GlDimensionType> dimTypes) => jsonEncode(toData(dimTypes)) != _snapshot;

  void dispose() {
    for (final c in [seqCtrl, codeCtrl, labelThCtrl, labelEnCtrl, indentCtrl, rowFormulaCtrl]) {
      c.dispose();
    }
  }
}
