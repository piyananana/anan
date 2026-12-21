// lib/po/screens/po_commitment_screen.dart — ภาระผูกพันจาก PO ค้างรับ (ประมาณการเงินที่ต้องจ่าย)
// (user 2026-12-21 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 2 รายงานที่ 7)
//   บรรทัดใบสั่งซื้อที่อนุมัติแล้วและยังรับไม่ครบ ณ วันนี้ · มูลค่าค้างรับ (สกุลเงินหลัก ตามอัตรา PO) ก่อน/รวม VAT
//   เดือนที่คาดว่าต้องจ่าย = วันครบกำหนดของ PO (วันที่ PO + เครดิตเทอม) — ถ้าเลยแล้วอยู่คอลัมน์ "ถึงกำหนดแล้ว"
//   คอลัมน์: ถึงกำหนดแล้ว · 6 เดือนถัดไป (เริ่มเดือนนี้) · หลังจากนั้น · รวม · แถวตามผู้ขาย/ใบสั่งซื้อ/สกุลเงิน
//   หมายเหตุ: ของยังไม่มา ผู้ขายยังไม่วางบิล วันที่จ่ายจริงจะเลื่อนตามวันรับของ — ใช้เป็นภาพรวมกระแสเงินสด
//   backend: GET /po/commitments (controllers/po/poPurchaseProcessController.js)
import 'package:flutter/material.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/po_purchase_filter.dart';
import '../widgets/po_report_kit.dart';

const _thMonths = ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _warnBg = Color(0xFFFBE3E1);

String _monthLabel(DateTime m, bool e) => '${e ? _enMonths[m.month - 1] : _thMonths[m.month - 1]} ${((e ? m.year : m.year + 543) % 100).toString().padLeft(2, '0')}';

class PoCommitmentScreen extends StatefulWidget {
  const PoCommitmentScreen({super.key});
  @override
  State<PoCommitmentScreen> createState() => _State();
}

class _State extends PurchaseReportState<PoCommitmentScreen> {
  List<Map<String, dynamic>> _rows = [];
  String _group = 'vendor';
  bool _withVat = true;
  DateTime _asOf = DateTime.now();

  Future<void> _run() => generate(() async {
        final e = isEnglish;
        final j = await poGet('commitments', pf.params(lines: false, vendorType: false));
        if (!mounted) return;
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        _asOf = DateTime.tryParse('${j['as_of']}') ?? DateTime.now();
        runCond = ['${e ? 'As of' : 'ณ วันที่'} ${purchaseYmd(_asOf, e)}', pf.label(e, lines: false)].where((s) => s.isNotEmpty).join('  |  ');
        if (j['truncated'] == true) snack(e ? 'Showing the first 20,000 lines only' : 'แสดงเพียง 20,000 บรรทัดแรก', color: Colors.orange.shade800);
      }, checkDates: false);

  @override
  Widget build(BuildContext context) => shell(context,
      titleTh: 'ภาระผูกพันจาก PO ค้างรับ',
      titleEn: 'Open PO Commitments',
      onGenerate: _run,
      filters: (e) {
        final fc = pf.cards(no: 1, isEnglish: e, onChanged: () => setState(() {}), businessType: false, lines: false, vendorType: false, warehouseLabel: e ? 'Warehouse of the PO' : 'คลังของใบสั่งซื้อ');
        return [
          ...fc,
          ReportFilterCard(no: 1 + fc.length, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
            ReportPresetBar(
                reportKey: 'po_commitment',
                current: () => {...pf.toPreset(), 'g': _group, 'vat': _withVat},
                onApply: (p) {
                  setState(() {
                    pf.applyPreset(p);
                    _group = const ['vendor', 'po', 'currency'].contains(p['g']) ? '${p['g']}' : 'vendor';
                    _withVat = p['vat'] != false;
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
      Text(e ? 'Rows:' : 'แถว:', style: label),
      for (final g in const ['vendor', 'po', 'currency'])
        ReportChip(switch (g) { 'po' => e ? 'Purchase order' : 'ใบสั่งซื้อ', 'currency' => e ? 'Currency' : 'สกุลเงิน', _ => e ? 'Vendor' : 'ผู้ขาย' }, _group == g, () => bump(() => _group = g)),
      const SizedBox(width: 12),
      ReportChip(e ? 'Including VAT' : 'รวม VAT', _withVat, () => bump(() => _withVat = true)),
      ReportChip(e ? 'Before VAT' : 'ก่อน VAT', !_withVat, () => bump(() => _withVat = false)),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    final start = DateTime(_asOf.year, _asOf.month, 1);
    final months = [for (var i = 0; i < 6; i++) DateTime(start.year, start.month + i, 1)];
    final today = DateTime(_asOf.year, _asOf.month, _asOf.day);
    // ช่อง: 0 = ถึงกำหนดแล้ว · 1..6 = เดือน · 7 = หลังจากนั้น
    int bucket(Map<String, dynamic> r) {
      final d = DateTime.tryParse('${r['pay_date']}');
      if (d == null || d.isBefore(today)) return 0;
      for (var i = 0; i < 6; i++) {
        if (d.year == months[i].year && d.month == months[i].month) return i + 1;
      }
      return 7;
    }

    double val(Map<String, dynamic> r) => _withVat ? arNum(r['total_lc']) : arNum(r['value_lc']);
    String keyOf(Map<String, dynamic> r) => switch (_group) { 'po' => '${r['po_id']}', 'currency' => '${r['currency_code'] ?? base}', _ => '${r['vendor_id']}' };
    String labelOf(Map<String, dynamic> r) {
      if (_group == 'po') {
        final d = DateTime.tryParse('${r['po_date']}');
        return '${r['po_doc_no']}  ${d == null ? '' : purchaseYmd(d, e)}  ·  ${_vend(r, e)}';
      }
      return _group == 'currency' ? '${r['currency_code'] ?? base}' : _vend(r, e);
    }

    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      (groups[keyOf(r)] ??= []).add(r);
    }
    List<double> sums(List<Map<String, dynamic>> rs) {
      final s = List<double>.filled(8, 0);
      for (final r in rs) {
        s[bucket(r)] += val(r);
      }
      return s;
    }

    final keys = groups.keys.toList()..sort((a, b) => sums(groups[b]!).fold(0.0, (x, y) => x + y).compareTo(sums(groups[a]!).fold(0.0, (x, y) => x + y)));
    final cols = [
      ArCol(switch (_group) { 'po' => e ? 'Purchase order' : 'ใบสั่งซื้อ', 'currency' => e ? 'Currency' : 'สกุลเงิน', _ => e ? 'Vendor' : 'ผู้ขาย' }, 8),
      ArCol(e ? 'Lines' : 'บรรทัด', 1.4, fmt: ArFmt.int),
      ArCol(e ? 'Due already' : 'ถึงกำหนดแล้ว', 2.6, fmt: ArFmt.money),
      for (final m in months) ArCol(_monthLabel(m, e), 2.5, fmt: ArFmt.money),
      ArCol(e ? 'Later' : 'หลังจากนั้น', 2.5, fmt: ArFmt.money),
      ArCol('${e ? 'Total' : 'รวม'} $base', 2.9, fmt: ArFmt.money),
    ];
    List<Object?> cells(String label, List<Map<String, dynamic>> rs) {
      final s = sums(rs);
      return [label, rs.length, for (final v in s) v.abs() < 0.005 ? null : v, s.fold<double>(0, (a, b) => a + b)];
    }

    final rows = <ArRow>[
      for (final k in keys) ArRow(ArRowKind.detail, cells(labelOf(groups[k]!.first), groups[k]!), customerCode: _group == 'po' ? 'PO:$k' : null, customerName: '${groups[k]!.first['po_doc_no']}'),
      if (keys.isNotEmpty) ArRow(ArRowKind.total, cells(e ? 'Grand total' : 'รวมทั้งสิ้น', _rows)),
    ];
    final tot = sums(_rows);
    final all = tot.fold(0.0, (a, b) => a + b);
    final pos = _rows.map((r) => r['po_id']).toSet().length;
    final oldest = _rows.fold<int>(0, (a, r) => arNum(r['age_days']).toInt() > a ? arNum(r['age_days']).toInt() : a);
    final kpis = [
      ImKpi(e ? 'Open commitments' : 'ภาระผูกพันค้างรับ', '${arMoney.format(all)} $base', '$pos ${e ? 'POs' : 'ใบสั่งซื้อ'} · ${_rows.length} ${e ? 'lines' : 'บรรทัด'} · ${_withVat ? (e ? 'incl. VAT' : 'รวม VAT') : (e ? 'before VAT' : 'ก่อน VAT')}'),
      ImKpi(e ? 'Due already' : 'ถึงกำหนดจ่ายแล้ว', arMoney.format(tot[0]), e ? 'goods not received yet' : 'ของยังไม่ได้รับ', warn: tot[0] > 0.005),
      ImKpi(_monthLabel(months[0], e), arMoney.format(tot[1]), e ? 'this month' : 'เดือนนี้'),
      ImKpi(_monthLabel(months[1], e), arMoney.format(tot[2]), e ? 'next month' : 'เดือนหน้า'),
      ImKpi(e ? 'Oldest open PO' : 'PO ค้างนานสุด', '$oldest ${e ? 'days' : 'วัน'}', e ? 'since the PO date' : 'นับจากวันที่ใบสั่งซื้อ', warn: oldest > 60),
    ];
    return ArReportResult(
      key: const ValueKey('pocommitment'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ภาระผูกพัน PO ค้างรับ',
      fileEn: 'OpenPOCommitments',
      condition: '$runCond  |  ${_withVat ? (e ? 'incl. VAT' : 'รวม VAT') : (e ? 'before VAT' : 'ก่อน VAT')}',
      summary: '${keys.length} ${e ? 'rows' : 'แถว'} · ${arMoney.format(all)} $base · ${e ? 'by expected payment month (PO date + credit term)' : 'ตามเดือนที่คาดว่าต้องจ่าย (วันที่ PO + เครดิตเทอม)'}',
      company: company,
      userName: userName,
      isEnglish: e,
      version: version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No open purchase order lines' : 'ไม่มีบรรทัดใบสั่งซื้อค้างรับ',
      cellBg: (ri, ci) => ci == 2 && ri < rows.length && rows[ri].cells[2] is double ? _warnBg : null,
      onCustomer: (code, name) {
        if (code.startsWith('PO:')) showPoDocView(context, kind: 'PO', id: int.parse(code.substring(3)), docNo: name, isEnglish: e);
      },
    );
  }
}
