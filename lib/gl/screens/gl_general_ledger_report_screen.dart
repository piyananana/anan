// lib/gl/screens/gl_general_ledger_report_screen.dart — บัญชีแยกประเภท แบบ B บนชุดรายงานกลาง (user 2026-12-01, project_gl_reports_kit)
//   ซ้าย: ช่วงเวลาและสาขา (งวดตั้งแต่–ถึง, หลายสาขา) / บัญชีและรูปแบบ (ค้นหาในผล) / เงื่อนไขที่บันทึกไว้
//   ขวา: ตัวเลขสรุป + แท็บ ตารางบนจอ (ย่อ/ขยายทีละบัญชี) / PDF (รูปแบบเดิม) / Excel (แถวเดียวกรองต่อได้)
//   แยกก้อนตามสาขา/มิติเฉพาะบัญชีที่ผังบัญชีบังคับ (lib/gl/utils/gl_ledger_split.dart, user 2026-11-17)
//   backend: /gl_report_beginning_balance + /gl_general_ledger (period_from_id, period_to_id, branch_ids)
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
import '../models/gl_account.dart';
import '../models/gl_dimension.dart';
import '../services/gl_account_service.dart';
import '../services/gl_dimension_service.dart';
import '../utils/gl_ledger_split.dart';
import '../widgets/gl_line_account_dims.dart' show requiredDimSlots;
import '../widgets/gl_report_range.dart';

/// ก้อนของบัญชี (บัญชี + สาขา/มิติที่บังคับ)
class _Blk {
  final String key;
  final int accId;
  final String code, nameTh, nameEn, type, dims;
  final double open;
  final List<Map<String, dynamic>> tx;
  _Blk(this.key, this.accId, this.code, this.nameTh, this.nameEn, this.type, this.dims, this.open, this.tx);
  double get dr => tx.fold(0.0, (s, t) => s + glNum(t['debit_lc']));
  double get cr => tx.fold(0.0, (s, t) => s + glNum(t['credit_lc']));
  double get close => open + dr - cr;
  String name(bool e) => e && nameEn.trim().isNotEmpty ? nameEn : nameTh;
}

class GeneralLedgerReportScreen extends StatefulWidget {
  const GeneralLedgerReportScreen({super.key});

  @override
  State<GeneralLedgerReportScreen> createState() => _GeneralLedgerReportScreenState();
}

class _GeneralLedgerReportScreenState extends State<GeneralLedgerReportScreen> {
  static const _types = ['ASSET', 'LIABILITY', 'EQUITY', 'REVENUE', 'EXPENSE'];
  final _range = GlRange();
  final _money = NumberFormat('#,##0.00');
  final _df = DateFormat('dd/MM/yyyy');
  final _searchCtl = TextEditingController();

  Company? _company;
  String _userName = '';
  List<Account> _accounts = [];
  List<Account> _tree = [];
  Map<int, Account> _byId = {};
  final Map<int, int> _level = {};
  List<GlDimensionType> _dimTypes = [];
  Map<int, String> _dimCode = {};
  Map<int, String> _branchCode = {};
  bool _loading = true;
  bool _generating = false;
  String? _error;

  // เงื่อนไข
  Set<String> _typeSel = {..._types};
  Account? _from, _to;
  bool _splitByDim = true;
  bool _hideZero = true;
  bool _pageBreak = false;
  String _q = '';

  // ผลลัพธ์
  List<Map<String, dynamic>> _rawBeg = [], _rawTx = [];
  List<_Blk> _blocks = [];
  ({int count, double debit}) _pending = (count: 0, debit: 0.0);
  String _runLabel = '';
  bool _generated = false;
  int _tab = 0;
  int _pdfKey = 0;
  final Set<String> _open = {};
  bool _isEnglish = false;
  String _title = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtl.dispose();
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
      final accs = await AccountService().fetchAllRows();
      _dimTypes = await GlDimensionService().fetchActiveTypes();
      final codes = <int, String>{};
      for (final t in _dimTypes) {
        for (final v in await GlDimensionService().fetchValuesByType(t.typeCode, includeInactive: true)) {
          codes[v.id] = v.valueCode;
        }
      }
      _dimCode = codes;
      _branchCode = {for (final b in await BranchService().fetchRows()) if (b.id != null) b.id!: b.branchCode};
      _accounts = accs;
      _byId = {for (final a in accs) a.id: a};
      _level.clear();
      for (final a in accs) {
        var lv = 0;
        int? p = a.parentId;
        while (p != null && _byId.containsKey(p) && lv < 20) {
          lv++;
          p = _byId[p]!.parentId;
        }
        _level[a.id] = lv;
      }
      final kids = <int?, List<Account>>{};
      for (final a in accs) {
        kids.putIfAbsent(_byId.containsKey(a.parentId) ? a.parentId : null, () => []).add(a);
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

  // ── ประมวลผล ──
  Future<void> _generate() async {
    if (_range.year == null) return;
    setState(() => _generating = true);
    try {
      final p = _range.params();
      final beg = await glReportGet('gl_report_beginning_balance', p) as List;
      final tx = await glReportGet('gl_general_ledger', {
        ...p,
        if (_from != null) 'account_from': _from!.accountCode,
        if (_to != null) 'account_to': _to!.accountCode,
      }) as List;
      final pend = await _range.pendingDrafts();
      if (!mounted) return;
      _rawBeg = beg.map((x) => Map<String, dynamic>.from(x as Map)).toList();
      _rawTx = tx.map((x) => Map<String, dynamic>.from(x as Map)).toList();
      _pending = pend;
      _runLabel = _range.label(_isEnglish);
      _build();
      setState(() {
        _generated = true;
        _open
          ..clear()
          ..addAll(_blocks.length <= 30 ? _blocks.map((b) => b.key) : const <String>[]);
        _pdfKey++;
      });
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  /// สร้างก้อนบัญชีจากข้อมูลดิบ (แยกสาขา/มิติตามตัวเลือก) — เรียกใหม่เมื่อเปลี่ยนตัวเลือกที่ไม่ต้องดึงข้อมูล
  void _build() {
    final r = glSplitLedger(_rawBeg, _rawTx, (id) {
      if (!_splitByDim) return glNoSplit;
      final acc = _byId[id];
      return (branch: acc?.branchRequired ?? false, slots: requiredDimSlots(acc, _dimTypes));
    });
    final txBy = <String, List<Map<String, dynamic>>>{};
    for (final t in r.transactions) {
      txBy.putIfAbsent(glSplitKey(t), () => []).add(t);
    }
    final begBy = {for (final b in r.beginning) glSplitKey(b): b};
    final keys = {...txBy.keys, ...begBy.keys};
    final out = <_Blk>[];
    for (final k in keys) {
      final src = txBy[k]?.first ?? begBy[k]!;
      final id = (src['account_id'] as num).toInt();
      final a = _byId[id];
      final code = a?.accountCode ?? '${src['account_code'] ?? id}';
      if (_from != null && code.compareTo(_from!.accountCode) < 0) continue;
      if (_to != null && code.compareTo(_to!.accountCode) > 0) continue;
      if (!_typeSel.contains(a?.accountType ?? '')) continue;
      final b = begBy[k];
      final open = b == null ? 0.0 : glNum(b['amount_dr']) - glNum(b['amount_cr']);
      final tx = txBy[k] ?? const <Map<String, dynamic>>[];
      if (_hideZero && open.abs() < 0.005 && tx.isEmpty) continue;
      out.add(_Blk(k, id, code, a?.accountNameThai ?? '${src['account_name_thai'] ?? ''}', a?.accountNameEng ?? '${src['account_name_eng'] ?? ''}', a?.accountType ?? '',
          _dimText(src), open, tx));
    }
    int c(dynamic x, dynamic y) => (x as int? ?? 0).compareTo(y as int? ?? 0);
    out.sort((x, y) {
      var r = x.code.compareTo(y.code);
      if (r != 0) return r;
      final a = (txBy[x.key]?.first ?? begBy[x.key])!, b = (txBy[y.key]?.first ?? begBy[y.key])!;
      r = c(a['branch_id'], b['branch_id']);
      for (var i = 1; r == 0 && i <= 5; i++) {
        r = c(a['dim${i}_id'], b['dim${i}_id']);
      }
      return r;
    });
    _blocks = out;
  }

  String _dimText(Map<String, dynamic> r) {
    final e = _isEnglish;
    final parts = <String>[];
    final br = r['branch_id'] == null ? '' : (_branchCode[(r['branch_id'] as num).toInt()] ?? '');
    if (br.isNotEmpty) parts.add('${e ? 'Branch' : 'สาขา'}: $br');
    for (final t in _dimTypes) {
      final id = r['dim${t.slotNo}_id'];
      final code = id == null ? '' : (_dimCode[(id as num).toInt()] ?? '');
      if (code.isNotEmpty) parts.add('${e && (t.nameEng ?? '').isNotEmpty ? t.nameEng! : t.nameThai}: $code');
    }
    return parts.join(' / ');
  }

  /// ค้นหาในผล: เลขที่เอกสาร / อ้างอิง / คำอธิบาย — ซ่อนบัญชีที่ไม่มีรายการตรง
  List<_Blk> get _shown {
    final q = _q.trim().toLowerCase();
    if (q.isEmpty) return _blocks;
    final out = <_Blk>[];
    for (final b in _blocks) {
      final hit = b.code.toLowerCase().contains(q) || b.nameTh.toLowerCase().contains(q) || b.nameEn.toLowerCase().contains(q);
      if (hit) {
        out.add(b);
        continue;
      }
      final tx = b.tx.where((t) => '${t['doc_no'] ?? ''} ${t['ref_doc_no'] ?? ''} ${t['description'] ?? ''}'.toLowerCase().contains(q)).toList();
      if (tx.isNotEmpty) out.add(_Blk(b.key, b.accId, b.code, b.nameTh, b.nameEn, b.type, b.dims, b.open, tx));
    }
    return out;
  }

  String _d(dynamic v) {
    final d = parseLocalDateNullable(v);
    return d == null ? '' : _df.format(d);
  }

  String _fmt(double v) => v.abs() < 0.005 ? '' : _money.format(v);
  bool get _filtered => _typeSel.length != _types.length || _from != null || _to != null || _q.trim().isNotEmpty;

  String _condition(bool e) {
    final all = e ? 'All' : 'ทั้งหมด';
    return [
      _runLabel.isEmpty ? _range.label(e) : _runLabel,
      if (_typeSel.length != _types.length) '${e ? 'Type' : 'หมวด'}: ${_typeSel.map((t) => accountTypeLabel(t, e)).join(', ')}',
      '${e ? 'Account' : 'บัญชี'}: ${_from?.accountCode ?? all} - ${_to?.accountCode ?? all}',
      if (_splitByDim && _dimTypes.isNotEmpty) e ? 'Split by required branch/dimension' : 'แยกสาขา/มิติที่บังคับ',
      if (_hideZero) e ? 'Accounts with balance or entries' : 'เฉพาะบัญชีที่มียอดหรือมีรายการ',
      if (_q.trim().isNotEmpty) '${e ? 'Search' : 'ค้นหา'}: "${_q.trim()}"',
    ].join('  |  ');
  }

  String _summary(bool e) {
    final l = _shown;
    final dr = l.fold(0.0, (s, b) => s + b.dr), cr = l.fold(0.0, (s, b) => s + b.cr);
    final n = l.fold(0, (s, b) => s + b.tx.length);
    final pend = _pending.count > 0 ? (e ? ' · ${_pending.count} draft entries not included' : ' · รายการร่างค้าง ${_pending.count} รายการ (ไม่รวมในยอด)') : '';
    return e
        ? '${l.length} accounts · $n lines · debit ${_money.format(dr)} / credit ${_money.format(cr)}$pend'
        : '${l.length} บัญชี · $n รายการ · เดบิต ${_money.format(dr)} / เครดิต ${_money.format(cr)}$pend';
  }

  // ── เงื่อนไขที่บันทึกไว้ ──
  Map<String, dynamic> _presetNow() => {
        ..._range.toPreset(),
        'types': _typeSel.toList(),
        'from': _from?.accountCode,
        'to': _to?.accountCode,
        'split': _splitByDim,
        'hideZero': _hideZero,
        'pageBreak': _pageBreak,
      };

  void _applyPreset(Map<String, dynamic> p) {
    Account? byCode(dynamic c) => c == null ? null : _accounts.where((a) => a.accountCode == '$c').firstOrNull;
    setState(() {
      _range.applyPreset(p);
      _typeSel = ((p['types'] as List?) ?? _types).map((x) => '$x').toSet();
      _from = byCode(p['from']);
      _to = byCode(p['to']);
      _splitByDim = p['split'] != false;
      _hideZero = p['hideZero'] != false;
      _pageBreak = p['pageBreak'] == true;
    });
    _generate();
  }

  Future<void> _pickAccount(bool from) async {
    final picked = await showDialog<Account>(context: context, builder: (_) => GlAccountPickDialog(accounts: _tree, level: _level, isEnglish: _isEnglish));
    if (picked == null) return;
    setState(() => from ? _from = picked : _to = picked);
  }

  void _rebuild(void Function() change) {
    setState(() {
      change();
      if (_generated) {
        _build();
        _pdfKey++;
      }
    });
  }

  // ── PDF (รูปแบบเดิม: ยอดยกมา / รายการ / รวมและยกไป ต่อบัญชี) ──
  Future<Uint8List> _pdf(PdfPageFormat format) async {
    final e = _isEnglish;
    final title = _title;
    final doc = pw.Document();
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));
    const widths = {
      0: pw.FlexColumnWidth(1.2), 1: pw.FlexColumnWidth(1.0), 2: pw.FlexColumnWidth(1.5), 3: pw.FlexColumnWidth(0.5), 4: pw.FlexColumnWidth(1.0), 5: pw.FlexColumnWidth(1.5),
      6: pw.FlexColumnWidth(1.2), 7: pw.FlexColumnWidth(3.0), 8: pw.FlexColumnWidth(1.5), 9: pw.FlexColumnWidth(1.5), 10: pw.FlexColumnWidth(1.5),
    };
    final heads = e
        ? ['Doc Date', 'Doc\nType', 'Voucher No.', 'Line', 'Ref\nType', 'Ref No.', 'Ref Date', 'Description', 'Debit', 'Credit', 'B/F/Acc\n/C/F']
        : ['วันที่เอกสาร', 'ประเภท\nเอกสาร', 'เลขที่ใบสำคัญ', 'ลำดับ', 'ประเภท\nอ้างอิง', 'เลขที่อ้างอิง', 'วันที่อ้างอิง', 'อธิบายรายการ', 'เดบิต', 'เครดิต', 'ยกมา/สะสม\n/ยกไป'];
    final header = pw.Table(columnWidths: widths, border: pw.TableBorder.all(color: PdfColors.grey800, width: 0.5), children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        children: [for (final t in heads) pw.Padding(padding: const pw.EdgeInsets.all(2), child: pw.Text(t, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)))],
      ),
    ]);
    pw.TableRow txRow(List<String> v) => pw.TableRow(children: [
          for (var i = 0; i < v.length; i++)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 3),
              child: pw.Text(v[i], textAlign: i >= 8 ? pw.TextAlign.right : ([0, 1, 3, 4, 6].contains(i) ? pw.TextAlign.center : pw.TextAlign.left), style: const pw.TextStyle(fontSize: 10)),
            ),
        ]);
    pw.Widget t(String s, {bool right = false}) =>
        pw.Padding(padding: const pw.EdgeInsets.all(3), child: pw.Text(s, textAlign: right ? pw.TextAlign.right : pw.TextAlign.left, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5)));
    final blocks = _shown;
    final body = <pw.Widget>[];
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      if (i > 0 && _pageBreak) body.add(pw.NewPage());
      var run = b.open;
      body.add(pw.Table(columnWidths: const {0: pw.FlexColumnWidth(13.9), 1: pw.FlexColumnWidth(1.5)}, children: [
        pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey100), children: [
          t('${e ? 'Code/Account' : 'รหัส/ชื่อบัญชี'}: ${b.code} ${b.name(e)} ${b.dims.isNotEmpty ? '(${b.dims})' : ''}'),
          t(_money.format(run), right: true),
        ]),
      ]));
      final rows = <pw.TableRow>[];
      for (final x in b.tx) {
        final dr = glNum(x['debit_lc']), cr = glNum(x['credit_lc']);
        run += dr - cr;
        rows.add(txRow([
          _d(x['doc_date']), '${x['doc_code'] ?? ''}', '${x['doc_no'] ?? ''}', '${x['line_no'] ?? ''}', '${x['ref_doc_code'] ?? ''}', '${x['ref_doc_no'] ?? ''}', _d(x['ref_doc_date']),
          '${x['description'] ?? ''}', _fmt(dr), _fmt(cr), _money.format(run),
        ]));
      }
      if (rows.isNotEmpty) {
        body.add(pw.Table(
            columnWidths: widths,
            border: const pw.TableBorder(left: pw.BorderSide(width: 0.5), right: pw.BorderSide(width: 0.5), verticalInside: pw.BorderSide(width: 0.1, color: PdfColors.grey400)),
            children: rows));
      }
      body.add(pw.Table(
        columnWidths: const {0: pw.FlexColumnWidth(10.9), 1: pw.FlexColumnWidth(1.5), 2: pw.FlexColumnWidth(1.5), 3: pw.FlexColumnWidth(1.5)},
        border: pw.TableBorder.all(width: 0.5),
        children: [
          pw.TableRow(children: [
            t(e ? 'Total Debit / Credit / Carry Fwd' : 'ยอดรวมเดบิต / เครดิต / ยกไป', right: true),
            t(b.tx.isEmpty ? '' : _money.format(b.dr), right: true),
            t(b.tx.isEmpty ? '' : _money.format(b.cr), right: true),
            t(_money.format(b.close), right: true),
          ]),
        ],
      ));
      body.add(pw.SizedBox(height: 12));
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

  // ── Excel: ทุกแถวมีรหัสบัญชี กรองต่อได้ ──
  List<String> _xlCols(bool e) => [
        e ? 'Account code' : 'รหัสบัญชี',
        e ? 'Account name' : 'ชื่อบัญชี',
        e ? 'Branch / dimension' : 'สาขา / มิติ',
        e ? 'Row' : 'แถว',
        e ? 'Date' : 'วันที่',
        e ? 'Doc type' : 'ประเภท',
        e ? 'Doc no.' : 'เลขที่',
        e ? 'Line' : 'ลำดับ',
        e ? 'Reference' : 'อ้างอิง',
        e ? 'Ref date' : 'วันที่อ้างอิง',
        e ? 'Description' : 'คำอธิบาย',
        e ? 'Debit' : 'เดบิต',
        e ? 'Credit' : 'เครดิต',
        e ? 'Balance' : 'คงเหลือ',
      ];

  List<List<Object>> _xlRows(bool e) {
    final out = <List<Object>>[];
    for (final b in _shown) {
      final name = b.name(e);
      var run = b.open;
      out.add([b.code, name, b.dims, e ? 'Opening' : 'ยอดยกมา', '', '', '', '', '', '', '', '', '', run]);
      for (final x in b.tx) {
        final dr = glNum(x['debit_lc']), cr = glNum(x['credit_lc']);
        run += dr - cr;
        out.add([
          b.code, name, b.dims, e ? 'Entry' : 'รายการ', _d(x['doc_date']), '${x['doc_code'] ?? ''}', '${x['doc_no'] ?? ''}', (x['line_no'] as num?)?.toInt() ?? '',
          '${x['ref_doc_code'] ?? ''} ${x['ref_doc_no'] ?? ''}'.trim(), _d(x['ref_doc_date']), '${x['description'] ?? ''}', dr == 0 ? '' : dr, cr == 0 ? '' : cr, run,
        ]);
      }
      out.add([b.code, name, b.dims, e ? 'Total' : 'รวม', '', '', '', '', '', '', '', b.dr, b.cr, b.close]);
    }
    return out;
  }

  Future<void> _excel() async {
    final e = _isEnglish;
    try {
      final ex = Excel.createExcel();
      ex.rename('Sheet1', 'GeneralLedger');
      final s = ex['GeneralLedger'];
      var r = reportExcelHeader(s,
          isEnglish: e,
          company: _company?.displayName(e) ?? '',
          title: _title,
          condition: _condition(e),
          userName: _userName,
          columns: _xlCols(e),
          widths: [12, 34, 24, 10, 11, 9, 16, 6, 20, 11, 40, 15, 15, 16]);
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
      await downloadFile(reportExcelFreeze(bytes, 5), reportFileName('บัญชีแยกประเภท', 'GeneralLedger', e));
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
    _title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'General Ledger' : 'บัญชีแยกประเภท'));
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
                  title: e ? 'General ledger' : 'บัญชีแยกประเภท',
                  condition: _generated ? _runLabel : _range.label(e),
                  generating: _generating,
                  onGenerate: _range.year == null ? null : _generate,
                  actions: [
                    if (canPrint) ReportBarButton('PDF', Icons.picture_as_pdf_outlined, _generated ? () => setState(() => _tab = 1) : null),
                    if (canExport) ReportBarButton('Excel', Icons.grid_on_outlined, _generated && _blocks.isNotEmpty ? _excel : null),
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

  List<Widget> _filters(bool e) => [
        GlRangeCard(range: _range, isEnglish: e, onChanged: () => setState(() {})),
        ReportFilterCard(no: 2, title: e ? 'Accounts and layout' : 'บัญชีและรูปแบบ', color: ImKit.gParty, children: [
          ReportLabel(e ? 'Account type' : 'หมวดบัญชี'),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final t in _types)
              ReportChip(accountTypeLabel(t, e), _typeSel.contains(t), () => _rebuild(() => _typeSel.contains(t) ? (_typeSel.length > 1 ? _typeSel.remove(t) : null) : _typeSel.add(t))),
          ]),
          ReportLabel(e ? 'Account code' : 'รหัสบัญชี'),
          Row(children: [
            Expanded(child: GlAccountRangeField(label: e ? 'From' : 'ตั้งแต่', value: _from, onPick: () => _pickAccount(true), onClear: () => setState(() => _from = null))),
            const SizedBox(width: 6),
            Expanded(child: GlAccountRangeField(label: e ? 'To' : 'ถึง', value: _to, onPick: () => _pickAccount(false), onClear: () => setState(() => _to = null))),
          ]),
          if (_dimTypes.isNotEmpty)
            ReportCheck(e ? 'Split by branch / dimension' : 'แยกสาขา/มิติ', _splitByDim, (v) => _rebuild(() => _splitByDim = v), hint: e ? 'only what the chart requires' : 'เฉพาะบัญชีที่ผังกำหนด'),
          ReportCheck(e ? 'Only accounts with balance or entries' : 'เฉพาะบัญชีที่มียอดหรือมีรายการ', _hideZero, (v) => _rebuild(() => _hideZero = v)),
          ReportCheck(e ? 'New page for each account (PDF)' : 'ขึ้นหน้าใหม่ทุกบัญชี (PDF)', _pageBreak, (v) => _rebuild(() => _pageBreak = v)),
          ReportLabel(e ? 'Search in results' : 'ค้นหาในผล'),
          TextField(
            controller: _searchCtl,
            onChanged: (v) => setState(() {
              _q = v;
              _pdfKey++;
            }),
            style: const TextStyle(fontSize: 12.5),
            decoration: InputDecoration(
              isDense: true,
              hintText: e ? 'Doc no. / reference / description' : 'เลขที่เอกสาร / อ้างอิง / คำอธิบาย',
              prefixIcon: const Icon(Icons.search, size: 16),
              prefixIconConstraints: const BoxConstraints(minWidth: 30),
              border: const OutlineInputBorder(),
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            ),
          ),
        ]),
        ReportFilterCard(no: 3, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
          ReportPresetBar(reportKey: 'gl_ledger', current: _presetNow, onApply: _applyPreset),
        ]),
      ];

  Widget _result(bool e, bool canPrint, bool canExport) {
    final l = _shown;
    final dr = l.fold(0.0, (s, b) => s + b.dr), cr = l.fold(0.0, (s, b) => s + b.cr);
    final lines = l.fold(0, (s, b) => s + b.tx.length);
    final docs = {for (final b in l) for (final t in b.tx) '${t['doc_code']}|${t['doc_no']}'}.length;
    final ok = (dr - cr).abs() < 0.005;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Accounts' : 'บัญชีที่แสดง', '${l.length}', e ? 'blocks by account / required dims' : 'ก้อนตามบัญชี / มิติที่บังคับ'),
          ImKpi(e ? 'Entries' : 'รายการ', '$lines', e ? 'from $docs documents' : 'จาก $docs เอกสาร'),
          ImKpi(e ? 'Total debit' : 'เดบิตรวม', _money.format(dr), e ? 'in the selected range' : 'ในช่วงที่เลือก'),
          ImKpi(e ? 'Total credit' : 'เครดิตรวม', _money.format(cr),
              _filtered ? (e ? 'filtered accounts only' : 'เฉพาะบัญชีตามเงื่อนไข') : (ok ? (e ? 'debit = credit · balanced' : 'เดบิต = เครดิต · สมดุล') : (e ? 'difference ${_money.format(dr - cr)}' : 'ผลต่าง ${_money.format(dr - cr)}')),
              warn: !_filtered && !ok),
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
            TextButton.icon(
                onPressed: () => setState(() => _open.addAll(_blocks.map((b) => b.key))), icon: const Icon(Icons.unfold_more, size: 16), label: Text(e ? 'Expand all' : 'ขยายทั้งหมด')),
            TextButton.icon(onPressed: () => setState(_open.clear), icon: const Icon(Icons.unfold_less, size: 16), label: Text(e ? 'Collapse all' : 'ย่อทั้งหมด')),
          ],
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: l.isEmpty
                ? Center(child: Text(e ? 'No entries match the conditions' : 'ไม่พบรายการตามเงื่อนไข', style: const TextStyle(color: ImKit.ink2)))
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
                        pdfFileName: reportFileName('บัญชีแยกประเภท', 'GeneralLedger', e, ext: 'pdf'),
                      ),
                    _ => _excelPreview(e),
                  },
          ),
        ),
      ]),
    );
  }

  // ตารางบนจอ: หัวบัญชีกดย่อ/ขยาย แสดงยอดยกมา รวม และยกไป
  Widget _table(bool e, List<_Blk> blocks) {
    final th = ScreenTheme.of(context);
    const cols = <double>[88, 150, 44, 160, 320, 124, 124, 134];
    final width = cols.fold<double>(0, (s, c) => s + c) + 28;
    final leftW = cols.take(5).fold<double>(0, (s, c) => s + c);
    final items = <(String, _Blk, Map<String, dynamic>?, double)>[];
    for (final b in blocks) {
      items.add(('acc', b, null, 0));
      if (_open.contains(b.key)) {
        var run = b.open;
        items.add(('open', b, null, run));
        for (final t in b.tx) {
          run += glNum(t['debit_lc']) - glNum(t['credit_lc']);
          items.add(('tx', b, t, run));
        }
      }
    }
    TextStyle num0({bool b = false, Color? c}) => TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null, color: c, fontFeatures: const [FontFeature.tabularFigures()]);
    Widget cell(int i, String s, {TextStyle? st, bool right = false}) =>
        SizedBox(
            width: cols[i],
            // ช่องไฟระหว่างคอลัมน์ (2026-12-20)
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: right ? TextAlign.right : TextAlign.left, style: st ?? const TextStyle(fontSize: 12.5))));
    final heads = [
      e ? 'Date' : 'วันที่', e ? 'Document' : 'เลขที่เอกสาร', e ? 'Line' : 'ลำดับ', e ? 'Reference' : 'อ้างอิง', e ? 'Description' : 'คำอธิบาย',
      e ? 'Debit' : 'เดบิต', e ? 'Credit' : 'เครดิต', e ? 'Balance' : 'คงเหลือ',
    ];
    Widget content(ScrollController v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: const Color(0xFFF6F8FA),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(children: [
              for (var i = 0; i < heads.length; i++) cell(i, heads[i], right: i >= 5, st: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2)),
            ]),
          ),
          const Divider(height: 1, color: Color(0xFFDDE3EA)),
          Expanded(
            child: ListView.builder(
              controller: v,
              itemCount: items.length,
              itemBuilder: (_, i) {
                final (kind, b, t, run) = items[i];
                switch (kind) {
                  case 'acc':
                    final open = _open.contains(b.key);
                    return InkWell(
                      onTap: () => setState(() => open ? _open.remove(b.key) : _open.add(b.key)),
                      child: Container(
                        color: const Color(0xFFF3F5F6),
                        padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
                        child: Row(children: [
                          SizedBox(
                            width: leftW + 4,
                            child: Row(children: [
                              Icon(open ? Icons.expand_more : Icons.chevron_right, size: 18, color: ImKit.ink2),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text.rich(
                                  TextSpan(children: [
                                    TextSpan(text: '${b.code}  ', style: TextStyle(fontWeight: FontWeight.w700, color: th.ink)),
                                    TextSpan(text: b.name(e), style: const TextStyle(fontWeight: FontWeight.w600)),
                                    if (b.dims.isNotEmpty) TextSpan(text: '   ${b.dims}', style: const TextStyle(color: ImKit.ink2, fontSize: 12)),
                                    TextSpan(
                                        text: e ? '   · opening ${_money.format(b.open)} · ${b.tx.length} lines' : '   · ยกมา ${_money.format(b.open)} · ${b.tx.length} รายการ',
                                        style: const TextStyle(color: ImKit.ink3, fontSize: 12)),
                                  ]),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                            ]),
                          ),
                          cell(5, _fmt(b.dr), right: true, st: num0(b: true)),
                          cell(6, _fmt(b.cr), right: true, st: num0(b: true)),
                          cell(7, _money.format(b.close), right: true, st: num0(b: true, c: b.close < 0 ? ImKit.red : th.ink)),
                        ]),
                      ),
                    );
                  case 'open':
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                      child: Row(children: [
                        SizedBox(width: leftW, child: Text(e ? 'Opening balance' : 'ยอดยกมา', style: const TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic, color: ImKit.ink2))),
                        cell(5, ''),
                        cell(6, ''),
                        cell(7, _money.format(run), right: true, st: num0(c: ImKit.ink2)),
                      ]),
                    );
                  default:
                    final x = t!;
                    final dr = glNum(x['debit_lc']), cr = glNum(x['credit_lc']);
                    final ref = '${x['ref_doc_code'] ?? ''} ${x['ref_doc_no'] ?? ''}'.trim();
                    return Container(
                      constraints: const BoxConstraints(minHeight: 30),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                      child: Row(children: [
                        cell(0, _d(x['doc_date'])),
                        cell(1, '${x['doc_code'] ?? ''} ${x['doc_no'] ?? ''}'.trim(), st: TextStyle(fontSize: 12.5, color: th.ink, fontWeight: FontWeight.w500)),
                        cell(2, '${x['line_no'] ?? ''}'),
                        Tooltip(message: _d(x['ref_doc_date']), child: cell(3, ref, st: const TextStyle(fontSize: 12.5, color: ImKit.ink2))),
                        Tooltip(message: '${x['description'] ?? ''}', waitDuration: const Duration(milliseconds: 600), child: cell(4, '${x['description'] ?? ''}')),
                        cell(5, _fmt(dr), right: true, st: num0()),
                        cell(6, _fmt(cr), right: true, st: num0()),
                        cell(7, _money.format(run), right: true, st: num0(c: run < 0 ? ImKit.red : null)),
                      ]),
                    );
                }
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
    final fn = reportFileName('บัญชีแยกประเภท', 'GeneralLedger', e);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(children: [
          Expanded(
            child: Text(
                e
                    ? '$fn · ${all.length} rows · header 3 lines + frozen column header · account code on every row for filtering'
                    : '$fn · ${all.length} แถว · หัว 3 บรรทัด + ตรึงแถวหัวตาราง · มีรหัสบัญชีทุกแถวไว้กรองต่อ',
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
