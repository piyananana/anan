// lib/gl/widgets/gl_report_range.dart — ปีบัญชี / งวดตั้งแต่–ถึง / หลายสาขา ของรายงาน GL (user 2026-12-01, project_gl_reports_kit)
//   ใช้ร่วมกันโดยงบทดลอง บัญชีแยกประเภท ธุรกรรม งบกำไรขาดทุน งบดุล (งบดุลใช้แบบ "ณ สิ้นงวด")
//   งวดแรกของปี = งวดยกยอด ไม่ให้เลือก; backend คิดยอดยกมา = งวดยกยอด + งวดก่อน "ตั้งแต่" (utils/glReportRange.js)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:intl/intl.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_user_branch.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../utils/date_utils.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../models/gl_account.dart';
import '../models/gl_period.dart';
import '../services/gl_period_service.dart';

/// GET จาก /api/gl พร้อม query — คืน JSON ที่ decode แล้ว
Future<dynamic> glReportGet(String path, Map<String, String> params) async {
  final headers = await AuthService().getAuthHeader();
  final uri = Uri.parse('${AppConfig.apiGl}/$path').replace(queryParameters: params.isEmpty ? null : params);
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

double glNum(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);

/// สถานะช่วงของรายงาน GL
class GlRange {
  final bool asOf; // งบดุล: เลือกงวดเดียว = ณ สิ้นงวด
  GlRange({this.asOf = false});

  List<FiscalYear> years = [];
  FiscalYear? year;
  List<PostingPeriod> periods = []; // งวดปกติ (ไม่รวมงวดยกยอด)
  PostingPeriod? from, to;
  final Set<int> branches = {};
  List<UserBranch> get allowedBranches => AuthService().allowedBranches;

  Future<void> init() async {
    years = await PeriodService().fetchActiveFiscalYears();
    if (years.isEmpty) return;
    final now = DateTime.now();
    year = years.where((y) => !now.isBefore(y.yearStartDate) && !now.isAfter(y.yearEndDate)).firstOrNull ?? years.first;
    await setYear(year!);
  }

  Future<void> setYear(FiscalYear y, {int? fromId, int? toId}) async {
    year = y;
    final ps = await PeriodService().fetchPostingPeriodsByFiscalYearId(y.id);
    ps.sort((a, b) => a.periodNumber.compareTo(b.periodNumber));
    periods = ps.length > 1 ? ps.sublist(1) : const [];
    final now = DateTime.now();
    final cur = periods.where((p) => !now.isBefore(p.periodStartDate) && !now.isAfter(p.periodEndDate)).firstOrNull;
    // ค่าเริ่มต้น: ต้นปีถึงงวดปัจจุบัน (ปีอื่น = ทั้งปีไม่รวมงวดปิดสิ้นปี)
    to = periods.where((p) => p.id == toId).firstOrNull ?? cur ?? _lastMonth;
    from = asOf ? to : (periods.where((p) => p.id == fromId).firstOrNull ?? periods.firstOrNull);
  }

  // งวดสุดท้ายที่เป็นเดือนปกติ (งวดปิดสิ้นปีมักเป็นวันเดียว)
  PostingPeriod? get _lastMonth {
    final l = periods.where((p) => p.periodEndDate.difference(p.periodStartDate).inDays > 0).toList();
    return l.isNotEmpty ? l.last : periods.lastOrNull;
  }

  Map<String, String> params() => {
        if (year != null) 'fiscal_year_id': '${year!.id}',
        if (!asOf && from != null) 'period_from_id': '${from!.id}',
        if (to != null) 'period_to_id': '${to!.id}',
        if (asOf && to != null) 'period_from_id': '${periods.firstOrNull?.id ?? to!.id}',
        if (branches.isNotEmpty) 'branch_ids': branches.join(','),
      };

  static final _d = DateFormat('dd/MM/yyyy');
  String periodText(PostingPeriod p) => p.periodName;
  DateTime? get startDate => from?.periodStartDate;
  DateTime? get endDate => to?.periodEndDate;

  String rangeLabel(bool e) {
    if (year == null) return '';
    final y = '${e ? 'FY' : 'ปี'} ${year!.fyCode}';
    if (to == null) return y;
    if (asOf) return '$y · ${e ? 'as of' : 'ณ'} ${_d.format(to!.periodEndDate)}';
    final p = from == null || from!.id == to!.id ? periodText(to!) : '${periodText(from!)} – ${periodText(to!)}';
    return '$y · ${e ? 'period' : 'งวด'} $p (${_d.format(from?.periodStartDate ?? to!.periodStartDate)} – ${_d.format(to!.periodEndDate)})';
  }

  String branchLabel(bool e) {
    if (branches.isEmpty) return e ? 'all branches' : 'ทุกสาขา';
    final m = {for (final b in allowedBranches) b.branchId: b.branchCode};
    return '${e ? 'branch' : 'สาขา'} ${branches.map((id) => m[id] ?? '$id').join(', ')}';
  }

  String label(bool e) => '${rangeLabel(e)} · ${branchLabel(e)}';

  Map<String, dynamic> toPreset() => {'branches': branches.toList()};
  void applyPreset(Map<String, dynamic> p) {
    branches
      ..clear()
      ..addAll(((p['branches'] as List?) ?? const []).map((x) => (x as num).toInt()));
  }

  /// จำนวนรายการบัญชีที่ยังเป็นร่างในช่วงนี้ (ไม่อยู่ในยอดของรายงาน)
  Future<({int count, double debit})> pendingDrafts() async {
    try {
      final j = await glReportGet('gl_report/pending_drafts', params());
      return (count: (j['count'] as num?)?.toInt() ?? 0, debit: glNum(j['debit']));
    } catch (_) {
      return (count: 0, debit: 0.0);
    }
  }
}

/// การ์ด "ช่วงเวลาและสาขา"
class GlRangeCard extends StatelessWidget {
  final GlRange range;
  final bool isEnglish;
  final VoidCallback onChanged;
  final int no;
  const GlRangeCard({super.key, required this.range, required this.isEnglish, required this.onChanged, this.no = 1});

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final r = range;
    InputDecoration dec() => const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8));
    Widget periodDd(PostingPeriod? v, ValueChanged<PostingPeriod> on) => DropdownButtonFormField<int>(
          isExpanded: true,
          value: v?.id,
          decoration: dec(),
          style: Theme.of(context).textTheme.bodyMedium!.copyWith(fontSize: 12.5, color: Colors.black87),
          items: [
            for (final p in r.periods)
              DropdownMenuItem(value: p.id, child: Text('${p.periodName} ${DateFormat('dd/MM').format(p.periodEndDate)}', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (id) {
            final p = r.periods.where((x) => x.id == id).firstOrNull;
            if (p != null) on(p);
          },
        );
    final ab = r.allowedBranches;
    return ReportFilterCard(no: no, title: e ? 'Period and branch' : 'ช่วงเวลาและสาขา', color: ImKit.gDoc, children: [
      ReportLabel(e ? 'Fiscal year' : 'ปีบัญชี'),
      DropdownButtonFormField<int>(
        isExpanded: true,
        value: r.year?.id,
        decoration: dec(),
        style: Theme.of(context).textTheme.bodyMedium!.copyWith(fontSize: 12.5, color: Colors.black87),
        items: [
          for (final y in r.years)
            DropdownMenuItem(
                value: y.id,
                child: Text('${y.fyCode} (${DateFormat('dd/MM/yyyy').format(y.yearStartDate)} – ${DateFormat('dd/MM/yyyy').format(y.yearEndDate)})', overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (id) async {
          final y = r.years.where((x) => x.id == id).firstOrNull;
          if (y == null) return;
          await r.setYear(y);
          onChanged();
        },
      ),
      if (r.asOf) ...[
        ReportLabel(e ? 'As of end of period' : 'ณ สิ้นงวด'),
        periodDd(r.to, (p) {
          r.to = p;
          r.from = p;
          onChanged();
        }),
      ] else ...[
        ReportLabel(e ? 'Period from – to' : 'งวด ตั้งแต่ – ถึง'),
        Row(children: [
          Expanded(child: periodDd(r.from, (p) {
            r.from = p;
            if (r.to != null && r.to!.periodNumber < p.periodNumber) r.to = p;
            onChanged();
          })),
          const SizedBox(width: 6),
          Expanded(child: periodDd(r.to, (p) {
            r.to = p;
            if (r.from != null && r.from!.periodNumber > p.periodNumber) r.from = p;
            onChanged();
          })),
        ]),
      ],
      if (ab.isNotEmpty) ...[
        ReportLabel(e ? 'Branch (choose several)' : 'สาขา (เลือกได้หลายสาขา)'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          ReportChip(e ? 'All branches' : 'ทุกสาขา', r.branches.isEmpty, () {
            r.branches.clear();
            onChanged();
          }),
          for (final b in ab)
            Tooltip(
              message: b.branchNameThai,
              child: ReportChip(b.branchCode, r.branches.contains(b.branchId), () {
                r.branches.contains(b.branchId) ? r.branches.remove(b.branchId) : r.branches.add(b.branchId);
                onChanged();
              }),
            ),
        ]),
      ],
    ]);
  }
}

/// ช่องเลือกรหัสบัญชีของช่วง (ตั้งแต่/ถึง) — กดเพื่อค้นหา, x เพื่อล้าง
class GlAccountRangeField extends StatelessWidget {
  final String label;
  final Account? value;
  final VoidCallback onPick;
  final VoidCallback onClear;
  const GlAccountRangeField({super.key, required this.label, required this.value, required this.onPick, required this.onClear});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onPick,
        child: InputDecorator(
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            suffixIcon: value == null ? const Icon(Icons.search, size: 16) : InkWell(onTap: onClear, child: const Icon(Icons.close, size: 16)),
            suffixIconConstraints: const BoxConstraints(minWidth: 26, minHeight: 20),
          ),
          child: Text(value?.accountCode ?? label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: value == null ? ImKit.ink3 : null)),
        ),
      );
}

/// ค้นหาบัญชีสำหรับช่วงรหัส (ทุกบัญชีรวมหัวบัญชี — เป็นช่วงของรายงาน ไม่ใช่การลงรายการ)
class GlAccountPickDialog extends StatefulWidget {
  final List<Account> accounts;
  final Map<int, int> level;
  final bool isEnglish;
  const GlAccountPickDialog({super.key, required this.accounts, required this.level, required this.isEnglish});

  @override
  State<GlAccountPickDialog> createState() => GlAccountPickDialogState();
}

class GlAccountPickDialogState extends State<GlAccountPickDialog> {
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

/// หน้าต่างรายการเคลื่อนไหวของบัญชีในช่วงเดียวกับรายงาน (ใช้ API บัญชีแยกประเภท) — งบทดลอง / งบกำไรขาดทุน / งบดุล
class GlAccountDrillDialog extends StatefulWidget {
  final int accountId;
  final String title;
  final bool creditNormal; // ยอดดุลปกติด้านเครดิต → แสดงคงเหลือเป็นบวกเมื่อเครดิตมากกว่า
  final Map<String, String> params;
  final String rangeLabel;
  final bool isEnglish;
  const GlAccountDrillDialog(
      {super.key, required this.accountId, required this.title, this.creditNormal = false, required this.params, required this.rangeLabel, required this.isEnglish});

  @override
  State<GlAccountDrillDialog> createState() => _GlAccountDrillDialogState();
}

class _GlAccountDrillDialogState extends State<GlAccountDrillDialog> {
  bool _loading = true;
  String? _error;
  double _open = 0;
  List<Map<String, dynamic>> _tx = [];
  final _money = NumberFormat('#,##0.00');

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final p = {...widget.params, 'account_id': '${widget.accountId}'};
      final beg = await glReportGet('gl_report_beginning_balance', p) as List;
      final tx = await glReportGet('gl_general_ledger', p) as List;
      var o = 0.0;
      for (final b in beg) {
        o += glNum(b['amount_dr']) - glNum(b['amount_cr']);
      }
      if (!mounted) return;
      setState(() {
        _open = o;
        _tx = tx.map((x) => Map<String, dynamic>.from(x as Map)).toList()
          ..sort((a, b) => '${a['doc_date']}${a['doc_no']}'.compareTo('${b['doc_date']}${b['doc_no']}'));
        _loading = false;
      });
    } catch (ex) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = ex.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.isEnglish;
    final th = ScreenTheme.of(context);
    final cr = widget.creditNormal;
    String bal(double v) => _money.format(cr ? -v : v);
    final df = DateFormat('dd/MM/yyyy');
    var run = _open;
    double dr = 0, crs = 0;
    final rows = <TableRow>[];
    Widget c(String s, {bool right = false, bool b = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Text(s, textAlign: right ? TextAlign.right : TextAlign.left, style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null, color: color)));
    for (final t in _tx) {
      final d = glNum(t['debit_lc']), k = glNum(t['credit_lc']);
      run += d - k;
      dr += d;
      crs += k;
      final dt = parseLocalDateNullable(t['doc_date']);
      rows.add(TableRow(decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))), children: [
        c(dt == null ? '' : df.format(dt)),
        c('${t['doc_code'] ?? ''} ${t['doc_no'] ?? ''}'.trim(), color: th.ink),
        c('${t['description'] ?? ''}'),
        c(d == 0 ? '' : _money.format(d), right: true),
        c(k == 0 ? '' : _money.format(k), right: true),
        c(bal(run), right: true),
      ]));
    }
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
      title: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: th.ink)),
            Text('${e ? 'Movements' : 'รายการเคลื่อนไหว'} · ${widget.rangeLabel}', style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
          ]),
        ),
        IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
      ]),
      content: SizedBox(
        width: 900,
        height: 520,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
                : SingleChildScrollView(
                    child: Table(
                      columnWidths: const {0: FixedColumnWidth(90), 1: FixedColumnWidth(140), 2: FlexColumnWidth(), 3: FixedColumnWidth(115), 4: FixedColumnWidth(115), 5: FixedColumnWidth(125)},
                      children: [
                        TableRow(decoration: const BoxDecoration(color: Color(0xFFF6F8FA)), children: [
                          c(e ? 'Date' : 'วันที่', b: true),
                          c(e ? 'Document' : 'เลขที่', b: true),
                          c(e ? 'Description' : 'คำอธิบาย', b: true),
                          c(e ? 'Debit' : 'เดบิต', right: true, b: true),
                          c(e ? 'Credit' : 'เครดิต', right: true, b: true),
                          c(e ? 'Balance' : 'คงเหลือ', right: true, b: true),
                        ]),
                        TableRow(children: [c(''), c(''), c(e ? 'Opening balance' : 'ยอดยกมา', b: true), c(''), c(''), c(bal(_open), right: true, b: true)]),
                        ...rows,
                        if (_tx.isEmpty) TableRow(children: [c(''), c(''), c(e ? 'No posted entries in this range' : 'ไม่มีรายการที่ผ่านรายการในช่วงนี้', color: ImKit.ink3), c(''), c(''), c('')]),
                        TableRow(decoration: BoxDecoration(color: th.soft), children: [
                          c(''),
                          c(''),
                          c(e ? 'Total / closing balance' : 'รวม / ยอดยกไป', b: true, color: th.ink),
                          c(_money.format(dr), right: true, b: true),
                          c(_money.format(crs), right: true, b: true),
                          c(bal(run), right: true, b: true, color: th.ink),
                        ]),
                      ],
                    ),
                  ),
      ),
    );
  }
}
