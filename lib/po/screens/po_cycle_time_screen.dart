// lib/po/screens/po_cycle_time_screen.dart — ระยะเวลาในกระบวนการจัดซื้อ
// (user 2026-12-21 — ข้อเสนอรายงานวิเคราะห์การจัดซื้อ ระยะ 2 รายงานที่ 4)
//   ใบสั่งซื้อในช่วงวันที่ (ไม่รวมร่าง/ลบ) + ใบขอซื้อต้นทาง: วัน PR ถึง PO · เวลาอนุมัติ PR · เวลาอนุมัติ PO · วัน PO ถึงรับของครั้งแรก
//   · วัน PR ถึงรับของ · จำนวน PO ที่ไม่อนุมัติ/ยกเลิก — เวลาอนุมัติเป็นวัน (ทศนิยม = ส่วนของวัน) จากส่งอนุมัติถึงอนุมัติ
//   จัดกลุ่มผู้ขาย/ผู้สร้าง PO/ผู้อนุมัติ/เดือน · แสดงรายใบได้ (กดเลขที่เปิดเอกสาร) · เกณฑ์อนุมัติช้า 1/2/3 วัน
//   backend: GET /po/cycle_time (controllers/po/poPurchaseProcessController.js)
import 'package:flutter/material.dart';
import '../../ap/widgets/ap_report_kit.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../im/widgets/im_report_kit.dart';
import '../../sa/widgets/sa_report_kit.dart';
import '../widgets/po_purchase_filter.dart';
import '../widgets/po_report_kit.dart';

const _warnBg = Color(0xFFFBE3E1);

double? _n(Object? v) => v == null ? null : arNum(v);

class _Avg {
  double s = 0;
  int n = 0;
  double mx = 0;
  void add(double? v) {
    if (v == null) return;
    s += v;
    n++;
    if (v > mx) mx = v;
  }

  double? get avg => n == 0 ? null : s / n;
}

class _G {
  int pos = 0, rejected = 0, voided = 0, waiting = 0, fromPr = 0;
  double value = 0;
  final prToPo = _Avg(), prAppr = _Avg(), poAppr = _Avg(), poToRec = _Avg(), prToRec = _Avg();
  void add(Map<String, dynamic> r) {
    pos++;
    value += arNum(r['po_value']);
    switch (r['po_status']) {
      case 'Rejected':
        rejected++;
      case 'Void':
        voided++;
      case 'Submitted':
        waiting++;
    }
    if (r['pr_id'] != null) fromPr++;
    prToPo.add(_n(r['pr_to_po_days']));
    prAppr.add(_n(r['pr_approve_days']));
    poAppr.add(_n(r['po_approve_days']));
    poToRec.add(_n(r['po_to_receipt_days']));
    prToRec.add(_n(r['pr_to_receipt_days']));
  }

  double? get rejPct => pos == 0 ? null : (rejected + voided) / pos * 100;
}

class PoCycleTimeScreen extends StatefulWidget {
  const PoCycleTimeScreen({super.key});
  @override
  State<PoCycleTimeScreen> createState() => _State();
}

class _State extends PurchaseReportState<PoCycleTimeScreen> {
  List<Map<String, dynamic>> _rows = [];
  String _group = 'vendor';
  bool _list = false;
  double _thr = 1;

  Future<void> _run() => generate(() async {
        final e = isEnglish;
        final j = await poGet('cycle_time', {'date_from': arYmd.format(from), 'date_to': arYmd.format(to), ...pf.params(lines: false, items: false)});
        if (!mounted) return;
        _rows = [for (final x in (j['rows'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        runCond = [periodLabel(e, prefix: e ? 'PO date' : 'วันที่ใบสั่งซื้อ'), pf.label(e, lines: false, items: false)].where((s) => s.isNotEmpty).join('  |  ');
        if (j['truncated'] == true) snack(e ? 'Showing the first 20,000 POs only' : 'แสดงเพียง 20,000 ใบแรก', color: Colors.orange.shade800);
      });

  @override
  Widget build(BuildContext context) => shell(context,
      titleTh: 'ระยะเวลาในกระบวนการจัดซื้อ',
      titleEn: 'Purchasing Cycle Time',
      onGenerate: _run,
      filters: (e) {
        final fc = pf.cards(no: 2, isEnglish: e, onChanged: () => setState(() {}), businessType: false, items: false, lines: false, warehouseLabel: e ? 'Warehouse of the PO' : 'คลังของใบสั่งซื้อ');
        return [
          periodCard(1, e ? 'Purchase order date' : 'วันที่ใบสั่งซื้อ'),
          ...fc,
          ReportFilterCard(no: 2 + fc.length, title: e ? 'Saved conditions' : 'เงื่อนไขที่บันทึกไว้', color: ImKit.gMore, children: [
            ReportPresetBar(
                reportKey: 'po_cycle_time',
                current: () => {...pf.toPreset(), 'g': _group, 'thr': _thr, 'l': _list},
                onApply: (p) {
                  setState(() {
                    pf.applyPreset(p);
                    _group = const ['vendor', 'creator', 'approver', 'month'].contains(p['g']) ? '${p['g']}' : 'vendor';
                    _thr = (p['thr'] as num?)?.toDouble() ?? 1;
                    _list = p['l'] == true;
                  });
                  _run();
                }),
          ]),
        ];
      },
      result: _result);

  String _vend(Map<String, dynamic> r, bool e) => [r['vendor_code'], imName(r, 'vendor_name_th', 'vendor_name_en', e)].where((s) => '${s ?? ''}'.isNotEmpty).join('  ');

  String _statusName(String s, bool e) => switch (s) {
        'Submitted' => e ? 'Waiting approval' : 'รออนุมัติ',
        'Rejected' => e ? 'Rejected' : 'ไม่อนุมัติ',
        'Void' => e ? 'Void' : 'ยกเลิก',
        _ => poStatusName(s, e),
      };

  Widget _toolbar(bool e) {
    const label = TextStyle(fontSize: 12.5, color: ImKit.ink2);
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(e ? 'Group by:' : 'จัดกลุ่ม:', style: label),
      for (final g in const ['vendor', 'creator', 'approver', 'month'])
        ReportChip(
            switch (g) { 'creator' => e ? 'PO created by' : 'ผู้สร้าง PO', 'approver' => e ? 'Approved by' : 'ผู้อนุมัติ', 'month' => e ? 'PO month' : 'เดือน', _ => e ? 'Vendor' : 'ผู้ขาย' },
            _group == g,
            () => bump(() => _group = g)),
      ReportChip(e ? 'List POs' : 'แสดงรายใบ', _list, () => bump(() => _list = !_list)),
      const SizedBox(width: 12),
      Text(e ? 'Slow approval over:' : 'อนุมัติช้าเกิน:', style: label),
      for (final t in const [1.0, 2.0, 3.0]) ReportChip('${t.toStringAsFixed(0)} ${e ? 'day' : 'วัน'}', _thr == t, () => bump(() => _thr = t)),
    ]);
  }

  Widget _result(bool e, String title, bool canPrint, bool canExport) {
    final base = ApFilter.baseCurrency;
    String keyOf(Map<String, dynamic> r) => switch (_group) {
          'creator' => '${r['po_created_by'] ?? ''}',
          'approver' => '${r['po_approved_by'] ?? ''}',
          'month' => '${r['po_date']}'.substring(0, 7),
          _ => '${r['vendor_id']}',
        };
    String labelOf(Map<String, dynamic> r) {
      final k = keyOf(r);
      if (_group == 'vendor') return _vend(r, e);
      return k.isEmpty ? (e ? '(not specified)' : '(ไม่ระบุ)') : k;
    }

    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      (groups[keyOf(r)] ??= []).add(r);
    }
    final gs = {for (final k in groups.keys) k: (_G()..let(groups[k]!))};
    final keys = groups.keys.toList()..sort((a, b) => _group == 'month' ? a.compareTo(b) : gs[b]!.value.compareTo(gs[a]!.value));
    final total = _G()..let(_rows);

    final cols = [
      ArCol(switch (_group) { 'creator' => e ? 'Created by / PO' : 'ผู้สร้าง / ใบสั่งซื้อ', 'approver' => e ? 'Approver / PO' : 'ผู้อนุมัติ / ใบสั่งซื้อ', 'month' => e ? 'Month / PO' : 'เดือน / ใบสั่งซื้อ', _ => e ? 'Vendor / PO' : 'ผู้ขาย / ใบสั่งซื้อ' }, 7.5),
      ArCol(e ? 'POs' : 'ใบสั่งซื้อ', 1.5, fmt: ArFmt.int),
      ArCol(e ? 'From a PR' : 'มาจาก PR', 1.6, fmt: ArFmt.int),
      ArCol(e ? 'Rejected / void' : 'ไม่อนุมัติ/ยกเลิก', 1.9, fmt: ArFmt.int),
      const ArCol('%', 1.4, fmt: ArFmt.pct),
      ArCol(e ? 'PR approval (days)' : 'อนุมัติ PR (วัน)', 2.0, fmt: ArFmt.qty),
      ArCol(e ? 'PR to PO (days)' : 'PR ถึง PO (วัน)', 2.0, fmt: ArFmt.qty),
      ArCol(e ? 'PO approval (days)' : 'อนุมัติ PO (วัน)', 2.0, fmt: ArFmt.qty),
      ArCol(e ? 'Longest PO approval' : 'อนุมัติ PO นานสุด', 2.0, fmt: ArFmt.qty),
      ArCol(e ? 'PO to receipt (days)' : 'PO ถึงรับของ (วัน)', 2.0, fmt: ArFmt.qty),
      ArCol(e ? 'PR to receipt (days)' : 'PR ถึงรับของ (วัน)', 2.0, fmt: ArFmt.qty),
      ArCol('${e ? 'PO value' : 'มูลค่า PO'} $base', 2.8, fmt: ArFmt.money),
    ];
    List<Object?> gCells(String label, _G g) => [
          label,
          g.pos,
          g.fromPr,
          g.rejected + g.voided == 0 ? null : g.rejected + g.voided,
          g.rejPct,
          g.prAppr.avg,
          g.prToPo.avg,
          g.poAppr.avg,
          g.poAppr.n == 0 ? null : g.poAppr.mx,
          g.poToRec.avg,
          g.prToRec.avg,
          g.value,
        ];
    final rows = <ArRow>[];
    final shown = <Map<String, dynamic>?>[];
    for (final k in keys) {
      rows.add(ArRow(_list ? ArRowKind.group : ArRowKind.detail, gCells(labelOf(groups[k]!.first), gs[k]!)));
      shown.add(null);
      if (_list) {
        for (final r in groups[k]!) {
          final d = DateTime.tryParse('${r['po_date']}');
          rows.add(ArRow(
              ArRowKind.detail,
              [
                '${r['po_doc_no']}  ${d == null ? '' : purchaseYmd(d, e)}  ·  ${_group == 'vendor' ? '${r['po_created_by'] ?? ''}' : _vend(r, e)}  ·  ${_statusName('${r['po_status']}', e)}${r['pr_doc_no'] == null ? '' : '  ·  PR ${r['pr_doc_no']}'}',
                1,
                r['pr_id'] == null ? null : 1,
                const ['Rejected', 'Void'].contains(r['po_status']) ? 1 : null,
                null,
                _n(r['pr_approve_days']),
                _n(r['pr_to_po_days']),
                _n(r['po_approve_days']),
                null,
                _n(r['po_to_receipt_days']),
                _n(r['pr_to_receipt_days']),
                arNum(r['po_value']),
              ],
              indent: 1,
              customerCode: 'PO:${r['po_id']}',
              customerName: '${r['po_doc_no']}',
              color: const ['Rejected', 'Void'].contains(r['po_status']) ? ImKit.red : null));
          shown.add(r);
        }
      }
    }
    if (rows.isNotEmpty) {
      rows.add(ArRow(ArRowKind.total, gCells(e ? 'Grand total' : 'รวมทั้งสิ้น', total)));
      shown.add(null);
    }
    String d(double? v) => v == null ? '-' : '${v.toStringAsFixed(1)} ${e ? 'days' : 'วัน'}';
    final slow = _rows.where((r) => (_n(r['po_approve_days']) ?? 0) > _thr).length;
    final kpis = [
      ImKpi(e ? 'Purchase orders' : 'ใบสั่งซื้อ', '${total.pos}', '${e ? 'from a PR' : 'มาจากใบขอซื้อ'} ${total.fromPr} · ${e ? 'waiting approval' : 'รออนุมัติ'} ${total.waiting}'),
      ImKpi(e ? 'Rejected / void' : 'ไม่อนุมัติ / ยกเลิก', '${total.rejected} / ${total.voided}', total.rejPct == null ? '' : '${total.rejPct!.toStringAsFixed(1)}% ${e ? 'of POs' : 'ของใบสั่งซื้อ'}', warn: total.rejected + total.voided > 0),
      ImKpi(e ? 'PO approval time' : 'เวลาอนุมัติ PO', d(total.poAppr.avg), '${e ? 'slower than' : 'ช้ากว่า'} ${_thr.toStringAsFixed(0)} ${e ? 'day' : 'วัน'}: $slow', warn: slow > 0),
      ImKpi(e ? 'PR to PO' : 'ใบขอซื้อถึงใบสั่งซื้อ', d(total.prToPo.avg), '${e ? 'PR approval' : 'อนุมัติ PR'} ${d(total.prAppr.avg)}'),
      ImKpi(e ? 'PO to first receipt' : 'ใบสั่งซื้อถึงรับของ', d(total.poToRec.avg), '${e ? 'PR to receipt' : 'ขอซื้อถึงรับของ'} ${d(total.prToRec.avg)}'),
    ];
    return ArReportResult(
      key: const ValueKey('pocycletime'),
      kpis: kpis,
      cols: cols,
      rows: rows,
      title: title,
      fileTh: 'ระยะเวลาจัดซื้อ',
      fileEn: 'PurchasingCycleTime',
      condition: runCond,
      summary: '${total.pos} ${e ? 'POs' : 'ใบสั่งซื้อ'} · ${e ? 'approval' : 'อนุมัติ'} ${d(total.poAppr.avg)} · ${e ? 'to receipt' : 'ถึงรับของ'} ${d(total.poToRec.avg)}',
      company: company,
      userName: userName,
      isEnglish: e,
      version: version,
      canPrint: canPrint,
      canExport: canExport,
      toolbar: _toolbar(e),
      emptyText: e ? 'No purchase orders in this period' : 'ไม่มีใบสั่งซื้อในช่วงนี้',
      cellBg: (ri, ci) {
        if (ci != 7 || ri >= rows.length) return null;
        final v = rows[ri].cells[7];
        return v is double && v > _thr ? _warnBg : null;
      },
      onCustomer: (code, name) {
        if (code.startsWith('PO:')) showPoDocView(context, kind: 'PO', id: int.parse(code.substring(3)), docNo: name, isEnglish: e);
      },
    );
  }
}

extension on _G {
  void let(List<Map<String, dynamic>> rs) {
    for (final r in rs) {
      add(r);
    }
  }
}
