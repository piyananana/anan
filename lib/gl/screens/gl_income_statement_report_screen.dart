// lib/gl/screens/gl_income_statement_report_screen.dart — งบกำไรขาดทุน แบบ B บนชุดรายงานกลาง (user 2026-12-01, project_gl_reports_kit)
//   ซ้าย: ช่วงเวลาและสาขา / คอลัมน์และรูปแบบ (งวดที่เลือก, สะสมต้นปี, ปีก่อน + ผลต่าง, % ของรายได้, ระดับ) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (รายได้ ค่าใช้จ่าย กำไรสุทธิ อัตรากำไร เทียบปีก่อน รายการร่างค้าง) + แท็บ ตารางบนจอ / PDF / Excel
//   backend: GET /gl_income_statement → {rows:[cur, ytd, prev_cur, prev_ytd], prev_fy_code}
//     ไม่นับรายการปิดบัญชีสิ้นปี; รายได้ = เครดิต − เดบิต, ค่าใช้จ่าย = เดบิต − เครดิต (บัญชีหักแสดงติดลบ)
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:excel/excel.dart' hide Border, TextSpan;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_company_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../../utils/file_download.dart';
import '../../widgets/zoomable_pdf_preview.dart';
import '../widgets/gl_report_range.dart';

class _A {
  final int id;
  final int? parentId;
  final String code, nameTh, nameEn, type;
  final bool header;
  final Map<String, double?> v;
  int level = 0;
  bool hasKids = false;
  _A(Map<String, dynamic> j)
      : id = (j['account_id'] as num).toInt(),
        parentId = (j['parent_id'] as num?)?.toInt(),
        code = '${j['account_code'] ?? ''}',
        nameTh = '${j['account_name_thai'] ?? ''}',
        nameEn = '${j['account_name_eng'] ?? ''}',
        type = '${j['account_type'] ?? ''}',
        header = j['is_header'] == true,
        v = {for (final k in ['cur', 'ytd', 'prev_cur', 'prev_ytd']) k: j[k] == null ? null : glNum(j[k])};
  String name(bool e) => e && nameEn.trim().isNotEmpty ? nameEn : nameTh;
}

/// คอลัมน์ตัวเลข: key = cur/ytd/prev_cur/prev_ytd/diff_cur/diff_ytd/pct_cur/pct_ytd
typedef _Col = ({String key, String label, bool pct});

class IncomeStatementReportScreen extends StatefulWidget {
  const IncomeStatementReportScreen({super.key});

  @override
  State<IncomeStatementReportScreen> createState() => _IncomeStatementReportScreenState();
}

class _IncomeStatementReportScreenState extends State<IncomeStatementReportScreen> {
  static const _sections = ['REVENUE', 'EXPENSE'];
  final _range = GlRange();
  final _money = NumberFormat('#,##0.00');
  final _pctF = NumberFormat('#,##0.0');

  Company? _company;
  String _userName = '';
  bool _loading = true;
  bool _generating = false;
  String? _error;

  // เงื่อนไข
  bool _colCur = true, _colYtd = true, _colPrev = false, _colPct = false;
  int _maxLevel = 0;
  bool _headerTotals = false;
  bool _hideZero = true;
  bool _showCode = false;
  bool _pageBreak = false;

  // ผลลัพธ์
  List<_A> _rows = [];
  String? _prevFy;
  ({int count, double debit}) _pending = (count: 0, debit: 0.0);
  String _runLabel = '';
  Map<String, String> _runParams = {};
  bool _generated = false;
  int _tab = 0;
  int _pdfKey = 0;
  bool _isEnglish = false;
  String _title = '';

  @override
  void initState() {
    super.initState();
    _load();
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

  Future<void> _generate() async {
    if (_range.year == null) return;
    setState(() => _generating = true);
    try {
      final j = await glReportGet('gl_income_statement', _range.params()) as Map;
      final pend = await _range.pendingDrafts();
      final rows = ((j['rows'] as List?) ?? const []).map((x) => _A(Map<String, dynamic>.from(x as Map))).toList();
      final byId = {for (final a in rows) a.id: a};
      for (final a in rows) {
        var lv = 0;
        int? p = a.parentId;
        while (p != null && byId.containsKey(p) && lv < 20) {
          lv++;
          p = byId[p]!.parentId;
        }
        a.level = lv;
        if (a.parentId != null) byId[a.parentId]?.hasKids = true;
      }
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _prevFy = j['prev_fy_code'] as String?;
        _pending = pend;
        _runParams = _range.params();
        _runLabel = _range.label(_isEnglish);
        _generated = true;
        _pdfKey++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  // ── คอลัมน์ ──
  String get _rangeShort {
    final f = _range.from, t = _range.to;
    if (t == null) return '';
    return f == null || f.id == t.id ? t.periodName : '${f.periodName}–${t.periodName}';
  }

  List<_Col> _cols(bool e) {
    final out = <_Col>[];
    final main = [if (_colCur) 'cur', if (_colYtd) 'ytd'];
    if (main.isEmpty) main.add('ytd');
    for (final k in main) {
      final lbl = k == 'cur' ? (e ? 'Period $_rangeShort' : 'งวด $_rangeShort') : (e ? 'Year to date' : 'สะสมต้นปี');
      out.add((key: k, label: lbl, pct: false));
      if (_colPct) out.add((key: 'pct_$k', label: '%', pct: true));
      if (_colPrev && _prevFy != null) {
        out.add((key: 'prev_$k', label: '${e ? 'FY' : 'ปี'} $_prevFy', pct: false));
        out.add((key: 'diff_$k', label: e ? 'Change' : 'ผลต่าง', pct: false));
      }
    }
    return out;
  }

  double _sec(String type, String k) => _rows.where((a) => !a.header && a.type == type).fold(0.0, (s, a) => s + (a.v[k] ?? 0));
  double _net(String k) => _sec('REVENUE', k) - _sec('EXPENSE', k);

  /// ค่าของคอลัมน์จากชุดค่า base (cur/ytd/prev_*) — pct = เทียบรายได้รวมของคอลัมน์นั้น
  double? _val(Map<String, double?> v, String key) {
    if (key.startsWith('diff_')) {
      final k = key.substring(5);
      return (v[k] ?? 0) - (v['prev_$k'] ?? 0);
    }
    if (key.startsWith('pct_')) {
      final k = key.substring(4);
      final rev = _sec('REVENUE', k);
      return rev.abs() < 0.005 ? null : (v[k] ?? 0) / rev * 100;
    }
    return v[key];
  }

  Map<String, double?> _secV(String type) => {for (final k in ['cur', 'ytd', 'prev_cur', 'prev_ytd']) k: _sec(type, k)};
  Map<String, double?> get _netV => {for (final k in ['cur', 'ytd', 'prev_cur', 'prev_ytd']) k: _net(k)};

  String _fmt(double? v, bool pct, {bool blankZero = true}) {
    if (v == null) return '';
    if (blankZero && v.abs() < 0.005) return '';
    final s = pct ? _pctF.format(v.abs()) : _money.format(v.abs());
    return v < 0 ? '($s)' : s;
  }

  bool _zero(_A a) => a.v.values.every((x) => (x ?? 0).abs() < 0.005);
  bool _showAmt(_A a) => !a.header || _headerTotals || (_maxLevel > 0 && a.level + 1 >= _maxLevel) || !a.hasKids;

  List<_A> _secRows(String type) => _rows.where((a) {
        if (a.type != type) return false;
        if (_maxLevel > 0 && a.level >= _maxLevel) return false;
        if (_hideZero && _zero(a)) return false;
        return true;
      }).toList();

  String _secName(String t, bool e) => t == 'REVENUE' ? (e ? 'Revenue' : 'รายได้') : (e ? 'Expenses' : 'ค่าใช้จ่าย');

  String _condition(bool e) => [
        _runLabel.isEmpty ? _range.label(e) : _runLabel,
        if (_maxLevel > 0) '${e ? 'Level' : 'ระดับ'} 1-$_maxLevel',
        if (_colPrev) _prevFy == null ? (e ? 'No prior fiscal year' : 'ไม่มีปีบัญชีก่อนหน้า') : '${e ? 'Compared with FY' : 'เทียบปี'} $_prevFy',
        if (_hideZero) e ? 'Hide zero accounts' : 'ซ่อนบัญชียอดเป็นศูนย์',
        e ? 'Excludes year-end closing entry' : 'ไม่รวมรายการปิดบัญชีสิ้นปี',
      ].join('  |  ');

  String get _baseKey => _colYtd || !_colCur ? 'ytd' : 'cur';

  String _summary(bool e) {
    final k = _baseKey;
    final net = _net(k);
    final pend = _pending.count > 0 ? (e ? ' · ${_pending.count} draft entries not included' : ' · รายการร่างค้าง ${_pending.count} รายการ (ไม่รวมในยอด)') : '';
    return e
        ? 'Revenue ${_money.format(_sec('REVENUE', k))} · expenses ${_money.format(_sec('EXPENSE', k))} · net ${net >= 0 ? 'profit' : 'loss'} ${_money.format(net.abs())}$pend'
        : 'รายได้ ${_money.format(_sec('REVENUE', k))} · ค่าใช้จ่าย ${_money.format(_sec('EXPENSE', k))} · ${net >= 0 ? 'กำไรสุทธิ' : 'ขาดทุนสุทธิ'} ${_money.format(net.abs())}$pend';
  }

  // ── เงื่อนไขที่บันทึกไว้ ──
  Map<String, dynamic> _presetNow() => {
        ..._range.toPreset(),
        'cols': [if (_colCur) 'cur', if (_colYtd) 'ytd', if (_colPrev) 'prev', if (_colPct) 'pct'],
        'level': _maxLevel,
        'hdrTot': _headerTotals,
        'hideZero': _hideZero,
        'code': _showCode,
        'pageBreak': _pageBreak,
      };

  void _applyPreset(Map<String, dynamic> p) {
    final c = ((p['cols'] as List?) ?? const ['cur', 'ytd']).map((x) => '$x').toSet();
    setState(() {
      _range.applyPreset(p);
      _colCur = c.contains('cur');
      _colYtd = c.contains('ytd');
      _colPrev = c.contains('prev');
      _colPct = c.contains('pct');
      _maxLevel = (p['level'] as num?)?.toInt() ?? 0;
      _headerTotals = p['hdrTot'] == true;
      _hideZero = p['hideZero'] != false;
      _showCode = p['code'] == true;
      _pageBreak = p['pageBreak'] == true;
    });
    _generate();
  }

  void _drill(_A a) {
    // ใช้ช่วงของคอลัมน์ "งวดที่เลือก" ถ้าแสดง ไม่อย่างนั้นใช้ต้นปีถึงงวดสุดท้าย
    final p = {..._runParams};
    if (!_colCur && _range.periods.isNotEmpty) p['period_from_id'] = '${_range.periods.first.id}';
    showDialog(
        context: context,
        builder: (_) => GlAccountDrillDialog(
            accountId: a.id, title: '${a.code}  ${a.name(_isEnglish)}', creditNormal: a.type == 'REVENUE', params: p, rangeLabel: _runLabel, isEnglish: _isEnglish));
  }

  // ── PDF ──
  Future<Uint8List> _pdf(PdfPageFormat format) async {
    final e = _isEnglish;
    final title = _title;
    final cols = _cols(e);
    final doc = pw.Document();
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));
    final widths = <int, pw.TableColumnWidth>{0: const pw.FlexColumnWidth(6), for (var i = 0; i < cols.length; i++) i + 1: pw.FlexColumnWidth(cols[i].pct ? 1.0 : 2.2)};
    pw.Widget c(String s, {bool b = false, bool right = false, double left = 0, double size = 11.5}) => pw.Padding(
        padding: pw.EdgeInsets.fromLTRB(3 + left, 2.5, 3, 2.5),
        child: pw.Text(s, textAlign: right ? pw.TextAlign.right : pw.TextAlign.left, style: pw.TextStyle(fontSize: size, fontWeight: b ? pw.FontWeight.bold : null)));
    pw.Widget row(List<pw.Widget> cells, {PdfColor? bg, pw.Border? border}) =>
        pw.Table(columnWidths: widths, children: [pw.TableRow(decoration: pw.BoxDecoration(color: bg, border: border), children: cells)]);
    final header = row([c(e ? 'Account' : 'รายการ', b: true), for (final k in cols) c(k.label, b: true, right: true)],
        bg: PdfColors.grey300, border: const pw.Border(bottom: pw.BorderSide(color: PdfColors.grey800)));
    pw.Widget totalRow(String label, Map<String, double?> v, {bool net = false}) => row(
          [c(label, b: true), for (final k in cols) c(_fmt(_val(v, k.key), k.pct, blankZero: false), b: true, right: true)],
          bg: net ? PdfColors.grey200 : null,
          border: net
              ? const pw.Border(top: pw.BorderSide(color: PdfColors.grey800), bottom: pw.BorderSide(color: PdfColors.grey800, width: 2))
              : const pw.Border(top: pw.BorderSide(color: PdfColors.grey600, width: 0.6)),
        );
    final body = <pw.Widget>[];
    for (final t in _sections) {
      if (t == 'EXPENSE' && _pageBreak) body.add(pw.NewPage());
      body.add(pw.Container(
          margin: const pw.EdgeInsets.only(top: 6),
          padding: const pw.EdgeInsets.fromLTRB(6, 4, 6, 4),
          color: PdfColors.grey200,
          child: pw.Text(_secName(t, e), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12.5))));
      for (final a in _secRows(t)) {
        final show = _showAmt(a);
        body.add(row([
          c('${_showCode ? '${a.code}  ' : ''}${a.name(e)}', b: a.header, left: a.level * 10.0),
          for (final k in cols) c(show ? _fmt(_val(a.v, k.key), k.pct) : '', right: true, b: a.header),
        ]));
      }
      body.add(totalRow(e ? 'Total ${_secName(t, e).toLowerCase()}' : 'รวม${_secName(t, e)}', _secV(t)));
    }
    final netK = _net(_baseKey);
    body.add(pw.SizedBox(height: 6));
    body.add(totalRow(netK >= 0 ? (e ? 'Net profit' : 'กำไรสุทธิ') : (e ? 'Net loss' : 'ขาดทุนสุทธิ'), _netV, net: true));
    doc.addPage(pw.MultiPage(
      pageFormat: dotMatrixPage(cols.length > 4 ? PdfPageFormat.a4.landscape : PdfPageFormat.a4),
      theme: pw.ThemeData.withFont(base: font, bold: bold),
      margin: const pw.EdgeInsets.all(24),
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
      build: (ctx) => body,
    ));
    return doc.save();
  }

  // ── Excel ──
  List<String> _xlCols(bool e) => [e ? 'Section' : 'หมวด', e ? 'Level' : 'ระดับ', e ? 'Account code' : 'รหัสบัญชี', e ? 'Account name' : 'ชื่อบัญชี', for (final c in _cols(e)) c.label];

  List<List<Object>> _xlRows(bool e) {
    final cols = _cols(e);
    List<Object> vals(Map<String, double?> v, {bool blank = false}) => [for (final c in cols) blank ? '' : (_val(v, c.key) ?? '')];
    final out = <List<Object>>[];
    for (final t in _sections) {
      for (final a in _secRows(t)) {
        out.add([_secName(t, e), a.level + 1, a.code, a.name(e), ...vals(a.v, blank: !_showAmt(a))]);
      }
      out.add([_secName(t, e), '', '', e ? 'Total ${_secName(t, e).toLowerCase()}' : 'รวม${_secName(t, e)}', ...vals(_secV(t))]);
    }
    out.add(['', '', '', _net(_baseKey) >= 0 ? (e ? 'Net profit' : 'กำไรสุทธิ') : (e ? 'Net loss' : 'ขาดทุนสุทธิ'), ...vals(_netV)]);
    return out;
  }

  Future<void> _excel() async {
    final e = _isEnglish;
    try {
      final ex = Excel.createExcel();
      ex.rename('Sheet1', 'IncomeStatement');
      final s = ex['IncomeStatement'];
      final cols = _cols(e);
      var r = reportExcelHeader(s,
          isEnglish: e,
          company: _company?.displayName(e) ?? '',
          title: _title,
          condition: _condition(e),
          userName: _userName,
          columns: _xlCols(e),
          widths: [12, 7, 13, 44, for (final c in cols) c.pct ? 8.0 : 17.0]);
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
      await downloadFile(reportExcelFreeze(bytes, 5), reportFileName('งบกำไรขาดทุน', 'IncomeStatement', e));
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
    _title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Income Statement' : 'งบกำไรขาดทุน'));
    final th = ScreenTheme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: th.bar,
        foregroundColor: Colors.white,
        actions: [IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Reload' : 'โหลดใหม่', onPressed: _loading ? null : _load), const SizedBox(width: 4)],
      ),
      body: _loading && _range.years.isEmpty && _error == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
              : ReportShell(
                  title: e ? 'Income statement' : 'งบกำไรขาดทุน',
                  condition: _generated ? _runLabel : _range.label(e),
                  generating: _generating,
                  onGenerate: _range.year == null ? null : _generate,
                  actions: [
                    if (canPrint) ReportBarButton('PDF', Icons.picture_as_pdf_outlined, _generated ? () => setState(() => _tab = 1) : null),
                    if (canExport) ReportBarButton('Excel', Icons.grid_on_outlined, _generated && _rows.isNotEmpty ? _excel : null),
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

  List<Widget> _filters(bool e) {
    final depth = _rows.isEmpty ? 4 : _rows.fold(0, (m, a) => a.level + 1 > m ? a.level + 1 : m);
    void set(void Function() f) => setState(() {
          f();
          _pdfKey++;
        });
    return [
      GlRangeCard(range: _range, isEnglish: e, onChanged: () => setState(() {})),
      ReportFilterCard(no: 2, title: e ? 'Columns and layout' : 'คอลัมน์และรูปแบบ', color: ImKit.gParty, children: [
        ReportCheck(e ? 'Selected periods' : 'งวดที่เลือก', _colCur, (v) => set(() => _colCur = v)),
        ReportCheck(e ? 'Year to date' : 'สะสมตั้งแต่ต้นปี', _colYtd, (v) => set(() => _colYtd = v)),
        ReportCheck(e ? 'Prior year, same periods + change' : 'ปีก่อน ช่วงเดียวกัน + ผลต่าง', _colPrev, (v) => set(() => _colPrev = v),
            hint: _generated && _prevFy == null ? (e ? 'no prior fiscal year' : 'ไม่มีปีบัญชีก่อนหน้า') : null),
        ReportCheck(e ? '% of revenue' : '% ของรายได้', _colPct, (v) => set(() => _colPct = v)),
        ReportLabel(e ? 'Show down to level' : 'แสดงถึงระดับ'),
        ReportSeg<int>(options: [for (var i = 1; i < depth; i++) (i, '$i'), (0, e ? 'All' : 'ทุกระดับ')], value: _maxLevel, onChanged: (v) => set(() => _maxLevel = v)),
        ReportCheck(e ? 'Totals on header accounts' : 'ยอดรวมที่หัวบัญชี', _headerTotals, (v) => set(() => _headerTotals = v)),
        ReportCheck(e ? 'Hide zero accounts' : 'ซ่อนบัญชียอดเป็นศูนย์', _hideZero, (v) => set(() => _hideZero = v)),
        ReportCheck(e ? 'Show account codes' : 'แสดงรหัสบัญชี', _showCode, (v) => set(() => _showCode = v)),
        ReportCheck(e ? 'Expenses on a new page (PDF)' : 'ค่าใช้จ่ายขึ้นหน้าใหม่ (PDF)', _pageBreak, (v) => set(() => _pageBreak = v)),
      ]),
      ReportFilterCard(no: 3, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
        ReportPresetBar(reportKey: 'gl_is', current: _presetNow, onApply: _applyPreset),
      ]),
    ];
  }

  Widget _result(bool e, bool canPrint, bool canExport) {
    final k = _baseKey;
    final rev = _sec('REVENUE', k), exp = _sec('EXPENSE', k), net = _net(k);
    final margin = rev.abs() < 0.005 ? null : net / rev * 100;
    final prevNet = _prevFy == null ? null : _net('prev_$k');
    final kLabel = k == 'ytd' ? (e ? 'year to date' : 'สะสมต้นปี') : (e ? 'selected periods' : 'งวดที่เลือก');
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Revenue' : 'รายได้รวม', _money.format(rev), kLabel),
          ImKpi(e ? 'Expenses' : 'ค่าใช้จ่ายรวม', _money.format(exp), kLabel),
          ImKpi(net >= 0 ? (e ? 'Net profit' : 'กำไรสุทธิ') : (e ? 'Net loss' : 'ขาดทุนสุทธิ'), _money.format(net.abs()), e ? 'revenue − expenses' : 'รายได้ − ค่าใช้จ่าย', warn: net < 0),
          ImKpi(e ? 'Net margin' : 'อัตรากำไรสุทธิ', margin == null ? '-' : '${_pctF.format(margin)}%', e ? 'of revenue' : 'ของรายได้', warn: margin != null && margin < 0),
          ImKpi(
            e ? 'Vs prior year' : 'เทียบปีก่อน',
            prevNet == null ? '-' : _fmt(net - prevNet, false, blankZero: false),
            prevNet == null ? (e ? 'no prior fiscal year' : 'ไม่มีปีบัญชีก่อนหน้า') : (e ? 'net vs FY $_prevFy ${_money.format(prevNet)}' : 'กำไรสุทธิ เทียบปี $_prevFy ${_money.format(prevNet)}'),
            warn: prevNet != null && net < prevNet,
            onTap: prevNet == null ? null : () => setState(() => _colPrev = true),
          ),
          ImKpi(e ? 'Draft entries' : 'รายการร่างค้าง', '${_pending.count}', e ? 'not posted · not in these figures' : 'ยังไม่ผ่านรายการ · ไม่อยู่ในยอด',
              warn: _pending.count > 0, onTap: _pending.count > 0 ? () => ImKit.openMenu(context, 'GlEntryScreen', 'บันทึกรายการบัญชี', 'Journal entries', e) : null),
        ]),
        const SizedBox(height: 12),
        ReportTabs(
            labels: [e ? 'On-screen table' : 'ตารางบนจอ', if (canPrint) (e ? 'Print preview (PDF)' : 'ตัวอย่างพิมพ์ (PDF)'), if (canExport) 'Excel'],
            index: _tab.clamp(0, (canPrint ? 1 : 0) + (canExport ? 1 : 0)),
            onChanged: (i) => setState(() => _tab = i)),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: switch ((_tab, canPrint)) {
              (0, _) => _table(e),
              (1, true) => ZoomablePdfPreview(
                  documentVersion: _pdfKey,
                  build: _pdf,
                  initialPageFormat: _cols(e).length > 4 ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
                  canChangeOrientation: false,
                  canDebug: false,
                  allowPrinting: canPrint,
                  allowSharing: canPrint,
                  pdfFileName: reportFileName('งบกำไรขาดทุน', 'IncomeStatement', e, ext: 'pdf'),
                ),
              _ => _excelPreview(e),
            },
          ),
        ),
      ]),
    );
  }

  Widget _table(bool e) {
    final th = ScreenTheme.of(context);
    final cols = _cols(e);
    const nameW = 420.0;
    double w(_Col c) => c.pct ? 76 : 140;
    final width = nameW + cols.fold<double>(0, (s, c) => s + w(c)) + 28;
    TextStyle numSt({bool b = false, Color? c}) => TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null, color: c, fontFeatures: const [FontFeature.tabularFigures()]);
    Widget num(_Col c, double? v, {bool b = false, Color? color, bool blankZero = true}) =>
        SizedBox(
            width: w(c),
            // ช่องไฟระหว่างคอลัมน์ (2026-12-20)
            child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Text(_fmt(v, c.pct, blankZero: blankZero), textAlign: TextAlign.right, style: numSt(b: b, c: color ?? ((v ?? 0) < 0 ? ImKit.red : null)))));
    final items = <Object>[]; // String = หัวหมวด / 'T:REVENUE' = รวมหมวด / 'NET' / _A
    for (final t in _sections) {
      items.add(t);
      items.addAll(_secRows(t));
      items.add('T:$t');
    }
    items.add('NET');
    Widget content(ScrollController v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: const Color(0xFFF6F8FA),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(children: [
              SizedBox(width: nameW, child: Text(e ? 'Account' : 'รายการ', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
              for (final c in cols)
                SizedBox(width: w(c), child: Text(c.label, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
            ]),
          ),
          const Divider(height: 1, color: Color(0xFFDDE3EA)),
          Expanded(
            child: ListView.builder(
              controller: v,
              itemCount: items.length,
              itemBuilder: (_, i) {
                final it = items[i];
                if (it is _A) {
                  final show = _showAmt(it);
                  return InkWell(
                    onTap: it.header ? null : () => _drill(it),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 32),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                      child: Row(children: [
                        SizedBox(
                          width: nameW,
                          child: Padding(
                            padding: EdgeInsets.only(left: 8 + it.level * 16.0),
                            child: Text.rich(
                              TextSpan(children: [
                                if (_showCode) TextSpan(text: '${it.code}  ', style: TextStyle(fontWeight: FontWeight.w600, color: th.ink)),
                                TextSpan(text: it.name(e), style: TextStyle(fontWeight: it.header ? FontWeight.w600 : null)),
                              ]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                        ),
                        for (final c in cols) show ? num(c, _val(it.v, c.key), b: it.header) : SizedBox(width: w(c)),
                      ]),
                    ),
                  );
                }
                final s = it as String;
                if (s == 'NET') {
                  final nv = _netV;
                  final n = _net(_baseKey);
                  return Container(
                    margin: const EdgeInsets.only(top: 6),
                    decoration: BoxDecoration(color: n >= 0 ? th.soft : ImKit.redSoft, border: Border(top: BorderSide(color: th.ink, width: 1.2), bottom: BorderSide(color: th.ink, width: 2.5))),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    child: Row(children: [
                      SizedBox(
                          width: nameW,
                          child: Text(n >= 0 ? (e ? 'Net profit' : 'กำไรสุทธิ') : (e ? 'Net loss' : 'ขาดทุนสุทธิ'),
                              style: TextStyle(fontWeight: FontWeight.w700, color: n >= 0 ? th.ink : ImKit.red, fontSize: 13))),
                      for (final c in cols) num(c, _val(nv, c.key), b: true, blankZero: false),
                    ]),
                  );
                }
                if (s.startsWith('T:')) {
                  final t = s.substring(2);
                  final sv = _secV(t);
                  return Container(
                    decoration: BoxDecoration(color: const Color(0xFFF6F8FA), border: Border(top: BorderSide(color: th.ink.withOpacity(0.5)))),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(children: [
                      SizedBox(width: nameW, child: Text(e ? 'Total ${_secName(t, e).toLowerCase()}' : 'รวม${_secName(t, e)}', style: TextStyle(fontWeight: FontWeight.w700, color: th.ink, fontSize: 12.5))),
                      for (final c in cols) num(c, _val(sv, c.key), b: true, color: th.ink, blankZero: false),
                    ]),
                  );
                }
                return Container(
                  color: const Color(0xFFF3F5F6),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Text(_secName(s, e), style: TextStyle(fontWeight: FontWeight.w700, color: th.ink, fontSize: 13)),
                );
              },
            ),
          ),
        ]);
    return ReportScroll2D(minWidth: width, builder: content);
  }

  Widget _excelPreview(bool e) {
    final cols = _xlCols(e);
    final all = _xlRows(e);
    final rows = all.take(30).toList();
    final fn = reportFileName('งบกำไรขาดทุน', 'IncomeStatement', e);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(children: [
          Expanded(
            child: Text(e ? '$fn · ${all.length} rows · header 3 lines + frozen column header' : '$fn · ${all.length} แถว · หัว 3 บรรทัด + ตรึงแถวหัวตาราง',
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
