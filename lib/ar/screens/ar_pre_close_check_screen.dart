// lib/ar/screens/ar_pre_close_check_screen.dart — ตรวจสอบบัญชีลูกหนี้ก่อนปิดสิ้นปี แบบ B (user 2026-12-02, project_ar_redesign_parts ส่วนที่ 2)
//   เลือกปีบัญชี (เดิมใช้ปีปฏิทิน) · ตัวเลขสรุป (ความพร้อม, ลูกหนี้ AR / GL ณ สิ้นปี, ผลต่าง)
//   รายการตรวจ 8 ข้อ: เอกสารร่าง (ต้องแก้) + 7 ข้อเตือน — กดเพื่อดูเอกสาร, ปุ่มไปหน้าที่ต้องแก้
//   กระทบยอดรายบัญชีลูกหนี้ ณ สิ้นปี (เดิมรวมทุกบัญชีคุมยอดรวม AP/สินค้า)
//   backend: GET /year_end/pre_close_check?fiscal_year_id=
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../gl/models/gl_period.dart';
import '../../gl/services/gl_period_service.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/services/sa_language_provider.dart';
import '../../sa/utils/sa_menu_scope.dart';
import '../../sa/utils/sa_menu_theme.dart';
import '../../sa/widgets/sa_doc_appbar_actions.dart';
import '../widgets/ar_report_kit.dart';

class ArPreCloseCheckScreen extends StatefulWidget {
  const ArPreCloseCheckScreen({super.key});

  @override
  State<ArPreCloseCheckScreen> createState() => _ArPreCloseCheckScreenState();
}

enum _Lv { ok, warn, fail }

class _Check {
  final String key, label, result, menu, menuTh, menuEn;
  final _Lv level;
  final List<Map<String, dynamic>> docs;
  const _Check(this.key, this.level, this.label, this.result, {this.docs = const [], this.menu = '', this.menuTh = '', this.menuEn = ''});
}

class _ArPreCloseCheckScreenState extends State<ArPreCloseCheckScreen> with ImMasterKit {
  bool _isEnglish = false;
  @override
  bool get kitEnglish => _isEnglish;
  @override
  bool get kitReadOnly => true;

  List<FiscalYear> _years = [];
  int? _fyId;
  Map<String, dynamic>? _r;
  bool _loading = true, _checking = false;
  String? _error;
  final Set<String> _open = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final ys = (await PeriodService().fetchFiscalYears())..sort((a, b) => b.yearStartDate.compareTo(a.yearStartDate));
      final now = DateTime.now();
      // ค่าตั้งต้น: ปีล่าสุดที่จบแล้ว ถ้าไม่มีใช้ปีปัจจุบัน
      final ended = ys.where((y) => y.yearEndDate.isBefore(now)).firstOrNull;
      _years = ys;
      _fyId = (ended ?? ys.firstOrNull)?.id;
    } catch (ex) {
      _error = ex.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _check() async {
    if (_fyId == null) return;
    setState(() => _checking = true);
    try {
      final j = await arReportGet('year_end/pre_close_check', {'fiscal_year_id': '$_fyId'});
      if (mounted) {
        setState(() {
          _r = Map<String, dynamic>.from(j as Map);
          _open.clear();
        });
      }
    } catch (ex) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ex.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  List<Map<String, dynamic>> _docs(String k) => [for (final x in (_r?[k] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];

  List<_Check> _checks(bool e) {
    final r = _r!;
    final drafts = _docs('draft_docs'), bc = _docs('open_bc_docs'), adv = _docs('open_advance_docs'), cn = _docs('open_cn_docs');
    final reval = _docs('fx_revaluations'), alw = _docs('allowance_runs');
    final foreign = (r['foreign_open_count'] as num?)?.toInt() ?? 0;
    final periods = [for (final p in (r['open_ar_periods'] as List? ?? const [])) '$p'];
    final diff = arNum(r['reconcile_diff']);
    String sum(List<Map<String, dynamic>> l) => arMoney.format(l.fold(0.0, (s, d) => s + arNum(d['balance_amount_lc'] ?? d['total_amount_lc'])));
    return [
      _Check('draft', drafts.isEmpty ? _Lv.ok : _Lv.fail, e ? 'Draft AR documents in the fiscal year' : 'เอกสาร AR ที่ยังเป็นร่างในปีบัญชี',
          drafts.isEmpty ? (e ? 'none' : 'ไม่มี') : (e ? '${drafts.length} documents' : '${drafts.length} รายการ'),
          docs: drafts, menu: 'ArTransactionScreen', menuTh: 'ธุรกรรมลูกหนี้', menuEn: 'AR Transaction'),
      _Check('rec', diff < 0.01 ? _Lv.ok : _Lv.warn, e ? 'AR matches GL per AR account at year end' : 'ยอดลูกหนี้ AR ตรงกับ GL รายบัญชี ณ สิ้นปี',
          diff < 0.01 ? (e ? 'matched' : 'ตรงกัน') : '${e ? 'difference' : 'ผลต่าง'} ${arMoney.format(diff)}',
          menu: 'TrialBalanceReportScreen', menuTh: 'งบทดลอง', menuEn: 'Trial Balance'),
      _Check('bc', bc.isEmpty ? _Lv.ok : _Lv.warn, e ? 'Unpaid billing notes' : 'ใบวางบิลที่ยังไม่ได้รับชำระ',
          bc.isEmpty ? (e ? 'none' : 'ไม่มี') : (e ? '${bc.length} notes · ${sum(bc)}' : '${bc.length} ใบ · ${sum(bc)}'),
          docs: bc, menu: 'ArBillingStatusReportScreen', menuTh: 'รายงานสถานะวางบิล', menuEn: 'Billing Status Report'),
      _Check('adv', adv.isEmpty ? _Lv.ok : _Lv.warn, e ? 'Deposits not yet used' : 'เงินมัดจำคงเหลือ',
          adv.isEmpty ? (e ? 'none' : 'ไม่มี') : (e ? '${adv.length} · ${sum(adv)}' : '${adv.length} รายการ · ${sum(adv)}'),
          docs: adv, menu: 'ArTransactionScreen', menuTh: 'ธุรกรรมลูกหนี้', menuEn: 'AR Transaction'),
      _Check('cn', cn.isEmpty ? _Lv.ok : _Lv.warn, e ? 'Credit notes not applied to invoices' : 'ใบลดหนี้ที่ยังไม่ได้ตัดกับใบแจ้งหนี้',
          cn.isEmpty ? (e ? 'none' : 'ไม่มี') : (e ? '${cn.length} · ${sum(cn)}' : '${cn.length} ใบ · ${sum(cn)}'),
          docs: cn, menu: 'ArTransactionScreen', menuTh: 'ธุรกรรมลูกหนี้', menuEn: 'AR Transaction'),
      _Check('fx', foreign == 0 || reval.isNotEmpty ? _Lv.ok : _Lv.warn, e ? 'Foreign currency balances revalued at year end' : 'ปรับมูลค่าหนี้สกุลเงินต่างประเทศ ณ สิ้นปี',
          foreign == 0
              ? (e ? 'no foreign balances' : 'ไม่มียอดเงินตราต่างประเทศ')
              : (reval.isNotEmpty
                  ? '${e ? 'posted' : 'ผ่านรายการแล้ว'} ${arDate(reval.first['reval_date'])}'
                  : (e ? '$foreign foreign documents, not revalued in the last month' : 'มีเอกสาร $foreign ใบ ยังไม่ได้ปรับมูลค่าในเดือนสุดท้าย')),
          menu: 'ArFxRevaluationScreen', menuTh: 'ปรับมูลค่าหนี้ตามอัตราแลกเปลี่ยน', menuEn: 'FX Revaluation'),
      _Check('alw', alw.isNotEmpty ? _Lv.ok : _Lv.warn, e ? 'Allowance for doubtful accounts for the year' : 'สร้างรายการค่าเผื่อหนี้สงสัยจะสูญของปี',
          alw.isNotEmpty ? '${e ? 'posted' : 'ผ่านรายการแล้ว'} ${arDate(alw.first['run_date'])} · ${arMoney.format(arNum(alw.first['total_allowance']))}' : (e ? 'not run this year' : 'ยังไม่ได้สร้างในปีนี้'),
          menu: 'ArAllowanceRunScreen', menuTh: 'ค่าเผื่อหนี้สงสัยจะสูญ', menuEn: 'Allowance for Doubtful Accounts'),
      _Check('per', periods.isEmpty ? _Lv.ok : _Lv.warn, e ? 'AR periods of the year still open' : 'งวด AR ของปีที่ยังเปิด',
          periods.isEmpty ? (e ? 'all closed' : 'ปิดครบแล้ว') : '${periods.length}: ${periods.take(4).join(', ')}${periods.length > 4 ? ', ...' : ''}',
          menu: 'PeriodScreen', menuTh: 'ปีบัญชีและงวดบัญชี', menuEn: 'Fiscal Year and Period'),
    ];
  }

  Widget _chip(_Lv l, bool e) => switch (l) {
        _Lv.ok => ImKit.chip(e ? 'Passed' : 'ผ่าน', ImKit.okSoft, ImKit.ok),
        _Lv.warn => ImKit.chip(e ? 'Warning' : 'เตือน', ImKit.goldSoft, ImKit.amber),
        _Lv.fail => ImKit.chip(e ? 'Must fix' : 'ต้องแก้', ImKit.redSoft, ImKit.red),
      };

  Widget _checkRow(_Check c, bool e) {
    final open = _open.contains(c.key);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(
        onTap: c.docs.isEmpty ? null : () => setState(() => open ? _open.remove(c.key) : _open.add(c.key)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F4)))),
          child: Row(children: [
            SizedBox(width: 78, child: Align(alignment: Alignment.centerLeft, child: _chip(c.level, e))),
            Expanded(flex: 5, child: Text(c.label, style: const TextStyle(fontSize: 13))),
            Expanded(
                flex: 4,
                child: Row(children: [
                  if (c.docs.isNotEmpty) Icon(open ? Icons.expand_more : Icons.chevron_right, size: 16, color: ImKit.ink3),
                  Flexible(child: Text(c.result, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.level == _Lv.ok ? ImKit.ink2 : (c.level == _Lv.fail ? ImKit.red : ImKit.amber)))),
                ])),
            SizedBox(
              width: 190,
              child: c.menu.isEmpty
                  ? const SizedBox()
                  : Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => ImKit.openMenu(context, c.menu, c.menuTh, c.menuEn, e),
                        icon: const Icon(Icons.open_in_new, size: 14),
                        label: Text(e ? c.menuEn : c.menuTh, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                        style: TextButton.styleFrom(foregroundColor: kInk, visualDensity: VisualDensity.compact),
                      ),
                    ),
            ),
          ]),
        ),
      ),
      if (open)
        Container(
          color: const Color(0xFFFAFBFC),
          padding: const EdgeInsets.fromLTRB(92, 6, 14, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final d in c.docs.take(30))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  SizedBox(width: 170, child: Text('${d['doc_code'] ?? ''} ${d['doc_no'] ?? ''}'.trim(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kInk))),
                  SizedBox(width: 90, child: Text(arDate(d['doc_date']), style: const TextStyle(fontSize: 12))),
                  Expanded(child: Text('${d['customer_code'] ?? ''}  ${d['customer_name_th'] ?? ''}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                  SizedBox(width: 120, child: Text(arMoney.format(arNum(d['balance_amount_lc'] ?? d['total_amount_lc'])), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12))),
                ]),
              ),
            if (c.docs.length > 30) Text(e ? '... and ${c.docs.length - 30} more' : '... และอีก ${c.docs.length - 30} รายการ', style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
          ]),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    _isEnglish = context.watch<LanguageProvider>().isEnglish;
    final e = _isEnglish;
    final r = _r;
    final checks = r == null ? <_Check>[] : _checks(e);
    final ok = checks.where((c) => c.level == _Lv.ok).length;
    final fail = checks.where((c) => c.level == _Lv.fail).length;
    final warn = checks.where((c) => c.level == _Lv.warn).length;
    final fy = _years.where((y) => y.id == _fyId).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: const MenuTitle(), backgroundColor: ScreenTheme.of(context).bar, foregroundColor: Colors.white, actions: [
        ImKit.barButton(context, e ? 'AR year-end settings' : 'ตั้งค่าปิดบัญชีลูกหนี้สิ้นปี', Icons.settings_outlined,
            () => ImKit.openMenu(context, 'ArYearEndSetupScreen', 'ตั้งค่าการปิดบัญชีลูกหนี้สิ้นปี', 'AR Year End Configuration', e)),
        const SizedBox(width: 8),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
              : kPage(
                  header: kHeaderBar(
                    title: e ? 'AR pre-closing check' : 'ตรวจสอบบัญชีลูกหนี้ก่อนปิดสิ้นปี',
                    badges: [
                      if (r != null)
                        fail > 0
                            ? ImKit.chip(e ? 'Not ready' : 'ยังไม่พร้อม', ImKit.redSoft, ImKit.red)
                            : ImKit.chip(warn > 0 ? (e ? 'Ready with warnings' : 'พร้อม มีคำเตือน') : (e ? 'Ready' : 'พร้อมปิดปี'), warn > 0 ? ImKit.goldSoft : ImKit.okSoft, warn > 0 ? ImKit.amber : ImKit.ok),
                    ],
                    acts: [DocBarAction(e ? 'Check' : 'ตรวจสอบ', _fyId == null || _checking ? null : _check, fg: const Color(0xFF0B3A2A), bg: ImKit.gold, primary: true)],
                    busy: _checking,
                  ),
                  top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
                      Text(e ? 'Fiscal year' : 'ปีบัญชี', style: const TextStyle(fontWeight: FontWeight.w600)),
                      SizedBox(
                        width: 320,
                        child: DropdownButtonFormField<int>(
                          value: _fyId,
                          isExpanded: true,
                          decoration: kDec(e ? 'Fiscal year to close' : 'ปีบัญชีที่จะปิด'),
                          items: [
                            for (final y in _years)
                              DropdownMenuItem(value: y.id, child: Text('${y.fyCode}  (${arDmy.format(y.yearStartDate)} - ${arDmy.format(y.yearEndDate)})', overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setState(() {
                            _fyId = v;
                            _r = null;
                          }),
                        ),
                      ),
                      if (fy != null && r == null) Text(e ? 'Press "Check"' : 'กด "ตรวจสอบ"', style: const TextStyle(color: ImKit.ink3)),
                    ]),
                    if (r != null) ...[
                      const SizedBox(height: 12),
                      kKpis([
                        ImKpi(e ? 'Readiness' : 'ความพร้อม', '$ok / ${checks.length}', e ? 'must fix $fail · warnings $warn' : 'ต้องแก้ $fail · เตือน $warn', warn: fail > 0),
                        ImKpi(e ? 'AR outstanding' : 'ลูกหนี้คงค้าง (AR)', arMoney.format(arNum(r['ar_module_balance'])), '${e ? 'as of' : 'ณ'} ${arDate(r['year_end'])}'),
                        ImKpi(e ? 'AR accounts in GL' : 'บัญชีลูกหนี้ (GL)', arMoney.format(arNum(r['gl_ar_balance'])), e ? 'accounts used by AR documents' : 'เฉพาะบัญชีที่เอกสาร AR ใช้'),
                        ImKpi(e ? 'Difference' : 'ผลต่าง', arMoney.format(arNum(r['reconcile_diff'])), arNum(r['reconcile_diff']) < 0.01 ? (e ? 'matched' : 'ตรงกัน') : (e ? 'see accounts below' : 'ดูรายบัญชีด้านล่าง'),
                            warn: arNum(r['reconcile_diff']) >= 0.01),
                      ]),
                    ],
                  ]),
                  sections: r == null
                      ? const []
                      : [
                          (0, e ? 'Checklist' : 'รายการตรวจ', kCard(
                            title: e ? 'Checklist' : 'รายการตรวจ',
                            count: e ? 'Only drafts block closing — the rest are warnings' : 'เฉพาะเอกสารร่างที่ต้องแก้ก่อนปิด ข้ออื่นเป็นคำเตือน',
                            padding: EdgeInsets.zero,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final c in checks) _checkRow(c, e)]),
                          )),
                          (1, e ? 'Reconciliation' : 'กระทบยอด', kCard(
                            title: e ? 'AR vs GL by AR account' : 'กระทบยอดรายบัญชีลูกหนี้',
                            count: e
                                ? 'AR: documents less settlements dated up to year end, plus FX revaluation in force · GL: this fiscal year incl. opening'
                                : 'AR: ยอดเอกสารหักการตัดชำระที่ลงวันที่ถึงสิ้นปี รวมผลปรับมูลค่า FX · GL: งวดของปีนี้รวมงวดยกยอด',
                            padding: EdgeInsets.zero,
                            child: kTable([
                              KCol(e ? 'Account' : 'บัญชี', 6),
                              KCol(e ? 'AR documents' : 'AR (เอกสารคงค้าง)', 3, num: true),
                              const KCol('GL', 3, num: true),
                              KCol(e ? 'Difference' : 'ผลต่าง', 3, num: true),
                            ], [
                              for (final a in _docs('reconcile'))
                                [
                                  kCell('${a['account_code']}  ${e && '${a['account_name_eng']}'.isNotEmpty ? a['account_name_eng'] : a['account_name_thai']}', bold: true),
                                  kCell(arMoney.format(arNum(a['ar_balance'])), mono: true),
                                  kCell(arMoney.format(arNum(a['gl_balance'])), mono: true),
                                  kCell(arMoney.format(arNum(a['diff'])), mono: true, color: arNum(a['diff']).abs() >= 0.01 ? ImKit.red : ImKit.ok),
                                ],
                            ], minWidth: 640, empty: e ? 'No AR documents up to year end' : 'ไม่มีเอกสาร AR ถึงสิ้นปี'),
                          )),
                        ],
                ),
    );
  }
}
