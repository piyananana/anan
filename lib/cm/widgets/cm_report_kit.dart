// lib/cm/widgets/cm_report_kit.dart — ชิ้นส่วนรายงาน CM (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 1)
//   ใช้ส่วนกลางของรายงาน AR ที่ไม่ขึ้นกับลูกค้า (ArCol/ArRow/ArReportResult/ArDateField/ArDateRangeCard/arNum…) ร่วมกัน
//   ไฟล์นี้มีเฉพาะส่วนของบัญชีเงินฝาก/เงินสดย่อย:
//   - cmReportGet: เรียก /api/cm
//   - CmFilter + CmFilterCard: ตัวกรองบัญชีมาตรฐาน (ช่วงรหัส หลายบัญชี ประเภท ธนาคาร หลายสาขา สกุลเงิน) — backend utils/cmReportFilter.js
//   - showCmAccountMovement: หน้าต่างรายการเคลื่อนไหวของบัญชี (ยอดยกมา + รายการ + คงเหลือ)
//   - cmPendingDrafts: ธุรกรรม CM ที่ยังเป็นร่างในช่วง (ไม่อยู่ในยอด)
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
import '../models/cm_bank_account.dart';
import '../services/cm_bank_account_service.dart';

export '../../ar/widgets/ar_report_kit.dart'
    show ArCol, ArFmt, ArRow, ArRowKind, ArReportResult, ArReportResultState, ArDateField, ArDateRangeCard, ArLookup, arNum, arMoney, arDmy, arYmd, arDate, arFmt;

/// GET จาก /api/cm พร้อม query — คืน JSON ที่ decode แล้ว
Future<dynamic> cmReportGet(String path, Map<String, String> params) async {
  final headers = await AuthService().getAuthHeader();
  final uri = Uri.parse('${AppConfig.apiCm}/$path').replace(queryParameters: params.isEmpty ? null : params);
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

/// ธุรกรรม CM ที่ยังเป็นร่างในช่วง (ไม่อยู่ในยอดของรายงาน)
Future<({int count, double amount})> cmPendingDrafts(Map<String, String> params) async {
  try {
    final j = await cmReportGet('cm_report/pending_drafts', params);
    return (count: (j['count'] as num?)?.toInt() ?? 0, amount: arNum(j['amount']));
  } catch (_) {
    return (count: 0, amount: 0.0);
  }
}

String cmTypeName(String t, bool e) => t == 'PETTY_CASH' ? (e ? 'Petty cash' : 'เงินสดย่อย') : (e ? 'Bank' : 'ธนาคาร');

// ─── ตัวกรองบัญชีมาตรฐาน ──────────────────────────────────────────────────────
class CmFilter {
  final codeFrom = TextEditingController();
  final codeTo = TextEditingController();
  final Set<int> accounts = {};
  final Set<String> types = {}; // BANK / PETTY_CASH — ว่าง = ทั้งสองประเภท
  final Set<int> banks = {};
  final Set<int> branches = {};
  final Set<String> currencies = {};

  static List<CmBankAccount> accountList = [];
  static List<ArLookup> bankList = [];
  static List<String> currencyList = [];
  static String baseCurrency = '';
  static bool _loaded = false;

  List<UserBranch> get allowedBranches => AuthService().allowedBranches;

  static Future<void> loadLookups({bool force = false}) async {
    if (_loaded && !force) return;
    try {
      accountList = (await CmBankAccountService().fetchRows()).where((a) => a.isActive && a.id != null).toList()..sort((a, b) => a.accountCode.compareTo(b.accountCode));
    } catch (_) {}
    final banks = <int, ArLookup>{};
    for (final a in accountList) {
      if (a.bankId != null) banks[a.bankId!] = ArLookup(a.bankId!, a.bankShortName ?? a.bankCode ?? '', a.bankNameTh ?? '', a.bankNameEn ?? '');
    }
    bankList = banks.values.toList()..sort((a, b) => a.code.compareTo(b.code));
    try {
      final cur = await CurrencyService().fetchActiveRows();
      currencyList = [for (final c in cur) c.currencyCode];
      baseCurrency = [for (final c in cur) if (c.baseCurrencyFlag == true) c.currencyCode].firstOrNull ?? '';
    } catch (_) {}
    _loaded = true;
  }

  void dispose() {
    codeFrom.dispose();
    codeTo.dispose();
  }

  Map<String, String> params({bool branch = true, bool currency = true}) => {
        if (codeFrom.text.trim().isNotEmpty) 'account_code_from': codeFrom.text.trim(),
        if (codeTo.text.trim().isNotEmpty) 'account_code_to': codeTo.text.trim(),
        if (accounts.isNotEmpty) 'bank_account_ids': accounts.join(','),
        if (types.length == 1) 'cm_types': types.first,
        if (banks.isNotEmpty) 'bank_ids': banks.join(','),
        if (branch && branches.isNotEmpty) 'branch_ids': branches.join(','),
        if (currency && currencies.isNotEmpty) 'currency_codes': currencies.join(','),
      };

  String label(bool e) {
    final all = e ? 'All' : 'ทั้งหมด';
    final f = codeFrom.text.trim(), t = codeTo.text.trim();
    return <String>[
      '${e ? 'Account' : 'บัญชี'}: ${accounts.isNotEmpty ? accountList.where((a) => accounts.contains(a.id)).map((a) => a.accountCode).join(', ') : (f.isEmpty && t.isEmpty ? all : '${f.isEmpty ? all : f} - ${t.isEmpty ? all : t}')}',
      '${e ? 'Type' : 'ประเภท'}: ${types.length == 1 ? cmTypeName(types.first, e) : all}',
      if (banks.isNotEmpty) '${e ? 'Bank' : 'ธนาคาร'}: ${bankList.where((b) => banks.contains(b.id)).map((b) => b.code).join(', ')}',
      if (branches.isNotEmpty) '${e ? 'Branch' : 'สาขา'}: ${allowedBranches.where((b) => branches.contains(b.branchId)).map((b) => b.branchCode).join(', ')}',
      if (currencies.isNotEmpty) '${e ? 'Currency' : 'สกุลเงิน'}: ${currencies.join(', ')}',
    ].join('  |  ');
  }

  Map<String, dynamic> toPreset() => {
        'cf': codeFrom.text,
        'ct': codeTo.text,
        'acc': accounts.toList(),
        'types': types.toList(),
        'banks': banks.toList(),
        'branches': branches.toList(),
        'cur': currencies.toList(),
      };

  void applyPreset(Map<String, dynamic> p) {
    codeFrom.text = '${p['cf'] ?? ''}';
    codeTo.text = '${p['ct'] ?? ''}';
    void ints(Set<int> s, String k) => s
      ..clear()
      ..addAll(((p[k] as List?) ?? const []).map((x) => (x as num).toInt()));
    void strs(Set<String> s, String k) => s
      ..clear()
      ..addAll(((p[k] as List?) ?? const []).map((x) => '$x'));
    ints(accounts, 'acc');
    strs(types, 'types');
    ints(banks, 'banks');
    ints(branches, 'branches');
    strs(currencies, 'cur');
  }
}

/// เลือกบัญชี (ค้นหารหัส/ชื่อ/เลขที่บัญชี) — คืนรหัสบัญชี
Future<String?> cmPickAccount(BuildContext context, bool e) async {
  final ctrl = TextEditingController();
  var shown = CmFilter.accountList;
  String label(CmBankAccount a) => '${a.accountCode}  ${e && (a.accountNameEn ?? '').isNotEmpty ? a.accountNameEn : a.accountNameTh}  ${a.accountNumber ?? ''}';
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text(e ? 'Select account' : 'เลือกบัญชี'),
        content: SizedBox(
          width: 520,
          height: 440,
          child: Column(children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: InputDecoration(hintText: e ? 'Search code / name / account no.' : 'ค้นหา รหัส / ชื่อ / เลขที่บัญชี', prefixIcon: const Icon(Icons.search), border: const OutlineInputBorder(), isDense: true),
              onChanged: (q) => setD(() {
                final s = q.trim().toLowerCase();
                shown = CmFilter.accountList.where((a) => '${a.accountCode} ${a.accountNameTh} ${a.accountNameEn ?? ''} ${a.accountNumber ?? ''}'.toLowerCase().contains(s)).toList();
              }),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text(e ? 'No accounts found' : 'ไม่พบบัญชี'))
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (_, i) => ListTile(
                          dense: true,
                          title: Text(label(shown[i])),
                          subtitle: Text(cmTypeName(shown[i].cmType, e), style: const TextStyle(fontSize: 11)),
                          onTap: () => Navigator.pop(ctx, shown[i].accountCode)),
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

class CmFilterCard extends StatelessWidget {
  final CmFilter filter;
  final int no;
  final bool isEnglish;
  final VoidCallback onChanged;
  final bool showBranch, showCurrency;
  const CmFilterCard({super.key, required this.filter, required this.no, required this.isEnglish, required this.onChanged, this.showBranch = true, this.showCurrency = true});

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
              final code = await cmPickAccount(context, isEnglish);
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
    Widget chips<T>(Set<T> sel, List<(T, String, String)> items) => Wrap(spacing: 4, runSpacing: 4, children: [
          ReportChip(e ? 'All' : 'ทั้งหมด', sel.isEmpty, () {
            sel.clear();
            onChanged();
          }),
          for (final x in items)
            Tooltip(
              message: x.$3,
              child: ReportChip(x.$2, sel.contains(x.$1), () {
                sel.contains(x.$1) ? sel.remove(x.$1) : sel.add(x.$1);
                onChanged();
              }),
            ),
        ]);
    return ReportFilterCard(no: no, title: e ? 'Accounts' : 'บัญชี', color: ImKit.gParty, children: [
      ReportLabel(e ? 'Account code from – to' : 'รหัสบัญชี ตั้งแต่ – ถึง'),
      Row(children: [Expanded(child: _code(context, f.codeFrom, e ? 'From' : 'ตั้งแต่')), const SizedBox(width: 6), Expanded(child: _code(context, f.codeTo, e ? 'To' : 'ถึง'))]),
      ReportLabel(e ? 'Type' : 'ประเภท'),
      Wrap(spacing: 4, runSpacing: 4, children: [
        ReportChip(e ? 'All' : 'ทั้งหมด', f.types.isEmpty, () {
          f.types.clear();
          onChanged();
        }),
        for (final t in const ['BANK', 'PETTY_CASH'])
          ReportChip(cmTypeName(t, e), f.types.contains(t), () {
            f.types.contains(t) ? f.types.remove(t) : f.types.add(t);
            if (f.types.length == 2) f.types.clear();
            onChanged();
          }),
      ]),
      if (CmFilter.accountList.length > 1) ...[
        ReportLabel(e ? 'Specific accounts' : 'เลือกเฉพาะบัญชี'),
        chips<int>(f.accounts, [
          for (final a in CmFilter.accountList.where((a) => f.types.isEmpty || f.types.contains(a.cmType)))
            (a.id!, a.accountCode, '${a.accountNameTh} ${a.accountNumber ?? ''}'),
        ]),
      ],
      if (CmFilter.bankList.length > 1) ...[
        ReportLabel(e ? 'Bank' : 'ธนาคาร'),
        chips<int>(f.banks, [for (final b in CmFilter.bankList) (b.id, b.code, b.label(e))]),
      ],
      if (showBranch && ab.isNotEmpty) ...[
        ReportLabel(e ? 'Branch of the account (your branches)' : 'สาขาของบัญชี (เฉพาะที่มีสิทธิ์)'),
        chips<int>(f.branches, [for (final b in ab) (b.branchId, b.branchCode, b.branchNameThai)]),
      ],
      if (showCurrency && CmFilter.currencyList.length > 1) ...[
        ReportLabel(e ? 'Account currency' : 'สกุลเงินของบัญชี'),
        chips<String>(f.currencies, [for (final c in CmFilter.currencyList) (c, c, c)]),
      ],
    ]);
  }
}

// ─── หน้าต่างรายการเคลื่อนไหวของบัญชี ───────────────────────────────────────────
Future<void> showCmAccountMovement(BuildContext context, {required int accountId, required String code, required String name, required DateTime from, required DateTime to, required bool isEnglish}) =>
    showDialog(context: context, builder: (_) => _CmMovementDialog(accountId: accountId, code: code, name: name, from: from, to: to, isEnglish: isEnglish));

class _CmMovementDialog extends StatefulWidget {
  final int accountId;
  final String code, name;
  final DateTime from, to;
  final bool isEnglish;
  const _CmMovementDialog({required this.accountId, required this.code, required this.name, required this.from, required this.to, required this.isEnglish});

  @override
  State<_CmMovementDialog> createState() => _CmMovementDialogState();
}

class _CmMovementDialogState extends State<_CmMovementDialog> {
  late DateTime _from = widget.from, _to = widget.to;
  Map<String, dynamic>? _a;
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
      final j = await cmReportGet('cm_report/bank_transactions', {'date_from': arYmd.format(_from), 'date_to': arYmd.format(_to), 'bank_account_ids': '${widget.accountId}'});
      final l = (j['accounts'] as List? ?? const []);
      if (!mounted) return;
      setState(() {
        _a = l.isEmpty ? null : Map<String, dynamic>.from(l.first as Map);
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
    final txns = [for (final t in (_a?['transactions'] as List? ?? const [])) Map<String, dynamic>.from(t as Map)];
    Widget row(List<String> c, {bool b = false, Color? bg}) => Container(
          color: bg,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(children: [
            SizedBox(width: 90, child: Text(c[0], style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null))),
            SizedBox(width: 140, child: Text(c[1], overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: b ? FontWeight.w600 : null))),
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
                          row([e ? 'Date' : 'วันที่', e ? 'Doc no.' : 'เลขที่', e ? 'Description / cheque' : 'คำอธิบาย / เช็ค', e ? 'In' : 'รับ', e ? 'Out' : 'จ่าย', e ? 'Balance' : 'คงเหลือ'],
                              b: true, bg: const Color(0xFFF6F8FA)),
                          row(['', '', e ? 'Opening balance' : 'ยอดยกมา', '', '', arMoney.format(arNum(_a?['opening_balance']))], b: true, bg: const Color(0xFFF3F5F6)),
                          Expanded(
                            child: txns.isEmpty
                                ? Center(child: Text(e ? 'No items in this period' : 'ไม่มีรายการในช่วงนี้', style: const TextStyle(color: ImKit.ink3)))
                                : ListView(children: [
                                    for (final t in txns)
                                      row([
                                        arDate(t['record_date']),
                                        '${t['doc_no'] ?? ''}',
                                        [
                                          if ('${t['source'] ?? ''}'.isNotEmpty) '[${t['source']}]',
                                          '${t['description'] ?? ''}',
                                          if ('${t['check_no'] ?? ''}'.isNotEmpty) '${e ? 'chq' : 'เช็ค'} ${t['check_no']}',
                                        ].join(' '),
                                        m(arNum(t['credit_amount'])),
                                        m(arNum(t['debit_amount'])),
                                        arMoney.format(arNum(t['running_balance'])),
                                      ]),
                                  ]),
                          ),
                          row(['', '', e ? 'Total / closing balance' : 'รวม / ยอดคงเหลือ', arMoney.format(arNum(_a?['total_credit'])), arMoney.format(arNum(_a?['total_debit'])), arMoney.format(arNum(_a?['closing_balance']))],
                              b: true, bg: const Color(0xFFF6F8FA)),
                        ]),
            ),
          ),
        ]),
      ),
    );
  }
}
