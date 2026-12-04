// lib/cm/widgets/cm_close_check_kit.dart — ส่วนร่วมของหน้าตรวจสอบก่อนปิดงวด CM และปิดสิ้นปี CM (CM ส่วนที่ 4, user 2026-12-02)
//   cmCloseApi: เรียก API ของ CM · CmCheckList: รายการตรวจ (ระดับ / จำนวน / ตัวอย่างเลขที่ / ปุ่มเปิดเมนู)
//   CmAccountReconTable: ยอด CM เทียบ GL รายบัญชี (กดแถวเพื่อดูความเคลื่อนไหว)
//   backend: controllers/cm/cmPreCloseCheckController.js (runPreCloseChecks ใช้ร่วมกับปิดสิ้นปี)
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:anan/config/api_http.dart' as http;
import '../../config/app_config.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_auth_service.dart';
import 'cm_report_kit.dart';

Future<dynamic> cmCloseApi(String method, String path, [Map<String, dynamic>? body]) async {
  final h = {...await AuthService().getAuthHeader(), 'Content-Type': 'application/json'};
  final uri = Uri.parse('${AppConfig.apiCm}/$path');
  final b = body == null ? null : json.encode(body);
  final r = switch (method) {
    'POST' => await http.post(uri, headers: h, body: b),
    'PUT' => await http.put(uri, headers: h, body: b),
    _ => await http.get(uri, headers: h),
  };
  final d = r.body.isEmpty ? null : json.decode(r.body);
  if (r.statusCode >= 200 && r.statusCode < 300) return d;
  throw (d is Map ? d['error']?.toString() : null) ?? r.body;
}

List<Map<String, dynamic>> cmMaps(dynamic v) => [for (final x in (v as List? ?? const [])) Map<String, dynamic>.from(x as Map)];

/// รายการตรวจ — เรียงตามระดับ (ต้องแก้ > ควรตรวจ > แจ้งให้ทราบ > ผ่าน)
class CmCheckList extends StatelessWidget {
  final List<Map<String, dynamic>> checks;
  final bool isEnglish;
  final bool showPassed;
  const CmCheckList({super.key, required this.checks, required this.isEnglish, this.showPassed = true});

  static int _rank(Map<String, dynamic> c) =>
      (c['count'] ?? 0) == 0 ? 3 : switch (c['severity']) { 'ERROR' => 0, 'WARNING' => 1, _ => 2 };

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    final list = [...checks.where((c) => showPassed || (c['count'] ?? 0) > 0)]..sort((a, b) => _rank(a) - _rank(b));
    if (list.isEmpty) {
      return Padding(padding: const EdgeInsets.all(16), child: Text(e ? 'Nothing to check' : 'ไม่มีรายการ', style: const TextStyle(color: ImKit.ink3)));
    }
    return Column(children: [
      for (var i = 0; i < list.length; i++) _row(context, list[i], i == 0),
    ]);
  }

  Widget _row(BuildContext context, Map<String, dynamic> c, bool first) {
    final e = isEnglish;
    final n = (c['count'] as num?)?.toInt() ?? 0;
    final sev = n == 0 ? 'OK' : '${c['severity']}';
    final (Color col, String mark) = switch (sev) {
      'ERROR' => (ImKit.red, '!'),
      'WARNING' => (ImKit.gold, '!'),
      'INFO' => (ImKit.blue, 'i'),
      _ => (ImKit.ok, '✓'),
    };
    final docs = [for (final d in (c['docs'] as List? ?? const [])) '${(d as Map)['doc_no'] ?? ''}'].where((s) => s.isNotEmpty).toList();
    final sub = n == 0
        ? (e ? 'None' : 'ไม่มี')
        : [docs.join(', '), if (n > docs.length) '...'].where((s) => s.isNotEmpty).join(' ');
    return Container(
      decoration: BoxDecoration(border: first ? null : const Border(top: BorderSide(color: ImKit.line))),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(11)),
          child: Text(mark, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e ? '${c['title_en'] ?? c['title']}' : '${c['title']}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            Text(sub, style: const TextStyle(fontSize: 12, color: ImKit.ink3), maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
        if (n > 0) ...[
          const SizedBox(width: 8),
          ImKit.chip('$n', sev == 'ERROR' ? ImKit.redSoft : (sev == 'WARNING' ? ImKit.goldSoft : ImKit.blueSoft), sev == 'ERROR' ? ImKit.red : (sev == 'WARNING' ? ImKit.amber : ImKit.blue)),
          if (c['menu'] != null) ...[
            const SizedBox(width: 6),
            OutlinedButton(
              style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => ImKit.openMenu(context, '${c['menu']}', '${c['menu_name_th'] ?? ''}', '${c['menu_name_en'] ?? ''}', e),
              child: Text(e ? 'Open menu' : 'เปิดเมนู', style: const TextStyle(fontSize: 12)),
            ),
          ],
        ],
      ]),
    );
  }
}

/// ยอด CM เทียบ GL รายบัญชี — showFc = แสดงยอดสกุลเงินของบัญชี (ยอดสิ้นปี)
class CmAccountReconTable extends StatelessWidget {
  final List<Map<String, dynamic>> accounts;
  final bool isEnglish;
  final DateTime asOf;
  final DateTime from;
  final bool showFc;
  final String baseCurrency;
  const CmAccountReconTable(
      {super.key, required this.accounts, required this.isEnglish, required this.asOf, required this.from, this.showFc = false, required this.baseCurrency});

  String _m(dynamic v) {
    if (v == null) return '-';
    final d = arNum(v);
    if (d.abs() < 0.005) return '';
    return d < 0 ? '(${arMoney.format(-d)})' : arMoney.format(d);
  }

  @override
  Widget build(BuildContext context) {
    final e = isEnglish;
    Widget c(String t, int f, {bool right = false, bool head = false, Color? color, bool bold = false}) => Expanded(
          flex: f,
          child: Text(t,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: right ? TextAlign.right : TextAlign.left,
              style: TextStyle(fontSize: 12.5, fontWeight: head || bold ? FontWeight.w600 : null, color: head ? ImKit.ink2 : color)),
        );
    final cols = [
      (e ? 'Account' : 'บัญชี', 9, false),
      (e ? 'Type' : 'ประเภท', 3, false),
      (e ? 'Cur.' : 'สกุล', 2, false),
      if (showFc) (e ? 'Balance (FC)' : 'ยอด FC', 4, true),
      ('${e ? 'CM' : 'ยอด CM'} ($baseCurrency)', 4, true),
      (e ? 'GL account' : 'บัญชี GL', 6, false),
      (e ? 'GL balance' : 'ยอด GL', 4, true),
      (e ? 'Difference' : 'ผลต่าง', 4, true),
    ];
    final w = showFc ? 1050.0 : 920.0;
    final tot = accounts.fold<double>(0, (s, a) => s + arNum(a['cm_balance'] ?? a['balance']));
    return ImHScroll(
      width: w,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: const Color(0xFFF6F8FA),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(children: [for (final (t, f, r) in cols) c(t, f, right: r, head: true)]),
        ),
        if (accounts.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(e ? 'No accounts' : 'ไม่มีบัญชี', style: const TextStyle(color: ImKit.ink3))),
        for (final a in accounts)
          InkWell(
            onTap: () => showCmAccountMovement(context,
                accountId: a['bank_account_id'] as int,
                code: '${a['bank_account_code'] ?? ''}',
                name: e && '${a['bank_account_name_en'] ?? ''}'.isNotEmpty ? '${a['bank_account_name_en']}' : '${a['bank_account_name'] ?? ''}',
                from: from,
                to: asOf,
                isEnglish: e),
            child: Container(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: ImKit.line))),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(children: [
                c('${a['bank_account_code'] ?? ''} ${e && '${a['bank_account_name_en'] ?? ''}'.isNotEmpty ? a['bank_account_name_en'] : (a['bank_account_name'] ?? '')}', 9),
                c(a['cm_type'] == 'PETTY_CASH' ? (e ? 'Petty cash' : 'เงินสดย่อย') : (e ? 'Bank' : 'ธนาคาร'), 3),
                c('${a['currency_code'] ?? ''}', 2),
                if (showFc) c(a['currency_code'] == baseCurrency ? '' : _m(a['balance_fc']), 4, right: true),
                c(_m(a['cm_balance'] ?? a['balance']), 4, right: true),
                c('${a['gl_account_code'] ?? (e ? '(not linked)' : '(ไม่ผูก)')}', 6, color: a['gl_account_code'] == null ? ImKit.ink3 : null),
                c(_m(a['gl_balance']), 4, right: true),
                c(_m(a['difference']), 4, right: true, color: a['difference'] != null && arNum(a['difference']).abs() >= 0.01 ? ImKit.red : null, bold: true),
              ]),
            ),
          ),
        if (accounts.isNotEmpty)
          Container(
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: ImKit.ink3))),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(children: [
              c(e ? 'Total' : 'รวม', 9, bold: true),
              c('', 3),
              c('', 2),
              if (showFc) c('', 4),
              c(_m(tot), 4, right: true, bold: true),
              c('', 6),
              c('', 4),
              c('', 4),
            ]),
          ),
      ]),
    );
  }
}
