// lib/po/screens/po_payment_terms_screen.dart — การจ่ายเงินเทียบเครดิตเทอม
// (user 2026-12-21 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 2 รายงานที่ 6)
//   ใบตั้งหนี้/เพิ่มหนี้ AP ในช่วงวันที่เอกสาร: เครดิตเทอม (วันครบกำหนด − วันที่เอกสาร) · จ่ายครบเมื่อไร (วันที่ตัดชำระล่าสุด)
//   วันที่ใช้จ่าย (จ่ายครบ − วันที่เอกสาร) · จ่ายก่อน/ตรง/หลังกำหนด · ยอดค้าง และยอดเลยกำหนด ณ วันนี้
//   วันจ่ายเฉลี่ยถ่วงตามยอด (ใกล้เคียง DPO ของใบที่จ่ายครบแล้ว) · ค่าตั้งต้นไม่นับซื้อเงินสด (จ่ายทันที)
//   จัดกลุ่มผู้ขาย/กลุ่มผู้ขาย/เดือน · แสดงรายใบได้
//   backend: GET /po/payment_terms (controllers/po/poPurchaseProcessController.js)
import 'package:flutter/material.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/po_purchase_filter.dart';
import '../widgets/po_report_kit.dart';

const _warnBg = Color(0xFFFBE3E1);

class _L {
  final Map<String, dynamic> r;
  _L(this.r);
  double get amount => arNum(r['amount']);
  double get balance => arNum(r['balance']);
  bool get paid => balance <= 0.005;
  int? get term => r['term_days'] == null ? null : arNum(r['term_days']).toInt();
  int? get daysToPay => r['days_to_pay'] == null ? null : arNum(r['days_to_pay']).toInt();
  int? get vsDue => r['days_vs_due'] == null ? null : arNum(r['days_vs_due']).toInt();
  int? get overdue => r['overdue_days'] == null ? null : arNum(r['overdue_days']).toInt();
  bool get late => (vsDue ?? 0) > 0;
  bool get early => (vsDue ?? 0) < 0;
  bool get isOverdue => !paid && (overdue ?? 0) > 0;
}

class _G {
  int n = 0, paid = 0, early = 0, onTime = 0, late = 0, overdueN = 0, maxOver = 0;
  double amount = 0, balance = 0, overdue = 0, termW = 0, termAmt = 0, payW = 0, payAmt = 0, lateSum = 0;
  void add(_L l) {
    n++;
    amount += l.amount;
    balance += l.balance;
    if (l.term != null) {
      termW += l.term! * l.amount;
      termAmt += l.amount;
    }
    if (l.paid && l.daysToPay != null) {
      paid++;
      payW += l.daysToPay! * l.amount;
      payAmt += l.amount;
      if (l.late) {
        late++;
        lateSum += l.vsDue!;
      } else if (l.early) {
        early++;
      } else {
        onTime++;
      }
    }
    if (l.isOverdue) {
      overdueN++;
      overdue += l.balance;
      if (l.overdue! > maxOver) maxOver = l.overdue!;
    }
  }

  double? get avgTerm => termAmt <= 0.005 ? null : termW / termAmt;
  double? get avgPay => payAmt <= 0.005 ? null : payW / payAmt;
  double? get latePct => paid == 0 ? null : late / paid * 100;
  double? get avgLate => late == 0 ? null : lateSum / late;
}

class PoPaymentTermsScreen extends StatefulWidget {
  const PoPaymentTermsScreen({super.key});
  @override
  State<PoPaymentTermsScreen> createState() => _State();
}

class _State extends PurchaseReportState<PoPaymentTermsScreen> {
  List<_L> _rows = [];
  String _group = 'vendor', _sort = 'amount';
  bool _list = false, _noCash = true;

  Future<void> _run() => generate(() async {
        final e = isEnglish;
        final j = await poGet('payment_terms', {'date_from': arYmd.format(from), 'date_to': arYmd.format(to), ...pf.params(lines: false, items: false)});
        if (!mounted) return;
        _rows = [for (final x in (j['rows'] as List? ?? const [])) _L(Map<String, dynamic>.from(x as Map))];
        runCond = [periodLabel(e, prefix: e ? 'Bill date' : 'วันที่ตั้งหนี้'), pf.label(e, lines: false, items: false)].where((s) => s.isNotEmpty).join('  |  ');
        if (j['truncated'] == true) snack(e ? 'Showing the first 20,000 bills only' : 'แสดงเพียง 20,000 ใบแรก', color: Colors.orange.shade800);
      });

  @override
  Widget build(BuildContext context) => shell(context,
      titleTh: 'การจ่ายเงินเทียบเครดิตเทอม',
      titleEn: 'Payments vs Credit Terms',
      onGenerate: _run,
      filters: (e) {
        final fc = pf.cards(no: 2, isEnglish: e, onChanged: () => setState(() {}), businessType: false, items: false, lines: false).where((w) => w is! PoWarehouseCard).toList();
        return [
          periodCard(1, e ? 'AP bill / debit note date' : 'วันที่ใบตั้งหนี้ / เพิ่มหนี้ AP'),
          ...fc,
          ReportFilterCard(no: 2 + fc.length, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
            ReportPresetBar(
                reportKey: 'po_payment_terms',
                current: () => {...pf.toPreset(), 'g': _group, 'l': _list, 'nc': _noCash},
                onApply: (p) {
                  setState(() {
                    pf.applyPreset(p);
                    _group = const ['vendor', 'group', 'month'].contains(p['g']) ? '${p['g']}' : 'vendor';
                    _list = p['l'] == true;
                    _noCash = p['nc'] != false;
                  });
                  _run();
                }),
          ]),
        ];
      },
      result: _result);

  String _vend(Map<String, dynamic> r, bool e) => [r['vendor_code'], imName(r, 'vendor_name_th', 'vendor_name_en', e)].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');

  Widget _toolbar(bool e) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(e ? 'Group by:' : 'จัดกลุ่ม:', style: label),
      for (final g in const ['vendor', 'group', 'month'])
        ReportChip(switch (g) { 'group' => e ? 'Vendor group' : 'กลุ่มผู้ขาย', 'month' => e ? 'Bill month' : 'เดือนที่ตั้งหนี้', _ => e ? 'Vendor' : 'ผู้ขาย' }, _group == g, () => bump(() => _group = g)),
      ReportChip(e ? 'List bills' : 'แสดงรายใบ', _list, () => bump(() => _list = !_list)),
      ReportChip(e ? 'Exclude cash purchases' : 'ไม่นับซื้อเงินสด', _noCash, () => bump(() => _noCash = !_noCash)),
      const SizedBox(width: 12),
      Text(e ? 'Sort:' : 'เรียง:', style: label),
      for (final s in const ['amount', 'late', 'overdue', 'code'])
        ReportChip(
            switch (s) {
              'late' => e ? 'Most paid late' : 'จ่ายช้ามากก่อน',
              'overdue' => e ? 'Most overdue' : 'เลยกำหนดมากก่อน',
              'code' => e ? 'By code' : 'ตามรหัส',
              _ => e ? 'Highest amount' : 'ยอดมากก่อน',
            },
            _sort == s,
            () => bump(() => _sort = s)),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    final lines = _rows.where((l) => !_noCash || l.r['from_cash'] != true).toList();
    final groupName = {for (final g in ApFilter.groupList) '${g.id}': g.label(e)};
    String keyOf(_L l) => switch (_group) { 'group' => '${l.r['vendor_group_id'] ?? ''}', 'month' => '${l.r['doc_date']}'.substring(0, 7), _ => '${l.r['vendor_id']}' };
    String labelOf(_L l) => switch (_group) {
          'group' => groupName['${l.r['vendor_group_id']}'] ?? (e ? '(no group)' : '(ไม่มีกลุ่ม)'),
          'month' => '${l.r['doc_date']}'.substring(0, 7),
          _ => _vend(l.r, e),
        };
    final groups = <String, List<_L>>{};
    for (final l in lines) {
      (groups[keyOf(l)] ??= []).add(l);
    }
    final gs = <String, _G>{};
    for (final k in groups.keys) {
      final g = _G();
      for (final l in groups[k]!) {
        g.add(l);
      }
      gs[k] = g;
    }
    final keys = groups.keys.toList()
      ..sort((a, b) => switch (_sort) {
            'late' => gs[b]!.late.compareTo(gs[a]!.late),
            'overdue' => gs[b]!.overdue.compareTo(gs[a]!.overdue),
            'code' => _group == 'month' ? a.compareTo(b) : labelOf(groups[a]!.first).compareTo(labelOf(groups[b]!.first)),
            _ => gs[b]!.amount.compareTo(gs[a]!.amount),
          });
    final total = _G();
    for (final l in lines) {
      total.add(l);
    }
    final cols = [
      ArCol(switch (_group) { 'group' => e ? 'Vendor group / bill' : 'กลุ่มผู้ขาย / ใบตั้งหนี้', 'month' => e ? 'Month / bill' : 'เดือน / ใบตั้งหนี้', _ => e ? 'Vendor / bill' : 'ผู้ขาย / ใบตั้งหนี้' }, 7.5),
      ArCol(e ? 'Bills' : 'ใบ', 1.3, fmt: ArFmt.int),
      ArCol('${e ? 'Amount' : 'ยอดเงิน'} $base', 2.8, fmt: ArFmt.money),
      ArCol(e ? 'Credit term (days)' : 'เครดิต (วัน)', 1.8, fmt: ArFmt.qty),
      ArCol(e ? 'Paid in full' : 'จ่ายครบ', 1.5, fmt: ArFmt.int),
      ArCol(e ? 'Days to pay' : 'วันที่ใช้จ่าย', 1.8, fmt: ArFmt.qty),
      ArCol(e ? 'Early / on time / late' : 'ก่อน / ตรง / หลังกำหนด', 2.6),
      ArCol(e ? '% late' : '% จ่ายช้า', 1.5, fmt: ArFmt.pct),
      ArCol(e ? 'Avg days late' : 'ช้าเฉลี่ย (วัน)', 1.7, fmt: ArFmt.qty),
      ArCol(e ? 'Unpaid' : 'ค้างจ่าย', 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Overdue' : 'เลยกำหนด', 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Most days overdue' : 'เลยนานสุด (วัน)', 1.8, fmt: ArFmt.int),
    ];
    List<Object?> gCells(String label, _G g) => [
          label,
          g.n,
          g.amount,
          g.avgTerm,
          g.paid,
          g.avgPay,
          g.paid == 0 ? '' : '${g.early} / ${g.onTime} / ${g.late}',
          g.latePct,
          g.avgLate,
          g.balance,
          g.overdue,
          g.overdueN == 0 ? null : g.maxOver,
        ];
    final rows = <ArRow>[];
    for (final k in keys) {
      rows.add(ArRow(_list ? ArRowKind.group : ArRowKind.detail, gCells(labelOf(groups[k]!.first), gs[k]!)));
      if (_list) {
        for (final l in groups[k]!) {
          final d = DateTime.tryParse('${l.r['doc_date']}'), due = DateTime.tryParse('${l.r['due_date']}'), pd = DateTime.tryParse('${l.r['last_paid']}');
          final st = l.paid
              ? (l.late ? (e ? 'paid ${l.vsDue} days late' : 'จ่ายช้า ${l.vsDue} วัน') : (l.early ? (e ? 'paid ${-l.vsDue!} days early' : 'จ่ายก่อน ${-l.vsDue!} วัน') : (e ? 'paid on due date' : 'จ่ายตรงกำหนด')))
              : (l.isOverdue ? (e ? '${l.overdue} days overdue' : 'เลยกำหนด ${l.overdue} วัน') : (e ? 'not yet due' : 'ยังไม่ถึงกำหนด'));
          rows.add(ArRow(
              ArRowKind.detail,
              [
                '${l.r['doc_no']}  ${d == null ? '' : purchaseYmd(d, e)}  ·  ${e ? 'due' : 'ครบกำหนด'} ${due == null ? '-' : purchaseYmd(due, e)}${pd == null ? '' : '  ·  ${e ? 'paid' : 'จ่าย'} ${purchaseYmd(pd, e)}'}  ·  $st',
                1,
                l.amount,
                l.term?.toDouble(),
                l.paid ? 1 : null,
                l.daysToPay?.toDouble(),
                '',
                null,
                l.late ? l.vsDue!.toDouble() : null,
                l.balance,
                l.isOverdue ? l.balance : null,
                l.isOverdue ? l.overdue : null,
              ],
              indent: 1,
              color: l.late || l.isOverdue ? ImKit.red : null));
        }
      }
    }
    if (rows.isNotEmpty) rows.add(ArRow(ArRowKind.total, gCells(e ? 'Grand total' : 'รวมทั้งสิ้น', total)));
    String d(double? v) => v == null ? '-' : '${v.toStringAsFixed(1)} ${e ? 'days' : 'วัน'}';
    final kpis = [
      ImKpi(e ? 'AP bills' : 'ใบตั้งหนี้', '${total.n}', '${arMoney.format(total.amount)} $base'),
      ImKpi(e ? 'Average credit term' : 'เครดิตเทอมเฉลี่ย', d(total.avgTerm), e ? 'weighted by amount' : 'ถ่วงตามยอดเงิน'),
      ImKpi(e ? 'Days to pay (paid bills)' : 'วันที่ใช้จ่าย (ใบที่จ่ายครบ)', d(total.avgPay), '${total.paid} ${e ? 'bills · weighted by amount' : 'ใบ · ถ่วงตามยอดเงิน'}'),
      ImKpi(e ? 'Paid late' : 'จ่ายหลังกำหนด', '${total.late}', '${total.latePct == null ? '-' : '${total.latePct!.toStringAsFixed(1)}%'} · ${e ? 'early' : 'จ่ายก่อน'} ${total.early}', warn: total.late > 0),
      ImKpi(e ? 'Overdue now' : 'เลยกำหนด ณ วันนี้', arMoney.format(total.overdue), '${total.overdueN} ${e ? 'bills' : 'ใบ'} · ${e ? 'unpaid' : 'ค้างจ่าย'} ${arMoney.format(total.balance)}', warn: total.overdue > 0.005),
    ];
    return ArReportResult(
      key: const ValueKey('popaymentterms'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'การจ่ายเงินเทียบเครดิตเทอม',
      fileEn: 'PaymentsVsTerms',
      condition: '$runCond${_noCash ? (e ? '  |  excl. cash purchases' : '  |  ไม่นับซื้อเงินสด') : ''}',
      summary: '${total.n} ${e ? 'bills' : 'ใบ'} · ${e ? 'days to pay' : 'วันที่ใช้จ่าย'} ${d(total.avgPay)} · ${e ? 'term' : 'เครดิต'} ${d(total.avgTerm)}',
      company: company,
      userName: userName,
      isEnglish: e,
      version: version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No AP bills in this period' : 'ไม่มีใบตั้งหนี้ในช่วงนี้',
      cellBg: (ri, ci) {
        if (ri >= rows.length) return null;
        final c = rows[ri].cells;
        if (ci == 10 && c[10] is double && (c[10] as double) > 0.005) return _warnBg;
        if (ci == 7 && c[7] is double && (c[7] as double) > 0.005) return _warnBg;
        return null;
      },
    );
  }
}
