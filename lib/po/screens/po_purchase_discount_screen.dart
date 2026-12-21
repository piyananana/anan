// lib/po/screens/po_purchase_discount_screen.dart — ส่วนลดที่ได้รับจากผู้ขาย
// (user 2026-12-21 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 2 รายงานที่ 2)
//   ส่วนลดในบรรทัด = ยอดซื้อก่อนส่วนลด − ยอดซื้อสุทธิ ของบรรทัดซื้อ (ไม่รวมส่งคืน/ลดหนี้/เพิ่มหนี้)
//   ส่วนลดรับภายหลัง = ใบส่วนลดรับ IM '20' และใบส่วนลดรับเจ้าหนี้ AP '30' · รวมส่วนลด = ในบรรทัด + ภายหลัง
//   % ของยอดซื้อก่อนส่วนลด · แถวตามผู้ขาย/กลุ่มผู้ขาย/สินค้า/หมวด/ยี่ห้อ/เดือน/สาขา · กดแถว = บรรทัดซื้อ
//   backend: GET /po/purchase_analysis (col_dim=none — ตัววัด purch_gross / purch_net / disc_note) — ไม่มี API แยก
import 'package:flutter/material.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/po_purchase_filter.dart';
import '../widgets/po_purchase_lines_dialog.dart';
import '../widgets/po_report_kit.dart';

const _rowDims = ['vendor', 'vendor_group', 'item', 'category', 'brand', 'month', 'branch'];

class PoPurchaseDiscountScreen extends StatefulWidget {
  const PoPurchaseDiscountScreen({super.key});
  @override
  State<PoPurchaseDiscountScreen> createState() => _State();
}

class _State extends PurchaseReportState<PoPurchaseDiscountScreen> {
  String _rowDim = 'vendor', _runRow = 'vendor', _sort = 'disc', _show = 'all';
  List<Map<String, dynamic>> _rows = [];
  Map<String, String> _runParams = {};

  Future<void> _run() => generate(() async {
        final e = isEnglish;
        final p = {'date_from': arYmd.format(from), 'date_to': arYmd.format(to), ...pf.params()};
        final j = await poGet('purchase_analysis', {...p, 'row_dim': _rowDim, 'col_dim': 'none'});
        if (!mounted) return;
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _runRow = _rowDim;
        _runParams = p;
        runCond = [periodLabel(e), '${e ? 'Rows' : 'แถว'}: ${purchaseDimName(_rowDim, e)}', pf.label(e)].where((s) => s.isNotEmpty).join('  |  ');
      }, checkSources: true);

  @override
  Widget build(BuildContext context) => shell(context,
      titleTh: 'ส่วนลดที่ได้รับ',
      titleEn: 'Discounts Received',
      onGenerate: _run,
      filters: (e) {
        final fc = pf.cards(no: 2, isEnglish: e, onChanged: () => setState(() {}));
        return [
          periodCard(1, e ? 'Bill / credit note date (receipt date if not billed)' : 'วันที่ตั้งหนี้ / ลดหนี้ (ยังไม่ตั้งหนี้ใช้วันที่รับของ)'),
          ...fc,
          ReportFilterCard(no: 2 + fc.length, title: e ? 'Rows' : 'แถว', color: ImKit.gMore, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final d in _rowDims) ReportChip(purchaseDimName(d, e), _rowDim == d, () => setState(() => _rowDim = d)),
            ]),
          ]),
          ReportFilterCard(no: 3 + fc.length, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
            ReportPresetBar(
                reportKey: 'po_purchase_discount',
                current: () => {...pf.toPreset(), 'r': _rowDim},
                onApply: (p) {
                  setState(() {
                    pf.applyPreset(p);
                    _rowDim = _rowDims.contains(p['r']) ? '${p['r']}' : 'vendor';
                  });
                  _run();
                }),
          ]),
        ];
      },
      result: _result);

  String _rowLabel(Map<String, dynamic> r, bool e) {
    if (r['rk'] == null) return e ? '(not specified)' : '(ไม่ระบุ)';
    final code = '${r['rcode'] ?? ''}'.trim();
    final th = '${r['rname'] ?? ''}'.trim(), en = '${r['rname_en'] ?? ''}'.trim();
    final name = e && en.isNotEmpty ? en : th;
    return code.isEmpty ? name : (name.isEmpty || name == code ? code : '$code  $name');
  }

  Widget _toolbar(bool e) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(e ? 'Show:' : 'แสดง:', style: label),
      for (final s in const ['all', 'with', 'none'])
        ReportChip(
            switch (s) { 'with' => e ? 'With a discount' : 'มีส่วนลด', 'none' => e ? 'No discount at all' : 'ไม่ได้ส่วนลดเลย', _ => e ? 'All' : 'ทั้งหมด' }, _show == s, () => bump(() => _show = s)),
      const SizedBox(width: 12),
      Text(e ? 'Sort:' : 'เรียง:', style: label),
      for (final s in const ['disc', 'pct', 'gross', 'code'])
        ReportChip(
            switch (s) {
              'pct' => e ? 'Highest discount %' : '% ส่วนลดมากก่อน',
              'gross' => e ? 'Highest purchases' : 'ยอดซื้อมากก่อน',
              'code' => e ? 'By code' : 'ตามรหัส',
              _ => e ? 'Highest discount' : 'ส่วนลดมากก่อน',
            },
            _sort == s,
            () => bump(() => _sort = s)),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    double gross(Map<String, dynamic> r) => arNum(r['purch_gross']);
    double line(Map<String, dynamic> r) => arNum(r['purch_gross']) - arNum(r['purch_net']);
    double note(Map<String, dynamic> r) => arNum(r['disc_note']);
    double tot(Map<String, dynamic> r) => line(r) + note(r);
    double? pct(double a, double b) => b.abs() < 0.005 ? null : a / b * 100;
    final total = _rows.firstWhere((r) => r['g_row'] == 1, orElse: () => const {});
    final rs = _rows.where((r) => r['g_row'] == 0).where((r) => switch (_show) { 'with' => tot(r) > 0.005, 'none' => tot(r).abs() < 0.005 && gross(r) > 0.005, _ => true }).toList()
      ..sort((a, b) => switch (_sort) {
            'pct' => (pct(tot(b), gross(b)) ?? -1).compareTo(pct(tot(a), gross(a)) ?? -1),
            'gross' => gross(b).compareTo(gross(a)),
            'code' => _rowLabel(a, e).compareTo(_rowLabel(b, e)),
            _ => tot(b).compareTo(tot(a)),
          });
    final cols = [
      ArCol(purchaseDimName(_runRow, e), 9),
      ArCol('${e ? 'Purchases before discount' : 'ยอดซื้อก่อนส่วนลด'} $base', 3.2, fmt: ArFmt.money),
      ArCol(e ? 'Line discount' : 'ส่วนลดในบรรทัด', 2.8, fmt: ArFmt.money),
      const ArCol('%', 1.5, fmt: ArFmt.pct),
      ArCol(e ? 'Discount notes' : 'ส่วนลดรับภายหลัง', 2.8, fmt: ArFmt.money),
      ArCol(e ? 'Total discount' : 'รวมส่วนลด', 2.8, fmt: ArFmt.money),
      ArCol(e ? '% of purchases' : '% ของยอดซื้อ', 1.9, fmt: ArFmt.pct),
      ArCol(e ? 'Net purchases' : 'ยอดซื้อสุทธิ', 3, fmt: ArFmt.money),
      ArCol(e ? 'Docs' : 'เอกสาร', 1.5, fmt: ArFmt.int),
    ];
    List<Object?> cells(String label, Map<String, dynamic> r) =>
        [label, gross(r), line(r), pct(line(r), gross(r)), note(r), tot(r), pct(tot(r), gross(r)), arNum(r['net']), arNum(r['docs'])];
    final rows = <ArRow>[
      for (final r in rs) ArRow(ArRowKind.detail, cells(_rowLabel(r, e), r), customerCode: 'K:${r['rk'] ?? ''}', customerName: _rowLabel(r, e)),
      if (rs.isNotEmpty) ArRow(ArRowKind.total, cells(e ? 'Grand total' : 'รวมทั้งสิ้น', total)),
    ];
    final all = _rows.where((r) => r['g_row'] == 0).toList();
    final noDisc = all.where((r) => tot(r).abs() < 0.005 && gross(r) > 0.005).length;
    String p(double? v) => v == null ? '-' : '${v.toStringAsFixed(2)}%';
    final kpis = [
      ImKpi(e ? 'Purchases before discount' : 'ยอดซื้อก่อนส่วนลด', '${arMoney.format(gross(total))} $base', '${e ? 'net' : 'สุทธิ'} ${arMoney.format(arNum(total['net']))}'),
      ImKpi(e ? 'Line discounts' : 'ส่วนลดในบรรทัด', arMoney.format(line(total)), p(pct(line(total), gross(total)))),
      ImKpi(e ? 'Discount notes' : 'ส่วนลดรับภายหลัง', arMoney.format(note(total)), e ? 'IM / AP discount received notes' : 'ใบส่วนลดรับ IM / AP'),
      ImKpi(e ? 'Total discount' : 'รวมส่วนลด', arMoney.format(tot(total)), '${p(pct(tot(total), gross(total)))} ${e ? 'of purchases' : 'ของยอดซื้อ'}'),
      ImKpi('${purchaseDimName(_runRow, e)} ${e ? 'with no discount' : 'ที่ไม่ได้ส่วนลด'}', '$noDisc', '${e ? 'of' : 'จาก'} ${all.length}', onTap: noDisc == 0 ? null : () => bump(() => _show = 'none')),
    ];
    return ArReportResult(
      key: const ValueKey('popurchasediscount'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ส่วนลดที่ได้รับ',
      fileEn: 'DiscountsReceived',
      condition: runCond,
      summary: '${rs.length} ${e ? 'rows' : 'แถว'} · ${e ? 'total discount' : 'รวมส่วนลด'} ${arMoney.format(tot(total))} $base',
      company: company,
      userName: userName,
      isEnglish: e,
      version: version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No purchases match the conditions' : 'ไม่มียอดซื้อตามเงื่อนไข',
      onCustomer: (code, name) => showPurchaseLines(context, params: {..._runParams, 'drill_dim': _runRow, 'drill_key': code.replaceFirst('K:', '')}, title: '${purchaseDimName(_runRow, e)}: $name', isEnglish: e),
    );
  }
}
