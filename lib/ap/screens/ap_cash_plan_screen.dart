import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../services/ap_cash_plan_service.dart';

/// แผนการจ่ายและเงินสด — เฟส 4 การจ่ายชำระใหม่ (2026-12-26)
///   ยอดที่ต้องจ่าย (ใบขออนุมัติจ่ายที่ยังไม่จ่าย + ใบตั้งหนี้ที่ยังไม่เข้ารอบ) และยอดที่คาดว่าจะรับจากลูกหนี้
///   รายสัปดาห์ 4-12 สัปดาห์ เทียบกับยอดเงินในบัญชีธนาคารที่เลือก → ยอดคงเหลือคาดการณ์ต่อสัปดาห์
class ApCashPlanScreen extends StatefulWidget {
  const ApCashPlanScreen({super.key});

  @override
  State<ApCashPlanScreen> createState() => _ApCashPlanScreenState();
}

class _ApCashPlanScreenState extends State<ApCashPlanScreen> with ImMasterKit {
  final _svc = ApCashPlanService();
  static final _money = NumberFormat('#,##0.00');
  static final _short = DateFormat('dd/MM');
  static final _dFmt = DateFormat('dd/MM/yyyy');

  bool _isEnglish = false;
  bool _loading = true;
  int _weeks = 8;
  bool _includeAr = true;
  List<int> _accountIds = []; // ว่าง = ทุกบัญชี
  Map<String, dynamic> _data = const {};

  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  double _n(dynamic v) => double.tryParse('${v ?? 0}') ?? 0;
  String _d(dynamic v) {
    final t = v == null ? null : DateTime.tryParse('$v');
    return t == null ? '' : _dFmt.format(t);
  }

  List<Map<String, dynamic>> _list(String k) => [for (final x in (_data[k] as List? ?? const [])) x as Map<String, dynamic>];

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final d = await _svc.fetchCashPlan(weeks: _weeks, accountIds: _accountIds, includeAr: _includeAr);
      if (mounted) setState(() => _data = d);
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$err'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _bucketLabel(Map<String, dynamic> b) {
    if (b['key'] == 'overdue') return _isEnglish ? 'Overdue' : 'เกินกำหนด';
    final f = DateTime.tryParse('${b['from']}');
    final t = DateTime.tryParse('${b['to']}');
    return f == null || t == null ? '${b['key']}' : '${_short.format(f)}-${_short.format(t)}';
  }

  String _accLabel(Map<String, dynamic> a) {
    final bank = _isEnglish ? (a['bank_name_en'] ?? a['bank_name_th']) : a['bank_name_th'];
    return [a['account_code'], bank, a['account_number']].where((x) => '${x ?? ''}'.isNotEmpty).join('  ');
  }

  Future<void> _pickAccounts() async {
    final accounts = _list('accounts');
    final sel = {...(_accountIds.isEmpty ? accounts.map((a) => a['id'] as int) : _accountIds)};
    final e = _isEnglish;
    final out = await showDialog<Set<int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(e ? 'Bank accounts in the plan' : 'บัญชีธนาคารที่นับในแผน'),
          content: SizedBox(
            width: 560,
            height: 480,
            child: Column(children: [
              Row(children: [
                TextButton(onPressed: () => setD(() => sel.addAll(accounts.map((a) => a['id'] as int))), child: Text(e ? 'Select all' : 'เลือกทั้งหมด')),
                TextButton(onPressed: () => setD(sel.clear), child: Text(e ? 'Clear' : 'ไม่เลือก')),
                TextButton(
                    onPressed: () => setD(() {
                          sel
                            ..clear()
                            ..addAll(accounts.where((a) => _n(a['balance']).abs() > 0.005).map((a) => a['id'] as int));
                        }),
                    child: Text(e ? 'Only with balance' : 'เฉพาะที่มียอด')),
              ]),
              Expanded(
                child: ListView(children: [
                  for (final a in accounts)
                    CheckboxListTile(
                      dense: true,
                      value: sel.contains(a['id']),
                      onChanged: (v) => setD(() => v == true ? sel.add(a['id'] as int) : sel.remove(a['id'])),
                      title: Text(_accLabel(a), style: const TextStyle(fontSize: 13)),
                      secondary: Text(_money.format(_n(a['balance'])),
                          style: TextStyle(fontSize: 12.5, fontFamily: 'monospace', color: _n(a['balance']) < 0 ? ImKit.red : null)),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Cancel' : 'ยกเลิก')),
            ElevatedButton(onPressed: sel.isEmpty ? null : () => Navigator.pop(ctx, sel), child: Text(e ? 'Apply' : 'ใช้')),
          ],
        ),
      ),
    );
    if (out == null) return;
    _accountIds = out.length == accounts.length ? [] : out.toList();
    await _load();
  }

  void _detail(Map<String, dynamic> b, String kind, String title) {
    final items = _list('items').where((i) => i['bucket'] == b['key'] && i['kind'] == kind).toList();
    if (items.isEmpty) return;
    final e = _isEnglish;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$title · ${_bucketLabel(b)}', style: const TextStyle(fontSize: 16)),
        content: SizedBox(
          width: 760,
          height: 480,
          child: ListView(children: [
            for (final i in items)
              Container(
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: ImKit.line))),
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  SizedBox(width: 92, child: Text(_d(i['date']), style: const TextStyle(fontSize: 12.5))),
                  SizedBox(width: 130, child: Text('${i['ref'] ?? ''}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold))),
                  Expanded(
                    child: Text(
                      kind == 'RUN'
                          ? '${i['party_name']} ${e ? 'vendor(s)' : 'ผู้ขาย'} · ${i['status']}'
                          : '${i['party_code'] ?? ''} ${e && '${i['party_name_en'] ?? ''}'.isNotEmpty ? i['party_name_en'] : i['party_name'] ?? ''}',
                      style: const TextStyle(fontSize: 12.5),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(_money.format(_n(i['amount'])), style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace')),
                ]),
              ),
          ]),
        ),
        actions: [
          Text('${items.length} ${e ? 'items' : 'รายการ'} · ${_money.format(items.fold(0.0, (t, i) => t + _n(i['amount'])))}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
          const SizedBox(width: 12),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(e ? 'Close' : 'ปิด')),
        ],
      ),
    );
  }

  Widget _num(double v, {bool bold = false, Color? color, VoidCallback? onTap}) {
    final t = Text(v.abs() < 0.005 ? '-' : _money.format(v),
        textAlign: TextAlign.right,
        style: TextStyle(
            fontSize: 12.5,
            fontFamily: 'monospace',
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            color: color,
            decoration: onTap != null && v.abs() >= 0.005 ? TextDecoration.underline : null,
            decorationStyle: TextDecorationStyle.dotted));
    return onTap == null || v.abs() < 0.005 ? t : InkWell(onTap: onTap, child: t);
  }

  Widget _planCard(bool e) {
    final buckets = _list('buckets');
    Widget label(String t, {bool bold = false, Color? color}) =>
        Text(t, style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: color), overflow: TextOverflow.ellipsis);
    List<Widget> line(String title, String field, {String? kind, bool bold = false, Color? color, bool neg = false}) => [
          label(title, bold: bold, color: color),
          for (final b in buckets)
            _num(neg ? -_n(b[field]) : _n(b[field]),
                bold: bold,
                color: field == 'closing' && _n(b[field]) < 0 ? ImKit.red : color,
                onTap: kind == null ? null : () => _detail(b, kind, title)),
        ];
    return kCard(
      title: e ? 'Weekly plan' : 'แผนรายสัปดาห์',
      count: e
          ? 'tap an amount to see the documents · overdue = assumed paid/received now'
          : 'กดที่ตัวเลขเพื่อดูรายการ · คอลัมน์เกินกำหนด = สมมติว่าจ่าย/รับทันที',
      child: kTable(
        [
          KCol(e ? 'Item' : 'รายการ', 5),
          for (final b in buckets) KCol(_bucketLabel(b), 3, num: true),
        ],
        [
          line(e ? 'Opening balance' : 'ยอดยกมา', 'opening', bold: true),
          if (_includeAr) line(e ? '+ Expected from customers' : '+ คาดว่าจะรับจากลูกหนี้', 'ar_in', kind: 'AR', color: ImKit.ok),
          line(e ? '- Payment runs not paid yet' : '- ใบขออนุมัติจ่ายที่ยังไม่จ่าย', 'run_out', kind: 'RUN', neg: true),
          line(e ? '- Bills not in a run' : '- ใบตั้งหนี้ที่ยังไม่เข้ารอบ', 'ap_out', kind: 'AP', neg: true),
          // ใบลดหนี้เจ้าหนี้ที่ยังไม่ถูกหัก — จะหักในการจ่ายครั้งถัดไป จึงลดเงินออก (backend ส่ง cn เป็นยอดติดลบ)
          line(e ? '+ Vendor credit notes to deduct' : '+ ใบลดหนี้เจ้าหนี้ที่จะหักได้', 'cn', kind: 'CN', neg: true, color: ImKit.ok),
          line(e ? 'Projected balance' : 'คงเหลือคาดการณ์', 'closing', bold: true),
          line(e ? 'On hold (not counted)' : 'ระงับจ่าย (ไม่นับ)', 'held', kind: 'HOLD', color: ImKit.ink3),
        ],
        rowColors: [null, if (_includeAr) null, null, null, null, const Color(0xFFF4F7FA), null],
        minWidth: 300 + buckets.length * 110.0,
      ),
    );
  }

  Widget _filters(bool e) {
    final accounts = _list('accounts');
    final n = _accountIds.isEmpty ? accounts.length : _accountIds.length;
    return kCard(
      title: e ? 'Plan settings' : 'ตั้งค่าแผน',
      child: Wrap(spacing: 14, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text(e ? 'Weeks ahead' : 'จำนวนสัปดาห์', style: const TextStyle(fontSize: 13)),
          const SizedBox(width: 8),
          DropdownButton<int>(
            value: _weeks,
            items: [for (final w in [4, 6, 8, 12]) DropdownMenuItem(value: w, child: Text('$w', style: const TextStyle(fontSize: 13.5)))],
            onChanged: _loading
                ? null
                : (v) {
                    _weeks = v ?? _weeks;
                    _load();
                  },
          ),
        ]),
        OutlinedButton.icon(
          onPressed: _loading || accounts.isEmpty ? null : _pickAccounts,
          icon: const Icon(Icons.account_balance, size: 16),
          label: Text(_accountIds.isEmpty
              ? (e ? 'Bank accounts: all ($n)' : 'บัญชีที่นับ: ทั้งหมด ($n)')
              : (e ? 'Bank accounts: $n selected' : 'บัญชีที่นับ: เลือก $n บัญชี')),
        ),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Switch(
            value: _includeAr,
            onChanged: _loading
                ? null
                : (v) {
                    _includeAr = v;
                    _load();
                  },
          ),
          Text(e ? 'Include expected customer receipts' : 'รวมยอดที่คาดว่าจะรับจากลูกหนี้', style: const TextStyle(fontSize: 13)),
        ]),
        kNote(e
            ? 'Opening = book balance today (uncleared cheques and transfers already deducted).'
            : 'ยอดยกมา = ยอดตามบัญชีวันนี้ (หักเช็คและรายการโอนที่ยังรอเคลียร์แล้ว)'),
      ]),
    );
  }

  Widget _kpis(bool e) {
    final buckets = _list('buckets');
    if (buckets.isEmpty) return kKpis(const [], loading: _loading);
    final out = buckets.fold(0.0, (t, b) => t + _n(b['run_out']) + _n(b['ap_out']) + _n(b['cn'])); // cn ติดลบ = หักใบลดหนี้
    final inn = buckets.fold(0.0, (t, b) => t + _n(b['ar_in']));
    var low = buckets.first;
    for (final b in buckets) {
      if (_n(b['closing']) < _n(low['closing'])) low = b;
    }
    final lowV = _n(low['closing']);
    return kKpis([
      ImKpi(e ? 'Bank balance today' : 'ยอดเงินในบัญชีวันนี้', _money.format(_n(_data['opening'])),
          e ? '${_accountIds.isEmpty ? 'all' : _accountIds.length} account(s)' : '${_accountIds.isEmpty ? 'ทุก' : _accountIds.length} บัญชี'),
      ImKpi(e ? 'To pay ($_weeks wks + overdue)' : 'ต้องจ่าย ($_weeks สัปดาห์ + เกินกำหนด)', _money.format(out),
          e ? 'runs + bills not in a run - credit notes' : 'ใบขออนุมัติจ่าย + ใบตั้งหนี้ - ใบลดหนี้'),
      if (_includeAr) ImKpi(e ? 'Expected receipts' : 'คาดว่าจะรับ', _money.format(inn), e ? 'open customer invoices' : 'ใบแจ้งหนี้ลูกหนี้คงค้าง'),
      ImKpi(e ? 'Lowest projected balance' : 'ยอดคงเหลือต่ำสุด', _money.format(lowV), _bucketLabel(low), warn: lowV < 0),
    ], loading: _loading);
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final body = _loading && _data.isEmpty
        ? const Center(child: CircularProgressIndicator())
        : kPage(
            header: kHeaderBar(
              title: e ? 'Payment & cash plan' : 'แผนการจ่ายและเงินสด',
              badges: [if (_data['as_of'] != null) ImKit.chip('${e ? 'as of' : 'ณ'} ${_d(_data['as_of'])}', ImKit.blueSoft, ImKit.blue)],
              acts: [
                DocBarAction.secondary(e ? 'Payment calendar' : 'ปฏิทินรอบการจ่าย',
                    () => ImKit.openMenu(context, 'ApPaymentScheduleScreen', 'ปฏิทินรอบการจ่าย', 'Payment Calendar', e), ScreenTheme.of(context).ink),
              ],
              busy: _loading,
            ),
            top: _kpis(e),
            sections: [
              (0, e ? 'Plan' : 'แผน', _planCard(e)),
              (1, e ? 'Settings' : 'ตั้งค่า', _filters(e)),
            ],
          );
    return Scaffold(
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: ScreenTheme.of(context).bar,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: _loading ? null : _load),
          const SizedBox(width: 4),
        ],
      ),
      body: body,
    );
  }
}
