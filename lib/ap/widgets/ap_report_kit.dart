// lib/ap/widgets/ap_report_kit.dart — ชิ้นส่วนรายงาน AP (user 2026-12-02, project_ap_redesign_parts ส่วนที่ 1)
//   ใช้ส่วนกลางของรายงาน AR ที่ไม่ขึ้นกับลูกค้า (ArCol/ArRow/ArReportResult/ArDateField/ArDateRangeCard/arNum…) ร่วมกัน
//   ไฟล์นี้มีเฉพาะส่วนของผู้ขาย:
//   - apReportGet: เรียก /api/ap
//   - ApFilter + ApFilterCard: ตัวกรองผู้ขายมาตรฐาน (ช่วงรหัส หลายกลุ่ม ประเภทผู้ขาย หลายสาขา สกุลเงิน) — backend utils/apReportFilter.js
//   - showApVendorMovement: หน้าต่างรายการเคลื่อนไหวของผู้ขาย (ยอดยกมา + เอกสาร + คงเหลือ)
//   - apPendingDrafts: เอกสาร AP ที่ยังเป็นร่างในช่วง (ไม่อยู่ในยอด)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import '../../ar/widgets/ar_report_kit.dart';
import '../../cd/services/cd_currency_service.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/models/sa_user_branch.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../services/ap_vendor_group_service.dart';
import '../services/ap_vendor_service.dart';

export '../../ar/widgets/ar_report_kit.dart'
    show ArCol, ArFmt, ArRow, ArRowKind, ArReportResult, ArReportResultState, ArDateField, ArDateRangeCard, ArLookup, arNum, arMoney, arDmy, arYmd, arDate, arFmt;

/// GET จาก /api/ap พร้อม query — คืน JSON ที่ decode แล้ว
Future<dynamic> apReportGet(String path, Map<String, String> params) async {
  final headers = await AuthService().getAuthHeader();
  final uri = Uri.parse('${AppConfig.apiAp}/$path').replace(queryParameters: params.isEmpty ? null : params);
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

/// เอกสาร AP ที่ยังเป็นร่างในช่วง (ไม่อยู่ในยอดของรายงาน)
Future<({int count, double amount})> apPendingDrafts(Map<String, String> params) async {
  try {
    final j = await apReportGet('ap_report/pending_drafts', params);
    return (count: (j['count'] as num?)?.toInt() ?? 0, amount: arNum(j['amount']));
  } catch (_) {
    return (count: 0, amount: 0.0);
  }
}

// ─── ตัวกรองผู้ขายมาตรฐาน ───────────────────────────────────────────────────
class ApFilter {
  final codeFrom = TextEditingController();
  final codeTo = TextEditingController();
  final Set<int> groups = {};
  final Set<String> types = {}; // juristic / individual — ว่าง = ทั้งหมด
  final Set<int> branches = {};
  final Set<String> currencies = {};

  static List<ArLookup> vendors = [];
  static List<ArLookup> groupList = [];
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
      safe(() => ApVendorService().fetchRows()),
      safe(() => ApVendorGroupService().fetchRows()),
      safe(() => CurrencyService().fetchActiveRows()),
    ]);
    vendors = [
      for (final v in res[0] as List)
        if (v.id != null) ArLookup(v.id!, v.vendorCode, v.vendorNameTh, v.vendorNameEn ?? ''),
    ]..sort((a, b) => a.code.compareTo(b.code));
    groupList = [for (final g in res[1] as List) if (g.id != null) ArLookup(g.id!, g.groupCode, g.groupNameThai, g.groupNameEng)];
    currencyList = [for (final c in res[2] as List) c.currencyCode as String];
    baseCurrency = [for (final c in res[2] as List) if (c.baseCurrencyFlag == true) c.currencyCode as String].firstOrNull ?? '';
    _loaded = true;
  }

  void dispose() {
    codeFrom.dispose();
    codeTo.dispose();
  }

  Map<String, String> params({bool branch = true, bool currency = true, bool group = true, bool type = true}) => {
        if (codeFrom.text.trim().isNotEmpty) 'vendor_code_from': codeFrom.text.trim(),
        if (codeTo.text.trim().isNotEmpty) 'vendor_code_to': codeTo.text.trim(),
        if (group && groups.isNotEmpty) 'vendor_group_id': groups.join(','),
        if (type && types.length == 1) 'vendor_types': types.first,
        if (branch && branches.isNotEmpty) 'branch_ids': branches.join(','),
        if (currency && currencies.isNotEmpty) 'currency_codes': currencies.join(','),
      };

  static String typeName(String t, bool e) => t == 'individual' ? (e ? 'Individual' : 'บุคคลธรรมดา') : (e ? 'Juristic person' : 'นิติบุคคล');

  String label(bool e, {bool branch = true, bool currency = true}) {
    final all = e ? 'All' : 'ทั้งหมด';
    final f = codeFrom.text.trim(), t = codeTo.text.trim();
    final parts = <String>[
      '${e ? 'Vendor' : 'ผู้ขาย'}: ${f.isEmpty && t.isEmpty ? all : '${f.isEmpty ? all : f} - ${t.isEmpty ? all : t}'}',
      if (groups.isNotEmpty) '${e ? 'Group' : 'กลุ่ม'}: ${groupList.where((g) => groups.contains(g.id)).map((g) => g.code).join(', ')}',
      if (types.length == 1) '${e ? 'Type' : 'ประเภท'}: ${typeName(types.first, e)}',
      if (branch) '${e ? 'Branch' : 'สาขา'}: ${branches.isEmpty ? all : allowedBranches.where((b) => branches.contains(b.branchId)).map((b) => b.branchCode).join(', ')}',
      if (currency && currencies.isNotEmpty) '${e ? 'Currency' : 'สกุลเงิน'}: ${currencies.join(', ')}',
    ];
    return parts.join('  |  ');
  }

  Map<String, dynamic> toPreset() => {
        'cf': codeFrom.text,
        'ct': codeTo.text,
        'groups': groups.toList(),
        'types': types.toList(),
        'branches': branches.toList(),
        'cur': currencies.toList(),
      };

  void applyPreset(Map<String, dynamic> p) {
    codeFrom.text = '${p['cf'] ?? ''}';
    codeTo.text = '${p['ct'] ?? ''}';
    groups
      ..clear()
      ..addAll(((p['groups'] as List?) ?? const []).map((x) => (x as num).toInt()));
    types
      ..clear()
      ..addAll(((p['types'] as List?) ?? const []).map((x) => '$x'));
    branches
      ..clear()
      ..addAll(((p['branches'] as List?) ?? const []).map((x) => (x as num).toInt()));
    currencies
      ..clear()
      ..addAll(((p['cur'] as List?) ?? const []).map((x) => '$x'));
  }
}

/// เลือกผู้ขาย (ค้นหารหัส/ชื่อ) — คืนรหัสผู้ขาย
Future<String?> apPickVendor(BuildContext context, bool e) async {
  final ctrl = TextEditingController();
  var shown = ApFilter.vendors;
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text(e ? 'Select vendor' : 'เลือกผู้ขาย'),
        content: SizedBox(
          width: 520,
          height: 440,
          child: Column(children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: InputDecoration(hintText: e ? 'Search code / name' : 'ค้นหา รหัส / ชื่อผู้ขาย', prefixIcon: const Icon(Icons.search), border: const OutlineInputBorder(), isDense: true),
              onChanged: (q) => setD(() {
                final s = q.trim().toLowerCase();
                shown = ApFilter.vendors.where((c) => '${c.code} ${c.name} ${c.nameEn}'.toLowerCase().contains(s)).toList();
              }),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text(e ? 'No vendors found' : 'ไม่พบผู้ขาย'))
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

class ApFilterCard extends StatelessWidget {
  final ApFilter filter;
  final int no;
  final bool isEnglish;
  final VoidCallback onChanged;
  final bool showBranch, showCurrency, showGroup, showType;
  const ApFilterCard(
      {super.key,
      required this.filter,
      required this.no,
      required this.isEnglish,
      required this.onChanged,
      this.showBranch = true,
      this.showCurrency = true,
      this.showGroup = true,
      this.showType = true});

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
              final code = await apPickVendor(context, isEnglish);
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
    return ReportFilterCard(no: no, title: e ? 'Vendors' : 'ผู้ขาย', color: ImKit.gParty, children: [
      ReportLabel(e ? 'Vendor code from – to' : 'รหัสผู้ขาย ตั้งแต่ – ถึง'),
      Row(children: [Expanded(child: _code(context, f.codeFrom, e ? 'From' : 'ตั้งแต่')), const SizedBox(width: 6), Expanded(child: _code(context, f.codeTo, e ? 'To' : 'ถึง'))]),
      if (showGroup && ApFilter.groupList.isNotEmpty) ...[
        ReportLabel(e ? 'Vendor group' : 'กลุ่มผู้ขาย'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          ReportChip(e ? 'All' : 'ทั้งหมด', f.groups.isEmpty, () {
            f.groups.clear();
            onChanged();
          }),
          for (final g in ApFilter.groupList)
            Tooltip(
              message: g.label(e),
              child: ReportChip(g.code, f.groups.contains(g.id), () {
                f.groups.contains(g.id) ? f.groups.remove(g.id) : f.groups.add(g.id);
                onChanged();
              }),
            ),
        ]),
      ],
      if (showType) ...[
        ReportLabel(e ? 'Vendor type' : 'ประเภทผู้ขาย'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          ReportChip(e ? 'All' : 'ทั้งหมด', f.types.isEmpty, () {
            f.types.clear();
            onChanged();
          }),
          for (final t in const ['juristic', 'individual'])
            ReportChip(ApFilter.typeName(t, e), f.types.contains(t), () {
              f.types.contains(t) ? f.types.remove(t) : f.types.add(t);
              if (f.types.length == 2) f.types.clear();
              onChanged();
            }),
        ]),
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
      if (showCurrency && ApFilter.currencyList.length > 1) ...[
        ReportLabel(e ? 'Document currency' : 'สกุลเงินเอกสาร'),
        Wrap(spacing: 4, runSpacing: 4, children: [
          ReportChip(e ? 'All' : 'ทั้งหมด', f.currencies.isEmpty, () {
            f.currencies.clear();
            onChanged();
          }),
          for (final c in ApFilter.currencyList)
            ReportChip(c, f.currencies.contains(c), () {
              f.currencies.contains(c) ? f.currencies.remove(c) : f.currencies.add(c);
              onChanged();
            }),
        ]),
      ],
    ]);
  }
}

// ─── หน้าต่างรายการเคลื่อนไหวของผู้ขาย ───────────────────────────────────────────
Future<void> showApVendorMovement(BuildContext context, {required String code, required String name, required DateTime from, required DateTime to, required bool isEnglish}) =>
    showDialog(context: context, builder: (_) => _ApMovementDialog(code: code, name: name, from: from, to: to, isEnglish: isEnglish));

class _ApMovementDialog extends StatefulWidget {
  final String code, name;
  final DateTime from, to;
  final bool isEnglish;
  const _ApMovementDialog({required this.code, required this.name, required this.from, required this.to, required this.isEnglish});

  @override
  State<_ApMovementDialog> createState() => _ApMovementDialogState();
}

class _ApMovementDialogState extends State<_ApMovementDialog> {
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
      final j = await apReportGet('ap_movement_report', {
        'date_from': arYmd.format(_from),
        'date_to': arYmd.format(_to),
        'vendor_code_from': widget.code,
        'vendor_code_to': widget.code,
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
                                          '${(e && '${t['doc_name_eng'] ?? ''}'.isNotEmpty ? t['doc_name_eng'] : t['doc_name_thai']) ?? ''}',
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
