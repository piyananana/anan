import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../utils/sa_menu_scope.dart';
import '../utils/sa_menu_theme.dart';
import '../../im/widgets/im_master_kit.dart';
import 'package:excel/excel.dart' hide Border;
import '../../utils/file_download.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../widgets/zoomable_pdf_preview.dart';

import '../models/sa_company.dart';
import '../services/sa_auth_service.dart';
import '../services/sa_company_service.dart';
import '../services/sa_user_audit_log_service.dart';
import '../services/sa_language_provider.dart';
import '../../utils/dot_matrix_pdf.dart';

class SaUserAuditLogScreen extends StatefulWidget {
  const SaUserAuditLogScreen({super.key});

  @override
  State<SaUserAuditLogScreen> createState() => _SaUserAuditLogScreenState();
}

class _SaUserAuditLogScreenState extends State<SaUserAuditLogScreen> {
  final _service        = SaUserAuditLogService();
  final _auth           = AuthService();
  final _companyService = CompanyService();

  // Filter
  DateTime? _dateFrom;
  DateTime? _dateTo;
  int?      _selectedUserId;
  String    _logoutType = 'all';
  String    _sortBy     = 'login_desc';

  // Data
  List<AuditLogRow>             _rows     = [];
  List<Map<String, dynamic>>    _userList = [];
  int _total = 0;
  int _page  = 1;
  static const int _limit = 50;

  Company?              _company;
  Map<String, String>?  _headers;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _headers = await _auth.getAuthHeader();
    try {
      final results = await Future.wait([
        _companyService.fetchCompany(),
        _service.fetchUsers(),
      ]);
      if (mounted) {
        setState(() {
          _company  = results[0] as Company;
          _userList = results[1] as List<Map<String, dynamic>>;
        });
      }
    } catch (_) {}
    _loadStats();
    _setRange('30d');
  }

  Future<void> _load({bool resetPage = false}) async {
    if (resetPage) _page = 1;
    if (mounted) setState(() => _loading = true);
    try {
      final result = await _service.fetchRows(
        userId:     _selectedUserId,
        dateFrom:   _dateFrom != null ? DateFormat('yyyy-MM-dd').format(_dateFrom!) : null,
        dateTo:     _dateTo   != null ? DateFormat('yyyy-MM-dd').format(_dateTo!)   : null,
        logoutType: _logoutType,
        sortBy:     _sortBy,
        page:       _page,
        limit:      _limit,
      );
      if (mounted) {
        setState(() {
          _rows  = result.rows;
          _total = result.total;
        });
      }
    } catch (e) {
      if (mounted) {
        final isEnglish = Provider.of<LanguageProvider>(context, listen: false).isEnglish;
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(isEnglish ? 'Error: $e' : 'เกิดข้อผิดพลาด: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ─── Helpers ─────────────────────────────────────────────────────────────

  String _fmtDuration(int? seconds) {
    if (seconds == null) return '-';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Color _statusColor(AuditLogRow row) {
    if (row.isActive) return Colors.green[700]!;
    switch (row.logoutType) {
      case 'normal':  return Colors.blue[700]!;
      case 'timeout': return Colors.orange[700]!;
      case 'forced':  return Colors.red[700]!;
      default:        return Colors.grey[600]!;
    }
  }

  String _statusLabel(AuditLogRow row, bool isEnglish) {
    if (row.isActive) return isEnglish ? 'Active' : 'ยังอยู่';
    switch (row.logoutType) {
      case 'normal':  return isEnglish ? 'Normal' : 'ปกติ';
      case 'timeout': return 'Timeout';
      case 'forced':  return 'Kicked';
      default:        return row.logoutType ?? '-';
    }
  }

  // ─── PDF ─────────────────────────────────────────────────────────────────

  Future<Uint8List> _generatePdf(PdfPageFormat format, bool isEnglish) async {
    final doc          = pw.Document();
    final fontData     = await rootBundle.load('assets/fonts/THSarabun.ttf');
    final fontBoldData = await rootBundle.load('assets/fonts/THSarabun Bold.ttf');
    final font         = pw.Font.ttf(fontData);
    final fontBold     = pw.Font.ttf(fontBoldData);

    final companyName = isEnglish
        ? (_company?.englishName?.isNotEmpty == true
            ? _company!.englishName!
            : _company?.thaiName ?? '(Company name not specified)')
        : (_company?.thaiName ?? '(ไม่ระบุชื่อบริษัท)');
    final userName     = _headers?['UserName'] ?? '';
    final printDateStr = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

    String dateRangeLine;
    if (_dateFrom != null && _dateTo != null) {
      dateRangeLine = isEnglish
          ? 'Date: ${DateFormat('dd/MM/yyyy').format(_dateFrom!)} to ${DateFormat('dd/MM/yyyy').format(_dateTo!)}'
          : 'วันที่ ${DateFormat('dd/MM/yyyy').format(_dateFrom!)} ถึง ${DateFormat('dd/MM/yyyy').format(_dateTo!)}';
    } else if (_dateFrom != null) {
      dateRangeLine = isEnglish
          ? 'From: ${DateFormat('dd/MM/yyyy').format(_dateFrom!)}'
          : 'ตั้งแต่วันที่ ${DateFormat('dd/MM/yyyy').format(_dateFrom!)}';
    } else if (_dateTo != null) {
      dateRangeLine = isEnglish
          ? 'To: ${DateFormat('dd/MM/yyyy').format(_dateTo!)}'
          : 'ถึงวันที่ ${DateFormat('dd/MM/yyyy').format(_dateTo!)}';
    } else {
      dateRangeLine = isEnglish ? 'All dates' : 'ทุกวัน';
    }

    final allUsersLabel = isEnglish ? 'All Users' : 'ทุกคน';
    final userLabel = _selectedUserId == null
        ? allUsersLabel
        : (_userList.firstWhere(
                (u) => u['id'] == _selectedUserId,
                orElse: () => {})['user_name'] as String? ?? allUsersLabel);

    final logoutLabels = isEnglish
        ? {'all': 'All', 'active': 'Active', 'normal': 'Normal', 'timeout': 'Timeout', 'forced': 'Kicked'}
        : {'all': 'ทั้งหมด', 'active': 'ยังอยู่', 'normal': 'ปกติ', 'timeout': 'Timeout', 'forced': 'Kicked'};
    final sortLabels = isEnglish
        ? {
            'login_desc':    'Login: Newest first',
            'login_asc':     'Login: Oldest first',
            'duration_desc': 'Duration: High > Low',
            'duration_asc':  'Duration: Low > High',
          }
        : {
            'login_desc':    'Login ล่าสุด > เก่าสุด',
            'login_asc':     'Login เก่าสุด > ล่าสุด',
            'duration_desc': 'Duration มาก > น้อย',
            'duration_asc':  'Duration น้อย > มาก',
          };
    final userLbl   = isEnglish ? 'User' : 'ผู้ใช้';
    final statusLbl = isEnglish ? 'Status' : 'สถานะ';
    final sortLbl   = isEnglish ? 'Sort' : 'เรียงโดย';
    final conditionLine =
        '$userLbl: $userLabel   $statusLbl: ${logoutLabels[_logoutType] ?? _logoutType}'
        '   $sortLbl: ${sortLabels[_sortBy] ?? _sortBy}';

    // Fetch all matching rows for PDF
    List<AuditLogRow> pdfRows = _rows;
    if (_total > _limit) {
      try {
        final result = await _service.fetchRows(
          userId:     _selectedUserId,
          dateFrom:   _dateFrom != null ? DateFormat('yyyy-MM-dd').format(_dateFrom!) : null,
          dateTo:     _dateTo   != null ? DateFormat('yyyy-MM-dd').format(_dateTo!)   : null,
          logoutType: _logoutType,
          sortBy:     _sortBy,
          page:       1,
          limit:      _total,
        );
        pdfRows = result.rows;
      } catch (_) {}
    }

    const fs10 = pw.TextStyle(fontSize: 10);
    const fs12 = pw.TextStyle(fontSize: 12);

    doc.addPage(pw.MultiPage(
      pageFormat: dotMatrixPage(PdfPageFormat.a4.landscape),
      theme:      pw.ThemeData.withFont(base: font, bold: fontBold),
      margin:     const pw.EdgeInsets.all(20),
      header: (ctx) => pw.Column(children: [
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Expanded(flex: 3, child: pw.Text(companyName, style: fs12)),
          pw.Expanded(
              flex: 7,
              child: pw.Text(
                  isEnglish ? 'Audit Log Report' : 'รายงานตรวจสอบการเข้าใช้งาน',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))),
          pw.Expanded(
              flex: 3,
              child: pw.Text(
                  isEnglish
                      ? 'Page ${ctx.pageNumber}/${ctx.pagesCount}'
                      : 'หน้า ${ctx.pageNumber}/${ctx.pagesCount}',
                  textAlign: pw.TextAlign.right, style: fs12)),
        ]),
        pw.SizedBox(height: 4),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Expanded(flex: 3, child: pw.Text('')),
          pw.Expanded(flex: 7,
              child: pw.Text(dateRangeLine,
                  textAlign: pw.TextAlign.center, style: fs12)),
          pw.Expanded(flex: 3,
              child: pw.Text(
                  isEnglish ? 'Printed by $userName' : 'พิมพ์โดย $userName',
                  textAlign: pw.TextAlign.right, style: fs12)),
        ]),
        pw.SizedBox(height: 4),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Expanded(flex: 10,
              child: pw.Text(conditionLine,
                  textAlign: pw.TextAlign.left, style: fs10)),
          pw.Expanded(flex: 3,
              child: pw.Text(
                  isEnglish ? 'Printed at $printDateStr' : 'พิมพ์เมื่อ $printDateStr',
                  textAlign: pw.TextAlign.right, style: fs12)),
        ]),
        pw.SizedBox(height: 4),
        pw.Divider(thickness: 0.5),
      ]),
      build: (ctx) {
        final hStyle = pw.TextStyle(font: fontBold, fontSize: 9);
        final cStyle = pw.TextStyle(font: font,     fontSize: 9);
        const edg    = pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2);

        pw.Widget hCell(String t, {pw.TextAlign a = pw.TextAlign.center}) =>
            pw.Container(
                padding: edg,
                decoration: const pw.BoxDecoration(color: PdfColors.blueGrey100),
                child: pw.Text(t, style: hStyle, textAlign: a));

        pw.Widget dCell(String t, {pw.TextAlign a = pw.TextAlign.left}) =>
            pw.Container(padding: edg,
                child: pw.Text(t, style: cStyle, textAlign: a));

        final colW = <int, pw.TableColumnWidth>{
          0: const pw.FixedColumnWidth(22),  // #
          1: const pw.FlexColumnWidth(13),   // login at
          2: const pw.FlexColumnWidth(8),    // username
          3: const pw.FlexColumnWidth(13),   // full name
          4: const pw.FlexColumnWidth(10),   // hostname
          5: const pw.FlexColumnWidth(10),   // ip
          6: const pw.FlexColumnWidth(13),   // logout at
          7: const pw.FlexColumnWidth(7),    // status
          8: const pw.FlexColumnWidth(8),    // duration
        };

        return [
          pw.Table(
            columnWidths: colW,
            border: pw.TableBorder.all(width: 0.3, color: PdfColors.grey400),
            children: [
              pw.TableRow(children: [
                hCell('#'),
                hCell(isEnglish ? 'Login Date/Time'   : 'วันที่-เวลา Login',  a: pw.TextAlign.left),
                hCell(isEnglish ? 'Username'          : 'รหัสผู้ใช้',         a: pw.TextAlign.left),
                hCell(isEnglish ? 'Full Name'         : 'ชื่อผู้ใช้',         a: pw.TextAlign.left),
                hCell(isEnglish ? 'Hostname'          : 'ชื่อเครื่อง',        a: pw.TextAlign.left),
                hCell('IP Address',                                             a: pw.TextAlign.left),
                hCell(isEnglish ? 'Logout Date/Time'  : 'วันที่-เวลา Logout', a: pw.TextAlign.left),
                hCell(isEnglish ? 'Status'            : 'สถานะ'),
                hCell(isEnglish ? 'Duration'          : 'ระยะเวลา',           a: pw.TextAlign.right),
              ]),
              ...pdfRows.asMap().entries.map((entry) {
                final i = entry.key;
                final r = entry.value;
                final statusStr = r.isActive
                    ? (isEnglish ? 'Active'  : 'ยังอยู่')
                    : r.logoutType == 'normal'
                        ? (isEnglish ? 'Normal'  : 'ปกติ')
                        : r.logoutType == 'timeout'
                            ? 'Timeout'
                            : r.logoutType == 'forced'
                                ? 'Kicked'
                                : r.logoutType ?? '-';
                return pw.TableRow(
                  decoration: i.isOdd
                      ? const pw.BoxDecoration(color: PdfColors.grey100)
                      : null,
                  children: [
                    dCell('${i + 1}',                   a: pw.TextAlign.center),
                    dCell(r.loginAtStr),
                    dCell(r.username),
                    dCell(r.fullName),
                    dCell(r.hostname   ?? '-'),
                    dCell(r.ipAddress  ?? '-'),
                    dCell(r.logoutAtStr ?? '-'),
                    dCell(statusStr,                    a: pw.TextAlign.center),
                    dCell(_fmtDuration(r.durationSecondsDisplay), a: pw.TextAlign.right),
                  ],
                );
              }),
            ],
          ),
        ];
      },
    ));

    return doc.save();
  }

  void _showPdfPreview(bool isEnglish) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: const Color(0xFF37474F),
            foregroundColor: Colors.white,
            title: Text(isEnglish ? 'Audit Log Report' : 'รายงานตรวจสอบการเข้าใช้งาน'),
            leading: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(ctx),
            ),
          ),
          body: ZoomablePdfPreview(
            documentVersion: 0,
            build:                (format) => _generatePdf(format, isEnglish),
            initialPageFormat:    PdfPageFormat.a4.landscape,
            canChangeOrientation: false,
            canDebug:             false,
          ),
        ),
      ),
    );
  }

  // ─── Build (แบบ B ของ IM, user 2026-11-29) ───────────────────────────────────
  // ตัวเลขสรุปด้านบน + ตัวกรองเป็นชิป + ตาราง + PDF (เดิม) / Excel + กดชื่อผู้ใช้เปิดหน้าผู้ใช้

  Map<String, dynamic> _stats = {};
  String _range = '30d'; // today / 30d / all / custom

  Future<void> _loadStats() async {
    try {
      final s = await _service.fetchStats();
      if (mounted) setState(() => _stats = s);
    } catch (_) {}
  }

  void _setRange(String r) {
    final now = DateTime.now();
    setState(() {
      _range = r;
      if (r == 'today') {
        _dateFrom = DateTime(now.year, now.month, now.day);
        _dateTo = _dateFrom;
      } else if (r == '30d') {
        _dateFrom = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 29));
        _dateTo = null;
      } else if (r == 'all') {
        _dateFrom = null;
        _dateTo = null;
      }
    });
    _load(resetPage: true);
  }

  void _setStatus(String s) {
    setState(() => _logoutType = _logoutType == s ? 'all' : s);
    _load(resetPage: true);
  }

  Future<void> _exportExcel(bool isEnglish) async {
    try {
      // ดึงทุกแถวตามตัวกรอง (ไม่แบ่งหน้า)
      final all = await _service.fetchRows(
        userId: _selectedUserId,
        dateFrom: _dateFrom != null ? DateFormat('yyyy-MM-dd').format(_dateFrom!) : null,
        dateTo: _dateTo != null ? DateFormat('yyyy-MM-dd').format(_dateTo!) : null,
        logoutType: _logoutType,
        sortBy: _sortBy,
        page: 1,
        limit: 10000,
      );
      final ex = Excel.createExcel();
      ex.rename('Sheet1', 'Audit');
      final s = ex['Audit'];
      final hdrBg = ExcelColor.fromHexString('#D9E2EC');
      void cell(int r, int c, Object? v, {bool bold = false, ExcelColor? bg}) {
        final x = s.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r));
        x.value = v is int ? IntCellValue(v) : TextCellValue(v?.toString() ?? '');
        x.cellStyle = CellStyle(bold: bold, backgroundColorHex: bg ?? ExcelColor.none);
      }

      final ts = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
      cell(0, 0, _company?.displayName(isEnglish) ?? '', bold: true);
      cell(1, 0, isEnglish ? 'User Login Audit' : 'รายงานตรวจสอบการเข้าใช้งาน', bold: true);
      cell(2, 0, '${isEnglish ? 'Printed by' : 'พิมพ์โดย'} ${_headers?['UserName'] ?? ''}  |  ${isEnglish ? 'Printed' : 'พิมพ์เมื่อ'} $ts');
      final hdr = isEnglish
          ? ['#', 'Login', 'Username', 'Full name', 'Hostname', 'IP address', 'Logout', 'Status', 'Duration']
          : ['#', 'วันที่-เวลา Login', 'รหัสผู้ใช้', 'ชื่อผู้ใช้', 'ชื่อเครื่อง', 'IP Address', 'วันที่-เวลา Logout', 'สถานะ', 'ระยะเวลา'];
      for (var c = 0; c < hdr.length; c++) {
        cell(4, c, hdr[c], bold: true, bg: hdrBg);
      }
      for (var i = 0; i < all.rows.length; i++) {
        final r = all.rows[i];
        final v = [i + 1, r.loginAtStr, r.username, r.fullName, r.hostname ?? '', r.ipAddress ?? '', r.logoutAtStr ?? '', _statusLabel(r, isEnglish), _fmtDuration(r.durationSecondsDisplay)];
        for (var c = 0; c < v.length; c++) {
          cell(5 + i, c, v[c]);
        }
      }
      final bytes = ex.encode();
      if (bytes == null) return;
      await downloadFile(bytes, '${isEnglish ? 'login_audit' : 'ตรวจสอบการเข้าใช้งาน'}_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    final ink = ScreenTheme.of(context).ink;
    final canExport = MenuScope.of(context)?.canExport ?? true;
    final canPrint = MenuScope.of(context)?.canPrint ?? true;
    final totalPages = _total == 0 ? 1 : (_total / _limit).ceil();
    int st(String k) => (_stats[k] as num?)?.toInt() ?? 0;
    Widget kpi(String label, String value, String sub, {bool warn = false, VoidCallback? onTap}) => Expanded(
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: warn ? const Color(0xFFFFF8F7) : ScreenTheme.of(context).soft,
                border: Border.all(color: warn ? const Color(0xFFF3C0BB) : Colors.transparent),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
                Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: warn ? ImKit.red : ink)),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
              ]),
            ),
          ),
        );
    Widget chip(String label, bool on, VoidCallback tap) => Padding(
          padding: const EdgeInsets.only(right: 6, bottom: 6),
          child: ImMasterFilterChip(label: label, on: on, onTap: tap),
        );
    final users = <(int, String)>[
      for (final u in _userList) ((u['id'] as num).toInt(), '${u['user_name']}${(u['full_name'] as String?)?.isNotEmpty == true ? ' · ${u['full_name']}' : ''}')
    ];
    final selUser = users.where((u) => u.$1 == _selectedUserId).firstOrNull;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: ScreenTheme.of(context).bar,
        foregroundColor: Colors.white,
        title: const MenuTitle(),
        actions: [
          if (canPrint) ImKit.barButton(context, 'PDF', Icons.picture_as_pdf_outlined, () => _showPdfPreview(e)),
          if (canExport) ImKit.barButton(context, 'Excel', Icons.grid_on_outlined, () => _exportExcel(e)),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: e ? 'Refresh' : 'รีเฟรช',
            onPressed: () {
              _loadStats();
              _load();
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ColoredBox(
        color: ImKit.pageBg,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Row(children: [
              kpi(e ? 'Online now' : 'ออนไลน์ตอนนี้', '${st('online')}', e ? 'not logged out yet' : 'ยังไม่ได้ Logout', onTap: () {
                _logoutType = 'active';
                _setRange('all');
              }),
              const SizedBox(width: 8),
              kpi(e ? 'Logins today' : 'เข้าใช้วันนี้', '${st('today')}', e ? '${st('today_users')} user(s)' : 'ผู้ใช้ ${st('today_users')} คน', onTap: () => _setRange('today')),
              const SizedBox(width: 8),
              kpi(e ? 'Timeout / kicked (30 days)' : 'หมดเวลา / ถูกให้ออก 30 วัน', '${st('timeout_30d')} / ${st('forced_30d')}', e ? 'kicked = logged in on another device' : 'ถูกให้ออก = login เครื่องอื่น'),
              const SizedBox(width: 8),
              kpi(e ? 'No login for 30 days' : 'ผู้ใช้ไม่ได้เข้า 30 วัน', '${st('idle_users')}', e ? 'of ${st('active_users')} active users' : 'จากผู้ใช้ใช้งาน ${st('active_users')} คน', warn: st('idle_users') > 0),
            ]),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                  child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 12, bottom: 6),
                      child: Text('${e ? 'Login history' : 'ประวัติการเข้าใช้'} ($_total)', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                    ),
                    chip(e ? 'Last 30 days' : '30 วันล่าสุด', _range == '30d', () => _setRange('30d')),
                    chip(e ? 'Today' : 'วันนี้', _range == 'today', () => _setRange('today')),
                    chip(e ? 'All' : 'ทั้งหมด', _range == 'all', () => _setRange('all')),
                    Padding(
                      padding: const EdgeInsets.only(right: 6, bottom: 6),
                      child: ImMasterPopupFilter(
                        label: e ? 'User' : 'ผู้ใช้',
                        value: _selectedUserId?.toString(),
                        valueLabel: selUser?.$2,
                        options: [for (final u in users) ('${u.$1}', u.$2)],
                        allLabel: e ? 'All users' : 'ทุกคน',
                        onChanged: (v) {
                          setState(() => _selectedUserId = v == null ? null : int.tryParse(v));
                          _load(resetPage: true);
                        },
                      ),
                    ),
                    chip(e ? 'Still in' : 'ยังอยู่', _logoutType == 'active', () => _setStatus('active')),
                    chip(e ? 'Logged out' : 'ออกเอง', _logoutType == 'normal', () => _setStatus('normal')),
                    chip(e ? 'Timeout' : 'หมดเวลา', _logoutType == 'timeout', () => _setStatus('timeout')),
                    chip(e ? 'Kicked' : 'ถูกให้ออก', _logoutType == 'forced', () => _setStatus('forced')),
                    Padding(
                      padding: const EdgeInsets.only(right: 6, bottom: 6),
                      child: _DatePickerBtn(
                        label: e ? 'From' : 'ตั้งแต่',
                        date: _range == 'custom' ? _dateFrom : null,
                        onPick: () async {
                          final d = await showDatePicker(context: context, initialDate: _dateFrom ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2099));
                          if (d == null) return;
                          setState(() {
                            _range = 'custom';
                            _dateFrom = d;
                          });
                          _load(resetPage: true);
                        },
                        onClear: () => _setRange('30d'),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 6, bottom: 6),
                      child: _DatePickerBtn(
                        label: e ? 'To' : 'ถึง',
                        date: _range == 'custom' ? _dateTo : null,
                        onPick: () async {
                          final d = await showDatePicker(context: context, initialDate: _dateTo ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2099));
                          if (d == null) return;
                          setState(() {
                            _range = 'custom';
                            _dateTo = d;
                          });
                          _load(resetPage: true);
                        },
                        onClear: () => _setRange('30d'),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: PopupMenuButton<String>(
                        tooltip: e ? 'Sort' : 'เรียงลำดับ',
                        initialValue: _sortBy,
                        onSelected: (v) {
                          setState(() => _sortBy = v);
                          _load(resetPage: true);
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'login_desc', child: Text(e ? 'Login: newest first' : 'Login ล่าสุด → เก่าสุด')),
                          PopupMenuItem(value: 'login_asc', child: Text(e ? 'Login: oldest first' : 'Login เก่าสุด → ล่าสุด')),
                          PopupMenuItem(value: 'duration_desc', child: Text(e ? 'Duration: longest first' : 'ระยะเวลา มาก → น้อย')),
                          PopupMenuItem(value: 'duration_asc', child: Text(e ? 'Duration: shortest first' : 'ระยะเวลา น้อย → มาก')),
                        ],
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.sort, size: 16, color: ImKit.ink2),
                          const SizedBox(width: 4),
                          Text(e ? 'Sort' : 'เรียง', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
                        ]),
                      ),
                    ),
                  ]),
                ),
                const Divider(height: 1, color: ImKit.line),
                Expanded(child: _buildTable(e)),
                _buildPaginationBar(totalPages, e),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _buildTable(bool isEnglish) {
    if (_loading && _rows.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_rows.isEmpty) return Center(child: Text(isEnglish ? 'No data found' : 'ไม่พบข้อมูล', style: const TextStyle(color: ImKit.ink3)));
    const flex = [2, 7, 7, 7, 3, 9, 6];
    final hdrs = isEnglish
        ? ['User', 'Login', 'Logout', 'Duration', '', 'Device / IP', 'How it ended']
        : ['ผู้ใช้', 'เข้า', 'ออก', 'ระยะเวลา', '', 'เครื่อง / IP', 'วิธีออก'];
    Widget cellW(int i, Widget child) => Expanded(flex: flex[i], child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: child));
    Widget txt(String s, {Color? color, bool bold = false}) =>
        Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: color, fontWeight: bold ? FontWeight.w600 : null));
    Widget status(AuditLogRow r) {
      if (r.isActive) return ImKit.chip(isEnglish ? 'Still in' : 'ยังอยู่', ImKit.okSoft, ImKit.ok);
      return switch (r.logoutType) {
        'normal' => ImKit.chip(isEnglish ? 'Logged out' : 'ออกเอง', ImKit.blueSoft, ImKit.blue),
        'timeout' => ImKit.chip(isEnglish ? 'Timeout' : 'หมดเวลา', ImKit.goldSoft, ImKit.amber),
        'forced' => ImKit.chip(isEnglish ? 'Kicked' : 'ถูกให้ออก', ImKit.redSoft, ImKit.red),
        _ => ImKit.chip(r.logoutType ?? '-', ImKit.ro, ImKit.ink2),
      };
    }

    return Column(children: [
      Container(
        color: const Color(0xFFF6F8FA),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        child: Row(children: [
          for (var i = 0; i < hdrs.length; i++) cellW(i, Text(hdrs[i], style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
        ]),
      ),
      Expanded(
        child: ListView.builder(
          itemCount: _rows.length,
          itemBuilder: (ctx, i) {
            final r = _rows[i];
            return Container(
              constraints: const BoxConstraints(minHeight: 38),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
              child: Row(children: [
                cellW(
                    0,
                    Tooltip(
                      message: '${r.fullName}\n${isEnglish ? 'click to open the user screen' : 'กดเพื่อเปิดหน้าผู้ใช้'}',
                      child: InkWell(
                        onTap: () => ImKit.openMenu(context, 'UserScreen', 'ผู้ใช้', 'Users', isEnglish),
                        child: Text(r.username,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ScreenTheme.of(context).ink, decoration: TextDecoration.underline)),
                      ),
                    )),
                cellW(1, txt(r.loginAtStr)),
                cellW(2, txt(r.logoutAtStr ?? '')),
                cellW(3, txt(_fmtDuration(r.durationSecondsDisplay), color: ImKit.ink2)),
                cellW(4, const SizedBox.shrink()),
                cellW(5, txt([r.hostname, r.ipAddress].whereType<String>().where((s) => s.isNotEmpty).join(' · '), color: ImKit.ink2)),
                cellW(6, Align(alignment: Alignment.centerLeft, child: status(r))),
              ]),
            );
          },
        ),
      ),
    ]);
  }

  Widget _buildPaginationBar(int totalPages, bool isEnglish) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: ImKit.line))),
      child: Row(children: [
        Text(isEnglish ? 'Total $_total records' : 'รวม $_total รายการ', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
        const Spacer(),
        TextButton(onPressed: _page > 1 ? () { setState(() => _page--); _load(); } : null, child: Text(isEnglish ? '< Prev' : '< ก่อนหน้า')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(isEnglish ? 'Page $_page/$totalPages' : 'หน้า $_page/$totalPages', style: const TextStyle(fontSize: 12)),
        ),
        TextButton(onPressed: _page < totalPages ? () { setState(() => _page++); _load(); } : null, child: Text(isEnglish ? 'Next >' : 'ถัดไป >')),
      ]),
    );
  }
}

// ─── Sub-widgets ─────────────────────────────────────────────────────────────

class _DatePickerBtn extends StatelessWidget {
  final String    label;
  final DateTime? date;
  final VoidCallback onPick;
  final VoidCallback onClear;

  const _DatePickerBtn({
    required this.label,
    required this.date,
    required this.onPick,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final hasDate = date != null;
    return InkWell(
      onTap: onPick,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          border:       Border.all(color: Colors.grey.shade400),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              hasDate
                  ? '$label: ${DateFormat('dd/MM/yyyy').format(date!)}'
                  : label,
              style: TextStyle(
                  fontSize: 13,
                  color: hasDate ? Colors.black87 : Colors.grey[600]),
            ),
            const SizedBox(width: 4),
            hasDate
                ? GestureDetector(
                    onTap: onClear,
                    child: Icon(Icons.close, size: 14, color: Colors.grey[600]),
                  )
                : Icon(Icons.calendar_today_rounded,
                    size: 14, color: Colors.grey[500]),
          ],
        ),
      ),
    );
  }
}
