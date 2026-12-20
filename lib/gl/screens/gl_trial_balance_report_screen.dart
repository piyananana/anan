// lib/gl/screens/gl_trial_balance_report_screen.dart — งบทดลอง แบบ B บนชุดรายงานกลาง (user 2026-12-01, project_gl_reports_kit)
//   ซ้าย: ช่วงเวลาและสาขา (งวดตั้งแต่–ถึง, หลายสาขา) / บัญชีและรูปแบบ / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป (ตรวจเดบิต = เครดิต, กำไรขาดทุน, รายการร่างค้าง) + แท็บ ตารางบนจอ / PDF / Excel
//   กดบัญชีในตาราง → หน้าต่างรายการเคลื่อนไหวของบัญชีนั้นในช่วงเดียวกัน
//   backend: GET /gl_trial_balance (period_from_id, period_to_id, branch_ids) — ดึงครบทุกบัญชีแล้วกรองบนเครื่อง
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
import '../models/gl_account.dart';
import '../services/gl_account_service.dart';
import '../services/gl_dimension_service.dart';
import '../widgets/gl_report_range.dart';

/// แถวงบทดลองจาก backend
class _R {
  final int id;
  final String code, nameTh, nameEn, type, normal;
  final int? parentId;
  final bool header, direct;
  final List<double> v; // ยกมา Dr, Cr, ในงวด Dr, Cr, ยกไป Dr, Cr
  final List<Map<String, dynamic>> dims;
  _R(Map<String, dynamic> j)
      : id = (j['account_id'] as num).toInt(),
        code = '${j['account_code'] ?? ''}',
        nameTh = '${j['account_name_thai'] ?? ''}',
        nameEn = '${j['account_name_eng'] ?? ''}',
        type = '${j['account_type'] ?? ''}',
        normal = '${j['normal_balance'] ?? 'DR'}',
        parentId = (j['parent_id'] as num?)?.toInt(),
        header = j['is_header'] == true,
        direct = j['direct_on_header'] == true,
        v = [for (final k in ['beg_dr', 'beg_cr', 'mvmt_dr', 'mvmt_cr', 'end_dr', 'end_cr']) glNum(j[k])],
        dims = ((j['dimension_rows'] as List?) ?? const []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
  bool get zero => v.every((x) => x.abs() < 0.005);
  String name(bool e) => e && nameEn.trim().isNotEmpty ? nameEn : nameTh;
}

/// รายการที่แสดง: หัวหมวด / บัญชี / แถวสาขา-มิติ / รวมหมวด / รวมทั้งสิ้น
class _It {
  final String kind; // type, row, dim, sub, total
  final _R? r;
  final Map<String, dynamic>? dim;
  final String? type;
  final List<double>? sum;
  const _It(this.kind, {this.r, this.dim, this.type, this.sum});
}

class TrialBalanceReportScreen extends StatefulWidget {
  const TrialBalanceReportScreen({super.key});

  @override
  State<TrialBalanceReportScreen> createState() => _TrialBalanceReportScreenState();
}

class _TrialBalanceReportScreenState extends State<TrialBalanceReportScreen> {
  static const _types = ['ASSET', 'LIABILITY', 'EQUITY', 'REVENUE', 'EXPENSE'];
  final _range = GlRange();
  final _money = NumberFormat('#,##0.00');

  Company? _company;
  String _userName = '';
  List<Account> _accounts = [];
  List<Account> _tree = [];
  final Map<int, int> _level = {};
  bool _hasDims = false;
  bool _loading = true;
  bool _generating = false;
  String? _error;

  // เงื่อนไข
  Set<String> _typeSel = {..._types};
  Account? _from, _to;
  bool _hierarchy = false;
  bool _headerTotals = true;
  bool _onlyHeaders = false;
  int _maxLevel = 0;
  bool _hideZero = true;
  bool _showDims = false;
  bool _groupByType = true;

  // ผลลัพธ์
  List<_R> _data = [];
  ({int count, double debit}) _pending = (count: 0, debit: 0.0);
  String _runLabel = '';
  Map<String, String> _runParams = {};
  bool _generated = false;
  int _tab = 0;
  int _pdfKey = 0;
  final Set<String> _collapsed = {};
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
      final accs = await AccountService().fetchAllRows();
      _hasDims = (await GlDimensionService().fetchActiveTypes()).isNotEmpty;
      _accounts = accs;
      final byId = {for (final a in accs) a.id: a};
      _level.clear();
      for (final a in accs) {
        var lv = 0;
        int? p = a.parentId;
        while (p != null && byId.containsKey(p) && lv < 20) {
          lv++;
          p = byId[p]!.parentId;
        }
        _level[a.id] = lv;
      }
      final kids = <int?, List<Account>>{};
      for (final a in accs) {
        kids.putIfAbsent(byId.containsKey(a.parentId) ? a.parentId : null, () => []).add(a);
      }
      for (final l in kids.values) {
        l.sort((a, b) => a.accountCode.compareTo(b.accountCode));
      }
      final tree = <Account>[];
      void walk(int? p) {
        for (final a in kids[p] ?? const <Account>[]) {
          tree.add(a);
          walk(a.id);
        }
      }

      walk(null);
      _tree = tree;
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

  int get _maxDepth => _level.values.fold(0, (m, v) => v + 1 > m ? v + 1 : m);
  int _lv(_R r) => r.direct ? (_level[r.id] ?? 0) + 1 : (_level[r.id] ?? 0);

  // ── ประมวลผล ──
  Future<void> _generate() async {
    if (_range.year == null) return;
    setState(() => _generating = true);
    try {
      final params = {..._range.params(), 'show_dimensions': '$_showDims', 'hide_zero': 'false'};
      final j = await glReportGet('gl_trial_balance', params);
      final pend = await _range.pendingDrafts();
      if (!mounted) return;
      setState(() {
        _data = (j as List).map((x) => _R(Map<String, dynamic>.from(x as Map))).toList();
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

  bool get _filtered => _typeSel.length != _types.length || _from != null || _to != null;
  bool _inScope(_R r) =>
      _typeSel.contains(r.type) && (_from == null || r.code.compareTo(_from!.accountCode) >= 0) && (_to == null || r.code.compareTo(_to!.accountCode) <= 0);
  bool get _headerValues => _headerTotals || _onlyHeaders || _maxLevel > 0;

  bool _visible(_R r) {
    if (!_inScope(r)) return false;
    if (_hierarchy) {
      if (_onlyHeaders && !r.header) return false;
      if (_maxLevel > 0 && _lv(r) >= _maxLevel) return false;
    } else if (r.header) {
      return false;
    }
    if (_hideZero && r.zero) return false;
    return true;
  }

  List<double> _sum(Iterable<_R> l) {
    final s = List<double>.filled(6, 0);
    for (final r in l) {
      for (var i = 0; i < 6; i++) {
        s[i] += r.v[i];
      }
    }
    return s;
  }

  /// บัญชีลงรายการได้ในขอบเขต (ใช้รวมยอด) — รวมแถวยอดที่ลงบัญชีคุมโดยตรง
  Iterable<_R> get _posting => _data.where((r) => !r.header && _inScope(r));

  List<_It> _items({bool collapse = false}) {
    final out = <_It>[];
    final shown = _data.where(_visible).toList();
    if (_groupByType) {
      String? cur;
      for (final r in shown) {
        if (r.type != cur) {
          if (cur != null) out.add(_It('sub', type: cur, sum: _sum(_posting.where((x) => x.type == cur))));
          cur = r.type;
          out.add(_It('type', type: cur));
        }
        if (collapse && _collapsed.contains(cur)) continue;
        out.add(_It('row', r: r));
        if (_showDims && !r.header) out.addAll(r.dims.map((d) => _It('dim', r: r, dim: d)));
      }
      if (cur != null) out.add(_It('sub', type: cur, sum: _sum(_posting.where((x) => x.type == cur))));
    } else {
      for (final r in shown) {
        out.add(_It('row', r: r));
        if (_showDims && !r.header) out.addAll(r.dims.map((d) => _It('dim', r: r, dim: d)));
      }
    }
    out.add(_It('total', sum: _sum(_posting)));
    return out;
  }

  List<double> _dimVals(Map d) {
    double n(String k) => glNum(d[k]);
    final end = n('beg_dr') - n('beg_cr') + n('mvmt_dr') - n('mvmt_cr');
    return [n('beg_dr'), n('beg_cr'), n('mvmt_dr'), n('mvmt_cr'), end > 0 ? end : 0.0, end < 0 ? -end : 0.0];
  }

  // แถวสาขา/มิติ — backend ส่งเฉพาะบัญชีที่ผังบัญชีบังคับ (missing = รายการเก่าที่ลงก่อนตั้งบังคับ)
  String _dimText(Map d, bool e) {
    final parts = <String>[];
    final br = '${d['branch_code'] ?? ''}';
    if (br.isNotEmpty) parts.add(br);
    for (var s = 1; s <= 5; s++) {
      final code = '${d['dim${s}_code'] ?? ''}';
      if (code.isEmpty) continue;
      final name = '${d['dim${s}_name'] ?? ''}';
      parts.add(name.isEmpty ? code : '$code $name');
    }
    final t = parts.join(' / ');
    if (d['missing'] == true) {
      final ns = e ? '(not specified)' : '(ไม่ระบุ)';
      return t.isEmpty ? ns : '$t $ns';
    }
    return t;
  }

  String _fmt(double v) => v.abs() < 0.005 ? '' : _money.format(v);
  String _typeName(String t, bool e) => accountTypeLabel(t, e);
  String _rowName(_R r, bool e) => r.direct
      ? (e ? '${r.name(e)} (posted directly to header account - check account setup)' : '${r.name(e)} (ยอดที่ลงบัญชีคุมโดยตรง - ตรวจการตั้งค่าบัญชี)')
      : r.name(e);

  String _condition(bool e) {
    final all = e ? 'All' : 'ทั้งหมด';
    return [
      _runLabel.isEmpty ? _range.label(e) : _runLabel,
      if (_typeSel.length != _types.length) '${e ? 'Type' : 'หมวด'}: ${_typeSel.map((t) => _typeName(t, e)).join(', ')}',
      if (_from != null || _to != null) '${e ? 'Code' : 'รหัส'}: ${_from?.accountCode ?? all} - ${_to?.accountCode ?? all}',
      _hierarchy ? (e ? 'Chart of accounts layout' : 'แสดงแบบผังบัญชี') : (e ? 'Posting accounts only' : 'เฉพาะบัญชีลงรายการได้'),
      if (_hierarchy && _maxLevel > 0) '${e ? 'Level' : 'ระดับ'} 1-$_maxLevel',
      if (_hierarchy && _onlyHeaders) e ? 'Header accounts only' : 'เฉพาะหัวบัญชี',
      if (_hideZero) e ? 'Hide zero balances' : 'ซ่อนยอดเป็นศูนย์',
      if (_showDims) e ? 'Branch/dimension of required accounts' : 'แยกสาขา/มิติเฉพาะบัญชีที่บังคับ',
    ].join('  |  ');
  }

  String _summary(bool e) {
    final t = _sum(_posting);
    final ok = (t[4] - t[5]).abs() < 0.005;
    final pend = _pending.count > 0 ? (e ? ' · ${_pending.count} draft entries not included' : ' · รายการร่างค้าง ${_pending.count} รายการ (ไม่รวมในยอด)') : '';
    return e
        ? 'Closing debit ${_money.format(t[4])} / credit ${_money.format(t[5])} ${ok ? '(balanced)' : '(NOT balanced)'}$pend'
        : 'ยอดยกไป เดบิต ${_money.format(t[4])} / เครดิต ${_money.format(t[5])} ${ok ? '(สมดุล)' : '(ไม่สมดุล)'}$pend';
  }

  // ── เงื่อนไขที่บันทึกไว้ ──
  Map<String, dynamic> _presetNow() => {
        ..._range.toPreset(),
        'types': _typeSel.toList(),
        'from': _from?.accountCode,
        'to': _to?.accountCode,
        'hier': _hierarchy,
        'hdrTot': _headerTotals,
        'onlyHdr': _onlyHeaders,
        'level': _maxLevel,
        'hideZero': _hideZero,
        'dims': _showDims,
        'group': _groupByType,
      };

  void _applyPreset(Map<String, dynamic> p) {
    Account? byCode(dynamic c) => c == null ? null : _accounts.where((a) => a.accountCode == '$c').firstOrNull;
    setState(() {
      _range.applyPreset(p);
      _typeSel = ((p['types'] as List?) ?? _types).map((x) => '$x').toSet();
      _from = byCode(p['from']);
      _to = byCode(p['to']);
      _hierarchy = p['hier'] == true;
      _headerTotals = p['hdrTot'] != false;
      _onlyHeaders = p['onlyHdr'] == true;
      _maxLevel = (p['level'] as num?)?.toInt() ?? 0;
      _hideZero = p['hideZero'] != false;
      _showDims = p['dims'] == true && _hasDims;
      _groupByType = p['group'] != false;
    });
    _generate();
  }

  Future<void> _pickAccount(bool from) async {
    final picked = await showDialog<Account>(context: context, builder: (_) => GlAccountPickDialog(accounts: _tree, level: _level, isEnglish: _isEnglish));
    if (picked == null) return;
    setState(() => from ? _from = picked : _to = picked);
  }

  void _drill(_R r) {
    showDialog(
        context: context,
        builder: (_) => GlAccountDrillDialog(
            accountId: r.id, title: '${r.code}  ${r.name(_isEnglish)}', creditNormal: r.normal == 'CR', params: _runParams, rangeLabel: _runLabel, isEnglish: _isEnglish));
  }

  // ── PDF ──
  Future<Uint8List> _pdf(PdfPageFormat format) async {
    final e = _isEnglish;
    final title = _title;
    final doc = pw.Document();
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));
    final italic = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Italic.ttf'));
    const widths = {0: pw.FlexColumnWidth(4.6), 1: pw.FlexColumnWidth(1.5), 2: pw.FlexColumnWidth(1.5), 3: pw.FlexColumnWidth(1.5), 4: pw.FlexColumnWidth(1.5), 5: pw.FlexColumnWidth(1.5), 6: pw.FlexColumnWidth(1.5)};
    pw.Widget cell(String t, {bool b = false, bool right = false, bool center = false, double left = 0, double size = 11, bool it = false}) => pw.Padding(
          padding: pw.EdgeInsets.fromLTRB(3 + left, 2.5, 3, 2.5),
          child: pw.Text(t,
              textAlign: center ? pw.TextAlign.center : (right ? pw.TextAlign.right : pw.TextAlign.left),
              style: pw.TextStyle(fontSize: size, fontWeight: b ? pw.FontWeight.bold : null, fontStyle: it ? pw.FontStyle.italic : null)),
        );
    const line = pw.BorderSide(color: PdfColors.grey700, width: 0.6);
    final header = pw.Column(children: [
      pw.Table(columnWidths: const {0: pw.FlexColumnWidth(4.6), 1: pw.FlexColumnWidth(3), 2: pw.FlexColumnWidth(3), 3: pw.FlexColumnWidth(3)}, children: [
        pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey300, border: pw.Border(top: line)), children: [
          cell(e ? 'Code / account' : 'รหัส / ชื่อบัญชี', b: true),
          cell(e ? 'Opening balance' : 'ยอดยกมา', b: true, center: true),
          cell(e ? 'Movement' : 'ยอดในงวด', b: true, center: true),
          cell(e ? 'Closing balance' : 'ยอดยกไป', b: true, center: true),
        ]),
      ]),
      pw.Table(columnWidths: widths, children: [
        pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey300, border: pw.Border(bottom: line)), children: [
          cell(_showDims ? (e ? '   branch / dimension' : '   สาขา / มิติ') : ''),
          for (var i = 0; i < 3; i++) ...[cell(e ? 'Debit' : 'เดบิต', b: true, right: true), cell(e ? 'Credit' : 'เครดิต', b: true, right: true)],
        ]),
      ]),
    ]);
    pw.Widget row(List<pw.Widget> cells, {PdfColor? bg, bool topLine = false}) => pw.Table(columnWidths: widths, children: [
          pw.TableRow(
              decoration: pw.BoxDecoration(color: bg, border: pw.Border(top: topLine ? line : pw.BorderSide.none, bottom: const pw.BorderSide(color: PdfColors.grey300, width: 0.4))),
              children: cells),
        ]);
    final items = _items();
    doc.addPage(pw.MultiPage(
      pageFormat: dotMatrixPage(PdfPageFormat.a4.landscape),
      theme: pw.ThemeData.withFont(base: font, bold: bold, italic: italic),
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
      build: (ctx) => [
        for (final it in items)
          switch (it.kind) {
            'type' => pw.Padding(
                padding: const pw.EdgeInsets.only(top: 5, bottom: 1),
                child: pw.Text('${_typeName(it.type!, e)} (${it.type})', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11.5))),
            'row' => () {
                final r = it.r!;
                final b = r.header;
                final show = !b || _headerValues;
                return row([
                  cell('${r.code} ${_rowName(r, e)}', b: b, left: _hierarchy ? _lv(r) * 9.0 : 0),
                  for (final x in r.v) cell(show ? _fmt(x) : '', right: true, b: b),
                ]);
              }(),
            'dim' => row([
                cell(_dimText(it.dim!, e), it: true, size: 10, left: (_hierarchy ? _lv(it.r!) * 9.0 : 0) + 16),
                for (final x in _dimVals(it.dim!)) cell(_fmt(x), right: true, it: true, size: 10),
              ]),
            'sub' => row([
                cell(e ? 'Total ${_typeName(it.type!, e)}' : 'รวม${_typeName(it.type!, e)}', b: true),
                for (final x in it.sum!) cell(_fmt(x), right: true, b: true),
              ], bg: PdfColors.grey100),
            _ => row([
                cell(e ? 'Grand total' : 'รวมทั้งสิ้น', b: true),
                for (final x in it.sum!) cell(_money.format(x), right: true, b: true),
              ], bg: PdfColors.grey200, topLine: true),
          },
      ],
    ));
    return doc.save();
  }

  // ── Excel ──
  List<String> _xlCols(bool e) => [
        e ? 'Type' : 'หมวด',
        e ? 'Level' : 'ระดับ',
        e ? 'Account code' : 'รหัสบัญชี',
        e ? 'Account name' : 'ชื่อบัญชี',
        e ? 'Kind' : 'ชนิด',
        if (_showDims) e ? 'Branch / dimension' : 'สาขา / มิติ',
        e ? 'Opening Dr' : 'ยอดยกมา เดบิต',
        e ? 'Opening Cr' : 'ยอดยกมา เครดิต',
        e ? 'Movement Dr' : 'ยอดในงวด เดบิต',
        e ? 'Movement Cr' : 'ยอดในงวด เครดิต',
        e ? 'Closing Dr' : 'ยอดยกไป เดบิต',
        e ? 'Closing Cr' : 'ยอดยกไป เครดิต',
      ];

  List<List<Object>> _xlRows(bool e) {
    final out = <List<Object>>[];
    for (final it in _items()) {
      final r = it.r;
      switch (it.kind) {
        case 'row':
          final show = !r!.header || _headerValues;
          out.add([
            r.type,
            _lv(r) + 1,
            r.code,
            _rowName(r, e),
            r.header ? (e ? 'Header' : 'หัวบัญชี') : (e ? 'Posting' : 'ลงรายการได้'),
            if (_showDims) '',
            for (final x in r.v) show ? x : '',
          ]);
        case 'dim':
          out.add([r!.type, _lv(r) + 1, r.code, _rowName(r, e), e ? 'Branch/dim' : 'สาขา/มิติ', _dimText(it.dim!, e), ..._dimVals(it.dim!)]);
        case 'total':
          out.add([e ? 'Grand total' : 'รวมทั้งสิ้น', '', '', '', '', if (_showDims) '', ...it.sum!]);
      }
    }
    return out;
  }

  Future<void> _excel() async {
    final e = _isEnglish;
    try {
      final ex = Excel.createExcel();
      ex.rename('Sheet1', 'TrialBalance');
      final s = ex['TrialBalance'];
      final cols = _xlCols(e);
      var r = reportExcelHeader(s,
          isEnglish: e,
          company: _company?.displayName(e) ?? '',
          title: _title,
          condition: _condition(e),
          userName: _userName,
          columns: cols,
          widths: [11, 7, 13, 44, 12, if (_showDims) 30, 16, 16, 16, 16, 16, 16]);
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
      await downloadFile(reportExcelFreeze(bytes, 5), reportFileName('งบทดลอง', 'TrialBalance', e));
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
    _title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Trial Balance' : 'งบทดลอง'));
    final th = ScreenTheme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: th.bar,
        foregroundColor: Colors.white,
        actions: [IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Reload' : 'โหลดใหม่', onPressed: _loading ? null : _load), const SizedBox(width: 4)],
      ),
      body: _loading && _accounts.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
              : ReportShell(
                  title: e ? 'Trial balance' : 'งบทดลอง',
                  condition: _generated ? (_runLabel) : _range.label(e),
                  generating: _generating,
                  onGenerate: _range.year == null ? null : _generate,
                  actions: [
                    if (canPrint) ReportBarButton('PDF', Icons.picture_as_pdf_outlined, _generated ? () => setState(() => _tab = 1) : null),
                    if (canExport) ReportBarButton('Excel', Icons.grid_on_outlined, _generated && _data.isNotEmpty ? _excel : null),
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
    final depth = _maxDepth;
    return [
      GlRangeCard(range: _range, isEnglish: e, onChanged: () => setState(() {})),
      ReportFilterCard(no: 2, title: e ? 'Accounts and layout' : 'บัญชีและรูปแบบ', color: ImKit.gParty, children: [
        ReportLabel(e ? 'Account type' : 'หมวดบัญชี'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (final t in _types)
            ReportChip(_typeName(t, e), _typeSel.contains(t), () => setState(() => _typeSel.contains(t) ? (_typeSel.length > 1 ? _typeSel.remove(t) : null) : _typeSel.add(t))),
        ]),
        ReportLabel(e ? 'Account code' : 'รหัสบัญชี'),
        Row(children: [
          Expanded(
              child: GlAccountRangeField(label: e ? 'From' : 'ตั้งแต่', value: _from, onPick: () => _pickAccount(true), onClear: () => setState(() => _from = null))),
          const SizedBox(width: 6),
          Expanded(child: GlAccountRangeField(label: e ? 'To' : 'ถึง', value: _to, onPick: () => _pickAccount(false), onClear: () => setState(() => _to = null))),
        ]),
        ReportCheck(e ? 'Chart of accounts layout' : 'แสดงแบบผังบัญชี', _hierarchy, (v) => setState(() => _hierarchy = v), hint: e ? 'header accounts + indent' : 'หัวบัญชี + ย่อหน้า'),
        if (_hierarchy) ...[
          ReportLabel(e ? 'Show down to level' : 'แสดงถึงระดับ'),
          ReportSeg<int>(options: [for (var i = 1; i < depth; i++) (i, '$i'), (0, e ? 'All' : 'ทุกระดับ')], value: _maxLevel, onChanged: (v) => setState(() => _maxLevel = v)),
          ReportCheck(e ? 'Totals on header accounts' : 'ยอดรวมที่หัวบัญชี', _headerTotals, (v) => setState(() => _headerTotals = v)),
          ReportCheck(e ? 'Header accounts only' : 'เฉพาะหัวบัญชี', _onlyHeaders, (v) => setState(() => _onlyHeaders = v)),
        ],
        ReportCheck(e ? 'Hide zero balances' : 'ซ่อนบัญชียอดเป็นศูนย์', _hideZero, (v) => setState(() => _hideZero = v)),
        if (_hasDims)
          ReportCheck(e ? 'Branch / dimension' : 'แยกสาขา/มิติ', _showDims, (v) => setState(() => _showDims = v),
              hint: e ? 'accounts the chart requires · press Generate' : 'เฉพาะบัญชีที่ผังบังคับ · กดประมวลผลใหม่'),
        ReportCheck(e ? 'Subtotal by account type' : 'รวมย่อยตามหมวด', _groupByType, (v) => setState(() => _groupByType = v)),
      ]),
      ReportFilterCard(no: 3, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
        ReportPresetBar(reportKey: 'gl_tb', current: _presetNow, onApply: _applyPreset),
      ]),
    ];
  }

  Widget _result(bool e, bool canPrint, bool canExport) {
    final post = _posting.toList();
    final t = _sum(post);
    final withBal = post.where((r) => !r.zero).length;
    bool ok(int i) => (t[i] - t[i + 1]).abs() < 0.005;
    double side(String type, bool cr) => _sum(_data.where((r) => !r.header && r.type == type)).let((s) => cr ? s[5] - s[4] : s[4] - s[5]);
    final profit = side('REVENUE', true) - side('EXPENSE', false);
    final filt = _filtered;
    ImKpi check(String label, int i) {
      final good = ok(i);
      return ImKpi(
        label,
        _money.format(t[i]),
        filt ? (e ? 'filtered accounts only' : 'เฉพาะบัญชีตามเงื่อนไข') : (good ? (e ? 'debit = credit · balanced' : 'เดบิต = เครดิต · สมดุล') : (e ? 'difference ${_money.format(t[i] - t[i + 1])}' : 'ผลต่าง ${_money.format(t[i] - t[i + 1])}')),
        warn: !filt && !good,
      );
    }

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Accounts with balance' : 'บัญชีที่มียอด', '$withBal', e ? 'of ${post.length} posting accounts' : 'จาก ${post.length} บัญชีลงรายการได้',
              onTap: () => setState(() => _hideZero = !_hideZero)),
          check(e ? 'Opening balance' : 'ยอดยกมา', 0),
          check(e ? 'Movement' : 'ยอดในงวด', 2),
          check(e ? 'Closing balance' : 'ยอดยกไป', 4),
          ImKpi(e ? 'Profit (loss) to date' : 'กำไร (ขาดทุน) สะสม', _money.format(profit), e ? 'revenue − expenses (closing)' : 'รายได้ − ค่าใช้จ่าย (ยอดยกไป)', warn: profit < 0),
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
                  initialPageFormat: PdfPageFormat.a4.landscape,
                  canChangeOrientation: false,
                  canDebug: false,
                  allowPrinting: canPrint,
                  allowSharing: canPrint,
                  pdfFileName: reportFileName('งบทดลอง', 'TrialBalance', e, ext: 'pdf'),
                ),
              _ => _excelPreview(e),
            },
          ),
        ),
      ]),
    );
  }

  // ตารางบนจอ: หัวหมวดย่อ/ขยายได้ · กดบัญชีเพื่อดูรายการเคลื่อนไหว
  Widget _table(bool e) {
    final th = ScreenTheme.of(context);
    const nameW = 380.0, numW = 128.0;
    const width = nameW + numW * 6 + 28;
    final items = _items(collapse: true);
    // ช่องไฟระหว่างคอลัมน์ (2026-12-20): ตัวเลขเว้นขอบซ้าย/ขวา
    Widget num(String s, {bool b = false, Color? color, bool it = false}) => SizedBox(
        width: numW,
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(s,
                textAlign: TextAlign.right,
                maxLines: 1,
                style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null, color: color, fontStyle: it ? FontStyle.italic : null, fontFeatures: const [FontFeature.tabularFigures()]))));
    Widget hdr(String s, {double w = numW, TextAlign a = TextAlign.right}) =>
        SizedBox(width: w, child: Padding(padding: EdgeInsets.only(left: a == TextAlign.left ? 0 : 6, right: 6), child: Text(s, textAlign: a, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))));
    Widget content(ScrollController v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: const Color(0xFFF6F8FA),
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 2),
            child: Row(children: [
              hdr(e ? 'Code / account' : 'รหัส / ชื่อบัญชี', w: nameW, a: TextAlign.left),
              for (final g in [e ? 'Opening balance' : 'ยอดยกมา', e ? 'Movement' : 'ยอดในงวด', e ? 'Closing balance' : 'ยอดยกไป']) hdr(g, w: numW * 2, a: TextAlign.center),
            ]),
          ),
          Container(
            color: const Color(0xFFF6F8FA),
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
            child: Row(children: [
              hdr(_showDims ? (e ? '   branch / dimension' : '   สาขา / มิติ') : '', w: nameW, a: TextAlign.left),
              for (var i = 0; i < 3; i++) ...[hdr(e ? 'Debit' : 'เดบิต'), hdr(e ? 'Credit' : 'เครดิต')],
            ]),
          ),
          const Divider(height: 1, color: Color(0xFFDDE3EA)),
          Expanded(
            child: ListView.builder(
              controller: v,
              itemCount: items.length,
              itemBuilder: (_, i) {
                final it = items[i];
                switch (it.kind) {
                  case 'type':
                    final col = _collapsed.contains(it.type);
                    final n = _data.where((r) => r.type == it.type && _visible(r)).length;
                    return InkWell(
                      onTap: () => setState(() => col ? _collapsed.remove(it.type) : _collapsed.add(it.type!)),
                      child: Container(
                        color: const Color(0xFFF3F5F6),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Row(children: [
                          Icon(col ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink2),
                          const SizedBox(width: 4),
                          Text('${_typeName(it.type!, e)} (${it.type})', style: TextStyle(fontWeight: FontWeight.w600, color: th.ink, fontSize: 13)),
                          const SizedBox(width: 8),
                          Text(e ? '$n accounts' : '$n บัญชี', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
                        ]),
                      ),
                    );
                  case 'row':
                    final r = it.r!;
                    final h = r.header;
                    final show = !h || _headerValues;
                    final lv = _hierarchy ? _lv(r) : 0;
                    return InkWell(
                      onTap: h ? null : () => _drill(r),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 32),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                        decoration: BoxDecoration(color: r.direct ? ImKit.redSoft : null, border: const Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                        child: Row(children: [
                          SizedBox(
                            width: nameW,
                            child: Padding(
                              padding: EdgeInsets.only(left: lv * 16.0),
                              child: Text.rich(
                                TextSpan(children: [
                                  TextSpan(text: '${r.code}  ', style: TextStyle(fontWeight: FontWeight.w600, color: th.ink)),
                                  TextSpan(text: _rowName(r, e), style: TextStyle(fontWeight: h ? FontWeight.w600 : null, color: r.direct ? ImKit.red : null)),
                                ]),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                          ),
                          for (final x in r.v) num(show ? _fmt(x) : '', b: h),
                        ]),
                      ),
                    );
                  case 'dim':
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                      decoration: const BoxDecoration(color: Color(0xFFFBFCFD), border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                      child: Row(children: [
                        SizedBox(
                          width: nameW,
                          child: Padding(
                            padding: EdgeInsets.only(left: (_hierarchy ? _lv(it.r!) * 16.0 : 0) + 22),
                            child: Text(_dimText(it.dim!, e),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: it.dim!['missing'] == true ? ImKit.red : ImKit.ink2)),
                          ),
                        ),
                        for (final x in _dimVals(it.dim!)) num(_fmt(x), color: ImKit.ink2, it: true),
                      ]),
                    );
                  case 'sub':
                    return Container(
                      color: th.soft,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                      child: Row(children: [
                        SizedBox(
                            width: nameW,
                            child: Text(e ? 'Total ${_typeName(it.type!, e)}' : 'รวม${_typeName(it.type!, e)}', style: TextStyle(fontWeight: FontWeight.w700, color: th.ink, fontSize: 12.5))),
                        for (final x in it.sum!) num(_fmt(x), b: true, color: th.ink),
                      ]),
                    );
                  default:
                    final s = it.sum!;
                    Color? c(int k) => !_filtered && (s[k - k % 2] - s[k - k % 2 + 1]).abs() >= 0.005 ? ImKit.red : th.ink;
                    return Container(
                      decoration: BoxDecoration(color: const Color(0xFFF6F8FA), border: Border(top: BorderSide(color: th.ink, width: 1.2))),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      child: Row(children: [
                        SizedBox(width: nameW, child: Text(e ? 'Grand total' : 'รวมทั้งสิ้น', style: TextStyle(fontWeight: FontWeight.w700, color: th.ink, fontSize: 12.5))),
                        for (var k = 0; k < 6; k++) num(_money.format(s[k]), b: true, color: c(k)),
                      ]),
                    );
                }
              },
            ),
          ),
        ]);
    return ReportScroll2D(minWidth: width, builder: content);
  }

  // ตัวอย่าง Excel (30 แถวแรก) + ปุ่มดาวน์โหลด
  Widget _excelPreview(bool e) {
    final cols = _xlCols(e);
    final all = _xlRows(e);
    final rows = all.take(30).toList();
    final fn = reportFileName('งบทดลอง', 'TrialBalance', e);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(children: [
          Expanded(
            child: Text(
                e
                    ? '$fn · ${all.length} rows · header 3 lines + frozen column header · type and level columns for filtering'
                    : '$fn · ${all.length} แถว · หัว 3 บรรทัด + ตรึงแถวหัวตาราง · มีหมวดและระดับไว้กรองต่อ',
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

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
