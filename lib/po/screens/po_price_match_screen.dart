// lib/po/screens/po_price_match_screen.dart — ราคาไม่ตรงกัน PO / รับสินค้า / ใบแจ้งหนี้ (เทียบ 3 จุด)
// (user 2026-12-21 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 2 รายงานที่ 1)
//   บรรทัดรับสินค้าที่อ้างบรรทัดใบสั่งซื้อ · ราคาต่อหน่วยหลัก บาท ก่อน VAT หลังส่วนลด: PO / ตอนรับ / ใบแจ้งหนี้ (ว่างถ้ายังไม่ตั้งหนี้)
//   ผลต่าง % รับเทียบ PO และใบแจ้งหนี้เทียบ PO · มูลค่าผลต่าง = (ราคาจริง − ราคา PO) × จำนวน (ราคาจริง = ใบแจ้งหนี้ ถ้าไม่มีใช้ราคาตอนรับ)
//   จำนวน: รับสะสมของบรรทัด PO เทียบจำนวนสั่ง (รับเกิน) · เกณฑ์ 0/1/3/5% · จัดกลุ่มผู้ขาย/ใบสั่งซื้อ/สินค้า · กดเลขที่ PO เปิดเอกสาร
//   backend: GET /po/price_match (controllers/po/poPurchaseAnalysisController.js)
import 'package:flutter/material.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/po_purchase_filter.dart';
import '../widgets/po_report_kit.dart';
import '../../im/models/im_uom.dart';

const _warnBg = Color(0xFFFBE3E1);

double? _pct(double? a, double? b) => a == null || b == null || b.abs() < 0.000001 ? null : (a / b - 1) * 100;

class _L {
  final Map<String, dynamic> r;
  _L(this.r);
  double get qty => arNum(r['qty']);
  double? get po => r['po_price'] == null ? null : arNum(r['po_price']);
  double? get recv => r['recv_price'] == null ? null : arNum(r['recv_price']);
  double? get bill => r['bill_price'] == null ? null : arNum(r['bill_price']);
  double? get actual => bill ?? recv;
  double? get recvPct => _pct(recv, po);
  double? get billPct => _pct(bill, po);
  double get effect => po == null || actual == null ? 0 : (actual! - po!) * qty;
  double get poQty => arNum(r['po_qty_base']);
  double get poRecv => arNum(r['po_recv_base']);
  bool get overQty => poRecv > poQty + 0.000001;
  bool flagged(double thr) => (recvPct ?? 0).abs() > thr || (billPct ?? 0).abs() > thr || overQty;
  String vend(bool e) => [r['vendor_code'], imName(r, 'vendor_name_th', 'vendor_name_en', e)].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');
  String item(bool e) => [r['item_code'], e && '${r['item_name_en'] ?? ''}'.trim().isNotEmpty ? r['item_name_en'] : r['item_name']].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');
}

class PoPriceMatchScreen extends StatefulWidget {
  const PoPriceMatchScreen({super.key});
  @override
  State<PoPriceMatchScreen> createState() => _State();
}

class _State extends PurchaseReportState<PoPriceMatchScreen> {
  List<_L> _rows = [];
  bool _truncated = false;
  double _thr = 1;
  String _group = 'vendor', _show = 'flag';

  Future<void> _run() => generate(() async {
        final e = isEnglish;
        final j = await poGet('price_match', {'date_from': arYmd.format(from), 'date_to': arYmd.format(to), ...pf.params(), 'line_kind': 'item'});
        if (!mounted) return;
        _rows = [for (final x in (j['rows'] as List? ?? const [])) _L(Map<String, dynamic>.from(x as Map))];
        _truncated = j['truncated'] == true;
        runCond = [periodLabel(e), pf.label(e)].where((s) => s.isNotEmpty).join('  |  ');
        if (_truncated) snack(e ? 'Showing the first 20,000 lines only' : 'แสดงเพียง 20,000 บรรทัดแรก', color: Colors.orange.shade800);
      }, checkSources: true);

  @override
  Widget build(BuildContext context) => shell(context,
      titleTh: 'ราคาไม่ตรงกัน PO / รับสินค้า / ใบแจ้งหนี้',
      titleEn: 'PO / Receipt / Invoice Price Match',
      onGenerate: _run,
      filters: (e) {
        final fc = pf.cards(no: 2, isEnglish: e, onChanged: () => setState(() {}), kindChoice: false, poChoice: false);
        return [
            periodCard(1, e ? 'Bill date (receipt date if not billed)' : 'วันที่ตั้งหนี้ (ยังไม่ตั้งหนี้ใช้วันที่รับของ)'),
            ...fc,
            ReportFilterCard(no: 2 + fc.length, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
              ReportPresetBar(
                  reportKey: 'po_price_match',
                  current: () => {...pf.toPreset(), 'thr': _thr, 'g': _group},
                  onApply: (p) {
                    setState(() {
                      pf.applyPreset(p);
                      _thr = (p['thr'] as num?)?.toDouble() ?? 1;
                      _group = const ['vendor', 'po', 'item'].contains(p['g']) ? '${p['g']}' : 'vendor';
                    });
                    _run();
                  }),
            ]),
          ];
      },
      result: _result);

  Widget _toolbar(bool e) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(e ? 'Flag differences over:' : 'เตือนผลต่างเกิน:', style: label),
      for (final t in const [0.0, 1.0, 3.0, 5.0]) ReportChip('${t.toStringAsFixed(0)}%', _thr == t, () => bump(() => _thr = t)),
      const SizedBox(width: 12),
      Text(e ? 'Show:' : 'แสดง:', style: label),
      ReportChip(e ? 'Mismatches only' : 'เฉพาะที่ไม่ตรง', _show == 'flag', () => bump(() => _show = 'flag')),
      ReportChip(e ? 'All lines' : 'ทุกบรรทัด', _show == 'all', () => bump(() => _show = 'all')),
      const SizedBox(width: 12),
      Text(e ? 'Group by:' : 'จัดกลุ่ม:', style: label),
      for (final g in const ['vendor', 'po', 'item'])
        ReportChip(switch (g) { 'po' => e ? 'Purchase order' : 'ใบสั่งซื้อ', 'item' => e ? 'Item' : 'สินค้า', _ => e ? 'Vendor' : 'ผู้ขาย' }, _group == g, () => bump(() => _group = g)),
      const SizedBox(width: 12),
      Container(width: 14, height: 14, decoration: BoxDecoration(color: _warnBg, border: Border.all(color: const Color(0xFFE4A9A3)), borderRadius: BorderRadius.circular(3))),
      Text(e ? 'over the flag % or over-received' : 'เกินเกณฑ์ หรือรับเกินจำนวนสั่ง', style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    final lines = _rows.where((l) => _show == 'all' || l.flagged(_thr)).toList();
    String keyOf(_L l) => switch (_group) { 'po' => '${l.r['po_id']}', 'item' => '${l.r['item_id']}', _ => '${l.r['vendor_id']}' };
    String labelOf(_L l) => switch (_group) { 'po' => '${l.r['po_doc_no']}  ·  ${l.vend(e)}', 'item' => l.item(e), _ => l.vend(e) };
    final groups = <String, List<_L>>{};
    for (final l in lines) {
      (groups[keyOf(l)] ??= []).add(l);
    }
    final keys = groups.keys.toList()..sort((a, b) => groups[b]!.fold(0.0, (s, l) => s + l.effect.abs()).compareTo(groups[a]!.fold(0.0, (s, l) => s + l.effect.abs())));
    final cols = [
      ArCol(e ? 'Receipt / item' : 'ใบรับ / สินค้า', 7),
      ArCol(e ? 'PO' : 'ใบสั่งซื้อ', 2.6),
      ArCol(e ? 'Qty (base)' : 'จำนวน (หน่วยหลัก)', 2.2, fmt: ArFmt.qty),
      ArCol(e ? 'Unit' : 'หน่วย', 1.3),
      ArCol(e ? 'PO price' : 'ราคา PO', 2.3, fmt: ArFmt.money),
      ArCol(e ? 'Receipt price' : 'ราคาตอนรับ', 2.3, fmt: ArFmt.money),
      ArCol(e ? 'Invoice price' : 'ราคาใบแจ้งหนี้', 2.3, fmt: ArFmt.money),
      ArCol(e ? 'Receipt vs PO' : 'รับเทียบ PO', 1.9, fmt: ArFmt.pct),
      ArCol(e ? 'Invoice vs PO' : 'ใบแจ้งหนี้เทียบ PO', 1.9, fmt: ArFmt.pct),
      ArCol('${e ? 'Price effect' : 'มูลค่าผลต่าง'} $base', 2.6, fmt: ArFmt.money),
      ArCol(e ? 'Ordered / received' : 'สั่ง / รับสะสม', 2.8),
    ];
    final rows = <ArRow>[];
    final shownLines = <_L?>[];
    for (final k in keys) {
      final g = groups[k]!;
      final eff = g.fold(0.0, (s, l) => s + l.effect);
      rows.add(ArRow(ArRowKind.group, ['${labelOf(g.first)}  (${g.length})', '', null, '', null, null, null, null, null, eff, '']));
      shownLines.add(null);
      for (final l in g) {
        final d = DateTime.tryParse('${l.r['doc_date']}');
        final doc = '${l.r['doc_no']}${l.r['ap_doc_no'] != null && l.r['ap_doc_no'] != l.r['doc_no'] ? ' / ${l.r['ap_doc_no']}' : ''}';
        rows.add(ArRow(
            ArRowKind.detail,
            [
              '${d == null ? '' : purchaseYmd(d, e)}  $doc  ·  ${_group == 'item' ? l.vend(e) : l.item(e)}',
              '${l.r['po_doc_no'] ?? ''}',
              l.qty,
              uomNameText(l.r['base_uom_name_th']?.toString(), l.r['base_uom_name_en']?.toString(), e, l.r['base_uom']?.toString()),
              l.po,
              l.recv,
              l.bill,
              l.recvPct,
              l.billPct,
              l.effect,
              '${arFmt(l.poQty, const ArCol('', 1, fmt: ArFmt.qty))} / ${arFmt(l.poRecv, const ArCol('', 1, fmt: ArFmt.qty))}',
            ],
            indent: 1,
            customerCode: 'PO:${l.r['po_id']}',
            customerName: '${l.r['po_doc_no']}',
            color: l.effect > 0.005 ? ImKit.red : null));
        shownLines.add(l);
      }
    }
    final totEff = lines.fold(0.0, (s, l) => s + l.effect);
    if (rows.isNotEmpty) {
      rows.add(ArRow(ArRowKind.total, [e ? 'Grand total' : 'รวมทั้งสิ้น', '', null, '', null, null, null, null, null, totEff, '']));
      shownLines.add(null);
    }

    final all = _rows;
    final flagged = all.where((l) => l.flagged(_thr)).toList();
    final up = all.fold(0.0, (s, l) => s + (l.effect > 0 ? l.effect : 0));
    final down = all.fold(0.0, (s, l) => s + (l.effect < 0 ? l.effect : 0));
    final unbilled = all.where((l) => l.bill == null).length;
    final overQty = all.where((l) => l.overQty).map((l) => l.r['po_id']).toSet().length;
    final kpis = [
      ImKpi(e ? 'Receipt lines with a PO' : 'บรรทัดรับที่อ้าง PO', '${all.length}', '${e ? 'not billed yet' : 'ยังไม่ตั้งหนี้'} $unbilled'),
      ImKpi(e ? 'Price / qty mismatches' : 'ราคา/จำนวนไม่ตรง', '${flagged.length}', '${e ? 'over' : 'เกิน'} ${_thr.toStringAsFixed(0)}% ${e ? 'or over-received' : 'หรือรับเกิน'}', warn: flagged.isNotEmpty),
      ImKpi(e ? 'Paid above PO price' : 'จ่ายสูงกว่าราคา PO', arMoney.format(up), '$base ${e ? 'more than ordered' : 'มากกว่าที่สั่ง'}', warn: up > 0.005),
      ImKpi(e ? 'Below PO price' : 'ต่ำกว่าราคา PO', arMoney.format(-down), base),
      ImKpi(e ? 'POs over-received' : 'PO ที่รับเกินจำนวน', '$overQty', e ? 'received more than ordered' : 'รับมากกว่าจำนวนสั่ง', warn: overQty > 0),
    ];
    return ArReportResult(
      key: const ValueKey('popricematch'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ราคาไม่ตรงกัน PO',
      fileEn: 'PriceMatch',
      condition: '$runCond  |  ${e ? 'flag over' : 'เกณฑ์'} ${_thr.toStringAsFixed(0)}%${_show == 'flag' ? (e ? ' · mismatches only' : ' · เฉพาะที่ไม่ตรง') : ''}',
      summary: [
        '${lines.length} ${e ? 'lines' : 'บรรทัด'}',
        '${e ? 'price effect' : 'มูลค่าผลต่าง'} ${arMoney.format(totEff)} $base',
        e ? 'prices per base unit, before VAT, in base currency' : 'ราคาต่อหน่วยหลัก ก่อน VAT สกุลเงินหลัก',
      ].join(' · '),
      company: company,
      userName: userName,
      isEnglish: e,
      version: version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: _show == 'flag' ? (e ? 'No mismatches — all prices match the PO' : 'ไม่มีรายการที่ไม่ตรง ราคาตรงกับใบสั่งซื้อทั้งหมด') : (e ? 'No receipts against POs in this period' : 'ไม่มีการรับสินค้าที่อ้างใบสั่งซื้อในช่วงนี้'),
      cellBg: (ri, ci) {
        if (ri >= shownLines.length || shownLines[ri] == null) return null;
        final l = shownLines[ri]!;
        if (ci == 7 && (l.recvPct ?? 0).abs() > _thr) return _warnBg;
        if (ci == 8 && (l.billPct ?? 0).abs() > _thr) return _warnBg;
        if (ci == 10 && l.overQty) return _warnBg;
        return null;
      },
      onCustomer: (code, name) {
        if (code.startsWith('PO:')) showPoDocView(context, kind: 'PO', id: int.parse(code.substring(3)), docNo: name, isEnglish: e);
      },
    );
  }
}
