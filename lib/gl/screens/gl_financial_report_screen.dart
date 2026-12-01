// File: screens/gl/gl_financial_report_screen.dart — งบการเงินอื่นๆ บนชุดรายงานกลาง (user 2026-12-01, project_gl_reports_kit)
//   คำนวณด้วย engine และจัดหน้า PDF ตามหน้าออกแบบงบการเงินเหมือนเดิม; เพิ่มแผงเงื่อนไขมาตรฐาน มิติ เงื่อนไขที่บันทึกไว้
//   ตัวเลขสรุป รายการร่างค้าง และ Excel หัวมาตรฐาน — engine รับสาขาเดียว จึงเลือกได้ทีละสาขา
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../widgets/zoomable_pdf_preview.dart';

import '../../gl/models/gl_period.dart';
import '../../gl/models/gl_dimension.dart';
import '../../gl/services/gl_period_service.dart';
import '../../gl/services/gl_dimension_service.dart';
import '../../gl/widgets/gl_dimension_picker_field.dart';
import '../widgets/gl_fin_report_table_view.dart';
import '../widgets/gl_fin_report_drill_dialog.dart';
import '../services/gl_financial_report_service.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/models/sa_user_branch.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_auth_service.dart';
import 'package:excel/excel.dart' hide Border, TextSpan;
import '../../utils/file_download.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/gl_report_range.dart';

class FinancialReportScreen extends StatefulWidget {
  const FinancialReportScreen({super.key});

  @override
  State<FinancialReportScreen> createState() => _FinancialReportScreenState();
}

class _FinancialReportScreenState extends State<FinancialReportScreen> {
  final FinancialReportService _reportService = FinancialReportService();
  final PeriodService _periodService = PeriodService();
  final CompanyService _companyService = CompanyService();
  final AuthService _authService = AuthService();
  final GlDimensionService _dimService = GlDimensionService();

  bool _isLoading = false;
  bool _isExporting = false;
  int _tab = 0;
  int _pendingCount = 0;
  bool _isEnglish = false;
  bool _canPrint = true;
  Company? _company;
  Map<String, String>? _headers;

  List<Map<String, dynamic>> _reportMasters = [];
  List<FiscalYear> _fiscalYears = [];
  List<PostingPeriod> _periods = [];

  // Branch + Dimension filters
  List<UserBranch> _allowedBranches = [];
  int? _selectedBranchId;
  List<GlDimensionType> _dimTypes = [];
  Map<String, List<GlDimensionValue>> _dimValues = {};
  Map<int, int?> _dimSelections = {}; // slotNo → selected dimValueId

  Map<String, dynamic>? _selectedReport;
  FiscalYear? _selectedYear;
  PostingPeriod? _selectedPeriod;

  Map<String, dynamic>? _reportData;
  // ตัวกรองของงบที่แสดงอยู่ — ใช้ตอนแตกยอด (drill-down)
  ({int reportId, int periodId, int? branchId, Map<int, int?> dims})? _runArgs;
  int _pdfKey = 0;

  @override
  void initState() {
    super.initState();
    _allowedBranches = _authService.allowedBranches;
    _loadMasterData();
  }

  Future<void> _loadMasterData() async {
    setState(() => _isLoading = true);
    try {
      _headers = await _authService.getAuthHeader();
      _company = await _companyService.fetchCompany();

      _reportMasters = await _reportService.fetchReportMasters();

      // โหลด dimension types + values
      final types = await _dimService.fetchActiveTypes();
      final valResults = await Future.wait(
        types.map((t) => _dimService.fetchValuesByType(t.typeCode)),
      );
      setState(() {
        _dimTypes = types;
        for (int i = 0; i < types.length; i++) {
          _dimValues[types[i].typeCode] = valResults[i];
        }
      });
      if (_reportMasters.isNotEmpty) {
        _selectedReport = _reportMasters.first;
      }

      _fiscalYears = await _periodService.fetchActiveFiscalYears();
      if (_fiscalYears.isNotEmpty) {
        final now = DateTime.now();
        try {
          _selectedYear = _fiscalYears.firstWhere((fy) =>
              now.isAfter(fy.yearStartDate) && now.isBefore(fy.yearEndDate));
        } catch (_) {
          _selectedYear = _fiscalYears.first;
        }
        await _loadPeriods(_selectedYear!.id);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_isEnglish ? 'Error loading master data: $e' : 'เกิดข้อผิดพลาดในการโหลดข้อมูลหลัก: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadPeriods(int yearId) async {
    final ps = await _periodService.fetchPostingPeriodsByFiscalYearId(yearId);
    setState(() {
      _periods = ps;
      _selectedPeriod = ps.isNotEmpty ? ps.last : null;
    });
  }

  Future<void> _runReport() async {
    if (_selectedReport == null || _selectedPeriod == null) return;
    setState(() => _isLoading = true);
    try {
      final data = await _reportService.generateReport(
        _selectedReport!['id'],
        _selectedPeriod!.id,
        branchId: _selectedBranchId,
        dim1Id: _dimSelections[1],
        dim2Id: _dimSelections[2],
        dim3Id: _dimSelections[3],
        dim4Id: _dimSelections[4],
        dim5Id: _dimSelections[5],
        isEnglish: _isEnglish,
      );
      setState(() {
        _reportData = data;
        _runArgs = (
          reportId: _selectedReport!['id'] as int,
          periodId: _selectedPeriod!.id,
          branchId: _selectedBranchId,
          dims: Map<int, int?>.from(_dimSelections),
        );
        _pdfKey++;
      });
      // รายการบัญชีที่ยังเป็นร่างตั้งแต่ต้นปีถึงงวดหลัก (ไม่อยู่ในยอดของงบ)
      try {
        final j = await glReportGet('gl_report/pending_drafts', {
          'fiscal_year_id': '${_selectedYear?.id ?? ''}',
          'period_to_id': '${_selectedPeriod!.id}',
          if (_selectedBranchId != null) 'branch_ids': '$_selectedBranchId',
        });
        if (mounted) setState(() => _pendingCount = (j['count'] as num?)?.toInt() ?? 0);
      } catch (_) {}
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_isEnglish ? 'Error: $e' : 'เกิดข้อผิดพลาด: $e')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // =========================================================================
  // HELPER: แปลงข้อมูลจาก Database เป็น PDF Styles
  // =========================================================================
  // pw.TextAlign _getPdfTextAlign(String align) {
  //   switch (align.toUpperCase()) {
  //     case 'CENTER':
  //       return pw.TextAlign.center;
  //     case 'RIGHT':
  //       return pw.TextAlign.right;
  //     default:
  //       return pw.TextAlign.left;
  //   }
  // }

  // pw.Alignment _getPdfAlignment(String align) {
  //   switch (align.toUpperCase()) {
  //     case 'CENTER':
  //       return pw.Alignment.center;
  //     case 'RIGHT':
  //       return pw.Alignment.centerRight;
  //     default:
  //       return pw.Alignment.centerLeft;
  //   }
  // }

// ฟังก์ชันแทนที่ตัวแปร ($)
String _replaceVars(String text, pw.Context? context) {
    if (text.isEmpty) return "";
    
    final String companyName = _company?.displayName(_isEnglish) ?? "";
    final String reportName = _reportData?['report_name']?.toString() ?? "";
    final String periodName = _selectedPeriod?.periodName ?? "";
    final String fiscalYear = _selectedYear?.fyCode ?? "";
    final String userName = _headers?['UserName'] ?? "System";
    final String printDateStr = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

    String result = text
        .replaceAll(r'$companyName', companyName)
        .replaceAll(r'$reportName', reportName)
        .replaceAll(r'$periodName', periodName)
        .replaceAll(r'$fiscalYear', fiscalYear)
        .replaceAll(r'$userName', userName)
        .replaceAll(r'$printDate', printDateStr);
    // ตัวแปรที่ engine คำนวณให้ ($periodEndDate, $amountUnit, $branchName, ...)
    result = finReportApplyVariables(result, _reportData);

    if (context != null) {
      try {
        result = result
            .replaceAll(r'$pageNumber', context.pageNumber.toString())
            .replaceAll(r'$pageCount', context.pagesCount.toString());
      } catch (_) {}
    }
    return result;
  }

  // ฟังก์ชันย่อยสำหรับวาด Row ใน PDF
  // pw.Widget _buildPdfRow(Map<String, dynamic> rowData, pw.Context context, pw.Font fontNormal, pw.Font fontBold, pw.Font fontItalic) {
  //   final List<dynamic> columns = rowData['columns'] ?? [];

  //   return pw.Padding(
  //     padding: const pw.EdgeInsets.symmetric(vertical: 2),
  //     child: pw.Row(
  //       crossAxisAlignment: pw.CrossAxisAlignment.start,
  //       children: columns.map((col) {
  //         final int flex = col['flex'] ?? 1;
  //         final String type = col['type'] ?? 'TEXT';
  //         final String dataType = col['data_type']?.toString() ?? '-'; // ดึงค่า data_type
  //         final style = col['style'] ?? {};
  //         final dynamic rawValue = col['value'];
          
  //         final int indent = int.tryParse(col['indent_level']?.toString() ?? '0') ?? 0;

  //         // ==========================================
  //         // 1. กรณีเป็นเส้นคั่น (DIVIDER) รองรับเส้นคู่
  //         // ==========================================
  //         if (type == 'DIVIDER') {
  //           return pw.Expanded(
  //             flex: flex,
  //             child: pw.Padding(
  //               padding: const pw.EdgeInsets.symmetric(vertical: 4),
  //               child: dataType == '=' 
  //                 ? pw.Column(
  //                     mainAxisSize: pw.MainAxisSize.min,
  //                     children: [
  //                       pw.Divider(thickness: 0.5, height: 1),
  //                       pw.SizedBox(height: 1.5), // ระยะห่างระหว่างเส้นคู่
  //                       pw.Divider(thickness: 0.5, height: 1),
  //                     ],
  //                   )
  //                 : pw.Divider(thickness: 0.5, height: 1), // เส้นเดี่ยวปกติ
  //             ),
  //           );
  //         }

  //         String displayVal = "";
  //         if (type == 'TEXT') {
  //           displayVal = _replaceVars(rawValue?.toString() ?? "", context);
  //         } else {
  //           double val = double.tryParse(rawValue?.toString() ?? '0') ?? 0;
  //           displayVal = val == 0 ? '-' : _currencyFormat.format(val);
  //         }

  //         pw.TextAlign align = pw.TextAlign.left;
  //         if (style['textAlign'] == 'CENTER') align = pw.TextAlign.center;
  //         if (style['textAlign'] == 'RIGHT') align = pw.TextAlign.right;

  //         return pw.Expanded(
  //           flex: flex,
  //           child: pw.Padding(
  //             padding: pw.EdgeInsets.only(left: indent * 20.0),
  //             child: pw.Text(
  //               displayVal,
  //               textAlign: align,
  //               style: pw.TextStyle(
  //                 font: (style['fontWeight'] == 'BOLD' ? fontBold 
  //                           : (style['fontWeight'] == 'ITALIC' ? fontItalic 
  //                               : fontNormal)),
  //                 fontSize: (style['fontSize'] ?? 10).toDouble(),
  //               ),
  //             ),
  //           ),
  //         );
  //       }).toList(),
  //     ),
  //   );
  // }

  pw.Widget _buildPdfRow(Map<String, dynamic> rowData, pw.Context context, pw.Font fontNormal, pw.Font fontBold, pw.Font fontItalic) {
    final List<dynamic> columns = rowData['columns'] ?? [];
    
    // ดึงค่าตั้งค่าการแสดงผลวงเล็บ (ถ้าไม่มีให้ default เป็น true)
    final bool useParenthesis = _reportData?['parenthesis_for_minus'] ?? true;

    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: columns.map((col) {
          final int flex = col['flex'] ?? 1;
          final String type = col['type'] ?? 'TEXT';
          final String dataType = col['data_type']?.toString() ?? '-';
          final style = col['style'] ?? {};
          final dynamic rawValue = col['value'];
          
          final int indent = int.tryParse(col['indent_level']?.toString() ?? '0') ?? 0;

          if (type == 'DIVIDER') {
            return pw.Expanded(
              flex: flex,
              child: pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 4),
                child: dataType == '=' 
                  ? pw.Column(
                      mainAxisSize: pw.MainAxisSize.min,
                      children: [
                        pw.Divider(thickness: 0.5, height: 0.5),
                        pw.SizedBox(height: 0.5),
                        pw.Divider(thickness: 2, height: 2),
                      ],
                    )
                  : pw.Divider(thickness: 0.5, height: 1),
              ),
            );
          }

          String displayVal = "";
          if (type == 'TEXT') {
            displayVal = _replaceVars(rawValue?.toString() ?? "", context);
          } else if (col['error'] != null) {
            displayVal = '#ERR';
          } else {
            // จัดการตัวเลขและการแสดงผลค่าติดลบ
            // จำนวนทศนิยมตามที่ตั้งในงบ — ปัดแล้วเป็นศูนย์แสดง '-'
            double val = double.tryParse(rawValue?.toString() ?? '0') ?? 0;
            final numFmt = FinReportTableView.numberFormat(_reportData);
            final String absText = numFmt.format(val.abs());
            if (absText == numFmt.format(0)) {
              displayVal = '-';
            } else if (val < 0 && useParenthesis) {
              // ถ้าค่าน้อยกว่า 0 และตั้งให้ใส่วงเล็บ ให้ใช้ .abs() เอาเครื่องหมายลบออกก่อนแล้วครอบด้วย ()
              displayVal = '($absText)';
            } else {
              // กรณีปกติ (ยอดบวก หรือ ยอดติดลบที่ต้องการให้โชว์เครื่องหมายลบ)
              displayVal = val < 0 ? '-$absText' : absText;
            }
          }

          pw.TextAlign align = pw.TextAlign.left;
          if (style['textAlign'] == 'CENTER') align = pw.TextAlign.center;
          if (style['textAlign'] == 'RIGHT') align = pw.TextAlign.right;

          return pw.Expanded(
            flex: flex,
            child: pw.Padding(
              padding: pw.EdgeInsets.only(left: indent * 20.0),
              child: pw.Text(
                displayVal,
                textAlign: align,
                style: pw.TextStyle(
                  font: (style['fontWeight'] == 'BOLD' ? fontBold 
                            : (style['fontWeight'] == 'ITALIC' ? fontItalic 
                                : fontNormal)),
                  fontSize: (style['fontSize'] ?? 10).toDouble(),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // ─── Excel Export ────────────────────────────────────────────────────────────

  Future<void> _exportExcel() async {
    if (_reportData == null) return;
    _isExporting = true;
    setState(() {});
    try {
      final ex = Excel.createExcel();
      ex.rename('Sheet1', 'Financial');
      final s = ex['Financial'];

      final List<dynamic> allRows = _reportData!['data'] ?? [];
      // รวมหัวคอลัมน์อัตโนมัติ (จากคอลัมน์ระดับรายงาน) ด้วย เพื่อให้ Excel มีหัวคอลัมน์
      // บรรทัดเส้นใต้ยอดเงิน (line_row) ใช้กับ PDF/หน้าจอ — ไม่ส่งออกเป็นแถวว่างใน Excel
      final bodyRows = allRows
          .where((r) => (r['row_type'] == 'BODY' || r['auto_column_header'] == true) && r['line_row'] != true)
          .toList();
      final reportName = _reportData?['report_name']?.toString() ?? 'รายงานงบการเงิน';

      // หน่วยของงบ (พันบาท/ล้านบาท) — ยอดใน Excel เป็นยอดหลังหารหน่วยแล้ว
      final int unit = (_reportData?['amount_unit'] as num?)?.toInt() ?? 1;
      final String unitText = unit == 1 ? '' : '  |  ${_isEnglish ? 'Unit' : 'หน่วย'}: ${_reportData?['variables']?['amountUnit'] ?? unit}';
      final int decimals = (_reportData?['decimal_places'] as num?)?.toInt() ?? 2;
      // หัวมาตรฐาน 3 บรรทัด (ชุดรายงานกลาง) — หัวคอลัมน์มาจากแถวหัวคอลัมน์อัตโนมัติของงบ
      int r = reportExcelHeader(s,
              isEnglish: _isEnglish,
              company: _company?.displayName(_isEnglish) ?? '',
              title: reportName,
              condition: '${_condition(_isEnglish)}$unitText',
              userName: _headers?['UserName'] ?? '',
              columns: const []) -
          1;
      final bool firstIsHeader = bodyRows.isNotEmpty && bodyRows.first['auto_column_header'] == true;
      for (final rowData in bodyRows) {
        final List<dynamic> columns = (rowData['columns'] as List?) ?? [];
        int c = 0;
        for (final col in columns) {
          final String type = col['type']?.toString() ?? 'TEXT';
          final style = col['style'] ?? {};
          final dynamic rawValue = col['value'];
          final bool bold = style['fontWeight'] == 'BOLD';
          final String textAlign = style['textAlign']?.toString() ?? 'LEFT';
          final HorizontalAlign align = textAlign == 'RIGHT'
              ? HorizontalAlign.Right
              : (textAlign == 'CENTER' ? HorizontalAlign.Center : HorizontalAlign.Left);

          if (type == 'DIVIDER') {
            c++;
            continue;
          }

          if (type == 'TEXT') {
            _xlCell(s, r, c, _replaceVars(rawValue?.toString() ?? '', null), bold: bold, align: align);
          } else if (col['error'] != null) {
            _xlCell(s, r, c, '#ERR', bold: bold, align: HorizontalAlign.Right);
          } else {
            // ปัดตามจำนวนทศนิยมของงบ ให้ตรงกับที่พิมพ์
            final double raw = double.tryParse(rawValue?.toString() ?? '0') ?? 0;
            final double val = double.parse(raw.toStringAsFixed(decimals));
            _xlCell(s, r, c, val == 0 ? TextCellValue('') : DoubleCellValue(val), bold: bold, align: HorizontalAlign.Right);
          }
          c++;
        }
        r++;
      }

      final bytes = ex.encode();
      if (bytes == null) return;
      await downloadFile(reportExcelFreeze(bytes, firstIsHeader ? 5 : 4), reportFileName(reportName, reportName, _isEnglish));
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _xlCell(Sheet s, int r, int c, dynamic v,
      {ExcelColor? bg, HorizontalAlign? align, bool bold = false}) {
    final cell = s.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r));
    cell.value = v is CellValue ? v : (v is double ? DoubleCellValue(v) : TextCellValue(v?.toString() ?? ''));
    cell.cellStyle = CellStyle(
      backgroundColorHex: bg ?? ExcelColor.none,
      horizontalAlign: align ?? HorizontalAlign.Left,
      bold: bold,
    );
  }

  // ฟังก์ชันหลักสำหรับสร้างหน้า PDF
  Future<Uint8List> _generatePdf(PdfPageFormat baseFormat) async {
    final doc = pw.Document();
    final fontData = await rootBundle.load('assets/fonts/THSarabun.ttf');
    final fontBoldData = await rootBundle.load('assets/fonts/THSarabun Bold.ttf');
    final fontItalicData = await rootBundle.load('assets/fonts/THSarabun Italic.ttf');
    final fontNormal = pw.Font.ttf(fontData);
    final fontBold = pw.Font.ttf(fontBoldData);
    final fontItalic = pw.Font.ttf(fontItalicData);

    final config = _reportData!['page_config'] ?? {};
    final isLandscape = config['orientation'] == 'LANDSCAPE';
    final List<dynamic> margins = config['margins'] ?? [30, 30, 30, 30]; 

    final pageFormat = (isLandscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4.portrait).copyWith(
      marginTop: margins[0].toDouble(),
      marginRight: margins[1].toDouble(),
      marginBottom: margins[2].toDouble(),
      marginLeft: margins[3].toDouble(),
    );

    final List<dynamic> allRows = _reportData!['data'] ?? [];
    final headerRows = allRows.where((r) => r['row_type'] == 'HEADER').toList();
    final bodyRows = allRows.where((r) => r['row_type'] == 'BODY').toList();
    final footerRows = allRows.where((r) => r['row_type'] == 'FOOTER').toList();

    doc.addPage(pw.MultiPage(
      pageFormat: dotMatrixPage(pageFormat),
      theme: pw.ThemeData.withFont(base: fontNormal, bold: fontBold),
      header: (context) => pw.Column(
        children: headerRows.map((row) => _buildPdfRow(row, context, fontNormal, fontBold, fontItalic)).toList(),
      ),
      footer: (context) => pw.Column(
        children: footerRows.map((row) => _buildPdfRow(row, context, fontNormal, fontBold, fontItalic)).toList(),
      ),
      build: (context) {
        // บรรทัดที่ตั้ง "ขึ้นหน้าใหม่ก่อนพิมพ์" (page_break_before) — ไม่ขึ้นหน้าว่างถ้าเป็นบรรทัดแรก
        return [
          for (var i = 0; i < bodyRows.length; i++) ...[
            if (i > 0 && bodyRows[i]['page_break_before'] == true) pw.NewPage(),
            _buildPdfRow(bodyRows[i], context, fontNormal, fontBold, fontItalic),
          ],
        ];
      },
    ));

    return doc.save();
  }

  // ── เงื่อนไขที่บันทึกไว้ ──
  Map<String, dynamic> _presetNow() => {
        'report': _selectedReport?['id'],
        'branch': _selectedBranchId,
        'dims': {for (final e in _dimSelections.entries) if (e.value != null) '${e.key}': e.value},
      };

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _selectedReport = _reportMasters.where((r) => r['id'] == p['report']).firstOrNull ?? _selectedReport;
      final b = (p['branch'] as num?)?.toInt();
      _selectedBranchId = _allowedBranches.any((x) => x.branchId == b) ? b : null;
      _dimSelections = {for (final e in ((p['dims'] as Map?) ?? const {}).entries) int.parse('${e.key}'): (e.value as num?)?.toInt()};
    });
    _runReport();
  }

  String _condition(bool e) {
    final parts = <String>[
      if (_selectedReport != null) '${_selectedReport!['report_code']}',
      '${e ? 'FY' : 'ปี'} ${_selectedYear?.fyCode ?? ''}',
      if (_selectedPeriod != null) '${e ? 'period' : 'งวด'} ${_selectedPeriod!.periodName}',
      _selectedBranchId == null
          ? (e ? 'all branches' : 'ทุกสาขา')
          : '${e ? 'branch' : 'สาขา'} ${_allowedBranches.where((b) => b.branchId == _selectedBranchId).firstOrNull?.branchCode ?? ''}',
      for (final t in _dimTypes)
        if (_dimSelections[t.slotNo] != null)
          '${e && (t.nameEng ?? '').isNotEmpty ? t.nameEng : t.nameThai}: ${(_dimValues[t.typeCode] ?? const []).where((v) => v.id == _dimSelections[t.slotNo]).firstOrNull?.valueCode ?? ''}',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final perm = MenuScope.of(context);
    final canExport = perm?.canExport ?? true;
    _canPrint = perm?.canPrint ?? true;
    final th = ScreenTheme.of(context);
    InputDecoration dec() => const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8));
    const ddStyle = TextStyle(fontSize: 12.5, color: Colors.black87);
    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: th.bar,
        foregroundColor: Colors.white,
        actions: [IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Reload' : 'โหลดใหม่', onPressed: _isLoading ? null : _loadMasterData), const SizedBox(width: 4)],
      ),
      body: _isLoading && _reportMasters.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ReportShell(
              title: e ? 'Financial statements' : 'งบการเงิน',
              condition: _condition(e),
              generating: _isLoading,
              onGenerate: _selectedReport == null || _selectedPeriod == null ? null : _runReport,
              actions: [
                if (_canPrint) ReportBarButton('PDF', Icons.picture_as_pdf_outlined, _reportData != null ? () => setState(() => _tab = 1) : null),
                if (canExport) ReportBarButton('Excel', Icons.grid_on_outlined, _reportData != null && !_isExporting ? _exportExcel : null),
              ],
              filters: [
                ReportFilterCard(no: 1, title: e ? 'Statement and period' : 'งบการเงินและงวด', color: ImKit.gDoc, children: [
                  ReportLabel(e ? 'Financial statement (from the statement designer)' : 'งบการเงิน (จากหน้าออกแบบงบการเงิน)'),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    value: _selectedReport?['id'] as int?,
                    decoration: dec(),
                    style: ddStyle,
                    items: [
                      for (final r in _reportMasters)
                        DropdownMenuItem(
                            value: r['id'] as int,
                            child: Text("${r['report_code']} - ${e ? (r['report_name_eng'] ?? r['report_name_thai']) : r['report_name_thai']}", overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (id) => setState(() => _selectedReport = _reportMasters.where((r) => r['id'] == id).firstOrNull),
                  ),
                  ReportLabel(e ? 'Fiscal year' : 'ปีบัญชี'),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    value: _selectedYear?.id,
                    decoration: dec(),
                    style: ddStyle,
                    items: [for (final y in _fiscalYears) DropdownMenuItem(value: y.id, child: Text(y.fyCode))],
                    onChanged: (id) async {
                      final y = _fiscalYears.where((x) => x.id == id).firstOrNull;
                      if (y == null) return;
                      setState(() => _selectedYear = y);
                      await _loadPeriods(y.id);
                    },
                  ),
                  ReportLabel(e ? 'Base period (columns are set in the designer)' : 'งวดหลัก (คอลัมน์ตั้งที่หน้าออกแบบ)'),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    value: _selectedPeriod?.id,
                    decoration: dec(),
                    style: ddStyle,
                    items: [
                      for (final p in _periods)
                        DropdownMenuItem(value: p.id, child: Text('${p.periodName} ${DateFormat('dd/MM/yyyy').format(p.periodEndDate)}', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (id) => setState(() => _selectedPeriod = _periods.where((p) => p.id == id).firstOrNull),
                  ),
                  if (_allowedBranches.isNotEmpty) ...[
                    ReportLabel(e ? 'Branch' : 'สาขา'),
                    Wrap(spacing: 4, runSpacing: 4, children: [
                      ReportChip(e ? 'All branches' : 'ทุกสาขา', _selectedBranchId == null, () => setState(() => _selectedBranchId = null)),
                      for (final b in _allowedBranches)
                        Tooltip(message: b.branchNameThai, child: ReportChip(b.branchCode, _selectedBranchId == b.branchId, () => setState(() => _selectedBranchId = b.branchId))),
                    ]),
                  ],
                ]),
                if (_dimTypes.isNotEmpty)
                  ReportFilterCard(no: 2, title: e ? 'Dimensions' : 'มิติ', color: ImKit.gParty, children: [
                    for (final t in _dimTypes)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: GlDimensionPickerField(
                          dimType: t,
                          values: _dimValues[t.typeCode] ?? const [],
                          selected: (_dimValues[t.typeCode] ?? const <GlDimensionValue>[]).where((v) => v.id == _dimSelections[t.slotNo]).firstOrNull,
                          isDense: true,
                          onSelected: (val) => setState(() => _dimSelections[t.slotNo] = val?.id),
                        ),
                      ),
                    Text(e ? 'Blank = all values' : 'ว่าง = ทุกค่า', style: const TextStyle(fontSize: 11, color: ImKit.ink3)),
                  ]),
                ReportFilterCard(no: _dimTypes.isNotEmpty ? 3 : 2, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
                  ReportPresetBar(reportKey: 'gl_fin', current: _presetNow, onApply: _applyPreset),
                ]),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                      e
                          ? 'Rows, columns, margins and paper size are set in the financial statement designer.'
                          : 'แถว คอลัมน์ ระยะขอบ และขนาดกระดาษ ตั้งที่หน้าออกแบบงบการเงิน',
                      style: const TextStyle(fontSize: 11.5, color: ImKit.ink2)),
                ),
              ],
              body: _reportData == null
                  ? Center(
                      child: Text(_reportMasters.isEmpty ? (e ? 'No active financial statement in the designer' : 'ยังไม่มีงบการเงินที่เปิดใช้ในหน้าออกแบบ') : (e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"'),
                          style: const TextStyle(color: ImKit.ink2)))
                  : _result(e, canExport),
            ),
    );
  }

  Widget _result(bool e, bool canExport) {
    final rows = ((_reportData?['data'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final body = rows.where((r) => r['row_type'] == 'BODY' && r['auto_column_header'] != true && r['line_row'] != true).length;
    final cols = rows.where((r) => r['auto_column_header'] == true).map((r) => ((r['columns'] as List?) ?? const []).length).fold(0, (m, v) => v > m ? v : m);
    final errs = ((_reportData?['formula_errors'] as List?) ?? const []).length;
    final unit = _reportData?['variables']?['amountUnit'];
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Statement' : 'งบการเงิน', '${_selectedReport?['report_code'] ?? ''}', '${_reportData?['report_name'] ?? ''}'),
          ImKpi(e ? 'Rows' : 'แถว', '$body', cols > 0 ? (e ? '$cols columns' : '$cols คอลัมน์') : ''),
          ImKpi(e ? 'Amount unit' : 'หน่วยยอดเงิน', '${unit ?? (e ? 'Baht' : 'บาท')}', e ? '${_reportData?['decimal_places'] ?? 2} decimals' : 'ทศนิยม ${_reportData?['decimal_places'] ?? 2} ตำแหน่ง'),
          ImKpi(e ? 'Formula errors' : 'สูตรผิด', '$errs', errs > 0 ? (e ? 'shown as #ERR · fix in the designer' : 'แสดงเป็น #ERR · แก้ที่หน้าออกแบบ') : (e ? 'all formulas OK' : 'สูตรถูกต้องทั้งหมด'), warn: errs > 0),
          ImKpi(e ? 'Draft entries' : 'รายการร่างค้าง', '$_pendingCount', e ? 'not posted · not in these figures' : 'ยังไม่ผ่านรายการ · ไม่อยู่ในยอด',
              warn: _pendingCount > 0, onTap: _pendingCount > 0 ? () => ImKit.openMenu(context, 'GlEntryScreen', 'บันทึกรายการบัญชี', 'Journal entries', e) : null),
        ]),
        if (errs > 0) ...[const SizedBox(height: 8), _buildFormulaErrorBanner(e)],
        const SizedBox(height: 12),
        ReportTabs(
            labels: [e ? 'On-screen (click amounts to drill down)' : 'ตารางบนจอ (คลิกยอดเพื่อดูรายละเอียด)', if (_canPrint) (e ? 'Print preview (PDF)' : 'ตัวอย่างพิมพ์ (PDF)'), if (canExport) 'Excel'],
            index: _tab.clamp(0, (_canPrint ? 1 : 0) + (canExport ? 1 : 0)),
            onChanged: (i) => setState(() => _tab = i)),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: switch ((_tab, _canPrint)) {
              (0, _) => _buildTableTab(),
              (1, true) => _buildPdfTab(),
              _ => _excelTab(e),
            },
          ),
        ),
      ]),
    );
  }

  Widget _excelTab(bool e) {
    final name = _reportData?['report_name']?.toString() ?? '';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.grid_on_outlined, size: 40, color: ImKit.ink3),
          const SizedBox(height: 10),
          Text(reportFileName(name, name, e), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(
              e
                  ? 'Same rows and columns as the on-screen statement · standard 3-line header + frozen column header · amounts rounded to the statement decimals'
                  : 'แถวและคอลัมน์เดียวกับงบบนจอ · หัวมาตรฐาน 3 บรรทัด + ตรึงแถวหัวคอลัมน์ · ยอดปัดตามทศนิยมของงบ',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
          const SizedBox(height: 14),
          FilledButton.icon(onPressed: _isExporting ? null : _exportExcel, icon: const Icon(Icons.download, size: 16), label: Text(e ? 'Download Excel' : 'ดาวน์โหลด Excel')),
        ]),
      ),
    );
  }

  Widget _buildFormulaErrorBanner(bool isEnglish) {
    final errors = (_reportData?['formula_errors'] as List?) ?? const [];
    if (errors.isEmpty) return const SizedBox.shrink();

    String reason(Map e) {
      final d = (e['detail'] as Map?) ?? const {};
      final ref = d['row_code'] != null
          ? '${d['row_code']}'
          : d['row'] != null ? '(R${d['row']}, C${d['col']})' : (d['code'] != null ? '[${d['code']}]' : '');
      switch (e['code']) {
        case 'UNKNOWN_REF':
          return isEnglish ? 'cell $ref not found' : 'ไม่พบช่อง $ref';
        case 'NOT_NUMERIC':
          return isEnglish ? 'cell $ref is not a number' : 'ช่อง $ref ไม่ใช่ตัวเลข';
        case 'CIRCULAR':
          return isEnglish ? 'circular reference' : 'สูตรอ้างอิงวนกัน';
        case 'REF_ERROR':
          return isEnglish ? 'referenced cell $ref has an error' : 'ช่องที่อ้างถึง $ref มีข้อผิดพลาด';
        default:
          return isEnglish ? 'syntax error: ${e['message']}' : 'รูปแบบสูตรผิด: ${e['message']}';
      }
    }

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 140),
      color: Colors.red.shade50,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.error_outline, color: Colors.red.shade700, size: 18),
              const SizedBox(width: 6),
              Text(
                isEnglish
                    ? '${errors.length} formula error(s) — shown as #ERR'
                    : 'พบสูตรคำนวณผิด ${errors.length} ช่อง — แสดงเป็น #ERR',
                style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.bold),
              ),
            ]),
            const SizedBox(height: 4),
            ...errors.map((e) {
              final m = e as Map;
              return Text(
                '(${m['row_code'] ?? 'R${m['row_seq_no']}'}, C${m['column_seq_no']})  ${m['formula_text'] ?? ''}  →  ${reason(m)}',
                style: TextStyle(fontSize: 12, color: Colors.red.shade900),
              );
            }),
          ],
        ),
      ),
    );
  }

Widget _buildTableTab() {
    return FinReportTableView(
      reportData: _reportData!,
      resolveText: (text) => _replaceVars(text, null),
      onDrill: _openDrill,
      drillTooltip: _isEnglish ? 'Click to see accounts and ledger entries' : 'คลิกเพื่อดูรายบัญชีและรายการบัญชี',
      pageBreakLabel: _isEnglish ? 'New page' : 'ขึ้นหน้าใหม่',
    );
  }

  // แตกยอดของช่อง — ใช้งบ/งวด/สาขา/มิติเดียวกับตอนสั่งพิมพ์ (ไม่ใช่ค่าที่เพิ่งเปลี่ยนในตัวกรอง)
  void _openDrill(Map<String, dynamic> row, Map<String, dynamic> cell) {
    final args = _runArgs;
    if (args == null || row['row_id'] == null) return;
    final header = ((_reportData?['data'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .where((r) => r['auto_column_header'] == true)
        .expand((r) => (r['columns'] as List).cast<Map<String, dynamic>>())
        .where((c) => c['seq_no'] == cell['seq_no'])
        .map((c) => _replaceVars(c['value']?.toString() ?? '', null))
        .firstOrNull;
    showFinReportDrillDialog(
      context,
      rowId: row['row_id'],
      colSeqNo: cell['seq_no'],
      isEnglish: _isEnglish,
      columnTitle: header,
      accountCode: row['account_code'] as String?,
      fetch: (drill) => _reportService.generateReport(
        args.reportId,
        args.periodId,
        branchId: args.branchId,
        dim1Id: args.dims[1],
        dim2Id: args.dims[2],
        dim3Id: args.dims[3],
        dim4Id: args.dims[4],
        dim5Id: args.dims[5],
        isEnglish: _isEnglish,
        drill: drill,
      ),
    );
  }

  Widget _buildPdfTab() {
    final name = _reportData?['report_name']?.toString() ?? '';
    return ZoomablePdfPreview(
      documentVersion: _pdfKey,
      build: (format) => _generatePdf(format),
      initialPageFormat: PdfPageFormat.a4,
      canChangeOrientation: false,
      canDebug: false,
      allowPrinting: _canPrint,
      allowSharing: _canPrint,
      pdfFileName: reportFileName(name, name, _isEnglish, ext: 'pdf'),
    );
  }
}
