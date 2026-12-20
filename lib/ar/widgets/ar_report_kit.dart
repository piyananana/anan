// lib/ar/widgets/ar_report_kit.dart — ชิ้นส่วนกลางของรายงาน AR บนชุดรายงานกลาง (user 2026-12-01, project_ar_redesign_parts)
//   - arReportGet / arNum: เรียก /api/ar
//   - ArFilter + ArFilterCard: ตัวกรองลูกค้ามาตรฐาน (ช่วงรหัสลูกค้า กลุ่ม พนักงานขาย หลายสาขา สกุลเงิน) — backend utils/arReportFilter.js
//   - ArReportResult: ตัวเลขสรุป + แท็บ ตารางบนจอ (กลุ่มย่อ/ขยายได้) / PDF / Excel จากแถวชุดเดียวกัน
//   - showArCustomerMovement: หน้าต่างรายการเคลื่อนไหวของลูกค้า (ยอดยกมา + เอกสาร + คงเหลือ)
//   - arPendingDrafts: เอกสาร AR ที่ยังเป็นร่างในช่วง (ไม่อยู่ในยอด)
import 'dart:convert';

import 'package:excel/excel.dart' hide Border, TextSpan;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../cd/services/cd_currency_service.dart';
import '../../cd/services/cd_salesperson_service.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_company.dart';
import '../../sa/models/sa_user_branch.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../../utils/dot_matrix_pdf.dart';
import '../../utils/file_download.dart';
import '../../widgets/zoomable_pdf_preview.dart';
import '../services/ar_customer_group_service.dart';
import '../services/ar_customer_service.dart';

/// GET จาก /api/ar พร้อม query — คืน JSON ที่ decode แล้ว
Future<dynamic> arReportGet(String path, Map<String, String> params) async {
  final headers = await AuthService().getAuthHeader();
  final uri = Uri.parse('${AppConfig.apiAr}/$path').replace(queryParameters: params.isEmpty ? null : params);
  final res = await http.get(uri, headers: headers);
  if (res.statusCode != 200) {
    String msg = res.body;
    try {
      final j = jsonDecode(res.body);
      msg = (j['error'] ?? j['message'] ?? res.body).toString();
    } catch (_) {}
    throw Exception(msg);
  }
  return jsonDecode(res.body);
}

double arNum(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
final arMoney = NumberFormat('#,##0.00');
final arDmy = DateFormat('dd/MM/yyyy');
final arYmd = DateFormat('yyyy-MM-dd');
String arDate(dynamic v) {
  final d = parseLocalDateNullable(v);
  return d == null ? '' : arDmy.format(d);
}

/// เอกสาร AR ที่ยังเป็นร่างในช่วง (ไม่อยู่ในยอดของรายงาน)
Future<({int count, double amount})> arPendingDrafts(Map<String, String> params) async {
  try {
    final j = await arReportGet('ar_report/pending_drafts', params);
    return (count: (j['count'] as num?)?.toInt() ?? 0, amount: arNum(j['amount']));
  } catch (_) {
    return (count: 0, amount: 0.0);
  }
}

// ─── ตัวกรองลูกค้ามาตรฐาน ───────────────────────────────────────────────────
class ArLookup {
  final int id;
  final String code;
  final String name;
  final String nameEn;
  const ArLookup(this.id, this.code, this.name, [this.nameEn = '']);
  String label(bool e) => '$code  ${e && nameEn.isNotEmpty ? nameEn : name}';
}

class ArFilter {
  final codeFrom = TextEditingController();
  final codeTo = TextEditingController();
  final Set<int> groups = {};
  int? salesperson;
  final Set<int> branches = {};
  final Set<String> currencies = {};

  static List<ArLookup> customers = [];
  static List<ArLookup> groupList = [];
  static List<ArLookup> salespersons = [];
  static List<String> currencyList = [];
  static String baseCurrency = '';
  static bool _loaded = false;

  List<UserBranch> get allowedBranches => AuthService().allowedBranches;

  /// โหลดรายการอ้างอิงครั้งเดียวต่อการเปิดแอป
  static Future<void> loadLookups({bool force = false}) async {
    if (_loaded && !force) return;
    Future<List<dynamic>> safe(Future<List<dynamic>> Function() f) async {
      try {
        return await f();
      } catch (_) {
        return const [];
      }
    }

    final res = await Future.wait([
      safe(() => ArCustomerService().fetchRows()),
      safe(() => ArCustomerGroupService().fetchRows()),
      safe(() => SalespersonService().fetchRows()),
      safe(() => CurrencyService().fetchActiveRows()),
    ]);
    customers = [
      for (final c in res[0] as List)
        if (c.id != null) ArLookup(c.id!, c.customerCode, c.customerNameTh, c.customerNameEn ?? ''),
    ]..sort((a, b) => a.code.compareTo(b.code));
    groupList = [for (final g in res[1] as List) if (g.id != null) ArLookup(g.id!, g.groupCode, g.groupNameThai, g.groupNameEng)];
    salespersons = [
      for (final s in res[2] as List)
        if (s.id != null && s.isActive) ArLookup(s.id!, s.salespersonCode, s.salespersonNameThai, s.salespersonNameEng ?? ''),
    ];
    currencyList = [for (final c in res[3] as List) c.currencyCode as String];
    baseCurrency = [for (final c in res[3] as List) if (c.baseCurrencyFlag == true) c.currencyCode as String].firstOrNull ?? '';
    _loaded = true;
  }

  void dispose() {
    codeFrom.dispose();
    codeTo.dispose();
  }

  Map<String, String> params({bool branch = true, bool currency = true, bool group = true, bool sales = true}) => {
        if (codeFrom.text.trim().isNotEmpty) 'customer_code_from': codeFrom.text.trim(),
        if (codeTo.text.trim().isNotEmpty) 'customer_code_to': codeTo.text.trim(),
        if (group && groups.isNotEmpty) 'customer_group_id': groups.join(','),
        if (sales && salesperson != null) 'salesperson_id': '$salesperson',
        if (branch && branches.isNotEmpty) 'branch_ids': branches.join(','),
        if (currency && currencies.isNotEmpty) 'currency_codes': currencies.join(','),
      };

  String label(bool e, {bool branch = true, bool currency = true}) {
    final all = e ? 'All' : 'ทั้งหมด';
    final f = codeFrom.text.trim(), t = codeTo.text.trim();
    final parts = <String>[
      '${e ? 'Customer' : 'ลูกค้า'}: ${f.isEmpty && t.isEmpty ? all : '${f.isEmpty ? all : f} - ${t.isEmpty ? all : t}'}',
      if (groups.isNotEmpty) '${e ? 'Group' : 'กลุ่ม'}: ${groupList.where((g) => groups.contains(g.id)).map((g) => g.code).join(', ')}',
      if (salesperson != null) '${e ? 'Salesperson' : 'พนักงานขาย'}: ${salespersons.where((s) => s.id == salesperson).map((s) => s.code).firstOrNull ?? ''}',
      if (branch) '${e ? 'Branch' : 'สาขา'}: ${branches.isEmpty ? all : allowedBranches.where((b) => branches.contains(b.branchId)).map((b) => b.branchCode).join(', ')}',
      if (currency && currencies.isNotEmpty) '${e ? 'Currency' : 'สกุลเงิน'}: ${currencies.join(', ')}',
    ];
    return parts.join('  |  ');
  }

  Map<String, dynamic> toPreset() => {
        'cf': codeFrom.text,
        'ct': codeTo.text,
        'groups': groups.toList(),
        'sp': salesperson,
        'branches': branches.toList(),
        'cur': currencies.toList(),
      };

  void applyPreset(Map<String, dynamic> p) {
    codeFrom.text = '${p['cf'] ?? ''}';
    codeTo.text = '${p['ct'] ?? ''}';
    groups
      ..clear()
      ..addAll(((p['groups'] as List?) ?? const []).map((x) => (x as num).toInt()));
    salesperson = (p['sp'] as num?)?.toInt();
    branches
      ..clear()
      ..addAll(((p['branches'] as List?) ?? const []).map((x) => (x as num).toInt()));
    currencies
      ..clear()
      ..addAll(((p['cur'] as List?) ?? const []).map((x) => '$x'));
  }
}

/// เลือกลูกค้า (ค้นหารหัส/ชื่อ) — คืนรหัสลูกค้า
Future<String?> arPickCustomer(BuildContext context, bool e) async {
  final ctrl = TextEditingController();
  var shown = ArFilter.customers;
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text(e ? 'Select customer' : 'เลือกลูกค้า'),
        content: SizedBox(
          width: 520,
          height: 440,
          child: Column(children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: InputDecoration(hintText: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่อลูกค้า', prefixIcon: const Icon(Icons.search), border: const OutlineInputBorder(), isDense: true),
              onChanged: (q) => setD(() {
                final s = q.trim().toLowerCase();
                shown = ArFilter.customers.where((c) => '${c.code} ${c.name} ${c.nameEn}'.toLowerCase().contains(s)).toList();
              }),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text(e ? 'No customers found' : 'ไม่พบลูกค้า'))
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (_, i) => ListTile(dense: true, title: Text(shown[i].label(e)), onTap: () => Navigator.pop(ctx, shown[i].code)),
                    ),
            ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Close' : 'ปิด'))],
      ),
    ),
  );
  ctrl.dispose();
  return r;
}

class ArFilterCard extends StatelessWidget {
  final ArFilter filter;
  final int no;
  final bool isEnglish;
  final VoidCallback onChanged;
  final bool showBranch, showCurrency, showGroup, showSalesperson;
  final String? salespersonLabel;
  const ArFilterCard(
      {super.key,
      required this.filter,
      required this.no,
      required this.isEnglish,
      required this.onChanged,
      this.showBranch = true,
      this.showCurrency = true,
      this.showGroup = true,
      this.showSalesperson = true,
      this.salespersonLabel});

  Widget _code(BuildContext context, TextEditingController c, String hint) => TextField(
        controller: c,
        style: const TextStyle(fontSize: 12.5),
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          suffixIcon: InkWell(
            onTap: () async {
              final code = await arPickCustomer(context, isEnglish);
              if (code != null) {
                c.text = code;
                onChanged();
              }
            },
            child: const Icon(Icons.search, size: 16),
          ),
          suffixIconConstraints: const BoxConstraints(minWidth: 26, minHeight: 20),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final f = filter;
    final ab = f.allowedBranches;
    return ReportFilterCard(no: no, title: e ? 'Customers' : 'ลูกค้า', color: ImKit.gParty, children: [
      ReportLabel(e ? 'Customer code from – to' : 'รหัสลูกค้า ตั้งแต่ – ถึง'),
      Row(children: [Expanded(child: _code(context, f.codeFrom, e ? 'From' : 'ตั้งแต่')), const SizedBox(width: 6), Expanded(child: _code(context, f.codeTo, e ? 'To' : 'ถึง'))]),
      if (showGroup && ArFilter.groupList.isNotEmpty) ...[
        ReportLabel(e ? 'Customer group' : 'กลุ่มลูกค้า'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          ReportChip(e ? 'All' : 'ทั้งหมด', f.groups.isEmpty, () {
            f.groups.clear();
            onChanged();
          }),
          for (final g in ArFilter.groupList)
            Tooltip(
              message: g.label(e),
              child: ReportChip(g.code, f.groups.contains(g.id), () {
                f.groups.contains(g.id) ? f.groups.remove(g.id) : f.groups.add(g.id);
                onChanged();
              }),
            ),
        ]),
      ],
      if (showSalesperson) ...[
        ReportLabel(salespersonLabel ?? (e ? 'Salesperson' : 'พนักงานขาย')),
        DropdownButtonFormField<int?>(
          value: ArFilter.salespersons.any((s) => s.id == f.salesperson) ? f.salesperson : null,
          isExpanded: true,
          isDense: true,
          style: Theme.of(context).textTheme.bodyMedium!.copyWith(fontSize: 12.5, color: Colors.black87),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9)),
          items: [
            DropdownMenuItem<int?>(value: null, child: Text(e ? 'All' : 'ทุกคน')),
            for (final s in ArFilter.salespersons) DropdownMenuItem<int?>(value: s.id, child: Text(s.label(e), overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) {
            f.salesperson = v;
            onChanged();
          },
        ),
      ],
      if (showBranch && ab.isNotEmpty) ...[
        ReportLabel(e ? 'Branch (your branches)' : 'สาขา (เฉพาะที่มีสิทธิ์)'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          ReportChip(e ? 'All' : 'ทั้งหมด', f.branches.isEmpty, () {
            f.branches.clear();
            onChanged();
          }),
          for (final b in ab)
            Tooltip(
              message: b.branchNameThai,
              child: ReportChip(b.branchCode, f.branches.contains(b.branchId), () {
                f.branches.contains(b.branchId) ? f.branches.remove(b.branchId) : f.branches.add(b.branchId);
                onChanged();
              }),
            ),
        ]),
      ],
      if (showCurrency && ArFilter.currencyList.length > 1) ...[
        ReportLabel(e ? 'Document currency' : 'สกุลเงินเอกสาร'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          ReportChip(e ? 'All' : 'ทั้งหมด', f.currencies.isEmpty, () {
            f.currencies.clear();
            onChanged();
          }),
          for (final c in ArFilter.currencyList)
            ReportChip(c, f.currencies.contains(c), () {
              f.currencies.contains(c) ? f.currencies.remove(c) : f.currencies.add(c);
              onChanged();
            }),
        ]),
      ],
    ]);
  }
}

/// ช่องวันที่ของแผงเงื่อนไข
class ArDateField extends StatelessWidget {
  final String hint;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool clearable;
  const ArDateField(this.hint, this.value, this.onChanged, {super.key, this.clearable = false});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () async {
          final d = await showDatePicker(context: context, initialDate: value ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
          if (d != null) onChanged(d);
        },
        child: InputDecorator(
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            suffixIcon: clearable && value != null
                ? InkWell(onTap: () => onChanged(null), child: const Icon(Icons.close, size: 16))
                : const Icon(Icons.calendar_today, size: 14),
            suffixIconConstraints: const BoxConstraints(minWidth: 26, minHeight: 20),
          ),
          child: Text(value == null ? hint : arDmy.format(value!), style: TextStyle(fontSize: 12.5, color: value == null ? ImKit.ink3 : null)),
        ),
      );
}

/// ช่วงวันที่ + ปุ่มลัด (เดือนนี้ / เดือนก่อน / ไตรมาสนี้ / ต้นปีถึงวันนี้)
class ArDateRangeCard extends StatelessWidget {
  final int no;
  final bool isEnglish;
  final String label;
  final DateTime from, to;
  final void Function(DateTime from, DateTime to) onChanged;
  const ArDateRangeCard({super.key, required this.no, required this.isEnglish, required this.label, required this.from, required this.to, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final n = DateTime.now();
    final q = ((n.month - 1) ~/ 3) * 3 + 1;
    final presets = <(String, DateTime, DateTime)>[
      (e ? 'This month' : 'เดือนนี้', DateTime(n.year, n.month, 1), DateTime(n.year, n.month + 1, 0)),
      (e ? 'Last month' : 'เดือนก่อน', DateTime(n.year, n.month - 1, 1), DateTime(n.year, n.month, 0)),
      (e ? 'This quarter' : 'ไตรมาสนี้', DateTime(n.year, q, 1), DateTime(n.year, q + 3, 0)),
      (e ? 'Year to date' : 'ต้นปีถึงวันนี้', DateTime(n.year, 1, 1), DateTime(n.year, n.month, n.day)),
    ];
    return ReportFilterCard(no: no, title: e ? 'Period' : 'ช่วงเวลา', color: ImKit.gDoc, children: [
      ReportLabel(label),
      Row(children: [
        Expanded(child: ArDateField(e ? 'From' : 'ตั้งแต่', from, (d) => onChanged(d ?? from, to))),
        const SizedBox(width: 6),
        Expanded(child: ArDateField(e ? 'To' : 'ถึง', to, (d) => onChanged(from, d ?? to))),
      ]),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final p in presets) ReportChip(p.$1, from == p.$2 && to == p.$3, () => onChanged(p.$2, p.$3)),
      ]),
    ]);
  }
}

// ─── ผลลัพธ์ทั่วไป: ตาราง / PDF / Excel จากแถวชุดเดียวกัน ─────────────────────────
enum ArFmt { text, money, int, pct, rate, qty } // qty = จำนวน ทศนิยมตามจริงไม่เกิน 6 ตำแหน่ง (รายงาน IM)

class ArCol {
  final String label;
  final double width;
  final ArFmt fmt;
  final bool blankZero;
  const ArCol(this.label, this.width, {this.fmt = ArFmt.text, this.blankZero = true});
  bool get num => fmt != ArFmt.text;
}

enum ArRowKind { group, detail, sub, total }

class ArRow {
  final ArRowKind kind;
  final List<Object?> cells;
  final int indent;
  final String? customerCode; // กดเพื่อเปิดรายการเคลื่อนไหว
  final String? customerName;
  final Color? color; // สีตัวอักษรเน้น (เช่น เกินวงเงิน)
  const ArRow(this.kind, this.cells, {this.indent = 0, this.customerCode, this.customerName, this.color});
}

String arFmt(Object? v, ArCol c) {
  if (v == null) return '';
  if (v is String) return v;
  if (v is num) {
    if (c.blankZero && v.abs() < 0.005) return '';
    switch (c.fmt) {
      case ArFmt.money:
        return v < 0 ? '(${arMoney.format(-v)})' : arMoney.format(v);
      case ArFmt.int:
        return NumberFormat('#,##0').format(v);
      case ArFmt.pct:
        return '${v.toStringAsFixed(1)}%';
      case ArFmt.rate:
        return v.toStringAsFixed(4);
      case ArFmt.qty:
        return v < 0 ? '-${NumberFormat('#,##0.######').format(-v)}' : NumberFormat('#,##0.######').format(v);
      case ArFmt.text:
        return '$v';
    }
  }
  return '$v';
}

class ArReportResult extends StatefulWidget {
  final List<ImKpi> kpis;
  final List<ArCol> cols;
  final List<ArRow> rows;
  final String title;
  final String fileTh, fileEn;
  final String condition;
  final String summary;
  final Company? company;
  final String userName;
  final bool landscape;
  final bool canPrint, canExport;
  final bool isEnglish;
  final Widget? toolbar;
  final void Function(String code, String name)? onCustomer;
  /// สีพื้นของช่องบนจอ (index แถวใน rows, index คอลัมน์) — null = ไม่ระบาย; PDF/Excel ไม่ใช้
  final Color? Function(int row, int col)? cellBg;
  /// กดช่องตัวเลขของแถวรายละเอียด (คอลัมน์ที่ 2 เป็นต้นไป) เช่น ดูบรรทัดของเดือนนั้น
  final void Function(int row, int col)? onCell;
  final String emptyText;
  final bool groupsCollapsible;
  final int version; // เปลี่ยนเมื่อข้อมูลเปลี่ยน (สร้าง PDF ใหม่)
  /// PDF รูปแบบเฉพาะของรายงาน (เช่น ใบแนบ ภ.ง.ด.) แทน PDF ตารางมาตรฐาน — null = ใช้แบบมาตรฐาน
  final Future<Uint8List> Function(PdfPageFormat format)? pdfBuilder;
  /// กระดาษ dot matrix เริ่มต้นในหน้าตัวอย่างพิมพ์ (DotMatrixPaper.code)
  final String dotMatrixPaper;
  const ArReportResult({
    super.key,
    required this.kpis,
    required this.cols,
    required this.rows,
    required this.title,
    required this.fileTh,
    required this.fileEn,
    required this.condition,
    required this.summary,
    required this.company,
    required this.userName,
    required this.isEnglish,
    required this.version,
    this.landscape = true,
    this.canPrint = true,
    this.canExport = true,
    this.toolbar,
    this.onCustomer,
    this.cellBg,
    this.onCell,
    this.emptyText = '',
    this.groupsCollapsible = true,
    this.pdfBuilder,
    this.dotMatrixPaper = '9x11',
  });

  @override
  State<ArReportResult> createState() => ArReportResultState();
}

class ArReportResultState extends State<ArReportResult> {
  int _tab = 0;
  final Set<int> _collapsed = {}; // index ของแถวกลุ่มที่ย่อ

  void showTab(int i) => setState(() => _tab = i);

  @override
  void didUpdateWidget(covariant ArReportResult oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.version != widget.version) _collapsed.clear();
  }

  void collapseAll(bool v) => setState(() {
        _collapsed.clear();
        if (v) {
          for (var i = 0; i < widget.rows.length; i++) {
            if (widget.rows[i].kind == ArRowKind.group) _collapsed.add(i);
          }
        }
      });

  List<(int, ArRow)> get _visible {
    final out = <(int, ArRow)>[];
    var hidden = false;
    for (var i = 0; i < widget.rows.length; i++) {
      final r = widget.rows[i];
      if (r.kind == ArRowKind.group) {
        hidden = _collapsed.contains(i);
        out.add((i, r));
      } else if (r.kind == ArRowKind.total) {
        hidden = false;
        out.add((i, r));
      } else if (!hidden) {
        out.add((i, r));
      }
    }
    return out;
  }

  // ── PDF ──
  Future<Uint8List> _pdf(PdfPageFormat format) async {
    final e = widget.isEnglish;
    final doc = pw.Document();
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/THSarabun Bold.ttf'));
    final widths = {for (var i = 0; i < widget.cols.length; i++) i: pw.FlexColumnWidth(widget.cols[i].width)};
    pw.Widget c(String s, {bool b = false, bool right = false, double pad = 0}) => pw.Padding(
        padding: pw.EdgeInsets.fromLTRB(3 + pad, 2, 3, 2),
        child: pw.Text(s, textAlign: right ? pw.TextAlign.right : pw.TextAlign.left, style: pw.TextStyle(fontSize: 10, fontWeight: b ? pw.FontWeight.bold : null)));
    final header = pw.Table(columnWidths: widths, border: pw.TableBorder.all(color: PdfColors.grey700, width: 0.5), children: [
      pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey300), children: [
        for (final col in widget.cols) c(col.label, b: true, right: col.num),
      ]),
    ]);
    final rows = <pw.TableRow>[
      for (final r in widget.rows)
        pw.TableRow(
          decoration: r.kind == ArRowKind.group
              ? const pw.BoxDecoration(color: PdfColors.grey200)
              : (r.kind == ArRowKind.total
                  ? const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(width: 0.8), bottom: pw.BorderSide(width: 0.8)))
                  : const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 0.2, color: PdfColors.grey400)))),
          children: [
            for (var i = 0; i < widget.cols.length; i++)
              c(arFmt(i < r.cells.length ? r.cells[i] : null, widget.cols[i]),
                  b: r.kind != ArRowKind.detail, right: widget.cols[i].num, pad: i == 0 ? r.indent * 8.0 : 0),
          ],
        ),
    ];
    final base = widget.landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;
    doc.addPage(pw.MultiPage(
      pageFormat: dotMatrixPage(base),
      theme: pw.ThemeData.withFont(base: font, bold: bold),
      margin: const pw.EdgeInsets.all(20),
      header: (ctx) => reportPdfHeader(ctx,
          isEnglish: e,
          company: widget.company?.displayName(e) ?? '',
          title: widget.title,
          condition: widget.condition,
          summary: widget.summary,
          userName: widget.userName,
          printedAt: reportPrintedAt(),
          tableHeader: header),
      footer: (ctx) => reportPdfFooter(ctx, isEnglish: e, title: widget.title),
      build: (ctx) => rows.isEmpty ? [pw.Text(e ? 'No data' : 'ไม่มีข้อมูล')] : [pw.Table(columnWidths: widths, children: rows)],
    ));
    return doc.save();
  }

  // ── Excel: ค่าตัวเลขเป็นตัวเลขจริง ──
  Future<void> excel() async {
    final e = widget.isEnglish;
    try {
      final ex = Excel.createExcel();
      ex.rename('Sheet1', widget.fileEn);
      final s = ex[widget.fileEn];
      var r = reportExcelHeader(s,
          isEnglish: e,
          company: widget.company?.displayName(e) ?? '',
          title: widget.title,
          condition: '${widget.condition}  |  ${widget.summary}',
          userName: widget.userName,
          columns: [for (final c in widget.cols) c.label],
          widths: [for (final c in widget.cols) (c.width * 6).clamp(8, 60).toDouble()]);
      for (final row in widget.rows) {
        for (var i = 0; i < widget.cols.length; i++) {
          final v = i < row.cells.length ? row.cells[i] : null;
          final cell = s.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: r));
          if (v is num && widget.cols[i].num) {
            if (!(widget.cols[i].blankZero && v.abs() < 0.005)) cell.value = DoubleCellValue(v.toDouble());
          } else {
            final t = arFmt(v, widget.cols[i]);
            cell.value = TextCellValue(i == 0 && row.indent > 0 ? '${'  ' * row.indent}$t' : t);
          }
          if (row.kind != ArRowKind.detail) cell.cellStyle = CellStyle(bold: true);
        }
        r++;
      }
      final bytes = ex.encode();
      if (bytes == null) return;
      await downloadFile(reportExcelFreeze(bytes, 5), reportFileName(widget.fileTh, widget.fileEn, e));
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$ex'), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final hasGroups = widget.groupsCollapsible && widget.rows.any((r) => r.kind == ArRowKind.group);
    final maxTab = (widget.canPrint ? 1 : 0) + (widget.canExport ? 1 : 0);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReportKpiRow(widget.kpis),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: ReportTabs(
                labels: [e ? 'On-screen table' : 'ตารางบนจอ', if (widget.canPrint) (e ? 'Print preview (PDF)' : 'ตัวอย่างพิมพ์ (PDF)'), if (widget.canExport) 'Excel'],
                index: _tab.clamp(0, maxTab),
                onChanged: (i) => setState(() => _tab = i)),
          ),
          if (_tab == 0 && hasGroups) ...[
            TextButton.icon(onPressed: () => collapseAll(false), icon: const Icon(Icons.unfold_more, size: 16), label: Text(e ? 'Expand all' : 'ขยายทั้งหมด')),
            TextButton.icon(onPressed: () => collapseAll(true), icon: const Icon(Icons.unfold_less, size: 16), label: Text(e ? 'Collapse all' : 'ย่อทั้งหมด')),
          ],
        ]),
        if (widget.toolbar != null && _tab == 0) ...[const SizedBox(height: 8), widget.toolbar!],
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: widget.rows.isEmpty
                ? Center(child: Text(widget.emptyText.isEmpty ? (e ? 'No data matches the conditions' : 'ไม่พบข้อมูลตามเงื่อนไข') : widget.emptyText, style: const TextStyle(color: ImKit.ink2)))
                : switch ((_tab.clamp(0, maxTab), widget.canPrint)) {
                    (0, _) => _table(e),
                    (1, true) => ZoomablePdfPreview(
                        documentVersion: widget.version,
                        build: widget.pdfBuilder ?? _pdf,
                        initialPageFormat: widget.landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
                        canChangeOrientation: false,
                        canDebug: false,
                        allowPrinting: widget.canPrint,
                        allowSharing: widget.canPrint,
                        pdfFileName: reportFileName(widget.fileTh, widget.fileEn, e, ext: 'pdf'),
                        defaultDotMatrixPaper: widget.dotMatrixPaper,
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
    const unit = 28.0;
    // ช่องไฟระหว่างคอลัมน์ (user 2026-12-20): เดิมไม่มี ตัวเลขชิดขวาติดข้อความชิดซ้ายของคอลัมน์ถัดไป
    // เพิ่มความกว้างคอลัมน์ละ gap แล้วเว้นขอบในข้างละครึ่ง — พื้นที่ข้อความเท่าเดิม
    const gap = 14.0;
    final widths = [for (final c in widget.cols) c.width * unit + gap];
    Widget pad(Widget w) => Padding(padding: const EdgeInsets.symmetric(horizontal: gap / 2), child: w);
    final total = widths.fold<double>(0, (s, w) => s + w) + 28;
    final items = _visible;
    TextStyle st(ArRow r, ArCol c) => TextStyle(
          fontSize: 12.5,
          fontWeight: r.kind == ArRowKind.detail ? null : FontWeight.w600,
          color: r.color ?? (r.kind == ArRowKind.total ? th.ink : null),
          fontFeatures: c.num ? const [FontFeature.tabularFigures()] : null,
        );
    Widget content(ScrollController v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: const Color(0xFFF6F8FA),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(children: [
              for (var i = 0; i < widget.cols.length; i++)
                SizedBox(
                  width: widths[i],
                  child: pad(Text(widget.cols[i].label,
                      maxLines: 2,
                      textAlign: widget.cols[i].num ? TextAlign.right : TextAlign.left,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ImKit.ink2))),
                ),
            ]),
          ),
          const Divider(height: 1, color: Color(0xFFDDE3EA)),
          Expanded(
            child: ListView.builder(
              controller: v,
              itemCount: items.length,
              itemBuilder: (_, k) {
                final (idx, r) = items[k];
                final isGroup = r.kind == ArRowKind.group;
                final collapsed = _collapsed.contains(idx);
                final cells = <Widget>[];
                for (var i = 0; i < widget.cols.length; i++) {
                  final c = widget.cols[i];
                  final text = arFmt(i < r.cells.length ? r.cells[i] : null, c);
                  Widget w = Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: c.num ? TextAlign.right : TextAlign.left, style: st(r, c));
                  if (i == 0) {
                    w = Row(children: [
                      SizedBox(width: r.indent * 16.0),
                      if (isGroup && widget.groupsCollapsible) Icon(collapsed ? Icons.chevron_right : Icons.expand_more, size: 18, color: ImKit.ink2),
                      Flexible(child: w),
                    ]);
                  }
                  if (r.customerCode != null && widget.onCustomer != null && i == 0) {
                    w = InkWell(
                      onTap: () => widget.onCustomer!(r.customerCode!, r.customerName ?? ''),
                      child: DefaultTextStyle.merge(style: TextStyle(color: th.ink, decoration: TextDecoration.underline), child: w),
                    );
                  }
                  if (widget.onCell != null && i > 0 && r.kind == ArRowKind.detail && text.isNotEmpty) {
                    w = InkWell(onTap: () => widget.onCell!(idx, i), child: w);
                  }
                  final bg = widget.cellBg?.call(idx, i);
                  if (bg != null) {
                    w = DecoratedBox(
                      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(3)),
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1), child: w),
                    );
                  }
                  cells.add(SizedBox(width: widths[i], child: pad(Tooltip(message: text.length > 30 ? text : '', waitDuration: const Duration(milliseconds: 600), child: w))));
                }
                return InkWell(
                  onTap: isGroup && widget.groupsCollapsible ? () => setState(() => collapsed ? _collapsed.remove(idx) : _collapsed.add(idx)) : null,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 30),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                    decoration: BoxDecoration(
                      color: isGroup ? const Color(0xFFF3F5F6) : (r.kind == ArRowKind.total ? const Color(0xFFF6F8FA) : null),
                      border: Border(
                          top: r.kind == ArRowKind.total ? BorderSide(color: th.ink, width: 1.2) : BorderSide.none,
                          bottom: const BorderSide(color: Color(0xFFEEF1F4))),
                    ),
                    child: Row(children: cells),
                  ),
                );
              },
            ),
          ),
          Container(
            decoration: BoxDecoration(color: const Color(0xFFF6F8FA), border: Border(top: BorderSide(color: th.ink, width: 1.2))),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Text(widget.summary, style: TextStyle(fontWeight: FontWeight.w700, color: th.ink, fontSize: 12.5)),
          ),
        ]);
    return ReportScroll2D(minWidth: total, builder: content);
  }

  Widget _excelPreview(bool e) {
    final rows = widget.rows.take(30).toList();
    final fn = reportFileName(widget.fileTh, widget.fileEn, e);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(children: [
          Expanded(
            child: Text(
                e
                    ? '$fn · ${widget.rows.length} rows · header 3 lines + frozen column header · numbers kept as numbers'
                    : '$fn · ${widget.rows.length} แถว · หัว 3 บรรทัด + ตรึงแถวหัวตาราง · ตัวเลขเป็นตัวเลขจริง',
                style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
          ),
          FilledButton.icon(onPressed: excel, icon: const Icon(Icons.download, size: 16), label: Text(e ? 'Download Excel' : 'ดาวน์โหลด Excel')),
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
                  for (final c in widget.cols) Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3), child: Text(c.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                ]),
                for (final r in rows)
                  TableRow(children: [
                    for (var i = 0; i < widget.cols.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 320),
                          child: Text(arFmt(i < r.cells.length ? r.cells[i] : null, widget.cols[i]),
                              textAlign: widget.cols[i].num ? TextAlign.right : TextAlign.left,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, fontWeight: r.kind == ArRowKind.detail ? null : FontWeight.bold)),
                        ),
                      ),
                  ]),
              ],
            ),
          ),
        ),
      ),
      if (widget.rows.length > 30)
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(e ? 'Showing the first 30 of ${widget.rows.length} rows — the file has them all' : 'แสดง 30 แถวแรกจาก ${widget.rows.length} แถว — ในไฟล์มีครบทุกแถว',
              style: const TextStyle(fontSize: 11.5, color: ImKit.ink3)),
        ),
    ]);
  }
}

// ─── หน้าต่างรายการเคลื่อนไหวของลูกค้า ───────────────────────────────────────────
Future<void> showArCustomerMovement(BuildContext context, {required String code, required String name, required DateTime from, required DateTime to, required bool isEnglish}) =>
    showDialog(context: context, builder: (_) => _ArMovementDialog(code: code, name: name, from: from, to: to, isEnglish: isEnglish));

class _ArMovementDialog extends StatefulWidget {
  final String code, name;
  final DateTime from, to;
  final bool isEnglish;
  const _ArMovementDialog({required this.code, required this.name, required this.from, required this.to, required this.isEnglish});

  @override
  State<_ArMovementDialog> createState() => _ArMovementDialogState();
}

class _ArMovementDialogState extends State<_ArMovementDialog> {
  late DateTime _from = widget.from, _to = widget.to;
  Map<String, dynamic>? _c;
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final j = await arReportGet('ar_movement_report', {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        'customer_code_from': widget.code,
        'customer_code_to': widget.code,
      }) as List;
      if (!mounted) return;
      setState(() {
        _c = j.isEmpty ? null : Map<String, dynamic>.from(j.first as Map);
        _loading = false;
      });
    } catch (ex) {
      if (mounted) {
        setState(() {
          _loading = false;
          _err = ex.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final th = ScreenTheme.of(context);
    final txns = [for (final t in (_c?['transactions'] as List? ?? const [])) Map<String, dynamic>.from(t as Map)].where((t) => t['is_advance_sub'] != true && t['is_applied_by_sub'] != true).toList();
    final dr = txns.fold(0.0, (s, t) => s + arNum(t['debit_amount']));
    final cr = txns.fold(0.0, (s, t) => s + arNum(t['credit_amount']));
    Widget row(List<String> c, {bool b = false, Color? bg}) => Container(
          color: bg,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(children: [
            SizedBox(width: 90, child: Text(c[0], style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null))),
            SizedBox(width: 150, child: Text(c[1], overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null))),
            Expanded(child: Text(c[2], overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null))),
            for (final x in c.sublist(3))
              SizedBox(width: 110, child: Text(x, textAlign: TextAlign.right, style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null, fontFeatures: const [FontFeature.tabularFigures()]))),
          ]),
        );
    String m(double v) => v.abs() < 0.005 ? '' : arMoney.format(v);
    return AlertDialog(
      titlePadding: EdgeInsets.zero,
      title: Container(
        color: th.strip,
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(children: [
          Expanded(child: Text('${widget.code}  ${widget.name}', style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold))),
          IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.pop(context)),
        ]),
      ),
      content: SizedBox(
        width: 820,
        height: 480,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(e ? 'Movements' : 'รายการเคลื่อนไหว', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 12),
            SizedBox(width: 140, child: ArDateField('', _from, (d) {
              if (d != null) {
                _from = d;
                _load();
              }
            })),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Text('–')),
            SizedBox(width: 140, child: ArDateField('', _to, (d) {
              if (d != null) {
                _to = d;
                _load();
              }
            })),
          ]),
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              decoration: BoxDecoration(border: Border.all(color: ImKit.line), borderRadius: BorderRadius.circular(8)),
              clipBehavior: Clip.antiAlias,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _err != null
                      ? Center(child: Text(_err!, style: const TextStyle(color: ImKit.red)))
                      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          row([e ? 'Date' : 'วันที่', e ? 'Doc no.' : 'เลขที่', e ? 'Type / reference' : 'ประเภท / อ้างอิง', e ? 'Increase' : 'เพิ่มหนี้', e ? 'Decrease' : 'ลดหนี้', e ? 'Balance' : 'คงเหลือ'],
                              b: true, bg: const Color(0xFFF6F8FA)),
                          row(['', '', e ? 'Opening balance' : 'ยอดยกมา', '', '', arMoney.format(arNum(_c?['opening_balance']))], b: true, bg: const Color(0xFFF3F5F6)),
                          Expanded(
                            child: txns.isEmpty
                                ? Center(child: Text(e ? 'No documents in this period' : 'ไม่มีเอกสารในช่วงนี้', style: const TextStyle(color: ImKit.ink3)))
                                : ListView(children: [
                                    for (final t in txns)
                                      row([
                                        arDate(t['doc_date']),
                                        '${t['doc_no'] ?? ''}',
                                        [
                                          '${t['doc_name_thai'] ?? ''}',
                                          if ((t['apply_refs'] as List? ?? const []).isNotEmpty) '> ${(t['apply_refs'] as List).join(', ')}',
                                          if ('${t['ref_doc_no'] ?? ''}'.isNotEmpty) '${t['ref_doc_no']}',
                                        ].join('  '),
                                        m(arNum(t['debit_amount'])),
                                        m(arNum(t['credit_amount'])),
                                        arMoney.format(arNum(t['running_balance'])),
                                      ]),
                                  ]),
                          ),
                          row(['', '', e ? 'Total / closing balance' : 'รวม / ยอดคงเหลือ', arMoney.format(dr), arMoney.format(cr), arMoney.format(arNum(_c?['closing_balance'] ?? _c?['opening_balance']))],
                              b: true, bg: const Color(0xFFF6F8FA)),
                        ]),
            ),
          ),
        ]),
      ),
    );
  }
}
