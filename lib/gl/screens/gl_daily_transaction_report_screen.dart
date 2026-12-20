// lib/gl/screens/gl_daily_transaction_report_screen.dart — ธุรกรรมบัญชีแยกประเภท (สมุดรายวัน) แบบ B บนชุดรายงานกลาง
//   (user 2026-12-01, project_gl_reports_kit)
//   ซ้าย: ช่วงเวลาและสาขา / เอกสาร (วันที่ ประเภท เลขที่ อ้างอิง เฉพาะไม่สมดุล) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + แท็บ ตารางบนจอ (จัดกลุ่มตามเอกสาร ย่อ/ขยายได้) / PDF (รูปแบบเดิม) / Excel (แถวเดียวกรองต่อได้)
//   backend: GET /gl_daily_transaction (period_from_id, period_to_id, branch_ids) + /gl_daily_transaction/doc_types
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:excel/excel.dart' hide Border, TextSpan;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';
import '../../cd/services/cd_branch_service.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../../utils/file_download.dart';
import '../../widgets/zoomable_pdf_preview.dart';
import '../models/gl_dimension.dart';
import '../services/gl_dimension_service.dart';
import '../widgets/gl_report_range.dart';

/// เอกสาร 1 ใบ + บรรทัดที่อยู่ในเงื่อนไข
class _Doc {
  final Map<String, dynamic> h;
  final List<Map<String, dynamic>> lines;
  _Doc(this.h) : lines = ((h['details'] as List?) ?? const []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
  int get id => (h['header_id'] as num).toInt();
  double get dr => lines.fold(0.0, (s, l) => s + glNum(l['debit_lc']));
  double get cr => lines.fold(0.0, (s, l) => s + glNum(l['credit_lc']));
  bool get balanced => (dr - cr).abs() < 0.005;
  String get code => '${h['doc_code'] ?? ''}';
  String get no => '${h['doc_no'] ?? ''}';
}

class DailyTransactionReportScreen extends StatefulWidget {
  const DailyTransactionReportScreen({super.key});

  @override
  State<DailyTransactionReportScreen> createState() => _DailyTransactionReportScreenState();
}

class _DailyTransactionReportScreenState extends State<DailyTransactionReportScreen> {
  final _range = GlRange();
  final _money = NumberFormat('#,##0.00');
  final _df = DateFormat('dd/MM/yyyy');
  final _ymd = DateFormat('yyyy-MM-dd');
  final _noFrom = TextEditingController(), _noTo = TextEditingController();
  final _refNoFrom = TextEditingController(), _refNoTo = TextEditingController();

  Company? _company;
  String _userName = '';
  List<Map<String, dynamic>> _glTypes = [], _refTypes = [];
  List<GlDimensionType> _dimTypes = [];
  Map<int, String> _dimCode = {};
  Map<int, String> _branchCode = {};
  bool _loading = true;
  bool _generating = false;
  String? _error;

  // เงื่อนไข
  DateTime? _dateFrom, _dateTo;
  final Set<String> _docCodes = {};
  bool _useRef = false;
  final Set<String> _refCodes = {};
  DateTime? _refFrom, _refTo;
  bool _onlyUnbalanced = false;

  // ผลลัพธ์
  List<_Doc> _docs = [];
  ({int count, double debit}) _pending = (count: 0, debit: 0.0);
  String _runLabel = '';
  bool _generated = false;
  int _tab = 0;
  int _pdfKey = 0;
  final Set<int> _collapsed = {};
  bool _isEnglish = false;
  String _title = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_noFrom, _noTo, _refNoFrom, _refNoTo]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final headers = await AuthService().getAuthHeader();
      _userName = headers['UserName'] ?? '';
      _company = await CompanyService().fetchCompany();
      await _range.init();
      final types = ((await glReportGet('gl_daily_transaction/doc_types', {})) as List).map((x) => Map<String, dynamic>.from(x as Map)).toList();
      _glTypes = types.where((d) => d['sys_module'] == '01').toList();
      _refTypes = types.where((d) => d['sys_module'] != '01').toList();
      _dimTypes = await GlDimensionService().fetchActiveTypes();
      final codes = <int, String>{};
      for (final t in _dimTypes) {
        for (final v in await GlDimensionService().fetchValuesByType(t.typeCode, includeInactive: true)) {
          codes[v.id] = v.valueCode;
        }
      }
      _dimCode = codes;
      _branchCode = {for (final b in await BranchService().fetchRows()) if (b.id != null) b.id!: b.branchCode};
      if (mounted) setState(() => _loading = false);
    } catch (ex) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = ex.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  // ── ประมวลผล ──
  Future<void> _generate() async {
    if (_range.year == null) return;
    setState(() => _generating = true);
    String t(TextEditingController c) => c.text.trim();
    try {
      final j = await glReportGet('gl_daily_transaction', {
        ..._range.params(),
        if (_dateFrom != null) 'doc_date_from': _ymd.format(_dateFrom!),
        if (_dateTo != null) 'doc_date_to': _ymd.format(_dateTo!),
        if (_docCodes.isNotEmpty) 'doc_codes': _docCodes.join(','),
        if (t(_noFrom).isNotEmpty) 'doc_no_from': t(_noFrom),
        if (t(_noTo).isNotEmpty) 'doc_no_to': t(_noTo),
        if (_useRef && _refCodes.isNotEmpty) 'ref_doc_codes': _refCodes.join(','),
        if (_useRef && t(_refNoFrom).isNotEmpty) 'ref_doc_no_from': t(_refNoFrom),
        if (_useRef && t(_refNoTo).isNotEmpty) 'ref_doc_no_to': t(_refNoTo),
        if (_useRef && _refFrom != null) 'ref_doc_date_from': _ymd.format(_refFrom!),
        if (_useRef && _refTo != null) 'ref_doc_date_to': _ymd.format(_refTo!),
      }) as List;
      final pend = await _range.pendingDrafts();
      if (!mounted) return;
      setState(() {
        _docs = j.map((x) => _Doc(Map<String, dynamic>.from(x as Map))).toList();
        _pending = pend;
        _runLabel = _range.label(_isEnglish);
        _generated = true;
        _collapsed
          ..clear()
          ..addAll(_docs.length > 200 ? _docs.map((d) => d.id) : const <int>[]);
        _pdfKey++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  List<_Doc> get _shown => _onlyUnbalanced ? _docs.where((d) => !d.balanced).toList() : _docs;

  String _d(dynamic v) {
    final d = parseLocalDateNullable(v);
    return d == null ? '' : _df.format(d);
  }

  String _fmt(double v) => v.abs() < 0.005 ? '' : _money.format(v);
  String _typeName(Map<String, dynamic> t, bool e) => e && '${t['doc_name_eng'] ?? ''}'.trim().isNotEmpty ? '${t['doc_name_eng']}' : '${t['doc_name_thai'] ?? ''}';
  String _accName(Map<String, dynamic> l, bool e) =>
      e && '${l['account_name_eng'] ?? ''}'.trim().isNotEmpty ? '${l['account_name_eng']}' : '${l['account_name_thai'] ?? ''}';
  String _ref(_Doc d) => '${d.h['ref_doc_code'] ?? ''} ${d.h['ref_doc_no'] ?? ''}'.trim();

  String _dimText(Map<String, dynamic> l) {
    final parts = <String>[];
    final br = l['branch_id'] == null ? '' : (_branchCode[(l['branch_id'] as num).toInt()] ?? '');
    if (br.isNotEmpty) parts.add(br);
    for (final t in _dimTypes) {
      final id = l['dim${t.slotNo}_id'];
      final code = id == null ? '' : (_dimCode[(id as num).toInt()] ?? '');
      if (code.isNotEmpty) parts.add(code);
    }
    return parts.join('/');
  }

  String _condition(bool e) {
    final all = e ? 'All' : 'ทั้งหมด';
    String rng(String a, String b) => a.isEmpty && b.isEmpty ? all : '${a.isEmpty ? all : a} - ${b.isEmpty ? all : b}';
    return [
      _runLabel.isEmpty ? _range.label(e) : _runLabel,
      if (_dateFrom != null || _dateTo != null) '${e ? 'Doc date' : 'วันที่เอกสาร'}: ${rng(_dateFrom == null ? '' : _df.format(_dateFrom!), _dateTo == null ? '' : _df.format(_dateTo!))}',
      '${e ? 'Doc type' : 'ประเภท'}: ${_docCodes.isEmpty ? all : _docCodes.join(', ')}',
      if (_noFrom.text.trim().isNotEmpty || _noTo.text.trim().isNotEmpty) '${e ? 'Doc no.' : 'เลขที่'}: ${rng(_noFrom.text.trim(), _noTo.text.trim())}',
      if (_useRef) '${e ? 'Ref type' : 'ประเภทอ้างอิง'}: ${_refCodes.isEmpty ? all : _refCodes.join(', ')}',
      if (_onlyUnbalanced) e ? 'Unbalanced documents only' : 'เฉพาะเอกสารไม่สมดุล',
    ].join('  |  ');
  }

  String _summary(bool e) {
    final l = _shown;
    final dr = l.fold(0.0, (s, d) => s + d.dr), cr = l.fold(0.0, (s, d) => s + d.cr);
    final pend = _pending.count > 0 ? (e ? ' · ${_pending.count} draft entries not included' : ' · รายการร่างค้าง ${_pending.count} รายการ (ไม่รวมในยอด)') : '';
    return e
        ? '${l.length} documents · debit ${_money.format(dr)} / credit ${_money.format(cr)}$pend'
        : '${l.length} เอกสาร · เดบิต ${_money.format(dr)} / เครดิต ${_money.format(cr)}$pend';
  }

  // ── เงื่อนไขที่บันทึกไว้ ──
  Map<String, dynamic> _presetNow() => {
        ..._range.toPreset(),
        'docCodes': _docCodes.toList(),
        'useRef': _useRef,
        'refCodes': _refCodes.toList(),
        'unbal': _onlyUnbalanced,
      };

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _range.applyPreset(p);
      _docCodes
        ..clear()
        ..addAll(((p['docCodes'] as List?) ?? const []).map((x) => '$x'));
      _useRef = p['useRef'] == true;
      _refCodes
        ..clear()
        ..addAll(((p['refCodes'] as List?) ?? const []).map((x) => '$x'));
      _onlyUnbalanced = p['unbal'] == true;
    });
    _generate();
  }

  // ── PDF (รูปแบบเดิม: แถบเอกสาร / บรรทัด / รวม) ──
  Future<Uint8List> _pdf(PdfPageFormat format) async {
    final e = _isEnglish;
    final title = _title;
    final doc = pw.Document();
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));
    const widths = {0: pw.FlexColumnWidth(1.2), 1: pw.FlexColumnWidth(3.0), 2: pw.FlexColumnWidth(1.5), 3: pw.FlexColumnWidth(2.5), 4: pw.FlexColumnWidth(1.5), 5: pw.FlexColumnWidth(1.5)};
    pw.Widget c(String s, {bool b = false, bool right = false, bool center = false}) => pw.Padding(
        padding: const pw.EdgeInsets.all(3),
        child: pw.Text(s,
            textAlign: center ? pw.TextAlign.center : (right ? pw.TextAlign.right : pw.TextAlign.left),
            style: pw.TextStyle(fontSize: 10, fontWeight: b ? pw.FontWeight.bold : null)));
    final header = pw.Table(columnWidths: widths, border: pw.TableBorder.all(color: PdfColors.grey700, width: 0.5), children: [
      pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey300), children: [
        for (final h in e ? ['Account Code', 'Account Name', 'Branch/Dim', 'Description', 'Debit', 'Credit'] : ['รหัสบัญชี', 'ชื่อบัญชี', 'สาขา/มิติ', 'คำอธิบายรายการ', 'เดบิต', 'เครดิต'])
          c(h, b: true, center: true),
      ]),
    ]);
    final body = <pw.Widget>[];
    for (final d in _shown) {
      final h = d.h;
      final ref = [
        if (_ref(d).isNotEmpty) '${e ? 'Ref' : 'อ้างอิง'}: ${_ref(d)}',
        if (_d(h['ref_doc_date']).isNotEmpty) _d(h['ref_doc_date']),
      ].join('  ');
      body.add(pw.Table(columnWidths: const {0: pw.FlexColumnWidth(8.2), 1: pw.FlexColumnWidth(3.0)}, children: [
        pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey200), children: [
          pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(6, 4, 4, 4),
            child: pw.Text('${e ? 'Date' : 'วันที่'}: ${_d(h['doc_date'])}   ${d.code}  ${d.no}  ${'${h['description'] ?? ''}'.isNotEmpty ? '| ${h['description']}' : ''}',
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11)),
          ),
          pw.Padding(padding: const pw.EdgeInsets.fromLTRB(4, 4, 6, 4), child: pw.Text(ref, textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 11))),
        ]),
      ]));
      body.add(pw.Table(
        columnWidths: widths,
        border: const pw.TableBorder(left: pw.BorderSide(width: 0.5), right: pw.BorderSide(width: 0.5), verticalInside: pw.BorderSide(width: 0.1, color: PdfColors.grey400)),
        children: [
          for (final l in d.lines)
            pw.TableRow(children: [
              c('${l['account_code'] ?? ''}'),
              c(_accName(l, e)),
              c(_dimText(l)),
              c('${l['description'] ?? ''}'),
              c(_fmt(glNum(l['debit_lc'])), right: true),
              c(_fmt(glNum(l['credit_lc'])), right: true),
            ]),
        ],
      ));
      body.add(pw.Table(
        columnWidths: const {0: pw.FlexColumnWidth(8.2), 1: pw.FlexColumnWidth(1.5), 2: pw.FlexColumnWidth(1.5)},
        border: pw.TableBorder.all(width: 0.5),
        children: [
          pw.TableRow(children: [
            c(d.balanced ? (e ? 'Total' : 'รวม') : (e ? 'Total (NOT balanced)' : 'รวม (ไม่สมดุล)'), b: true, right: true),
            c(_money.format(d.dr), b: true, right: true),
            c(_money.format(d.cr), b: true, right: true),
          ]),
        ],
      ));
      body.add(pw.SizedBox(height: 10));
    }
    doc.addPage(pw.MultiPage(
      pageFormat: dotMatrixPage(PdfPageFormat.a4.landscape),
      theme: pw.ThemeData.withFont(base: font, bold: bold),
      margin: const pw.EdgeInsets.all(20),
      header: (ctx) => reportPdfHeader(ctx,
          isEnglish: e,
          company: _company?.displayName(e) ?? '',
          title: title,
          condition: _condition(e),
          summary: _summary(e),
          userName: _userName,
          printedAt: reportPrintedAt(),
          tableHeader: header),
      footer: (ctx) => reportPdfFooter(ctx, isEnglish: e, title: title),
      build: (ctx) => body.isEmpty ? [pw.Text(e ? 'No data' : 'ไม่มีข้อมูล')] : body,
    ));
    return doc.save();
  }

  // ── Excel: 1 แถวต่อบรรทัดบัญชี มีข้อมูลเอกสารทุกแถว ──
  List<String> _xlCols(bool e) => [
        e ? 'Date' : 'วันที่',
        e ? 'Doc type' : 'ประเภท',
        e ? 'Doc no.' : 'เลขที่',
        e ? 'Doc description' : 'คำอธิบายเอกสาร',
        e ? 'Reference' : 'อ้างอิง',
        e ? 'Ref date' : 'วันที่อ้างอิง',
        e ? 'Line' : 'ลำดับ',
        e ? 'Account code' : 'รหัสบัญชี',
        e ? 'Account name' : 'ชื่อบัญชี',
        e ? 'Branch / dimension' : 'สาขา / มิติ',
        e ? 'Line description' : 'คำอธิบายรายการ',
        e ? 'Debit' : 'เดบิต',
        e ? 'Credit' : 'เครดิต',
        e ? 'Balanced' : 'สมดุล',
      ];

  List<List<Object>> _xlRows(bool e) {
    final out = <List<Object>>[];
    double dr = 0, cr = 0;
    for (final d in _shown) {
      final h = d.h;
      for (final l in d.lines) {
        final a = glNum(l['debit_lc']), b = glNum(l['credit_lc']);
        dr += a;
        cr += b;
        out.add([
          _d(h['doc_date']), d.code, d.no, '${h['description'] ?? ''}', _ref(d), _d(h['ref_doc_date']), (l['line_no'] as num?)?.toInt() ?? '',
          '${l['account_code'] ?? ''}', _accName(l, e), _dimText(l), '${l['description'] ?? ''}', a == 0 ? '' : a, b == 0 ? '' : b,
          d.balanced ? (e ? 'Yes' : 'สมดุล') : (e ? 'No' : 'ไม่สมดุล'),
        ]);
      }
    }
    out.add([e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', '', '', '', '', '', '', '', '', dr, cr, '']);
    return out;
  }

  Future<void> _excel() async {
    final e = _isEnglish;
    try {
      final ex = Excel.createExcel();
      ex.rename('Sheet1', 'DailyTransaction');
      final s = ex['DailyTransaction'];
      var r = reportExcelHeader(s,
          isEnglish: e,
          company: _company?.displayName(e) ?? '',
          title: _title,
          condition: _condition(e),
          userName: _userName,
          columns: _xlCols(e),
          widths: [11, 8, 16, 34, 20, 11, 6, 12, 34, 16, 34, 15, 15, 10]);
      for (final v in _xlRows(e)) {
        for (var c = 0; c < v.length; c++) {
          final x = v[c];
          s.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r)).value =
              x is int ? IntCellValue(x) : (x is double ? DoubleCellValue(x) : TextCellValue('$x'));
        }
        r++;
      }
      final bytes = ex.encode();
      if (bytes == null) return;
      await downloadFile(reportExcelFreeze(bytes, 5), reportFileName('ธุรกรรมบัญชีแยกประเภท', 'DailyTransaction', e));
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
  }

  // ── หน้าจอ ──
  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final menu = MenuScope.of(context);
    final canPrint = menu?.canPrint ?? true;
    final canExport = menu?.canExport ?? true;
    _title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Daily Transaction' : 'ธุรกรรมบัญชีแยกประเภท'));
    final th = ScreenTheme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: th.bar,
        foregroundColor: Colors.white,
        actions: [IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Reload' : 'โหลดใหม่', onPressed: _loading ? null : _load), const SizedBox(width: 4)],
      ),
      body: _loading && _glTypes.isEmpty && _error == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
              : ReportShell(
                  title: e ? 'Journal transactions' : 'ธุรกรรมบัญชีแยกประเภท',
                  condition: _generated ? _runLabel : _range.label(e),
                  generating: _generating,
                  onGenerate: _range.year == null ? null : _generate,
                  actions: [
                    if (canPrint) ReportBarButton('PDF', Icons.picture_as_pdf_outlined, _generated ? () => setState(() => _tab = 1) : null),
                    if (canExport) ReportBarButton('Excel', Icons.grid_on_outlined, _generated && _docs.isNotEmpty ? _excel : null),
                  ],
                  filters: _filters(e),
                  body: !_generated
                      ? Center(
                          child: Text(_range.year == null ? (e ? 'No active fiscal year' : 'ไม่พบปีบัญชีที่เปิดใช้') : (e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"'),
                              style: const TextStyle(color: ImKit.ink2)))
                      : _result(e, canPrint, canExport),
                ),
    );
  }

  Widget _dateField(String hint, DateTime? v, ValueChanged<DateTime?> on) => InkWell(
        onTap: () async {
          final d = await showDatePicker(context: context, initialDate: v ?? _range.startDate ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
          if (d != null) setState(() => on(d));
        },
        child: InputDecorator(
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            suffixIcon: v == null ? const Icon(Icons.calendar_today, size: 14) : InkWell(onTap: () => setState(() => on(null)), child: const Icon(Icons.close, size: 16)),
            suffixIconConstraints: const BoxConstraints(minWidth: 26, minHeight: 20),
          ),
          child: Text(v == null ? hint : _df.format(v), style: TextStyle(fontSize: 12.5, color: v == null ? ImKit.ink3 : null)),
        ),
      );

  Widget _textField(TextEditingController c, String hint) => TextField(
        controller: c,
        style: const TextStyle(fontSize: 12.5),
        decoration: InputDecoration(isDense: true, hintText: hint, border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
      );

  Widget _typeChips(List<Map<String, dynamic>> types, Set<String> sel, bool e) => Wrap(spacing: 4, runSpacing: 4, children: [
        ReportChip(e ? 'All' : 'ทั้งหมด', sel.isEmpty, () => setState(sel.clear)),
        for (final t in types)
          Tooltip(
            message: _typeName(t, e),
            child: ReportChip('${t['doc_code']}', sel.contains('${t['doc_code']}'), () => setState(() => sel.contains('${t['doc_code']}') ? sel.remove('${t['doc_code']}') : sel.add('${t['doc_code']}'))),
          ),
      ]);

  List<Widget> _filters(bool e) => [
        GlRangeCard(range: _range, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 2, title: e ? 'Documents' : 'เอกสาร', color: ImKit.gParty, children: [
          ReportLabel(e ? 'Document date (blank = whole period range)' : 'วันที่เอกสาร (ว่าง = ตามงวด)'),
          Row(children: [
            Expanded(child: _dateField(e ? 'From' : 'ตั้งแต่', _dateFrom, (v) => _dateFrom = v)),
            const SizedBox(width: 6),
            Expanded(child: _dateField(e ? 'To' : 'ถึง', _dateTo, (v) => _dateTo = v)),
          ]),
          ReportLabel(e ? 'Document type' : 'ประเภทเอกสาร'),
          _typeChips(_glTypes, _docCodes, e),
          ReportLabel(e ? 'Document no.' : 'เลขที่เอกสาร'),
          Row(children: [Expanded(child: _textField(_noFrom, e ? 'From' : 'ตั้งแต่')), const SizedBox(width: 6), Expanded(child: _textField(_noTo, e ? 'To' : 'ถึง'))]),
          ReportCheck(e ? 'Filter by source document' : 'กรองตามเอกสารอ้างอิง', _useRef, (v) => setState(() => _useRef = v), hint: 'AR / AP / IM / CM…'),
          if (_useRef) ...[
            ReportLabel(e ? 'Source document type' : 'ประเภทเอกสารอ้างอิง'),
            _typeChips(_refTypes, _refCodes, e),
            ReportLabel(e ? 'Source document no.' : 'เลขที่อ้างอิง'),
            Row(children: [Expanded(child: _textField(_refNoFrom, e ? 'From' : 'ตั้งแต่')), const SizedBox(width: 6), Expanded(child: _textField(_refNoTo, e ? 'To' : 'ถึง'))]),
            ReportLabel(e ? 'Source document date' : 'วันที่อ้างอิง'),
            Row(children: [
              Expanded(child: _dateField(e ? 'From' : 'ตั้งแต่', _refFrom, (v) => _refFrom = v)),
              const SizedBox(width: 6),
              Expanded(child: _dateField(e ? 'To' : 'ถึง', _refTo, (v) => _refTo = v)),
            ]),
          ],
          ReportCheck(e ? 'Unbalanced documents only' : 'เฉพาะเอกสารไม่สมดุล', _onlyUnbalanced, (v) => setState(() {
                _onlyUnbalanced = v;
                _pdfKey++;
              }),
              hint: _range.branches.isNotEmpty ? (e ? 'multi-branch documents show only the chosen branch lines' : 'เอกสารหลายสาขาแสดงเฉพาะบรรทัดของสาขาที่เลือก') : null),
        ]),
        ReportFilterCard(no: 3, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'gl_daily', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  Widget _result(bool e, bool canPrint, bool canExport) {
    final l = _shown;
    final dr = l.fold(0.0, (s, d) => s + d.dr), cr = l.fold(0.0, (s, d) => s + d.cr);
    final lines = l.fold(0, (s, d) => s + d.lines.length);
    final unbal = _docs.where((d) => !d.balanced).length;
    final ok = (dr - cr).abs() < 0.005;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Documents' : 'เอกสาร', '${l.length}', e ? '$lines lines' : '$lines บรรทัด'),
          ImKpi(e ? 'Total debit' : 'เดบิตรวม', _money.format(dr), e ? 'posted entries only' : 'เฉพาะที่ผ่านรายการแล้ว'),
          ImKpi(e ? 'Total credit' : 'เครดิตรวม', _money.format(cr),
              ok ? (e ? 'debit = credit · balanced' : 'เดบิต = เครดิต · สมดุล') : (e ? 'difference ${_money.format(dr - cr)}' : 'ผลต่าง ${_money.format(dr - cr)}'),
              warn: !ok),
          ImKpi(e ? 'Unbalanced documents' : 'เอกสารไม่สมดุล', '$unbal', _onlyUnbalanced ? (e ? 'showing these only' : 'กำลังแสดงเฉพาะรายการนี้') : (e ? 'press to show only these' : 'กดเพื่อดูเฉพาะรายการนี้'),
              warn: unbal > 0,
              onTap: () => setState(() {
                    _onlyUnbalanced = !_onlyUnbalanced;
                    _pdfKey++;
                  })),
          ImKpi(e ? 'Draft entries' : 'รายการร่างค้าง', '${_pending.count}', e ? 'not posted · not in these figures' : 'ยังไม่ผ่านรายการ · ไม่อยู่ในยอด',
              warn: _pending.count > 0, onTap: _pending.count > 0 ? () => ImKit.openMenu(context, 'GlEntryScreen', 'บันทึกรายการบัญชี', 'Journal entries', e) : null),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: ReportTabs(
                labels: [e ? 'On-screen table' : 'ตารางบนจอ', if (canPrint) (e ? 'Print preview (PDF)' : 'ตัวอย่างพิมพ์ (PDF)'), if (canExport) 'Excel'],
                index: _tab.clamp(0, (canPrint ? 1 : 0) + (canExport ? 1 : 0)),
                onChanged: (i) => setState(() => _tab = i)),
          ),
          if (_tab == 0) ...[
            TextButton.icon(onPressed: () => setState(_collapsed.clear), icon: const Icon(Icons.unfold_more, size: 16), label: Text(e ? 'Expand all' : 'ขยายทั้งหมด')),
            TextButton.icon(
                onPressed: () => setState(() => _collapsed.addAll(_docs.map((d) => d.id))), icon: const Icon(Icons.unfold_less, size: 16), label: Text(e ? 'Collapse all' : 'ย่อทั้งหมด')),
          ],
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: l.isEmpty
                ? Center(child: Text(e ? 'No documents match the conditions' : 'ไม่พบเอกสารตามเงื่อนไข', style: const TextStyle(color: ImKit.ink2)))
                : switch ((_tab, canPrint)) {
                    (0, _) => _table(e, l),
                    (1, true) => ZoomablePdfPreview(
                        documentVersion: _pdfKey,
                        build: _pdf,
                        initialPageFormat: PdfPageFormat.a4.landscape,
                        canChangeOrientation: false,
                        canDebug: false,
                        allowPrinting: canPrint,
                        allowSharing: canPrint,
                        pdfFileName: reportFileName('ธุรกรรมบัญชีแยกประเภท', 'DailyTransaction', e, ext: 'pdf'),
                      ),
                    _ => _excelPreview(e),
                  },
          ),
        ),
      ]),
    );
  }

  // ตารางบนจอ: แถบเอกสาร (กดย่อ/ขยาย) + บรรทัดบัญชี
  Widget _table(bool e, List<_Doc> docs) {
    final th = ScreenTheme.of(context);
    const cols = <double>[110, 300, 130, 320, 124, 124];
    final width = cols.fold<double>(0, (s, c) => s + c) + 28;
    final leftW = cols.take(4).fold<double>(0, (s, c) => s + c);
    final items = <(_Doc, Map<String, dynamic>?)>[];
    for (final d in docs) {
      items.add((d, null));
      if (!_collapsed.contains(d.id)) items.addAll(d.lines.map((l) => (d, l)));
    }
    TextStyle numSt({bool b = false, Color? c}) => TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null, color: c, fontFeatures: const [FontFeature.tabularFigures()]);
    Widget cell(int i, String s, {TextStyle? st, bool right = false}) =>
        SizedBox(
            width: cols[i],
            // ช่องไฟระหว่างคอลัมน์ (2026-12-20)
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: right ? TextAlign.right : TextAlign.left, style: st ?? const TextStyle(fontSize: 12.5))));
    final heads = [e ? 'Account' : 'รหัสบัญชี', e ? 'Account name' : 'ชื่อบัญชี', e ? 'Branch/dim' : 'สาขา/มิติ', e ? 'Description' : 'คำอธิบายรายการ', e ? 'Debit' : 'เดบิต', e ? 'Credit' : 'เครดิต'];
    Widget content(ScrollController v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: const Color(0xFFF6F8FA),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(children: [
              for (var i = 0; i < heads.length; i++) cell(i, heads[i], right: i >= 4, st: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2)),
            ]),
          ),
          const Divider(height: 1, color: Color(0xFFDDE3EA)),
          Expanded(
            child: ListView.builder(
              controller: v,
              itemCount: items.length,
              itemBuilder: (_, i) {
                final (d, l) = items[i];
                if (l == null) {
                  final col = _collapsed.contains(d.id);
                  final ref = _ref(d);
                  return InkWell(
                    onTap: () => setState(() => col ? _collapsed.remove(d.id) : _collapsed.add(d.id)),
                    child: Container(
                      color: d.balanced ? const Color(0xFFF3F5F6) : ImKit.redSoft,
                      padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
                      child: Row(children: [
                        SizedBox(
                          width: leftW + 4,
                          child: Row(children: [
                            Icon(col ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink2),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text.rich(
                                TextSpan(children: [
                                  TextSpan(text: '${_d(d.h['doc_date'])}   ', style: const TextStyle(color: ImKit.ink2)),
                                  TextSpan(text: '${d.code} ${d.no}', style: TextStyle(fontWeight: FontWeight.w700, color: th.ink)),
                                  if ('${d.h['description'] ?? ''}'.isNotEmpty) TextSpan(text: '   ${d.h['description']}', style: const TextStyle(fontWeight: FontWeight.w500)),
                                  if (ref.isNotEmpty) TextSpan(text: '   · ${e ? 'ref' : 'อ้างอิง'} $ref ${_d(d.h['ref_doc_date'])}', style: const TextStyle(color: ImKit.ink3, fontSize: 12)),
                                ]),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                            if (!d.balanced) ...[const SizedBox(width: 6), ImKit.chip(e ? 'Unbalanced' : 'ไม่สมดุล', Colors.white, ImKit.red)],
                          ]),
                        ),
                        cell(4, _money.format(d.dr), right: true, st: numSt(b: true, c: d.balanced ? th.ink : ImKit.red)),
                        cell(5, _money.format(d.cr), right: true, st: numSt(b: true, c: d.balanced ? th.ink : ImKit.red)),
                      ]),
                    ),
                  );
                }
                return Container(
                  constraints: const BoxConstraints(minHeight: 30),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                  child: Row(children: [
                    cell(0, '${l['account_code'] ?? ''}', st: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: th.ink)),
                    cell(1, _accName(l, e)),
                    cell(2, _dimText(l), st: const TextStyle(fontSize: 12, color: ImKit.ink2)),
                    Tooltip(message: '${l['description'] ?? ''}', waitDuration: const Duration(milliseconds: 600), child: cell(3, '${l['description'] ?? ''}')),
                    cell(4, _fmt(glNum(l['debit_lc'])), right: true, st: numSt()),
                    cell(5, _fmt(glNum(l['credit_lc'])), right: true, st: numSt()),
                  ]),
                );
              },
            ),
          ),
          Container(
            decoration: BoxDecoration(color: const Color(0xFFF6F8FA), border: Border(top: BorderSide(color: th.ink, width: 1.2))),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Text(_summary(e), style: TextStyle(fontWeight: FontWeight.w700, color: th.ink, fontSize: 12.5)),
          ),
        ]);
    return ReportScroll2D(minWidth: width, builder: content);
  }

  // ตัวอย่าง Excel (30 แถวแรก) + ปุ่มดาวน์โหลด
  Widget _excelPreview(bool e) {
    final cols = _xlCols(e);
    final all = _xlRows(e);
    final rows = all.take(30).toList();
    final fn = reportFileName('ธุรกรรมบัญชีแยกประเภท', 'DailyTransaction', e);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(children: [
          Expanded(
            child: Text(
                e
                    ? '$fn · ${all.length} rows · header 3 lines + frozen column header · document info on every row for filtering'
                    : '$fn · ${all.length} แถว · หัว 3 บรรทัด + ตรึงแถวหัวตาราง · มีข้อมูลเอกสารทุกแถวไว้กรองต่อ',
                style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
          ),
          FilledButton.icon(onPressed: _excel, icon: const Icon(Icons.download, size: 16), label: Text(e ? 'Download Excel' : 'ดาวน์โหลด Excel')),
        ]),
      ),
      const Divider(height: 1, color: ImKit.line),
      Expanded(
        child: ReportScroll2D(
          builder: (v) => SingleChildScrollView(
            controller: v,
            padding: const EdgeInsets.all(10),
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: TableBorder.all(color: const Color(0xFFD4D4D4)),
              children: [
                TableRow(decoration: const BoxDecoration(color: Color(0xFFD9E2EC)), children: [
                  for (final c in cols) Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3), child: Text(c, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                ]),
                for (final r in rows)
                  TableRow(children: [
                    for (final v in r)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: Text(v is double ? _money.format(v) : '$v',
                                textAlign: v is double ? TextAlign.right : TextAlign.left, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                      ),
                  ]),
              ],
            ),
          ),
        ),
      ),
      if (all.length > 30)
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(e ? 'Showing the first 30 of ${all.length} rows — the file has them all' : 'แสดง 30 แถวแรกจาก ${all.length} แถว — ในไฟล์มีครบทุกแถว',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ),
    ]);
  }
}
