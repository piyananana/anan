// lib/cm/screens/cm_dashboard_screen.dart — แดชบอร์ด CM แบบ B (user 2026-12-02, project_cm_redesign_parts ส่วนที่ 2)
//   แถบหัว: ณ วันที่ (เดิมรวมรายการลงวันที่อนาคต) + รีเฟรช
//   ตัวเลขสรุป: เงินฝากสกุลหลัก / สกุลต่างประเทศ (มูลค่าสกุลหลัก) / เงินสดย่อย (วงเงิน) / เช็ครับ-จ่ายรอเคลียร์ / ต้องดำเนินการ
//   การ์ด: ยอดเงินตามบัญชี (กด = รายการเคลื่อนไหว), เงินสดย่อย (วงเงิน คงเหลือ รอเบิกชดเชย), แจ้งเตือน (กด = เปิดเมนู),
//          เช็คครบกำหนดใน 7 วัน, ธุรกรรมล่าสุด (AR/AP/CM)
//   backend: GET /cm_dashboard?as_of_date — วงเงินกองเงินสดย่อยจาก cm_bank_account.petty_cash_limit (user 2026-12-02)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import 'package:provider/provider.dart';
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_auth_service.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../widgets/cm_report_kit.dart';

class CmDashboardScreen extends StatefulWidget {
  const CmDashboardScreen({super.key});
  @override
  State<CmDashboardScreen> createState() => _CmDashboardScreenState();
}

class _CmDashboardScreenState extends State<CmDashboardScreen> with AutomaticKeepAliveClientMixin, ImMasterKit {
  @override
  bool get wantKeepAlive => true;
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  DateTime _asOf = DateTime.now();
  Map<String, dynamic>? _d;
  bool _loading = false;
  String? _error;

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
      final r = await http.get(Uri.parse('${AppConfig.apiCm}/cm_dashboard').replace(queryParameters: {'as_of_date': arYmd.format(_asOf)}),
          headers: await AuthService().getAuthHeader());
      final d = json.decode(r.body);
      if (r.statusCode != 200) throw (d is Map ? d['error'] : null) ?? r.body;
      if (mounted) setState(() => _d = Map<String, dynamic>.from(d as Map));
    } catch (ex) {
      if (mounted) setState(() => _error = '$ex');
    }
    if (mounted) setState(() => _loading = false);
  }

  List<Map<String, dynamic>> _list(String k) => [for (final x in (_d?[k] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
  Map<String, dynamic> _map(String k) => Map<String, dynamic>.from((_d?[k] as Map?) ?? const {});

  String _name(Map<String, dynamic> a, bool e) =>
      e && '${a['bank_account_name_en'] ?? ''}'.trim().isNotEmpty ? '${a['bank_account_name_en']}' : '${a['bank_account_name'] ?? ''}';

  void _movement(Map<String, dynamic> a, bool e) => showCmAccountMovement(context,
      accountId: a['bank_account_id'] as int, code: '${a['bank_account_code']}', name: _name(a, e), from: DateTime(_asOf.year, _asOf.month, 1), to: _asOf, isEnglish: e);

  Widget _bar(double v) => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(value: v.clamp(0, 1).toDouble(), minHeight: 8, backgroundColor: const Color(0xFFE3E8EC), color: ImKit.gParty),
      );

  Widget _kpis(bool e) {
    final base = '${_d?['base_currency'] ?? ''}';
    final foreign = _list('foreign');
    final pc = _map('petty_cash');
    final pr = _map('pending_checks_received'), pi = _map('pending_checks_issued');
    final alerts = _list('alerts');
    return kKpis([
      ImKpi(e ? 'Bank deposits ($base)' : 'เงินฝากธนาคาร ($base)', arMoney.format(arNum(_d?['total_bank_balance_lc'])),
          e ? '${_d?['base_bank_accounts'] ?? 0} accounts' : '${_d?['base_bank_accounts'] ?? 0} บัญชี'),
      ImKpi(
          e ? 'Foreign currency accounts' : 'บัญชีสกุลเงินต่างประเทศ',
          foreign.isEmpty ? '-' : foreign.map((f) => f['currency_code']).join(' / '),
          foreign.isEmpty ? (e ? 'none' : 'ไม่มี') : '${arMoney.format(foreign.fold(0.0, (s, f) => s + arNum(f['balance_lc'])))} $base'),
      ImKpi(
          e ? 'Petty cash' : 'เงินสดย่อย',
          arMoney.format(arNum(pc['balance'])),
          arNum(pc['limit']) > 0
              ? (e ? 'limit ${arMoney.format(arNum(pc['limit']))} · to reimburse ${arMoney.format(arNum(pc['pending_reimburse']))}' : 'วงเงิน ${arMoney.format(arNum(pc['limit']))} · รอเบิกชดเชย ${arMoney.format(arNum(pc['pending_reimburse']))}')
              : (e ? '${pc['accounts'] ?? 0} fund(s) · no limit set' : '${pc['accounts'] ?? 0} กอง · ยังไม่กำหนดวงเงิน')),
      ImKpi(e ? 'Received cheques not cleared' : 'เช็ครับรอเคลียร์', arMoney.format(arNum(pr['amount'])), e ? '${pr['count'] ?? 0} cheques' : '${pr['count'] ?? 0} ใบ',
          onTap: () => ImKit.openMenu(context, 'CmCheckReportScreen', 'รายงานทะเบียนเช็ค', 'Cheque Register', e)),
      ImKpi(e ? 'Issued cheques not cleared' : 'เช็คจ่ายรอเคลียร์', arMoney.format(arNum(pi['amount'])), e ? '${pi['count'] ?? 0} cheques' : '${pi['count'] ?? 0} ใบ',
          onTap: () => ImKit.openMenu(context, 'CmCheckReportScreen', 'รายงานทะเบียนเช็ค', 'Cheque Register', e)),
      ImKpi(e ? 'Action required' : 'ต้องดำเนินการ', '${alerts.length}', alerts.isEmpty ? (e ? 'nothing to do' : 'ไม่มีเรื่องค้าง') : (e ? 'see alerts' : 'ดูแจ้งเตือนด้านล่าง'),
          warn: alerts.any((a) => a['severity'] == 'ERROR')),
    ], loading: _loading && _d == null);
  }

  Widget _accounts(bool e) {
    final base = '${_d?['base_currency'] ?? ''}';
    final banks = _list('accounts').where((a) => a['cm_type'] != 'PETTY_CASH').toList();
    final total = arNum(_d?['total_bank_balance_lc']);
    return kCard(
      title: e ? 'Balance by account' : 'ยอดเงินตามบัญชี',
      count: e ? 'Tap a row for its movements' : 'กดที่แถวเพื่อดูรายการเคลื่อนไหว',
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Account' : 'บัญชี', 6), KCol(e ? 'Cur.' : 'สกุล', 2), KCol(e ? 'Balance ($base)' : 'ยอดคงเหลือ ($base)', 4, num: true), KCol(e ? 'Share' : 'สัดส่วน', 3)],
        [
          for (final a in banks)
            [
              Text.rich(TextSpan(children: [
                TextSpan(text: '${a['bank_account_code']} ', style: const TextStyle(fontWeight: FontWeight.w600)),
                TextSpan(text: _name(a, e)),
              ]), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              kCell('${a['currency_code']}'),
              kCell(arMoney.format(arNum(a['balance'])), mono: true, color: arNum(a['balance']) < 0 ? ImKit.red : null),
              arNum(a['balance']) < 0
                  ? Align(alignment: Alignment.centerLeft, child: ImKit.chip(e ? 'Negative' : 'ติดลบ', ImKit.redSoft, ImKit.red))
                  : a['currency_code'] == base && total > 0
                      ? _bar(arNum(a['balance']) / total)
                      : const SizedBox.shrink(),
            ],
        ],
        onTap: [for (final a in banks) () => _movement(a, e)],
        minWidth: 520,
        empty: e ? 'No active bank accounts' : 'ไม่มีบัญชีธนาคารที่ใช้งาน',
      ),
    );
  }

  Widget _petty(bool e) {
    final petty = _list('accounts').where((a) => a['cm_type'] == 'PETTY_CASH').toList();
    return kCard(
      title: e ? 'Petty cash funds' : 'กองเงินสดย่อย',
      count: e ? 'Limit is set on the bank account screen' : 'วงเงินกำหนดที่หน้าเลขที่บัญชีธนาคาร',
      padding: EdgeInsets.zero,
      child: kTable(
        [
          KCol(e ? 'Fund' : 'กอง', 5),
          KCol(e ? 'Limit' : 'วงเงิน', 3, num: true),
          KCol(e ? 'Balance' : 'คงเหลือ', 3, num: true),
          KCol(e ? 'To top up' : 'ต้องเติม', 3, num: true),
          KCol(e ? 'To reimburse' : 'รอเบิกชดเชย', 3, num: true),
          KCol(e ? 'Used' : 'ใช้ไป', 3),
        ],
        [
          for (final a in petty)
            () {
              final limit = a['petty_cash_limit'] == null ? null : arNum(a['petty_cash_limit']);
              final bal = arNum(a['balance']);
              return [
                Text('${a['bank_account_code']} ${_name(a, e)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                kCell(limit == null ? '-' : arMoney.format(limit), mono: true),
                kCell(arMoney.format(bal), mono: true, color: bal < 0 ? ImKit.red : null),
                kCell(limit == null ? '-' : arMoney.format((limit - bal).clamp(0, double.infinity)), mono: true, color: limit != null && bal < limit * 0.2 ? ImKit.amber : null),
                kCell('${arMoney.format(arNum(a['pending_reimburse']))}${(a['pending_reimburse_count'] ?? 0) > 0 ? ' (${a['pending_reimburse_count']})' : ''}', mono: true),
                limit == null || limit <= 0 ? kCell(e ? 'no limit' : 'ไม่มีวงเงิน', color: ImKit.ink3) : _bar((limit - bal) / limit),
              ];
            }(),
        ],
        onTap: [for (final a in petty) () => _movement(a, e)],
        minWidth: 620,
        empty: e ? 'No petty cash fund' : 'ไม่มีกองเงินสดย่อย',
      ),
    );
  }

  Widget _alerts(bool e) {
    final alerts = _list('alerts');
    Color sev(String s) => s == 'ERROR' ? ImKit.red : (s == 'WARNING' ? ImKit.gold : ImKit.gDoc);
    return kCard(
      title: e ? 'Alerts' : 'แจ้งเตือน',
      count: e ? 'Tap to open the menu' : 'กดเพื่อเปิดเมนูที่เกี่ยวข้อง',
      padding: EdgeInsets.zero,
      child: alerts.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                const Icon(Icons.check_circle_outline, color: ImKit.ok, size: 20),
                const SizedBox(width: 8),
                Text(e ? 'No issues' : 'ไม่มีเรื่องค้าง', style: const TextStyle(color: ImKit.ok)),
              ]))
          : Column(children: [
              for (final a in alerts)
                InkWell(
                  onTap: () => ImKit.openMenu(context, '${a['menu']}', '${a['menu_name_th']}', '${a['menu_name_en']}', e),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
                    child: Row(children: [
                      Container(width: 8, height: 8, decoration: BoxDecoration(color: sev('${a['severity']}'), shape: BoxShape.circle)),
                      const SizedBox(width: 10),
                      Expanded(child: Text('${e ? a['title_en'] : a['title_th']} ${a['count']} ${e ? '' : 'รายการ'}'.trim(), style: const TextStyle(fontSize: 13))),
                      Text('${e ? a['menu_name_en'] : a['menu_name_th']} ›', style: const TextStyle(fontSize: 12, color: ImKit.blue)),
                    ]),
                  ),
                ),
            ]),
    );
  }

  Widget _due(bool e) {
    final rows = _list('due_checks');
    return kCard(
      title: e ? 'Cheques due within 7 days' : 'เช็คครบกำหนดใน 7 วัน',
      count: e ? 'Post-dated + cheques not cleared' : 'เช็คล่วงหน้า + เช็ครับ/จ่ายรอเคลียร์',
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Cheque date' : 'วันที่เช็ค', 3), KCol(e ? 'Type' : 'ประเภท', 3), KCol(e ? 'Cheque no.' : 'เลขที่', 3), KCol(e ? 'Party' : 'คู่ค้า', 5), KCol(e ? 'Amount' : 'จำนวนเงิน', 3, num: true)],
        [
          for (final r in rows)
            [
              kCell(arDate(r['check_date']), mono: true, color: r['overdue'] == true ? ImKit.red : null),
              kCell('${r['kind'] == 'RECEIVED' ? (e ? 'Received' : 'รับ') : (e ? 'Issued' : 'จ่าย')}${r['pdc'] == true ? (e ? ' (post-dated)' : ' (ล่วงหน้า)') : ''}'),
              kCell('${r['check_no'] ?? ''}', mono: true),
              kCell('${r['party'] ?? ''}'),
              kCell(arMoney.format(arNum(r['amount'])), mono: true),
            ],
        ],
        onTap: [
          for (final r in rows)
            () => r['pdc'] == true
                ? ImKit.openMenu(context, 'CmPostDatedCheckScreen', 'เช็คลงวันที่ล่วงหน้า', 'Post-Dated Cheques', e)
                : ImKit.openMenu(context, 'CmCheckReportScreen', 'รายงานทะเบียนเช็ค', 'Cheque Register', e),
        ],
        minWidth: 560,
        empty: e ? 'No cheques due' : 'ไม่มีเช็คครบกำหนด',
      ),
    );
  }

  Widget _recent(bool e) {
    final rows = _list('recent_transactions');
    return kCard(
      title: e ? 'Recent transactions' : 'ธุรกรรมล่าสุด',
      count: e ? 'From AR, AP and CM' : 'จาก AR, AP และ CM',
      padding: EdgeInsets.zero,
      child: kTable(
        [KCol(e ? 'Date' : 'วันที่', 3), KCol(e ? 'Doc no.' : 'เลขที่', 4), KCol(e ? 'Source' : 'ที่มา', 2), KCol(e ? 'Description' : 'คำอธิบาย', 5), KCol(e ? 'In' : 'รับ', 3, num: true), KCol(e ? 'Out' : 'จ่าย', 3, num: true)],
        [
          for (final t in rows)
            [
              kCell(arDate(t['tx_date']), mono: true),
              kCell('${t['doc_no'] ?? ''}', mono: true),
              kCell('${t['source'] ?? ''}'),
              kCell('${t['description'] ?? ''}'),
              kCell(t['tx_type'] == 'RECEIPT' ? arMoney.format(arNum(t['amount_lc'])) : '', mono: true),
              kCell(t['tx_type'] == 'PAYMENT' ? arMoney.format(arNum(t['amount_lc'])) : '', mono: true),
            ],
        ],
        minWidth: 620,
        empty: e ? 'No transactions' : 'ไม่มีธุรกรรม',
      ),
    );
  }

  Widget _pair(Widget a, Widget b) => LayoutBuilder(
        builder: (_, c) => c.maxWidth >= 1000
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)])
            : Column(children: [a, const SizedBox(height: 12), b]),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final e = context.watch<LanguageProvider>().isEnglish;
    _isEnglish = e;
    final hasPetty = _list('accounts').any((a) => a['cm_type'] == 'PETTY_CASH');
    return Scaffold(
      backgroundColor: ImKit.pageBg,
      appBar: AppBar(
        title: const MenuTitle(),
        backgroundColor: ScreenTheme.of(context).bar,
        foregroundColor: Colors.white,
        actions: [
          Text(e ? 'As of ' : 'ณ วันที่ ', style: const TextStyle(fontSize: 13)),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            icon: const Icon(Icons.event, size: 18),
            label: Text(arDmy.format(_asOf)),
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: _asOf, firstDate: DateTime(2000), lastDate: DateTime(2100));
              if (d != null) {
                setState(() => _asOf = d);
                _load();
              }
            },
          ),
          IconButton(icon: const Icon(Icons.refresh), tooltip: e ? 'Refresh' : 'รีเฟรช', onPressed: _loading ? null : _load),
          const SizedBox(width: 6),
        ],
      ),
      body: _error != null && _d == null
          ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
          : Stack(children: [
              ListView(padding: const EdgeInsets.all(14), children: [
                _kpis(e),
                const SizedBox(height: 12),
                if (_d != null) ...[
                  _pair(_accounts(e), _alerts(e)),
                  if (hasPetty) ...[const SizedBox(height: 12), _petty(e)],
                  const SizedBox(height: 12),
                  _pair(_due(e), _recent(e)),
                ],
              ]),
              if (_loading) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2)),
            ]),
    );
  }
}
