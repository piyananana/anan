// lib/po/screens/po_without_po_screen.dart — ซื้อไม่ผ่านใบสั่งซื้อ
// (user 2026-12-21 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 2 รายงานที่ 5)
//   ยอดซื้อแยก ผ่าน PO (บรรทัดรับสินค้าอ้างบรรทัด PO หรือใบตั้งหนี้อ้าง PO) / ไม่ผ่าน PO · % ไม่ผ่าน · จำนวนเอกสารที่ไม่ผ่าน
//   แถวตามผู้ขาย/ผู้บันทึก/หมวดสินค้า/สาขา/กลุ่มผู้ขาย/บัญชีค่าใช้จ่าย/เดือน · ค่าตั้งต้นเฉพาะสินค้า (ค่าใช้จ่ายมักไม่ออก PO)
//   เกณฑ์เตือน % ไม่ผ่าน 10/20/50% · กดแถว = บรรทัดซื้อที่ไม่ผ่าน PO ของแถวนั้น
//   backend: GET /po/purchase_analysis (col_dim=none — ตัววัด net / po_net / docs_no_po, มิติ creator)
import 'package:flutter/material.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/po_purchase_filter.dart';
import '../widgets/po_purchase_lines_dialog.dart';
import '../widgets/po_report_kit.dart';

const _rowDims = ['vendor', 'creator', 'category', 'branch', 'vendor_group', 'expense_account', 'month'];
const _warnBg = Color(0xFFFBE3E1);

class PoWithoutPoScreen extends StatefulWidget {
  const PoWithoutPoScreen({super.key});
  @override
  State<PoWithoutPoScreen> createState() => _State();
}

class _State extends PurchaseReportState<PoWithoutPoScreen> {
  String _rowDim = 'vendor', _runRow = 'vendor', _sort = 'amount';
  double _thr = 20;
  bool _onlyNoPo = true;
  List<Map<String, dynamic>> _rows = [];
  Map<String, String> _runParams = {};

  @override
  void initState() {
    super.initState();
    pf.kind = 'item';
  }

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
      titleTh: 'ซื้อไม่ผ่านใบสั่งซื้อ',
      titleEn: 'Purchases Without a PO',
      onGenerate: _run,
      filters: (e) {
        final fc = pf.cards(no: 2, isEnglish: e, onChanged: () => setState(() {}), poChoice: false);
        return [
          periodCard(1, e ? 'Bill date (receipt date if not billed)' : 'วันที่ตั้งหนี้ (ยังไม่ตั้งหนี้ใช้วันที่รับของ)'),
          ...fc,
          ReportFilterCard(no: 2 + fc.length, title: e ? 'Rows' : 'แถว', color: ImKit.gMore, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final d in _rowDims) ReportChip(purchaseDimName(d, e), _rowDim == d, () => setState(() => _rowDim = d)),
            ]),
          ]),
          ReportFilterCard(no: 3 + fc.length, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
            ReportPresetBar(
                reportKey: 'po_without_po',
                current: () => {...pf.toPreset(), 'r': _rowDim, 'thr': _thr},
                onApply: (p) {
                  setState(() {
                    pf.applyPreset(p);
                    _rowDim = _rowDims.contains(p['r']) ? '${p['r']}' : 'vendor';
                    _thr = (p['thr'] as num?)?.toDouble() ?? 20;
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
      Text(e ? 'Flag over:' : 'เตือนเกิน:', style: label),
      for (final t in const [10.0, 20.0, 50.0]) ReportChip('${t.toStringAsFixed(0)}%', _thr == t, () => bump(() => _thr = t)),
      const SizedBox(width: 12),
      ReportChip(e ? 'Only rows bought without PO' : 'เฉพาะแถวที่มีซื้อไม่ผ่าน PO', _onlyNoPo, () => bump(() => _onlyNoPo = !_onlyNoPo)),
      const SizedBox(width: 12),
      Text(e ? 'Sort:' : 'เรียง:', style: label),
      for (final s in const ['amount', 'pct', 'code'])
        ReportChip(switch (s) { 'pct' => e ? 'Highest %' : '% มากก่อน', 'code' => e ? 'By code' : 'ตามรหัส', _ => e ? 'Highest amount' : 'ยอดมากก่อน' }, _sort == s, () => bump(() => _sort = s)),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    double net(Map<String, dynamic> r) => arNum(r['net']);
    double withPo(Map<String, dynamic> r) => arNum(r['po_net']);
    double noPo(Map<String, dynamic> r) => net(r) - withPo(r);
    double? pct(Map<String, dynamic> r) => net(r).abs() < 0.005 ? null : noPo(r) / net(r) * 100;
    final total = _rows.firstWhere((r) => r['g_row'] == 1, orElse: () => const {});
    final rs = _rows.where((r) => r['g_row'] == 0 && (!_onlyNoPo || noPo(r).abs() > 0.005)).toList()
      ..sort((a, b) => switch (_sort) {
            'pct' => (pct(b) ?? -1).compareTo(pct(a) ?? -1),
            'code' => _rowLabel(a, e).compareTo(_rowLabel(b, e)),
            _ => noPo(b).compareTo(noPo(a)),
          });
    final cols = [
      ArCol(purchaseDimName(_runRow, e), 9),
      ArCol('${e ? 'Net purchases' : 'ยอดซื้อสุทธิ'} $base', 3, fmt: ArFmt.money),
      ArCol(e ? 'Via PO' : 'ผ่าน PO', 3, fmt: ArFmt.money),
      ArCol(e ? 'Without PO' : 'ไม่ผ่าน PO', 3, fmt: ArFmt.money),
      ArCol(e ? '% without PO' : '% ไม่ผ่าน PO', 2, fmt: ArFmt.pct),
      ArCol(e ? 'Docs' : 'เอกสาร', 1.5, fmt: ArFmt.int),
      ArCol(e ? 'Docs without PO' : 'เอกสารไม่ผ่าน PO', 2, fmt: ArFmt.int),
      ArCol(e ? 'Vendors' : 'ผู้ขาย', 1.5, fmt: ArFmt.int),
    ];
    List<Object?> cells(String label, Map<String, dynamic> r) => [label, net(r), withPo(r), noPo(r), pct(r), arNum(r['docs']), arNum(r['docs_no_po']), arNum(r['vendors'])];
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
    final over = all.where((r) => (pct(r) ?? 0) > _thr).length;
    final tp = pct(total);
    final kpis = [
      ImKpi(e ? 'Net purchases' : 'ยอดซื้อสุทธิ', '${arMoney.format(net(total))} $base', pf.kind == 'all' ? '' : PurchaseFilter.kindName(pf.kind, e)),
      ImKpi(e ? 'Without a PO' : 'ไม่ผ่านใบสั่งซื้อ', arMoney.format(noPo(total)), tp == null ? '' : '${tp.toStringAsFixed(1)}% ${e ? 'of purchases' : 'ของยอดซื้อ'}', warn: (tp ?? 0) > _thr),
      ImKpi(e ? 'Documents without PO' : 'เอกสารไม่ผ่าน PO', '${arNum(total['docs_no_po']).toInt()}', '${e ? 'of' : 'จาก'} ${arNum(total['docs']).toInt()} ${e ? 'documents' : 'เอกสาร'}'),
      ImKpi('${purchaseDimName(_runRow, e)} ${e ? 'over' : 'เกิน'} ${_thr.toStringAsFixed(0)}%', '$over', '${e ? 'of' : 'จาก'} ${all.length}', warn: over > 0),
    ];
    return ArReportResult(
      key: const ValueKey('powithoutpo'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ซื้อไม่ผ่านใบสั่งซื้อ',
      fileEn: 'PurchasesWithoutPO',
      condition: '$runCond  |  ${e ? 'flag over' : 'เกณฑ์'} ${_thr.toStringAsFixed(0)}%',
      summary: '${rs.length} ${e ? 'rows' : 'แถว'} · ${e ? 'without PO' : 'ไม่ผ่าน PO'} ${arMoney.format(noPo(total))} $base',
      company: company,
      userName: userName,
      isEnglish: e,
      version: version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: _onlyNoPo ? (e ? 'Everything was bought with a PO' : 'ซื้อผ่านใบสั่งซื้อทั้งหมด') : (e ? 'No purchases match the conditions' : 'ไม่มียอดซื้อตามเงื่อนไข'),
      cellBg: (ri, ci) {
        if (ci != 4 || ri >= shown.length || shown[ri] == null) return null;
        return (pct(shown[ri]!) ?? 0) > _thr ? _warnBg : null;
      },
      onCustomer: (code, name) => showPurchaseLines(context,
          params: {..._runParams, 'po_link': 'without', 'drill_dim': _runRow, 'drill_key': code.replaceFirst('K:', '')}, title: '${purchaseDimName(_runRow, e)}: $name  ·  ${e ? 'without PO' : 'ไม่ผ่าน PO'}', isEnglish: e),
    );
  }
}
