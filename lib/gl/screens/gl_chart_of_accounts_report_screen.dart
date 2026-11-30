// lib/gl/screens/gl_chart_of_accounts_report_screen.dart — รายงานผังบัญชี แบบ B (user 2026-11-30, project_report_kit_coa)
//   แม่แบบรายงานข้อมูลหลักของทุกโมดูล — ใช้ชุดกลาง sa_report_kit.dart
//   ซ้าย: เงื่อนไข (ช่วงข้อมูล / รูปแบบ / ข้อมูลเพิ่มเติม / เงื่อนไขที่บันทึกไว้) + ประมวลผล
//   ขวา: ตัวเลขสรุป (กดเพื่อกรอง) + แท็บ ตารางบนจอ / ตัวอย่างพิมพ์ (PDF, Laser/Dot matrix เดิม) / Excel
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:excel/excel.dart' hide Border;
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
import '../models/gl_account_summary.dart';
import '../models/gl_dimension.dart';
import '../services/gl_account_service.dart';
import '../services/gl_dimension_service.dart';

typedef _Use = ({String module, String screenTh, String screenEn, String fieldTh, String fieldEn, int count});

class ChartOfAccountsReportScreen extends StatefulWidget {
  const ChartOfAccountsReportScreen({super.key});

  @override
  State<ChartOfAccountsReportScreen> createState() => _ChartOfAccountsReportScreenState();
}

class _ChartOfAccountsReportScreenState extends State<ChartOfAccountsReportScreen> {
  static const _types = ['ASSET', 'LIABILITY', 'EQUITY', 'REVENUE', 'EXPENSE'];
  static const _flags = ['control', 'branch', 'dimreq', 'unused', 'nosetup'];
  final _svc = AccountService();

  // ข้อมูล
  Company? _company;
  String _userName = '';
  List<Account> _accounts = [];
  final Map<int, int> _level = {};
  Map<int, Account> _byId = {};
  List<Account> _tree = [];
  Map<String, GlDimensionType> _dimTypes = {};
  Map<int, List<_Use>>? _usage;
  Map<int, double>? _net; // ยอดสุทธิของบัญชี (หัวบัญชี = รวมบัญชีย่อย)
  List<GlFiscalYearRef> _years = [];
  GlFiscalYearRef? _fy;
  bool _loading = true;
  bool _generating = false;
  String? _error;

  // เงื่อนไข
  Set<String> _typeSel = {..._types};
  Account? _from, _to;
  String _status = 'active'; // active / inactive / all
  String _kind = 'all'; // all / header / posting
  final Set<String> _flagSel = {};
  int _maxLevel = 0; // 0 = ทุกระดับ
  bool _groupByType = true;
  bool _pageBreak = false;
  String _nameMode = 'both'; // both / screen
  bool _secSet = true, _secBal = false, _secUse = false, _secAud = false;
  int? _fyId;

  // ผลลัพธ์
  List<Account> _rows = [];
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
      final accs = await _svc.fetchAllRows();
      final dims = await GlDimensionService().fetchActiveTypes();
      _accounts = accs;
      _dimTypes = {for (final d in dims) d.typeCode: d};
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
      _usage = null;
      _net = null;
      if (mounted) setState(() => _loading = false);
      if (_generated) await _generate();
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

  // ── ประมวลผล ──
  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      if ((_secUse || _flagSel.contains('nosetup')) && _usage == null) _usage = await _svc.fetchUsageAll();
      if (_secBal && (_net == null || _fy?.id != _fyId)) {
        final b = await _svc.fetchBalancesWithYears(fiscalYearId: _fyId);
        _years = b.years;
        _fy = b.fiscalYear;
        _fyId ??= b.fiscalYear?.id;
        // หัวบัญชีรวมยอดบัญชีย่อยทุกระดับ
        final net = <int, double>{};
        b.net.forEach((id, v) {
          int? cur = id;
          var guard = 0;
          while (cur != null && guard++ < 20) {
            net[cur] = (net[cur] ?? 0) + v;
            cur = _byId[cur]?.parentId;
          }
        });
        _net = net;
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    }
    final rows = _tree.where(_match).toList();
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _generated = true;
      _generating = false;
      _pdfKey++;
    });
  }

  bool _match(Account a) {
    if (!_typeSel.contains(a.accountType)) return false;
    if (_from != null && a.accountCode.compareTo(_from!.accountCode) < 0) return false;
    if (_to != null && a.accountCode.compareTo(_to!.accountCode) > 0) return false;
    if (_status == 'active' && !a.isActive) return false;
    if (_status == 'inactive' && a.isActive) return false;
    if (_kind == 'header' && a.isNormalAccount) return false;
    if (_kind == 'posting' && !a.isNormalAccount) return false;
    if (_maxLevel > 0 && (_level[a.id] ?? 0) >= _maxLevel) return false;
    if (_flagSel.contains('control') && !a.isControlAccount) return false;
    if (_flagSel.contains('branch') && !a.branchRequired) return false;
    if (_flagSel.contains('dimreq') && !a.dimRules.any((r) => r.isRequired)) return false;
    if (_flagSel.contains('unused') && !(a.isNormalAccount && !a.hasTransactions)) return false;
    if (_flagSel.contains('nosetup') && !(a.isNormalAccount && (_usage?[a.id] ?? const []).isEmpty)) return false;
    return true;
  }

  // ── ข้อความ ──
  String _typeName(String t, bool e) => accountTypeLabel(t, e);
  String _name(Account a, bool e) => e && a.accountNameEng.trim().isNotEmpty ? a.accountNameEng : a.accountNameThai;
  String _kindLabel(Account a, bool e) =>
      !a.isNormalAccount ? (e ? 'Header' : 'หัวบัญชี') : (a.isControlAccount ? (e ? 'Control' : 'บัญชีคุม') : (e ? 'Posting' : 'ลงรายการได้'));
  String _dimName(String code, bool e) {
    final d = _dimTypes[code];
    if (d == null) return code;
    return e && (d.nameEng ?? '').isNotEmpty ? d.nameEng! : d.nameThai;
  }

  List<String> _settings(Account a, bool e) => [
        if (!a.isNormalAccount) e ? 'Header' : 'หัวบัญชี',
        if (a.isControlAccount) e ? 'Control' : 'บัญชีคุม',
        if (a.branchRequired) e ? 'Branch required' : 'ระบุสาขา',
        for (final r in a.dimRules) r.isRequired ? '${e ? 'Required' : 'มิติบังคับ'}: ${_dimName(r.typeCode, e)}' : '${e ? 'Dimension' : 'มิติ'}: ${_dimName(r.typeCode, e)}',
      ];

  String _usageText(Account a, bool e) => (_usage?[a.id] ?? const <_Use>[])
      .map((u) => '${u.module} ${e ? u.screenEn : u.screenTh} · ${e ? u.fieldEn : u.fieldTh}${u.count > 1 ? ' ×${u.count}' : ''}')
      .join('; ');

  String _auditText(Account a, bool e) {
    final d = a.updatedAt ?? a.createdAt;
    final who = a.updatedBy ?? a.createdBy ?? '';
    return [who, if (d != null) DateFormat('dd/MM/yyyy').format(d.toLocal())].where((s) => s.isNotEmpty).join(' · ');
  }

  final _money = NumberFormat('#,##0.00');
  String _bal(Account a) => _money.format(_net?[a.id] ?? 0);

  String _condition(bool e) {
    final all = e ? 'All' : 'ทั้งหมด';
    final parts = <String>[
      '${e ? 'Type' : 'หมวด'}: ${_typeSel.length == _types.length ? all : _typeSel.map((t) => _typeName(t, e)).join(', ')}',
      '${e ? 'Code' : 'รหัส'}: ${_from?.accountCode ?? all} - ${_to?.accountCode ?? all}',
      '${e ? 'Status' : 'สถานะ'}: ${_status == 'active' ? (e ? 'Active' : 'ใช้งาน') : (_status == 'inactive' ? (e ? 'Inactive' : 'หยุดใช้') : all)}',
      if (_kind != 'all') _kind == 'header' ? (e ? 'Header accounts only' : 'เฉพาะหัวบัญชี') : (e ? 'Posting accounts only' : 'เฉพาะบัญชีลงรายการได้'),
      if (_flagSel.isNotEmpty) '${e ? 'Only' : 'เฉพาะ'}: ${_flagSel.map((f) => _flagLabel(f, e)).join(', ')}',
      '${e ? 'Level' : 'ระดับ'}: ${_maxLevel == 0 ? all : '1-$_maxLevel'}',
      if (_secBal && _fy != null) '${e ? 'Balance FY' : 'ยอดปีบัญชี'} ${_fy!.fyCode}',
    ];
    return parts.join('  |  ');
  }

  String _flagLabel(String f, bool e) => switch (f) {
        'control' => e ? 'control accounts' : 'บัญชีคุม',
        'branch' => e ? 'branch required' : 'ต้องระบุสาขา',
        'dimreq' => e ? 'required dimensions' : 'มีมิติบังคับ',
        'unused' => e ? 'never posted' : 'ไม่เคยมีรายการ',
        _ => e ? 'not used in setups' : 'ไม่ได้ใช้ในตั้งค่า',
      };

  ({int total, int header, int posting, int control}) _count(Iterable<Account> l) {
    var h = 0, p = 0, k = 0;
    for (final a in l) {
      a.isNormalAccount ? p++ : h++;
      if (a.isControlAccount) k++;
    }
    return (total: h + p, header: h, posting: p, control: k);
  }

  String _summary(bool e) {
    final c = _count(_rows);
    return e
        ? 'Total ${c.total} accounts (header ${c.header} / posting ${c.posting} / control ${c.control})'
        : 'ทั้งหมด ${c.total} บัญชี (หัวบัญชี ${c.header} / ลงรายการได้ ${c.posting} / บัญชีคุม ${c.control})';
  }

  /// กลุ่มตามหมวด (ต่อเนื่องตามลำดับต้นไม้) หรือกลุ่มเดียว
  List<(String?, List<Account>)> get _groups {
    if (!_groupByType) return [(null, _rows)];
    final out = <(String?, List<Account>)>[];
    for (final a in _rows) {
      if (out.isNotEmpty && out.last.$1 == a.accountType) {
        out.last.$2.add(a);
      } else {
        out.add((a.accountType, [a]));
      }
    }
    return out;
  }

  // ── เงื่อนไขที่บันทึกไว้ ──
  Map<String, dynamic> _presetNow() => {
        'types': _typeSel.toList(),
        'from': _from?.accountCode,
        'to': _to?.accountCode,
        'status': _status,
        'kind': _kind,
        'flags': _flagSel.toList(),
        'level': _maxLevel,
        'group': _groupByType,
        'pageBreak': _pageBreak,
        'names': _nameMode,
        'sec': [if (_secSet) 'set', if (_secBal) 'bal', if (_secUse) 'use', if (_secAud) 'aud'],
      };

  void _applyPreset(Map<String, dynamic> p) {
    Account? byCode(dynamic c) => c == null ? null : _accounts.where((a) => a.accountCode == '$c').firstOrNull;
    final sec = ((p['sec'] as List?) ?? const []).map((x) => '$x').toSet();
    setState(() {
      _typeSel = ((p['types'] as List?) ?? _types).map((x) => '$x').toSet();
      _from = byCode(p['from']);
      _to = byCode(p['to']);
      _status = '${p['status'] ?? 'active'}';
      _kind = '${p['kind'] ?? 'all'}';
      _flagSel
        ..clear()
        ..addAll(((p['flags'] as List?) ?? const []).map((x) => '$x'));
      _maxLevel = (p['level'] as num?)?.toInt() ?? 0;
      _groupByType = p['group'] != false;
      _pageBreak = p['pageBreak'] == true;
      _nameMode = '${p['names'] ?? 'both'}';
      _secSet = sec.contains('set');
      _secBal = sec.contains('bal');
      _secUse = sec.contains('use');
      _secAud = sec.contains('aud');
    });
    _generate();
  }

  void _kpiFilter(void Function() change) {
    setState(change);
    _generate();
  }

  Future<void> _pickAccount(bool from) async {
    final e = _isEnglish;
    final picked = await showDialog<Account>(context: context, builder: (_) => _AccountPickDialog(accounts: _tree, level: _level, isEnglish: e));
    if (picked == null) return;
    setState(() => from ? _from = picked : _to = picked);
  }

  // ── PDF ──
  List<(String, double)> _pdfCols(bool e) => [
        (e ? 'Account code' : 'รหัสบัญชี', 1.1),
        (_nameMode == 'both' ? (e ? 'Name (Thai)' : 'ชื่อบัญชี') : (e ? 'Account name' : 'ชื่อบัญชี'), 3.0),
        if (_nameMode == 'both') (e ? 'Name (English)' : 'ชื่ออังกฤษ', 2.7),
        (e ? 'Balance' : 'ยอดดุล', 0.7),
        (e ? 'Curr.' : 'สกุลเงิน', 0.7),
        if (_secSet) (e ? 'Settings' : 'การตั้งค่า', 2.4),
        if (_secBal) (e ? 'Balance ${_fy?.fyCode ?? ''}' : 'ยอดคงเหลือ ${_fy?.fyCode ?? ''}', 1.4),
        if (_secUse) (e ? 'Used in setups' : 'ใช้ในการตั้งค่า', 3.0),
        if (_secAud) (e ? 'Last change' : 'แก้ไขล่าสุด', 1.4),
      ];

  Future<Uint8List> _pdf(PdfPageFormat format) async {
    final e = _isEnglish;
    final title = _title;
    final doc = pw.Document();
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));
    final cols = _pdfCols(e);
    final widths = {for (var i = 0; i < cols.length; i++) i: pw.FlexColumnWidth(cols[i].$2)};
    final balCol = _secBal ? cols.indexWhere((c) => c.$1.startsWith(e ? 'Balance ' : 'ยอดคงเหลือ')) : -1;
    pw.Widget cell(String t, {bool b = false, double left = 0, bool right = false, double size = 10}) => pw.Padding(
          padding: pw.EdgeInsets.fromLTRB(4 + left, 2.5, 4, 2.5),
          child: pw.Text(t, textAlign: right ? pw.TextAlign.right : pw.TextAlign.left, style: pw.TextStyle(fontSize: size, fontWeight: b ? pw.FontWeight.bold : null)),
        );
    final header = pw.Table(columnWidths: widths, children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.grey300, border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey800))),
        children: [for (var i = 0; i < cols.length; i++) cell(cols[i].$1, b: true, right: i == balCol)],
      ),
    ]);
    pw.Widget accRow(Account a) {
      final lv = _level[a.id] ?? 0;
      final h = !a.isNormalAccount;
      final cells = <pw.Widget>[
        cell(a.accountCode, b: h),
        cell(_nameMode == 'both' ? a.accountNameThai : _name(a, e), b: h, left: lv * 9.0),
        if (_nameMode == 'both') cell(a.accountNameEng),
        cell(a.normalBalance == 'DR' ? (e ? 'DR' : 'เดบิต') : (e ? 'CR' : 'เครดิต')),
        cell(a.currencyCode),
        if (_secSet) cell(_settings(a, e).join(' | '), size: 9),
        if (_secBal) cell(_bal(a), right: true, b: h),
        if (_secUse) cell(_usageText(a, e), size: 9),
        if (_secAud) cell(_auditText(a, e), size: 9),
      ];
      return pw.Table(columnWidths: widths, children: [
        pw.TableRow(decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5))), children: cells),
      ]);
    }

    final groups = _groups;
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
      build: (ctx) {
        final out = <pw.Widget>[];
        for (var i = 0; i < groups.length; i++) {
          final (t, list) = groups[i];
          if (i > 0 && _pageBreak && t != null) out.add(pw.NewPage());
          if (t != null) {
            out.add(pw.Container(
              padding: pw.EdgeInsets.only(top: i == 0 ? 2 : 8, bottom: 3),
              decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey700))),
              child: pw.Text('${e ? 'Type' : 'หมวด'}: ${_typeName(t, e)} ($t) · ${list.length} ${e ? 'accounts' : 'บัญชี'}',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11.5)),
            ));
          }
          out.addAll(list.map(accRow));
          if (t != null) {
            final c = _count(list);
            out.add(pw.Container(
              color: PdfColors.grey200,
              padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: pw.Text(
                  e
                      ? 'Total ${_typeName(t, e)}: ${c.total} accounts (header ${c.header} / posting ${c.posting} / control ${c.control})'
                      : 'รวมหมวด${_typeName(t, e)}: ${c.total} บัญชี (หัวบัญชี ${c.header} / ลงรายการได้ ${c.posting} / บัญชีคุม ${c.control})',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
            ));
          }
        }
        return out;
      },
    ));
    return doc.save();
  }

  // ── Excel ──
  List<String> _xlCols(bool e) => [
        e ? 'Type' : 'หมวด',
        e ? 'Level' : 'ระดับ',
        e ? 'Account code' : 'รหัสบัญชี',
        e ? 'Parent code' : 'รหัสแม่',
        e ? 'Name (Thai)' : 'ชื่อบัญชี',
        e ? 'Name (English)' : 'ชื่ออังกฤษ',
        e ? 'Kind' : 'ชนิด',
        e ? 'Balance' : 'ยอดดุล',
        e ? 'Currency' : 'สกุลเงิน',
        e ? 'Status' : 'สถานะ',
        if (_secSet) e ? 'Settings' : 'การตั้งค่า',
        if (_secBal) '${e ? 'Balance' : 'ยอดคงเหลือ'} ${_fy?.fyCode ?? ''}',
        if (_secUse) e ? 'Used in setups' : 'ใช้ในการตั้งค่า',
        if (_secAud) e ? 'Created by' : 'สร้างโดย',
        if (_secAud) e ? 'Last change' : 'แก้ไขล่าสุด',
      ];

  List<Object> _xlRow(Account a, bool e) => [
        a.accountType,
        (_level[a.id] ?? 0) + 1,
        a.accountCode,
        _byId[a.parentId]?.accountCode ?? '',
        a.accountNameThai,
        a.accountNameEng,
        _kindLabel(a, e),
        a.normalBalance,
        a.currencyCode,
        a.isActive ? (e ? 'Active' : 'ใช้งาน') : (e ? 'Inactive' : 'หยุดใช้'),
        if (_secSet) _settings(a, e).where((s) => s != (e ? 'Header' : 'หัวบัญชี') && s != (e ? 'Control' : 'บัญชีคุม')).join(' | '),
        if (_secBal) _net?[a.id] ?? 0.0,
        if (_secUse) _usageText(a, e),
        if (_secAud) a.createdBy ?? '',
        if (_secAud) _auditText(a, e),
      ];

  Future<void> _excel() async {
    final e = _isEnglish;
    try {
      final ex = Excel.createExcel();
      ex.rename('Sheet1', 'ChartOfAccounts');
      final s = ex['ChartOfAccounts'];
      final cols = _xlCols(e);
      var r = reportExcelHeader(s,
          isEnglish: e,
          company: _company?.displayName(e) ?? '',
          title: _title,
          condition: _condition(e),
          userName: _userName,
          columns: cols,
          widths: [11, 7, 13, 11, 40, 40, 13, 8, 9, 10, if (_secSet) 34, if (_secBal) 16, if (_secUse) 50, if (_secAud) 14, if (_secAud) 22]);
      for (final a in _rows) {
        final v = _xlRow(a, e);
        for (var c = 0; c < v.length; c++) {
          final x = v[c];
          s.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r)).value =
              x is int ? IntCellValue(x) : (x is double ? DoubleCellValue(x) : TextCellValue('$x'));
        }
        r++;
      }
      final bytes = ex.encode();
      if (bytes == null) return;
      await downloadFile(reportExcelFreeze(bytes, 5), reportFileName('ผังบัญชี', 'ChartOfAccounts', e));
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
    _title = e && menu != null && menu.menuNameEn.isNotEmpty ? menu.menuNameEn : (menu?.menuName ?? (e ? 'Chart of Accounts' : 'รายงานผังบัญชี'));
    final th = ScreenTheme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: th.bar,
        foregroundColor: Colors.white,
        actions: [IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Reload chart of accounts' : 'โหลดผังบัญชีใหม่', onPressed: _loading ? null : _load), const SizedBox(width: 4)],
      ),
      body: _loading && _accounts.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
              : ReportShell(
                  title: e ? 'Chart of accounts' : 'ผังบัญชี',
                  condition: _generated ? _condition(e) : '',
                  generating: _generating,
                  onGenerate: _generate,
                  actions: [
                    if (canPrint) ReportBarButton('PDF', Icons.picture_as_pdf_outlined, _generated ? () => setState(() => _tab = 1) : null),
                    if (canExport) ReportBarButton('Excel', Icons.grid_on_outlined, _generated && _rows.isNotEmpty ? _excel : null),
                  ],
                  filters: _filters(e),
                  body: !_generated
                      ? Center(child: Text(e ? 'Choose conditions and press Generate' : 'เลือกเงื่อนไขแล้วกด "ประมวลผล"', style: const TextStyle(color: ImKit.ink2)))
                      : _result(e, canPrint, canExport),
                ),
    );
  }

  List<Widget> _filters(bool e) {
    final depth = _maxDepth;
    Widget rangeBtn(String label, Account? a, bool from) => InkWell(
          onTap: () => _pickAccount(from),
          child: InputDecorator(
            decoration: InputDecoration(
              isDense: true,
              border: const OutlineInputBorder(),
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              suffixIcon: a == null
                  ? const Icon(Icons.search, size: 16)
                  : InkWell(onTap: () => setState(() => from ? _from = null : _to = null), child: const Icon(Icons.close, size: 16)),
              suffixIconConstraints: const BoxConstraints(minWidth: 26, minHeight: 20),
            ),
            child: Text(a?.accountCode ?? label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: a == null ? ImKit.ink3 : null)),
          ),
        );
    int flagCount(String f) => _accounts.where((a) => switch (f) {
          'control' => a.isControlAccount,
          'branch' => a.branchRequired,
          'dimreq' => a.dimRules.any((r) => r.isRequired),
          'unused' => a.isNormalAccount && !a.hasTransactions,
          _ => false,
        }).length;
    return [
      ReportFilterCard(no: 1, title: e ? 'Data range' : 'ช่วงข้อมูล', color: ImKit.gDoc, children: [
        ReportLabel(e ? 'Account type' : 'หมวดบัญชี'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (final t in _types)
            ReportChip(_typeName(t, e), _typeSel.contains(t), () => setState(() => _typeSel.contains(t) ? (_typeSel.length > 1 ? _typeSel.remove(t) : null) : _typeSel.add(t))),
        ]),
        ReportLabel(e ? 'Account code' : 'รหัสบัญชี'),
        Row(children: [Expanded(child: rangeBtn(e ? 'From' : 'ตั้งแต่', _from, true)), const SizedBox(width: 6), Expanded(child: rangeBtn(e ? 'To' : 'ถึง', _to, false))]),
        ReportLabel(e ? 'Status' : 'สถานะ'),
        ReportSeg<String>(
            options: [('active', e ? 'Active' : 'ใช้งาน'), ('inactive', e ? 'Inactive' : 'หยุดใช้'), ('all', e ? 'All' : 'ทั้งหมด')], value: _status, onChanged: (v) => setState(() => _status = v)),
        ReportLabel(e ? 'Kind' : 'ชนิดบัญชี'),
        ReportSeg<String>(
            options: [('all', e ? 'All' : 'ทั้งหมด'), ('header', e ? 'Header' : 'หัวบัญชี'), ('posting', e ? 'Posting' : 'ลงรายการได้')], value: _kind, onChanged: (v) => setState(() => _kind = v)),
        ReportLabel(e ? 'Only accounts that are' : 'เฉพาะบัญชีที่'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (final f in _flags)
            ReportChip(f == 'nosetup' ? _flagLabel(f, e) : '${_flagLabel(f, e)} ${flagCount(f)}', _flagSel.contains(f), () => setState(() => _flagSel.contains(f) ? _flagSel.remove(f) : _flagSel.add(f))),
        ]),
      ]),
      ReportFilterCard(no: 2, title: e ? 'Layout' : 'รูปแบบ', color: ImKit.gParty, children: [
        ReportLabel(e ? 'Show down to level' : 'แสดงถึงระดับ'),
        ReportSeg<int>(options: [for (var i = 1; i < depth; i++) (i, '$i'), (0, e ? 'All ($depth)' : 'ทุกระดับ ($depth)')], value: _maxLevel, onChanged: (v) => setState(() => _maxLevel = v)),
        ReportCheck(e ? 'Group by account type' : 'จัดกลุ่มตามหมวดบัญชี', _groupByType, (v) => setState(() => _groupByType = v)),
        ReportCheck(e ? 'New page for each type (PDF)' : 'ขึ้นหน้าใหม่ทุกหมวด (PDF)', _pageBreak, (v) => setState(() => _pageBreak = v)),
        ReportLabel(e ? 'Account name' : 'ชื่อบัญชี'),
        ReportSeg<String>(options: [('both', e ? 'Thai + English' : 'ไทย + อังกฤษ'), ('screen', e ? 'Screen language' : 'ตามภาษาหน้าจอ')], value: _nameMode, onChanged: (v) => setState(() => _nameMode = v)),
      ]),
      ReportFilterCard(no: 3, title: e ? 'More information' : 'ข้อมูลเพิ่มเติม', color: ImKit.gFin, children: [
        ReportCheck(e ? 'Settings' : 'การตั้งค่า', _secSet, (v) => setState(() => _secSet = v), hint: e ? 'control · branch · dimensions' : 'คุม · สาขา · มิติ'),
        ReportCheck(e ? 'Balance' : 'ยอดคงเหลือ', _secBal, (v) => setState(() => _secBal = v), hint: _fy == null ? null : (e ? 'FY ${_fy!.fyCode}' : 'ปีบัญชี ${_fy!.fyCode}')),
        if (_secBal && _years.length > 1)
          ReportSeg<int>(options: [for (final y in _years) (y.id, y.fyCode)], value: _fyId ?? _years.last.id, onChanged: (v) => setState(() => _fyId = v)),
        ReportCheck(e ? 'Used in setups' : 'ใช้ในการตั้งค่า', _secUse, (v) => setState(() => _secUse = v), hint: 'AR/AP/IM/CM/MO…'),
        ReportCheck(e ? 'Created / last changed' : 'สร้าง / แก้ไขล่าสุด', _secAud, (v) => setState(() => _secAud = v)),
      ]),
      ReportFilterCard(no: 4, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
        ReportPresetBar(reportKey: 'gl_coa', current: _presetNow, onApply: _applyPreset),
      ]),
    ];
  }

  Widget _result(bool e, bool canPrint, bool canExport) {
    final c = _count(_rows);
    final total = _accounts.length;
    final inactive = _accounts.where((a) => !a.isActive).length;
    final dimReq = _rows.where((a) => a.dimRules.any((r) => r.isRequired)).length;
    final branch = _rows.where((a) => a.branchRequired).length;
    final unused = _rows.where((a) => a.isNormalAccount && !a.hasTransactions).length;
    final ctlByType = <String, int>{};
    for (final a in _rows.where((a) => a.isControlAccount)) {
      ctlByType[a.accountType] = (ctlByType[a.accountType] ?? 0) + 1;
    }
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow([
          ImKpi(e ? 'Accounts shown' : 'บัญชีที่แสดง', '${c.total}', e ? 'of $total · inactive $inactive' : 'จาก $total บัญชี · หยุดใช้ $inactive',
              onTap: () => _kpiFilter(() {
                    _flagSel.clear();
                    _kind = 'all';
                  })),
          ImKpi(e ? 'Header / posting' : 'หัวบัญชี / ลงรายการได้', '${c.header} / ${c.posting}', e ? 'up to $_maxDepth levels' : 'ลึกสุด $_maxDepth ระดับ',
              onTap: () => _kpiFilter(() => _kind = _kind == 'header' ? 'posting' : 'header')),
          ImKpi(e ? 'Control accounts' : 'บัญชีคุม', '${c.control}', ctlByType.entries.map((x) => '${_typeName(x.key, e)} ${x.value}').join(' · '),
              onTap: () => _kpiFilter(() => _flagSel.add('control'))),
          ImKpi(e ? 'Required dimensions' : 'มีมิติบังคับ', '$dimReq', e ? 'branch required $branch' : 'ต้องระบุสาขา $branch', onTap: () => _kpiFilter(() => _flagSel.add('dimreq'))),
          ImKpi(e ? 'Never posted' : 'ไม่เคยมีรายการ', '$unused', e ? 'posting accounts not used yet' : 'ลงรายการได้แต่ยังไม่ถูกใช้', warn: unused > 0, onTap: () => _kpiFilter(() => _flagSel.add('unused'))),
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
            child: _rows.isEmpty
                ? Center(child: Text(e ? 'No accounts match the conditions' : 'ไม่พบบัญชีตามเงื่อนไข', style: const TextStyle(color: ImKit.ink2)))
                : switch ((_tab, canPrint)) {
                    (0, _) => _table(e),
                    (1, true) => ZoomablePdfPreview(
                        documentVersion: _pdfKey,
                        build: _pdf,
                        initialPageFormat: PdfPageFormat.a4.landscape,
                        canChangeOrientation: false,
                        canDebug: false,
                        allowPrinting: canPrint,
                        allowSharing: canPrint,
                        pdfFileName: reportFileName('ผังบัญชี', 'ChartOfAccounts', e, ext: 'pdf'),
                      ),
                    _ => _excelPreview(e),
                  },
          ),
        ),
      ]),
    );
  }

  // ตารางบนจอ: หัวหมวดย่อ/ขยายได้ · กดบัญชีเพื่อเปิดหน้าผังบัญชี
  Widget _table(bool e) {
    final th = ScreenTheme.of(context);
    final cols = <(String, double, bool)>[
      (e ? 'Account code' : 'รหัสบัญชี', 110, false),
      (_nameMode == 'both' ? (e ? 'Name (Thai)' : 'ชื่อบัญชี') : (e ? 'Account name' : 'ชื่อบัญชี'), 300, false),
      if (_nameMode == 'both') (e ? 'Name (English)' : 'ชื่ออังกฤษ', 240, false),
      (e ? 'Balance side' : 'ยอดดุล', 70, false),
      (e ? 'Curr.' : 'สกุลเงิน', 64, false),
      if (_secSet) (e ? 'Settings' : 'การตั้งค่า', 260, false),
      if (_secBal) ('${e ? 'Balance' : 'ยอดคงเหลือ'} ${_fy?.fyCode ?? ''}', 130, true),
      if (_secUse) (e ? 'Used in setups' : 'ใช้ในการตั้งค่า', 320, false),
      if (_secAud) (e ? 'Last change' : 'แก้ไขล่าสุด', 150, false),
    ];
    final width = cols.fold<double>(0, (s, c) => s + c.$2) + 28;
    final items = <Object>[]; // String = หัวหมวด, Account = แถว
    for (final (t, list) in _groups) {
      if (t != null) items.add(t);
      if (t == null || !_collapsed.contains(t)) items.addAll(list);
    }
    Widget cellBox(int i, Widget child) => SizedBox(width: cols[i].$2, child: Align(alignment: cols[i].$3 ? Alignment.centerRight : Alignment.centerLeft, child: child));
    Widget txt(String s, {bool b = false, Color? color}) =>
        Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null, color: color));
    Widget chip(String s, Color bg, Color fg) => Padding(padding: const EdgeInsets.only(right: 3), child: ImKit.chip(s, bg, fg));
    Widget content(ScrollController v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        color: const Color(0xFFF6F8FA),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(children: [
          for (var i = 0; i < cols.length; i++)
            cellBox(i, Text(cols[i].$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
        ]),
      ),
      const Divider(height: 1, color: Color(0xFFDDE3EA)),
      Expanded(
        child: ListView.builder(
          controller: v,
          itemCount: items.length + 1,
          itemBuilder: (_, i) {
            if (i == items.length) {
              return Container(
                color: const Color(0xFFF6F8FA),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                child: Text(_summary(e), style: TextStyle(fontWeight: FontWeight.w700, color: th.ink, fontSize: 12.5)),
              );
            }
            final it = items[i];
            if (it is String) {
              final list = _groups.firstWhere((g) => g.$1 == it).$2;
              final c = _count(list);
              final col = _collapsed.contains(it);
              return InkWell(
                onTap: () => setState(() => col ? _collapsed.remove(it) : _collapsed.add(it)),
                child: Container(
                  color: const Color(0xFFF3F5F6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Row(children: [
                    Icon(col ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink2),
                    const SizedBox(width: 4),
                    Text('${_typeName(it, e)} ($it)', style: TextStyle(fontWeight: FontWeight.w600, color: th.ink, fontSize: 13)),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                          e
                              ? '${c.total} accounts · header ${c.header} · posting ${c.posting} · control ${c.control}'
                              : '${c.total} บัญชี · หัว ${c.header} · ลงรายการได้ ${c.posting} · คุม ${c.control}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
                    ),
                  ]),
                ),
              );
            }
            final a = it as Account;
            final lv = _level[a.id] ?? 0;
            final h = !a.isNormalAccount;
            final (icBg, icFg, icTx) = h ? (ImKit.blueSoft, ImKit.blue, 'H') : (a.isControlAccount ? (ImKit.purSoft, ImKit.pur, 'K') : (ImKit.okSoft, ImKit.ok, 'P'));
            final cells = <Widget>[
              txt(a.accountCode, b: true, color: a.isActive ? th.ink : ImKit.ink3),
              Padding(
                padding: EdgeInsets.only(left: lv * 16.0),
                child: Row(children: [
                  Container(
                    width: 18,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: icBg, borderRadius: BorderRadius.circular(5)),
                    child: Text(icTx, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: icFg)),
                  ),
                  const SizedBox(width: 6),
                  Flexible(child: txt(_nameMode == 'both' ? a.accountNameThai : _name(a, e), b: h, color: a.isActive ? null : ImKit.ink3)),
                ]),
              ),
              if (_nameMode == 'both') txt(a.accountNameEng, color: ImKit.ink2),
              txt(a.normalBalance == 'DR' ? (e ? 'DR' : 'เดบิต') : (e ? 'CR' : 'เครดิต')),
              txt(a.currencyCode),
              if (_secSet)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    if (!a.isActive) chip(e ? 'Inactive' : 'หยุดใช้', ImKit.ro, ImKit.ink2),
                    if (h) chip(e ? 'Header' : 'หัวบัญชี', ImKit.ro, ImKit.ink2),
                    if (a.isControlAccount) chip(e ? 'Control' : 'บัญชีคุม', ImKit.purSoft, ImKit.pur),
                    if (a.branchRequired) chip(e ? 'Branch' : 'ระบุสาขา', ImKit.blueSoft, ImKit.blue),
                    for (final r in a.dimRules)
                      r.isRequired
                          ? chip('${e ? 'Required' : 'มิติบังคับ'}: ${_dimName(r.typeCode, e)}', ImKit.redSoft, ImKit.red)
                          : chip('${e ? 'Dim' : 'มิติ'}: ${_dimName(r.typeCode, e)}', ImKit.ro, ImKit.gMore),
                  ]),
                ),
              if (_secBal) txt(_bal(a), b: h, color: (_net?[a.id] ?? 0) < 0 ? ImKit.red : null),
              if (_secUse) Tooltip(message: _usageText(a, e).replaceAll('; ', '\n'), child: txt(_usageText(a, e), color: ImKit.ink2)),
              if (_secAud) txt(_auditText(a, e), color: ImKit.ink2),
            ];
            return InkWell(
              onTap: () => ImKit.openMenu(context, 'AccountScreen', 'ผังบัญชี', 'Chart of accounts', e),
              child: Container(
                constraints: const BoxConstraints(minHeight: 34),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                child: Row(children: [for (var k = 0; k < cells.length; k++) cellBox(k, cells[k])]),
              ),
            );
          },
        ),
      ),
    ]);
    // แถบเลื่อนแนวนอนติดขอบล่าง แนวตั้งติดขอบขวา ของกรอบตาราง
    return ReportScroll2D(minWidth: width, builder: content);
  }

  // ตัวอย่าง Excel (30 แถวแรก) + ปุ่มดาวน์โหลด
  Widget _excelPreview(bool e) {
    final cols = _xlCols(e);
    final rows = _rows.take(30).map((a) => _xlRow(a, e)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(children: [
          Expanded(
            child: Text(
                e
                    ? '${reportFileName('ผังบัญชี', 'ChartOfAccounts', e)} · ${_rows.length} rows · header 3 lines + frozen column header · level and parent code for filtering'
                    : '${reportFileName('ผังบัญชี', 'ChartOfAccounts', e)} · ${_rows.length} แถว · หัว 3 บรรทัด + ตรึงแถวหัวตาราง · มีระดับและรหัสแม่ไว้กรองต่อ',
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
                            child: Text(v is double ? _money.format(v) : '$v', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                      ),
                  ]),
              ],
            ),
          ),
        ),
      ),
      if (_rows.length > 30)
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(e ? 'Showing the first 30 of ${_rows.length} rows — the file has them all' : 'แสดง 30 แถวแรกจาก ${_rows.length} แถว — ในไฟล์มีครบทุกแถว',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ),
    ]);
  }
}

/// ค้นหาบัญชีสำหรับช่วงรหัส (ทุกบัญชีรวมหัวบัญชี — เป็นช่วงของรายงาน ไม่ใช่การลงรายการ)
class _AccountPickDialog extends StatefulWidget {
  final List<Account> accounts;
  final Map<int, int> level;
  final bool isEnglish;
  const _AccountPickDialog({required this.accounts, required this.level, required this.isEnglish});

  @override
  State<_AccountPickDialog> createState() => _AccountPickDialogState();
}

class _AccountPickDialogState extends State<_AccountPickDialog> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final q = _q.trim().toLowerCase();
    final rows = widget.accounts
        .where((a) => q.isEmpty || a.accountCode.toLowerCase().contains(q) || a.accountNameThai.toLowerCase().contains(q) || a.accountNameEng.toLowerCase().contains(q))
        .toList();
    return AlertDialog(
      title: Text(e ? 'Select account' : 'เลือกบัญชี'),
      content: SizedBox(
        width: 520,
        height: 480,
        child: Column(children: [
          TextField(
            autofocus: true,
            onChanged: (v) => setState(() => _q = v),
            decoration: InputDecoration(hintText: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่อ', prefixIcon: const Icon(Icons.search, size: 18), isDense: true, border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: rows.length,
              itemBuilder: (_, i) {
                final a = rows[i];
                return InkWell(
                  onTap: () => Navigator.pop(context, a),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(8 + (q.isEmpty ? (widget.level[a.id] ?? 0) * 14.0 : 0), 7, 8, 7),
                    child: Row(children: [
                      SizedBox(width: 90, child: Text(a.accountCode, style: TextStyle(fontWeight: FontWeight.w600, color: ScreenTheme.of(context).ink))),
                      Expanded(
                          child: Text(e && a.accountNameEng.isNotEmpty ? a.accountNameEng : a.accountNameThai,
                              overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: a.isNormalAccount ? null : FontWeight.w600))),
                    ]),
                  ),
                );
              },
            ),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(e ? 'Cancel' : 'ยกเลิก'))],
    );
  }
}
