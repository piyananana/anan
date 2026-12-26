import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../im/widgets/im_master_kit.dart';
import '../../utils/date_utils.dart';
import '../models/ap_payment_run.dart';
import '../services/ap_payment_run_service.dart';

/// เลือกใบตั้งหนี้เข้าใบขออนุมัติจ่าย (ออกแบบใหม่ 2026-12-25 — ผู้ใช้แจ้งว่าหน้าเดิมค้นหาไม่สะดวก)
///   - โหลดใบค้างชำระครั้งเดียว แล้วค้นหาทันทีขณะพิมพ์: รหัส/ชื่อผู้ขาย เลขที่ใบตั้งหนี้ เลขที่ใบกำกับผู้ขาย
///   - กรองครบกำหนด: ทั้งหมด / เกินกำหนด / ครบใน 7 วัน / ครบใน 30 วัน, ซ่อนใบที่อยู่ในใบขออนุมัติจ่าย/ชุดจ่ายอื่น
///   - จัดกลุ่มตามผู้ขาย (ติ๊กทั้งผู้ขายได้ พร้อมยอดรวม) หรือเรียงตามวันครบกำหนด
///   - ขอบเขตประเภทการชำระของใบขออนุมัติจ่ายปิดได้ (ผู้ขายที่ยังไม่ได้ตั้งประเภทการชำระหลักจะไม่ถูกซ่อน)
///   - ท้ายหน้าต่างสรุปจำนวนใบ ผู้ขาย และยอดที่เลือก
class ApPaymentRunInvoicePicker extends StatefulWidget {
  final ApPaymentRunService svc;
  final int? runId;
  final Set<int> existingTxnIds;
  final int? paymentMethodId;
  final String? paymentMethodName;
  final DateTime? dueDateMax;
  /// ประเภทการชำระเป็นโอน — แสดงป้ายผู้ขายที่ไม่มีบัญชีธนาคาร
  final bool transfer;
  final bool isEnglish;

  const ApPaymentRunInvoicePicker({
    super.key,
    required this.svc,
    this.runId,
    required this.existingTxnIds,
    this.paymentMethodId,
    this.paymentMethodName,
    this.dueDateMax,
    this.transfer = false,
    required this.isEnglish,
  });

  @override
  State<ApPaymentRunInvoicePicker> createState() => _ApPaymentRunInvoicePickerState();
}

enum _Due { all, overdue, d7, d30 }

class _ApPaymentRunInvoicePickerState extends State<ApPaymentRunInvoicePicker> {
  static final _fmt = NumberFormat('#,##0.00');
  static final _dFmt = DateFormat('dd/MM/yy');
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();

  List<ApOpenInvoice> _all = [];
  final Set<int> _selected = {};
  bool _loading = true;
  String? _error;

  String _q = '';
  _Due _due = _Due.all;
  bool _hideTaken = true;
  bool _byVendor = true;
  late bool _scopeMethod = widget.paymentMethodId != null;
  bool _scopeDue = true;

  bool get e => widget.isEnglish;
  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.svc.fetchOpenInvoices(
        paymentMethodId: _scopeMethod ? widget.paymentMethodId : null,
        dueDateMax: _scopeDue && widget.dueDateMax != null ? formatLocalDate(widget.dueDateMax!) : null,
        runId: widget.runId,
      );
      if (!mounted) return;
      setState(() {
        _all = rows.where((r) => !widget.existingTxnIds.contains(r.txnId)).toList();
        _selected.removeWhere((id) => !_all.any((r) => r.txnId == id && !_locked(r)));
        _loading = false;
      });
      _searchFocus.requestFocus();
    } catch (err) {
      if (mounted) {
        setState(() {
          _error = '$err';
          _loading = false;
        });
      }
    }
  }

  String _vendorName(ApOpenInvoice r) => e && (r.vendorNameEn ?? '').isNotEmpty ? r.vendorNameEn! : r.vendorNameTh;

  bool _match(ApOpenInvoice r) {
    if (_hideTaken && r.inRef != null) return false;
    final due = r.dueDate;
    switch (_due) {
      case _Due.overdue:
        if (due == null || !due.isBefore(_today)) return false;
      case _Due.d7:
        if (due == null || due.isAfter(_today.add(const Duration(days: 7)))) return false;
      case _Due.d30:
        if (due == null || due.isAfter(_today.add(const Duration(days: 30)))) return false;
      case _Due.all:
        break;
    }
    if (_q.isEmpty) return true;
    final words = _q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final hay = [r.vendorCode, r.vendorNameTh, r.vendorNameEn ?? '', r.docNo, r.refNo ?? ''].join(' ').toLowerCase();
    return words.every(hay.contains);
  }

  List<ApOpenInvoice> get _shown {
    final list = _all.where(_match).toList();
    if (_byVendor) {
      list.sort((a, b) {
        final c = a.vendorCode.compareTo(b.vendorCode);
        if (c != 0) return c;
        return (a.dueDate ?? a.docDate).compareTo(b.dueDate ?? b.docDate);
      });
    } else {
      list.sort((a, b) {
        final c = (a.dueDate ?? DateTime(2999)).compareTo(b.dueDate ?? DateTime(2999));
        return c != 0 ? c : a.vendorCode.compareTo(b.vendorCode);
      });
    }
    return list;
  }

  /// เลือกไม่ได้: อยู่ในฉบับอื่น / ระงับจ่าย / (โอน) บัญชีผู้ขายรออนุมัติหรืออยู่ในช่วงพัก
  bool _locked(ApOpenInvoice r) =>
      r.inRef != null || r.vendorHold || r.invoiceHold || (widget.transfer && r.bankChangeStatus != null);

  void _toggle(ApOpenInvoice r, bool on) => setState(() => on ? _selected.add(r.txnId) : _selected.remove(r.txnId));

  void _toggleMany(Iterable<ApOpenInvoice> rows, bool on) => setState(() {
        for (final r in rows.where((x) => !_locked(x))) {
          on ? _selected.add(r.txnId) : _selected.remove(r.txnId);
        }
      });

  void _done() {
    final lines = _all
        .where((inv) => _selected.contains(inv.txnId))
        .map((inv) => ApPaymentRunLine(
              apTransactionId: inv.txnId,
              vendorId: inv.vendorId,
              vendorCode: inv.vendorCode,
              vendorNameTh: inv.vendorNameTh,
              bankName: inv.bankName,
              bankBranchName: inv.bankBranchName,
              accountNumber: inv.accountNumber,
              accountName: inv.accountName,
              invoiceNo: inv.docNo,
              invoiceDate: inv.docDate,
              dueDate: inv.dueDate,
              invoiceAmountLc: inv.totalAmountLc,
              paymentAmountLc: inv.balanceAmountLc,
              currencyCode: inv.currencyCode,
              exchangeRate: inv.exchangeRate,
            ))
        .toList();
    Navigator.of(context).pop(lines);
  }

  // ── ส่วนประกอบ ──
  Widget _chip(String label, bool on, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          label: Text(label, style: TextStyle(fontSize: 12.5, color: on ? Colors.white : ImKit.ink2)),
          selected: on,
          showCheckmark: false,
          selectedColor: ImKit.im,
          backgroundColor: Colors.white,
          side: BorderSide(color: on ? ImKit.im : ImKit.line),
          visualDensity: VisualDensity.compact,
          onSelected: (_) => onTap(),
        ),
      );

  Widget _switch(String label, bool v, ValueChanged<bool> on) => InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => on(!v),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(height: 28, child: Checkbox(value: v, onChanged: (x) => on(x ?? false), visualDensity: VisualDensity.compact)),
          Text(label, style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
          const SizedBox(width: 8),
        ]),
      );

  Widget _dueText(ApOpenInvoice r) {
    final d = r.dueDate;
    if (d == null) return const Text('-', style: TextStyle(fontSize: 12.5, color: ImKit.ink3));
    final days = d.difference(_today).inDays;
    final (txt, color) = days < 0
        ? (e ? '${-days}d overdue' : 'เกิน ${-days} วัน', ImKit.red)
        : days == 0
            ? (e ? 'today' : 'วันนี้', ImKit.amber)
            : days <= 7
                ? (e ? 'in $days d' : 'อีก $days วัน', ImKit.amber)
                : ('', ImKit.ink3);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(_dFmt.format(d), style: const TextStyle(fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()])),
      if (txt.isNotEmpty) ...[const SizedBox(width: 6), Text(txt, style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w600))],
    ]);
  }

  static const _flex = [5, 3, 2, 3, 3, 3]; // เลขที่ / ใบกำกับผู้ขาย / วันที่ / ครบกำหนด / ยอดใบ / คงค้าง

  Widget _cell(int i, Widget child, {bool right = false}) => Expanded(
      flex: _flex[i], child: Align(alignment: right ? Alignment.centerRight : Alignment.centerLeft, child: child));

  Widget _num(double v, {bool bold = false, Color? color}) => Text(_fmt.format(v),
      style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w600 : FontWeight.normal, color: color, fontFeatures: const [FontFeature.tabularFigures()]));

  Widget _header() => Container(
        color: ImKit.imSoft,
        padding: const EdgeInsets.fromLTRB(4, 8, 16, 8),
        child: Row(children: [
          const SizedBox(width: 40),
          if (!_byVendor) Expanded(flex: 6, child: Text(e ? 'Vendor' : 'ผู้ขาย', style: _hStyle)),
          _cell(0, Text(e ? 'Bill no.' : 'เลขที่ใบตั้งหนี้', style: _hStyle)),
          _cell(1, Text(e ? 'Vendor invoice' : 'ใบกำกับผู้ขาย', style: _hStyle)),
          _cell(2, Text(e ? 'Date' : 'วันที่', style: _hStyle)),
          _cell(3, Text(e ? 'Due' : 'ครบกำหนด', style: _hStyle)),
          _cell(4, Text(e ? 'Bill amount' : 'ยอดใบ', style: _hStyle), right: true),
          _cell(5, Text(e ? 'Outstanding' : 'คงค้าง (จะจ่าย)', style: _hStyle), right: true),
        ]),
      );
  static const _hStyle = TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ImKit.im);

  Widget _invoiceRow(ApOpenInvoice r) {
    final taken = _locked(r);
    final sel = _selected.contains(r.txnId);
    return InkWell(
      onTap: taken ? null : () => _toggle(r, !sel),
      child: Container(
        decoration: BoxDecoration(
          color: sel ? ImKit.imSoft.withOpacity(0.7) : null,
          border: const Border(bottom: BorderSide(color: ImKit.line)),
        ),
        padding: EdgeInsets.fromLTRB(_byVendor ? 20 : 4, 2, 16, 2),
        child: Opacity(
          opacity: taken ? 0.5 : 1,
          child: Row(children: [
            SizedBox(width: 40, child: Checkbox(value: sel, onChanged: taken ? null : (v) => _toggle(r, v ?? false), visualDensity: VisualDensity.compact)),
            if (!_byVendor)
              Expanded(
                  flex: 6,
                  child: Text('${r.vendorCode}  ${_vendorName(r)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
            _cell(
                0,
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(child: Text(r.docNo, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                  if (r.inRef != null) ...[const SizedBox(width: 6), Flexible(child: ImKit.chip('${e ? 'in' : 'อยู่ใน'} ${r.inRef}', ImKit.goldSoft, ImKit.amber))],
                  if (r.invoiceHold) ...[
                    const SizedBox(width: 6),
                    Flexible(
                        child: Tooltip(
                            message: r.invoiceHoldReason ?? '',
                            child: ImKit.chip(e ? 'on hold' : 'ระงับจ่าย', ImKit.redSoft, ImKit.red))),
                  ],
                ])),
            _cell(1, Text(r.refNo ?? '', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: ImKit.ink2))),
            _cell(2, Text(_dFmt.format(r.docDate), style: const TextStyle(fontSize: 12.5, color: ImKit.ink2))),
            _cell(3, _dueText(r)),
            _cell(4, _num(r.totalAmountLc), right: true),
            _cell(5, _num(r.balanceAmountLc, bold: true), right: true),
          ]),
        ),
      ),
    );
  }

  Widget _vendorRow(List<ApOpenInvoice> rows) {
    final f = rows.first;
    final pickable = rows.where((r) => !_locked(r)).toList();
    final nSel = pickable.where((r) => _selected.contains(r.txnId)).length;
    final noBank = (f.accountNumber ?? '').trim().isEmpty;
    final overdue = rows.where((r) => r.dueDate != null && r.dueDate!.isBefore(_today)).length;
    return InkWell(
      onTap: pickable.isEmpty ? null : () => _toggleMany(pickable, nSel < pickable.length),
      child: Container(
        color: const Color(0xFFF3F5F6),
        padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
        child: Row(children: [
          SizedBox(
            width: 40,
            child: Checkbox(
              tristate: true,
              value: nSel == 0 ? false : (nSel == pickable.length ? true : null),
              onChanged: pickable.isEmpty ? null : (_) => _toggleMany(pickable, nSel < pickable.length),
              visualDensity: VisualDensity.compact,
            ),
          ),
          Expanded(
            child: Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${f.vendorCode}  ${_vendorName(f)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              Text(e ? '${rows.length} bills' : '${rows.length} ใบ', style: const TextStyle(fontSize: 12, color: ImKit.ink2)),
              if (overdue > 0) ImKit.chip(e ? '$overdue overdue' : 'เกินกำหนด $overdue', ImKit.redSoft, ImKit.red),
              if (f.vendorHold)
                Tooltip(
                    message: f.vendorHoldReason ?? '',
                    child: ImKit.chip(e ? 'vendor on hold' : 'ระงับจ่ายผู้ขาย', ImKit.redSoft, ImKit.red)),
              if (f.bankChangeStatus != null)
                ImKit.chip(
                    f.bankChangeStatus == 'Pending'
                        ? (e ? 'bank change pending' : 'บัญชีเปลี่ยน รออนุมัติ')
                        : (e ? 'new bank account on hold' : 'บัญชีใหม่ อยู่ในช่วงพักโอน'),
                    ImKit.goldSoft,
                    ImKit.amber),
              if (noBank && widget.transfer) ImKit.chip(e ? 'no bank account' : 'ไม่มีบัญชีธนาคาร', ImKit.redSoft, ImKit.red),
              if (!noBank)
                Text([f.bankName ?? '', f.accountNumber ?? ''].where((x) => x.isNotEmpty).join(' '),
                    style: const TextStyle(fontSize: 12, color: ImKit.ink3)),
            ]),
          ),
          _num(rows.fold(0.0, (s, r) => s + r.balanceAmountLc), bold: true),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final shown = _shown;
    final shownVendors = shown.map((r) => r.vendorId).toSet().length;
    final shownTotal = shown.fold(0.0, (s, r) => s + r.balanceAmountLc);
    final pickableShown = shown.where((r) => !_locked(r)).toList();
    final selRows = _all.where((r) => _selected.contains(r.txnId)).toList();
    final selTotal = selRows.fold(0.0, (s, r) => s + r.balanceAmountLc);
    final selVendors = selRows.map((r) => r.vendorId).toSet().length;
    final hiddenTaken = _all.where((r) => r.inRef != null).length;

    // แปลงเป็นรายการแถว (หัวผู้ขาย + ใบ) สำหรับ ListView.builder
    final items = <Widget Function()>[];
    if (_byVendor) {
      final groups = <int, List<ApOpenInvoice>>{};
      for (final r in shown) {
        groups.putIfAbsent(r.vendorId, () => []).add(r);
      }
      for (final g in groups.values) {
        items.add(() => _vendorRow(g));
        for (final r in g) {
          items.add(() => _invoiceRow(r));
        }
      }
    } else {
      for (final r in shown) {
        items.add(() => _invoiceRow(r));
      }
    }

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: SizedBox(
        width: size.width < 1180 ? size.width - 32 : 1150,
        height: size.height * 0.88,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // หัว
          Container(
            color: ImKit.bar,
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(children: [
              const Icon(Icons.receipt_long, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(e ? 'Select bills to pay' : 'เลือกใบตั้งหนี้ที่จะจ่าย',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15))),
              IconButton(
                  tooltip: e ? 'Reload' : 'โหลดใหม่', icon: const Icon(Icons.refresh, color: Colors.white, size: 20), onPressed: _loading ? null : _load),
              IconButton(icon: const Icon(Icons.close, color: Colors.white, size: 20), onPressed: () => Navigator.of(context).pop(null)),
            ]),
          ),
          // ค้นหา + ตัวกรอง
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _searchCtrl,
              focusNode: _searchFocus,
              autofocus: true,
              style: const TextStyle(fontSize: 14),
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _q.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () => setState(() {
                              _searchCtrl.clear();
                              _q = '';
                            })),
                hintText: e
                    ? 'Search vendor code or name, bill no., vendor invoice no. (several words allowed)'
                    : 'ค้นหา รหัส/ชื่อผู้ขาย เลขที่ใบตั้งหนี้ เลขที่ใบกำกับผู้ขาย (พิมพ์หลายคำได้)',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
              onChanged: (v) => setState(() => _q = v.trim()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 4, children: [
              Text(e ? 'Due: ' : 'ครบกำหนด: ', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
              _chip(e ? 'All' : 'ทั้งหมด', _due == _Due.all, () => setState(() => _due = _Due.all)),
              _chip(e ? 'Overdue' : 'เกินกำหนด', _due == _Due.overdue, () => setState(() => _due = _Due.overdue)),
              _chip(e ? 'Within 7 days' : 'ภายใน 7 วัน', _due == _Due.d7, () => setState(() => _due = _Due.d7)),
              _chip(e ? 'Within 30 days' : 'ภายใน 30 วัน', _due == _Due.d30, () => setState(() => _due = _Due.d30)),
              const SizedBox(width: 10),
              Text(e ? 'View: ' : 'แสดง: ', style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
              _chip(e ? 'By vendor' : 'ตามผู้ขาย', _byVendor, () => setState(() => _byVendor = true)),
              _chip(e ? 'By due date' : 'ตามวันครบกำหนด', !_byVendor, () => setState(() => _byVendor = false)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 16, 4),
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              _switch(e ? 'Hide bills already in another run/batch ($hiddenTaken)' : 'ซ่อนใบที่อยู่ในใบขออนุมัติจ่าย/ชุดจ่ายอื่น ($hiddenTaken)', _hideTaken,
                  (v) => setState(() => _hideTaken = v)),
              if (widget.paymentMethodId != null)
                _switch(
                    e
                        ? 'Hide vendors whose main payment method is not ${widget.paymentMethodName ?? 'this run\'s'}'
                        : 'ซ่อนผู้ขายที่ตั้งประเภทการชำระหลักเป็นแบบอื่น (ไม่ใช่ ${widget.paymentMethodName ?? 'ของใบนี้'})',
                    _scopeMethod, (v) {
                  setState(() => _scopeMethod = v);
                  _load();
                }),
              if (widget.dueDateMax != null)
                _switch(
                    e
                        ? 'Due on/before ${DateFormat('dd/MM/yyyy').format(widget.dueDateMax!)} (from the run)'
                        : 'ครบกำหนดไม่เกิน ${DateFormat('dd/MM/yyyy').format(widget.dueDateMax!)} (ตามใบนี้)',
                    _scopeDue, (v) {
                  setState(() => _scopeDue = v);
                  _load();
                }),
            ]),
          ),
          // สรุปที่แสดง + เลือกทั้งหมด
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Row(children: [
              Expanded(
                child: Text(
                    e
                        ? 'Showing ${shown.length} bills · $shownVendors vendors · outstanding ${_fmt.format(shownTotal)}'
                        : 'แสดง ${shown.length} ใบ · $shownVendors ผู้ขาย · ยอดคงค้าง ${_fmt.format(shownTotal)}',
                    style: const TextStyle(fontSize: 12.5, color: ImKit.ink2)),
              ),
              TextButton.icon(
                onPressed: pickableShown.isEmpty ? null : () => _toggleMany(pickableShown, true),
                icon: const Icon(Icons.done_all, size: 18),
                label: Text(e ? 'Select all shown' : 'เลือกทั้งหมดที่แสดง'),
              ),
              TextButton(onPressed: _selected.isEmpty ? null : () => setState(_selected.clear), child: Text(e ? 'Clear selection' : 'ล้างที่เลือก')),
            ]),
          ),
          _header(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text(_error!, style: const TextStyle(color: ImKit.red)))
                    : items.isEmpty
                        ? Center(
                            child: Text(
                                _all.isEmpty
                                    ? (e ? 'No outstanding bills in this scope' : 'ไม่มีใบตั้งหนี้ค้างชำระในขอบเขตนี้')
                                    : (e ? 'Nothing matches — change the search or filters' : 'ไม่พบใบที่ตรงกับคำค้นหรือตัวกรอง'),
                                style: const TextStyle(color: ImKit.ink3)))
                        : ListView.builder(itemCount: items.length, itemBuilder: (_, i) => items[i]()),
          ),
          // ท้าย: สรุปที่เลือก
          Container(
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: ImKit.line))),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(children: [
              Expanded(
                child: Text(
                    _selected.isEmpty
                        ? (e ? 'Tick bills or a whole vendor to add them' : 'ติ๊กเลือกใบ หรือติ๊กที่ผู้ขายเพื่อเลือกทุกใบของผู้ขาย')
                        : (e
                            ? 'Selected ${_selected.length} bills · $selVendors vendors · ${_fmt.format(selTotal)}'
                            : 'เลือกแล้ว ${_selected.length} ใบ · $selVendors ผู้ขาย · ยอด ${_fmt.format(selTotal)}'),
                    style: TextStyle(fontSize: 13, fontWeight: _selected.isEmpty ? FontWeight.normal : FontWeight.bold)),
              ),
              TextButton(onPressed: () => Navigator.of(context).pop(null), child: Text(e ? 'Cancel' : 'ยกเลิก')),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: ImKit.im, foregroundColor: Colors.white),
                icon: const Icon(Icons.check, size: 18),
                label: Text(e ? 'Add ${_selected.length} bills' : 'เพิ่ม ${_selected.length} ใบ'),
                onPressed: _selected.isEmpty ? null : _done,
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
