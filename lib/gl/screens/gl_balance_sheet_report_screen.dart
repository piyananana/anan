// lib/gl/screens/gl_balance_sheet_report_screen.dart — งบดุล แบบ B บนชุดรายงานกลาง (user 2026-12-01, project_gl_reports_kit)
//   ซ้าย: ปีบัญชี / ณ สิ้นงวด / หลายสาขา · คอลัมน์และรูปแบบ (สิ้นปีก่อน + ผลต่าง, ระดับ) · เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + แถบตรวจ สินทรัพย์ = หนี้สิน + ส่วนของเจ้าของ + แท็บ ตารางบนจอ / PDF / Excel
//   backend: GET /gl_balance_sheet → {rows:[end_balance, prev_end], net_income, prev_fy_code, as_of, prev_as_of, income_summary_set}
//     กำไร(ขาดทุน)สุทธิของปีอยู่ที่บัญชีสรุปผล (ตั้งค่าปิดบัญชี) หรือแถวเพิ่ม account_id = 0 ถ้ายังไม่ได้ตั้ง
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
import '../../utils/date_utils.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../../utils/file_download.dart';
import '../../widgets/zoomable_pdf_preview.dart';
import '../widgets/gl_report_range.dart';

class _A {
  final int id;
  final int? parentId;
  final String code, nameTh, nameEn, type;
  final bool header, net;
  final double cur;
  final double? prev;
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
        net = j['is_net_income'] == true,
        cur = glNum(j['end_balance']),
        prev = j['prev_end'] == null ? null : glNum(j['prev_end']);
  String name(bool e) => e && nameEn.trim().isNotEmpty ? nameEn : nameTh;
  double? get diff => prev == null ? null : cur - prev!;
}

class BalanceSheetReportScreen extends StatefulWidget {
  const BalanceSheetReportScreen({super.key});

  @override
  State<BalanceSheetReportScreen> createState() => _BalanceSheetReportScreenState();
}

class _BalanceSheetReportScreenState extends State<BalanceSheetReportScreen> {
  static const _sections = ['ASSET', 'LIABILITY', 'EQUITY'];
  final _range = GlRange(asOf: true);
  final _money = NumberFormat('#,##0.00');
  final _df = DateFormat('dd/MM/yyyy');

  Company? _company;
  String _userName = '';
  bool _loading = true;
  bool _generating = false;
  String? _error;

  // เงื่อนไข
  bool _colPrev = true;
  int _maxLevel = 0;
  bool _headerTotals = false;
  bool _hideZero = true;
  bool _showCode = false;
  bool _pageBreak = false;

  // ผลลัพธ์
  List<_A> _rows = [];
  String? _prevFy;
  DateTime? _asOf, _prevAsOf;
  double _netIncome = 0;
  bool _summarySet = true;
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
      final j = await glReportGet('gl_balance_sheet', _range.params()) as Map;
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
        _asOf = parseLocalDateNullable(j['as_of']);
        _prevAsOf = parseLocalDateNullable(j['prev_as_of']);
        _netIncome = glNum(j['net_income']);
        _summarySet = j['income_summary_set'] != false;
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

  bool get _showPrev => _colPrev && _prevFy != null;
  List<String> _colLabels(bool e) => [
        _asOf == null ? (e ? 'Balance' : 'ยอดคงเหลือ') : '${e ? 'As of' : 'ณ'} ${_df.format(_asOf!)}',
        if (_showPrev) _prevAsOf == null ? '${e ? 'FY' : 'ปี'} $_prevFy' : '${e ? 'As of' : 'ณ'} ${_df.format(_prevAsOf!)}',
        if (_showPrev) e ? 'Change' : 'ผลต่าง',
      ];
  List<double?> _vals(double cur, double? prev) => [cur, if (_showPrev) prev, if (_showPrev) (prev == null ? null : cur - prev)];

  double _sec(String t, {bool prev = false}) => _rows.where((a) => !a.header && a.type == t).fold(0.0, (s, a) => s + (prev ? (a.prev ?? 0) : a.cur));
  double get _assets => _sec('ASSET');
  double get _liabEq => _sec('LIABILITY') + _sec('EQUITY');
  bool get _balanced => (_assets - _liabEq).abs() < 0.005;

  String _fmt(double? v, {bool blankZero = true}) {
    if (v == null) return '';
    if (blankZero && v.abs() < 0.005) return '';
    final s = _money.format(v.abs());
    return v < 0 ? '($s)' : s;
  }

  bool _zero(_A a) => a.cur.abs() < 0.005 && (a.prev ?? 0).abs() < 0.005;
  bool _showAmt(_A a) => !a.header || _headerTotals || (_maxLevel > 0 && a.level + 1 >= _maxLevel) || !a.hasKids;
  List<_A> _secRows(String t) => _rows.where((a) {
        if (a.type != t) return false;
        if (_maxLevel > 0 && a.level >= _maxLevel) return false;
        if (_hideZero && _zero(a) && !a.net) return false;
        return true;
      }).toList();

  String _secName(String t, bool e) => switch (t) {
        'ASSET' => e ? 'Assets' : 'สินทรัพย์',
        'LIABILITY' => e ? 'Liabilities' : 'หนี้สิน',
        _ => e ? 'Equity' : 'ส่วนของเจ้าของ',
      };

  String _condition(bool e) => [
        _runLabel.isEmpty ? _range.label(e) : _runLabel,
        if (_colPrev) _prevFy == null ? (e ? 'No prior fiscal year' : 'ไม่มีปีบัญชีก่อนหน้า') : '${e ? 'Compared with end of FY' : 'เทียบสิ้นปี'} $_prevFy',
        if (_maxLevel > 0) '${e ? 'Level' : 'ระดับ'} 1-$_maxLevel',
        if (_hideZero) e ? 'Hide zero accounts' : 'ซ่อนบัญชียอดเป็นศูนย์',
      ].join('  |  ');

  String _summary(bool e) {
    final d = _assets - _liabEq;
    final pend = _pending.count > 0 ? (e ? ' · ${_pending.count} draft entries not included' : ' · รายการร่างค้าง ${_pending.count} รายการ (ไม่รวมในยอด)') : '';
    return e
        ? 'Assets ${_money.format(_assets)} · liabilities + equity ${_money.format(_liabEq)} ${_balanced ? '(balanced)' : '(difference ${_money.format(d)})'}$pend'
        : 'สินทรัพย์ ${_money.format(_assets)} · หนี้สิน + ส่วนของเจ้าของ ${_money.format(_liabEq)} ${_balanced ? '(สมดุล)' : '(ผลต่าง ${_money.format(d)})'}$pend';
  }

  Map<String, dynamic> _presetNow() => {
        ..._range.toPreset(),
        'prev': _colPrev,
        'level': _maxLevel,
        'hdrTot': _headerTotals,
        'hideZero': _hideZero,
        'code': _showCode,
        'pageBreak': _pageBreak,
      };

  void _applyPreset(Map<String, dynamic> p) {
    setState(() {
      _range.applyPreset(p);
      _colPrev = p['prev'] != false;
      _maxLevel = (p['level'] as num?)?.toInt() ?? 0;
      _headerTotals = p['hdrTot'] == true;
      _hideZero = p['hideZero'] != false;
      _showCode = p['code'] == true;
      _pageBreak = p['pageBreak'] == true;
    });
    _generate();
  }

  void _drill(_A a) => showDialog(
      context: context,
      builder: (_) => GlAccountDrillDialog(
          accountId: a.id, title: '${a.code}  ${a.name(_isEnglish)}', creditNormal: a.type != 'ASSET', params: _runParams, rangeLabel: _runLabel, isEnglish: _isEnglish));

  // ── PDF ──
  Future<Uint8List> _pdf(PdfPageFormat format) async {
    final e = _isEnglish;
    final title = _title;
    final labels = _colLabels(e);
    final doc = pw.Document();
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));
    final widths = <int, pw.TableColumnWidth>{0: const pw.FlexColumnWidth(6), for (var i = 0; i < labels.length; i++) i + 1: const pw.FlexColumnWidth(2.2)};
    pw.Widget c(String s, {bool b = false, bool right = false, double left = 0}) => pw.Padding(
        padding: pw.EdgeInsets.fromLTRB(3 + left, 2.5, 3, 2.5),
        child: pw.Text(s, textAlign: right ? pw.TextAlign.right : pw.TextAlign.left, style: pw.TextStyle(fontSize: 11.5, fontWeight: b ? pw.FontWeight.bold : null)));
    pw.Widget row(List<pw.Widget> cells, {PdfColor? bg, pw.Border? border}) =>
        pw.Table(columnWidths: widths, children: [pw.TableRow(decoration: pw.BoxDecoration(color: bg, border: border), children: cells)]);
    final header = row([c(e ? 'Account' : 'รายการ', b: true), for (final l in labels) c(l, b: true, right: true)],
        bg: PdfColors.grey300, border: const pw.Border(bottom: pw.BorderSide(color: PdfColors.grey800)));
    pw.Widget total(String label, double cur, double? prev, {bool grand = false}) => row(
          [c(label, b: true), for (final v in _vals(cur, prev)) c(_fmt(v, blankZero: false), b: true, right: true)],
          bg: grand ? PdfColors.grey200 : null,
          border: grand
              ? const pw.Border(top: pw.BorderSide(color: PdfColors.grey800), bottom: pw.BorderSide(color: PdfColors.grey800, width: 2))
              : const pw.Border(top: pw.BorderSide(color: PdfColors.grey600, width: 0.6)),
        );
    final body = <pw.Widget>[];
    for (final t in _sections) {
      if (t != 'ASSET' && _pageBreak) body.add(pw.NewPage());
      body.add(pw.Container(
          margin: const pw.EdgeInsets.only(top: 6),
          padding: const pw.EdgeInsets.fromLTRB(6, 4, 6, 4),
          color: PdfColors.grey200,
          child: pw.Text(_secName(t, e), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12.5))));
      for (final a in _secRows(t)) {
        final show = _showAmt(a);
        body.add(row([
          c('${_showCode && a.code.isNotEmpty ? '${a.code}  ' : ''}${a.name(e)}', b: a.header || a.net, left: a.level * 10.0),
          for (final v in _vals(a.cur, a.prev)) c(show ? _fmt(v) : '', right: true, b: a.header),
        ]));
      }
      body.add(total(e ? 'Total ${_secName(t, e).toLowerCase()}' : 'รวม${_secName(t, e)}', _sec(t), _showPrev ? _sec(t, prev: true) : null, grand: t == 'ASSET'));
      if (t == 'EQUITY') {
        body.add(pw.SizedBox(height: 4));
        body.add(total(e ? 'Total liabilities and equity' : 'รวมหนี้สินและส่วนของเจ้าของ', _liabEq, _showPrev ? _sec('LIABILITY', prev: true) + _sec('EQUITY', prev: true) : null, grand: true));
      }
    }
    doc.addPage(pw.MultiPage(
      pageFormat: dotMatrixPage(PdfPageFormat.a4),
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
  List<String> _xlCols(bool e) => [e ? 'Section' : 'หมวด', e ? 'Level' : 'ระดับ', e ? 'Account code' : 'รหัสบัญชี', e ? 'Account name' : 'ชื่อบัญชี', ..._colLabels(e)];

  List<List<Object>> _xlRows(bool e) {
    List<Object> vals(double cur, double? prev, {bool blank = false}) => [for (final v in _vals(cur, prev)) blank ? '' : (v ?? '')];
    final out = <List<Object>>[];
    for (final t in _sections) {
      for (final a in _secRows(t)) {
        out.add([_secName(t, e), a.level + 1, a.code, a.name(e), ...vals(a.cur, a.prev, blank: !_showAmt(a))]);
      }
      out.add([_secName(t, e), '', '', e ? 'Total ${_secName(t, e).toLowerCase()}' : 'รวม${_secName(t, e)}', ...vals(_sec(t), _showPrev ? _sec(t, prev: true) : null)]);
    }
    out.add(['', '', '', e ? 'Total liabilities and equity' : 'รวมหนี้สินและส่วนของเจ้าของ', ...vals(_liabEq, _showPrev ? _sec('LIABILITY', prev: true) + _sec('EQUITY', prev: true) : null)]);
    return out;
  }

  Future<void> _excel() async {
    final e = _isEnglish;
    try {
      final ex = Excel.createExcel();
      ex.rename('Sheet1', 'BalanceSheet');
      final s = ex['BalanceSheet'];
      var r = reportExcelHeader(s,
          isEnglish: e,
          company: _company?.displayName(e) ?? '',
          title: _title,
          condition: _condition(e),
          userName: _userName,
          columns: _xlCols(e),
          widths: [14, 7, 13, 44, for (final _ in _colLabels(e)) 18]);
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
      await downloadFile(reportExcelFreeze(bytes, 5), reportFileName('งบดุล', 'BalanceSheet', e));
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
    _title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Balance Sheet' : 'งบดุล'));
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
                  title: e ? 'Balance sheet' : 'งบดุล',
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
        ReportCheck(e ? 'Prior year end + change' : 'สิ้นปีก่อน + ผลต่าง', _colPrev, (v) => set(() => _colPrev = v),
            hint: _generated && _prevFy == null ? (e ? 'no prior fiscal year' : 'ไม่มีปีบัญชีก่อนหน้า') : null),
        ReportLabel(e ? 'Show down to level' : 'แสดงถึงระดับ'),
        ReportSeg<int>(options: [for (var i = 1; i < depth; i++) (i, '$i'), (0, e ? 'All' : 'ทุกระดับ')], value: _maxLevel, onChanged: (v) => set(() => _maxLevel = v)),
        ReportCheck(e ? 'Totals on header accounts' : 'ยอดรวมที่หัวบัญชี', _headerTotals, (v) => set(() => _headerTotals = v)),
        ReportCheck(e ? 'Hide zero accounts' : 'ซ่อนบัญชียอดเป็นศูนย์', _hideZero, (v) => set(() => _hideZero = v)),
        ReportCheck(e ? 'Show account codes' : 'แสดงรหัสบัญชี', _showCode, (v) => set(() => _showCode = v)),
        ReportCheck(e ? 'Each section on its own page (PDF)' : 'สินทรัพย์ / หนี้สิน / ทุน คนละหน้า (PDF)', _pageBreak, (v) => set(() => _pageBreak = v)),
      ]),
      ReportFilterCard(no: 3, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
        ReportPresetBar(reportKey: 'gl_bs', current: _presetNow, onApply: _applyPreset),
      ]),
    ];
  }

  Widget _result(bool e, bool canPrint, bool canExport) {
    final th = ScreenTheme.of(context);
    final a = _assets, l = _sec('LIABILITY'), q = _sec('EQUITY');
    final diff = a - (l + q);
    final prevA = _showPrev ? _sec('ASSET', prev: true) : null;
    // แถบตรวจ: สินทรัพย์ เทียบ หนี้สิน + ส่วนของเจ้าของ
    final maxV = [a.abs(), (l + q).abs(), 1.0].reduce((x, y) => x > y ? x : y);
    Widget bar(String label, List<(double, Color)> parts) => Row(children: [
          SizedBox(width: 150, child: Text(label, style: const TextStyle(fontSize: 12, color: ImKit.ink2))),
          Expanded(
            child: LayoutBuilder(
              builder: (_, c) => Row(children: [
                for (final (v, col) in parts)
                  Container(width: (v.abs() / maxV * c.maxWidth).clamp(0.0, c.maxWidth), height: 12, color: col),
              ]),
            ),
          ),
        ]);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Total assets' : 'สินทรัพย์รวม', _money.format(a),
              prevA == null ? (_asOf == null ? '' : '${e ? 'as of' : 'ณ'} ${_df.format(_asOf!)}') : '${e ? 'prior year end' : 'สิ้นปีก่อน'} ${_money.format(prevA)}'),
          ImKpi(e ? 'Total liabilities' : 'หนี้สินรวม', _money.format(l), q.abs() < 0.005 ? '' : (e ? 'debt to equity ${(l / q).toStringAsFixed(2)}' : 'หนี้สินต่อทุน ${(l / q).toStringAsFixed(2)} เท่า')),
          ImKpi(e ? 'Equity' : 'ส่วนของเจ้าของ', _money.format(q), e ? 'incl. net profit this year ${_fmt(_netIncome, blankZero: false)}' : 'รวมกำไรปีนี้ ${_fmt(_netIncome, blankZero: false)}', warn: q < 0),
          ImKpi(e ? 'Assets = liabilities + equity' : 'สินทรัพย์ = หนี้สิน + ทุน', _balanced ? (e ? 'Balanced' : 'สมดุล') : _money.format(diff),
              _balanced ? (e ? 'difference 0.00' : 'ผลต่าง 0.00') : (e ? 'difference — check the trial balance' : 'ผลต่าง — ตรวจงบทดลอง'),
              warn: !_balanced),
          ImKpi(e ? 'Draft entries' : 'รายการร่างค้าง', '${_pending.count}', e ? 'not posted · not in these figures' : 'ยังไม่ผ่านรายการ · ไม่อยู่ในยอด',
              warn: _pending.count > 0, onTap: _pending.count > 0 ? () => ImKit.openMenu(context, 'GlEntryScreen', 'บันทึกรายการบัญชี', 'Journal entries', e) : null),
        ]),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: _balanced ? ImKit.line : ImKit.red), borderRadius: BorderRadius.circular(8)),
          child: Column(children: [
            bar(e ? 'Assets' : 'สินทรัพย์', [(a, th.bar)]),
            const SizedBox(height: 4),
            bar(e ? 'Liabilities + equity' : 'หนี้สิน + ส่วนของเจ้าของ', [(l, ImKit.amber), (q, ImKit.ok)]),
            if (!_summarySet)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                    e
                        ? 'No income summary account in the year-end closing setup — net profit is shown as an extra equity line'
                        : 'ยังไม่ได้ตั้งบัญชีสรุปผลกำไรขาดทุนในตั้งค่าปิดบัญชี — แสดงกำไรสุทธิเป็นแถวเพิ่มในส่วนของเจ้าของ',
                    style: const TextStyle(fontSize: 11.5, color: ImKit.amber)),
              ),
          ]),
        ),
        const SizedBox(height: 10),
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
                  initialPageFormat: PdfPageFormat.a4,
                  canChangeOrientation: false,
                  canDebug: false,
                  allowPrinting: canPrint,
                  allowSharing: canPrint,
                  pdfFileName: reportFileName('งบดุล', 'BalanceSheet', e, ext: 'pdf'),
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
    final labels = _colLabels(e);
    const nameW = 440.0, numW = 150.0;
    final width = nameW + numW * labels.length + 28;
    TextStyle numSt({bool b = false, Color? c}) => TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null, color: c, fontFeatures: const [FontFeature.tabularFigures()]);
    Widget num(double? v, {bool b = false, Color? color, bool blankZero = true}) =>
        SizedBox(
            width: numW,
            // ช่องไฟระหว่างคอลัมน์ (2026-12-20)
            child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Text(_fmt(v, blankZero: blankZero), textAlign: TextAlign.right, style: numSt(b: b, c: color ?? ((v ?? 0) < 0 ? ImKit.red : null)))));
    final items = <Object>[];
    for (final t in _sections) {
      items.add(t);
      items.addAll(_secRows(t));
      items.add('T:$t');
    }
    items.add('LE');
    Widget totalRow(String label, double cur, double? prev, {bool grand = false, Color? color}) => Container(
          margin: EdgeInsets.only(top: grand ? 6 : 0),
          decoration: BoxDecoration(
              color: grand ? th.soft : const Color(0xFFF6F8FA),
              border: Border(top: BorderSide(color: grand ? th.ink : th.ink.withOpacity(0.5), width: grand ? 1.2 : 1), bottom: grand ? BorderSide(color: th.ink, width: 2.5) : BorderSide.none)),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(children: [
            SizedBox(width: nameW, child: Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: color ?? th.ink, fontSize: 12.5))),
            for (final v in _vals(cur, prev)) num(v, b: true, color: color ?? th.ink, blankZero: false),
          ]),
        );
    Widget content(ScrollController v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: const Color(0xFFF6F8FA),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(children: [
              SizedBox(width: nameW, child: Text(e ? 'Account' : 'รายการ', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
              for (final l in labels) SizedBox(width: numW, child: Text(l, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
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
                    onTap: it.header || it.net || it.id == 0 ? null : () => _drill(it),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 32),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                      decoration: BoxDecoration(color: it.net ? th.soft.withOpacity(0.5) : null, border: const Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                      child: Row(children: [
                        SizedBox(
                          width: nameW,
                          child: Padding(
                            padding: EdgeInsets.only(left: 8 + it.level * 16.0),
                            child: Text.rich(
                              TextSpan(children: [
                                if (_showCode && it.code.isNotEmpty) TextSpan(text: '${it.code}  ', style: TextStyle(fontWeight: FontWeight.w600, color: th.ink)),
                                TextSpan(text: it.name(e), style: TextStyle(fontWeight: it.header || it.net ? FontWeight.w600 : null, fontStyle: it.net ? FontStyle.italic : null)),
                              ]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                        ),
                        for (final x in _vals(it.cur, it.prev)) show ? num(x, b: it.header) : const SizedBox(width: numW),
                      ]),
                    ),
                  );
                }
                final s = it as String;
                if (s == 'LE') {
                  return totalRow(e ? 'Total liabilities and equity' : 'รวมหนี้สินและส่วนของเจ้าของ', _liabEq,
                      _showPrev ? _sec('LIABILITY', prev: true) + _sec('EQUITY', prev: true) : null,
                      grand: true, color: _balanced ? null : ImKit.red);
                }
                if (s.startsWith('T:')) {
                  final t = s.substring(2);
                  return totalRow(e ? 'Total ${_secName(t, e).toLowerCase()}' : 'รวม${_secName(t, e)}', _sec(t), _showPrev ? _sec(t, prev: true) : null, grand: t == 'ASSET');
                }
                return Container(
                  color: const Color(0xFFF3F5F6),
                  margin: EdgeInsets.only(top: s == 'ASSET' ? 0 : 8),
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
    final fn = reportFileName('งบดุล', 'BalanceSheet', e);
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
