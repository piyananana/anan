// lib/po/screens/po_purchase_return_screen.dart — การส่งคืนสินค้าให้ผู้ขาย
// (user 2026-12-21 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 2 รายงานที่ 3)
//   ยอดซื้อ = บรรทัดซื้อ (ไม่รวมส่งคืน/ลดหนี้/เพิ่มหนี้) · ส่งคืน = IM '15' ส่งคืนสินค้า และ AP '55' ลดหนี้ใบแจ้งหนี้
//   ส่วนลดรับ = IM '20' / AP '30' · เพิ่มหนี้ = IM '25' / AP '35','50' · % ส่งคืนต่อยอดซื้อ (มูลค่า) และจำนวนที่คืน
//   แถวตามผู้ขาย/สินค้า/หมวด/ยี่ห้อ/กลุ่มผู้ขาย/เดือน · เกณฑ์เตือน % คืน 1/2/5% · กดแถว = บรรทัดซื้อ
//   ยังไม่มีรหัสเหตุผลการส่งคืน (ระยะ 3) — แยกตามสาเหตุไม่ได้
//   backend: GET /po/purchase_analysis (col_dim=none — ตัววัด purch_net / return_goods / return_qty / disc_note / debit_note)
import 'package:flutter/material.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../../so/widgets/so_return_reason.dart';
import '../widgets/po_purchase_filter.dart';
import '../widgets/po_purchase_lines_dialog.dart';
import '../widgets/po_report_kit.dart';

const _rowDims = ['vendor', 'item', 'category', 'brand', 'vendor_group', 'month', 'reason', 'reason_cat'];
// แถวตามเหตุผล (ระยะ 3): ยอดซื้ออยู่ในแถว '-' จึงคิด % ส่งคืนเทียบยอดซื้อรวมแทนยอดซื้อของแถว
bool _isReasonDim(String d) => d == 'reason' || d == 'reason_cat';
const _warnBg = Color(0xFFFBE3E1);

class PoPurchaseReturnScreen extends StatefulWidget {
  const PoPurchaseReturnScreen({super.key});
  @override
  State<PoPurchaseReturnScreen> createState() => _State();
}

class _State extends PurchaseReportState<PoPurchaseReturnScreen> {
  String _rowDim = 'vendor', _runRow = 'vendor', _sort = 'pct', _show = 'ret';
  double _thr = 2;
  List<Map<String, dynamic>> _rows = [];
  Map<String, String> _runParams = {};

  Future<void> _run() => generate(() async {
        final e = isEnglish;
        final p = {'date_from': arYmd.format(from), 'date_to': arYmd.format(to), ...pf.params(), 'line_kind': 'item'};
        final j = await poGet('purchase_analysis', {...p, 'row_dim': _rowDim, 'col_dim': 'none'});
        if (!mounted) return;
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _runRow = _rowDim;
        _runParams = p;
        runCond = [periodLabel(e), '${e ? 'Rows' : 'แถว'}: ${purchaseDimName(_rowDim, e)}', pf.label(e)].where((s) => s.isNotEmpty).join('  |  ');
      }, checkSources: true);

  @override
  Widget build(BuildContext context) => shell(context,
      titleTh: 'การส่งคืนสินค้าให้ผู้ขาย',
      titleEn: 'Returns to Vendors',
      onGenerate: _run,
      filters: (e) {
        final fc = pf.cards(no: 2, isEnglish: e, onChanged: () => setState(() {}), kindChoice: false);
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
                reportKey: 'po_purchase_return',
                current: () => {...pf.toPreset(), 'r': _rowDim, 'thr': _thr},
                onApply: (p) {
                  setState(() {
                    pf.applyPreset(p);
                    _rowDim = _rowDims.contains(p['r']) ? '${p['r']}' : 'vendor';
                    _thr = (p['thr'] as num?)?.toDouble() ?? 2;
                  });
                  _run();
                }),
          ]),
        ];
      },
      result: _result);

  String _rowLabel(Map<String, dynamic> r, bool e) {
    if (_isReasonDim(_runRow)) {
      if (r['rk'] == '-') return e ? '(purchases / debit notes, not a return)' : '(ซื้อ / เพิ่มหนี้ ไม่ใช่การส่งคืน)';
      if (r['rk'] == null) return e ? '(no reason given)' : '(ไม่ได้ระบุเหตุผล)';
      if (_runRow == 'reason_cat') return poReturnReasonCategoryName('${r['rcode']}', e);
    }
    if (r['rk'] == null) return e ? '(not specified)' : '(ไม่ระบุ)';
    final code = '${r['rcode'] ?? ''}'.trim();
    final th = '${r['rname'] ?? ''}'.trim(), en = '${r['rname_en'] ?? ''}'.trim();
    final name = e && en.isNotEmpty ? en : th;
    return code.isEmpty ? name : (name.isEmpty || name == code ? code : '$code  $name');
  }

  Widget _toolbar(bool e) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(e ? 'Flag returns over:' : 'เตือนส่งคืนเกิน:', style: label),
      for (final t in const [1.0, 2.0, 5.0]) ReportChip('${t.toStringAsFixed(0)}%', _thr == t, () => bump(() => _thr = t)),
      const SizedBox(width: 12),
      Text(e ? 'Show:' : 'แสดง:', style: label),
      for (final s in const ['ret', 'all'])
        ReportChip(s == 'ret' ? (e ? 'With returns or notes' : 'มีส่งคืน/ส่วนลด/เพิ่มหนี้') : (e ? 'All' : 'ทั้งหมด'), _show == s, () => bump(() => _show = s)),
      const SizedBox(width: 12),
      Text(e ? 'Sort:' : 'เรียง:', style: label),
      for (final s in const ['pct', 'value', 'code'])
        ReportChip(switch (s) { 'value' => e ? 'Highest returns' : 'มูลค่าคืนมากก่อน', 'code' => e ? 'By code' : 'ตามรหัส', _ => e ? 'Highest return %' : '% คืนมากก่อน' }, _sort == s,
            () => bump(() => _sort = s)),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    double buy(Map<String, dynamic> r) => arNum(r['purch_net']);
    double ret(Map<String, dynamic> r) => arNum(r['return_goods']);
    final total = _rows.firstWhere((r) => r['g_row'] == 1, orElse: () => const {});
    final byReason = _isReasonDim(_runRow);
    double? pct(Map<String, dynamic> r) {
      final b = byReason ? buy(total) : buy(r);
      return b.abs() < 0.005 ? null : ret(r) / b * 100;
    }
    final rs = _rows.where((r) => r['g_row'] == 0).where((r) => _show == 'all' || ret(r) > 0.005 || arNum(r['disc_note']) > 0.005 || arNum(r['debit_note']).abs() > 0.005).toList()
      ..sort((a, b) => switch (_sort) {
            'value' => ret(b).compareTo(ret(a)),
            'code' => _rowLabel(a, e).compareTo(_rowLabel(b, e)),
            _ => (pct(b) ?? (ret(b) > 0 ? 1e9 : -1)).compareTo(pct(a) ?? (ret(a) > 0 ? 1e9 : -1)),
          });
    final cols = [
      ArCol(purchaseDimName(_runRow, e), 9),
      ArCol('${e ? 'Purchases' : 'ยอดซื้อ'} $base', 3, fmt: ArFmt.money),
      ArCol(e ? 'Returned' : 'มูลค่าส่งคืน', 2.8, fmt: ArFmt.money),
      ArCol(byReason ? (e ? '% of all purchases' : '% ของยอดซื้อรวม') : (e ? '% returned' : '% ส่งคืน'), 1.8, fmt: ArFmt.pct),
      ArCol(e ? 'Qty returned (base)' : 'จำนวนคืน (หน่วยหลัก)', 2.4, fmt: ArFmt.qty),
      ArCol(e ? 'Return docs' : 'ใบส่งคืน', 1.6, fmt: ArFmt.int),
      ArCol(e ? 'Discount notes' : 'ส่วนลดรับ', 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Debit notes' : 'เพิ่มหนี้', 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Net purchases' : 'ยอดซื้อสุทธิ', 3, fmt: ArFmt.money),
    ];
    List<Object?> cells(String label, Map<String, dynamic> r) =>
        [label, buy(r), ret(r), pct(r), arNum(r['return_qty']), arNum(r['return_docs']), arNum(r['disc_note']), arNum(r['debit_note']), arNum(r['net'])];
    final shown = <Map<String, dynamic>?>[];
    final rows = <ArRow>[];
    for (final r in rs) {
      rows.add(ArRow(ArRowKind.detail, cells(_rowLabel(r, e), r), customerCode: 'K:${r['rk'] ?? ''}', customerName: _rowLabel(r, e)));
      shown.add(r);
    }
    if (rs.isNotEmpty) {
      rows.add(ArRow(ArRowKind.total, cells(e ? 'Grand total' : 'รวมทั้งสิ้น', total)));
      shown.add(null);
    }
    final all = _rows.where((r) => r['g_row'] == 0).toList();
    final withRet = all.where((r) => ret(r) > 0.005).length;
    final noReason = byReason ? all.where((r) => r['rk'] == null).fold<double>(0, (s, r) => s + ret(r) + arNum(r['disc_note'])) : 0.0;
    final over = all.where((r) => (pct(r) ?? 0) > _thr).length;
    final tp = pct(total);
    final kpis = [
      ImKpi(e ? 'Purchases' : 'ยอดซื้อ', '${arMoney.format(buy(total))} $base', e ? 'before returns and notes' : 'ก่อนส่งคืนและลดหนี้'),
      ImKpi(e ? 'Returned to vendors' : 'ส่งคืนผู้ขาย', arMoney.format(ret(total)), '${tp == null ? '-' : '${tp.toStringAsFixed(2)}%'} · ${arNum(total['return_docs']).toInt()} ${e ? 'docs' : 'ใบ'}', warn: ret(total) > 0.005),
      if (byReason)
        ImKpi(e ? 'Without a reason' : 'ไม่ได้ระบุเหตุผล', arMoney.format(noReason), e ? 'returns + discount notes' : 'ส่งคืน + ส่วนลดรับ', warn: noReason > 0.005)
      else
        ImKpi('${purchaseDimName(_runRow, e)} ${e ? 'with returns' : 'ที่มีส่งคืน'}', '$withRet', '${e ? 'over' : 'เกิน'} ${_thr.toStringAsFixed(0)}%: $over', warn: over > 0),
      ImKpi(e ? 'Discount notes' : 'ส่วนลดรับ', arMoney.format(arNum(total['disc_note'])), e ? 'IM 20 / AP 30' : 'IM 20 / AP 30'),
      ImKpi(e ? 'Debit notes' : 'เพิ่มหนี้', arMoney.format(arNum(total['debit_note'])), e ? 'price increases after purchase' : 'ปรับราคาเพิ่มหลังซื้อ'),
    ];
    return ArReportResult(
      key: const ValueKey('popurchasereturn'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ส่งคืนสินค้าให้ผู้ขาย',
      fileEn: 'ReturnsToVendors',
      condition: '$runCond  |  ${e ? 'flag over' : 'เกณฑ์'} ${_thr.toStringAsFixed(0)}%',
      summary: '${rs.length} ${e ? 'rows' : 'แถว'} · ${e ? 'returned' : 'ส่งคืน'} ${arMoney.format(ret(total))} $base',
      company: company,
      userName: userName,
      isEnglish: e,
      version: version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: _show == 'ret' ? (e ? 'No returns, discount or debit notes in this period' : 'ไม่มีการส่งคืน ส่วนลดรับ หรือเพิ่มหนี้ในช่วงนี้') : (e ? 'No purchases match the conditions' : 'ไม่มียอดซื้อตามเงื่อนไข'),
      cellBg: (ri, ci) {
        if (ci != 3 || ri >= shown.length || shown[ri] == null) return null;
        return (pct(shown[ri]!) ?? 0) > _thr ? _warnBg : null;
      },
      onCustomer: (code, name) => showPurchaseLines(context, params: {..._runParams, 'drill_dim': _runRow, 'drill_key': code.replaceFirst('K:', '')}, title: '${purchaseDimName(_runRow, e)}: $name', isEnglish: e),
    );
  }
}
